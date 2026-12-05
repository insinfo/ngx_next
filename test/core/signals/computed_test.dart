import 'package:ngx_next/src/core/signals/primitives/primitives.dart'
    show ComputedNode, createWatch;
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:test/test.dart';

Matcher _throwsMessage(String message) =>
    throwsA(predicate((Object? e) => e.toString().contains(message)));

void main() {
  group('computed', () {
    test('should create computed', () {
      final counter = signal(0);
      var computedRunCount = 0;
      final double = computed(() => '${counter() * 2}:${++computedRunCount}');

      expect(double(), '0:1');
      counter.set(1);
      expect(double(), '2:2');
      expect(double(), '2:2');
      counter.set(2);
      expect(double(), '4:3');
      expect(double(), '4:3');
    });

    test('should be lazy: computation does not run until read', () {
      var runs = 0;
      final s = signal(1);
      final c = computed(() {
        runs++;
        return s() + 1;
      });
      expect(runs, 0);
      s.set(2);
      expect(runs, 0);
      expect(c(), 3);
      expect(runs, 1);
    });

    test('should not re-compute if there are no dependencies', () {
      var tick = 0;
      final c = computed(() => ++tick);
      expect(c(), 1);
      expect(c(), 1);
    });

    test('should not re-compute if the dependency value did not change', () {
      final counter = signal(0);
      var computedRunCount = 0;
      final double = computed(() => '${counter() * 2}:${++computedRunCount}');
      expect(double(), '0:1');
      counter.set(0);
      expect(double(), '0:1');
    });

    test('should chain computed', () {
      final name = signal('abc');
      final reverse = computed(() => name().split('').reversed.join());
      final upper = computed(() => reverse().toUpperCase());
      expect(upper(), 'CBA');
      name.set('foo');
      expect(upper(), 'OOF');
    });

    test('should evaluate computed only when subscribing', () {
      final name = signal('John');
      final age = signal(25);
      final show = signal(true);
      var computeCount = 0;
      final displayName = computed(() =>
          '${show() ? '${name()} aged ${age()}' : 'anonymous'}:${++computeCount}');

      expect(displayName(), 'John aged 25:1');
      show.set(false);
      expect(displayName(), 'anonymous:2');
      name.set('Bob');
      expect(displayName(), 'anonymous:2');
    });

    test('should detect simple dependency cycles', () {
      late Signal<Object?> a;
      a = computed(() => a());
      expect(() => a(), _throwsMessage('Detected cycle in computations.'));
    });

    test('should detect deep dependency cycles', () {
      late Signal<Object?> a, b, c, d;
      a = computed(() => b());
      b = computed(() => c());
      c = computed(() => d());
      d = computed(() => a());
      expect(() => a(), _throwsMessage('Detected cycle in computations.'));
    });

    test('should cache exceptions thrown until computed gets dirty again', () {
      final toggle = signal('KO');
      var runs = 0;
      final c = computed(() {
        runs++;
        final val = toggle();
        if (val == 'KO') throw StateError('KO');
        return val;
      });

      expect(() => c(), _throwsMessage('KO'));
      expect(() => c(), _throwsMessage('KO'));
      expect(runs, 1);

      toggle.set('OK');
      expect(c(), 'OK');
      expect(runs, 2);
    });

    test('rethrown cached errors keep their original type', () {
      final c = computed<int>(() => throw const FormatException('bad'));
      expect(() => c(), throwsFormatException);
      expect(() => c(), throwsFormatException);
    });

    test("should not update dependencies of computations when dependencies don't change",
        () {
      final source = signal(0);
      final isEven = computed(() => source() % 2 == 0);
      var updateCounter = 0;
      final updateTracker = computed(() {
        isEven();
        return updateCounter++;
      });

      updateTracker();
      expect(updateCounter, 1);
      source.set(1);
      updateTracker();
      expect(updateCounter, 2);
      source.set(3);
      updateTracker();
      expect(updateCounter, 2);
      source.set(4);
      updateTracker();
      expect(updateCounter, 3);
    });

    test('should not mark dirty computed signals that are dirty already', () {
      final source = signal('a');
      final derived = computed(() => source().toUpperCase());
      var watchCount = 0;
      final w = createWatch((_) => derived(), (_) => watchCount++, false);

      w.run();
      expect(watchCount, 0);
      source.set('b');
      expect(watchCount, 1);
      source.set('c');
      expect(watchCount, 1);
      w.run();
      expect(watchCount, 1);
      source.set('d');
      expect(watchCount, 2);
    });

    test('should allow signal creation within computed', () {
      final doubleCounter = computed(() {
        final counter = signal(1);
        return counter() * 2;
      });
      expect(doubleCounter(), 2);
    });

    test('should disallow writing to signals within computed', () {
      final source = signal(0, debugName: 'src');
      final illegal = computed(() {
        source.set(1);
        return 0;
      });
      expect(() => illegal(),
          _throwsMessage("not allowed in a `computed`. Signal: 'src'"));
    });

    test('should have a toString implementation', () {
      final counter = signal(1);
      expect(computed(() => counter() * 2).toString(), '[Computed: 2]');
      expect(computed(() => counter() * 2, debugName: 'double').toString(),
          '[Computed (double): 2]');
    });

    test('should set debugName when a debugName is provided', () {
      final s = signal(0);
      final node = reactiveNodeOf(computed(() => s(), debugName: 'cs'));
      expect(node.debugName, 'cs');
    });

    group('with custom equal', () {
      test('should cache exceptions thrown by equal', () {
        final s = signal(0);
        var computedRunCount = 0;
        var equalRunCount = 0;
        final c = computed(() {
          computedRunCount++;
          return s();
        }, equal: (int a, int b) {
          equalRunCount++;
          throw StateError('equal');
        });

        expect(c(), 0);
        expect(computedRunCount, 1);
        expect(equalRunCount, 0);

        s.set(1);
        expect(() => c(), _throwsMessage('equal'));
        expect(computedRunCount, 2);
        expect(equalRunCount, 1);

        expect(() => c(), _throwsMessage('equal'));
        expect(computedRunCount, 2);
        expect(equalRunCount, 1);
      });

      test('should not track signal reads inside equal', () {
        final value = signal(1.0);
        final epsilon = signal(0.5);
        var innerRunCount = 0;
        var equalRunCount = 0;
        final inner = computed(() {
          innerRunCount++;
          return value();
        }, equal: (double a, double b) {
          equalRunCount++;
          return (a - b).abs() < epsilon();
        });

        var outerRunCount = 0;
        final outer = computed(() {
          outerRunCount++;
          return inner();
        });

        expect(outer(), 1);
        expect(innerRunCount, 1);
        expect(outerRunCount, 1);

        value.set(1.2);
        expect(outer(), 1);
        expect(innerRunCount, 2);
        expect(equalRunCount, 1);
        expect(outerRunCount, 1);

        epsilon.set(0.1);
        expect(outer(), 1);
        expect(innerRunCount, 2);
        expect(equalRunCount, 1);
        expect(outerRunCount, 1);
      });

      test('should recover from exception', () {
        var shouldThrow = true;
        final source = signal(0);
        final derived = computed(source, equal: (int a, int b) {
          if (shouldThrow) throw StateError('equal');
          return defaultEquals(a, b);
        });

        expect(derived(), 0);
        source.set(1);
        expect(() => derived(), _throwsMessage('equal'));
        shouldThrow = false;
        source.set(2);
        expect(derived(), 2);
        expect((reactiveNodeOf(derived) as ComputedNode<int>).error, isNull);
      });
    });
  });

  group('glitch-free computations', () {
    test('should recompute only once for diamond dependency graph', () {
      var fullRecompute = 0;
      final name = signal('John Doe');
      final first = computed(() => name().split(' ')[0]);
      final last = computed(() => name().split(' ')[1]);
      final full = computed(() {
        fullRecompute++;
        return '${first()}/${last()}';
      });

      expect(full(), 'John/Doe');
      expect(fullRecompute, 1);
      name.set('Bob Fisher');
      expect(full(), 'Bob/Fisher');
      expect(fullRecompute, 2);
    });

    test('should recompute only once', () {
      final a = signal('a');
      final b = computed(() => '${a()}b');
      var cRecompute = 0;
      final c = computed(() => '${a()}|${b()}|${++cRecompute}');
      expect(c(), 'a|ab|1');
      a.set('A');
      expect(c(), 'A|Ab|2');
    });

    test('a live consumer never observes an inconsistent diamond', () {
      final a = signal(1);
      final b = computed(() => a() * 2);
      final c = computed(() => a() * 3);
      final seen = <String>[];
      final w = createWatch((_) => seen.add('${a()} ${b()} ${c()}'),
          (w) {}, false);
      w.run();
      a.set(2);
      w.run();
      a.set(3);
      w.run();
      expect(seen, ['1 2 3', '2 4 6', '3 6 9']);
      w.destroy();
    });
  });
}
