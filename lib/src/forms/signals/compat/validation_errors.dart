// Port of angular/packages/forms/signals/src/compat/validation_errors.ts.
import '../../directives/validators.dart' show ValidationErrors;
import '../../model/model.dart' show AbstractControl, FormArray, FormGroup;
import '../api/rules/validation/validation_errors.dart';

/// An error used for compat errors: a classic (reactive forms) validation
/// error, exposed to signal forms.
///
/// [kind] is the key of the error in the control's `errors` map and
/// [context] its value.
class CompatValidationError<T> extends ValidationError {
  CompatValidationError({required String kind, required this.context, required this.control}) : super(kind);

  /// The classic control that produced the error.
  final AbstractControl<Object?> control;

  /// The value of the error in the classic `errors` map.
  final T context;

  @override
  String toString() => 'CompatValidationError($kind, $context)';
}

/// Converts signal forms validation errors to reactive forms
/// [ValidationErrors].
///
/// Compat errors contribute their [CompatValidationError.context]; other
/// errors contribute themselves.
ValidationErrors? signalErrorsToValidationErrors(List<ValidationError> errors) {
  if (errors.isEmpty) return null;
  final errObj = <String, Object?>{};
  for (final error in errors) {
    errObj[error.kind] = error is CompatValidationError ? error.context : error;
  }
  return errObj;
}

/// Converts reactive forms validation errors of [control] to signal forms
/// [CompatValidationError]s.
List<CompatValidationError<Object?>> reactiveErrorsToSignalErrors(
    ValidationErrors? errors, AbstractControl<Object?> control) {
  if (errors == null) return const [];
  return [
    for (final entry in errors.entries)
      CompatValidationError<Object?>(context: entry.value, kind: entry.key, control: control),
  ];
}

/// Extracts the reactive errors of [control] and of its descendants.
List<CompatValidationError<Object?>> extractNestedReactiveErrors(AbstractControl<Object?> control) {
  final errors = <CompatValidationError<Object?>>[];
  final own = control.errors;
  if (own != null) errors.addAll(reactiveErrorsToSignalErrors(own, control));
  if (control is FormGroup) {
    for (final c in control.controls.values) {
      errors.addAll(extractNestedReactiveErrors(c));
    }
  } else if (control is FormArray) {
    for (final c in control.controls) {
      errors.addAll(extractNestedReactiveErrors(c));
    }
  }
  return errors;
}
