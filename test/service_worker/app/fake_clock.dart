// A fake clock for tests (Jasmine's `jasmine.clock()`): timers created in
// [FakeClock.run] fire only when the test calls [FakeClock.tick].
import 'dart:async';

class FakeClock {
  int _now = 0;
  int _seq = 0;
  final List<_FakeTimer> _timers = [];

  /// Runs [body] in a zone whose timers are fake.
  Future<T> run<T>(Future<T> Function() body) => runZoned(
        body,
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, f) => _add(duration, zone.bindCallback(f), null),
          createPeriodicTimer: (self, parent, zone, period, f) {
            late _FakeTimer timer;
            final callback = zone.bindUnaryCallback(f);
            timer = _add(period, () => callback(timer), period);
            return timer;
          },
        ),
      );

  _FakeTimer _add(Duration duration, void Function() callback, Duration? period) {
    final ms = duration.inMilliseconds < 0 ? 0 : duration.inMilliseconds;
    final timer = _FakeTimer(this, _now + ms, _seq++, callback, period);
    _timers.add(timer);
    return timer;
  }

  /// Advances the clock by [ms] milliseconds, firing the timers that are due
  /// (in order).
  void tick(int ms) {
    final target = _now + ms;
    while (true) {
      _FakeTimer? next;
      for (final t in _timers) {
        if (t.due <= target && (next == null || t.due < next.due || (t.due == next.due && t.seq < next.seq))) {
          next = t;
        }
      }
      if (next == null) break;
      _now = next.due;
      final period = next.period;
      if (period == null) {
        _timers.remove(next);
      } else {
        next
          ..due = _now + (period.inMilliseconds < 1 ? 1 : period.inMilliseconds)
          ..seq = _seq++;
      }
      next.ticks++;
      next.callback();
    }
    _now = target;
  }
}

class _FakeTimer implements Timer {
  _FakeTimer(this._clock, this.due, this.seq, this.callback, this.period);
  final FakeClock _clock;
  int due;
  int seq;
  final void Function() callback;
  final Duration? period;
  int ticks = 0;

  @override
  int get tick => ticks;

  @override
  bool get isActive => _clock._timers.contains(this);

  @override
  void cancel() => _clock._timers.remove(this);
}
