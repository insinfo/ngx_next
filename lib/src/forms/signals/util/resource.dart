// Resource helpers used by signal forms.
//
// The resource primitives themselves (`resource()`, `Resource`,
// `ResourceStatus`, snapshots, `ResourceParamsContext.chain`, ...) are the
// shared port in `common/http/resource/resource.dart`, so the resources a
// user creates (including `httpResource`) plug directly into
// `validateAsync`/`validateHttp`. This file adds the two pieces of Angular's
// `@angular/core` resource API that port does not provide yet:
// `resourceFromSnapshots()` and `debounced()`.
//
// TODO(forms): `resourceFromSnapshots()` and `debounced()` belong next to
// `resource()` (Angular exports them from `@angular/core`); move them there
// and expose `setInParamsFunction()` so `debounced()` can flag its source
// read like Angular does (creating a resource inside it must throw NG0995).
import 'dart:async';

import '../../../common/http/resource/resource.dart';
import '../../../core/di/injector.dart';
import '../../../core/signals/signals.dart';

export '../../../common/http/resource/resource.dart'
    show
        Resource,
        ResourceRef,
        WritableResource,
        ResourceStatus,
        ResourceSnapshot,
        ResourceValueSnapshot,
        ResourceErrorSnapshot,
        ResourceStreamItem,
        ResourceStreamValue,
        ResourceStreamError,
        ResourceLoaderParams,
        ResourceLoader,
        ResourceStreamingLoader,
        ResourceParamsContext,
        ResourceParamsStatus,
        ResourceDependencyError,
        ResourceValueError,
        ResourceAbortSignal,
        resource;

/// Reads [resource] inside a `params` function (Angular's `params: ({chain})
/// => chain(resource)`).
T chainResource<T>(Resource<T> resource) => resourceParamsContext.chain(resource);

/// A [Resource] backed by a signal of snapshots (Angular's
/// `resourceFromSnapshots`).
Resource<T> resourceFromSnapshots<T>(Signal<ResourceSnapshot<T>> source) => _SnapshotResource<T>(source);

class _SnapshotResource<T> implements Resource<T> {
  _SnapshotResource(this.snapshot) {
    value = computed<T>(() => switch (snapshot()) {
          ResourceValueSnapshot<T>(:final value) => value,
          ResourceErrorSnapshot<T>(:final error) => throw ResourceValueError(error),
        });
    status = computed<ResourceStatus>(() => snapshot().status);
    error = computed<Object?>(() => switch (snapshot()) {
          ResourceErrorSnapshot<T>(:final error) => error,
          ResourceValueSnapshot<T>() => null,
        });
    isLoading = computed<bool>(() {
      final s = snapshot().status;
      return s == ResourceStatus.loading || s == ResourceStatus.reloading;
    });
    _isValueDefined = computed<bool>(() => switch (snapshot()) {
          ResourceValueSnapshot<T>(:final value) => value != null,
          ResourceErrorSnapshot<T>() => false,
        });
  }

  @override
  final Signal<ResourceSnapshot<T>> snapshot;
  @override
  late final Signal<T> value;
  @override
  late final Signal<ResourceStatus> status;
  @override
  late final Signal<Object?> error;
  @override
  late final Signal<bool> isLoading;
  late final Signal<bool> _isValueDefined;

  @override
  bool hasValue() => _isValueDefined();
}

/// How long to debounce: a millisecond count (`int`) or a function
/// `FutureOr<void> Function(T value, ResourceSnapshot<T> last)` whose returned
/// future delays the value (Angular's `DebounceTimer`).
typedef DebounceTimer<T> = Object;

class _DebounceSource<T> {
  _DebounceSource.value(this.value)
      : error = null,
        thrown = false;
  _DebounceSource.error(this.error)
      : value = null,
        thrown = true;
  final T? value;
  final Object? error;
  final bool thrown;
}

/// Port of `debounced()`: a [Resource] following [source] after [wait].
Resource<T> debounced<T>(T Function() source, DebounceTimer<T> wait, {Injector? injector, ValueEqualityFn<T>? equal}) {
  if (isInParamsFunction()) {
    throw StateError('NG0995: Cannot create a resource inside the `params` of another resource');
  }
  final inj = injector ?? inject<Injector>(Injector);
  Object? active;
  T? pendingValue;
  Timer? activeTimer;
  void cancelTimer() {
    activeTimer?.cancel();
    activeTimer = null;
  }

  final state = linkedSignalFrom<_DebounceSource<T>, ResourceSnapshot<T>>(
    source: () {
      try {
        return _DebounceSource<T>.value(source());
      } catch (err) {
        return _DebounceSource<T>.error(err);
      }
    },
    computation: (res, previous) {
      if (previous != null) return previous.value;
      if (res.thrown) return ResourceErrorSnapshot<T>(res.error!);
      return ResourceValueSnapshot<T>(ResourceStatus.resolved, res.value as T);
    },
  );
  final eq = equal ?? (T a, T b) => identical(a, b) || ((a is String || a is num) && a == b);
  final ref = effect((_) {
    T value;
    try {
      value = source();
    } catch (err) {
      state.set(ResourceErrorSnapshot<T>(err));
      cancelTimer();
      active = pendingValue = null;
      return;
    }
    final currentState = untracked(state);
    if (currentState.status == ResourceStatus.reloading || currentState.status == ResourceStatus.loading) {
      if (eq(value, pendingValue as T)) return;
    } else if (currentState is ResourceValueSnapshot<T> && currentState.status == ResourceStatus.resolved) {
      if (eq(value, currentState.value)) return;
    }
    cancelTimer();
    final FutureOr<void> result;
    if (wait is int) {
      final c = Completer<void>();
      activeTimer = Timer(Duration(milliseconds: wait), () {
        activeTimer = null;
        c.complete();
      });
      result = c.future;
    } else {
      result = (wait as FutureOr<void> Function(T, ResourceSnapshot<T>))(value, currentState);
    }
    if (result is! Future<void>) {
      state.set(ResourceValueSnapshot<T>(ResourceStatus.resolved, value));
      active = pendingValue = null;
    } else {
      if (currentState is ResourceValueSnapshot<T> && currentState.status != ResourceStatus.loading) {
        state.set(ResourceValueSnapshot<T>(ResourceStatus.loading, currentState.value));
      }
      active = result;
      pendingValue = value;
      result.then((_) {
        if (identical(active, result)) {
          state.set(ResourceValueSnapshot<T>(ResourceStatus.resolved, value));
          active = pendingValue = null;
        }
      });
    }
  }, manualCleanup: true);
  inj.get<DestroyRef?>(DestroyRef, optional: true)?.onDestroy(() {
    cancelTimer();
    active = null;
    ref.destroy();
  });
  return resourceFromSnapshots<T>(state);
}
