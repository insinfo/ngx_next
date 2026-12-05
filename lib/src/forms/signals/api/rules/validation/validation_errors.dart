// Port of angular/packages/forms/signals/src/api/rules/validation/
// validation_errors.ts.
//
// Angular validation errors are plain objects (`{kind: 'custom', message}`)
// whose `fieldTree` is filled in by the framework when a validator omits it.
// In Dart a validation error is a [ValidationError] (or a subclass carrying
// extra data); the framework assigns [ValidationError.fieldTree] once.
import '../../../../directives/shared.dart' show FormParseError;
import '../../types.dart';

/// A validation error.
class ValidationError implements FormParseError {
  ValidationError(this.kind, {this.message, FieldTree<Object?>? fieldTree, FormFieldBinding? formField})
      : _fieldTree = fieldTree,
        _formField = formField;

  /// Identifies the kind of error (e.g. `'required'`).
  @override
  final String kind;

  /// Human readable message.
  final String? message;

  FieldTree<Object?>? _fieldTree;
  FormFieldBinding? _formField;
  bool _autoAssignedFieldTree = false;

  /// The field the error is attached to. Validators may leave it null: the
  /// framework then assigns the field being validated.
  FieldTree<Object?>? get fieldTree => _fieldTree;

  /// The form field binding (directive) that produced the error (parse
  /// errors only).
  FormFieldBinding? get formField => _formField;

  @override
  String toString() => 'ValidationError($kind${message == null ? '' : ', $message'})';
}

/// Internal: sets the [ValidationError.formField] of a parse error.
void setErrorFormField(ValidationError error, FormFieldBinding? formField) => error._formField = formField;

/// Internal: assigns [fieldTree] to [error] unless it already has one
/// (Angular's `attachFieldTree`).
void attachFieldTree(ValidationError error, FieldTree<Object?> fieldTree) {
  final current = error._fieldTree;
  if (current == null) {
    error._fieldTree = fieldTree;
    error._autoAssignedFieldTree = true;
  } else if (error._autoAssignedFieldTree && !identical(current, fieldTree)) {
    throw StateError('Attempting to assign different field trees to the same error object. '
        'This can happen if the same object is returned by different validation functions.');
  }
}

/// Base class of the errors produced by the built-in validators (Angular's
/// `NgValidationError` / `BaseNgValidationError`).
abstract class NgValidationError extends ValidationError {
  NgValidationError(super.kind, {super.message, super.fieldTree});
}

class RequiredValidationError extends NgValidationError {
  RequiredValidationError({super.message, super.fieldTree}) : super('required');
}

class MinValidationError extends NgValidationError {
  MinValidationError(this.min, {super.message, super.fieldTree}) : super('min');
  final num min;
}

class MinDateValidationError extends NgValidationError {
  MinDateValidationError(this.minDate, {super.message, super.fieldTree}) : super('minDate');
  final DateTime minDate;
}

class MaxValidationError extends NgValidationError {
  MaxValidationError(this.max, {super.message, super.fieldTree}) : super('max');
  final num max;
}

class MaxDateValidationError extends NgValidationError {
  MaxDateValidationError(this.maxDate, {super.message, super.fieldTree}) : super('maxDate');
  final DateTime maxDate;
}

class MinLengthValidationError extends NgValidationError {
  MinLengthValidationError(this.minLength, {super.message, super.fieldTree}) : super('minLength');
  final int minLength;
}

class MaxLengthValidationError extends NgValidationError {
  MaxLengthValidationError(this.maxLength, {super.message, super.fieldTree}) : super('maxLength');
  final int maxLength;
}

class PatternValidationError extends NgValidationError {
  PatternValidationError(this.pattern, {super.message, super.fieldTree}) : super('pattern');
  final RegExp pattern;
}

class EmailValidationError extends NgValidationError {
  EmailValidationError({super.message, super.fieldTree}) : super('email');
}

/// A value typed into a native input could not be parsed.
class NativeInputParseError extends NgValidationError {
  NativeInputParseError({super.message, super.fieldTree}) : super('parse');
}

RequiredValidationError requiredError({String? message, FieldTree<Object?>? fieldTree}) =>
    RequiredValidationError(message: message, fieldTree: fieldTree);

MinValidationError minError(num min, {String? message, FieldTree<Object?>? fieldTree}) =>
    MinValidationError(min, message: message, fieldTree: fieldTree);

MinDateValidationError minDateError(DateTime minDate, {String? message, FieldTree<Object?>? fieldTree}) =>
    MinDateValidationError(minDate, message: message, fieldTree: fieldTree);

MaxValidationError maxError(num max, {String? message, FieldTree<Object?>? fieldTree}) =>
    MaxValidationError(max, message: message, fieldTree: fieldTree);

MaxDateValidationError maxDateError(DateTime maxDate, {String? message, FieldTree<Object?>? fieldTree}) =>
    MaxDateValidationError(maxDate, message: message, fieldTree: fieldTree);

MinLengthValidationError minLengthError(int minLength, {String? message, FieldTree<Object?>? fieldTree}) =>
    MinLengthValidationError(minLength, message: message, fieldTree: fieldTree);

MaxLengthValidationError maxLengthError(int maxLength, {String? message, FieldTree<Object?>? fieldTree}) =>
    MaxLengthValidationError(maxLength, message: message, fieldTree: fieldTree);

PatternValidationError patternError(RegExp pattern, {String? message, FieldTree<Object?>? fieldTree}) =>
    PatternValidationError(pattern, message: message, fieldTree: fieldTree);

EmailValidationError emailError({String? message, FieldTree<Object?>? fieldTree}) =>
    EmailValidationError(message: message, fieldTree: fieldTree);
