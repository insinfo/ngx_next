// `@angular/core/rxjs-interop` on Dart streams: port of angular/packages/
// core/rxjs-interop/src/{take_until_destroyed,output_to_observable,
// pending_until_event,rx_resource}.ts. `toSignal`, `toObservable` and
// `outputFromObservable` are `streamToSignal`, `signalToStream` and
// `outputFromStream`.
import 'dart:async';

import 'authoring.dart';
import 'di/injector.dart';
import 'resource/resource.dart';
import 'signals/signals.dart';
import 'view/change_detection_scheduler.dart' show PendingTasks;

/// Closes the stream when the calling context (component, directive,
/// service...) is destroyed. [destroyRef] is required outside an injection
/// context:
///
/// ```dart
/// source.transform(takeUntilDestroyed()).listen(...);
/// ```
StreamTransformer<T, T> takeUntilDestroyed<T>([DestroyRef? destroyRef]) {
  final ref = destroyRef ?? inject<DestroyRef>(DestroyRef);
  return _transformer<T>((source, sink) {
    if (ref.destroyed) {
      sink.close();
      return () {};
    }
    StreamSubscription<T>? subscription;
    late final void Function() unregister;
    void done() {
      subscription = null;
      unregister();
      sink.close();
    }

    unregister = ref.onDestroy(() {
      subscription?.cancel();
      subscription = null;
      sink.close();
    });
    subscription = source.listen(sink.add, onError: sink.addError, onDone: done);
    return () {
      unregister();
      return subscription?.cancel();
    };
  });
}

/// Keeps the application unstable (as [PendingTasks]) from the subscription
/// to the stream until its first event: server rendering waits for it.
/// [injector] is required outside an injection context.
StreamTransformer<T, T> pendingUntilEvent<T>([Injector? injector]) {
  final tasks = (injector ?? inject<Injector>(Injector)).get<PendingTasks>(PendingTasks);
  return _transformer<T>((source, sink) {
    final removeTask = tasks.add();
    StreamSubscription<T>? subscription;
    subscription = source.listen((value) {
      sink.add(value);
      removeTask();
    }, onError: (Object error, StackTrace stackTrace) {
      sink.addError(error, stackTrace);
      removeTask();
    }, onDone: () {
      subscription = null;
      sink.close();
      removeTask();
    });
    return () {
      removeTask();
      return subscription?.cancel();
    };
  });
}

/// A transformer calling [bind] for each listener, whose result is called
/// when the listener cancels: it returns null when there is nothing to wait
/// for, otherwise a stream that closes would close asynchronously.
/// Synchronous, like RxJS operators: events are not delayed.
StreamTransformer<T, T> _transformer<T>(
        FutureOr<void> Function() Function(Stream<T> source, EventSink<T> sink) bind) =>
    StreamTransformer<T, T>.fromBind((source) {
      if (source.isBroadcast) {
        return Stream<T>.multi((c) => c.onCancel = bind(source, _SyncSink<T>(c)), isBroadcast: true);
      }
      late final StreamController<T> controller;
      late final FutureOr<void> Function() cancel;
      controller = StreamController<T>(
          sync: true, onListen: () => cancel = bind(source, controller.sink), onCancel: () => cancel());
      return controller.stream;
    });

class _SyncSink<T> implements EventSink<T> {
  _SyncSink(this._controller);
  final MultiStreamController<T> _controller;

  @override
  void add(T event) => _controller.addSync(event);
  @override
  void addError(Object error, [StackTrace? stackTrace]) => _controller.addErrorSync(error, stackTrace);
  @override
  void close() => _controller.closeSync();
}

/// The events of an output declared with `output()` or `model()`, as a
/// stream that closes when the component or directive is destroyed
/// (Angular's `outputToObservable`).
Stream<T> outputToStream<T>(OutputRef<T> ref) {
  final destroyRef = switch (ref) {
    OutputEmitterRef<T>() => ref.destroyRef,
    ModelSignal<T>() => ref.destroyRef,
    _ => null,
  };
  return Stream<T>.multi((controller) {
    if (destroyRef?.destroyed ?? false) {
      controller.close();
      return;
    }
    final subscription = ref.subscribe(controller.addSync);
    final unregister = destroyRef?.onDestroy(controller.closeSync);
    controller.onCancel = () {
      subscription.unsubscribe();
      unregister?.call();
    };
  }, isBroadcast: true);
}

/// A [resource] whose values come from a stream (Angular's `rxResource`):
/// [stream] is listened to for each request, until the next one. It must
/// emit a value or an error before it closes.
///
/// ```dart
/// final user = streamResource<User, int>(
///     params: (_) => id(), stream: (r) => users.watch(r.params));
/// ```
ResourceRef<T> streamResource<T, R>({
  R? Function(ResourceParamsContext ctx)? params,
  required Stream<T> Function(ResourceLoaderParams<R> params) stream,
  T? defaultValue,
  ValueEqualityFn<T>? equal,
  Injector? injector,
  String? debugName,
}) =>
    resource<T, R>(
      params: params,
      defaultValue: defaultValue,
      equal: equal,
      injector: injector,
      debugName: debugName,
      stream: (request) {
        WritableSignal<ResourceStreamItem<T>>? state;
        final loaded = Completer<Signal<ResourceStreamItem<T>>?>();
        void send(ResourceStreamItem<T> item) {
          final current = state;
          if (current != null) {
            current.set(item);
          } else {
            loaded.complete(state = signal<ResourceStreamItem<T>>(item));
          }
        }

        StreamSubscription<T>? subscription;
        void onAbort() {
          subscription?.cancel();
          // Releases the pending task of a request without values.
          if (!loaded.isCompleted) loaded.complete(null);
        }

        request.abortSignal.addListener(onAbort);
        subscription = stream(request).listen(
          (value) => send(ResourceStreamValue<T>(value)),
          onError: (Object error) => send(ResourceStreamError<T>(error)),
          onDone: () {
            request.abortSignal.removeListener(onAbort);
            if (!loaded.isCompleted) {
              send(ResourceStreamError<T>(StateError('NG0991: Resource completed before producing a value')));
            }
          },
        );
        if (request.abortSignal.aborted) subscription.cancel();
        return state ?? loaded.future;
      },
    );
