// Port of angular/packages/core/src/change_detection/pipe_transform.ts.

/// Marker interface implemented by pipes (Angular's `PipeTransform`).
///
/// Dart has no variadic methods, so instead of `transform(value, ...args)`
/// each pipe declares a `transform` method with typed positional parameters
/// (optional ones for optional pipe arguments). The ngx compiler calls it
/// with the pipe arguments written in the template.
abstract interface class PipeTransform {}
