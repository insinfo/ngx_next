import 'package:ngx_next/src/core/signals/primitives/primitives.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:test/test.dart';

int _countConsumers(ReactiveNode node) {
  var n = 0;
  for (var l = node.consumers; l != null; l = l.nextConsumer) {
    n++;
  }
  return n;
}

int _countProducers(ReactiveNode node) {
  var n = 0;
  for (var l = node.producers; l != null; l = l.nextProducer) {
    n++;
  }
  return n;
}

void main() {
  group('live / non-live consumers', () {
    test('a non-live computed is not retained by its producer', () {
      final source = signal(0);
      final derived = computed(() => source() + 1);
      expect(derived(), 1);
      final sourceNode = reactiveNodeOf(source);
      final derivedNode = reactiveNodeOf(derived);
      // Consumer -> producer edge exists...
      expect(_countProducers(derivedNode), 1);
      // ...but the producer holds no reference back to the computed.
      expect(sourceNode.consumers, isNull);
      expect(sourceNode.consumersTail, isNull);
      expect(derivedNode.producers!.prevConsumer, isNull);
      expect(consumerIsLive(derivedNode), isFalse);
    });

    test('destroyed watch is unlinked even when a non-live computed reads the same producer',
        () {
      // Port of signal_graph_leak_spec.ts (structural instead of GC-based).
      final source = signal(0);
      final watch = createWatch((_) => source(), (_) {}, true);
      watch.run();
      final derived = computed(() => source() + 1);
      derived();
      final sourceNode = reactiveNodeOf(source);
      expect(_countConsumers(sourceNode), 1);
      final derivedLink = reactiveNodeOf(derived).producers!;
      watch.destroy();
      expect(sourceNode.consumers, isNull);
      expect(sourceNode.consumersTail, isNull);
      // The computed's link must not point into the (removed) consumer list.
      expect(derivedLink.prevConsumer, isNull);
      expect(derivedLink.nextConsumer, isNull);
    });

    test('repeated create/destroy cycles do not accumulate consumers', () {
      final source = signal(0);
      final derived = computed(() => source() + 1);
      derived();
      for (var i = 0; i < 5; i++) {
        final w = createWatch((_) => source(), (_) {}, true);
        w.run();
        derived();
        w.destroy();
      }
      expect(reactiveNodeOf(source).consumers, isNull);
    });

    test('a computed becomes live when read by a live consumer and non-live after',
        () {
      final source = signal(0);
      final derived = computed(() => source() * 2);
      final sourceNode = reactiveNodeOf(source);
      final derivedNode = reactiveNodeOf(derived);

      derived();
      expect(consumerIsLive(derivedNode), isFalse);
      expect(sourceNode.consumers, isNull);

      final w = createWatch((_) => derived(), (_) {}, false);
      w.run();
      expect(consumerIsLive(derivedNode), isTrue);
      expect(identical(sourceNode.consumers!.consumer, derivedNode), isTrue);

      w.destroy();
      expect(consumerIsLive(derivedNode), isFalse);
      // Transitively unlinked from its own producers.
      expect(sourceNode.consumers, isNull);
      // Still works lazily afterwards.
      source.set(5);
      expect(derived(), 10);
    });

    test('two live consumers share a producer; removing one keeps the other', () {
      final source = signal(0);
      var aRuns = 0, bRuns = 0;
      final a = createWatch((_) => source(), (_) => aRuns++, false);
      final b = createWatch((_) => source(), (_) => bRuns++, false);
      a.run();
      b.run();
      expect(_countConsumers(reactiveNodeOf(source)), 2);
      a.destroy();
      expect(_countConsumers(reactiveNodeOf(source)), 1);
      source.set(1);
      expect(aRuns, 0);
      expect(bRuns, 1);
      b.destroy();
    });

    test('live computed skips polling when clean', () {
      final source = signal(1);
      var runs = 0;
      final derived = computed(() {
        runs++;
        return source();
      });
      final w = createWatch((_) => derived(), (_) {}, false);
      w.run();
      expect(runs, 1);
      // Unrelated write bumps the epoch; live+clean computed must not poll.
      reactiveNodeOf(source).version++; // would force recompute if polled
      signal(0).set(1);
      derived();
      expect(runs, 1);
      w.destroy();
    });

    test('reading the same producer repeatedly creates a single edge', () {
      final s = signal(1);
      final c = computed(() => s() + s() + s());
      expect(c(), 3);
      expect(_countProducers(reactiveNodeOf(c)), 1);
    });

    test('alternating reads reuse existing links', () {
      final a = signal(1);
      final b = signal(2);
      final w = createWatch((_) {
        a();
        b();
        a();
        b();
      }, (_) {}, false);
      w.run();
      expect(_countConsumers(reactiveNodeOf(a)), 1);
      expect(_countConsumers(reactiveNodeOf(b)), 1);
      a.set(3);
      w.run();
      expect(_countConsumers(reactiveNodeOf(a)), 1);
      expect(_countConsumers(reactiveNodeOf(b)), 1);
      w.destroy();
    });

    test('epoch increments only on actual value changes', () {
      final s = signal(0);
      final before = currentEpoch;
      s.set(0);
      expect(currentEpoch, before);
      s.set(1);
      expect(currentEpoch, before + 1);
    });

    test('consumerAllowSignalWrites guards writes from the active consumer', () {
      final s = signal(0);
      final node = ReactiveNode();
      final prev = consumerBeforeComputation(node);
      try {
        expect(producerUpdatesAllowed(), isFalse);
        expect(() => s.set(1), throwsStateError);
      } finally {
        consumerAfterComputation(node, prev);
      }
      expect(producerUpdatesAllowed(), isTrue);
    });

    test('custom invalid-write error function is used', () {
      final prev = setThrowInvalidWriteToSignalError(
          (node) => throw ArgumentError('custom ${node.kind.name}'));
      try {
        final s = signal(0);
        final c = computed(() {
          s.set(1);
          return 0;
        });
        expect(() => c(), throwsArgumentError);
      } finally {
        setThrowInvalidWriteToSignalError(prev);
      }
    });
  });
}
