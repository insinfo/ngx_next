// Port of angular/packages/animations/browser/testing/src/mock_animation_driver.ts.
import '../../animation_metadata.dart';
import '../../players/animation_player.dart';
import '../render/animation_dom.dart';
import '../render/animation_driver.dart';
import '../render/shared.dart' as shared;
import '../util.dart' show allowPreviousPlayerStylesMerge, camelCaseToDashCase, normalizeKeyframes;

/// An [AnimationDriver] for tests: records the [MockAnimationPlayer]s it
/// creates in [log] instead of animating.
class MockAnimationDriver extends AnimationDriver {
  MockAnimationDriver([AnimationDom? dom]) : dom = dom ?? AnimationDom.platform;

  static List<AnimationPlayer> log = [];

  @override
  final AnimationDom dom;

  @override
  bool validateStyleProperty(String prop) => shared.validateStyleProperty(dom, prop);

  @override
  bool validateAnimatableStyleProperty(String prop) {
    final cssProp = camelCaseToDashCase(prop);
    return shared.validateWebAnimatableStyleProperty(cssProp);
  }

  @override
  bool containsElement(Object elm1, Object elm2) => shared.containsElement(dom, elm1, elm2);

  @override
  Object? getParentElement(Object element) => shared.getParentElement(dom, element);

  @override
  List<Object> query(Object element, String selector, bool multi) => shared.invokeQuery(dom, element, selector, multi);

  @override
  String computeStyle(Object element, String prop, [String? defaultValue]) => defaultValue ?? '';

  @override
  MockAnimationPlayer animate(
    Object element,
    List<StyleDataMap> keyframes,
    num duration,
    num delay, [
    String? easing,
    List<AnimationPlayer> previousPlayers = const [],
    bool? scrubberAccessRequested,
  ]) {
    final player = MockAnimationPlayer(element, keyframes, duration, delay, easing ?? '', previousPlayers);
    log.add(player);
    return player;
  }
}

/// The player created by [MockAnimationDriver].
class MockAnimationPlayer extends NoopAnimationPlayer {
  MockAnimationPlayer(this.element, this.keyframes, this.duration, this.delay, this.easing, this.previousPlayers)
      : super(duration, delay) {
    _keyframes = normalizeKeyframes(keyframes);

    if (allowPreviousPlayerStylesMerge(duration, delay)) {
      for (final player in previousPlayers) {
        if (player is MockAnimationPlayer) {
          final styles = player.currentSnapshot;
          styles.forEach((prop, val) => previousStyles[prop] = val);
        }
      }
    }
  }

  final Object element;
  final List<StyleDataMap> keyframes;
  final num duration;
  final num delay;
  final String easing;
  final List<AnimationPlayer> previousPlayers;

  bool _finished0 = false;
  bool _started0 = false;
  StyleDataMap previousStyles = {};
  List<void Function()> _onInitFns = [];
  StyleDataMap currentSnapshot = {};
  List<StyleDataMap> _keyframes = [];

  /// Internal.
  void onInit(void Function() fn) {
    _onInitFns.add(fn);
  }

  /// Internal.
  @override
  void init() {
    super.init();
    final fns = _onInitFns;
    for (var i = 0, n = fns.length; i < n; i++) {
      fns[i]();
    }
    _onInitFns = [];
  }

  @override
  void reset() {
    super.reset();
    _started0 = false;
  }

  @override
  void finish() {
    super.finish();
    _finished0 = true;
  }

  @override
  void destroy() {
    super.destroy();
    _finished0 = true;
  }

  /// Internal.
  @override
  void triggerMicrotask() {}

  @override
  void play() {
    super.play();
    _started0 = true;
  }

  @override
  bool hasStarted() => _started0;

  @override
  void Function()? get beforeDestroy => _beforeDestroy;

  void _beforeDestroy() {
    final captures = <String, Object>{};

    previousStyles.forEach((prop, val) => captures[prop] = val);

    if (hasStarted()) {
      // when assembling the captured styles, it's important that
      // we build the keyframe styles in the following order:
      // {other styles within keyframes, ... previousStyles }
      for (final kf in _keyframes) {
        kf.forEach((prop, val) {
          if (prop != 'offset') {
            captures[prop] = _finished0 ? val : AUTO_STYLE;
          }
        });
      }
    }

    currentSnapshot = captures;
  }
}
