// Port of angular/packages/service-worker/worker/src/idle.ts.
import 'dart:async';
import 'dart:math' as math;

import 'adapter.dart';
import 'api.dart';

/// A task run when the worker is idle.
class IdleTask {
  IdleTask(this.desc, this.run);
  final String desc;
  final Future<void> Function() run;
}

class _ScheduledRun {
  bool cancel = false;
}

/// Runs queued tasks once the worker has been idle (not triggered) for
/// `delay` ms, but never later than `maxDelay` ms after the oldest task was
/// scheduled.
class IdleScheduler {
  IdleScheduler(this._adapter, this._delay, this._maxDelay, this._debug);

  final Adapter _adapter;
  final int _delay;
  final int _maxDelay;
  final DebugLogger _debug;

  List<IdleTask> _queue = [];
  _ScheduledRun? _scheduled;

  /// Completes when the queue has been drained.
  Future<void> empty = Future<void>.value();
  Completer<void>? _emptyResolve;
  int? lastTrigger;
  int? lastRun;
  int? oldestScheduledAt;

  Future<void> trigger() async {
    lastTrigger = _adapter.time;
    if (_queue.isEmpty) return;

    _scheduled?.cancel = true;
    final scheduled = _ScheduledRun();
    _scheduled = scheduled;

    // Ensure that no task remains pending for longer than `maxDelay` ms.
    final now = _adapter.time;
    final maxDelay = math.max(0, (oldestScheduledAt ?? now) + _maxDelay - now);
    final delay = math.min(maxDelay, _delay);

    await _adapter.timeout(delay);

    if (scheduled.cancel) return;
    _scheduled = null;
    await execute();
  }

  Future<void> execute() async {
    lastRun = _adapter.time;
    while (_queue.isNotEmpty) {
      final queue = _queue;
      _queue = [];
      for (final task in queue) {
        try {
          await task.run();
        } catch (err) {
          _debug.log(err, 'while running idle task ${task.desc}');
        }
      }
    }

    final resolve = _emptyResolve;
    if (resolve != null) {
      _emptyResolve = null;
      resolve.complete();
    }
    empty = Future<void>.value();
    oldestScheduledAt = null;
  }

  void schedule(String desc, Future<void> Function() run) {
    _queue.add(IdleTask(desc, run));
    if (_emptyResolve == null) {
      final completer = _emptyResolve = Completer<void>();
      empty = completer.future;
    }
    oldestScheduledAt ??= _adapter.time;
  }

  int get size => _queue.length;

  List<String> get taskDescriptions => [for (final task in _queue) task.desc];
}
