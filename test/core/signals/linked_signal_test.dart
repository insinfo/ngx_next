import 'package:ngx_next/src/core/signals/primitives/primitives.dart'
    show LinkedSignalNode, setPostProducerCreatedFn;
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:test/test.dart';

import 'effect_util.dart';

Matcher _throwsMessage(String message) =>
    throwsA(predicate((Object? e) => e.toString().contains(message)));

void main() {
  tearDown(resetEffects);

  group('linkedSignal', () {
    test('should conform to the writable signals contract', () {
      final firstLetter = linkedSignalFrom<String, String>(
        source: signal('foo'),
        computation: (str, _) => str[0],
      );
      expect(isSignal(firstLetter), isTrue);

      firstLetter.set('a');
      expect(firstLetter(), 'a');
      firstLetter.update((_) => 'b');
      expect(firstLetter(), 'b');

      final readonly = firstLetter.asReadonly();
      expect(readonly(), 'b');
      firstLetter.set('c');
      expect(readonly(), 'c');
      expect(firstLetter.toString(), '[LinkedSignal: c]');
    });

    test('should conform to the writable signals contract - shorthand', () {
      final str = signal('foo');
      final firstLetter = linkedSignal(() => str()[0]);
      expect(isSignal(firstLetter), isTrue);
      firstLetter.set('a');
      expect(firstLetter(), 'a');
      firstLetter.update((_) => 'b');
      expect(firstLetter(), 'b');
      final readonly = firstLetter.asReadonly();
      expect(readonly(), 'b');
      firstLetter.set('c');
      expect(readonly(), 'c');
    });

    test('should support debugName', () {
      final options = signal(['apple', 'banana', 'fig']);
      final choice = linkedSignalFrom<List<String>, String>(
        source: options,
        computation: (o, _) => o[0],
        debugName: 'TestChoice',
      );
      expect(choice(), 'apple');
      expect(choice.toString(), '[LinkedSignal (TestChoice): apple]');
      expect(linkedSignal(() => 'apple', debugName: 'X').toString(),
          '[LinkedSignal (X): apple]');
    });

    test('should update when the source changes', () {
      final options = signal(['apple', 'banana', 'fig']);
      final choice = linkedSignalFrom<List<String>, String>(
        source: options,
        computation: (o, _) => o[0],
      );
      expect(choice(), 'apple');
      choice.set('fig');
      expect(choice(), 'fig');
      options.set(['orange', 'apple', 'pomegranate']);
      expect(choice(), 'orange');
    });

    test('should expose previous source in the computation function', () {
      final options = signal(['apple', 'banana', 'fig']);
      final choice = linkedSignalFrom<List<String>, String>(
        source: options,
        computation: (options, previous) {
          if (previous != null && options.contains(previous.value)) {
            return previous.value;
          }
          return options[0];
        },
      );
      expect(choice(), 'apple');
      options.set(['orange', 'apple', 'pomegranate']);
      expect(choice(), 'apple');
    });

    test('should expose previous value in a larger reactive graph', () {
      final options = signal(['apple', 'banana', 'fig']);
      final choice = linkedSignalFrom<List<String>, int>(
        source: options,
        computation: (options, previous) {
          if (previous != null) {
            final prevChoice = previous.source[previous.value];
            final newIdx = options.indexOf(prevChoice);
            return newIdx == -1 ? 0 : newIdx;
          }
          return 0;
        },
      );
      final doubleChoice = computed(() => choice() * 2);
      expect(doubleChoice(), 0);
      choice.set(2); // fig
      options.set(['banana', 'fig', 'apple']);
      expect(doubleChoice(), 2);
      expect(choice(), 1);
    });

    test('should not update the value if the new choice is considered equal',
        () {
      final counter = signal(0);
      final choice = linkedSignalFrom<int, int>(
        source: counter,
        computation: (c, _) => c,
        equal: (a, b) => true,
      );
      expect(choice(), 0);
      counter.update((c) => c + 1);
      expect(choice(), 0);
      choice.set(10);
      expect(choice(), 0);
    });

    test('should throw error from update if current computation state is an error',
        () {
      final source = linkedSignal<int>(() => throw StateError('failure'));
      var updaterRan = false;
      expect(
        () => source.update((_) {
          updaterRan = true;
          return 0;
        }),
        _throwsMessage('failure'),
      );
      expect(updaterRan, isFalse);
    });

    test('should not recompute downstream when computed value equals the set value',
        () {
      final source = signal(0);
      final isEven = linkedSignal(() => source() % 2 == 0);
      var updateCounter = 0;
      final updateTracker = computed(() {
        isEven();
        return updateCounter++;
      });

      updateTracker();
      expect(updateCounter, 1);
      expect(isEven(), isTrue);

      isEven.set(false);
      updateTracker();
      expect(updateCounter, 2);

      source.set(1);
      updateTracker();
      expect(updateCounter, 2);

      source.set(4);
      updateTracker();
      expect(updateCounter, 3);
    });

    test('should have explicitly set value (reset semantics)', () {
      final counter = signal(0);
      final options = signal(['apple', 'banana', 'fig']);
      final choice = linkedSignal(() => options()[0]);
      expect(choice(), 'apple');

      // Explicit set while the source has pending changes wins.
      options.set(['orange', 'apple', 'pomegranate']);
      choice.set('watermelon');
      counter.update((c) => c + 1);
      expect(choice(), 'watermelon');

      // A later source change resets the state.
      choice.set('persimmon');
      options.set(['apple', 'banana', 'fig']);
      expect(choice(), 'apple');

      options.set(['orange', 'apple', 'pomegranate']);
      choice.update((f) => f.toUpperCase());
      expect(choice(), 'ORANGE');
    });

    test('should have explicitly set value - live consumer', () {
      final options = signal(['apple', 'banana', 'fig']);
      final choice = linkedSignal(() => options()[0]);
      expect(choice(), 'apple');
      final destroy = testingEffect((_) => choice());
      try {
        final counter = signal(0);
        options.set(['orange', 'apple', 'pomegranate']);
        choice.set('watermelon');
        counter.update((c) => c + 1);
        expect(choice(), 'watermelon');

        choice.set('persimmon');
        options.set(['apple', 'banana', 'fig']);
        expect(choice(), 'apple');

        options.set(['orange', 'apple', 'pomegranate']);
        choice.update((f) => f.toUpperCase());
        expect(choice(), 'ORANGE');
      } finally {
        destroy();
      }
    });

    test('should capture dependencies even if the value is set before the initial read',
        () {
      final options = signal(['apple', 'banana', 'fig']);
      final choice = linkedSignal(() => options()[0]);
      choice.set('watermelon');
      expect(choice(), 'watermelon');
      options.set(['orange', 'apple', 'pomegranate']);
      expect(choice(), 'orange');
    });

    test('should pull latest dependency values before state update', () {
      final options = signal(['apple', 'banana', 'fig']);
      final choice = linkedSignal(() => options()[0]);
      choice.update((fruit) => fruit.toUpperCase());
      expect(choice(), 'APPLE');
    });

    test('should reset error state after manual state update', () {
      final choice = linkedSignal<String>(() => throw StateError("Can't compute"));
      expect(() => choice(), _throwsMessage("Can't compute"));
      choice.set('explicit');
      expect(choice(), 'explicit');
    });

    test('should clear stored error on node after recovering from an error', () {
      final shouldThrow = signal(true);
      final state = linkedSignal(() {
        if (shouldThrow()) throw StateError('computation failed');
        return 'ok';
      });
      final node = reactiveNodeOf(state) as LinkedSignalNode<String, String>;
      expect(() => state(), _throwsMessage('computation failed'));
      expect(node.error, isA<StateError>());
      shouldThrow.set(false);
      expect(state(), 'ok');
      expect(node.error, isNull);
    });

    test('should call the post-producer-created fn', () {
      var producers = 0;
      final prev = setPostProducerCreatedFn((_) => producers++);
      final options = signal(['apple', 'banana', 'fig']);
      linkedSignal(() => options()[0]);
      expect(producers, 2);
      setPostProducerCreatedFn(prev);
    });

    group('with custom equal', () {
      test('should recover from exception without exposing previous value', () {
        var shouldThrow = true;
        final source = signal(0);
        final derived = linkedSignalFrom<int, String>(
          source: source,
          computation: (value, previous) =>
              '$value, hasPrevious: ${previous != null}',
          equal: (a, b) {
            if (shouldThrow) throw StateError('equal');
            return defaultEquals(a, b);
          },
        );
        expect(derived(), '0, hasPrevious: false');
        source.set(1);
        expect(() => derived(), _throwsMessage('equal'));
        shouldThrow = false;
        source.set(2);
        expect(derived(), '2, hasPrevious: false');
      });
    });

    group('with custom setter', () {
      test('should run custom setter on set()', () {
        final calls = <int>[];
        final source = signal(10);
        final derived = linkedSignal(() => source() * 2, set: (value, rawSet) {
          calls.add(value);
          rawSet(value);
        });
        expect(derived(), 20);
        derived.set(30);
        expect(calls, [30]);
        expect(derived(), 30);
      });

      test('should support routing set() to the source signal', () {
        final tempC = signal(0.0);
        final tempF = linkedSignal(() => tempC() * 9 / 5 + 32,
            set: (valF, _) => tempC.set((valF - 32) * 5 / 9));
        expect(tempF(), 32);
        tempF.set(212);
        expect(tempC(), 100);
        expect(tempF(), 212);
      });

      test('should run custom setter on update() and untrack the current value',
          () {
        final source = signal(10);
        final derived =
            linkedSignal(() => source() * 2, set: (value, rawSet) => rawSet(value));
        final effectRuns = <int>[];
        final trigger = signal(0);
        final destroy = testingEffect((_) {
          trigger();
          derived.update((v) => v + 1);
          effectRuns.add(derived());
        });
        try {
          flushEffects();
          expect(derived(), 21);
          expect(effectRuns, [21]);
          trigger.set(1);
          flushEffects();
          expect(derived(), 22);
          expect(effectRuns, [21, 22]);
        } finally {
          destroy();
        }
      });
    });
  });
}
