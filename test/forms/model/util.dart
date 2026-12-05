// Port of angular/packages/forms/test/util.ts (plus the `timeout` helper of
// @angular/private/testing).
import 'dart:async';
import 'dart:collection';

import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/forms/util/event_emitter.dart';

/// Port of `timeout(ms)` from `@angular/private/testing`: resolves after a
/// `setTimeout(ms)` (a [Timer]); every microtask scheduled before it has run
/// by then.
Future<void> timeout([int ms = 0]) => Future<void>.delayed(Duration(milliseconds: ms));

/// Port of `useAutoTick()` (jasmine's mock clock with `autoTick`) for one
/// test body: timers and microtasks created by [body] run on a virtual clock
/// that jumps straight to the next due timer whenever no microtask is left.
///
/// Timers fire in deadline order (creation order for equal deadlines) and
/// every microtask they schedule runs before the next timer, so
/// millisecond-precise orderings (`timeout(1)` vs a 2ms validator) are
/// deterministic and the test takes no real time.
Future<void> autoTick(Future<void> Function() body) async {
  final clock = _AutoTickClock();
  var done = false;
  Object? error;
  StackTrace? stackTrace;
  final zone = Zone.current.fork(
    specification: ZoneSpecification(
      scheduleMicrotask: (self, parent, zone, f) => clock.microtasks.add(zone.bindCallbackGuarded(f)),
      createTimer: (self, parent, zone, duration, f) => clock.add(duration, zone.bindCallbackGuarded(f), null),
      createPeriodicTimer: (self, parent, zone, period, f) {
        late final _FakeTimer timer;
        final bound = zone.bindUnaryCallbackGuarded<Timer>(f);
        timer = clock.add(period, () => bound(timer), period);
        return timer;
      },
    ),
  );
  zone.run(() {
    body().then((_) {
      done = true;
    }, onError: (Object e, StackTrace s) {
      error = e;
      stackTrace = s;
      done = true;
    });
  });
  var idleTurns = 0;
  while (true) {
    clock.flushMicrotasks();
    if (done) break;
    final next = clock.next();
    if (next != null) {
      clock.fire(next);
      idleTurns = 0;
      continue;
    }
    // Nothing is scheduled on the virtual clock: let real asynchronous work
    // (outside the zone) progress.
    if (++idleTurns > 1000) throw StateError('autoTick: the test body never completed');
    await Future<void>.delayed(Duration.zero);
  }
  if (error != null) Error.throwWithStackTrace(error!, stackTrace!);
}

final class _FakeTimer implements Timer {
  _FakeTimer(this._clock, this.deadline, this.seq, this.callback, this.period);

  final _AutoTickClock _clock;
  int deadline;
  final int seq;
  final void Function() callback;
  final Duration? period;
  int _tick = 0;
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;

  @override
  void cancel() {
    if (!_active) return;
    _active = false;
    _clock.timers.remove(this);
  }
}

final class _AutoTickClock {
  int now = 0; // microseconds
  int _seq = 0;
  final Queue<void Function()> microtasks = Queue<void Function()>();
  final List<_FakeTimer> timers = <_FakeTimer>[];

  _FakeTimer add(Duration duration, void Function() callback, Duration? period) {
    final micros = duration.isNegative ? 0 : duration.inMicroseconds;
    final timer = _FakeTimer(this, now + micros, _seq++, callback, period);
    timers.add(timer);
    return timer;
  }

  void flushMicrotasks() {
    while (microtasks.isNotEmpty) {
      microtasks.removeFirst()();
    }
  }

  _FakeTimer? next() {
    _FakeTimer? best;
    for (final t in timers) {
      if (best == null || t.deadline < best.deadline || (t.deadline == best.deadline && t.seq < best.seq)) {
        best = t;
      }
    }
    return best;
  }

  void fire(_FakeTimer timer) {
    if (timer.deadline > now) now = timer.deadline;
    timer._tick++;
    final period = timer.period;
    if (period == null) {
      timer._active = false;
      timers.remove(timer);
    } else {
      final micros = period.inMicroseconds;
      timer.deadline += micros > 0 ? micros : 1;
    }
    timer.callback();
  }
}

Future<ValidationErrors?> _createValidationPromise(ValidationErrors? result, int timeout) {
  if (timeout == 0) return Future<ValidationErrors?>.value(result);
  return Future<ValidationErrors?>.delayed(Duration(milliseconds: timeout), () => result);
}

/// Returns a promise-based async validator that emits, after a delay, either:
///  - an error `{async: true}` if the control value does not match the
///    expected value
///  - or null, otherwise
/// The delay is either:
///  - defined in [timeouts], as the association to the control value
///  - or 0ms otherwise
AsyncValidatorFn asyncValidator(String expected, [Map<String, int> timeouts = const <String, int>{}]) {
  return (AbstractControl<Object?> control) {
    final timeout = timeouts[control.value] ?? 0;
    final result = control.value != expected ? <String, Object?>{'async': true} : null;
    return _createValidationPromise(result, timeout);
  };
}

/// RxJS `of(value)`: a cold stream that delivers [value] and completes
/// synchronously *inside* `listen` (RxJS `subscribe`). Dart's own
/// controllers (even `sync: true`) defer events added from `onListen`, so a
/// dedicated stream is needed to keep Angular's synchronous ordering.
Stream<T> syncOf<T>(T value) => _SyncOfStream<T>(value);

final class _SyncOfStream<T> extends Stream<T> {
  _SyncOfStream(this._value);

  final T _value;

  @override
  StreamSubscription<T> listen(void Function(T event)? onData,
      {Function? onError, void Function()? onDone, bool? cancelOnError}) {
    if (onData != null) onData(_value);
    if (onDone != null) onDone();
    return _CompletedSubscription<T>();
  }
}

final class _CompletedSubscription<T> implements StreamSubscription<T> {
  @override
  Future<void> cancel() => Future<void>.value();

  @override
  void onData(void Function(T data)? handleData) {}

  @override
  void onError(Function? handleError) {}

  @override
  void onDone(void Function()? handleDone) {}

  @override
  void pause([Future<void>? resumeSignal]) {}

  @override
  void resume() {}

  @override
  bool get isPaused => false;

  @override
  Future<E> asFuture<E>([E? futureValue]) => Future<E>.value(futureValue as E);
}

/// Returns an async validator that emits null or a custom error after a
/// specified delay. If the delay is set to 0ms, the validator emits
/// synchronously.
///
/// [timeout] indicates when the validator will emit; when [shouldFail] is
/// true a validation error is emitted, otherwise null is emitted;
/// [customError], when supplied, overrides the default error `{async: true}`.
AsyncValidatorFn simpleAsyncValidator({
  int timeout = 0,
  required bool shouldFail,
  ValidationErrors? customError,
}) {
  final result = shouldFail ? (customError ?? <String, Object?>{'async': true}) : null;
  return (AbstractControl<Object?> c) =>
      timeout == 0 ? syncOf<ValidationErrors?>(result) : _createValidationPromise(result, timeout);
}

/// Returns the asynchronous validation state of each provided control.
List<Map<String, Object?>> currentStateOf(List<AbstractControl<Object?>> controls) => [
      for (final c in controls) <String, Object?>{'errors': c.errors, 'pending': c.pending, 'status': c.status.value},
    ];

/// Returns an `EventEmitter` emitting the default error `{'async': true}`
/// (in a microtask, like `queueMicrotask`).
EventEmitter<Object?> asyncValidatorReturningObservable(AbstractControl<Object?> c) {
  final e = EventEmitter<Object?>();
  scheduleMicrotask(() {
    e.emit(<String, Object?>{'async': true});
  });
  return e;
}
