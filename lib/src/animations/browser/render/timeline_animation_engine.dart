// Port of angular/packages/animations/browser/src/render/timeline_animation_engine.ts.
import '../../../common/util/js.dart' show jsParseFloat, jsToString;
import '../../../core/view/view.dart' show ngDevModeEnabled;
import '../../animation_event.dart';
import '../../animation_metadata.dart';
import '../../errors.dart';
import '../../players/animation_player.dart';
import '../dsl/animation_ast.dart';
import '../dsl/animation_ast_builder.dart';
import '../dsl/animation_timeline_builder.dart';
import '../dsl/animation_timeline_instruction.dart';
import '../dsl/element_instruction_map.dart';
import '../dsl/style_normalization/animation_style_normalizer.dart';
import '../error_helpers.dart';
import '../util.dart' show ENTER_CLASSNAME, LEAVE_CLASSNAME;
import '../warning_helpers.dart';
import 'animation_driver.dart';
import 'shared.dart';

final ElementInstructionMap _emptyInstructionMap = ElementInstructionMap();

const AnimationOptions _emptyOptions = AnimationOptions();

/// Runs the programmatic (`AnimationBuilder`) animations: the `@@id:command`
/// timeline commands issued through the renderer.
class TimelineAnimationEngine {
  TimelineAnimationEngine(this.bodyNode, this._driver, this._normalizer);

  final Map<String, Ast> _animations = {};
  final Map<String, AnimationPlayer> _playersById = {};
  final List<AnimationPlayer> players = [];

  Object? bodyNode;
  final AnimationDriver _driver;
  final AnimationStyleNormalizer _normalizer;

  /// [metadata] is an [AnimationMetadata] or a `List<AnimationMetadata>`.
  void register(String id, Object metadata) {
    final errors = <RuntimeError>[];
    final warnings = <String>[];
    final ast = buildAnimationAst(_driver, metadata, errors, warnings);
    if (errors.isNotEmpty) {
      throw registerFailed(errors);
    } else {
      if (ngDevModeEnabled) {
        if (warnings.isNotEmpty) {
          warnRegister(warnings);
        }
      }
      _animations[id] = ast;
    }
  }

  AnimationPlayer _buildPlayer(AnimationTimelineInstruction i, StyleDataMap preStyles, [StyleDataMap? postStyles]) {
    final element = i.element;
    final keyframes = normalizeKeyframes(_normalizer, i.keyframes, preStyles, postStyles);
    return _driver.animate(element, keyframes, i.duration, i.delay, i.easing, const [], true);
  }

  AnimationPlayer create(String id, Object element, [AnimationOptions options = _emptyOptions]) {
    final errors = <RuntimeError>[];
    final ast = _animations[id];
    List<AnimationTimelineInstruction> instructions;

    // Angular fills a `Map<element, Map<prop, null>>` first and the computed
    // values afterwards; the property names are collected in insertion order
    // here and the style maps are built once the values are known.
    final autoStyleProps = <Object, Set<String>>{};

    if (ast != null) {
      instructions = buildAnimationTimelines(
        _driver,
        element,
        ast,
        ENTER_CLASSNAME,
        LEAVE_CLASSNAME,
        <String, Object>{},
        <String, Object>{},
        options,
        _emptyInstructionMap,
        errors,
      );
      for (final inst in instructions) {
        final styles = autoStyleProps[inst.element] ??= <String>{};
        styles.addAll(inst.postStyleProps);
      }
    } else {
      errors.add(missingOrDestroyedAnimation());
      instructions = [];
    }

    if (errors.isNotEmpty) {
      throw createAnimationFailed(errors);
    }

    final autoStylesMap = <Object, StyleDataMap>{};
    autoStyleProps.forEach((element, props) {
      final styles = <String, Object>{};
      for (final prop in props) {
        styles[prop] = _driver.computeStyle(element, prop, AUTO_STYLE);
      }
      autoStylesMap[element] = styles;
    });

    final players = <AnimationPlayer>[
      for (final i in instructions) _buildPlayer(i, <String, Object>{}, autoStylesMap[i.element]),
    ];
    final player = optimizeGroupPlayer(players);
    _playersById[id] = player;
    player.onDestroy(() => destroy(id));

    this.players.add(player);
    return player;
  }

  void destroy(String id) {
    final player = _getPlayer(id);
    player.destroy();
    _playersById.remove(id);
    final index = players.indexOf(player);
    if (index >= 0) {
      players.removeAt(index);
    }
  }

  AnimationPlayer _getPlayer(String id) {
    final player = _playersById[id];
    if (player == null) {
      throw missingPlayer(id);
    }
    return player;
  }

  void Function() listen(String id, Object element, String eventName, void Function(AnimationEvent? event) callback) {
    // triggerName, fromState, toState are all ignored for timeline animations
    final baseEvent = makeAnimationEvent(element, '', '', '');
    listenOnPlayer(_getPlayer(id), eventName, baseEvent, callback);
    return _noop;
  }

  /// Runs the timeline [command] (`register`, `create`, `play`, `pause`,
  /// `reset`, `restart`, `finish`, `init`, `setPosition` or `destroy`) of the
  /// animation [id] with [args]. [element] is only used by `create` (it is
  /// null for `register`, issued by `AnimationBuilder.build`).
  void command(String id, Object? element, String command, List<Object?> args) {
    if (command == 'register') {
      register(id, args[0]!);
      return;
    }

    if (command == 'create') {
      final options = (args.isNotEmpty ? args[0] as AnimationOptions? : null) ?? _emptyOptions;
      create(id, element!, options);
      return;
    }

    final player = _getPlayer(id);
    switch (command) {
      case 'play':
        player.play();
      case 'pause':
        player.pause();
      case 'reset':
        player.reset();
      case 'restart':
        player.restart();
      case 'finish':
        player.finish();
      case 'init':
        player.init();
      case 'setPosition':
        final position = args[0];
        // Angular: `parseFloat(args[0] as string)`.
        player.setPosition(position is num ? position : jsParseFloat(jsToString(position)));
      case 'destroy':
        destroy(id);
    }
  }
}

void _noop() {}
