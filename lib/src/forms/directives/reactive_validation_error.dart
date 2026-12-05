// Port of angular/packages/forms/src/directives/reactive_validation_error.ts.
import '../model/model.dart';

/// A validation error from a reactive (`AbstractControl`) form, in the shape
/// signal-forms custom controls consume (`kind`, `context`).
class ReactiveValidationError<T> {
  const ReactiveValidationError({required this.kind, required this.context, required this.control, this.message});

  /// The error key (e.g. `required`).
  final String kind;

  /// The error data.
  final T context;

  /// The control the error belongs to.
  final AbstractControl<Object?> control;

  /// An optional human-readable message.
  final String? message;

  @override
  String toString() => 'ReactiveValidationError($kind: $context)';
}
