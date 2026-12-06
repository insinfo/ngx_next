// Port of angular/packages/core/src/animation/queue.ts.
//
// ignore_for_file: constant_identifier_names
import '../application_ref.dart' show ApplicationRef, PLATFORM_ID, afterNextRender;
import '../di/injector.dart';
import '../view/change_detection_scheduler.dart' show NotificationSource;
import 'interfaces.dart';
import 'platform.dart';

/// The queue of all animations of an application, run after the next
/// render (Angular's `AnimationQueue`).
class AnimationQueue {
  AnimationQueue(this.injector, this.platform);

  /// Pending animation functions, in insertion order, deduplicated.
  final Set<void Function()> queue = <void Function()>{};
  bool isScheduled = false;

  /// Angular's `scheduler`: set by the first animate instruction
  /// ([initializeAnimationQueueScheduler]).
  bool schedulerEnabled = false;

  /// The root injector.
  final EnvironmentInjector injector;

  /// The platform services (resolved once per application).
  final NativeAnimationPlatform platform;
}

/// The application's [AnimationQueue] (Angular's `ANIMATION_QUEUE`).
const InjectionToken<AnimationQueue> ANIMATION_QUEUE =
    InjectionToken<AnimationQueue>('AnimationQueue', factory: _createAnimationQueue);

AnimationQueue _createAnimationQueue() {
  final injector = inject<EnvironmentInjector>(EnvironmentInjector);
  final provided = inject<NativeAnimationPlatform?>(NativeAnimationPlatform, optional: true);
  // Animations never run on the server (Angular's `ngServerMode`).
  final server = inject<String?>(PLATFORM_ID, optional: true) == 'server';
  final platform =
      provided ?? (server ? const UnsupportedNativeAnimationPlatform() : NativeAnimationPlatform.platform());
  final queue = AnimationQueue(injector, platform);
  injector.onDestroy(queue.queue.clear);
  return queue;
}

void addToAnimationQueue(AnimationQueue animationQueue, List<void Function()> animationFns,
    [ViewAnimationData? animationData]) {
  for (final animateFn in animationFns) {
    animationQueue.queue.add(animateFn);
    // A detached node keeps track of its queued functions, to remove them
    // from the queue if the view is re-attached before the queue runs.
    animationData?.detachedLeaveAnimationFns?.add(animateFn);
  }
  if (animationQueue.schedulerEnabled) scheduleAnimationQueue(animationQueue);
}

void removeAnimationsFromQueue(AnimationQueue animationQueue, Iterable<void Function()> animationFns) {
  for (final animateFn in animationFns) {
    animationQueue.queue.remove(animateFn);
  }
}

void removeFromAnimationQueue(AnimationQueue animationQueue, ViewAnimationData animationData) {
  final fns = animationData.detachedLeaveAnimationFns;
  if (fns != null) {
    for (final fn in fns) {
      animationQueue.queue.remove(fn);
    }
    animationData.detachedLeaveAnimationFns = null;
  }
}

void scheduleAnimationQueue(AnimationQueue animationQueue) {
  // Only schedule the animation queue if it hasn't already been scheduled.
  if (animationQueue.isScheduled) return;
  final injector = animationQueue.injector;
  if (injector.destroyed) return;
  afterNextRender(() {
    animationQueue.isScheduled = false;
    // Like iterating a JS Set: functions queued while running also run.
    final queue = animationQueue.queue;
    while (queue.isNotEmpty) {
      final animateFn = queue.first;
      queue.remove(animateFn);
      animateFn();
    }
  }, injector: injector);
  animationQueue.isScheduled = true;
  // Make sure a render happens (Angular's afterNextRender notifies the
  // scheduler with `RenderHook`).
  injector.get<ApplicationRef?>(ApplicationRef, optional: true)?.scheduler.notify(NotificationSource.renderHook);
}

void initializeAnimationQueueScheduler(AnimationQueue animationQueue) {
  animationQueue.schedulerEnabled = true;
  scheduleAnimationQueue(animationQueue);
}

void queueEnterAnimations(AnimationQueue queue, Map<Object, EnterNodeAnimations> enterAnimations) {
  for (final nodeAnimations in enterAnimations.values) {
    addToAnimationQueue(queue, nodeAnimations.animateFns);
  }
}
