/// Port of `@angular/core/primitives/signals/src/computed.ts`.
///
/// Angular stores the sentinel symbols `UNSET`, `COMPUTING` and `ERRORED` in
/// the `value` slot. To keep `value` strongly typed (no `as T` casts on the
/// read path) the Dart port stores the sentinel in a separate [state] field;
/// `value` is only meaningful when `state == ComputedState.value`.
library;

import 'equality.dart';
import 'graph.dart';

/// Lifecycle state of a computed (or linked signal) value. Mirrors Angular's
/// `UNSET` / `COMPUTING` / `ERRORED` sentinels.
enum ComputedState {
  /// No value has been calculated yet (Angular's `UNSET`).
  unset,

  /// A computation is in progress; used to detect cycles (`COMPUTING`).
  computing,

  /// The last computation threw; the error is cached (`ERRORED`).
  errored,

  /// [ComputedNode.value] holds a valid value.
  value,
}

/// Error message thrown when a computation reads itself.
const String cycleErrorMessage = 'Detected cycle in computations.';

/// A computation, which derives a value from a declarative reactive
/// expression. Computeds are both producers and consumers of reactivity.
class ComputedNode<T> extends ReactiveNode {
  ComputedNode(this.computation, [ValueEqualityFn<T>? equal])
      : equal = equal ?? defaultEquals {
    dirty = true;
  }

  /// The computation function which will produce a new value.
  T Function() computation;

  ValueEqualityFn<T> equal;

  /// See [ComputedState].
  ComputedState state = ComputedState.unset;

  /// Current value; valid only if `state == ComputedState.value`.
  late T value;

  /// If [state] is [ComputedState.errored], the error caught from the last
  /// computation attempt which will be re-thrown.
  Object? error;

  /// Stack trace of [error].
  StackTrace? errorStackTrace;

  @override
  ReactiveNodeKind get kind => ReactiveNodeKind.computed;

  @override
  bool producerMustRecompute() =>
      // Force a recomputation if there's no current value, or if the current
      // value is being calculated (which should throw an error).
      state == ComputedState.unset || state == ComputedState.computing;

  @override
  void producerRecomputeValue() {
    if (state == ComputedState.computing) {
      // Our computation somehow led to a cyclic read of itself.
      throw StateError(cycleErrorMessage);
    }

    final oldState = state;
    state = ComputedState.computing;

    final prevConsumer = consumerBeforeComputation(this);
    late T newValue;
    var errored = false;
    var wasEqual = false;
    try {
      newValue = computation();
      // Mark this node as errored if `equal` throws, but don't track any
      // reactive reads inside `equal`.
      setActiveConsumer(null);
      // `value` still holds the previous value here.
      wasEqual = oldState == ComputedState.value && equal(value, newValue);
      error = null;
      errorStackTrace = null;
    } catch (e, st) {
      errored = true;
      error = e;
      errorStackTrace = st;
    } finally {
      consumerAfterComputation(this, prevConsumer);
    }

    if (wasEqual) {
      // No change to `version` - old and new values are equivalent.
      state = ComputedState.value;
      return;
    }

    if (errored) {
      state = ComputedState.errored;
    } else {
      value = newValue;
      state = ComputedState.value;
    }
    version++;
  }
}

/// Creates a [ComputedNode] and runs the post-producer-created hook.
ComputedNode<T> createComputed<T>(
  T Function() computation, [
  ValueEqualityFn<T>? equal,
]) {
  final node = ComputedNode<T>(computation, equal);
  runPostProducerCreatedFn(node);
  return node;
}

/// Reads a computed node: brings it up to date, records the dependency and
/// returns the value (or re-throws the cached error).
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
T computedGet<T>(ComputedNode<T> node) {
  // Check if the value needs updating before returning it.
  producerUpdateValueVersion(node);
  // Record that someone looked at this signal.
  producerAccessed(node);
  if (node.state == ComputedState.errored) {
    Error.throwWithStackTrace(node.error!, node.errorStackTrace!);
  }
  return node.value;
}
