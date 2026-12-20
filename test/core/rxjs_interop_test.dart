// Port of angular/packages/core/rxjs-interop/test/{take_until_destroyed,
// output_to_observable,pending_until_event,rx_resource}_spec.ts on streams.
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

@Directive(selector: '[events]')
class Events {
  final out = output<int>();
  final value = model<int>(0);
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('takeUntilDestroyed', () {
    for (final broadcast in [false, true]) {
      test('closes the stream with its context (broadcast: $broadcast)', () {
        final injector = Injector.create(providers: []);
        final source = broadcast ? StreamController<int>.broadcast(sync: true) : StreamController<int>(sync: true);
        final events = <Object>[];
        source.stream
            .transform(injector.runInContext(() => takeUntilDestroyed<int>()))
            .listen(events.add, onDone: () => events.add('done'));
        source.add(1);
        injector.destroy();
        source.add(2);
        expect(events, [1, 'done']);
        expect(source.hasListener, isFalse);
      });
    }

    test('unregisters when the subscription is cancelled', () async {
      final injector = Injector.create(providers: []);
      final source = StreamController<int>(sync: true);
      var done = false;
      final subscription =
          source.stream.transform(takeUntilDestroyed(injector)).listen(null, onDone: () => done = true);
      await subscription.cancel();
      expect(source.hasListener, isFalse);
      injector.destroy();
      expect(done, isFalse);
    });

    test('closes at once when already destroyed', () async {
      final injector = Injector.create(providers: []);
      final destroyRef = injector.get<DestroyRef>(DestroyRef);
      injector.destroy();
      expect(await Stream.value(1).transform(takeUntilDestroyed(destroyRef)).toList(), isEmpty);
    });
  });

  group('outputToStream', () {
    test('emits the events until the owner is destroyed', () {
      final injector = createEnvironmentInjector([], TestBed.inject<EnvironmentInjector>(EnvironmentInjector));
      final out = injector.runInContext(Events.new).out;
      final events = <Object>[];
      final stream = outputToStream(out);
      stream.listen(events.add, onDone: () => events.add('done'));
      final cancelled = stream.listen(events.add);
      out
        ..emit(1)
        ..emit(2);
      cancelled.cancel();
      out.emit(3);
      injector.destroy();
      expect(events, [1, 1, 2, 2, 3, 'done']);
    });

    test('works with model()', () {
      final value = TestBed.runInInjectionContext(Events.new).value;
      final events = <int>[];
      outputToStream(value).listen(events.add);
      value.set(1);
      expect(events, [1]);
    });
  });

  group('pendingUntilEvent', () {
    late ApplicationRef app;
    setUp(() => app = TestBed.inject<ApplicationRef>(ApplicationRef));
    StreamTransformer<int, int> pending() => TestBed.runInInjectionContext(() => pendingUntilEvent<int>());

    test('blocks stability from the subscription to the first event', () async {
      final source = StreamController<int>(sync: true);
      final stream = source.stream.transform(pending());
      expect(app.isStable, isTrue);
      final events = <int>[];
      stream.listen(events.add);
      expect(app.isStable, isFalse);
      source.add(1);
      expect(events, [1]);
      // The next tick checks what the event changed first.
      await app.whenStable();
      expect(app.isStable, isTrue);
    });

    test('is released by completion, errors and cancellation', () async {
      for (final end in <void Function(StreamController<int>, StreamSubscription<int>)>[
        (c, s) => c.close(),
        (c, s) => c.addError('error'),
        (c, s) => s.cancel(),
      ]) {
        final source = StreamController<int>(sync: true);
        final subscription = source.stream.transform(pending()).listen(null, onError: (Object _) {});
        expect(app.isStable, isFalse);
        end(source, subscription);
        await pumpEventQueue();
        expect(app.isStable, isTrue);
      }
    });
  });

  group('streamResource', () {
    test('follows the stream of the current request', () async {
      final id = signal(1);
      final controllers = <int, StreamController<String>>{};
      final res = TestBed.runInInjectionContext(() => streamResource<String?, int>(
          params: (_) => id(), stream: (r) => (controllers[r.params] = StreamController<String>(sync: true)).stream));
      TestBed.tick();
      expect(res.isLoading(), isTrue);
      controllers[1]!.add('a');
      await pumpEventQueue();
      expect(res.value(), 'a');
      controllers[1]!.add('b');
      expect(res.value(), 'b');
      id.set(2);
      TestBed.tick();
      expect(controllers[1]!.hasListener, isFalse);
      controllers[2]!.add('c');
      await TestBed.inject<ApplicationRef>(ApplicationRef).whenStable();
      expect(res.value(), 'c');
    });

    test('reports errors, and streams without events (NG0991)', () async {
      final failing = TestBed.runInInjectionContext(
          () => streamResource<int?, int>(params: (_) => 1, stream: (_) => Stream.error(StateError('failed'))));
      final empty = TestBed.runInInjectionContext(
          () => streamResource<int?, int>(params: (_) => 1, stream: (_) => const Stream.empty()));
      TestBed.tick();
      await TestBed.inject<ApplicationRef>(ApplicationRef).whenStable();
      expect('${failing.error()}', contains('failed'));
      expect('${empty.error()}', contains('NG0991'));
    });

    test('releases its pending task when a request without events is replaced', () async {
      final id = signal<int?>(1);
      TestBed.runInInjectionContext(
          () => streamResource<int?, int>(params: (_) => id(), stream: (_) => StreamController<int>().stream));
      final app = TestBed.inject<ApplicationRef>(ApplicationRef);
      TestBed.tick();
      expect(app.isStable, isFalse);
      id.set(null);
      TestBed.tick();
      await app.whenStable();
      expect(app.isStable, isTrue);
    });
  });
}
