// Port of angular/packages/forms/signals/compat/src/compat_validation_state.ts.
import '../../../core/signals/signals.dart';
import '../../model/model.dart' show FormControlStatus;
import '../api/rules/validation/validation_errors.dart';
import '../field/validation.dart';
import 'compat_field_node.dart';
import 'compat_structure.dart';
import 'validation_errors.dart';

// Readonly signals containing an empty list, used for optimization.
final Signal<List<ValidationError>> _emptyErrors = computed<List<ValidationError>>(() => const []);
final Signal<List<Object>> _emptyObjects = computed<List<Object>>(() => const []);

/// Compat version of a validation state: wraps a classic control and proxies
/// its validation state.
class CompatValidationState implements ValidationState {
  CompatValidationState(this._node, CompatFieldNodeOptions options) {
    syncValid = getControlStatusSignal<bool>(options, (c) => c.status == FormControlStatus.valid);
    errors = getControlStatusSignal<List<ValidationError>>(options, extractNestedReactiveErrors);
    pending = getControlStatusSignal<bool>(options, (c) => c.pending);
    valid = getControlStatusSignal<bool>(options, (c) => c.valid);
    invalid = getControlStatusSignal<bool>(options, (c) => c.invalid);
  }

  final CompatFieldNode _node;

  @override
  late final Signal<bool> syncValid;

  /// All validation errors for this field ([CompatValidationError]s).
  @override
  late final Signal<List<ValidationError>> errors;

  @override
  late final Signal<bool> pending;

  @override
  late final Signal<bool> invalid;

  @override
  late final Signal<bool> valid;

  @override
  final Signal<List<ValidationError>> parseErrors = _emptyErrors;

  @override
  Signal<List<Object>> get asyncErrors => _emptyObjects;

  @override
  Signal<List<ValidationError>> get errorSummary => _emptyErrors;

  // Those are irrelevant for compat mode, as it has no children.
  @override
  Signal<List<ValidationError>> get rawSyncTreeErrors => _emptyErrors;

  @override
  Signal<List<ValidationError>> get syncErrors => _emptyErrors;

  @override
  Signal<List<Object>> get rawAsyncErrors => _emptyObjects;

  // Compat fields can't have validation rules applied to them; however,
  // other features depend on this property, such as `markAsTouched()`.
  @override
  late final Signal<bool> shouldSkipValidation =
      computed<bool>(() => _node.hidden() || _node.disabled() || _node.readonly());

  /// Status based on whether the field is valid/invalid/pending.
  @override
  late final Signal<ValidationStatus> status = computed<ValidationStatus>(() => calculateValidationSelfStatus(this));
}
