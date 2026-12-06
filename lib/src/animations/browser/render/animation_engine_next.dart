// Port of angular/packages/animations/browser/src/render/animation_engine_next.ts.
import '../../../core/view/view.dart' show ngDevModeEnabled;
import '../../animation_event.dart';
import '../../animation_metadata.dart';
import '../../errors.dart';
import '../../players/animation_player.dart';
import '../dsl/animation_ast.dart';
import '../dsl/animation_ast_builder.dart';
import '../dsl/animation_trigger.dart';
import '../dsl/style_normalization/animation_style_normalizer.dart';
import '../error_helpers.dart';
import '../warning_helpers.dart';
import 'animation_dom.dart';
import 'animation_driver.dart';
import 'shared.dart';
import 'timeline_animation_engine.dart';
import 'transition_animation_engine.dart';

/// The animation engine used by the animation renderer: `[@trigger]`
/// transitions (TransitionAnimationEngine) and `@@id:command` timeline
/// commands of `AnimationBuilder` (TimelineAnimationEngine).
///
/// Elements are opaque platform nodes; the removal `context` is whatever the
/// renderer passes to [onRemove]/[destroy] (Angular's delegate `Renderer2`)
/// and is handed back to [onRemovalComplete].
class AnimationEngine {
  /// [doc] is the platform document (its body bounds the animated tree).
  AnimationEngine(Object doc, this._driver, this._normalizer) {
    final body = _driver.dom.bodyOf(doc);
    _transitionEngine = TransitionAnimationEngine(body, _driver, _normalizer);
    _timelineEngine = TimelineAnimationEngine(body, _driver, _normalizer);

    _transitionEngine.onRemovalComplete = (Object element, Object? context) => onRemovalComplete(element, context);
  }

  late final TransitionAnimationEngine _transitionEngine;
  late final TimelineAnimationEngine _timelineEngine;

  final Map<String, AnimationTrigger> _triggerCache = {};

  final AnimationDriver _driver;
  final AnimationStyleNormalizer _normalizer;

  /// ngx addition: the node operations of the driver's platform (the
  /// renderers resolve `'body'` listener targets with it).
  AnimationDom get dom => _driver.dom;

  /// This method is designed to be overridden by the code that uses this
  /// engine.
  void Function(Object element, Object? context) onRemovalComplete = _noopRemovalComplete;

  void registerTrigger(
    String componentId,
    String namespaceId,
    Object hostElement,
    String name,
    AnimationTriggerMetadata metadata,
  ) {
    final cacheKey = '$componentId-$name';
    var trigger = _triggerCache[cacheKey];
    if (trigger == null) {
      final errors = <RuntimeError>[];
      final warnings = <String>[];
      final ast = buildAnimationAst(_driver, metadata, errors, warnings) as TriggerAst;
      if (errors.isNotEmpty) {
        throw triggerBuildFailed(name, errors);
      }
      if (ngDevModeEnabled) {
        if (warnings.isNotEmpty) {
          warnTriggerBuild(name, warnings);
        }
      }
      trigger = buildTrigger(name, ast, _normalizer);
      _triggerCache[cacheKey] = trigger;
    }
    _transitionEngine.registerTrigger(namespaceId, name, trigger);
  }

  void register(String namespaceId, Object hostElement) {
    _transitionEngine.register(namespaceId, hostElement);
  }

  void destroy(String namespaceId, Object? context) {
    _transitionEngine.destroy(namespaceId, context);
  }

  void onInsert(String namespaceId, Object element, Object? parent, bool insertBefore) {
    _transitionEngine.insertNode(namespaceId, element, parent, insertBefore);
  }

  void onRemove(String namespaceId, Object element, Object? context) {
    _transitionEngine.removeNode(namespaceId, element, context);
  }

  void disableAnimations(Object element, bool disable) {
    _transitionEngine.markElementAsDisabled(element, disable);
  }

  /// Sets the trigger [property] (`'trigger'` of `[@trigger]`) of [element]
  /// to [value], or runs a timeline command (`'@id:command'`, [value] being
  /// the `List` of its arguments; [element] is null for `register`, which
  /// `AnimationBuilder.build` issues without an element).
  void process(String namespaceId, Object? element, String property, Object? value) {
    if (property.startsWith('@')) {
      final (id, action) = parseTimelineCommand(property);
      final args = value as List<Object?>;
      _timelineEngine.command(id, element, action, args);
    } else {
      _transitionEngine.trigger(namespaceId, element, property, value);
    }
  }

  void Function() listen(
    String namespaceId,
    Object element,
    String eventName,
    String eventPhase,
    void Function(AnimationEvent? event) callback,
  ) {
    // @@listen
    if (eventName.startsWith('@')) {
      final (id, action) = parseTimelineCommand(eventName);
      return _timelineEngine.listen(id, element, action, callback);
    }
    return _transitionEngine.listen(namespaceId, element, eventName, eventPhase, callback);
  }

  void flush([int microtaskId = -1]) {
    _transitionEngine.flush(microtaskId);
  }

  List<AnimationPlayer> get players => [..._transitionEngine.players, ..._timelineEngine.players];

  Future<void> whenRenderingDone() => _transitionEngine.whenRenderingDone();

  void afterFlushAnimationsDone(void Function() cb) {
    _transitionEngine.afterFlushAnimationsDone(cb);
  }
}

void _noopRemovalComplete(Object element, Object? context) {}
