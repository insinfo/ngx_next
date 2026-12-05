import 'dart:async';

import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:test/test.dart';

Future<void> _tick() => Future<void>.delayed(Duration.zero);

void main() {
  group('streamToSignal', () {
    test('starts with initialValue and follows stream events', () async {
      final controller = StreamController<int>();
      final s = streamToSignal(controller.stream, initialValue: 0);
      expect(s(), 0);
      controller.add(1);
      await _tick();
      expect(s(), 1);
      controller.add(2);
      await _tick();
      expect(s(), 2);
      await s.cancel();
      await controller.close();
    });

    test('is null without initialValue and works as a computed dependency',
        () async {
      final controller = StreamController<String>();
      final s = streamToSignal(controller.stream);
      final upper = computed(() => s()?.toUpperCase() ?? '-');
      expect(upper(), '-');
      controller.add('a');
      await _tick();
      expect(upper(), 'A');
      await s.cancel();
      await controller.close();
    });

    test('re-throws stream errors on read until the next value', () async {
      final controller = StreamController<int>();
      final s = streamToSignal(controller.stream, initialValue: 0);
      controller.addError(StateError('bad'));
      await _tick();
      expect(() => s(), throwsStateError);
      controller.add(3);
      await _tick();
      expect(s(), 3);
      await s.cancel();
      await controller.close();
    });

    test('cancel stops updates', () async {
      final controller = StreamController<int>.broadcast();
      final s = streamToSignal(controller.stream, initialValue: 0);
      await s.cancel();
      expect(s.isCancelled, isTrue);
      controller.add(5);
      await _tick();
      expect(s(), 0);
      await controller.close();
    });

    test('notifies live consumers', () async {
      final controller = StreamController<int>();
      final s = streamToSignal(controller.stream, initialValue: 0);
      var dirty = 0;
      final view = ReactiveViewConsumer(() => dirty++);
      view.run(s.call);
      controller.add(1);
      await _tick();
      expect(dirty, 1);
      view.destroy();
      await s.cancel();
      await controller.close();
    });
  });

  group('signalToStream', () {
    test('emits the current value and subsequent changes', () async {
      final s = signal(1);
      final values = <int>[];
      final sub = signalToStream(s).listen(values.add);
      await _tick();
      expect(values, [1]);
      s.set(2);
      await _tick();
      s.set(3);
      s.set(4); // batched with the previous write
      await _tick();
      expect(values, [1, 2, 4]);
      await sub.cancel();
      s.set(5);
      await _tick();
      expect(values, [1, 2, 4]);
    });

    test('forwards errors thrown by the signal', () async {
      final fail = signal(false);
      final c = computed(() {
        if (fail()) throw StateError('nope');
        return 1;
      });
      final events = <Object>[];
      final sub = signalToStream(c).listen(events.add, onError: events.add);
      await _tick();
      fail.set(true);
      await _tick();
      expect(events[0], 1);
      expect(events[1], isA<StateError>());
      await sub.cancel();
    });
  });
}
