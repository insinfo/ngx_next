// Port of angular/packages/core/test/zone/ng_zone_spec.ts on Dart zones.
//
// Zone.js-specific cases are adapted: `setTimeout` is a Dart `Timer`,
// `queueMicrotask` is `scheduleMicrotask`, a Zone.js event task is a
// listener bound with `bindEventListenerToZone` (what the renderer does) and
// a Zone.js macrotask invoked by hand is a zero-delay `Timer`. Cases that
// depend on Zone.js internals (fakeAsync, apply args) are not ported; the
// long stack traces are in long_stack_trace_test.dart; see ng_zone.dart for the semantic differences.
import 'dart:async';

import 'package:ngx_next/src/core/event_emitter.dart';
import 'package:ngx_next/src/core/util/callback_scheduler.dart';
import 'package:ngx_next/src/core/zone/ng_zone.dart';
import 'package:test/test.dart';

class _Log {
  final List<String> items = [];
  void add(String s) => items.add(s);
  void Function([Object?]) fn(String s) => ([Object? _]) => items.add(s);
  String result() => items.join('; ');
}

late _Log _log;
late List<Object> _errors;
late NgZone _zone;

/// Schedules a macrotask (Angular's `macroTask` helper: `setTimeout(fn, 1)`).
void macroTask(void Function() fn) => Timer(const Duration(milliseconds: 1), fn);

/// Completes after the macrotasks scheduled so far (and a margin).
Future<void> settle([int ms = 20]) => Future<void>.delayed(Duration(milliseconds: ms));

void logOnError() {
  _zone.onError.listen((error) {
    // The error handler runs outside of the Angular zone.
    NgZone.assertNotInAngularZone();
    _errors.add(error);
  });
}

void logOnUnstable() => _zone.onUnstable.listen((_) => _log.add('onUnstable'));
void logOnMicrotaskEmpty() => _zone.onMicrotaskEmpty.listen((_) => _log.add('onMicrotaskEmpty'));
void logOnStable() => _zone.onStable.listen((_) => _log.add('onStable'));

R runNgZoneNoLog<R>(R Function() fn) {
  final length = _log.items.length;
  try {
    return _zone.run(fn);
  } finally {
    // Delete anything which may have gotten logged.
    _log.items.length = length;
  }
}

void main() {
  for (final longStackTrace in [true, false]) {
    group('NgZone (${longStackTrace ? 'long' : 'short'} stack trace)', () {
      setUp(() {
        _log = _Log();
        _errors = [];
        _zone = NgZone(enableLongStackTrace: longStackTrace);
        logOnUnstable();
        logOnMicrotaskEmpty();
        logOnStable();
        logOnError();
      });

      commonTests();
    });
  }

  group('NoopNgZone', () {
    final ngZone = NoopNgZone();

    test('should run', () {
      var runs = false;
      ngZone.run(() {
        ngZone.runGuarded(() {
          ngZone.runOutsideAngular(() {
            runs = true;
          });
        });
      });
      expect(runs, isTrue);
    });

    test('should return values', () {
      expect(ngZone.run(() => 1), 1);
      expect(ngZone.runGuarded(() => 2), 2);
      expect(ngZone.runOutsideAngular(() => 3), 3);
      expect(ngZone.runTask(() => 4), 4);
    });

    test('should have EventEmitter instances', () {
      expect(ngZone.onError, isA<EventEmitter<Object>>());
      expect(ngZone.onStable, isA<EventEmitter<void>>());
      expect(ngZone.onUnstable, isA<EventEmitter<void>>());
      expect(ngZone.onMicrotaskEmpty, isA<EventEmitter<void>>());
    });

    test('is never in the Angular zone', () {
      ngZone.run(() => expect(NgZone.isInAngularZone(), isFalse));
    });
  });

  group('coalescing', () {
    test('scheduleCallbackWithRafRace runs the callback once and can be cancelled', () async {
      var runs = 0;
      scheduleCallbackWithRafRace(() => runs++);
      final cancel = scheduleCallbackWithRafRace(() => runs += 10);
      cancel();
      await settle();
      expect(runs, 1);
    });

    group('shouldCoalesceRunChangeDetection = false, shouldCoalesceEventChangeDetection = false', () {
      late NgZone notCoalesceZone;
      late List<String> logs;

      setUp(() {
        notCoalesceZone = NgZone();
        logs = [];
        notCoalesceZone.onMicrotaskEmpty.listen((_) => logs.add('microTask empty'));
      });

      test('should run sync', () {
        notCoalesceZone.run(() {});
        expect(logs, ['microTask empty']);
      });

      test('should emit onMicroTaskEmpty multiple times within the same event loop for multiple ngZone.run', () {
        notCoalesceZone.run(() {});
        notCoalesceZone.run(() {});
        expect(logs, ['microTask empty', 'microTask empty']);
      });

      test('should emit onMicroTaskEmpty multiple times within the same event loop for multiple tasks', () {
        final tasks = <void Function()>[];
        notCoalesceZone.run(() {
          tasks.add(_eventTask(() => logs.add('eventTask1')));
          tasks.add(_eventTask(() => logs.add('eventTask2')));
          tasks.add(_macroTaskInvoker(() => logs.add('macroTask')));
        });
        for (final t in tasks) {
          t();
        }
        expect(logs, [
          'microTask empty',
          'eventTask1',
          'microTask empty',
          'eventTask2',
          'microTask empty',
          'macroTask',
          'microTask empty',
        ]);
      });
    });

    group('shouldCoalesceEventChangeDetection = true, shouldCoalesceRunChangeDetection = false', () {
      late NgZone coalesceZone;
      late List<String> logs;

      setUp(() {
        coalesceZone = NgZone(shouldCoalesceEventChangeDetection: true);
        logs = [];
        coalesceZone.onMicrotaskEmpty.listen((_) => logs.add('microTask empty'));
      });

      test('should run in requestAnimationFrame async', () async {
        late void Function() task;
        coalesceZone.run(() {
          task = _eventTask(() => logs.add('myEvent'));
        });
        task();
        expect(logs, ['microTask empty', 'myEvent']);
        await _scheduler();
        expect(logs, ['microTask empty', 'myEvent', 'microTask empty']);
      });

      test('should only emit onMicroTaskEmpty once within the same event loop for multiple event tasks', () async {
        final tasks = <void Function()>[];
        coalesceZone.run(() {
          tasks.add(_eventTask(() => logs.add('eventTask1')));
          tasks.add(_eventTask(() => logs.add('eventTask2')));
        });
        for (final t in tasks) {
          t();
        }
        expect(logs, ['microTask empty', 'eventTask1', 'eventTask2']);
        await _scheduler();
        expect(logs, ['microTask empty', 'eventTask1', 'eventTask2', 'microTask empty']);
      });

      test(
          'should only emit onMicroTaskEmpty once within the same event loop for ngZone.run in '
          'onMicrotaskEmpty subscription', () async {
        final tasks = <void Function()>[];
        coalesceZone.onMicrotaskEmpty.listen((_) => coalesceZone.run(() {}));
        coalesceZone.run(() {
          tasks.add(_eventTask(() => logs.add('eventTask1')));
        });
        coalesceZone.run(() {
          tasks.add(_eventTask(() => logs.add('eventTask2')));
        });
        for (final t in tasks) {
          t();
        }
        expect(logs, ['microTask empty', 'microTask empty', 'eventTask1', 'eventTask2']);
        await settle(100);
        expect(logs, ['microTask empty', 'microTask empty', 'eventTask1', 'eventTask2', 'microTask empty']);
      });

      test(
          'should emit onMicroTaskEmpty once within the same event loop for not only event tasks, '
          'but event tasks are before other tasks', () async {
        final tasks = <void Function()>[];
        coalesceZone.run(() {
          tasks.add(_eventTask(() => logs.add('eventTask1')));
          tasks.add(_eventTask(() => logs.add('eventTask2')));
          tasks.add(_macroTaskInvoker(() => logs.add('macroTask')));
        });
        for (final t in tasks) {
          t();
        }
        expect(logs, ['microTask empty', 'eventTask1', 'eventTask2', 'macroTask']);
        await _scheduler();
        expect(logs, ['microTask empty', 'eventTask1', 'eventTask2', 'macroTask', 'microTask empty']);
      });

      test(
          'should emit multiple onMicroTaskEmpty within the same event loop for not only event tasks, '
          'but event tasks are after other tasks', () async {
        final tasks = <void Function()>[];
        coalesceZone.run(() {
          tasks.add(_macroTaskInvoker(() => logs.add('macroTask')));
          tasks.add(_eventTask(() => logs.add('eventTask1')));
          tasks.add(_eventTask(() => logs.add('eventTask2')));
        });
        for (final t in tasks) {
          t();
        }
        expect(logs, ['microTask empty', 'macroTask', 'microTask empty', 'eventTask1', 'eventTask2']);
        await _scheduler();
        expect(logs,
            ['microTask empty', 'macroTask', 'microTask empty', 'eventTask1', 'eventTask2', 'microTask empty']);
      });

      test('runTask is an event task', () async {
        coalesceZone.runTask(() => logs.add('task'));
        expect(logs, ['task']);
        await _scheduler();
        expect(logs, ['task', 'microTask empty']);
      });
    });

    group('shouldCoalesceRunChangeDetection = true', () {
      late NgZone coalesceZone;
      late List<String> logs;

      setUp(() {
        coalesceZone = NgZone(shouldCoalesceRunChangeDetection: true);
        logs = [];
        coalesceZone.onMicrotaskEmpty.listen((_) => logs.add('microTask empty'));
      });

      test('supersedes event coalescing', () {
        final zone = NgZone(shouldCoalesceEventChangeDetection: true, shouldCoalesceRunChangeDetection: true);
        expect(zone.shouldCoalesceEventChangeDetection, isFalse);
        expect(zone.shouldCoalesceRunChangeDetection, isTrue);
      });

      test('should run in requestAnimationFrame async', () async {
        coalesceZone.run(() {});
        expect(logs, isEmpty);
        await _scheduler();
        expect(logs, ['microTask empty']);
      });

      test('should only emit onMicroTaskEmpty once within the same event loop for multiple ngZone.run', () async {
        coalesceZone.run(() {});
        coalesceZone.run(() {});
        expect(logs, isEmpty);
        await _scheduler();
        expect(logs, ['microTask empty']);
      });

      test(
          'should only emit onMicroTaskEmpty once within the same event loop for ngZone.run in '
          'onMicrotaskEmpty subscription', () async {
        coalesceZone.onMicrotaskEmpty.listen((_) => coalesceZone.run(() {}));
        coalesceZone.run(() {});
        coalesceZone.run(() {});
        expect(logs, isEmpty);
        await settle(100);
        expect(logs, ['microTask empty']);
      });

      test('should only emit onMicroTaskEmpty once within the same event loop for multiple tasks', () async {
        final tasks = <void Function()>[];
        coalesceZone.run(() {
          tasks.add(_macroTaskInvoker(() => logs.add('macroTask')));
          tasks.add(_eventTask(() => logs.add('eventTask1')));
          tasks.add(_eventTask(() => logs.add('eventTask2')));
          tasks.add(_macroTaskInvoker(() => logs.add('macroTask')));
        });
        for (final t in tasks) {
          t();
        }
        expect(logs, ['macroTask', 'eventTask1', 'eventTask2', 'macroTask']);
        await _scheduler();
        expect(logs, ['macroTask', 'eventTask1', 'eventTask2', 'macroTask', 'microTask empty']);
      });

      test('a scheduler tick is not delayed', () {
        runSchedulerTick(coalesceZone, () {});
        expect(logs, ['microTask empty']);
      });
    });
  });

  group('event listeners', () {
    test('run unbound in the root zone', () {
      void cb(Object? _) {}
      expect(identical(Zone.root.run(() => bindEventListenerToZone<Object?>(cb)), cb), isTrue);
    });

    test('run in the zone that registered them', () {
      final zone = NgZone();
      final listener = zone.run(() => bindEventListenerToZone<int>((v) {
            expect(v, 1);
            NgZone.assertInAngularZone();
          }));
      var stable = 0;
      zone.onStable.listen((_) => stable++);
      listener(1);
      expect(stable, 1);
    });

    test('report errors to onError', () {
      final zone = NgZone();
      final errors = <Object>[];
      zone.onError.listen(errors.add);
      final listener = zone.run(() => bindEventListenerToZone<int>((v) => throw StateError('listener')));
      listener(1);
      expect(errors, [isA<StateError>()]);
    });
  });

  group('isInNgZone', () {
    test('includes child zones and child Angular zones', () {
      final zone = NgZone();
      expect(isInNgZone(zone), isFalse);
      zone.run(() => expect(isInNgZone(zone), isTrue));
      final child = zone.run(() => Zone.current.fork());
      child.run(() => expect(isInNgZone(zone), isTrue));
      final childAngular = zone.run(() => NgZone());
      childAngular.run(() => expect(isInNgZone(zone), isTrue));
      zone.runOutsideAngular(() => expect(isInNgZone(zone), isFalse));
      final other = Zone.root.run(() => NgZone());
      // `expect` must run in the test's zone, not in a root-zone child.
      expect(other.run(() => isInNgZone(zone)), isFalse);
      expect(isInNgZone(NoopNgZone()), isFalse);
    });
  });
}

/// A Zone.js event task: a listener bound in the current zone (what the
/// renderer does with DOM listeners), invoked later from outside.
void Function() _eventTask(void Function() fn) {
  final listener = bindEventListenerToZone<Object?>((_) => fn());
  return () => Zone.root.run(() => listener(null));
}

/// A Zone.js macrotask invoked by hand: a callback registered in the current
/// zone, run as a task from outside.
void Function() _macroTaskInvoker(void Function() fn) {
  final zone = Zone.current;
  final registered = zone.registerCallback(fn);
  return () => Zone.root.run(() => zone.runGuarded(registered));
}

/// Angular's `scheduler` (scheduleCallbackWithRafRace) as a future.
Future<void> _scheduler() {
  final c = Completer<void>();
  scheduleCallbackWithRafRace(c.complete);
  return c.future;
}

void commonTests() {
  group('hasPendingMicrotasks', () {
    test('should be false', () {
      expect(_zone.hasPendingMicrotasks, isFalse);
    });

    test('should be true', () {
      runNgZoneNoLog(() => scheduleMicrotask(() {}));
      expect(_zone.hasPendingMicrotasks, isTrue);
    });
  });

  group('hasPendingTimers', () {
    test('should be false', () {
      expect(_zone.hasPendingMacrotasks, isFalse);
    });

    test('should be true', () {
      runNgZoneNoLog(() => Timer(Duration.zero, () {}));
      expect(_zone.hasPendingMacrotasks, isTrue);
    });

    test('should be false once the timer has fired', () async {
      runNgZoneNoLog(() => Timer(Duration.zero, () {}));
      await settle();
      expect(_zone.hasPendingMacrotasks, isFalse);
    });

    test('should be false once the timer is cancelled', () {
      final timer = runNgZoneNoLog(() => Timer(const Duration(hours: 1), () {}));
      expect(_zone.hasPendingMacrotasks, isTrue);
      timer.cancel();
      expect(_zone.hasPendingMacrotasks, isFalse);
    });

    test('a periodic timer is pending until cancelled', () async {
      var ticks = 0;
      final timer = runNgZoneNoLog(() => Timer.periodic(const Duration(milliseconds: 1), (t) {
            if (++ticks == 3) t.cancel();
          }));
      expect(_zone.hasPendingMacrotasks, isTrue);
      await settle(50);
      expect(ticks, 3);
      expect(timer.isActive, isFalse);
      expect(_zone.hasPendingMacrotasks, isFalse);
    });
  });

  group('hasPendingAsyncTasks', () {
    test('should be true when microtask is scheduled', () {
      runNgZoneNoLog(() => scheduleMicrotask(() {}));
      expect(_zone.hasPendingMicrotasks, isTrue);
    });

    test('should be true when timer is scheduled', () {
      runNgZoneNoLog(() => Timer(Duration.zero, () {}));
      expect(_zone.hasPendingMacrotasks, isTrue);
    });
  });

  group('isInInnerZone', () {
    test('should return whether the code executes in the inner zone', () {
      expect(NgZone.isInAngularZone(), isFalse);
      runNgZoneNoLog(() {
        expect(NgZone.isInAngularZone(), isTrue);
      });
    });

    test('assertions', () {
      NgZone.assertNotInAngularZone();
      expect(NgZone.assertInAngularZone, throwsStateError);
      runNgZoneNoLog(() {
        NgZone.assertInAngularZone();
        expect(NgZone.assertNotInAngularZone, throwsStateError);
      });
    });
  });

  group('run', () {
    test('should return the body return value from run', () async {
      macroTask(() {
        expect(_zone.run(() => 6), 6);
      });
      await settle();
    });

    test('should return the body return value from runTask', () async {
      macroTask(() {
        expect(_zone.runTask(() => 6), 6);
      });
      await settle();
    });

    test('should call onUnstable and onMicrotaskEmpty', () async {
      runNgZoneNoLog(() => macroTask(_log.fn('run')));
      await settle();
      expect(_log.result(), 'onUnstable; run; onMicrotaskEmpty; onStable');
    });

    test('should call onStable once at the end of event', () async {
      // The zone loop runs onMicrotaskEmpty twice; onStable is only called
      // once at the end.
      runNgZoneNoLog(() => macroTask(_log.fn('run')));

      var times = 0;
      _zone.onMicrotaskEmpty.listen((_) {
        times++;
        _log.add('onMicrotaskEmpty $times');
        if (times < 2) {
          // Scheduling a microtask causes a second digest.
          runNgZoneNoLog(() => scheduleMicrotask(() {}));
        }
      });

      await settle();
      expect(
          _log.result(),
          'onUnstable; run; onMicrotaskEmpty; onMicrotaskEmpty 1; '
          'onMicrotaskEmpty; onMicrotaskEmpty 2; onStable');
    });

    test('should call standalone onStable', () async {
      runNgZoneNoLog(() => macroTask(_log.fn('run')));
      await settle();
      expect(_log.result(), 'onUnstable; run; onMicrotaskEmpty; onStable');
    });

    test('should run subscriber listeners in the subscription zone (outside)', () async {
      // Each subscriber fires a microtask outside the Angular zone (Dart
      // listeners run in their subscription zone; `xit` in Angular, where
      // RxJS subscribers run in the emitting zone).
      var turnStart = false;
      _zone.onUnstable.listen((_) {
        if (turnStart) throw StateError('Should not call this more than once');
        _log.add('onUnstable');
        scheduleMicrotask(() {});
        turnStart = true;
      });

      var turnDone = false;
      _zone.onMicrotaskEmpty.listen((_) {
        if (turnDone) throw StateError('Should not call this more than once');
        _log.add('onMicrotaskEmpty');
        scheduleMicrotask(() {});
        turnDone = true;
      });

      var eventDone = false;
      _zone.onStable.listen((_) {
        if (eventDone) throw StateError('Should not call this more than once');
        _log.add('onStable');
        scheduleMicrotask(() {});
        eventDone = true;
      });

      macroTask(() => _zone.run(_log.fn('run')));
      await settle();
      // Each event is logged twice: by the common loggers and these.
      expect(_log.result(),
          'onUnstable; onUnstable; run; onMicrotaskEmpty; onMicrotaskEmpty; onStable; onStable');
    });

    test('should run subscriber listeners in the subscription zone (inside)', () async {
      runNgZoneNoLog(() => macroTask(_log.fn('run')));

      // The only practical use-case to run a callback inside the zone is
      // change detection after "onMicrotaskEmpty". That's the only case
      // tested.
      var turnDone = false;
      _zone.onMicrotaskEmpty.listen((_) {
        _log.add('onMyMicrotaskEmpty');
        if (turnDone) return;
        _zone.run(() => scheduleMicrotask(() {}));
        turnDone = true;
      });

      await settle();
      expect(
          _log.result(),
          'onUnstable; run; onMicrotaskEmpty; onMyMicrotaskEmpty; '
          'onMicrotaskEmpty; onMyMicrotaskEmpty; onStable');
    });

    test('listeners subscribed inside the zone re-enter it without re-running the stability check', () async {
      runNgZoneNoLog(() => macroTask(_log.fn('run')));
      _zone.run(() {
        _zone.onStable.listen((_) {
          NgZone.assertInAngularZone();
          _log.add('onStable(inside)');
        });
      });
      // The run above stabilized the zone (with the listener registered).
      _log.items.clear();
      await settle();
      expect(_log.result(), 'onUnstable; run; onMicrotaskEmpty; onStable; onStable(inside)');
      expect(_zone.isStable, isTrue);
    });

    test('should run async tasks scheduled inside onStable outside Angular zone', () async {
      runNgZoneNoLog(() => macroTask(_log.fn('run')));

      _zone.onStable.listen((_) {
        NgZone.assertNotInAngularZone();
        _log.add('onMyTaskDone');
      });

      await settle();
      expect(_log.result(), 'onUnstable; run; onMicrotaskEmpty; onStable; onMyTaskDone');
    });

    test('should call onUnstable once before a turn and onMicrotaskEmpty once after the turn', () async {
      runNgZoneNoLog(() {
        macroTask(() {
          _log.add('run start');
          scheduleMicrotask(_log.fn('async'));
          _log.add('run end');
        });
      });

      await settle();
      // The microtask (async) is executed after the macrotask (run).
      expect(_log.result(), 'onUnstable; run start; run end; async; onMicrotaskEmpty; onStable');
    });

    test('should not run onUnstable and onMicrotaskEmpty for nested Zone.run', () async {
      runNgZoneNoLog(() {
        macroTask(() {
          _log.add('start run');
          _zone.run(() {
            _log.add('nested run');
            scheduleMicrotask(_log.fn('nested run microtask'));
          });
          _log.add('end run');
        });
      });

      await settle();
      expect(_log.result(),
          'onUnstable; start run; nested run; end run; nested run microtask; onMicrotaskEmpty; onStable');
    });

    test('should not run onUnstable and onMicrotaskEmpty for nested Zone.run invoked from onMicrotaskEmpty', () async {
      runNgZoneNoLog(() => macroTask(_log.fn('start run')));

      _zone.onMicrotaskEmpty.listen((_) {
        _log.add('onMicrotaskEmpty:started');
        _zone.run(() => _log.add('nested run'));
        _log.add('onMicrotaskEmpty:finished');
      });

      await settle();
      expect(
          _log.result(),
          'onUnstable; start run; onMicrotaskEmpty; onMicrotaskEmpty:started; nested run; '
          'onMicrotaskEmpty:finished; onStable');
    });

    test('should call onUnstable and onMicrotaskEmpty before and after each top-level run', () async {
      runNgZoneNoLog(() => macroTask(_log.fn('run1')));
      runNgZoneNoLog(() => macroTask(_log.fn('run2')));

      await settle();
      expect(_log.result(),
          'onUnstable; run1; onMicrotaskEmpty; onStable; onUnstable; run2; onMicrotaskEmpty; onStable');
    });

    test('should call onUnstable and onMicrotaskEmpty before and after each turn', () async {
      late Completer<String> a;
      late Completer<String> b;

      runNgZoneNoLog(() {
        macroTask(() {
          a = Completer<String>();
          b = Completer<String>();
          _log.add('run start');
          a.future.then(_log.fn('a then'));
          b.future.then(_log.fn('b then'));
        });
      });

      runNgZoneNoLog(() {
        macroTask(() {
          a.complete('a');
          b.complete('b');
        });
      });

      await settle();
      expect(_log.result(),
          'onUnstable; run start; onMicrotaskEmpty; onStable; onUnstable; a then; b then; onMicrotaskEmpty; onStable');
    });

    test('should run a function outside of the angular zone', () async {
      macroTask(() => _zone.runOutsideAngular(_log.fn('run')));
      await settle();
      expect(_log.result(), 'run');
    });

    test('should call onUnstable and onMicrotaskEmpty when an inner microtask is scheduled from outside angular',
        () async {
      late Completer<void> completer;

      macroTask(() {
        NgZone.assertNotInAngularZone();
        completer = Completer<void>();
      });

      runNgZoneNoLog(() {
        macroTask(() {
          NgZone.assertInAngularZone();
          completer.future.then(_log.fn('executedMicrotask'));
        });
      });

      macroTask(() {
        NgZone.assertNotInAngularZone();
        _log.add('scheduling a microtask');
        completer.complete();
      });

      await settle();
      expect(
          _log.result(),
          // First VM turn => setup the future's then.
          'onUnstable; onMicrotaskEmpty; onStable; '
          // Second VM turn (outside of angular).
          'scheduling a microtask; onUnstable; '
          // Third VM turn => execute the microtask (inside angular).
          'executedMicrotask; onMicrotaskEmpty; onStable');
    });

    test(
        'should call onUnstable only before executing a microtask scheduled in onMicrotaskEmpty '
        'and not onMicrotaskEmpty after executing the task', () async {
      runNgZoneNoLog(() => macroTask(_log.fn('run')));

      var ran = false;
      _zone.onMicrotaskEmpty.listen((_) {
        _log.add('onMicrotaskEmpty(begin)');
        if (!ran) {
          _zone.run(() {
            scheduleMicrotask(() {
              ran = true;
              _log.add('executedMicrotask');
            });
          });
        }
        _log.add('onMicrotaskEmpty(end)');
      });

      await settle();
      expect(
          _log.result(),
          // First VM turn => 'run' macrotask.
          'onUnstable; run; onMicrotaskEmpty; onMicrotaskEmpty(begin); onMicrotaskEmpty(end); '
          // Second microtask drain turn => microtask enqueued from onMicrotaskEmpty.
          'executedMicrotask; onMicrotaskEmpty; onMicrotaskEmpty(begin); onMicrotaskEmpty(end); onStable');
    });

    test(
        'should call onUnstable and onMicrotaskEmpty for a queueMicrotask in onMicrotaskEmpty triggered by '
        'a queueMicrotask in run', () async {
      runNgZoneNoLog(() {
        macroTask(() {
          _log.add('queueMicrotask');
          scheduleMicrotask(_log.fn('run(executeMicrotask)'));
        });
      });

      var ran = false;
      _zone.onMicrotaskEmpty.listen((_) {
        _log.add('onMicrotaskEmpty(begin)');
        if (!ran) {
          _log.add('onMicrotaskEmpty(queueMicrotask)');
          _zone.run(() {
            scheduleMicrotask(() {
              ran = true;
              _log.add('onMicrotaskEmpty(executeMicrotask)');
            });
          });
        }
        _log.add('onMicrotaskEmpty(end)');
      });

      await settle();
      expect(
          _log.result(),
          // First VM turn => a macrotask + the microtask it enqueues.
          'onUnstable; queueMicrotask; run(executeMicrotask); onMicrotaskEmpty; onMicrotaskEmpty(begin); '
          'onMicrotaskEmpty(queueMicrotask); onMicrotaskEmpty(end); '
          // Second VM turn => the microtask enqueued from onMicrotaskEmpty.
          'onMicrotaskEmpty(executeMicrotask); onMicrotaskEmpty; onMicrotaskEmpty(begin); onMicrotaskEmpty(end); '
          'onStable');
    });

    test('should execute promises scheduled in onUnstable before promises scheduled in run', () async {
      runNgZoneNoLog(() {
        macroTask(() {
          _log.add('run start');
          // Created inside the zone: a future created outside schedules its
          // listeners' microtasks outside (see ng_zone.dart).
          final resolved = Future<void>.value();
          resolved.then((_) {
            _log.add('promise then');
            resolved.then(_log.fn('promise foo'));
            return Future<void>.value();
          }).then(_log.fn('promise bar'));
          _log.add('run end');
        });
      });

      var donePromiseRan = false;
      var startPromiseRan = false;

      _zone.onUnstable.listen((_) {
        _log.add('onUnstable(begin)');
        if (!startPromiseRan) {
          _log.add('onUnstable(schedulePromise)');
          _zone.run(() => scheduleMicrotask(_log.fn('onUnstable(executePromise)')));
          startPromiseRan = true;
        }
        _log.add('onUnstable(end)');
      });

      _zone.onMicrotaskEmpty.listen((_) {
        _log.add('onMicrotaskEmpty(begin)');
        if (!donePromiseRan) {
          _log.add('onMicrotaskEmpty(schedulePromise)');
          _zone.run(() => scheduleMicrotask(_log.fn('onMicrotaskEmpty(executePromise)')));
          donePromiseRan = true;
        }
        _log.add('onMicrotaskEmpty(end)');
      });

      await settle();
      expect(
          _log.result(),
          // First VM turn: enqueue a microtask in onUnstable.
          'onUnstable; onUnstable(begin); onUnstable(schedulePromise); onUnstable(end); '
          // First VM turn: execute the macrotask which enqueues microtasks.
          'run start; run end; '
          // First VM turn: execute enqueued microtasks.
          'onUnstable(executePromise); promise then; promise foo; promise bar; onMicrotaskEmpty; '
          // First VM turn: onTurnEnd, enqueue a microtask.
          'onMicrotaskEmpty(begin); onMicrotaskEmpty(schedulePromise); onMicrotaskEmpty(end); '
          // Second VM turn: execute the microtask from onTurnEnd.
          'onMicrotaskEmpty(executePromise); onMicrotaskEmpty; onMicrotaskEmpty(begin); onMicrotaskEmpty(end); '
          'onStable');
    });

    test('should call onUnstable and onMicrotaskEmpty before and after each turn, respectively', () async {
      late Completer<void> a;
      late Completer<void> b;

      runNgZoneNoLog(() {
        macroTask(() {
          a = Completer<void>();
          b = Completer<void>();
          a.future.then(_log.fn('a then'));
          b.future.then(_log.fn('b then'));
          _log.add('run start');
        });
      });

      runNgZoneNoLog(() => Timer(const Duration(milliseconds: 10), () => a.complete()));
      runNgZoneNoLog(() => Timer(const Duration(milliseconds: 20), () => b.complete()));

      await settle(60);
      expect(
          _log.result(),
          // First VM turn.
          'onUnstable; run start; onMicrotaskEmpty; onStable; '
          // Second VM turn.
          'onUnstable; a then; onMicrotaskEmpty; onStable; '
          // Third VM turn.
          'onUnstable; b then; onMicrotaskEmpty; onStable');
    });

    test('should call onUnstable and onMicrotaskEmpty before and after (respectively) all turns in a chain',
        () async {
      runNgZoneNoLog(() {
        macroTask(() {
          _log.add('run start');
          scheduleMicrotask(() {
            _log.add('async1');
            scheduleMicrotask(_log.fn('async2'));
          });
          _log.add('run end');
        });
      });

      await settle();
      expect(_log.result(), 'onUnstable; run start; run end; async1; async2; onMicrotaskEmpty; onStable');
    });

    test('should call onUnstable and onMicrotaskEmpty for promises created outside of run body', () async {
      late Future<int> future;

      runNgZoneNoLog(() {
        macroTask(() {
          _zone.runOutsideAngular(() {
            future = Future<int>.value(4).then((x) => Future<int>.value(x));
          });

          future.then(_log.fn('promise then'));
          _log.add('zone run');
        });
      });

      await settle();
      expect(_log.result(),
          'onUnstable; zone run; onMicrotaskEmpty; onStable; onUnstable; promise then; onMicrotaskEmpty; onStable');
    });

    test('isStable follows the zone state', () async {
      expect(_zone.isStable, isTrue);
      bool? stableInside;
      _zone.run(() {
        stableInside = _zone.isStable;
        Timer(Duration.zero, () {});
      });
      expect(stableInside, isFalse);
      // No microtasks: stable again, with a pending macrotask.
      expect(_zone.isStable, isTrue);
      expect(_zone.hasPendingMacrotasks, isTrue);
      await settle();
      expect(_zone.hasPendingMacrotasks, isFalse);
    });
  });

  group('exceptions', () {
    test('should call the on error callback when it is invoked via zone.runGuarded', () async {
      final exception = StateError('sync');
      macroTask(() {
        expect(_zone.runGuarded<int>(() => throw exception), isNull);
      });
      await settle();
      expect(_errors, [same(exception)]);
    });

    test('should not call the on error callback but rethrow when it is invoked via zone.run', () async {
      final exception = StateError('sync');
      macroTask(() {
        expect(() => _zone.run<void>(() => throw exception), throwsA(same(exception)));
      });
      await settle();
      expect(_errors, isEmpty);
    });

    test('should call onError for errors from microtasks', () async {
      final exception = StateError('async');
      macroTask(() {
        _zone.run(() => scheduleMicrotask(() => throw exception));
      });
      await settle();
      expect(_errors, [same(exception)]);
    });

    test('should call onError for errors from timers and futures', () async {
      final e1 = StateError('timer');
      final e2 = StateError('future');
      _zone.run(() {
        Timer(Duration.zero, () => throw e1);
        Future<void>.delayed(Duration.zero).then((_) => throw e2);
      });
      await settle();
      expect(_errors, [same(e1), same(e2)]);
    });

    test('runTask reports errors to onError', () {
      final exception = StateError('task');
      expect(_zone.runTask<int>(() => throw exception), isNull);
      expect(_errors, [same(exception)]);
    });

    test('listenToNgZoneErrors receives the stack trace', () {
      final traces = <StackTrace>[];
      final remove = listenToNgZoneErrors(_zone, (e, st) => traces.add(st));
      _zone.runGuarded<void>(() => throw StateError('x'));
      remove();
      _zone.runGuarded<void>(() => throw StateError('y'));
      expect(traces, hasLength(1));
      expect(_errors, hasLength(2));
    });
  });
}
