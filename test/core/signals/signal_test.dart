import 'package:ngx_next/src/core/signals/primitives/primitives.dart'
    show
        ReactiveHookFn,
        ReactiveNode,
        setPostProducerCreatedFn,
        setPostSignalSetFn;
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:test/test.dart';

class _Box {
  _Box(this.value);
  final int value;
}

void main() {
  group('signals', () {
    test('should be a getter which reflects the set value', () {
      final state = signal(false);
      expect(state(), isFalse);
      state.set(true);
      expect(state(), isTrue);
    });

    test('should accept update function to set new value based on the previous one',
        () {
      final counter = signal(0);
      expect(counter(), 0);
      counter.update((c) => c + 1);
      expect(counter(), 1);
    });

    test('should not update signal when new value is equal to the previous one',
        () {
      final state =
          signal('aaa', equal: (String a, String b) => a.length == b.length);
      expect(state(), 'aaa');
      state.set('bbb');
      expect(state(), 'aaa');
      state.update((_) => 'ccc');
      expect(state(), 'aaa');
      state.set('d');
      expect(state(), 'd');
    });

    test('should not propagate change when the new value is equal to the previous one',
        () {
      final state =
          signal('aaa', equal: (String a, String b) => a.length == b.length);
      final upper = computed(() => state().toUpperCase());
      state.set('bbb');
      expect(upper(), 'AAA');
      state.update((_) => 'ccc');
      expect(upper(), 'AAA');
      state.set('d');
      expect(upper(), 'D');
    });

    test('should consider objects as equal based on their identity by default',
        () {
      Object stateValue = _Box(1);
      final state = signal<Object>(stateValue);
      var computeCount = 0;
      final derived =
          computed(() => '${state().runtimeType}:${++computeCount}');
      expect(derived(), '_Box:1');

      state.set(stateValue);
      expect(derived(), '_Box:1');

      stateValue = _Box(1);
      state.set(stateValue);
      expect(derived(), '_Box:2');

      stateValue = <int>[];
      state.set(stateValue);
      expect(derived(), 'List<int>:3');

      state.set(stateValue);
      expect(derived(), 'List<int>:3');
    });

    test('should compare strings and numbers by value (Object.is semantics)',
        () {
      final s = signal('ab');
      var runs = 0;
      final c = computed(() {
        runs++;
        return s();
      });
      c();
      // A runtime-built string that is not identical to the literal.
      s.set(['a', 'b'].join());
      c();
      expect(runs, 1);
      final n = signal(1.5);
      final m = computed(() {
        runs++;
        return n();
      });
      m();
      n.set(3.0 / 2);
      m();
      expect(runs, 2);
    });

    test('should invoke custom equality function even if references are the same',
        () {
      final state = _Box(0);
      final stateSignal = signal(state, equal: (_Box a, _Box b) => false);
      var computeCount = 0;
      final derived =
          computed(() => '${stateSignal().value}:${++computeCount}');
      expect(derived(), '0:1');
      stateSignal.set(state);
      expect(derived(), '0:2');
      stateSignal.update((s) => s);
      expect(derived(), '0:3');
    });

    test('should allow converting writable signals to their readonly counterpart',
        () {
      final counter = signal(0);
      final readOnlyCounter = counter.asReadonly();
      expect(readOnlyCounter, isNot(isA<WritableSignal<int>>()));
      expect(identical(counter.asReadonly(), readOnlyCounter), isTrue);

      final double = computed(() => readOnlyCounter() * 2);
      expect(double(), 0);
      counter.set(2);
      expect(double(), 4);
    });

    test('should have a toString implementation', () {
      expect(signal(false).toString(), '[Signal: false]');
      expect(signal(false, debugName: 'state').toString(),
          '[Signal (state): false]');
    });

    test('should set debugName when a debugName is provided', () {
      final node = reactiveNodeOf(signal(false, debugName: 'falseSignal'));
      expect(node.debugName, 'falseSignal');
    });

    test('isSignal / isWritableSignal', () {
      final s = signal(1);
      final c = computed(() => s());
      expect(isSignal(s), isTrue);
      expect(isSignal(c), isTrue);
      expect(isSignal(s.asReadonly()), isTrue);
      expect(isSignal(() => 1), isFalse);
      expect(isSignal(null), isFalse);
      expect(isWritableSignal(s), isTrue);
      expect(isWritableSignal(c), isFalse);
      expect(isWritableSignal(s.asReadonly()), isFalse);
      expect(isWritableSignal(linkedSignal(() => 1)), isTrue);
    });

    test('signals can be passed where a function is expected', () {
      final s = signal(3);
      int Function() getter = s;
      expect(getter(), 3);
      expect(untracked(s), 3);
    });

    group('optimizations', () {
      test('should not repeatedly poll a non-live node if no signals changed',
          () {
        final unrelated = signal(0);
        final source = signal(1);
        var computations = 0;
        final derived = computed(() {
          computations++;
          return source() * 2;
        });

        expect(derived(), 2);
        expect(computations, 1);

        final sourceNode = reactiveNodeOf(source);
        // Forcibly increment the version of the source signal.
        sourceNode.version++;

        // No signals were set since the last read: no polling.
        expect(derived(), 2);
        expect(computations, 1);

        unrelated.set(1);
        expect(derived(), 2);
        expect(computations, 2);
      });
    });

    group('post-signal-set functions', () {
      ReactiveHookFn? prev;
      var log = 0;
      setUp(() {
        log = 0;
        prev = setPostSignalSetFn((_) => log++);
      });
      tearDown(() => setPostSignalSetFn(prev));

      test('should call the post-signal-set fn when invoking .set()', () {
        signal(0).set(1);
        expect(log, 1);
      });

      test('should call the post-signal-set fn when invoking .update()', () {
        signal(0).update((c) => c + 2);
        expect(log, 1);
      });

      test("should not call the post-signal-set fn when the value doesn't change",
          () {
        signal(0).set(0);
        expect(log, 0);
      });

      test('should pass post-signal-set fn the node that was updated', () {
        final counter = signal(0, debugName: 'test-signal');
        ReactiveNode? node;
        setPostSignalSetFn((n) => node = n);
        counter.set(1);
        expect(node!.debugName, 'test-signal');
      });
    });

    test('should call the post-producer-created fn when signal is called', () {
      final kinds = <String>[];
      final prev = setPostProducerCreatedFn((n) => kinds.add(n.kind.name));
      final count = signal(0);
      computed(() => count() % 2 == 0);
      linkedSignal(() => count());
      expect(kinds, ['signal', 'computed', 'linkedSignal']);
      setPostProducerCreatedFn(prev);
    });
  });
}
