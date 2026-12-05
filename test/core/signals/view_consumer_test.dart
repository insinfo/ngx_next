import 'package:ngx_next/src/core/signals/primitives/primitives.dart'
    show ReactiveNodeKind, consumerIsLive;
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:test/test.dart';

void main() {
  group('ReactiveViewConsumer', () {
    test('calls onDirty when a signal read during run changes', () {
      var dirtyCalls = 0;
      final consumer = ReactiveViewConsumer(() => dirtyCalls++);
      final name = signal('a');
      final rendered = consumer.run(() => 'Hello ${name()}');
      expect(rendered, 'Hello a');
      expect(dirtyCalls, 0);
      name.set('b');
      expect(dirtyCalls, 1);
      expect(consumer.isDirty, isTrue);
    });

    test('notifies only once until the view is re-run', () {
      var dirtyCalls = 0;
      final consumer = ReactiveViewConsumer(() => dirtyCalls++);
      final s = signal(0);
      consumer.run(s.call);
      s.set(1);
      s.set(2);
      expect(dirtyCalls, 1);
      consumer.run(s.call);
      expect(consumer.isDirty, isFalse);
      s.set(3);
      expect(dirtyCalls, 2);
    });

    test('is notified through computed dependencies', () {
      var dirtyCalls = 0;
      final consumer = ReactiveViewConsumer(() => dirtyCalls++);
      final s = signal(1);
      final doubled = computed(() => s() * 2);
      consumer.run(doubled.call);
      s.set(2);
      expect(dirtyCalls, 1);
    });

    test('pollProducersForChange is false when a computed recomputes to an equal value',
        () {
      final consumer = ReactiveViewConsumer(() {});
      final s = signal(1);
      final parity = computed(() => s().isOdd);
      consumer.run(parity.call);
      s.set(3);
      expect(consumer.isDirty, isTrue);
      expect(consumer.pollProducersForChange(), isFalse);
      s.set(4);
      expect(consumer.pollProducersForChange(), isTrue);
    });

    test('unsubscribes from producers that are no longer read', () {
      var dirtyCalls = 0;
      final consumer = ReactiveViewConsumer(() => dirtyCalls++);
      final show = signal(true);
      final a = signal('a');
      final b = signal('b');
      String template() => show() ? a() : b();

      consumer.run(template);
      expect(reactiveNodeOf(a).consumers, isNotNull);
      show.set(false);
      expect(dirtyCalls, 1);
      consumer.run(template);
      expect(reactiveNodeOf(a).consumers, isNull);
      expect(reactiveNodeOf(b).consumers, isNotNull);

      a.set('A'); // no longer a dependency
      expect(dirtyCalls, 1);
      b.set('B');
      expect(dirtyCalls, 2);
    });

    test('destroy disconnects from all producers', () {
      var dirtyCalls = 0;
      final consumer = ReactiveViewConsumer(() => dirtyCalls++);
      final s = signal(0);
      final c = computed(() => s() + 1);
      consumer.run(() => s() + c());
      expect(consumerIsLive(reactiveNodeOf(c)), isTrue);
      consumer.destroy();
      expect(consumer.isDestroyed, isTrue);
      expect(consumer.hasProducers, isFalse);
      expect(reactiveNodeOf(s).consumers, isNull);
      expect(consumerIsLive(reactiveNodeOf(c)), isFalse);
      s.set(1);
      expect(dirtyCalls, 0);
      expect(() => consumer.run(() {}), throwsStateError);
    });

    test('disallows signal writes during run by default', () {
      final s = signal(0);
      final consumer = ReactiveViewConsumer(() {});
      expect(
        () => consumer.run(() => s.set(1)),
        throwsA(predicate(
            (Object? e) => e.toString().contains('template is being rendered'))),
      );
      final permissive = ReactiveViewConsumer(() {}, allowSignalWrites: true);
      permissive.run(() => s.set(2));
      expect(s(), 2);
    });

    test('nested view consumers track their own dependencies', () {
      var parentDirty = 0;
      var childDirty = 0;
      final parent = ReactiveViewConsumer(() => parentDirty++);
      final child = ReactiveViewConsumer(() => childDirty++);
      final p = signal(0);
      final ch = signal(0);
      parent.run(() {
        p();
        child.run(ch.call);
      });
      ch.set(1);
      expect(childDirty, 1);
      expect(parentDirty, 0);
      p.set(1);
      expect(parentDirty, 1);
      expect(parent.kind, ReactiveNodeKind.template);
    });

    test('run restores the previous active consumer when fn throws', () {
      final consumer = ReactiveViewConsumer(() {});
      final s = signal(0);
      expect(() => consumer.run<void>(() => throw StateError('x')),
          throwsStateError);
      // Reading outside must not be tracked by the consumer.
      s();
      expect(reactiveNodeOf(s).consumers, isNull);
    });
  });
}
