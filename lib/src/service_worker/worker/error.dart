// Port of angular/packages/service-worker/worker/src/error.ts.

/// An `Error` with a message (JavaScript's `new Error(message)`): the base of
/// the errors raised by the worker. `toString()` is JavaScript's
/// `Error.prototype.toString()` (`Error: <message>`), which is what clients
/// receive in `OPERATION_COMPLETED`/`VERSION_INSTALLATION_FAILED` messages.
class SwError extends Error {
  SwError(this.message);

  final String message;

  /// The JavaScript error name (`Error.prototype.name`).
  String get name => 'Error';

  @override
  String toString() => message.isEmpty ? name : '$name: $message';
}

/// An error after which the affected version must not serve new clients.
class SwCriticalError extends SwError {
  SwCriticalError(super.message);

  bool get isCritical => true;
}

/// A critical error after which the affected clients must reload.
class SwUnrecoverableStateError extends SwCriticalError {
  SwUnrecoverableStateError(super.message);

  bool get isUnrecoverableState => true;
}

/// `${error.message}\n${error.stack}` for errors, `${error}` otherwise.
String errorToString(Object? error) {
  if (error is SwError) return '${error.message}\n${error.stackTrace ?? ''}';
  if (error is Error) return '$error\n${error.stackTrace ?? ''}';
  return '$error';
}

/// The JavaScript-like name of [error] (`Error` for [SwError]s).
String errorName(Object error) => error is SwError ? error.name : error.runtimeType.toString();

/// The message of [error] (`error.message`).
String errorMessage(Object error) => error is SwError ? error.message : error.toString();
