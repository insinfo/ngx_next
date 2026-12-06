// Port of angular/packages/animations/src/animation_event.ts.

/// An instance of this class is returned as an event parameter when an
/// animation callback is captured for an animation either during the start
/// or done phase.
///
/// ```dart
/// @Component(
///   host: {
///     '[@myAnimationTrigger]': 'someExpression',
///     '(@myAnimationTrigger.start)': 'captureStartEvent(\$event)',
///     '(@myAnimationTrigger.done)': 'captureDoneEvent(\$event)',
///   },
///   animations: [trigger('myAnimationTrigger', [/* ... */])],
/// )
/// ```
///
/// Angular types the states as strings, but at runtime they are the values
/// bound to the trigger (booleans, numbers, ...), so they are `Object?` here.
class AnimationEvent {
  AnimationEvent({
    required this.element,
    required this.triggerName,
    required this.fromState,
    required this.toState,
    required this.phaseName,
    required this.totalTime,
    required this.disabled,
  });

  /// The name of the state from which the animation is triggered.
  final Object? fromState;

  /// The name of the state in which the animation completes.
  final Object? toState;

  /// The time it takes the animation to complete, in milliseconds.
  final num totalTime;

  /// The animation phase in which the callback was invoked, one of "start"
  /// or "done".
  final String phaseName;

  /// The element to which the animation is attached.
  final Object? element;

  /// Internal.
  final String triggerName;

  /// Internal.
  final bool disabled;

  /// Internal: Angular's `event['_data']` expando (the id of the microtask
  /// flush that delivers the event, set by the transition engine and read by
  /// the animation renderer).
  Object? internalData;

  @override
  String toString() => 'AnimationEvent(triggerName: $triggerName, fromState: $fromState, toState: $toState, '
      'phaseName: $phaseName, totalTime: $totalTime, disabled: $disabled)';
}
