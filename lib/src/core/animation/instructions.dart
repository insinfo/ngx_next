// Port of angular/packages/core/src/render3/instructions/animation.ts: the
// `animate.enter` / `animate.leave` instructions (`ɵɵanimateEnter`,
// `ɵɵanimateEnterListener`, `ɵɵanimateLeave`, `ɵɵanimateLeaveListener`).
//
// Generated code calls them in the creation pass right after creating the
// element (Angular inserts them after the element instruction), and in the
// `create` hook of host bindings. Values bound with `[animate.enter]` are
// passed as functions, evaluated when the animation runs.
import 'dart:async';

import '../render/renderer.dart';
import '../view/view.dart';
import '../zone/ng_zone.dart' show NgZone;
import 'interfaces.dart';
import 'longest_animation.dart';
import 'node_animations.dart';
import 'platform.dart';
import 'queue.dart';
import 'utils.dart';

AnimationQueue _queueOf(View view) => view.injector.get<AnimationQueue>(ANIMATION_QUEUE);

NgZone? _zoneOf(View view) => view.injector.get<NgZone?>(NgZone, optional: true);

R _outside<R>(NgZone? zone, R Function() fn) => zone == null ? fn() : zone.runOutsideAngular(fn);

/// `animate.enter="classes"` / `[animate.enter]="expr"` on [element], a node
/// of [view]. [value] is a string of classes, a list of classes, or a
/// function returning one of them.
void animateEnter(View view, Object element, Object? value) {
  final queue = _queueOf(view);
  final platform = queue.platform;
  if (!platform.supported) return;
  if (ngDevModeEnabled) assertAnimationTypes(value, 'animate.enter');
  if (areAnimationsDisabled(view)) return;
  // TODO(hydration): skip nodes being hydrated (`isHydratingNode`) once
  // non-destructive hydration is ported.
  // The zone is captured eagerly: the animation runs later from the queue,
  // when the view's injector may be destroyed.
  final ngZone = _zoneOf(view);
  enableAnimationRuntimeSupport();
  (getViewEnterAnimations(view)[element] ??= EnterNodeAnimations())
      .animateFns
      .add(() => _runEnterAnimation(view, element, value, ngZone, platform));
  initializeAnimationQueueScheduler(queue);
  // Nodes outside of control flow are queued here (nodes inserted by
  // containers are queued again on insertion, deduplicated by the queue).
  queueEnterAnimations(queue, getViewEnterAnimations(view));
}

void _runEnterAnimation(View view, Object nativeElement, Object? value, NgZone? ngZone, NativeAnimationPlatform platform) {
  if (ngDevModeEnabled) assertElementNodes(platform, nativeElement, 'animate.enter');
  final renderer = view.renderer;
  // Resolves functions bound with `[animate.enter]`.
  final activeClasses = getClassListFromValue(value);
  final cleanupFns = <void Function()>[];
  var hasCompleted = false;

  // When the longest animation ends, all the classes are removed.
  void handleEnterAnimationEnd(NativeAnimationEvent event) {
    // Ignore events bubbling from child elements.
    if (!platform.isSameNode(event.target, nativeElement)) return;
    if (isLongestAnimation(platform, event, nativeElement)) hasCompleted = true;
    _enterAnimationEnd(platform, event, nativeElement, renderer);
  }

  // With several animations on the element, the end of the longest one
  // completes the enter animation.
  void handleEnterAnimationStart(NativeAnimationEvent event) {
    if (!platform.isSameNode(event.target, nativeElement)) return;
    final eventName = event.isAnimationEvent ? 'animationend' : 'transitionend';
    _outside(ngZone, () => platform.listen(nativeElement, eventName, handleEnterAnimationEnd));
  }

  // Listeners are only needed when there are classes to apply.
  if (activeClasses != null && activeClasses.isNotEmpty) {
    _outside(ngZone, () {
      cleanupFns
        ..add(platform.listen(nativeElement, 'animationstart', handleEnterAnimationStart))
        ..add(platform.listen(nativeElement, 'transitionstart', handleEnterAnimationStart));
    });
    trackEnterClasses(platform, nativeElement, activeClasses, cleanupFns);
    addClasses(renderer, nativeElement, activeClasses);
    // When the classes add no animation (e.g. prevented by selector
    // specificity), they are removed right away.
    _outside(ngZone, () {
      platform.requestAnimationFrame(() {
        if (hasCompleted) return;
        determineLongestAnimation(platform, nativeElement);
        if (platform.stateOf(nativeElement)?.longest == null) {
          removeClasses(renderer, nativeElement, activeClasses);
          cleanupEnterClassData(platform, nativeElement);
        }
      });
    });
  }
}

void _enterAnimationEnd(
    NativeAnimationPlatform platform, NativeAnimationEvent event, Object nativeElement, Renderer renderer) {
  final classList = platform.stateOf(nativeElement)?.enterClassList;
  if (!platform.isSameNode(event.target, nativeElement) || classList == null) return;
  if (isLongestAnimation(platform, event, nativeElement)) {
    // The longest animation ended: the event must not affect animations of
    // other elements further up.
    event.stopPropagation();
    removeClasses(renderer, nativeElement, classList);
    cleanupEnterClassData(platform, nativeElement);
  }
}

/// `(animate.enter)="fn($event)"` on [element], a node of [view].
void animateEnterListener(View view, Object element, AnimationFunction value) {
  final queue = _queueOf(view);
  final platform = queue.platform;
  if (!platform.supported) return;
  if (areAnimationsDisabled(view)) return;
  // TODO(hydration): skip nodes being hydrated (`isHydratingNode`).
  enableAnimationRuntimeSupport();
  (getViewEnterAnimations(view)[element] ??= EnterNodeAnimations()).animateFns.add(() {
    if (ngDevModeEnabled) assertElementNodes(platform, element, 'animate.enter');
    value(AnimationCallbackEvent(element, noOpAnimationComplete));
  });
  initializeAnimationQueueScheduler(queue);
  queueEnterAnimations(queue, getViewEnterAnimations(view));
}

/// `animate.leave="classes"` / `[animate.leave]="expr"` on [element], a node
/// of [view]; [nodeKey] identifies the template node (unique per element of
/// a template).
void animateLeave(View view, Object element, Object nodeKey, Object? value) {
  final queue = _queueOf(view);
  final platform = queue.platform;
  if (!platform.supported) return;
  if (ngDevModeEnabled) assertAnimationTypes(value, 'animate.leave');
  if (areAnimationsDisabled(view)) return;
  final ngZone = _zoneOf(view);
  enableAnimationRuntimeSupport();
  enableViewDetachAnimationsSupport();
  setLeaveNodeKey(view, element, nodeKey);
  (getViewLeaveAnimations(view)[element] ??= LeaveNodeAnimations())
      .animateFns
      .add(() => _runLeaveAnimations(view, element, nodeKey, value, ngZone, platform));
  initializeAnimationQueueScheduler(queue);
}

LeaveAnimationRun _run() {
  final completer = Completer<void>();
  return LeaveAnimationRun(completer.future, () {
    if (!completer.isCompleted) completer.complete();
  });
}

LeaveAnimationRun _runLeaveAnimations(
    View view, Object nativeElement, Object nodeKey, Object? value, NgZone? ngZone, NativeAnimationPlatform platform) {
  final run = _run();
  if (ngDevModeEnabled) assertElementNodes(platform, nativeElement, 'animate.leave');
  final activeClasses = getClassListFromValue(value);
  if (activeClasses != null && activeClasses.isNotEmpty) {
    allLeavingAnimations.add(view);
    (getViewLeaveAnimations(view)[nativeElement]!.resolvers ??= []).add(run.resolve);
    _animateLeaveClassRunner(nativeElement, nodeKey, view, activeClasses, ngZone, platform);
  } else {
    run.resolve();
  }
  return run;
}

/// Adds the classes animating an element leaving the DOM; once the longest
/// animation finished, resolves the leave animation (which removes it).
void _animateLeaveClassRunner(Object el, Object nodeKey, View view, List<String> classList, NgZone? ngZone,
    NativeAnimationPlatform platform) {
  final renderer = view.renderer;
  cancelAnimationsIfRunning(platform, el, renderer);
  final cleanupFns = <void Function()>[];
  final componentResolvers = getViewLeaveAnimations(view)[el]?.resolvers;
  void Function()? clearFallback;
  var hasCompleted = false;

  void handleOutAnimationEnd(NativeAnimationEvent event) {
    // The fallback event has no target.
    if (!platform.isSameNode(event.target, el) && event.type != 'animation-fallback') return;
    if (event.type == 'animation-fallback' || event.cancel || isLongestAnimation(platform, event, el)) {
      hasCompleted = true;
      clearFallback?.call();
      // The longest animation ended: do not let the event affect other
      // animations further up.
      if (event.type != 'animation-fallback') event.stopPropagation();
      platform.stateOf(el)?.longest = null;
      clearLeavingNodes(platform, nodeKey, el);
      removeClasses(renderer, el, classList);
      cleanupAfterLeaveAnimations(componentResolvers, cleanupFns);
      clearViewNodeAnimationResolvers(view, el);
    }
  }

  _outside(ngZone, () {
    cleanupFns
      ..add(platform.listen(el, 'animationend', handleOutAnimationEnd))
      ..add(platform.listen(el, 'transitionend', handleOutAnimationEnd));
  });
  trackLeavingNodes(platform, nodeKey, el);
  addClasses(renderer, el, classList);
  // Make the browser register the class addition and start the transition.
  platform.forceReflow(el);
  // When the classes add no animation, the element is removed right away.
  _outside(ngZone, () {
    platform.requestAnimationFrame(() {
      if (hasCompleted) return;
      determineLongestAnimation(platform, el);
      final longest = platform.stateOf(el)?.longest;
      if (longest == null) {
        clearLeavingNodes(platform, nodeKey, el);
        removeClasses(renderer, el, classList);
        cleanupAfterLeaveAnimations(componentResolvers, cleanupFns);
        clearViewNodeAnimationResolvers(view, el);
      } else {
        // Fallback cleanup if the browser drops the end event (off-screen
        // optimizations or rapid DOM teardown).
        final clear = clearFallback = platform.setTimeout((longest.duration + 50).ceil(),
            () => handleOutAnimationEnd(SimpleNativeAnimationEvent('animation-fallback')));
        cleanupFns.add(clear);
      }
    });
  });
}

/// `(animate.leave)="fn($event)"` on [element], a node of [view]: [value]
/// animates the element and calls `event.animationComplete()` when done.
void animateLeaveListener(View view, Object element, Object nodeKey, AnimationFunction value) {
  final queue = _queueOf(view);
  final platform = queue.platform;
  if (!platform.supported) return;
  // Even with animations disabled, the element is registered so removal
  // still goes through the function (tests can handle removal).
  final ngZone = _zoneOf(view);
  final maxAnimationTimeout = view.injector.get<int?>(MAX_ANIMATION_TIMEOUT, optional: true) ?? 4000;
  enableAnimationRuntimeSupport();
  enableViewDetachAnimationsSupport();
  setLeaveNodeKey(view, element, nodeKey);
  (getViewLeaveAnimations(view)[element] ??= LeaveNodeAnimations()).animateFns.add(
      () => _runLeaveAnimationFunction(view, element, nodeKey, value, ngZone, maxAnimationTimeout, platform));
  initializeAnimationQueueScheduler(queue);
}

LeaveAnimationRun _runLeaveAnimationFunction(View view, Object nativeElement, Object nodeKey, AnimationFunction value,
    NgZone? ngZone, int maxAnimationTimeout, NativeAnimationPlatform platform) {
  final run = _run();
  if (ngDevModeEnabled) assertElementNodes(platform, nativeElement, 'animate.leave');
  final cleanupFns = <void Function()>[];
  final animationsDisabled = areAnimationsDisabled(view);
  allLeavingAnimations.add(view);
  final resolvers = getViewLeaveAnimations(view)[nativeElement]!.resolvers ??= [];
  resolvers.add(run.resolve);
  if (animationsDisabled) {
    leaveAnimationFunctionCleanup(platform, view, nodeKey, nativeElement, resolvers, cleanupFns);
  } else {
    final clearTimeout = platform.setTimeout(maxAnimationTimeout,
        () => leaveAnimationFunctionCleanup(platform, view, nodeKey, nativeElement, resolvers, cleanupFns));
    final event = AnimationCallbackEvent(nativeElement, () {
      leaveAnimationFunctionCleanup(platform, view, nodeKey, nativeElement, resolvers, cleanupFns);
      clearTimeout();
    });
    trackLeavingNodes(platform, nodeKey, nativeElement);
    _outside(ngZone, () {
      cleanupFns.add(platform.listen(nativeElement, 'animationend', (_) {
        leaveAnimationFunctionCleanup(platform, view, nodeKey, nativeElement, resolvers, cleanupFns);
        clearTimeout();
      }, once: true));
    });
    value(event);
  }
  return run;
}
