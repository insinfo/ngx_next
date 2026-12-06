// Errors of the view tree: the details passed to error interceptors and the
// wrapping of non-error values. Port of the error-boundary part of
// angular/packages/core/src/error_handler.ts (`ErrorDetails`,
// `encapsulateBoundaryError`, `isErrorLike`, `ErrorBoundaryWrappedError`).

/// A function intercepting the errors thrown while rendering a view and its
/// descendants (Angular's `LView[ON_ERROR]`): the `onError` option of
/// `ViewContainerRef.createComponent` / `createEmbeddedView` and the
/// primary view of a `@boundary` block.
typedef ViewErrorCallback = void Function(Object error, ErrorDetails details);

/// Information about an error thrown while rendering a view (Angular's
/// `ErrorDetails`).
class ErrorDetails {
  const ErrorDetails({
    required this.declarationType,
    required this.declarationInstance,
    this.boundary,
    this.caughtBy,
    this.stackTrace,
  });

  /// The class of the component whose template declares the view where the
  /// error occurred.
  final Type? declarationType;

  /// The instance of that component.
  final Object? declarationInstance;

  /// The error boundary that caught the error, when one did.
  final BoundaryDetails? boundary;

  /// The function that intercepted the error, if any.
  final Function? caughtBy;

  /// Where the error was thrown (Dart keeps stack traces apart from errors;
  /// JavaScript errors carry theirs).
  final StackTrace? stackTrace;

  /// A copy with [boundary] set (Angular writes `details.boundary`).
  ErrorDetails withBoundary(BoundaryDetails boundary) => ErrorDetails(
        declarationType: declarationType,
        declarationInstance: declarationInstance,
        boundary: boundary,
        caughtBy: caughtBy,
        stackTrace: stackTrace,
      );

  @override
  String toString() => 'ErrorDetails(declarationType: $declarationType'
      '${boundary == null ? '' : ', boundary: ${boundary!.type}'})';
}

/// The `@boundary` block that caught a rendering error
/// (`ErrorDetails.boundary`).
class BoundaryDetails {
  const BoundaryDetails({required this.type, required this.reset});

  /// The component whose template declares the boundary.
  final Type? type;

  /// Retries rendering the boundary's main content.
  final void Function() reset;
}

/// Whether [error] is a conventional Dart error value (Angular's
/// `isErrorLike`, which accepts `Error` instances and objects shaped like
/// them): an [Error] or an [Exception].
bool isErrorLike(Object error) => error is Error || error is Exception;

/// The error handed to error interceptors for [error] (Angular's
/// `encapsulateBoundaryError`): [error] itself when it is error-like,
/// otherwise an [ErrorBoundaryWrappedError] whose [ErrorBoundaryWrappedError.cause]
/// is the thrown value.
Object encapsulateBoundaryError(Object error) => isErrorLike(error) ? error : ErrorBoundaryWrappedError(error);

/// Thrown value that is neither an [Error] nor an [Exception], caught by an
/// error boundary (Angular's `ErrorBoundaryWrappedError`).
class ErrorBoundaryWrappedError extends Error {
  ErrorBoundaryWrappedError(this.cause);

  /// The value that was thrown.
  final Object cause;

  String get message => _devMode
      ? "Error boundary caught an error that's not an Error instance: $cause. "
          "Check this error's .cause for the actual error."
      : '$cause';

  @override
  String toString() => 'ErrorBoundaryWrappedError: $message';
}

/// `ngDevModeEnabled` (view.dart imports this library).
const bool _devMode = !bool.fromEnvironment('ngx.prod');

/// Thrown when an error falls through a `@boundary` block whose `@error`
/// blocks all have a `when` condition and none matches (Angular's
/// `BoundaryError`).
class BoundaryError extends Error {
  BoundaryError(this.message, {this.cause});

  final String message;

  /// The error the boundary caught.
  final Object? cause;

  @override
  String toString() => 'BoundaryError: $message${cause == null ? '' : '\nCaused by: $cause'}';
}
