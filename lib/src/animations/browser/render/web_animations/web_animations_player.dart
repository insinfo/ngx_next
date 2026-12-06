// Port of angular/packages/animations/browser/src/render/web_animations/web_animations_player.ts.
//
// Browser only (package:web): imported by the browser side of
// `create_driver.dart`, never by platform-neutral code.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../../animation_metadata.dart';
import '../../../players/animation_player.dart';
import '../../util.dart' show computeStyle;
import '../animation_dom.dart';
import '../special_cased_styles.dart';

/// Plays keyframes built by the animation engine with the Web Animations
/// API (`Element.animate`).
class WebAnimationsPlayer extends AnimationPlayer {
  /// [options] holds `duration`, `delay` (ms), `fill` and optionally
  /// `easing`, passed to `Element.animate` as they are. [dom] defaults to
  /// the platform's [AnimationDom] (used to compute styles).
  WebAnimationsPlayer(this.element, this.keyframes, this.options, [this._specialStyles, AnimationDom? dom])
      : _dom = dom ?? AnimationDom.platform,
        _duration = options['duration'] as num,
        _delay = _jsOr0(options['delay']) {
    time = _duration + _delay;
  }

  /// JS `value || 0` for a numeric option.
  static num _jsOr0(Object? value) => value is num && value != 0 && !value.isNaN ? value : 0;

  final AnimationDom _dom;
  final SpecialCasedStyles? _specialStyles;

  List<void Function()> _onDoneFns = [];
  List<void Function()> _onStartFns = [];
  List<void Function()> _onDestroyFns = [];
  final num _duration;
  final num _delay;
  bool _initialized = false;
  bool _finished = false;
  bool _started = false;
  bool _destroyed = false;
  StyleDataMap? _finalKeyframe;

  // Persistent copies of _onStartFns and _onDoneFns, used to reset them in
  // reset() (they are cleared once called).
  final List<void Function()> _originalOnDoneFns = [];
  final List<void Function()> _originalOnStartFns = [];

  /// The animated element (a `web.Element`).
  @override
  final Object element;

  final List<StyleDataMap> keyframes;
  final Map<String, Object> options;

  /// The running Web Animation, once built.
  web.Animation? domPlayer;

  num time = 0;

  @override
  AnimationPlayer? parentPlayer;

  /// The styles of the element when the player was destroyed while running
  /// (see [beforeDestroy]), merged into the next player of the element.
  StyleDataMap currentSnapshot = <String, Object>{};

  void _onFinish() {
    if (!_finished) {
      _finished = true;
      for (final fn in _onDoneFns) {
        fn();
      }
      _onDoneFns = [];
    }
  }

  @override
  void init() {
    if (_buildPlayer() == null) return;
    _preparePlayerBeforeStart();
  }

  web.Animation? _buildPlayer() {
    if (_initialized) return domPlayer;
    _initialized = true;

    final keyframes = this.keyframes;
    final animation = triggerWebAnimation(element, keyframes, options);
    if (animation == null) {
      _onFinish();
      return null;
    }

    domPlayer = animation;
    _finalKeyframe = keyframes.isNotEmpty ? keyframes[keyframes.length - 1] : <String, Object>{};
    final onFinish = ((web.Event _) => _onFinish()).toJS;
    animation.addEventListener('finish', onFinish);
    // The `finish` listener captures this player: remove it once the player
    // is destroyed so it can be garbage collected.
    onDestroy(() => animation.removeEventListener('finish', onFinish));
    return animation;
  }

  void _preparePlayerBeforeStart() {
    // Keeps the player from animating right away.
    if (_delay != 0) {
      _resetDomPlayerState();
    } else {
      domPlayer?.pause();
    }
  }

  static JSArray<JSObject> _convertKeyframesToObject(List<StyleDataMap> keyframes) {
    final kfs = <JSObject>[];
    for (final frame in keyframes) {
      kfs.add(_toJsObject(frame));
    }
    return kfs.toJS;
  }

  static JSObject _toJsObject(Map<String, Object> values) {
    final obj = JSObject();
    values.forEach((key, value) => obj.setProperty(key.toJS, _toJsValue(value)));
    return obj;
  }

  static JSAny _toJsValue(Object value) {
    if (value is num) return value.toJS;
    if (value is String) return value.toJS;
    if (value is bool) return value.toJS;
    return value.toString().toJS;
  }

  /// Starts the Web Animation of [element] (Angular's internal
  /// `_triggerWebAnimation`). Null when `Element.animate` throws (Firefox)
  /// or returns null (Chromium) in some conditions
  /// (https://github.com/angular/angular/issues/64486).
  web.Animation? triggerWebAnimation(Object element, List<StyleDataMap> keyframes, Map<String, Object> options) {
    final keyframesObject = _convertKeyframesToObject(keyframes);
    try {
      // Called dynamically: the result may be null despite the typings.
      final result =
          (element as JSObject).callMethod<JSObject?>('animate'.toJS, keyframesObject, _toJsObject(options));
      return result == null ? null : result as web.Animation;
    } on Object {
      return null;
    }
  }

  @override
  void onStart(void Function() fn) {
    _originalOnStartFns.add(fn);
    _onStartFns.add(fn);
  }

  @override
  void onDone(void Function() fn) {
    _originalOnDoneFns.add(fn);
    _onDoneFns.add(fn);
  }

  @override
  void onDestroy(void Function() fn) {
    _onDestroyFns.add(fn);
  }

  @override
  void play() {
    final player = _buildPlayer();
    if (player == null) return;
    if (!hasStarted()) {
      for (final fn in _onStartFns) {
        fn();
      }
      _onStartFns = [];
      _started = true;
      _specialStyles?.start();
    }
    player.play();
  }

  @override
  void pause() {
    init();
    domPlayer?.pause();
  }

  @override
  void finish() {
    init();
    final player = domPlayer;
    if (player == null) return;
    _specialStyles?.finish();
    _onFinish();
    player.finish();
  }

  @override
  void reset() {
    _resetDomPlayerState();
    _destroyed = false;
    _finished = false;
    _started = false;
    // Angular aliases the original lists (not a copy).
    _onStartFns = _originalOnStartFns;
    _onDoneFns = _originalOnDoneFns;
  }

  void _resetDomPlayerState() {
    domPlayer?.cancel();
  }

  @override
  void restart() {
    reset();
    play();
  }

  @override
  bool hasStarted() => _started;

  @override
  void destroy() {
    if (!_destroyed) {
      _destroyed = true;
      _resetDomPlayerState();
      _onFinish();
      _specialStyles?.destroy();
      for (final fn in _onDestroyFns) {
        fn();
      }
      _onDestroyFns = [];
    }
  }

  @override
  void setPosition(num p) {
    if (domPlayer == null) init();
    domPlayer?.currentTime = (p * time).toJS;
  }

  @override
  num getPosition() {
    final player = domPlayer;
    if (player == null) return _initialized ? 1 : 0;
    return _currentTimeMs(player.currentTime) / time;
  }

  /// JS `+(currentTime ?? 0)`: a number, or a `CSSNumericValue` (scroll
  /// driven animations) converted through its string form.
  static num _currentTimeMs(JSAny? currentTime) {
    if (currentTime == null) return 0;
    if (currentTime.typeofEquals('number')) return (currentTime as JSNumber).toDartDouble;
    return num.tryParse(currentTime.toString()) ?? double.nan;
  }

  @override
  num get totalTime => _delay + _duration;

  @override
  void Function()? get beforeDestroy => _beforeDestroy;

  void _beforeDestroy() {
    final styles = <String, Object>{};
    if (hasStarted()) {
      // play() was called, so _finalKeyframe was initialized.
      final finalKeyframe = _finalKeyframe!;
      finalKeyframe.forEach((prop, val) {
        if (prop != 'offset') {
          styles[prop] = _finished ? val : computeStyle(_dom, element, prop);
        }
      });
    }
    currentSnapshot = styles;
  }

  @override
  void triggerCallback(String phaseName) {
    final methods = phaseName == 'start' ? _onStartFns : _onDoneFns;
    for (var i = 0; i < methods.length; i++) {
      methods[i]();
    }
    methods.length = 0;
  }
}
