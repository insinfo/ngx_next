// Port of angular/packages/animations/src/players/animation_player.ts.
import 'dart:async';

/// Provides programmatic control of a reusable animation sequence, built
/// using the `AnimationBuilder.build()` method which returns an
/// `AnimationFactory`, whose `create()` method instantiates and initializes
/// this interface.
///
/// Angular's optional members become concrete members with neutral defaults
/// (callers drop the existence checks): [beforeDestroy] is null,
/// [triggerCallback] does nothing and [disabled] is false.
abstract class AnimationPlayer {
  /// Provides a callback to invoke when the animation finishes.
  void onDone(void Function() fn);

  /// Provides a callback to invoke when the animation starts.
  void onStart(void Function() fn);

  /// Provides a callback to invoke after the animation is destroyed.
  void onDestroy(void Function() fn);

  /// Initializes the animation.
  void init();

  /// Reports whether the animation has started.
  bool hasStarted();

  /// Runs the animation, invoking the `onStart()` callback.
  void play();

  /// Pauses the animation.
  void pause();

  /// Restarts the paused animation.
  void restart();

  /// Ends the animation, invoking the `onDone()` callback.
  void finish();

  /// Destroys the animation, after invoking the `beforeDestroy()` callback.
  /// Calls the `onDestroy()` callback when destruction is completed.
  void destroy();

  /// Resets the animation to its initial state.
  void reset();

  /// Sets the position of the animation ([position] is a fractional value,
  /// representing the progress through the animation).
  void setPosition(num position);

  /// Reports the current position of the animation, as a fractional value.
  num getPosition();

  /// The parent of this player, if any.
  abstract AnimationPlayer? parentPlayer;

  /// The total run time of the animation, in milliseconds.
  num get totalTime;

  /// Provides a callback to invoke before the animation is destroyed (null
  /// when the player has none).
  void Function()? get beforeDestroy => null;

  /// Internal: invokes the callbacks of [phaseName] (`'start'` or `'done'`).
  void triggerCallback(String phaseName) {}

  /// Internal.
  bool disabled = false;

  /// Internal: the element animated by the player, or null. Angular's
  /// `AnimationPlayer` has no `element`, but the transition engine reads
  /// `player.element` (through `any`) of the players built by the
  /// Mock/WebAnimations drivers to pass the previous players of an element
  /// to its next animation; those players override this getter.
  Object? get element => null;
}

/// An empty programmatic controller for reusable animations. Used internally
/// when animations are disabled, to avoid checking for the null case when an
/// animation player is expected.
class NoopAnimationPlayer extends AnimationPlayer {
  NoopAnimationPlayer([num duration = 0, num delay = 0]) : totalTime = duration + delay;

  List<void Function()> _onDoneFns = [];
  List<void Function()> _onStartFns = [];
  List<void Function()> _onDestroyFns = [];
  final List<void Function()> _originalOnDoneFns = [];
  final List<void Function()> _originalOnStartFns = [];
  bool _started = false;
  bool _destroyed = false;
  bool _finished = false;
  num _position = 0;

  @override
  AnimationPlayer? parentPlayer;

  @override
  final num totalTime;

  void _onFinish() {
    if (!_finished) {
      _finished = true;
      final fns = _onDoneFns;
      for (var i = 0, n = fns.length; i < n; i++) {
        fns[i]();
      }
      _onDoneFns = [];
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
  bool hasStarted() => _started;

  @override
  void init() {}

  @override
  void play() {
    if (!hasStarted()) {
      _onStart();
      triggerMicrotask();
    }
    _started = true;
  }

  /// Internal: schedules the finish of the animation on the next microtask.
  void triggerMicrotask() {
    scheduleMicrotask(_onFinish);
  }

  void _onStart() {
    final fns = _onStartFns;
    for (var i = 0, n = fns.length; i < n; i++) {
      fns[i]();
    }
    _onStartFns = [];
  }

  @override
  void pause() {}

  @override
  void restart() {}

  @override
  void finish() {
    _onFinish();
  }

  @override
  void destroy() {
    if (!_destroyed) {
      _destroyed = true;
      if (!hasStarted()) {
        _onStart();
      }
      finish();
      final fns = _onDestroyFns;
      for (var i = 0, n = fns.length; i < n; i++) {
        fns[i]();
      }
      _onDestroyFns = [];
    }
  }

  @override
  void reset() {
    _started = false;
    _finished = false;
    // Angular aliases the original lists (not a copy).
    _onStartFns = _originalOnStartFns;
    _onDoneFns = _originalOnDoneFns;
  }

  @override
  void setPosition(num position) {
    _position = _hasTotalTime ? position * totalTime : 1;
  }

  @override
  num getPosition() => _hasTotalTime ? _position / totalTime : 1;

  // JS truthiness of `this.totalTime`.
  bool get _hasTotalTime => totalTime != 0 && !totalTime.isNaN;

  @override
  void triggerCallback(String phaseName) {
    final methods = phaseName == 'start' ? _onStartFns : _onDoneFns;
    for (var i = 0, n = methods.length; i < n; i++) {
      methods[i]();
    }
    methods.length = 0;
  }
}
