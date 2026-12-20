// Port of angular/packages/core/src/defer/timer_scheduler.ts.
import 'dart:async';

import '../clock.dart' show clockNowMillis;
import '../di/injector.dart';
import '../zone/ng_zone.dart';

class _Scheduled {
  _Scheduled(this.invokeAt, this.callback);
  final int invokeAt;
  final void Function() callback;
  bool removed = false;
}

/// Batches the timers of `@defer` blocks, so that blocks inside a loop do not
/// start a timer each.
class TimerScheduler {
  TimerScheduler(this._ngZone);

  /// Callbacks do not run more than once per frame, to check the views they
  /// change together.
  static const int _frameDuration = 16;

  final NgZone? _ngZone;

  bool _executingCallbacks = false;
  Timer? _timer;

  /// When [_timer] fires.
  int? _invokeTimerAt;

  /// The callbacks to run, by time.
  final List<_Scheduled> _current = [];

  /// Those added while the current ones run.
  final List<_Scheduled> _deferred = [];

  /// Runs [callback] after [delay] milliseconds; returns a function cancelling
  /// it.
  void Function() add(int delay, void Function() callback) {
    final scheduled = _Scheduled(clockNowMillis() + delay, callback);
    _insert(_executingCallbacks ? _deferred : _current, scheduled);
    _schedule();
    return () => _remove(scheduled);
  }

  void _remove(_Scheduled scheduled) {
    scheduled.removed = true;
    if (!_current.remove(scheduled)) _deferred.remove(scheduled);
    if (_current.isEmpty && _deferred.isEmpty) _clearTimer();
  }

  static void _insert(List<_Scheduled> queue, _Scheduled scheduled) {
    var index = queue.length;
    while (index > 0 && queue[index - 1].invokeAt > scheduled.invokeAt) {
      index--;
    }
    queue.insert(index, scheduled);
  }

  void _run() {
    _clearTimer();
    _executingCallbacks = true;
    final now = clockNowMillis();
    try {
      // The queue changes as the callbacks run.
      for (final scheduled in List.of(_current)) {
        if (scheduled.invokeAt > now) break;
        if (!scheduled.removed) scheduled.callback();
      }
    } finally {
      _current.removeWhere((scheduled) => scheduled.invokeAt <= now);
      _executingCallbacks = false;
      for (final scheduled in _deferred) {
        _insert(_current, scheduled);
      }
      _deferred.clear();
      _schedule();
    }
  }

  void _schedule() {
    if (_current.isEmpty) return;
    final invokeAt = _current.first.invokeAt;
    final scheduledAt = _invokeTimerAt;
    // An earlier callback replaces the timer, unless it is in the same frame.
    if (_timer != null && (scheduledAt == null || scheduledAt - invokeAt <= _frameDuration)) return;
    _clearTimer();
    final timeout = invokeAt - clockNowMillis();
    _invokeTimerAt = invokeAt;
    final duration = Duration(milliseconds: timeout < _frameDuration ? _frameDuration : timeout);
    final zone = _ngZone;
    _timer = zone == null
        ? Timer(duration, _run)
        : zone.runOutsideAngular(() => Timer(duration, () => zone.run(_run)));
  }

  void _clearTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void destroy() {
    _clearTimer();
    _current.clear();
    _deferred.clear();
  }
}

/// The [TimerScheduler] of the application.
const InjectionToken<TimerScheduler> timerSchedulerToken =
    InjectionToken<TimerScheduler>('TimerScheduler', providedIn: 'root', factory: _createTimerScheduler);

TimerScheduler _createTimerScheduler() {
  final scheduler = TimerScheduler(inject<NgZone?>(NgZone, optional: true));
  inject<DestroyRef>(DestroyRef).onDestroy(scheduler.destroy);
  return scheduler;
}
