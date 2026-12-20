// Port of `waitForAsync` (angular/packages/core/testing/src/async.ts) and of
// the zone it runs tests in (zone.js' lib/zone-spec/async-test.ts).
import 'dart:async';

/// Wraps a test so that it completes when the asynchronous calls it made are
/// done, without returning their futures (Angular's `waitForAsync`).
///
/// ```dart
/// test('...', waitForAsync(() {
///   fixture.whenStable().then((_) => expect(fixture.componentInstance.loaded, isTrue));
/// }));
/// ```
///
/// It waits for the microtasks and timers started by [body], including
/// periodic timers, which must be cancelled, and for the future it returns, if
/// any. The test fails with the first uncaught error. Callbacks of the browser
/// (requests, events) are not waited for unless a future of the body
/// completes with them.
Future<void> Function() waitForAsync(FutureOr<void> Function() body) => () => _AsyncTest().run(body);

class _AsyncTest {
  final Completer<void> _done = Completer<void>();
  final Zone _testZone = Zone.current;
  Timer? _finishTimer;

  /// Pending microtasks, timers and returned future.
  int _pending = 0;

  Future<void> run(FutureOr<void> Function() body) {
    final zone = _testZone.fork(
      specification: ZoneSpecification(
        scheduleMicrotask: (self, parent, zone, callback) {
          _pending++;
          parent.scheduleMicrotask(zone, () {
            try {
              callback();
            } finally {
              _taskDone();
            }
          });
        },
        createTimer: (self, parent, zone, duration, callback) {
          final timer = _TrackedTimer(this);
          timer._inner = parent.createTimer(zone, duration, () {
            try {
              callback();
            } finally {
              timer._end();
            }
          });
          return timer;
        },
        createPeriodicTimer: (self, parent, zone, period, callback) {
          final timer = _TrackedTimer(this);
          timer._inner = parent.createPeriodicTimer(zone, period, (_) => callback(timer));
          return timer;
        },
        handleUncaughtError: (self, parent, zone, error, stackTrace) => _fail(error, stackTrace),
      ),
    );
    _pending++;
    zone.runGuarded(() {
      final result = body();
      if (result is Future<void>) {
        _pending++;
        result.then((_) => _taskDone(), onError: (Object error, StackTrace stackTrace) {
          _fail(error, stackTrace);
          _taskDone();
        });
      }
    });
    _taskDone();
    return _done.future;
  }

  void _taskDone() {
    if (--_pending > 0 || _done.isCompleted) return;
    // Wait for another turn: futures completed outside of the zone can start
    // more tasks in it.
    _finishTimer?.cancel();
    _finishTimer = _testZone.createTimer(Duration.zero, () {
      if (_pending == 0 && !_done.isCompleted) _done.complete();
    });
  }

  void _fail(Object error, StackTrace stackTrace) {
    if (!_done.isCompleted) _done.completeError(error, stackTrace);
  }
}

class _TrackedTimer implements Timer {
  _TrackedTimer(this._test) {
    _test._pending++;
  }

  final _AsyncTest _test;
  late final Timer _inner;
  bool _ended = false;

  void _end() {
    if (_ended) return;
    _ended = true;
    _test._taskDone();
  }

  @override
  void cancel() {
    _inner.cancel();
    _end();
  }

  @override
  bool get isActive => _inner.isActive;

  @override
  int get tick => _inner.tick;
}
