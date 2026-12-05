import 'package:ngx_next/src/core/signals/primitives/primitives.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:test/test.dart';

import 'effect_util.dart';

void _noop(Watch _) {}

void main() {
  tearDown(resetEffects);

  group('watchers', () {
    test('should create and run once, even without dependencies', () {
      var runs = 0;
      testingEffect((_) => runs++);
      flushEffects();
      expect(runs, 1);
    });

    test('should schedule on dependencies (signal) change', () {
      final count = signal(0);
      final runLog = <int>[];
      testingEffect((_) => runLog.add(count()));
      flushEffects();
      expect(runLog, [0]);
      count.set(1);
      flushEffects();
      expect(runLog, [0, 1]);
    });

    test('should not schedule when a previous dependency changes', () {
      int increment(int v) => v + 1;
      final countA = signal(0);
      final countB = signal(100);
      final useCountA = signal(true);
      final runLog = <int>[];
      testingEffect((_) => runLog.add(useCountA() ? countA() : countB()));

      flushEffects();
      expect(runLog, [0]);
      countB.update(increment);
      flushEffects();
      expect(runLog, [0]);
      countA.update(increment);
      flushEffects();
      expect(runLog, [0, 1]);
      useCountA.set(false);
      flushEffects();
      expect(runLog, [0, 1, 101]);
      countA.update(increment);
      flushEffects();
      expect(runLog, [0, 1, 101]);
    });

    test("should not update dependencies when dependencies don't change", () {
      final source = signal(0);
      final isEven = computed(() => source() % 2 == 0);
      var updateCounter = 0;
      testingEffect((_) {
        isEven();
        updateCounter++;
      });
      flushEffects();
      expect(updateCounter, 1);
      source.set(1);
      flushEffects();
      expect(updateCounter, 2);
      source.set(3);
      flushEffects();
      expect(updateCounter, 2);
      source.set(4);
      flushEffects();
      expect(updateCounter, 3);
    });

    test('should allow registering cleanup function from the watch logic', () {
      final source = signal(0);
      final seen = <int>[];
      testingEffect((onCleanup) {
        seen.add(source());
        onCleanup(() {
          if (seen.length == 2) seen.clear();
        });
      });
      flushEffects();
      expect(seen, [0]);
      source.update((c) => c + 1);
      flushEffects();
      expect(seen, [0, 1]);
      source.update((c) => c + 1);
      flushEffects();
      expect(seen, [2]);
    });

    test('should forget previously registered cleanup function when effect re-runs',
        () {
      final source = signal(0);
      final seen = <int>[];
      testingEffect((onCleanup) {
        final value = source();
        seen.add(value);
        if (value == 0) onCleanup(seen.clear);
      });
      flushEffects();
      expect(seen, [0]);
      source.set(2);
      flushEffects();
      expect(seen, [2]);
      source.set(3);
      flushEffects();
      expect(seen, [2, 3]);
    });

    test('should keep links alive in a dynamic graph', () {
      final decoy = signal(0);
      final dynamic = signal(0);
      final trigger = signal(false);
      var executed = 0;
      testingEffect((_) {
        if (executed == 0) decoy();
        dynamic();
        trigger();
        executed++;
      });
      flushEffects();
      expect(executed, 1);
      trigger.set(true);
      flushEffects();
      expect(executed, 2);
      decoy.update((v) => v + 1);
      flushEffects();
      expect(executed, 2);
      dynamic.update((v) => v + 1);
      flushEffects();
      expect(executed, 3);
    });

    test('should keep links alive when retriggered by a signal write', () {
      final a = signal(0);
      final trigger = signal(0);
      var executed = 0;
      testingEffect((_) {
        if (executed == 0) {
          a();
          a.update((v) => v + 1);
        }
        trigger();
        executed++;
      });
      flushEffects();
      expect(executed, 2);
      trigger.update((v) => v + 1);
      flushEffects();
      expect(executed, 3);
    });

    test('should throw an error when reading a signal during the notification phase',
        () {
      final source = signal(0);
      var ranScheduler = false;
      Object? error;
      final w = createWatch((_) => source(), (_) {
        ranScheduler = true;
        try {
          source();
        } catch (e) {
          error = e;
        }
      }, false);
      w.run();
      source.set(1);
      expect(ranScheduler, isTrue);
      expect(error, isA<StateError>());
    });

    test('should throw when a scheduler runs the watch synchronously', () {
      final source = signal(0);
      Object? error;
      final w = createWatch((_) => source(), (w) {
        try {
          w.run();
        } catch (e) {
          error = e;
        }
      }, false);
      w.run();
      source.set(1);
      expect(error, isA<StateError>());
    });

    group('destroy', () {
      test('should not run destroyed watchers', () {
        var watchRuns = 0;
        final watchRef = createWatch((_) => watchRuns++, _noop, false);
        watchRef.run();
        expect(watchRuns, 1);
        watchRef.destroy();
        watchRef.run();
        expect(watchRuns, 1);
      });

      test('should disconnect destroyed watches from the reactive graph', () {
        final counter = signal(0);
        var scheduleCount = 0;
        final watchRef =
            createWatch((_) => counter(), (_) => scheduleCount++, false);
        watchRef.run();
        expect(scheduleCount, 0);
        watchRef.destroy();
        counter.set(1);
        expect(scheduleCount, 0);
        expect(reactiveNodeOf(counter).consumers, isNull);
      });

      test('should not schedule destroyed watches', () {
        var scheduleCount = 0;
        final watchRef = createWatch((_) {}, (_) => scheduleCount++, false);
        expect(scheduleCount, 0);
        watchRef.notify();
        expect(scheduleCount, 1);
        watchRef.destroy();
        watchRef.notify();
        expect(scheduleCount, 1);
      });

      test('should not run cleanup functions after destroy', () {
        final counter = signal(0);
        var cleanupRuns = 0;
        final watchRef = createWatch((onCleanup) {
          counter();
          onCleanup(() => cleanupRuns++);
        }, _noop, false);
        watchRef.run();
        watchRef.destroy();
        expect(cleanupRuns, 1);
        watchRef.destroy();
        expect(cleanupRuns, 1);
      });
    });
  });

  group('non-reactive reads (untracked)', () {
    test('should read the latest value from signal', () {
      final counter = signal(0);
      expect(untracked(counter), 0);
      counter.set(1);
      expect(untracked(counter), 1);
    });

    test('should not add dependencies to computed when reading a value', () {
      final counter = signal(0);
      final double = computed(() => untracked(counter) * 2);
      expect(double(), 0);
      counter.set(2);
      expect(double(), 0);
    });

    test('should refresh computed value if stale and read non-reactively', () {
      final counter = signal(0);
      final double = computed(() => counter() * 2);
      expect(untracked(double), 0);
      counter.set(2);
      expect(untracked(double), 4);
    });

    test('should not make surrounding effect depend on the signal', () {
      final s = signal(1);
      final runLog = <int>[];
      testingEffect((_) => runLog.add(untracked(s)));
      flushEffects();
      expect(runLog, [1]);
      s.set(2);
      flushEffects();
      expect(runLog, [1]);
    });

    test('should schedule on dependencies (computed) change', () {
      final count = signal(0);
      final double = computed(() => count() * 2);
      final runLog = <int>[];
      testingEffect((_) => runLog.add(double()));
      flushEffects();
      expect(runLog, [0]);
      count.set(1);
      flushEffects();
      expect(runLog, [0, 2]);
    });

    test('should non-reactively read all signals accessed inside untracked', () {
      final first = signal('John');
      final last = signal('Doe');
      final runLog = <String>[];
      testingEffect((_) {
        untracked(() => runLog.add('${first()} ${last()}'));
      });
      flushEffects();
      expect(runLog, ['John Doe']);
      first.set('Patricia');
      flushEffects();
      expect(runLog, ['John Doe']);
      last.set('Garcia');
      flushEffects();
      expect(runLog, ['John Doe']);
    });

    test('restores the active consumer even if fn throws', () {
      final c = ReactiveNode();
      final prev = setActiveConsumer(c);
      try {
        expect(() => untracked<void>(() => throw StateError('x')),
            throwsStateError);
        expect(getActiveConsumer(), same(c));
      } finally {
        setActiveConsumer(prev);
      }
    });
  });
}
