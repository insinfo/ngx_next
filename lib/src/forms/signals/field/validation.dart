// Port of angular/packages/forms/signals/src/field/validation.ts.
import '../../../core/signals/signals.dart';
import '../api/rules/validation/validation_errors.dart';
import '../api/types.dart';
import '../directive/control_dom_vm.dart' if (dart.library.js_interop) '../directive/control_dom_web.dart'
    show hasDom, isAfterInDom;
import '../schema/logic.dart';
import '../util/array.dart';
import 'node.dart';
import 'util.dart';

/// Validation status of a field.
enum ValidationStatus { valid, invalid, unknown }

ValidationStatus calculateValidationSelfStatus(ValidationState state) {
  if (state.errors().isNotEmpty) return ValidationStatus.invalid;
  if (state.pending()) return ValidationStatus.unknown;
  return ValidationStatus.valid;
}

/// Validation state of a field.
abstract class ValidationState {
  Signal<List<ValidationError>> get rawSyncTreeErrors;
  Signal<List<ValidationError>> get syncErrors;
  Signal<bool> get syncValid;

  /// [ValidationError]s or [pendingValidation].
  Signal<List<Object>> get rawAsyncErrors;
  Signal<List<Object>> get asyncErrors;
  Signal<List<ValidationError>> get errors;
  Signal<List<ValidationError>> get parseErrors;
  Signal<List<ValidationError>> get errorSummary;
  Signal<bool> get pending;
  Signal<ValidationStatus> get status;
  Signal<bool> get valid;
  Signal<bool> get invalid;
  Signal<bool> get shouldSkipValidation;
}

class FieldValidationState implements ValidationState {
  FieldValidationState(this.node) {
    rawSyncTreeErrors = computed<List<ValidationError>>(() {
      if (shouldSkipValidation()) return const [];
      return [
        ...node.logicNode.logic.syncTreeErrors.compute(node.context),
        ...?node.structure.parent?.validationState.rawSyncTreeErrors.call(),
      ];
    }, equal: shallowArrayEquals);
    syncErrors = computed<List<ValidationError>>(() {
      if (shouldSkipValidation()) return const [];
      return [
        ...node.logicNode.logic.syncErrors.compute(node.context),
        ...syncTreeErrors(),
        ...node.submitState.submissionErrors(),
      ];
    }, equal: shallowArrayEquals);
    syncValid = computed<bool>(() {
      if (shouldSkipValidation()) return true;
      return node.structure.reduceChildren<bool>(
          syncErrors().isEmpty, (child, value) => value && child.validationState.syncValid(), shortCircuitFalse);
    });
    syncTreeErrors = computed<List<ValidationError>>(
        () => [
              for (final err in rawSyncTreeErrors())
                if (identical(err.fieldTree, node.fieldTree)) err
            ],
        equal: shallowArrayEquals);
    rawAsyncErrors = computed<List<Object>>(() {
      if (shouldSkipValidation()) return const [];
      return [
        ...node.logicNode.logic.asyncErrors.compute(node.context),
        ...?node.structure.parent?.validationState.rawAsyncErrors.call(),
      ];
    }, equal: shallowArrayEquals);
    asyncErrors = computed<List<Object>>(() {
      if (shouldSkipValidation()) return const [];
      return [
        for (final err in rawAsyncErrors())
          if (identical(err, pendingValidation) || identical((err as ValidationError).fieldTree, node.fieldTree)) err
      ];
    }, equal: shallowArrayEquals);
    parseErrors = computed<List<ValidationError>>(
        () => [for (final field in node.formFieldBindings()) ...field.parseErrors()],
        equal: shallowArrayEquals);
    errors = computed<List<ValidationError>>(
        () => [
              ...parseErrors(),
              ...syncErrors(),
              for (final err in asyncErrors())
                if (!identical(err, pendingValidation)) err as ValidationError
            ],
        equal: shallowArrayEquals);
    errorSummary = computed<List<ValidationError>>(() {
      final errors = node.structure.reduceChildren<List<ValidationError>>(
          this.errors(), (child, result) => [...result, ...child.errorSummary()]);
      // Sorted by DOM order in the browser only.
      if (!hasDom || errors.length < 2) return errors;
      final sorted = errors.toList();
      untracked(() => _stableSort(sorted, _compareErrorPosition));
      return sorted;
    }, equal: shallowArrayEquals);
    pending = computed<bool>(() => node.structure.reduceChildren<bool>(
        asyncErrors().contains(pendingValidation), (child, value) => value || child.validationState.pending()));
    status = computed<ValidationStatus>(() {
      if (shouldSkipValidation()) return ValidationStatus.valid;
      final ownStatus = calculateValidationSelfStatus(this);
      return node.structure.reduceChildren<ValidationStatus>(ownStatus, (child, value) {
        if (value == ValidationStatus.invalid || child.validationState.status() == ValidationStatus.invalid) {
          return ValidationStatus.invalid;
        } else if (value == ValidationStatus.unknown || child.validationState.status() == ValidationStatus.unknown) {
          return ValidationStatus.unknown;
        }
        return ValidationStatus.valid;
      }, (v) => v == ValidationStatus.invalid);
    });
    valid = computed<bool>(() => status() == ValidationStatus.valid);
    invalid = computed<bool>(() => status() == ValidationStatus.invalid);
    shouldSkipValidation =
        computed<bool>(() => node.hidden() || node.disabled() || node.readonly() || node.structure.isOrphaned());
  }

  final FieldNode node;

  @override
  late final Signal<List<ValidationError>> rawSyncTreeErrors;
  @override
  late final Signal<List<ValidationError>> syncErrors;
  @override
  late final Signal<bool> syncValid;
  late final Signal<List<ValidationError>> syncTreeErrors;
  @override
  late final Signal<List<Object>> rawAsyncErrors;
  @override
  late final Signal<List<Object>> asyncErrors;
  @override
  late final Signal<List<ValidationError>> parseErrors;
  @override
  late final Signal<List<ValidationError>> errors;
  @override
  late final Signal<List<ValidationError>> errorSummary;
  @override
  late final Signal<bool> pending;
  @override
  late final Signal<ValidationStatus> status;
  @override
  late final Signal<bool> valid;
  @override
  late final Signal<bool> invalid;
  @override
  late final Signal<bool> shouldSkipValidation;
}

void _stableSort(List<ValidationError> list, int Function(ValidationError, ValidationError) compare) {
  // Insertion sort: stable (like Array.prototype.sort) and fast for the
  // short, mostly ordered lists of form errors.
  for (var i = 1; i < list.length; i++) {
    final item = list[i];
    var j = i - 1;
    while (j >= 0 && compare(list[j], item) > 0) {
      list[j + 1] = list[j];
      j--;
    }
    list[j + 1] = item;
  }
}

/// Normalizes a validation result to a list of errors.
List<ValidationError> normalizeValidationErrors(Object? errors) {
  if (errors == null) return const [];
  if (errors is ValidationError) return [errors];
  return [for (final e in errors as Iterable<Object?>) e as ValidationError];
}

/// Assigns [fieldTree] to the errors of [errors] that have none (Angular's
/// `addDefaultField`). Returns [errors].
Object? addDefaultField(Object? errors, FieldTree<Object?> fieldTree) {
  if (errors is Iterable) {
    for (final error in errors) {
      if (error != null) attachFieldTree(error as ValidationError, fieldTree);
    }
  } else if (errors != null) {
    attachFieldTree(errors as ValidationError, fieldTree);
  }
  return errors;
}

Object? _firstBoundElement(ValidationError error) {
  final formField = error.formField;
  if (formField != null) return formField.element;
  Object? first;
  for (final binding in (error.fieldTree as FieldNode).nodeState.formFieldBindings()) {
    final element = binding.element;
    if (first == null || isAfterInDom(first, element)) first = element;
  }
  return first;
}

/// Compares the position of two validation errors by the position of their
/// corresponding field binding directive in the DOM.
/// - For errors with multiple field bindings, the earliest one in the DOM
///   will be used for comparison.
/// - For errors that have no field bindings, they will be considered to come
///   after all other errors.
int _compareErrorPosition(ValidationError a, ValidationError b) {
  final aElement = _firstBoundElement(a);
  final bElement = _firstBoundElement(b);
  if (aElement == bElement) return 0;
  if (aElement == null || bElement == null) return aElement == null ? 1 : -1;
  return isAfterInDom(aElement, bElement) ? 1 : -1;
}
