// Port of angular/packages/common/src/pipes/async_pipe.ts.
//
// Angular subscribes to Observables/Subscribables and Promises; the Dart
// counterparts are [Stream] (and ngx_next's [OutputRef], which is
// Subscribable like Angular's `OutputEmitterRef`/`EventEmitter`) and
// [Future].
import 'dart:async';

import '../../core/authoring.dart' show OutputRef, OutputRefSubscription;
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/signals/signals.dart' show untracked;
import '../../core/view/view.dart' show ChangeDetectorRef, ErrorHandler;
import '../pipe_transform.dart';
import 'invalid_pipe_argument_error.dart';

abstract class _SubscriptionStrategy {
  Object createSubscription(
      Object async, void Function(Object? value) updateLatestValue, void Function(Object e, StackTrace? st) onError);
  void dispose(Object subscription);
}

/// Observable / Subscribable strategy.
class _SubscribableStrategy implements _SubscriptionStrategy {
  const _SubscribableStrategy();

  @override
  Object createSubscription(
      Object async, void Function(Object? value) updateLatestValue, void Function(Object e, StackTrace? st) onError) {
    // Subscription can be side-effectful, and we don't want any signal reads
    // which happen in the side effect of the subscription to be tracked by a
    // component's template when that subscription is triggered via the async
    // pipe. So we wrap the subscription in `untracked` to decouple from the
    // current reactive context.
    //
    // `untracked` also prevents signal _writes_ which happen in the
    // subscription side effect from being treated as signal writes during
    // the template evaluation (which throws errors).
    return untracked<Object>(() {
      if (async is Stream<Object?>) {
        // An Observable terminates on error: `cancelOnError` mirrors that.
        return async.listen(updateLatestValue, onError: onError, cancelOnError: true);
      }
      return (async as OutputRef<Object?>).subscribe(updateLatestValue);
    });
  }

  @override
  void dispose(Object subscription) {
    // See the comment in `createSubscription` above on the use of `untracked`.
    untracked<void>(() {
      if (subscription is StreamSubscription<Object?>) {
        subscription.cancel();
      } else {
        (subscription as OutputRefSubscription).unsubscribe();
      }
    });
  }
}

class _PromiseSubscription {
  void Function(Object? value)? updateLatestValue;
  void Function(Object e, StackTrace? st)? onError;
}

/// Promise strategy.
class _PromiseStrategy implements _SubscriptionStrategy {
  const _PromiseStrategy();

  @override
  Object createSubscription(
      Object async, void Function(Object? value) updateLatestValue, void Function(Object e, StackTrace? st) onError) {
    // Futures are not cancellable: drop the callbacks on dispose so a future
    // that resolves after the pipe was destroyed (or never resolves) doesn't
    // retain the view.
    final sub = _PromiseSubscription()
      ..updateLatestValue = updateLatestValue
      ..onError = onError;
    (async as Future<Object?>).then(
      (v) => sub.updateLatestValue?.call(v),
      onError: (Object e, StackTrace st) => sub.onError?.call(e, st),
    );
    return sub;
  }

  @override
  void dispose(Object subscription) {
    (subscription as _PromiseSubscription)
      ..updateLatestValue = null
      ..onError = null;
  }
}

const _SubscriptionStrategy _promiseStrategy = _PromiseStrategy();
const _SubscriptionStrategy _subscribableStrategy = _SubscribableStrategy();

/// Unwraps a value from an asynchronous primitive.
///
/// The `async` pipe subscribes to a [Stream] or [Future] (or an
/// [OutputRef]) and returns the latest value it has emitted. When a new
/// value is emitted, the `async` pipe marks the component to be checked for
/// changes. When the component gets destroyed, the `async` pipe unsubscribes
/// automatically to avoid potential memory leaks. When the reference of the
/// expression changes, the `async` pipe automatically unsubscribes from the
/// old [Stream] or [Future] and subscribes to the new one.
@Pipe('async', pure: false)
class AsyncPipe implements OnDestroy, PipeTransform {
  AsyncPipe()
      : _ref = inject<ChangeDetectorRef>(ChangeDetectorRef),
        _errorHandler = inject<ErrorHandler?>(ErrorHandler, optional: true) ?? const ErrorHandler();

  /// Creates the pipe with explicit dependencies (outside DI).
  AsyncPipe.withRef(ChangeDetectorRef ref, [ErrorHandler errorHandler = const ErrorHandler()])
      : _ref = ref,
        _errorHandler = errorHandler;

  ChangeDetectorRef? _ref;
  Object? _latestValue;
  bool _markForCheckOnValueUpdate = true;

  Object? _subscription;
  Object? _obj;
  _SubscriptionStrategy? _strategy;
  final ErrorHandler _errorHandler;

  @override
  void ngOnDestroy() {
    if (_subscription != null) _dispose();
    // Clear the `ChangeDetectorRef` and its association with the view data,
    // to mitigate potential memory leaks in streams that could otherwise
    // cause the view data to be retained.
    _ref = null;
  }

  /// [obj] is a `Stream<T>`, `Future<T>`, `OutputRef<T>` or null. Returns
  /// the latest value emitted (null before the first value).
  T? transform<T>(Object? obj) {
    if (_obj == null) {
      if (obj != null) {
        try {
          // Only call `markForCheck` if the value is updated asynchronously.
          // Synchronous updates _during_ subscription should not wastefully
          // mark for check - this value is already going to be returned from
          // the transform function.
          _markForCheckOnValueUpdate = false;
          _subscribe(obj);
        } finally {
          _markForCheckOnValueUpdate = true;
        }
      }
      return _latestValue as T?;
    }

    // `StreamController.stream` is another object on every read, equal to the
    // previous one.
    if (!identical(obj, _obj) && !(obj is Stream<Object?> && obj == _obj)) {
      _dispose();
      return transform<T>(obj);
    }

    return _latestValue as T?;
  }

  void _subscribe(Object obj) {
    _obj = obj;
    final strategy = _strategy = _selectStrategy(obj);
    _subscription = strategy.createSubscription(
      obj,
      (Object? value) => _updateLatestValue(obj, value),
      (Object e, StackTrace? st) => _errorHandler.handleError(e, st),
    );
  }

  _SubscriptionStrategy _selectStrategy(Object obj) {
    if (obj is Future<Object?>) return _promiseStrategy;
    if (obj is Stream<Object?> || obj is OutputRef<Object?>) return _subscribableStrategy;
    throw invalidPipeArgumentError(AsyncPipe, obj);
  }

  void _dispose() {
    // Note: `dispose` is only called if a subscription has been initialized
    // before, indicating that `_strategy` is also available.
    _strategy!.dispose(_subscription!);
    _latestValue = null;
    _subscription = null;
    _obj = null;
  }

  void _updateLatestValue(Object async, Object? value) {
    if (identical(async, _obj)) {
      _latestValue = value;
      if (_markForCheckOnValueUpdate) _ref?.markForCheck();
    }
  }
}
