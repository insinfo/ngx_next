// The idle and timer schedulers of `@defer`. Port of the IdleScheduler suite
// of angular/packages/core/test/acceptance/defer_spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/defer/application_triggers.dart';
import 'package:ngx_next/src/core/defer/idle_service.dart';
import 'package:ngx_next/src/core/defer/timer_scheduler.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

class Idle implements IdleService {
  final List<void Function([IdleDeadline?])> callbacks = [];
  final List<int?> timeouts = [];
  final List<int> cancelled = [];

  @override
  int requestOnIdle(void Function([IdleDeadline? deadline]) callback, {int? timeout}) {
    callbacks.add(callback);
    timeouts.add(timeout);
    return callbacks.length - 1;
  }

  @override
  void cancelOnIdle(int id) => cancelled.add(id);
}

class Deadline implements IdleDeadline {
  Deadline(this.remaining, {this.didTimeout = false});

  /// The time left each time it is asked, the last one repeated.
  final List<double> remaining;
  @override
  final bool didTimeout;
  @override
  double timeRemaining() => remaining.length > 1 ? remaining.removeAt(0) : remaining.single;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('IdleScheduler', () {
    late Idle idle;
    late IdleScheduler scheduler;
    late List<String> log;
    final enough = Deadline([10]);

    setUp(() {
      idle = Idle();
      log = [];
      TestBed.configureTestingModule(providers: [ValueProvider(IDLE_SERVICE, idle)]);
      scheduler = TestBed.inject<IdleScheduler>(idleSchedulerToken);
    });

    void Function() add(String name, {int? timeout, void Function()? body}) {
      void callback() {
        log.add(name);
        body?.call();
      }

      scheduler.add(callback, timeout: timeout);
      return callback;
    }

    test('runs the callbacks of a request while there is time', () {
      add('1');
      add('2');
      expect(idle.callbacks, hasLength(1));
      idle.callbacks[0](enough);
      expect(log, ['1', '2']);
      expect(idle.callbacks, hasLength(1));
    });

    test('leaves the others to another request when the time is over', () {
      add('1');
      add('2');
      add('3');
      idle.callbacks[0](Deadline([10, 0]));
      expect(log, ['1', '2']);
      expect(idle.callbacks, hasLength(2));
      idle.callbacks[1](enough);
      expect(log, ['1', '2', '3']);
      expect(idle.callbacks, hasLength(2));
    });

    test('runs all of them after a timeout, or without a deadline', () {
      add('1');
      add('2');
      idle.callbacks[0](Deadline([0], didTimeout: true));
      expect(log, ['1', '2']);
      add('3');
      add('4');
      idle.callbacks[1]();
      expect(log, ['1', '2', '3', '4']);
      expect(idle.callbacks, hasLength(2));
    });

    test('makes a request for each timeout', () {
      add('none');
      add('500', timeout: 500);
      add('200', timeout: 200);
      add('500 too', timeout: 500);
      expect(idle.timeouts, [null, 500, 200]);
      idle.callbacks[2](Deadline([0], didTimeout: true));
      expect(log, ['200']);
      idle.callbacks[1](Deadline([0], didTimeout: true));
      expect(log, ['200', '500', '500 too']);
      idle.callbacks[0](enough);
      expect(log.last, 'none');
    });

    test('a callback added by another one runs with it if there is time', () {
      add('a', body: () => add('b'));
      idle.callbacks[0](enough);
      expect(log, ['a', 'b']);
      expect(idle.callbacks, hasLength(1));
      add('c', body: () => add('d'));
      idle.callbacks[1](Deadline([0]));
      expect(log, ['a', 'b', 'c']);
      expect(idle.callbacks, hasLength(3));
      idle.callbacks[2](enough);
      expect(log.last, 'd');
    });

    test('a callback added by another one with another timeout has its own request', () {
      add('a', body: () => add('b', timeout: 500));
      idle.callbacks[0](enough);
      expect(log, ['a']);
      expect(idle.timeouts, [null, 500]);
      idle.callbacks[1](enough);
      expect(log, ['a', 'b']);
    });

    test('skips the callbacks removed by another one', () {
      late void Function() b, d;
      add('a', body: () {
        scheduler.remove(b);
        scheduler.remove(d);
      });
      b = add('b');
      add('c');
      d = add('d');
      idle.callbacks[0](enough);
      expect(log, ['a', 'c']);
      expect(idle.callbacks, hasLength(1));
    });

    test('ignores the removal of callbacks that ran', () {
      late void Function() a;
      a = add('a');
      add('b', body: () => scheduler.remove(a));
      idle.callbacks[0](enough);
      expect(log, ['a', 'b']);
      expect(idle.callbacks, hasLength(1));
    });

    test('cancels the request of a removed last callback', () {
      final a = add('a'), b = add('b');
      scheduler.remove(a);
      expect(idle.cancelled, isEmpty);
      scheduler.remove(b);
      expect(idle.cancelled, [0]);
    });

    for (final byDestroying in [false, true]) {
      test('cancels a request made while another ran, ${byDestroying ? 'when destroyed' : 'when its callback is removed'}',
          () {
        late void Function() a, b;
        a = add('a', body: () {
          scheduler.remove(a);
          b = add('b');
        });
        idle.callbacks[0](enough);
        expect(log, ['a']);
        expect(idle.callbacks, hasLength(2));
        idle.cancelled.clear();
        byDestroying ? TestBed.resetTestingModule() : scheduler.remove(b);
        expect(idle.cancelled, [1]);
      });
    }

    test('runs the other callbacks later when one throws', () {
      add('a', body: () => throw StateError('a'));
      add('b');
      expect(() => idle.callbacks[0](enough), throwsStateError);
      expect(idle.callbacks, hasLength(2));
      idle.callbacks[1](enough);
      expect(log, ['a', 'b']);
    });
  });

  group('TimerScheduler', () {
    late TimerScheduler scheduler;
    late List<String> log;
    setUp(() {
      log = [];
      scheduler = TestBed.inject<TimerScheduler>(timerSchedulerToken);
    });

    test('runs callbacks when their time comes, whatever the order', fakeAsync(() {
      scheduler.add(300, () => log.add('300'));
      scheduler.add(100, () => log.add('100'));
      scheduler.add(200, () => log.add('200'));
      for (final expected in [<String>[], ['100'], ['100', '200'], ['100', '200', '300']]) {
        tick(50);
        expect(log, expected);
        tick(50);
      }
    }));

    test('may cancel them, even while others run', fakeAsync(() {
      late void Function() cancel;
      scheduler.add(100, () {
        log.add('a');
        cancel();
      });
      cancel = scheduler.add(100, () => log.add('b'));
      scheduler.add(200, () => log.add('c'))();
      tick(300);
      expect(log, ['a']);
    }));

    test('callbacks may add others', fakeAsync(() {
      scheduler.add(100, () => scheduler.add(50, () => log.add('nested')));
      tick(100);
      expect(log, isEmpty);
      tick(50);
      expect(log, ['nested']);
    }));
  });

  test('a service provided by the application schedules the callbacks of its triggers', () {
    final idle = Idle();
    const token = InjectionToken<IdleService>('idle');
    TestBed.configureTestingModule(providers: [ValueProvider(token, idle), provideIdleServiceWith(token)]);
    final triggers = deferTriggersOf(TestBed.inject<Injector>(Injector));
    var calls = 0;
    void callback() => calls++;
    final removeFirst = triggers.onIdle(callback);
    triggers.onIdle(callback);
    expect(idle.callbacks, hasLength(1));
    removeFirst();
    idle.callbacks.single();
    expect(calls, 1);
  });
}
