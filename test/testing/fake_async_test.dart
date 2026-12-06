// Port of angular/packages/core/test/fake_async_spec.ts (on dart:async
// zones: `setTimeout` is `Timer`, `setInterval` is `Timer.periodic`,
// resolved promises are completed futures).
import 'dart:async';

import 'package:ngx_next/src/core/clock.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

// A fresh future per use: a completed future schedules its listeners in the
// zone it was created in, so it must be created inside the fakeAsync zone.
Future<void> get resolved => Future<void>.value();

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('fake async', () {
    test('should run synchronous code', () {
      var ran = false;
      fakeAsync(() {
        ran = true;
      })();
      expect(ran, isTrue);
    });

    test('should throw on nested calls', () {
      expect(
          () => fakeAsync(() {
                fakeAsync(() => null)();
              })(),
          throwsA(isA<StateError>().having((e) => e.message, 'message', 'fakeAsync() calls can not be nested')));
    });

    test('should flush microtasks before returning', () {
      var thenRan = false;
      fakeAsync(() {
        resolved.then((_) => thenRan = true);
      })();
      expect(thenRan, isTrue);
    });

    test('should propagate the return value', () {
      expect(fakeAsync(() => 'foo')(), 'foo');
    });

    group('Future', () {
      test('should run asynchronous code', fakeAsync(() {
        var thenRan = false;
        resolved.then((_) => thenRan = true);
        expect(thenRan, isFalse);
        flushMicrotasks();
        expect(thenRan, isTrue);
      }));

      test('should run chained thens', fakeAsync(() {
        final log = <int>[];
        resolved.then((_) => log.add(1)).then((_) => log.add(2));
        expect(log, isEmpty);
        flushMicrotasks();
        expect(log, [1, 2]);
      }));

      test('should run Future created in Future', fakeAsync(() {
        final log = <int>[];
        resolved.then((_) {
          log.add(1);
          resolved.then((_) => log.add(2));
        });
        expect(log, isEmpty);
        flushMicrotasks();
        expect(log, [1, 2]);
      }));

      test('should complain if the test throws an exception during async calls', () {
        expect(
            () => fakeAsync(() {
                  resolved.then((_) => throw StateError('async'));
                  flushMicrotasks();
                })(),
            throwsStateError);
      });

      test('should complain if a test throws an exception', () {
        expect(() => fakeAsync(() => throw StateError('sync'))(),
            throwsA(isA<StateError>().having((e) => e.message, 'message', 'sync')));
      });

      test('async functions run to completion', fakeAsync(() {
        var done = false;
        Future<void> work() async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await resolved;
          done = true;
        }

        work();
        tick(99);
        expect(done, isFalse);
        tick(1);
        expect(done, isTrue);
      }));
    });

    group('timers', () {
      test('should run queued zero duration timer on zero tick', fakeAsync(() {
        var ran = false;
        Timer(Duration.zero, () => ran = true);
        expect(ran, isFalse);
        tick();
        expect(ran, isTrue);
      }));

      test('should run queued timer after sufficient clock ticks', fakeAsync(() {
        var ran = false;
        Timer(const Duration(milliseconds: 10), () => ran = true);
        tick(6);
        expect(ran, isFalse);
        tick(6);
        expect(ran, isTrue);
      }));

      test('should run new macro tasks created by timer callback', fakeAsync(() {
        var called = false;
        Timer(Duration.zero, () => Timer(Duration.zero, () => called = true));
        expect(called, isFalse);
        tick(0);
        expect(called, isTrue);
      }));

      test('should not queue nested timer on tick with processNewMacroTasksSynchronously=false', fakeAsync(() {
        var called = false;
        Timer(Duration.zero, () => Timer(Duration.zero, () => called = true));
        expect(called, isFalse);
        tick(0, false);
        expect(called, isFalse);
        flush();
        expect(called, isTrue);
      }));

      test('should run queued timer only once', fakeAsync(() {
        var cycles = 0;
        Timer(const Duration(milliseconds: 10), () => cycles++);
        tick(10);
        expect(cycles, 1);
        tick(10);
        expect(cycles, 1);
        tick(10);
        expect(cycles, 1);
      }));

      test('should not run cancelled timer', fakeAsync(() {
        var ran = false;
        final timer = Timer(const Duration(milliseconds: 10), () => ran = true);
        timer.cancel();
        tick(10);
        expect(ran, isFalse);
        expect(timer.isActive, isFalse);
      }));

      test('should throw an error on dangling timers', () {
        expect(
            () => fakeAsync(() {
                  Timer(const Duration(milliseconds: 10), () {});
                }, flush: false)(),
            throwsA(isA<StateError>().having((e) => e.message, 'message', '1 timer(s) still in the queue.')));
      });

      test('should throw an error on dangling periodic timers', () {
        expect(
            () => fakeAsync(() {
                  Timer.periodic(const Duration(milliseconds: 10), (_) {});
                }, flush: false)(),
            throwsA(isA<StateError>()
                .having((e) => e.message, 'message', '1 periodic timer(s) still in the queue.')));
      });

      test('flushes pending timers by default', () {
        var ran = false;
        fakeAsync(() {
          Timer(const Duration(seconds: 10), () => ran = true);
        })();
        expect(ran, isTrue);
      });

      test('should run periodic timers', fakeAsync(() {
        var cycles = 0;
        final timer = Timer.periodic(const Duration(milliseconds: 10), (_) => cycles++);
        tick(10);
        expect(cycles, 1);
        tick(10);
        expect(cycles, 2);
        tick(10);
        expect(cycles, 3);
        expect(timer.tick, 3);
        timer.cancel();
      }));

      test('should not run cancelled periodic timer', fakeAsync(() {
        var ran = false;
        Timer.periodic(const Duration(milliseconds: 10), (_) => ran = true).cancel();
        tick(10);
        expect(ran, isFalse);
      }));

      test('should be able to cancel periodic timers from a callback', fakeAsync(() {
        var cycles = 0;
        Timer.periodic(const Duration(milliseconds: 10), (t) {
          cycles++;
          t.cancel();
        });
        tick(10);
        expect(cycles, 1);
        tick(10);
        expect(cycles, 1);
      }));

      // zone.js runs a discarded periodic timer once more (its next run is
      // already queued); Dart timers are removed from the queue directly.
      test('should clear periodic timers', fakeAsync(() {
        var cycles = 0;
        Timer.periodic(const Duration(milliseconds: 10), (_) => cycles++);
        tick(10);
        expect(cycles, 1);
        discardPeriodicTasks();
        tick(10);
        tick(10);
        expect(cycles, 1);
      }));

      test('should process microtasks before timers', fakeAsync(() {
        final log = <String>[];
        resolved.then((_) => log.add('microtask'));
        Timer(const Duration(milliseconds: 9), () => log.add('timer'));
        final timer = Timer.periodic(const Duration(milliseconds: 10), (_) => log.add('periodic timer'));
        expect(log, isEmpty);
        tick(10);
        expect(log, ['microtask', 'timer', 'periodic timer']);
        timer.cancel();
      }));

      test('should process micro-tasks created in timers before next timers', fakeAsync(() {
        final log = <String>[];
        resolved.then((_) => log.add('microtask'));
        Timer(const Duration(milliseconds: 9), () {
          log.add('timer');
          resolved.then((_) => log.add('t microtask'));
        });
        final timer = Timer.periodic(const Duration(milliseconds: 10), (_) {
          log.add('periodic timer');
          resolved.then((_) => log.add('pt microtask'));
        });
        tick(10);
        expect(log, ['microtask', 'timer', 't microtask', 'periodic timer', 'pt microtask']);
        tick(10);
        expect(log, [
          'microtask', 'timer', 't microtask', 'periodic timer', 'pt microtask', //
          'periodic timer', 'pt microtask',
        ]);
        timer.cancel();
      }));

      test('should flush tasks', fakeAsync(() {
        var ran = false;
        Timer(const Duration(milliseconds: 10), () => ran = true);
        flush();
        expect(ran, isTrue);
      }));

      test('should flush multiple tasks', fakeAsync(() {
        var ran = false;
        var ran2 = false;
        Timer(const Duration(milliseconds: 10), () => ran = true);
        Timer(const Duration(milliseconds: 30), () => ran2 = true);
        final elapsed = flush();
        expect(ran, isTrue);
        expect(ran2, isTrue);
        expect(elapsed, 30);
      }));

      test('should move periodic tasks', fakeAsync(() {
        var ran = false;
        var count = 0;
        Timer.periodic(const Duration(milliseconds: 10), (_) => count++);
        Timer(const Duration(milliseconds: 35), () => ran = true);
        final elapsed = flush();
        expect(count, 3);
        expect(ran, isTrue);
        expect(elapsed, 35);
        discardPeriodicTasks();
      }));

      test('flush fails on polling timeouts', fakeAsync(() {
        void poll() => Timer(const Duration(milliseconds: 1), poll);
        poll();
        expect(
            () => flush(5),
            throwsA(isA<StateError>().having((e) => e.message, 'message',
                'flush failed after reaching the limit of 5 tasks. Does your code use a polling timeout?')));
        resetFakeAsyncZone();
      }));
    });

    group('outside of the fakeAsync zone', () {
      const message = 'The code should be running in the fakeAsync zone to call this function';
      test('calling flushMicrotasks should throw', () {
        expect(flushMicrotasks, throwsA(isA<StateError>().having((e) => e.message, 'message', message)));
      });
      test('calling tick should throw', () {
        expect(tick, throwsA(isA<StateError>().having((e) => e.message, 'message', message)));
      });
      test('calling flush should throw', () {
        expect(flush, throwsA(isA<StateError>().having((e) => e.message, 'message', message)));
      });
      test('calling discardPeriodicTasks should throw', () {
        expect(discardPeriodicTasks, throwsA(isA<StateError>().having((e) => e.message, 'message', message)));
      });
    });

    test('the framework clock follows the virtual time', fakeAsync(() {
      final start = clockNowMillis();
      tick(1500);
      expect(clockNowMillis() - start, 1500);
      expect(isInFakeAsyncZone, isTrue);
    }));
  });

  group('fakeAsync with TestBed', () {
    test('runs scheduled change detection on flushMicrotasks', fakeAsync(() {
      final fixture = TestBed.createComponent(Thing1NgDef);
      expect(textContentOf(fixture.nativeElement), '');
      flushMicrotasks();
      expect(textContentOf(fixture.nativeElement), '1');
      fixture.componentInstance.state.set(5);
      expect(textContentOf(fixture.nativeElement), '1');
      flushMicrotasks();
      expect(textContentOf(fixture.nativeElement), '5');
    }));

    test('advances timers used by components', fakeAsync(() {
      final fixture = TestBed.createComponent(TimerCmpNgDef);
      fixture.detectChanges();
      fixture.componentInstance.later(300);
      tick(299);
      expect(textContentOf(fixture.nativeElement), 'start');
      tick(1);
      expect(textContentOf(fixture.nativeElement), 'after 300');
      expect(fixture.isStable(), isTrue);
    }));
  });
}
