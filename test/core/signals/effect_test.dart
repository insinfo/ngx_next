import 'dart:async';

import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:test/test.dart';

Future<void> _microtasks() => Future<void>.delayed(Duration.zero);

void main() {
  late EffectScheduler previous;
  late QueueEffectScheduler scheduler;
  final errors = <Object>[];

  setUp(() {
    errors.clear();
    previous = EffectScheduler.instance;
    scheduler = QueueEffectScheduler(onError: (e, _) => errors.add(e));
    EffectScheduler.instance = scheduler;
  });
  tearDown(() => EffectScheduler.instance = previous);

  group('effect', () {
    test('runs once initially (scheduled, not synchronously)', () {
      var runs = 0;
      effect((_) => runs++);
      expect(runs, 0);
      expect(scheduler.hasPendingEffects, isTrue);
      scheduler.flush();
      expect(runs, 1);
      scheduler.flush();
      expect(runs, 1);
    });

    test('re-runs when a dependency changes, batched', () {
      final a = signal(1);
      final b = signal(2);
      final log = <int>[];
      effect((_) => log.add(a() + b()));
      scheduler.flush();
      a.set(10);
      b.set(20);
      expect(log, [3]);
      scheduler.flush();
      expect(log, [3, 30]);
    });

    test('does not re-run when a computed dependency is unchanged', () {
      final source = signal(0);
      final isEven = computed(() => source().isEven);
      var runs = 0;
      effect((_) {
        isEven();
        runs++;
      });
      scheduler.flush();
      source.set(2);
      scheduler.flush();
      expect(runs, 1);
      source.set(3);
      scheduler.flush();
      expect(runs, 2);
    });

    test('runs cleanup functions (LIFO) before the next run and on destroy',
        () {
      final s = signal(0);
      final log = <String>[];
      final ref = effect((onCleanup) {
        final v = s();
        log.add('run $v');
        onCleanup(() => log.add('cleanup-a $v'));
        onCleanup(() => log.add('cleanup-b $v'));
      });
      scheduler.flush();
      s.set(1);
      scheduler.flush();
      ref.destroy();
      expect(log, [
        'run 0',
        'cleanup-b 0',
        'cleanup-a 0',
        'run 1',
        'cleanup-b 1',
        'cleanup-a 1',
      ]);
    });

    test('cleanup reads are untracked', () {
      final s = signal(0);
      final other = signal(0);
      var runs = 0;
      effect((onCleanup) {
        runs++;
        s();
        onCleanup(() => other());
      });
      scheduler.flush();
      s.set(1);
      scheduler.flush();
      expect(runs, 2);
      other.set(1);
      scheduler.flush();
      expect(runs, 2);
    });

    test('destroy stops further runs and unsubscribes from producers', () {
      final s = signal(0);
      var runs = 0;
      final ref = effect((_) {
        s();
        runs++;
      });
      scheduler.flush();
      ref.destroy();
      s.set(1);
      scheduler.flush();
      expect(runs, 1);
      expect(scheduler.hasPendingEffects, isFalse);
    });

    test('destroying a dirty effect before it runs removes it from the queue',
        () {
      var runs = 0;
      final ref = effect((_) => runs++);
      ref.destroy();
      scheduler.flush();
      expect(runs, 0);
    });

    test('an effect destroyed by another effect during flush does not run', () {
      final s = signal(0);
      final log = <String>[];
      late EffectRef second;
      effect((_) {
        if (s() == 1) second.destroy();
        log.add('first');
      });
      second = effect((_) {
        s();
        log.add('second');
      });
      scheduler.flush();
      s.set(1);
      scheduler.flush();
      expect(log, ['first', 'second', 'first']);
    });

    test('allows writing signals inside effects and converges in one flush', () {
      final source = signal(1);
      final derived = signal(0);
      final log = <int>[];
      effect((_) => derived.set(source() * 2));
      effect((_) => log.add(derived()));
      scheduler.flush();
      expect(log, [2]);
      source.set(5);
      scheduler.flush();
      expect(log, [2, 10]);
    });

    test('writing an equal value to its own dependency does not loop', () {
      final s = signal(0);
      var runs = 0;
      effect((_) {
        runs++;
        s.set(s()); // equal value: no notification
      });
      scheduler.flush();
      expect(runs, 1);
      expect(scheduler.hasPendingEffects, isFalse);
    });

    test('self-updating effect stops once the value stabilises', () {
      final s = signal(0);
      var runs = 0;
      effect((_) {
        runs++;
        final v = s();
        if (v < 3) s.set(v + 1);
      });
      scheduler.flush();
      expect(s(), 3);
      expect(runs, 4);
    });

    test('errors are reported and do not prevent other effects from running',
        () {
      var ran = false;
      effect((_) => throw StateError('boom'));
      effect((_) => ran = true);
      scheduler.flush();
      expect(ran, isTrue);
      expect(errors.single, isA<StateError>());
    });

    test('cannot be created inside a reactive context', () {
      final c = computed(() => effect((_) {}));
      expect(() => c(), throwsStateError);
    });

    test('auto-destroys through the installed DestroyRegistrar', () {
      final callbacks = <void Function()>[];
      var unregistered = 0;
      final prev = setDestroyRegistrar((cb) {
        callbacks.add(cb);
        return () => unregistered++;
      });
      final s = signal(0);
      var runs = 0;
      try {
        effect((_) {
          s();
          runs++;
        });
        effect((_) {}, manualCleanup: true);
      } finally {
        setDestroyRegistrar(prev);
      }
      expect(callbacks, hasLength(1));
      scheduler.flush();
      for (final cb in callbacks) {
        cb(); // owner destroyed
      }
      expect(unregistered, 1);
      s.set(1);
      scheduler.flush();
      expect(runs, 1);
    });
  });

  group('zones', () {
    test('effects run in the zone they were created in, in order', () {
      final queue = QueueEffectScheduler();
      EffectScheduler.instance = queue;
      final s = signal(0);
      final log = <String>[];
      void create(String name) => effect((_) => log.add('$name ${s()} ${Zone.current[#name]}'));
      final a = Zone.current.fork(zoneValues: {#name: 'a'});
      final b = Zone.current.fork(zoneValues: {#name: 'b'});
      create('1');
      a.run(() => create('2'));
      a.run(() => create('3'));
      b.run(() => create('4'));
      create('5');
      queue.flush();
      expect(log, ['1 0 null', '2 0 a', '3 0 a', '4 0 b', '5 0 null']);
      log.clear();
      s.set(1);
      b.run(queue.flush);
      expect(log, ['1 1 null', '2 1 a', '3 1 a', '4 1 b', '5 1 null']);
    });
  });

  group('MicrotaskEffectScheduler', () {
    test('flushes dirty effects in a microtask, batching writes', () async {
      final micro = MicrotaskEffectScheduler();
      EffectScheduler.instance = micro;
      final s = signal(0);
      final log = <int>[];
      final ref = effect((_) => log.add(s()));
      expect(log, isEmpty);
      await _microtasks();
      expect(log, [0]);
      s.set(1);
      s.set(2);
      s.set(3);
      expect(log, [0]);
      await _microtasks();
      expect(log, [0, 3]);
      ref.destroy();
    });

    test('is the default scheduler', () {
      expect(previous, isA<MicrotaskEffectScheduler>());
    });
  });
}
