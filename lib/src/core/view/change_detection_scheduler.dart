// Port of angular/packages/core/src/change_detection/scheduling/
// zoneless_scheduling.ts + zoneless_scheduling_impl.ts and
// pending_tasks.ts. Zoneless only: ngx_next has no zone.js equivalent.
import 'dart:async';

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
/// Port of `PendingTasksInternal` / `PendingTasks`.
class PendingTasks {
  int _taskId = 0;
  final Set<int> _pending = {};
  final List<Completer<void>> _stableWaiters = [];

  bool get hasPendingTasks => _pending.isNotEmpty;

  /// Adds a pending task; returns its id for [remove].
  int add() {
    final id = _taskId++;
    _pending.add(id);
    return id;
  }

  void remove(int id) {
    _pending.remove(id);
    if (_pending.isEmpty) {
      final waiters = List<Completer<void>>.of(_stableWaiters);
      _stableWaiters.clear();
      for (final c in waiters) {
        c.complete();
      }
    }
  }

  /// Runs [fn] and keeps the application unstable until its future completes
  /// (Angular's `PendingTasks.run`).
  Future<T> run<T>(Future<T> Function() fn) async {
    final id = add();
    try {
      return await fn();
    } finally {
      remove(id);
    }
  }

  /// Completes when there are no pending tasks.
  Future<void> whenStable() {
    if (_pending.isEmpty) return Future.value();
    final c = Completer<void>();
    _stableWaiters.add(c);
    return c.future;
  }
}

/// Default zoneless scheduler: coalesces notifications into one tick per
/// microtask (or per animation frame when a [frameScheduler] is supplied,
/// racing with a timer like Angular's `scheduleCallbackWithRafRace`).
class ZonelessScheduler implements ChangeDetectionScheduler {
  ZonelessScheduler(this._tick, this._tasks, {this.frameScheduler});

  final void Function(NotificationSource source) _tick;
  final PendingTasks _tasks;

  /// Optional frame-based scheduling (browser: requestAnimationFrame).
  final void Function(void Function() callback)? frameScheduler;

  int? _pendingRenderTaskId;
  bool _runningTick = false;
  bool _disabled = false;
  final Set<NotificationSource> _pendingSources = {};

  @override
  bool get runningTick => _runningTick;

  /// Notifications received while ticking that require another pass are
  /// handled by ApplicationRef's synchronize loop.
  Set<NotificationSource> takePendingSources() {
    final s = Set<NotificationSource>.of(_pendingSources);
    _pendingSources.clear();
    return s;
  }

  @override
  void notify(NotificationSource source) {
    if (_disabled) return;
    _pendingSources.add(source);
    if (_runningTick || _pendingRenderTaskId != null) return;
    final taskId = _pendingRenderTaskId = _tasks.add();
    var ran = false;
    void run() {
      if (ran) return;
      ran = true;
      _pendingRenderTaskId = null;
      _runningTick = true;
      try {
        _tick(source);
      } finally {
        _runningTick = false;
        _tasks.remove(taskId);
      }
    }

    final frame = frameScheduler;
    if (frame != null) {
      frame(run);
      Timer(Duration.zero, run);
    } else {
      scheduleMicrotask(run);
    }
  }

  void dispose() => _disabled = true;
}
