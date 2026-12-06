// Port of angular/packages/core/testing/src/fake_async.ts and of the
// zone.js `FakeAsyncTestZoneSpec` it delegates to
// (packages/zone.js/lib/zone-spec/fake-async-test.ts), on dart:async zones:
// timers and microtasks scheduled inside `fakeAsync` are queued and run
// synchronously by `tick` / `flush` / `flushMicrotasks`, against a virtual
// clock that the framework reads through `clockNowMillis`.
import 'dart:async';
import 'dart:collection';

import '../core/clock.dart' show clockZoneKey;

const Object _fakeAsyncZoneKey = #ngx.fakeAsyncTestZoneSpec;

/// Wraps [fn] so that it runs in the fakeAsync zone (Angular's
/// `fakeAsync`): timers and microtasks are only run by [tick], [flush] and
/// [flushMicrotasks].
///
/// When [flush] is true (the default) the pending timers, periodic ones
/// included, are flushed after [fn] returns. Otherwise pending microtasks
/// are run and an error is thrown if timers are still queued.
///
/// ```dart
/// test('debounces', fakeAsync(() {
///   final fixture = TestBed.createComponent(SearchNgDef);
///   ...
///   tick(300);
///   expect(...);
/// }));
/// ```
T Function() fakeAsync<T>(T Function() fn, {bool flush = true}) {
  return () {
    if (Zone.current[_fakeAsyncZoneKey] != null) {
      throw StateError('fakeAsync() calls can not be nested');
    }
    final spec = FakeAsyncTestZoneSpec();
    _current = spec;
    try {
      final result = spec.run(() {
        final res = fn();
        if (flush) {
          spec.flush(limit: 20, flushPeriodic: true);
        } else {
          spec.flushMicrotasks();
        }
        return res;
      });
      if (!flush) {
        if (spec.pendingPeriodicTimers > 0) {
          throw StateError('${spec.pendingPeriodicTimers} periodic timer(s) still in the queue.');
        }
        if (spec.pendingTimers > 0) {
          throw StateError('${spec.pendingTimers} timer(s) still in the queue.');
        }
      }
      return result;
    } finally {
      resetFakeAsyncZone();
    }
  };
}

/// Simulates the asynchronous passage of [millis] milliseconds for the
/// timers of the fakeAsync zone (Angular's `tick`). Microtasks run first and
/// after every timer callback.
///
/// With [processNewMacroTasksSynchronously] false, timers scheduled by the
/// callbacks run in this tick are left for the next one.
void tick([int millis = 0, bool processNewMacroTasksSynchronously = true]) =>
    _requireSpec().tick(millis, processNewMacroTasksSynchronously: processNewMacroTasksSynchronously);

/// Flushes the pending non-periodic timers, advancing the virtual clock
/// (Angular's `flush`). Throws after [maxTurns] timers. Returns the
/// simulated elapsed time in milliseconds.
int flush([int maxTurns = 20]) => _requireSpec().flush(limit: maxTurns);

/// Runs the pending microtasks (Angular's `flushMicrotasks`).
void flushMicrotasks() => _requireSpec().flushMicrotasks();

/// Discards the pending periodic timers (Angular's `discardPeriodicTasks`).
void discardPeriodicTasks() => _requireSpec().discardPeriodicTasks();

/// Clears the state of the fakeAsync zone (Angular's `resetFakeAsyncZone`).
/// TestBed's cleanup hooks call it before and after each test.
void resetFakeAsyncZone() {
  _current?._reset();
  _current = null;
}

/// Whether the current code runs in a fakeAsync zone.
bool get isInFakeAsyncZone => Zone.current[_fakeAsyncZoneKey] != null;

FakeAsyncTestZoneSpec? _current;

FakeAsyncTestZoneSpec _requireSpec() {
  final spec = Zone.current[_fakeAsyncZoneKey];
  if (spec is FakeAsyncTestZoneSpec) return spec;
  throw StateError('The code should be running in the fakeAsync zone to call this function');
}

/// The fakeAsync zone: a virtual clock, a timer queue sorted by due time and
/// a microtask queue (zone.js' `FakeAsyncTestZoneSpec` and its `Scheduler`).
class FakeAsyncTestZoneSpec {
  FakeAsyncTestZoneSpec() : _baseSystemTime = DateTime.now().millisecondsSinceEpoch;

  final int _baseSystemTime;
  int _currentTime = 0;
  int _nextId = 0;
  final List<_FakeTimer> _queue = [];
  final Queue<void Function()> _microtasks = Queue<void Function()>();
  final List<(Object, StackTrace)> _uncaughtErrors = [];
  List<_FakeTimer>? _requeuedPeriodic;
  Zone? _zone;

  /// Simulated milliseconds since the zone was created.
  int get currentTickTime => _currentTime;

  /// The fake wall-clock time (real time at creation + simulated time).
  int get fakeSystemTime => _baseSystemTime + _currentTime;

  int get pendingTimers => _queue.where((t) => !t.periodic).length;
  int get pendingPeriodicTimers => _queue.where((t) => t.periodic).length;

  /// Runs [fn] in this zone.
  R run<R>(R Function() fn) {
    final zone = _zone ??= Zone.current.fork(
      specification: ZoneSpecification(
        scheduleMicrotask: (self, parent, zone, f) => _microtasks.add(f),
        createTimer: (self, parent, zone, duration, f) => _schedule(duration, zone.bindCallback(f), periodic: false),
        createPeriodicTimer: (self, parent, zone, duration, f) =>
            _schedule(duration, () {}, periodic: true, periodicCallback: zone.bindUnaryCallback(f)),
        handleUncaughtError: (self, parent, zone, error, stackTrace) => _uncaughtErrors.add((error, stackTrace)),
      ),
      zoneValues: {
        _fakeAsyncZoneKey: this,
        clockZoneKey: () => fakeSystemTime,
      },
    );
    return zone.run(fn);
  }

  Timer _schedule(Duration duration, void Function() callback,
      {required bool periodic, void Function(Timer)? periodicCallback}) {
    final delay = duration.inMilliseconds < 0 ? 0 : duration.inMilliseconds;
    final timer = _FakeTimer(this, _nextId++, delay, periodic, callback, periodicCallback);
    _enqueue(timer, _currentTime + delay);
    return timer;
  }

  void _enqueue(_FakeTimer timer, int endTime) {
    timer.endTime = endTime;
    var i = 0;
    while (i < _queue.length && _queue[i].endTime <= endTime) {
      i++;
    }
    _queue.insert(i, timer);
  }

  void _cancel(_FakeTimer timer) {
    _queue.remove(timer);
    _requeuedPeriodic?.remove(timer);
  }

  /// Runs the queued microtasks, including the ones they schedule.
  void flushMicrotasks() {
    while (_microtasks.isNotEmpty) {
      _microtasks.removeFirst()();
    }
    _rethrowUncaughtError();
  }

  void _rethrowUncaughtError() {
    if (_uncaughtErrors.isEmpty) return;
    final (error, stackTrace) = _uncaughtErrors.removeAt(0);
    _uncaughtErrors.clear();
    Error.throwWithStackTrace(error, stackTrace);
  }

  /// Port of `FakeAsyncTestZoneSpec.tick` / `Scheduler.tick`.
  void tick(int millis, {bool processNewMacroTasksSynchronously = true}) {
    if (millis < 0) throw ArgumentError.value(millis, 'millis', 'must not be negative');
    flushMicrotasks();
    final finalTime = _currentTime + millis;
    // Without synchronous processing, only the timers queued before this
    // tick run (periodic timers requeue themselves for the next period).
    final snapshot = processNewMacroTasksSynchronously ? null : List<_FakeTimer>.of(_queue);
    while (true) {
      final List<_FakeTimer> queue = snapshot ?? _queue;
      if (queue.isEmpty) break;
      final current = queue.first;
      if (finalTime < current.endTime) break;
      queue.removeAt(0);
      if (snapshot != null) _queue.remove(current);
      _currentTime = current.endTime;
      if (snapshot != null) _requeuedPeriodic = [];
      current._fire();
      if (snapshot != null) {
        for (final requeued in _requeuedPeriodic!) {
          var i = 0;
          while (i < snapshot.length && snapshot[i].endTime <= requeued.endTime) {
            i++;
          }
          snapshot.insert(i, requeued);
        }
        _requeuedPeriodic = null;
      }
      flushMicrotasks();
    }
    _currentTime = finalTime;
  }

  /// Port of `FakeAsyncTestZoneSpec.flush`: with [flushPeriodic], advances
  /// to the due time of the last queued timer; otherwise runs non-periodic
  /// timers until none is left, at most [limit] of them.
  int flush({int limit = 20, bool flushPeriodic = false}) {
    flushMicrotasks();
    final start = _currentTime;
    if (flushPeriodic) {
      if (_queue.isNotEmpty) tick(_queue.last.endTime - _currentTime);
    } else {
      var count = 0;
      while (_queue.any((t) => !t.periodic)) {
        count++;
        if (count > limit) {
          throw StateError(
              'flush failed after reaching the limit of $limit tasks. Does your code use a polling timeout?');
        }
        final current = _queue.removeAt(0);
        _currentTime = current.endTime;
        current._fire();
        flushMicrotasks();
      }
    }
    flushMicrotasks();
    return _currentTime - start;
  }

  void discardPeriodicTasks() => _queue.removeWhere((t) => t.periodic);

  void _reset() {
    _queue.clear();
    _microtasks.clear();
    _uncaughtErrors.clear();
  }
}

class _FakeTimer implements Timer {
  _FakeTimer(this._spec, this.id, this.delay, this.periodic, this._callback, this._periodicCallback);

  final FakeAsyncTestZoneSpec _spec;
  final int id;
  final int delay;
  final bool periodic;
  final void Function() _callback;
  final void Function(Timer)? _periodicCallback;
  int endTime = 0;
  int _tick = 0;
  bool _active = true;

  void _fire() {
    if (periodic) {
      // Requeue before running, so the callback can cancel it.
      _spec._enqueue(this, _spec._currentTime + (delay == 0 ? 1 : delay));
      _spec._requeuedPeriodic?.add(this);
      _tick++;
      _periodicCallback!(this);
    } else {
      _active = false;
      _tick++;
      _callback();
    }
  }

  @override
  void cancel() {
    _active = false;
    _spec._cancel(this);
  }

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;
}
