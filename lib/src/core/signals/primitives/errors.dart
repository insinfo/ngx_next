/// Port of `@angular/core/primitives/signals/src/errors.ts`.
library;

import 'graph.dart';

/// Signature of the function that throws when a signal is written from a
/// context where writes are not allowed (e.g. inside a `computed`).
typedef ThrowInvalidWriteToSignalErrorFn = Never Function(ReactiveNode node);

Never _defaultThrowError(ReactiveNode node) {
  final consumer = getActiveConsumer();
  var message = consumer != null && consumer.kind == ReactiveNodeKind.template
      ? 'Writing to signals is not allowed while the template is being '
          'rendered (eg. interpolations)'
      : 'Writing to signals is not allowed in a `computed`';
  final name = node.debugName;
  if (name != null && name.isNotEmpty) message += ". Signal: '$name'";
  throw StateError(message);
}

ThrowInvalidWriteToSignalErrorFn _throwInvalidWriteToSignalErrorFn =
    _defaultThrowError;

/// Throws the "invalid write to signal" error for [node].
Never throwInvalidWriteToSignalError(ReactiveNode node) =>
    _throwInvalidWriteToSignalErrorFn(node);

/// Replaces the function used to throw invalid-write errors. Returns the
/// previous function (Angular returns `void`; returned here so callers can
/// restore it).
ThrowInvalidWriteToSignalErrorFn setThrowInvalidWriteToSignalError(
  ThrowInvalidWriteToSignalErrorFn fn,
) {
  final prev = _throwInvalidWriteToSignalErrorFn;
  _throwInvalidWriteToSignalErrorFn = fn;
  return prev;
}
