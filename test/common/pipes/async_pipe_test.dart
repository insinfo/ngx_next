// Port of angular/packages/common/test/pipes/async_pipe_spec.ts.
//
// Mapping: Observable/EventEmitter -> a synchronous OutputRef emitter (the
// spec wraps an EventEmitter as a bare Subscribable) and a synchronous
// broadcast Stream; Promise -> Future (Completer); setTimeout/await promise ->
// awaiting the event loop.
import 'dart:async';

import 'package:ngx_next/src/common/pipes/async_pipe.dart';
import 'package:ngx_next/src/core/authoring.dart' show OutputRef, OutputRefSubscription;
import 'package:ngx_next/src/core/signals/signals.dart' show computed, signal;
import 'package:ngx_next/src/core/view/view.dart' show ChangeDetectorRef, ErrorDetails, ErrorHandler;
import 'package:test/test.dart';

/// `jasmine.createSpyObj('ChangeDetectorRef', ['markForCheck'])`.
class _SpyChangeDetectorRef implements ChangeDetectorRef {
  int markForCheckCalls = 0;

  @override
  void markForCheck() => markForCheckCalls++;
  @override
  void detach() {}
  @override
  void reattach() {}
  @override
  void detectChanges() {}
  @override
  void checkNoChanges() {}
}

/// Spy on `ErrorHandler.handleError`.
class _SpyErrorHandler implements ErrorHandler {
  final List<Object> errors = [];

  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors.add(error);

  @override
  void onViewError(Object error, ErrorDetails details) => errors.add(error);
}

class _Subscription implements OutputRefSubscription {
  _Subscription(this._fn);
  final void Function() _fn;
  @override
  void unsubscribe() => _fn();
}

/// A synchronous emitter exposing only the Subscribable surface
/// (`EventEmitter` wrapped by `wrapSubscribable` in the spec).
class _Emitter<T> implements OutputRef<T> {
  _Emitter({this.onSubscribe});
  final void Function()? onSubscribe;
  final List<void Function(T value)> _listeners = [];

  void emit(T value) {
    for (final l in List.of(_listeners)) {
      l(value);
    }
  }

  @override
  OutputRefSubscription subscribe(void Function(T value) callback) {
    onSubscribe?.call();
    _listeners.add(callback);
    return _Subscription(() => _listeners.remove(callback));
  }
}

/// A hot source: the object handed to the pipe plus a way to emit into it.
class _Source {
  _Source(this.source, this.emit);
  final Object source;
  final void Function(Object? value) emit;
}

_Source _outputRefSource({void Function()? onSubscribe}) {
  final e = _Emitter<Object?>(onSubscribe: onSubscribe);
  return _Source(e, e.emit);
}

_Source _streamSource({void Function()? onSubscribe}) {
  // Synchronous broadcast controller: hot and synchronous like EventEmitter.
  final c = StreamController<Object?>.broadcast(sync: true, onListen: onSubscribe);
  return _Source(c.stream, c.add);
}

Future<void> _tick([int ms = 0]) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  group('AsyncPipe', () {
    late AsyncPipe pipe;
    late _SpyChangeDetectorRef ref;
    late _SpyErrorHandler errorHandler;

    setUp(() {
      ref = _SpyChangeDetectorRef();
      errorHandler = _SpyErrorHandler();
      pipe = AsyncPipe.withRef(ref, errorHandler);
    });

    tearDown(() {
      pipe.ngOnDestroy(); // Close all subscriptions.
    });

    for (final (kind, makeSource) in [
      ('Observable (OutputRef)', _outputRefSource),
      ('Observable (Stream)', _streamSource),
    ]) {
      group(kind, () {
        late _Source emitter;
        final message = Object();

        setUp(() {
          emitter = makeSource();
        });

        group('transform', () {
          test('should return null when subscribing to an observable', () {
            expect(pipe.transform<Object?>(emitter.source), isNull);
          });

          test('should return the latest available value', () async {
            pipe.transform<Object?>(emitter.source);
            emitter.emit(message);

            await _tick();
            expect(pipe.transform<Object?>(emitter.source), same(message));
          });

          test('should return same value when nothing has changed since the last call', () async {
            pipe.transform<Object?>(emitter.source);
            emitter.emit(message);

            await _tick();
            pipe.transform<Object?>(emitter.source);
            expect(pipe.transform<Object?>(emitter.source), same(message));
          });

          test('should dispose of the existing subscription when subscribing to a new observable', () async {
            pipe.transform<Object?>(emitter.source);

            final newEmitter = makeSource();
            expect(pipe.transform<Object?>(newEmitter.source), isNull);
            emitter.emit(message);

            // this should not affect the pipe
            await _tick();
            expect(pipe.transform<Object?>(newEmitter.source), isNull);
          });

          test('should request a change detection check upon receiving a new value', () async {
            pipe.transform<Object?>(emitter.source);
            emitter.emit(message);

            await _tick(10);
            expect(ref.markForCheckCalls, greaterThan(0));
          });

          test('should return value for unchanged NaN', () {
            emitter.emit(null);
            pipe.transform<Object?>(emitter.source);
            emitter.emit(double.nan);
            final firstResult = pipe.transform<Object?>(emitter.source);
            final secondResult = pipe.transform<Object?>(emitter.source);
            expect(firstResult, isNaN);
            expect(secondResult, isNaN);
          });

          test('should not track signal reads in subscriptions', () {
            final trigger = signal(false);

            // Whenever `obs` is subscribed, synchronously read `trigger`.
            final obs = makeSource(onSubscribe: () => trigger()).source;

            var trackCount = 0;
            final tracker = computed(() {
              // Subscribe to `obs` within this `computed`. If the subscription side effect runs
              // within the computed, then changes to `trigger` will invalidate this computed.
              pipe.transform<Object?>(obs);

              // The computed returns how many times it's run.
              return ++trackCount;
            });

            expect(tracker(), 1);
            trigger.set(true);
            expect(tracker(), 1);
          });
        });

        group('ngOnDestroy', () {
          test('should do nothing when no subscription', () {
            expect(() => pipe.ngOnDestroy(), returnsNormally);
          });

          test('should dispose of the existing subscription', () async {
            pipe.transform<Object?>(emitter.source);
            pipe.ngOnDestroy();
            emitter.emit(message);

            await _tick();
            expect(pipe.transform<Object?>(emitter.source), isNull);
          });
        });
      });
    }

    group('Subscribable', () {
      test('should infer the type from the subscribable', () {},
          skip: 'Compile-time TypeScript inference check: Dart\'s `transform<T>(Object? obj)` cannot infer T '
              'from the argument (an explicit type argument is required); no runtime behaviour to port.');
    });

    group('Stream of a StreamController', () {
      // `StreamController.stream` creates an object on every read.
      for (final broadcast in [false, true]) {
        test('should keep the subscription when read again (${broadcast ? 'broadcast' : 'single subscription'})',
            () async {
          var listens = 0;
          var cancels = 0;
          void onListen() => listens++;
          void onCancel() => cancels++;
          final controller = broadcast
              ? StreamController<int>.broadcast(onListen: onListen, onCancel: onCancel)
              : StreamController<int>(onListen: onListen, onCancel: onCancel);
          expect(pipe.transform<int>(controller.stream), isNull);
          controller.add(1);
          await Future<void>.delayed(Duration.zero);
          expect(pipe.transform<int>(controller.stream), 1);
          controller.add(2);
          await Future<void>.delayed(Duration.zero);
          expect(pipe.transform<int>(controller.stream), 2);
          expect((listens, cancels), (1, 0));

          expect(pipe.transform<int>(const Stream<int>.empty()), isNull);
          expect((listens, cancels), (1, 1));
        });
      }
    });

    group('Promise', () {
      final message = Object();
      late Completer<Object?> completer;
      late Future<Object?> promise;

      setUp(() {
        completer = Completer<Object?>();
        promise = completer.future;
      });

      group('transform', () {
        test('should return null when subscribing to a promise', () {
          expect(pipe.transform<Object?>(promise), isNull);
        });

        test('should return the latest available value', () async {
          pipe.transform<Object?>(promise);

          completer.complete(message);
          await promise;

          expect(pipe.transform<Object?>(promise), same(message));
        });

        test('should return value when nothing has changed since the last call', () async {
          pipe.transform<Object?>(promise);
          completer.complete(message);
          await promise;

          pipe.transform<Object?>(promise);
          expect(pipe.transform<Object?>(promise), same(message));
        });

        test('should report rejections to error handler', () async {
          pipe.transform<Object?>(promise);
          completer.completeError(message);
          // clear microtask queue (process all promise rejections)
          await _tick();
          expect(errorHandler.errors, contains(same(message)));
        });

        test('should dispose of the existing subscription when subscribing to a new promise', () async {
          pipe.transform<Object?>(promise);

          final newPromise = Completer<Object?>().future;
          expect(pipe.transform<Object?>(newPromise), isNull);

          completer.complete(message);
          await promise;

          expect(pipe.transform<Object?>(promise), isNull);
        });

        test('should request a change detection check upon receiving a new value', () async {
          pipe.transform<Object?>(promise);
          completer.complete(message);
          await promise;

          expect(ref.markForCheckCalls, greaterThan(0));
        });

        group('ngOnDestroy', () {
          test('should do nothing when no source', () {
            expect(() => pipe.ngOnDestroy(), returnsNormally);
          });

          test('should dispose of the existing source', () async {
            pipe.transform<Object?>(promise);
            expect(pipe.transform<Object?>(promise), isNull);
            completer.complete(message);
            await promise;

            expect(pipe.transform<Object?>(promise), same(message));
            pipe.ngOnDestroy();
            expect(pipe.transform<Object?>(promise), isNull);
          });

          test('should ignore signals after the pipe has been destroyed', () async {
            pipe.transform<Object?>(promise);
            expect(pipe.transform<Object?>(promise), isNull);
            pipe.ngOnDestroy();
            completer.complete(message);
            await promise;

            expect(pipe.transform<Object?>(promise), isNull);
          });
        });
      });
    });

    group('PromiseLike', () {
      test('should infer the type from the subscribable', () {},
          skip: 'Dart has no PromiseLike/thenable (only Future), and the check is a compile-time TypeScript '
              'inference check.');
    });

    group('null', () {
      test('should return null when given null', () {
        expect(pipe.transform<Object?>(null), isNull);
      });
    });

    group('undefined', () {
      test('should return null when given undefined', () {
        // JS `undefined` maps to Dart null.
        expect(pipe.transform<Object?>(null), isNull);
      });
    });

    group('other types', () {
      test('should throw when given an invalid object', () {
        expect(() => pipe.transform<Object?>('some bogus object'), throwsA(anything));
      });
    });

    test('should be available as a standalone pipe', () {},
        skip: 'Requires TestBed component rendering (`{{ value | async }}` with `of(\'foo\')`).');
  });
}
