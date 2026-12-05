/// Dart equivalents of `@angular/core/rxjs-interop` `toSignal` and
/// `toObservable`, built on `Stream`.
library;

import 'dart:async';

import 'api.dart';
import 'effect.dart';
import 'primitives/computed.dart';
import 'primitives/equality.dart';
import 'primitives/graph.dart';
import 'primitives/signal.dart';
import 'primitives/untracked.dart';

final class _StreamState<T> {
  const _StreamState(this.value, this.error, this.stackTrace);

  final T? value;
  final Object? error;
  final StackTrace? stackTrace;
}

T? _readStreamState<T>(SignalNode<_StreamState<T>> state) {
  final s = signalGetFn(state);
  final error = s.error;
  if (error != null) Error.throwWithStackTrace(error, s.stackTrace!);
  return s.value;
}

/// A [Signal] that tracks the latest value of a [Stream].
///
/// Reading it after the stream emitted an error re-throws that error (until a
/// new value arrives), like Angular's `toSignal`.
final class StreamSignal<T> extends ComputedNode<T?> implements Signal<T?> {
  StreamSignal._(SignalNode<_StreamState<T>> state, ValueEqualityFn<T?>? equal)
      : _state = state,
        super(() => _readStreamState<T>(state), equal);

  final SignalNode<_StreamState<T>> _state;
  late final StreamSubscription<T> _subscription;
  bool _done = false;
  bool _cancelled = false;

  /// Whether the stream has completed.
  bool get isDone => _done;

  /// Whether [cancel] has been called.
  bool get isCancelled => _cancelled;

  @override
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  T? call() => computedGet(this);

  /// Cancels the underlying stream subscription. The signal keeps its last
  /// value.
  Future<void> cancel() {
    if (_cancelled || _done) return Future<void>.value();
    _cancelled = true;
    return _subscription.cancel();
  }

  void _onData(T value) {
    signalSetFn(_state, _StreamState<T>(value, null, null));
  }

  void _onError(Object error, StackTrace stackTrace) {
    signalSetFn(_state, _StreamState<T>(_state.value.value, error, stackTrace));
  }

  void _onDone() {
    _done = true;
  }

  @override
  String toString() {
    Object? v;
    try {
      v = untracked(call);
    } catch (e) {
      v = e;
    }
    return '[StreamSignal: $v]';
  }
}

/// Subscribes to [stream] and returns a [StreamSignal] holding its latest
/// value ([initialValue] until the first event).
///
/// Call [StreamSignal.cancel] to unsubscribe. Unless [manualCleanup] is
/// `true`, the subscription is also cancelled when the current owner is
/// destroyed if a [DestroyRegistrar] is installed (see [setDestroyRegistrar]).
StreamSignal<T> streamToSignal<T>(
  Stream<T> stream, {
  T? initialValue,
  ValueEqualityFn<T?>? equal,
  bool manualCleanup = false,
  String? debugName,
}) {
  final state = SignalNode<_StreamState<T>>(
    _StreamState<T>(initialValue, null, null),
  );
  final result = StreamSignal<T>._(state, equal);
  result.debugName = debugName;
  runPostProducerCreatedFn(result);
  result._subscription = stream.listen(
    result._onData,
    onError: result._onError,
    onDone: result._onDone,
  );
  final registrar = manualCleanup ? null : getDestroyRegistrar();
  if (registrar != null) registrar(result.cancel);
  return result;
}

/// Exposes [source] as a [Stream] (Angular's `toObservable`).
///
/// An effect is created when the stream is listened to: it emits the current
/// value (asynchronously, on the first effect run) and every subsequent
/// change, batched by the [EffectScheduler]. Errors thrown when reading
/// [source] are forwarded as stream errors. Cancelling the subscription
/// destroys the effect. Each call returns a new single-subscription stream.
Stream<T> signalToStream<T>(Signal<T> source) {
  EffectRef? ref;
  late final StreamController<T> controller;
  controller = StreamController<T>(
    onListen: () {
      ref = effect(
        (_) {
          T value;
          try {
            value = source();
          } catch (e, st) {
            untracked(() => controller.addError(e, st));
            return;
          }
          untracked(() => controller.add(value));
        },
        manualCleanup: true,
      );
    },
    onCancel: () {
      ref?.destroy();
      ref = null;
    },
  );
  return controller.stream;
}

