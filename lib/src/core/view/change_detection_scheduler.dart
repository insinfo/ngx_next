// Port of angular/packages/core/src/change_detection/scheduling/
// zoneless_scheduling.ts + zoneless_scheduling_impl.ts and
// pending_tasks.ts. Zoneless by default; hybrid with an NgZone
// (zone/ng_zone_scheduling.dart).
import 'dart:async';

import '../../common/errors.dart' show RuntimeError;
import '../di/injector.dart' show DestroyRef, InjectionToken, OnDestroy;
import '../zone/ng_zone.dart';
import 'view.dart' show ErrorHandler, ngDevModeEnabled;

enum NotificationSource {
  markAncestorsForTraversal,
  setInput,
  deferBlockStateUpdate,
  debugApplyChanges,
  markForCheck,
  listener,
  customElement,
  renderHook,
  viewAttached,
  viewDetachedFromDom,
  asyncAnimationsLoaded,
  pendingTaskRemoved,
  rootEffect,
  viewEffect,
  signal,
}

/// Receives notifications that the application needs to be synchronized.
abstract class ChangeDetectionScheduler {
  void notify(NotificationSource source);
  bool get runningTick;
}

/// Tracks pending asynchronous work (HTTP requests, timers registered by
/// the app, scheduled ticks). SSR waits for it to drain before serializing.
/// Port of `PendingTasksInternal`; applications use [PendingTasks].
class PendingTasksInternal implements OnDestroy {
  int _taskId = 0;
  bool _destroyed = false;

  /// Records the open tasks (see `provideStabilityDebugging`).
  DebugTaskTracker? debugTracker;
  final Set<int> _pending = {};
  final List<Completer<void>> _stableWaiters = [];

  /// Whether a task is pending (never, once destroyed).
  bool get hasPendingTasks => !_destroyed && _pending.isNotEmpty;

  /// Whether the task [id] is still pending.
  bool has(int id) => _pending.contains(id);

  /// Adds a pending task; returns its id for [remove].
  int add() {
    final id = _taskId++;
    _pending.add(id);
    debugTracker?.add(id);
    return id;
  }

  void remove(int id) {
    _pending.remove(id);
    debugTracker?.remove(id);
    if (_pending.isEmpty) _completeStableWaiters();
  }

  /// Completes when there are no pending tasks (at once, when destroyed).
  Future<void> whenStable() {
    if (!hasPendingTasks) return Future.value();
    final c = Completer<void>();
    _stableWaiters.add(c);
    return c.future;
  }

  /// Clears the tasks of the destroyed application: it is stable, and
  /// `whenStable` completes (Angular's `ngOnDestroy`).
  @override
  void ngOnDestroy() {
    _pending.clear();
    _destroyed = true;
    _completeStableWaiters();
  }

  void _completeStableWaiters() {
    final waiters = List<Completer<void>>.of(_stableWaiters);
    _stableWaiters.clear();
    for (final c in waiters) {
      c.complete();
    }
  }
}

/// Follows the pending tasks of an application (Angular's
/// `DEBUG_TASK_TRACKER`).
abstract interface class DebugTaskTracker {
  void add(int taskId);
  void remove(int taskId);
}

// ignore: constant_identifier_names
const InjectionToken<DebugTaskTracker> DEBUG_TASK_TRACKER = InjectionToken<DebugTaskTracker>('DEBUG_TASK_TRACKER');

/// Keeps the application unstable while work that the framework does not know
/// about is running (Angular's `PendingTasks`): server rendering waits for it
/// before serializing the page, and tests before `whenStable` completes.
///
/// ```dart
/// final removeTask = inject<PendingTasks>(PendingTasks).add();
/// // Do the work, then:
/// removeTask();
/// ```
class PendingTasks {
  PendingTasks(this._tasks, this._scheduler, this._errorHandler, this._destroyRef);

  final PendingTasksInternal _tasks;
  final ChangeDetectionScheduler _scheduler;
  final ErrorHandler _errorHandler;
  final DestroyRef _destroyRef;

  /// Adds a task that blocks the stability of the application. Returns the
  /// function that removes it.
  void Function() add() {
    final id = _tasks.add();
    return () {
      // Already removed.
      if (!_tasks.has(id)) return;
      // The notification holds stability open until the next tick, which
      // checks what the completion of the task changed.
      _scheduler.notify(NotificationSource.pendingTaskRemoved);
      _tasks.remove(id);
    };
  }

  /// Runs [fn] and blocks the stability of the application until its future
  /// completes. Its errors go to the application's error handler.
  void run(Future<void> Function() fn) {
    final removeTask = add();
    Future<void>.sync(fn).then<void>((_) {}, onError: (Object e, StackTrace st) {
      if (!_destroyRef.destroyed) _errorHandler.handleError(e, st);
    }).whenComplete(removeTask);
  }
}

/// The application's change detection scheduler (Angular's
/// `ChangeDetectionSchedulerImpl`): coalesces notifications into one tick
/// per microtask (or per animation frame when a [frameScheduler] is
/// supplied, racing with a timer like Angular's
/// `scheduleCallbackWithRafRace`).
///
/// With an [NgZone] attached ([attachZone], `provideZoneChangeDetection`)
/// it runs in hybrid mode: notifications from inside the Angular zone are
/// left to the zone (which ticks when it has no more microtasks), the others
/// still schedule a tick; callbacks are scheduled outside the Angular zone
/// and ticks run inside it. Without a zone none of that costs anything.
class ZonelessScheduler implements ChangeDetectionScheduler {
  ZonelessScheduler(this._tick, this._tasks, {this.frameScheduler, bool Function()? isApplicationTicking})
      : _isApplicationTicking = isApplicationTicking;

  final void Function(NotificationSource source) _tick;
  final PendingTasksInternal _tasks;

  /// Optional frame-based scheduling (browser: requestAnimationFrame).
  final void Function(void Function() callback)? frameScheduler;

  /// Whether the application runs a tick that this scheduler did not start
  /// (Angular's `appRef._runningTick` check): notifications received then
  /// are handled by that tick's synchronize loop.
  final bool Function()? _isApplicationTicking;

  /// Whether ticks are scheduled in a microtask instead of with
  /// [frameScheduler] (see [_switchToMicrotaskScheduler]).
  bool _useMicrotaskScheduler = false;

  // Development only: the notifications that scheduled a tick in a microtask
  // of the previous one (Angular's `trackMicrotaskNotificationForDebugging`).
  static const int _consecutiveMicrotaskNotificationLimit = 100;
  int _consecutiveMicrotaskNotifications = 0;
  final List<StackTrace> _lastNotifications = [];

  int? _pendingRenderTaskId;
  void Function()? _cancelScheduledCallback;
  bool _runningTick = false;
  bool _disabled = false;
  /// The sources notified since [takePendingSources], one bit per
  /// [NotificationSource.index] (notified on every view insertion and
  /// dirty marking: a hash set costs more).
  int _pendingSources = 0;

  NgZone? _ngZone;
  bool _zonelessEnabled = true;
  bool _scheduleInRootZone = false;
  bool _zoneOnly = false;
  StreamSubscription<void>? _onUnstableSubscription;

  @override
  bool get runningTick => _runningTick;

  /// False with `provideZoneChangeDetection` (Angular's `ZONELESS_ENABLED`).
  bool get zonelessEnabled => _zonelessEnabled;

  /// Whether a tick is scheduled and has not run yet.
  bool get hasScheduledTick => _pendingRenderTaskId != null;

  /// Notifications received while ticking that require another pass are
  /// handled by ApplicationRef's synchronize loop.
  Set<NotificationSource> takePendingSources() {
    final bits = _pendingSources;
    _pendingSources = 0;
    return {
      for (final source in NotificationSource.values)
        if (bits & (1 << source.index) != 0) source,
    };
  }

  /// Makes the scheduler work with [ngZone] (the application's `NgZone`
  /// when it is not a [NoopNgZone]).
  ///
  /// With [zoneOnly] (`ZONE_ONLY_CHANGE_DETECTION`, AngularDart
  /// applications), only the zone runs change detection: notifications are
  /// ignored.
  void attachZone(NgZone ngZone,
      {required bool zonelessEnabled, required bool scheduleInRootZone, bool zoneOnly = false}) {
    _ngZone = ngZone;
    _zonelessEnabled = zonelessEnabled;
    _zoneOnly = zoneOnly && !zonelessEnabled;
    _scheduleInRootZone = !zonelessEnabled && scheduleInRootZone;
    // If the zone becomes unstable while no tick runs (a `zone.run`), it
    // will stabilize and run change detection itself: drop the scheduled
    // tick.
    _onUnstableSubscription = ngZone.runOutsideAngular(() => ngZone.onUnstable.listen((_) {
          if (!_runningTick) _cleanup();
        }));
  }

  /// Called after every application tick (Angular's `afterTick`
  /// subscription): a tick this scheduler did not run (manual
  /// `ApplicationRef.tick()`, the zone's tick) makes the scheduled one
  /// redundant. [isTestTick] for those of the fixtures of tests, which must
  /// not affect the stability of the application.
  void applicationTicked({bool isTestTick = false}) {
    if (_disabled) return;
    // The cleanup must not make the application stable before the switch to
    // the microtask scheduler.
    final task = _tasks.add();
    if (!_runningTick) {
      _cleanup();
      // The zone runs change detection again when its microtasks are done.
      if (!_zonelessEnabled || isTestTick) {
        _tasks.remove(task);
        return;
      }
    }
    _switchToMicrotaskScheduler();
    _tasks.remove(task);
  }

  /// After a tick, the notifications received until the end of the next
  /// microtask schedule another tick in the same event loop turn: changes made
  /// in a microtask (`NgModel`, for example) to avoid
  /// `ExpressionChangedAfterItHasBeenChecked` errors reach the same paint of
  /// the browser.
  void _switchToMicrotaskScheduler() {
    void run() {
      final task = _tasks.add();
      _useMicrotaskScheduler = true;
      scheduleMicrotask(() {
        _useMicrotaskScheduler = false;
        _tasks.remove(task);
      });
    }

    final zone = _ngZone;
    if (zone == null) {
      run();
    } else {
      zone.runOutsideAngular(run);
    }
  }

  void _trackMicrotaskNotification() {
    _consecutiveMicrotaskNotifications++;
    if (_consecutiveMicrotaskNotificationLimit - _consecutiveMicrotaskNotifications < 5) {
      _lastNotifications.add(StackTrace.current);
    }
    if (_consecutiveMicrotaskNotifications == _consecutiveMicrotaskNotificationLimit) {
      throw RuntimeError(
          103, // INFINITE_CHANGE_DETECTION
          'Angular could not stabilize because there were endless change notifications within the browser event loop. '
          'The stack from the last several notifications: \n${_lastNotifications.join('\n')}');
    }
  }

  @override
  void notify(NotificationSource source) {
    if (_disabled) return;
    _pendingSources |= 1 << source.index;
    if (_runningTick || _pendingRenderTaskId != null) return;
    if (_isApplicationTicking?.call() ?? false) return;
    final zone = _ngZone;
    // Inside this application's Angular zone: the zone will stabilize
    // eventually and run change detection. Custom elements always schedule a
    // tick outside of it.
    final forced = source == NotificationSource.customElement;
    if (zone != null && !_zonelessEnabled && (_zoneOnly && !forced || isInNgZone(zone))) return;
    if (ngDevModeEnabled) {
      if (_useMicrotaskScheduler) {
        _trackMicrotaskNotification();
      } else {
        _consecutiveMicrotaskNotifications = 0;
        _lastNotifications.clear();
      }
    }
    final taskId = _pendingRenderTaskId = _tasks.add();
    var ran = false;
    Timer? timer;
    void run() {
      if (ran) return;
      ran = true;
      timer?.cancel();
      _pendingRenderTaskId = null;
      _cancelScheduledCallback = null;
      _runningTick = true;
      try {
        if (zone != null) {
          runSchedulerTick(zone, () => _tick(source));
        } else {
          _tick(source);
        }
      } finally {
        _runningTick = false;
        _tasks.remove(taskId);
      }
    }

    void schedule() {
      final frame = _useMicrotaskScheduler ? null : frameScheduler;
      if (frame != null) {
        frame(run);
        timer = Timer(Duration.zero, run);
      } else {
        scheduleMicrotask(run);
      }
    }

    _cancelScheduledCallback = () {
      ran = true;
      timer?.cancel();
    };
    if (zone == null) {
      schedule();
      return;
    }
    // Outside the Angular zone: the scheduled callback must not keep the
    // zone unstable nor make it tick.
    if (_scheduleInRootZone) {
      Zone.root.run(schedule);
    } else {
      zone.runOutsideAngular(schedule);
    }
  }

  /// Cancels the scheduled tick (Angular's `cleanup`).
  void _cleanup() {
    final cancel = _cancelScheduledCallback;
    _cancelScheduledCallback = null;
    cancel?.call();
    // Clear the id before removing the task: if it is the last one, a
    // stability listener may synchronously notify again.
    final taskId = _pendingRenderTaskId;
    if (taskId != null) {
      _pendingRenderTaskId = null;
      _tasks.remove(taskId);
    }
  }

  void dispose() {
    _disabled = true;
    _onUnstableSubscription?.cancel();
    _onUnstableSubscription = null;
    if (_ngZone != null) _cleanup();
  }
}
