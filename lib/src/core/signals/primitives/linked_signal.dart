/// Port of `@angular/core/primitives/signals/src/linked_signal.ts`.
///
/// Like [ComputedNode], the `UNSET`/`COMPUTING`/`ERRORED` sentinels live in a
/// separate [LinkedSignalNode.state] field.
library;

import 'computed.dart';
import 'equality.dart';
import 'errors.dart';
import 'graph.dart';
import 'signal.dart';

/// Previous source/value pair passed to a linked signal computation.
final class PreviousValue<S, D> {
  const PreviousValue(this.source, this.value);

  final S source;
  final D value;

  @override
  String toString() => 'PreviousValue(source: $source, value: $value)';
}

/// Computes a linked signal value from the [source] value and, optionally,
/// the [previous] source/value pair (`null` on first computation or after an
/// error).
typedef ComputationFn<S, D> = D Function(
  S source,
  PreviousValue<S, D>? previous,
);

/// A writable signal whose value is reset whenever its source changes.
class LinkedSignalNode<S, D> extends ReactiveNode {
  LinkedSignalNode(this.source, this.computation, [ValueEqualityFn<D>? equal])
      : equal = equal ?? defaultEquals {
    dirty = true;
  }

  /// Reactive dependency based on which the linked state is reset.
  S Function() source;

  /// Produces a new value from the source and the previous values.
  ComputationFn<S, D> computation;

  /// [computation] whatever [S] and [D] are: reading the field itself from a
  /// `LinkedSignalNode<Object?, Object?>` fails.
  Object get debugComputation => computation;

  ValueEqualityFn<D> equal;

  /// Value of the source signal that was used to derive the current value.
  late S sourceValue;

  /// See [ComputedState].
  ComputedState state = ComputedState.unset;

  /// Current value; valid only if `state == ComputedState.value`.
  late D value;

  /// Cached error when `state == ComputedState.errored`.
  Object? error;
  StackTrace? errorStackTrace;

  @override
  ReactiveNodeKind get kind => ReactiveNodeKind.linkedSignal;

  @override
  bool producerMustRecompute() =>
      state == ComputedState.unset || state == ComputedState.computing;

  @override
  void producerRecomputeValue() {
    if (state == ComputedState.computing) {
      throw StateError(cycleErrorMessage);
    }

    final oldState = state;
    state = ComputedState.computing;

    final prevConsumer = consumerBeforeComputation(this);
    late D newValue;
    var errored = false;
    var wasEqual = false;
    try {
      final newSourceValue = source();
      final oldValueValid = oldState == ComputedState.value;
      final prev =
          oldValueValid ? PreviousValue<S, D>(sourceValue, value) : null;
      newValue = computation(newSourceValue, prev);
      sourceValue = newSourceValue;
      // Don't track reactive reads inside `equal`.
      setActiveConsumer(null);
      wasEqual = oldValueValid && equal(value, newValue);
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

/// Creates a [LinkedSignalNode] and runs the post-producer-created hook.
LinkedSignalNode<S, D> createLinkedSignal<S, D>(
  S Function() sourceFn,
  ComputationFn<S, D> computationFn, [
  ValueEqualityFn<D>? equalityFn,
]) {
  final node = LinkedSignalNode<S, D>(sourceFn, computationFn, equalityFn);
  runPostProducerCreatedFn(node);
  return node;
}

/// Reads a linked signal node (same protocol as `computedGet`).
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
D linkedSignalGet<S, D>(LinkedSignalNode<S, D> node) {
  producerUpdateValueVersion(node);
  producerAccessed(node);
  if (node.state == ComputedState.errored) {
    Error.throwWithStackTrace(node.error!, node.errorStackTrace!);
  }
  return node.value;
}

/// Equivalent of Angular's `signalSetFn(node, newValue)` applied to a linked
/// signal node. When the node is errored (no value) the write always counts as
/// a change and `equal` is not invoked.
void _linkedSignalWrite<S, D>(LinkedSignalNode<S, D> node, D newValue) {
  if (!producerUpdatesAllowed()) {
    throwInvalidWriteToSignalError(node);
  }
  if (node.state != ComputedState.value || !node.equal(node.value, newValue)) {
    node.value = newValue;
    node.state = ComputedState.value;
    signalValueChanged(node);
  }
}

/// Explicitly sets the value of a linked signal.
void linkedSignalSetFn<S, D>(LinkedSignalNode<S, D> node, D newValue) {
  producerUpdateValueVersion(node);
  _linkedSignalWrite(node, newValue);
  producerMarkClean(node);
  node.error = null;
  node.errorStackTrace = null;
}

/// Updates a linked signal from its current value.
void linkedSignalUpdateFn<S, D>(
  LinkedSignalNode<S, D> node,
  D Function(D value) updater,
) {
  producerUpdateValueVersion(node);
  // update() can't work if the current state is ERRORED, as there's no value.
  if (node.state == ComputedState.errored) {
    Error.throwWithStackTrace(node.error!, node.errorStackTrace!);
  }
  if (!producerUpdatesAllowed()) {
    throwInvalidWriteToSignalError(node);
  }
  _linkedSignalWrite(node, updater(node.value));
  producerMarkClean(node);
}
