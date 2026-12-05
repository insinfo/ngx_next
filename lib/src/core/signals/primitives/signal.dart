/// Port of `@angular/core/primitives/signals/src/signal.ts`.
///
/// Angular's `createSignal` returns a `[getter, set, update]` tuple of
/// closures. In Dart the node itself is returned and read/written through
/// [signalGetFn], [signalSetFn] and [signalUpdateFn] (no closures allocated);
/// the public `signal()` API subclasses [SignalNode] directly.
library;

import 'equality.dart';
import 'errors.dart';
import 'graph.dart';

/// If set, called after writable signals are updated.
ReactiveHookFn? _postSignalSetFn;

/// A writable source signal node (Angular's `SIGNAL_NODE`).
class SignalNode<T> extends ReactiveNode {
  SignalNode(this.value, [ValueEqualityFn<T>? equal])
      : equal = equal ?? defaultEquals;

  /// The current value.
  T value;

  /// Equality used to decide whether a write changes the value.
  ValueEqualityFn<T> equal;

  @override
  ReactiveNodeKind get kind => ReactiveNodeKind.signal;
}

/// Creates a [SignalNode] and runs the post-producer-created hook.
SignalNode<T> createSignal<T>(T initialValue, [ValueEqualityFn<T>? equal]) {
  final node = SignalNode<T>(initialValue, equal);
  runPostProducerCreatedFn(node);
  return node;
}

/// Sets the post-signal-set hook and returns the previous one.
ReactiveHookFn? setPostSignalSetFn(ReactiveHookFn? fn) {
  final prev = _postSignalSetFn;
  _postSignalSetFn = fn;
  return prev;
}

/// Reads [node], recording the dependency on the active consumer.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
T signalGetFn<T>(SignalNode<T> node) {
  producerAccessed(node);
  return node.value;
}

/// Writes [newValue] to [node], notifying consumers if it changed.
void signalSetFn<T>(SignalNode<T> node, T newValue) {
  if (!producerUpdatesAllowed()) {
    throwInvalidWriteToSignalError(node);
  }

  if (!node.equal(node.value, newValue)) {
    node.value = newValue;
    signalValueChanged(node);
  }
}

/// Updates [node] with the result of [updater] applied to its current value.
void signalUpdateFn<T>(SignalNode<T> node, T Function(T value) updater) {
  if (!producerUpdatesAllowed()) {
    throwInvalidWriteToSignalError(node);
  }

  signalSetFn(node, updater(node.value));
}

/// Invokes the post-signal-set hook, if any.
void runPostSignalSetFn(ReactiveNode node) {
  final fn = _postSignalSetFn;
  if (fn != null) fn(node);
}

/// Bumps the version of a source [node] whose value changed, increments the
/// epoch and notifies live consumers.
void signalValueChanged(ReactiveNode node) {
  node.version++;
  producerIncrementEpoch();
  producerNotifyConsumers(node);
  final fn = _postSignalSetFn;
  if (fn != null) fn(node);
}
