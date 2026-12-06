// Port of angular/packages/core/src/resource/debounce.ts.
import 'dart:async';

import '../di/injector.dart';
import '../signals/signals.dart';
import '../view/view.dart' show ngDevModeEnabled;
import 'from_snapshots.dart';
import 'resource.dart';

/// How long `debounced()` waits (Angular's `DebounceTimer<T>`, the union
/// `number | ((value: T, lastValue: ResourceSnapshot<T>) => Promise<void> |
/// void)`): an `int` number of milliseconds, or a
/// [DebounceWaitFn] whose returned future completes when the debounced
/// value should be updated (`null` updates it synchronously).
typedef DebounceTimer<T> = Object;

/// The function form of [DebounceTimer].
typedef DebounceWaitFn<T> = Future<void>? Function(T value, ResourceSnapshot<T> lastValue);

final class _Source<T> {
  _Source.value(this.value)
      : error = null,
        thrown = false;
  _Source.error(Object this.error)
      : value = null,
        thrown = true;
  final T? value;
  final Object? error;
  final bool thrown;
}

/// Creates a resource representing a debounced version of [source]: it
/// follows [source] once it stays unchanged for [wait], and is `loading`
/// (keeping the previous value) in between.
///
/// Must be called in an injection context unless [injector] is given.
/// [equal] compares successive values (default: identity, like
/// `Object.is`).
Resource<T> debounced<T>(T Function() source, DebounceTimer<T> wait,
    {Injector? injector, ValueEqualityFn<T>? equal}) {
  if (wait is! int && wait is! DebounceWaitFn<T>) {
    throw ArgumentError.value(wait, 'wait', 'Expected an int (milliseconds) or a DebounceWaitFn<$T>');
  }
  if (isInParamsFunction()) throw invalidResourceCreationInParams();
  if (ngDevModeEnabled && injector == null) assertResourceInInjectionContext('debounced');
  final inj = injector ?? inject<Injector>(Injector);

  Future<void>? active;
  T? pendingValue;
  Timer? activeTimer;

  void cancelTimer() {
    activeTimer?.cancel();
    activeTimer = null;
  }

  inj.get<DestroyRef>(DestroyRef).onDestroy(() {
    cancelTimer();
    active = null;
  });

  final state = linkedSignalFrom<_Source<T>, ResourceSnapshot<T>>(
    source: () {
      final prev = setInParamsFunction(true);
      try {
        return _Source<T>.value(source());
      } catch (err) {
        rethrowFatalErrors(err);
        return _Source<T>.error(err);
      } finally {
        setInParamsFunction(prev);
      }
    },
    computation: (res, previous) {
      // A state from the effect or a previous read is kept: the effect is
      // responsible for timing and state transitions.
      if (previous != null) return previous.value;
      // On the very first evaluation, determine the initial state
      // synchronously.
      if (res.thrown) return ResourceErrorSnapshot<T>(res.error!);
      return ResourceValueSnapshot<T>(ResourceStatus.resolved, res.value as T);
    },
  );

  final eq = equal ?? (T a, T b) => identical(a, b) || _sameValueZero(a, b);

  runInInjectionContext(inj, () {
    effect((_) {
      // Enter the error state if the source throws.
      T value;
      final prev = setInParamsFunction(true);
      try {
        value = source();
      } catch (err) {
        rethrowFatalErrors(err);
        state.set(ResourceErrorSnapshot<T>(err));
        cancelTimer();
        active = pendingValue = null;
        return;
      } finally {
        setInParamsFunction(prev);
      }

      final currentState = untracked(state.call);

      // Skip values equal to the pending or current one.
      if (currentState.status == ResourceStatus.reloading || currentState.status == ResourceStatus.loading) {
        if (eq(value, pendingValue as T)) return;
      } else if (currentState is ResourceValueSnapshot<T> && currentState.status == ResourceStatus.resolved) {
        if (eq(value, currentState.value)) return;
      }

      // The value changed: a pending timer from a previous wait is obsolete.
      cancelTimer();

      final Future<void>? result;
      if (wait is int) {
        final completer = Completer<void>();
        activeTimer = Timer(Duration(milliseconds: wait), () {
          activeTimer = null;
          completer.complete();
        });
        result = completer.future;
      } else {
        result = (wait as DebounceWaitFn<T>)(value, currentState);
      }

      if (result == null) {
        // Synchronous: go straight to resolved.
        state.set(ResourceValueSnapshot<T>(ResourceStatus.resolved, value));
        active = pendingValue = null;
      } else {
        // Asynchronous: stay in the loading or error state, otherwise enter
        // loading while keeping the current value until the new one lands.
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
    });
  });

  return resourceFromSnapshots<T>(state);
}

/// `Object.is` for the values whose identity is not meaningful in Dart
/// (numbers and strings can be equal but not identical).
bool _sameValueZero(Object? a, Object? b) {
  if (a is double && b is double) return a.isNaN ? b.isNaN : a == b && (a != 0 || a.isNegative == b.isNegative);
  return (a is num || a is String) && a == b;
}
