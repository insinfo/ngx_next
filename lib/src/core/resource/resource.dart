// Port of angular/packages/core/src/resource/api.ts and resource.ts.
//
// Dart mapping:
// * `undefined` params mean "idle": a params function returning `null` puts
//   the resource in the `idle` status.
// * Errors are any Dart object (`Object`), not only `Error` instances, so
//   Angular's `ResourceWrappedError` is not needed.
// * `AbortSignal` is [ResourceAbortSignal] (the platform-neutral core cannot
//   use the DOM one).
// * `hasValue()` is a plain `bool` (Dart has no type predicates).
// * `ngServerMode` is `isPlatformServer(PLATFORM_ID)` of the resource's
//   injector.
import 'dart:async';

import '../../common/errors.dart' show RuntimeError;
import '../application_ref.dart' show PLATFORM_ID, isPlatformServer;
import '../di/injector.dart';
import '../hydration/cache.dart';
import '../signals/signals.dart';
import '../transfer_state.dart';
import '../view/change_detection_scheduler.dart' show PendingTasksInternal;
import '../view/view.dart' show ngDevModeEnabled;

/// Core error codes raised by resources (`RuntimeErrorCode` in
/// packages/core/src/errors.ts).
abstract final class ResourceErrorCode {
  /// `MISSING_INJECTION_CONTEXT`.
  static const int missingInjectionContext = -203;

  /// `INVALID_RESOURCE_CREATION_IN_PARAMS`.
  static const int invalidResourceCreationInParams = 992;
}

/// The status of a [Resource].
enum ResourceStatus {
  /// The resource has no valid request and will not perform any loading.
  /// `value()` is the default value.
  idle,

  /// Loading failed with an error. `value()` throws [ResourceValueError].
  error,

  /// The resource is currently loading a new value as a result of a change
  /// in its reactive dependencies. `value()` is the default value.
  loading,

  /// The resource is currently reloading a fresh value for the same
  /// reactive dependencies. `value()` keeps the previous value.
  reloading,

  /// Loading has completed and the resource has the value returned from the
  /// loader.
  resolved,

  /// The resource's value was set locally via `.set()` or `.update()`.
  local,
}

/// An item produced by a streaming resource loader: a value or an error
/// (Angular's `{value: T} | {error: Error}`).
sealed class ResourceStreamItem<T> {
  const ResourceStreamItem();
}

/// A value produced by a resource loader.
final class ResourceStreamValue<T> extends ResourceStreamItem<T> {
  const ResourceStreamValue(this.value);

  final T value;

  @override
  String toString() => 'ResourceStreamValue($value)';
}

/// An error produced by a resource loader.
final class ResourceStreamError<T> extends ResourceStreamItem<T> {
  const ResourceStreamError(this.error);

  final Object error;

  @override
  String toString() => 'ResourceStreamError($error)';
}

/// The state of a [Resource] at a point in time (Angular's
/// `ResourceSnapshot`).
sealed class ResourceSnapshot<T> {
  const ResourceSnapshot();

  ResourceStatus get status;
}

/// A snapshot of a resource that has a value (any status but `error`).
final class ResourceValueSnapshot<T> extends ResourceSnapshot<T> {
  const ResourceValueSnapshot(this.status, this.value) : assert(status != ResourceStatus.error);

  @override
  final ResourceStatus status;

  final T value;

  @override
  bool operator ==(Object other) => other is ResourceValueSnapshot<T> && other.status == status && other.value == value;

  @override
  int get hashCode => Object.hash(status, value);

  @override
  String toString() => 'ResourceSnapshot(${status.name}, $value)';
}

/// A snapshot of a resource in the `error` status.
final class ResourceErrorSnapshot<T> extends ResourceSnapshot<T> {
  const ResourceErrorSnapshot(this.error);

  @override
  ResourceStatus get status => ResourceStatus.error;

  final Object error;

  @override
  bool operator ==(Object other) => other is ResourceErrorSnapshot<T> && other.error == error;

  @override
  int get hashCode => error.hashCode;

  @override
  String toString() => 'ResourceSnapshot(error, $error)';
}

/// A reactive asynchronous value (Angular's `Resource`).
abstract interface class Resource<T> {
  /// The current value, or throws [ResourceValueError] if the resource is in
  /// an error state.
  Signal<T> get value;

  /// The current status, which describes what the resource is currently
  /// doing and what can be expected of its [value].
  Signal<ResourceStatus> get status;

  /// When in the `error` state, the last known error.
  Signal<Object?> get error;

  /// Whether this resource is loading a new value (or reloading the existing
  /// one).
  Signal<bool> get isLoading;

  /// The current state as a [ResourceSnapshot].
  Signal<ResourceSnapshot<T>> get snapshot;

  /// Whether this resource has a valid current value (not in the `error`
  /// state and not `null`). Reactive.
  bool hasValue();
}

/// A resource that tells the type of its value, when it is only known as a
/// `Resource<Object?>`.
abstract interface class GenericResource<T> implements Resource<T> {
  /// Calls [fn] with this resource and the type of its value.
  R withValueType<R>(R Function<V>(Resource<V> resource) fn);
}

/// A [Resource] with a mutable value (Angular's `WritableResource`).
abstract interface class WritableResource<T> implements Resource<T> {
  @override
  WritableSignal<T> get value;

  /// Convenience wrapper for `value.set`.
  void set(T value);

  /// Convenience wrapper for `value.update`.
  void update(T Function(T value) updater);

  Resource<T> asReadonly();

  /// Re-loads any asynchronous dependency. Returns true if a reload was
  /// initiated, false if a reload was unnecessary or unsupported.
  ///
  /// The resource does not enter the `reloading` status until the request is
  /// actually made.
  bool reload();
}

/// A [WritableResource] created through the `resource` function (Angular's
/// `ResourceRef`).
abstract interface class ResourceRef<T> implements WritableResource<T> {
  /// Destroys the resource: cancels pending requests and returns it to the
  /// `idle` state.
  void destroy();
}

/// Thrown by `value()` while a resource is in the `error` state.
final class ResourceValueError extends Error {
  ResourceValueError(this.cause);

  /// The error of the resource.
  final Object cause;

  @override
  String toString() => ngDevModeEnabled
      ? 'Resource is currently in an error state (see ResourceValueError.cause for details): $cause'
      : '$cause';
}

/// The error of a resource whose params depend (via
/// [ResourceParamsContext.chain]) on a resource in the `error` state.
final class ResourceDependencyError implements Exception {
  ResourceDependencyError(this.dependency) : cause = dependency.error();

  /// The dependency that errored.
  final Resource<Object?> dependency;

  /// The error of [dependency].
  final Object? cause;

  @override
  String toString() => 'ResourceDependencyError: Dependency error ($cause)';
}

/// Status codes that can be thrown from a resource's params function to
/// transition the resource to a status without a request.
final class ResourceParamsStatus implements Exception {
  const ResourceParamsStatus._(this.name);

  final String name;

  /// Transitions the resource to the `idle` status.
  static const ResourceParamsStatus idle = ResourceParamsStatus._('IDLE');

  /// Transitions the resource to the `loading` status.
  static const ResourceParamsStatus loading = ResourceParamsStatus._('LOADING');

  @override
  String toString() => 'ResourceParamsStatus.$name';
}

/// Passed to resource params functions.
final class ResourceParamsContext {
  const ResourceParamsContext._();

  /// Chains the current params off of the value of another resource:
  /// returns its value when its status is `resolved` or `local`, or
  /// propagates its status to the current resource otherwise.
  T chain<T>(Resource<T> resource) {
    switch (resource.status()) {
      case ResourceStatus.idle:
        throw ResourceParamsStatus.idle;
      case ResourceStatus.error:
        throw ResourceDependencyError(resource);
      case ResourceStatus.loading:
      case ResourceStatus.reloading:
        throw ResourceParamsStatus.loading;
      case ResourceStatus.resolved:
      case ResourceStatus.local:
        return resource.value();
    }
  }
}

/// The [ResourceParamsContext] passed to every params function.
const ResourceParamsContext resourceParamsContext = ResourceParamsContext._();

/// The reason of an aborted resource load.
final class ResourceAbortedException implements Exception {
  const ResourceAbortedException();

  @override
  String toString() => 'AbortError: The operation was aborted.';
}

/// Signals that a resource load was cancelled (the platform-neutral
/// equivalent of the DOM `AbortSignal`).
final class ResourceAbortSignal {
  ResourceAbortSignal._();

  bool _aborted = false;
  Object? _reason;
  List<void Function()>? _listeners;
  Completer<void>? _whenAborted;

  /// Whether the load was aborted.
  bool get aborted => _aborted;

  /// The abort reason, once aborted.
  Object? get reason => _reason;

  /// Completes when the load is aborted.
  Future<void> get whenAborted {
    if (_aborted) return Future<void>.value();
    return (_whenAborted ??= Completer<void>()).future;
  }

  /// Calls [listener] (once) when the load is aborted. Like the DOM's
  /// `addEventListener('abort')`, nothing happens if already aborted.
  void addListener(void Function() listener) {
    if (_aborted) return;
    (_listeners ??= <void Function()>[]).add(listener);
  }

  void removeListener(void Function() listener) {
    _listeners?.remove(listener);
  }

  /// Throws [reason] if aborted.
  void throwIfAborted() {
    if (_aborted) throw _reason!;
  }

  void _abort(Object reason) {
    if (_aborted) return;
    _aborted = true;
    _reason = reason;
    final listeners = _listeners;
    _listeners = null;
    if (listeners != null) {
      for (final listener in listeners) {
        listener();
      }
    }
    _whenAborted?.complete();
  }
}

/// Creates and aborts a [ResourceAbortSignal].
final class ResourceAbortController {
  final ResourceAbortSignal signal = ResourceAbortSignal._();

  void abort([Object reason = const ResourceAbortedException()]) => signal._abort(reason);
}

/// The parameters of a resource loader.
final class ResourceLoaderParams<R> {
  const ResourceLoaderParams(this.params, this.abortSignal, this.previous);

  /// The request computed by the params function.
  final R params;

  /// Aborted when the request changes or the resource is destroyed.
  final ResourceAbortSignal abortSignal;

  /// The status of the resource before this load.
  final ({ResourceStatus status}) previous;
}

/// Loads the value of a resource for a request.
typedef ResourceLoader<T, R> = FutureOr<T> Function(ResourceLoaderParams<R> params);

/// Loads a signal of values (or errors) for a request, which can change over
/// time as new values are received.
typedef ResourceStreamingLoader<T, R> = FutureOr<Signal<ResourceStreamItem<T>>?> Function(
    ResourceLoaderParams<R> params);

/// Constructs a [ResourceRef] that projects a reactive request (computed by
/// [params]) to an asynchronous operation defined by [loader] (a future of
/// the value) or [stream] (a signal of values that can change over time),
/// exposing the result through signals.
///
/// When [params] returns `null` the resource is `idle`. Without [params] the
/// loader runs once (and on [WritableResource.reload]); `R` must then be
/// nullable since the loader receives `null`.
///
/// [defaultValue] is the value while no value is available; it is required
/// when `T` is non-nullable (an [ArgumentError] is thrown otherwise).
///
/// Must be called in an injection context unless [injector] is given.
///
/// [id] caches the loaded value in [TransferState] during server-side
/// rendering and reuses it on the client while the hydration cache is
/// active ([CACHE_ACTIVE], provided by `provideClientHydration()`), so the
/// first load is not repeated in the browser. It must be identical on the
/// server and the client, and the value must survive the JSON round trip
/// of [TransferState] as a `T`.
ResourceRef<T> resource<T, R>({
  R? Function(ResourceParamsContext ctx)? params,
  ResourceLoader<T, R>? loader,
  ResourceStreamingLoader<T, R>? stream,
  T? defaultValue,
  ValueEqualityFn<T>? equal,
  Injector? injector,
  String? debugName,
  String? id,
}) {
  if ((loader == null) == (stream == null)) {
    throw ArgumentError('Exactly one of `loader` and `stream` must be given.');
  }
  if (params == null && null is! R) {
    throw ArgumentError('`R` must be nullable when no `params` function is given: the loader receives null.');
  }
  final T initial = resolveResourceDefaultValue<T>(defaultValue, 'resource');
  if (ngDevModeEnabled && injector == null) assertResourceInInjectionContext('resource');
  return ResourceImpl<T, R>(
    params ?? _noParams,
    stream ?? _createLoader<T, R>(loader!),
    initial,
    equal != null ? _wrapEqualityFn<T>(equal) : null,
    debugName,
    injector ?? inject<Injector>(Injector),
    transferCacheKey: id != null ? makeStateKey<T>(id) : null,
    hasParams: params != null,
    isStreaming: stream != null,
  );
}

Null _noParams(ResourceParamsContext ctx) => null;

/// Throws when called outside of an injection context (Angular's
/// `assertInInjectionContext(fn)`), naming [fn] in the message.
void assertResourceInInjectionContext(String fn) {
  if (getCurrentInjector() == null) {
    throw RuntimeError(
        ResourceErrorCode.missingInjectionContext,
        '$fn() can only be used within an injection context such as a constructor, a factory function, a field '
        'initializer, or a function used with `runInInjectionContext`');
  }
}

/// Returns [defaultValue] as a `T`, throwing an [ArgumentError] when it is
/// missing and `T` is not nullable.
T resolveResourceDefaultValue<T>(T? defaultValue, String fn) {
  if (defaultValue is T) return defaultValue;
  throw ArgumentError('$fn<$T>() needs a `defaultValue` because `$T` is not nullable '
      '(or use `$fn<$T?>()`, whose value is null while no value is available).');
}

ValueEqualityFn<T> _wrapEqualityFn<T>(ValueEqualityFn<T> equal) =>
    (a, b) => a == null || b == null ? a == b : equal(a, b);

ResourceStreamingLoader<T, R> _createLoader<T, R>(ResourceLoader<T, R> loader) {
  return (params) async {
    try {
      return signal<ResourceStreamItem<T>>(ResourceStreamValue<T>(await loader(params)));
    } catch (error) {
      return signal<ResourceStreamItem<T>>(ResourceStreamError<T>(error));
    }
  };
}

// ---------------------------------------------------------------------------
// Implementation
// ---------------------------------------------------------------------------

enum _InternalStatus { idle, loading, resolved, local }

/// The current request combined with a reload counter.
final class _WrappedRequest {
  const _WrappedRequest(this.request, this.reload, {this.hasRequest = false, this.status, this.error});

  final Object? request;

  /// False for Angular's `undefined` request.
  final bool hasRequest;
  final int reload;
  final _InternalStatus? status;
  final Object? error;
}

const _WrappedRequest _destroyedRequest = _WrappedRequest(null, 0);

final class _ResourceState<T> {
  const _ResourceState(this.extRequest, this.status, this.previousStatus, this.stream);

  final _WrappedRequest extRequest;
  final _InternalStatus status;
  final ResourceStatus previousStatus;
  final Signal<ResourceStreamItem<T>>? stream;
}

bool _inParamsFunction = false;

/// Whether a params function is running (resources cannot be created in
/// one).
bool isInParamsFunction() => _inParamsFunction;

/// Flags that a params-like function is running (Angular's
/// `setInParamsFunction`), for APIs such as `debounced()` that read a
/// source the way a params function does. Returns the previous value, to
/// restore when nested.
bool setInParamsFunction(bool value) {
  final prev = _inParamsFunction;
  _inParamsFunction = value;
  return prev;
}

/// The error thrown when a resource is created inside the `params` of
/// another resource (NG0992).
RuntimeError invalidResourceCreationInParams() => RuntimeError(ResourceErrorCode.invalidResourceCreationInParams,
    ngDevModeEnabled ? 'Cannot create a resource inside the `params` of another resource' : null);

/// Rethrows the errors that must escape a params function instead of
/// becoming the resource's error.
void rethrowFatalErrors(Object error) {
  if (error is RuntimeError && error.code == ResourceErrorCode.invalidResourceCreationInParams) throw error;
}

/// Tracks one load in [PendingTasksInternal]; removing it is idempotent.
final class _PendingTask {
  _PendingTask(this._tasks) : _id = _tasks.add();

  final PendingTasksInternal _tasks;
  final int _id;
  bool _done = false;

  void resolve() {
    if (_done) return;
    _done = true;
    _tasks.remove(_id);
  }
}

/// The value signal of a resource: reads the derived value and writes
/// through the resource (Angular patches `set`/`update` on the computed).
final class _ResourceValueSignal<T> implements WritableSignal<T> {
  _ResourceValueSignal(this._source, this._resource);

  final Signal<T> _source;
  final ResourceImpl<T, Object?> _resource;

  @override
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  T call() => _source();

  @override
  void set(T value) => _resource.set(value);

  @override
  void update(T Function(T value) updateFn) => _resource.update(updateFn);

  @override
  Signal<T> asReadonly() => _source;

  @override
  String toString() => _source.toString();
}

/// Implementation of `resource()`: a `linkedSignal` holds the state, which
/// changes instantaneously when the request changes, and an effect runs the
/// loader.
///
/// Subclasses (`httpResource`) override [load].
class ResourceImpl<T, R> implements ResourceRef<T>, GenericResource<T> {
  /// [request] computes the request; [loaderFn] loads it (unless [load] is
  /// overridden). [getInitialStream] can provide the initial value
  /// synchronously (e.g. from a transfer cache). [transferCacheKey] stores
  /// the value in [TransferState] on the server and restores it on the
  /// client (see `resource(id:)`).
  ResourceImpl(
    R? Function(ResourceParamsContext ctx) request,
    ResourceStreamingLoader<T, R>? loaderFn,
    T defaultValue,
    ValueEqualityFn<T>? equal,
    String? debugName,
    Injector injector, {
    Signal<ResourceStreamItem<T>>? Function(R request)? getInitialStream,
    StateKey<T>? transferCacheKey,
    bool hasParams = true,
    bool isStreaming = false,
  })  : _loaderFn = loaderFn,
        _equal = equal,
        _debugName = debugName,
        _isStreaming = isStreaming,
        _getInitialStream = getInitialStream,
        _transferCacheKey = transferCacheKey,
        _defaultValue = defaultValue {
    if (_inParamsFunction) throw invalidResourceCreationInParams();

    if (transferCacheKey != null) {
      final cacheState = injector.get<CacheState?>(CACHE_ACTIVE, optional: true);
      _cacheState = cacheState;
      _isServer = isPlatformServer(injector.get<String?>(PLATFORM_ID, optional: true) ?? 'browser');
      // On the client `TransferState` is only read with hydration, which
      // provides the lookup.
      _transferState = _isServer
          ? injector.get<TransferState?>(TransferState, optional: true)
          : cacheState?.getTransferState?.call(injector);
    }

    final valueSignal = computed<T>(() {
      final state = _state();
      final streamValue = state.stream?.call();
      if (streamValue == null) return defaultValue;
      // Prevents `hasValue()` from throwing when a reload happened in the
      // error state.
      if (state.status == _InternalStatus.loading && _error() != null) return defaultValue;
      return switch (streamValue) {
        ResourceStreamValue<T>(:final value) => value,
        ResourceStreamError<T>() => throw ResourceValueError(_error()!),
      };
    }, equal: equal, debugName: _name('value'));
    value = _ResourceValueSignal<T>(valueSignal, this);

    final paramsSignal = computed<R?>(() {
      final prev = _inParamsFunction;
      _inParamsFunction = true;
      try {
        return request(resourceParamsContext);
      } finally {
        _inParamsFunction = prev;
      }
    }, debugName: _name('params'));

    extRequest = linkedSignal<Object>(() {
      final prev = _inParamsFunction;
      _inParamsFunction = true;
      try {
        final request = paramsSignal();
        return _WrappedRequest(request, 0, hasRequest: request != null || !hasParams);
      } catch (error) {
        rethrowFatalErrors(error);
        if (identical(error, ResourceParamsStatus.idle)) {
          return const _WrappedRequest(null, 0, status: _InternalStatus.idle);
        } else if (identical(error, ResourceParamsStatus.loading)) {
          return const _WrappedRequest(null, 0, status: _InternalStatus.loading);
        }
        return _WrappedRequest(null, 0, error: error);
      } finally {
        _inParamsFunction = prev;
      }
    }, debugName: _name('extRequest'));

    _state = linkedSignalFrom<Object, _ResourceState<T>>(
      source: extRequest.call,
      computation: _computeState,
      debugName: _name('state'),
    );

    _effectRef = runInInjectionContext(
      injector,
      () => effect((_) => unawaited(_loadEffect()), manualCleanup: true, debugName: _name('loadEffect')),
    );

    _pendingTasks = injector.get<PendingTasksInternal?>(PendingTasksInternal, optional: true);

    // Cancel any pending request when the resource itself is destroyed.
    _unregisterOnDestroy = injector.get<DestroyRef>(DestroyRef).onDestroy(() {
      // The owner is being destroyed: it drops its callbacks itself.
      _unregisterOnDestroy = null;
      destroy();
    });

    status = computed<ResourceStatus>(() => _projectStatusOfState(_state()), debugName: _name('status'));

    _error = computed<Object?>(() {
      final item = _state().stream?.call();
      return item is ResourceStreamError<T> ? item.error : null;
    }, debugName: _name('error'));

    isLoading = computed<bool>(() {
      final s = status();
      return s == ResourceStatus.loading || s == ResourceStatus.reloading;
    }, debugName: _name('isLoading'));

    _isValueDefined = computed<bool>(() {
      // Check the error state first to prevent the error from bubbling up.
      if (status() == ResourceStatus.error) return false;
      return value() != null;
    });
  }

  ResourceStreamingLoader<T, R>? _loaderFn;
  final ValueEqualityFn<T>? _equal;
  final String? _debugName;
  final bool _isStreaming;
  Signal<ResourceStreamItem<T>>? Function(R request)? _getInitialStream;
  final StateKey<T>? _transferCacheKey;
  final T _defaultValue;
  CacheState? _cacheState;
  TransferState? _transferState;
  bool _isServer = false;

  @override
  late final WritableSignal<T> value;

  @override
  late final Signal<ResourceStatus> status;

  late final Signal<Object?> _error;

  @override
  Signal<Object?> get error => _error;

  @override
  late final Signal<bool> isLoading;

  late final Signal<bool> _isValueDefined;

  Signal<ResourceSnapshot<T>>? _snapshot;

  /// The current request combined with a reload counter, which allows the
  /// resource to be reloaded on imperative command. Exposed (as an opaque
  /// signal) for subclasses that reset state when the request changes.
  late final WritableSignal<Object> extRequest;

  late final WritableSignal<_ResourceState<T>> _state;
  late final EffectRef _effectRef;
  late final PendingTasksInternal? _pendingTasks;
  void Function()? _unregisterOnDestroy;

  ResourceAbortController? _pendingController;
  _PendingTask? _pendingTask;
  bool _destroyed = false;

  String? _name(String internal) =>
      ngDevModeEnabled ? 'Resource${_debugName != null ? '#$_debugName' : ''}.$internal' : null;

  _ResourceState<T> _computeState(Object source, PreviousValue<Object, _ResourceState<T>>? previous) {
    final extRequest = source as _WrappedRequest;
    var status = extRequest.status;
    Signal<ResourceStreamItem<T>>? stream;

    if (extRequest.error != null) {
      status = _InternalStatus.resolved;
      stream = signal<ResourceStreamItem<T>>(ResourceStreamError<T>(extRequest.error!), debugName: _name('stream'));
    } else if (status == null) {
      if (previous == null) {
        final getInitialStream = _getInitialStream;
        // Cleared so it doesn't hold onto memory.
        _getInitialStream = null;
        final transferState = _transferState;
        final cacheKey = _transferCacheKey;
        if ((_cacheState?.isActive ?? false) &&
            cacheKey != null &&
            transferState != null &&
            extRequest.hasRequest &&
            transferState.hasKey(cacheKey)) {
          stream = signal<ResourceStreamItem<T>>(ResourceStreamValue<T>(transferState.get<T>(cacheKey, _defaultValue)),
              debugName: _name('stream'));
        }
        if (stream == null && getInitialStream != null && extRequest.hasRequest) {
          stream = getInitialStream(extRequest.request as R);
        }
        status = !extRequest.hasRequest
            ? _InternalStatus.idle
            : stream != null
                ? _InternalStatus.resolved
                : _InternalStatus.loading;
      } else {
        status = extRequest.hasRequest ? _InternalStatus.loading : _InternalStatus.idle;
        final previousRequest = previous.value.extRequest;
        if (previousRequest.hasRequest == extRequest.hasRequest &&
            defaultEquals(previousRequest.request, extRequest.request)) {
          stream = previous.value.stream;
        }
      }
    }

    return _ResourceState<T>(
      extRequest,
      status,
      previous != null ? untracked(() => _projectStatusOfState(previous.value)) : ResourceStatus.idle,
      stream,
    );
  }

  @override
  Signal<ResourceSnapshot<T>> get snapshot => _snapshot ??= computed<ResourceSnapshot<T>>(() {
        final s = status();
        if (s == ResourceStatus.error) return ResourceErrorSnapshot<T>(_error()!);
        return ResourceValueSnapshot<T>(s, value());
      });

  @override
  bool hasValue() => _isValueDefined();

  @override
  V withValueType<V>(V Function<W>(Resource<W> resource) fn) => fn<T>(this);

  @override
  Resource<T> asReadonly() => this;

  @override
  void update(T Function(T value) updater) => set(updater(untracked(value.call)));

  /// Called directly via [set] or via `value.set()`.
  @override
  void set(T value) {
    if (_destroyed) return;

    final error = untracked(_error.call);
    final state = untracked(_state.call);

    if (error == null) {
      final current = untracked(this.value.call);
      final equal = _equal;
      if (state.status == _InternalStatus.local &&
          (equal != null ? equal(current, value) : defaultEquals(current, value))) {
        return;
      }
    }

    // Enter the local state with the user-defined value.
    _state.set(_ResourceState<T>(
      state.extRequest,
      _InternalStatus.local,
      ResourceStatus.local,
      signal<ResourceStreamItem<T>>(ResourceStreamValue<T>(value), debugName: _name('stream')),
    ));

    // Departing from whatever state the resource was in: cancel any
    // in-progress loading operation.
    _abortInProgressLoad();
  }

  @override
  bool reload() {
    // In-progress loads are not restarted.
    final status = untracked(_state.call).status;
    if (status == _InternalStatus.idle || status == _InternalStatus.loading) return false;

    // Increment the reload counter to switch the state to reloading.
    extRequest.update((r) {
      final request = r as _WrappedRequest;
      return _WrappedRequest(request.request, request.reload + 1, hasRequest: request.hasRequest);
    });
    return true;
  }

  @override
  void destroy() {
    _destroyed = true;
    final unregister = _unregisterOnDestroy;
    _unregisterOnDestroy = null;
    unregister?.call();
    _effectRef.destroy();
    _abortInProgressLoad();
    _loaderFn = null;

    // Destroyed resources enter the idle state.
    _state.set(_ResourceState<T>(_destroyedRequest, _InternalStatus.idle, ResourceStatus.idle, null));
  }

  /// Loads [params]: by default calls the loader given to the constructor.
  FutureOr<Signal<ResourceStreamItem<T>>?> load(ResourceLoaderParams<R> params) => _loaderFn!(params);

  Future<void> _loadEffect() async {
    final current = extRequest() as _WrappedRequest;

    // The status before any state transition, untracked: the effect depends
    // on the request only.
    final state = untracked(_state.call);

    // A changed request invalidates the previous load even when the new
    // params are unavailable or errored. Cancel it before returning so its
    // pending task cannot keep the app unstable.
    _abortInProgressLoad();

    if (!current.hasRequest) {
      // Nothing to load (and the state is already not loading).
      return;
    } else if (state.status != _InternalStatus.loading) {
      // Not loading or reloading: this request is stale.
      return;
    }

    // This load's pending task, kept locally: after a cancellation
    // `_pendingTask` no longer represents it but this load may still settle.
    final tasks = _pendingTasks;
    final pendingTask = tasks == null ? null : _PendingTask(tasks);
    _pendingTask = pendingTask;

    final controller = _pendingController = ResourceAbortController();
    final abortSignal = controller.signal;

    // Ignore the result if the load was aborted or the request changed.
    bool shouldDiscard() => abortSignal.aborted || !identical(untracked(extRequest.call), current);

    try {
      // Only the request side of a resource is reactive.
      final result = untracked(() => load(ResourceLoaderParams<R>(
            current.request as R,
            abortSignal,
            (status: state.previousStatus),
          )));

      final Signal<ResourceStreamItem<T>>? stream =
          result is Future<Signal<ResourceStreamItem<T>>?> ? await result : result;
      if (shouldDiscard()) return;

      _state.set(_ResourceState<T>(current, _InternalStatus.resolved, ResourceStatus.resolved, stream));
      if (_isServer && stream != null) _saveToTransferState(untracked(stream.call));
    } catch (error) {
      rethrowFatalErrors(error);
      if (shouldDiscard()) return;

      _state.set(_ResourceState<T>(
        current,
        _InternalStatus.resolved,
        ResourceStatus.error,
        signal<ResourceStreamItem<T>>(ResourceStreamError<T>(error), debugName: _name('stream')),
      ));
    } finally {
      // The resource has a value: resolve the pending task.
      pendingTask?.resolve();

      // Once a non-streaming load settles there is nothing left to abort.
      if (!_isStreaming && identical(_pendingController?.signal, abortSignal)) {
        _pendingController = null;
      }
    }
  }

  void _saveToTransferState(ResourceStreamItem<T> result) {
    final key = _transferCacheKey;
    final transferState = _transferState;
    if (key != null && transferState != null && result is ResourceStreamValue<T>) {
      transferState.set<T>(key, result.value);
    }
  }

  void _abortInProgressLoad() {
    final controller = _pendingController;
    _pendingController = null;
    if (controller != null) untracked(controller.abort);

    // An aborted load no longer blocks stability.
    final task = _pendingTask;
    _pendingTask = null;
    task?.resolve();
  }

  @override
  String toString() => 'Resource${_debugName != null ? '#$_debugName' : ''}';
}

ResourceStatus _projectStatusOfState(_ResourceState<Object?> state) {
  switch (state.status) {
    case _InternalStatus.loading:
      return state.extRequest.reload == 0 ? ResourceStatus.loading : ResourceStatus.reloading;
    case _InternalStatus.resolved:
      return state.stream!() is ResourceStreamValue ? ResourceStatus.resolved : ResourceStatus.error;
    case _InternalStatus.idle:
      return ResourceStatus.idle;
    case _InternalStatus.local:
      return ResourceStatus.local;
  }
}
