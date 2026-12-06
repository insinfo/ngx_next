// Port of angular/packages/core/src/animation/interfaces.ts: the
// `animate.enter` / `animate.leave` tokens and data structures.
//
// ignore_for_file: constant_identifier_names
import '../di/injector.dart';

/// A DI token that enables or disables all enter and leave animations.
const InjectionToken<bool> ANIMATIONS_DISABLED =
    InjectionToken<bool>('AnimationsDisabled', factory: _animationsDisabledDefault);

bool _animationsDisabledDefault() => false;

/// The event of `(animate.enter)` / `(animate.leave)` callbacks (Angular's
/// `AnimationCallbackEvent`): the animated element and the function to call
/// once a leave animation completed (the element is removed then).
class AnimationCallbackEvent {
  AnimationCallbackEvent(this.target, this.animationComplete);

  /// The animated element (a `web.Element` in the browser).
  final Object target;

  /// Signals the end of the animation: for `(animate.leave)`, the element
  /// is removed from the DOM.
  final void Function() animationComplete;
}

/// A DI token that configures the maximum animation timeout before element
/// removal (ms). Mirrors Chrome's cross document navigation view transition
/// timeout; prevents forgetting to call `animationComplete` from blocking
/// removal forever. Also serves as a delay for when stylesheets are pruned.
const InjectionToken<int> MAX_ANIMATION_TIMEOUT =
    InjectionToken<int>('MaxAnimationTimeout', factory: _maxAnimationTimeoutDefault);

const int _maxAnimationTimeoutDefault_ = 4000;
int _maxAnimationTimeoutDefault() => _maxAnimationTimeoutDefault_;

/// `(animate.enter)` / `(animate.leave)` handlers (Angular's
/// `AnimationFunction`).
typedef AnimationFunction = void Function(AnimationCallbackEvent event);

typedef RunEnterAnimationFn = void Function();

/// Starts a leave animation; returns its completion (Angular's
/// `{promise, resolve}`).
typedef RunLeaveAnimationFn = LeaveAnimationRun Function();

/// A running leave animation: [future] completes when [resolve] is called.
class LeaveAnimationRun {
  LeaveAnimationRun(this.future, this.resolve);
  final Future<void> future;
  final void Function() resolve;
}

/// The longest animation or transition of an element.
class LongestAnimation {
  LongestAnimation(this.animationName, this.propertyName, this.duration);
  String? animationName;
  String? propertyName;
  num duration;
}

class EnterNodeAnimations {
  final List<RunEnterAnimationFn> animateFns = [];
  List<void Function()>? resolvers;
}

class LeaveNodeAnimations {
  final List<RunLeaveAnimationFn> animateFns = [];
  List<void Function()>? resolvers;
}

/// The animations of the nodes of a view (Angular's `LView[ANIMATIONS]`).
/// Nodes are identified by their native element (Angular: the TNode index).
class ViewAnimationData {
  /// Enter animations of nodes of the view.
  Map<Object, EnterNodeAnimations>? enter;

  /// Leave animations of nodes of the view.
  Map<Object, LeaveNodeAnimations>? leave;

  /// The template node keys of the nodes with leave animations (Angular
  /// identifies template nodes by their TNode; generated code passes one
  /// identity key per template element).
  Map<Object, Object>? leaveNodeKeys;

  /// Leave animations running for the view.
  Future<void>? running;

  /// Animation functions queued for this view while it is detached, to be
  /// removed from the animation queue if the view is attached again before
  /// the queue runs (views moved or swapped by `@for` reconciliation).
  List<void Function()>? detachedLeaveAnimationFns;
}

/// The class, class list, or a function returning the class or class list
/// bound to an animate instruction (Angular's `AnimationClassValue`):
/// `String`, `List<String>`, `Object? Function()` or null.
typedef AnimationClassValue = Object?;

/// A DI token that indicates which animations module has been loaded:
/// `'BrowserAnimations'` (`provideAnimations()`) or `'NoopAnimations'`
/// (`provideNoopAnimations()`, or `provideAnimations()` on the server).
/// Not provided without animations.
const InjectionToken<String> ANIMATION_MODULE_TYPE = InjectionToken<String>('AnimationModuleType');
