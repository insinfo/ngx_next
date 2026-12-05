// Port of angular/packages/forms/signals/src/api/control.ts.
//
// TypeScript checks the optional inputs of a custom control structurally.
// In Dart a custom control mixes in [FormUiControl] (and implements
// [FormValueControl]/[FormCheckboxControl]) and overrides the getters of the
// inputs it declares; `[formField]` binds the field state to every non-null
// one. Each getter must return the control's `input()` signal for that name.
import '../../../core/authoring.dart';
import 'rules/validation/validation_errors.dart';
import 'types.dart';

/// Optional inputs and hooks of a custom form control.
mixin FormUiControl<TValue> {
  InputSignalWithTransform<List<ValidationError>, Object?>? get errors => null;
  InputSignalWithTransform<bool, Object?>? get disabled => null;
  InputSignalWithTransform<List<DisabledReason>, Object?>? get disabledReasons => null;
  InputSignalWithTransform<bool, Object?>? get readonly => null;
  InputSignalWithTransform<bool, Object?>? get hidden => null;
  InputSignalWithTransform<bool, Object?>? get invalid => null;
  InputSignalWithTransform<bool, Object?>? get pending => null;
  InputSignalWithTransform<bool, Object?>? get touched => null;
  InputSignalWithTransform<bool, Object?>? get dirty => null;
  InputSignalWithTransform<String, Object?>? get name => null;
  InputSignalWithTransform<bool, Object?>? get required => null;
  InputSignalWithTransform<Object?, Object?>? get min => null;
  InputSignalWithTransform<int?, Object?>? get minLength => null;
  InputSignalWithTransform<Object?, Object?>? get max => null;
  InputSignalWithTransform<int?, Object?>? get maxLength => null;
  InputSignalWithTransform<List<RegExp>, Object?>? get pattern => null;

  /// Emits when the control was touched (blurred).
  OutputRef<void>? get touch => null;

  /// Focuses the control (used by `focusBoundControl`); null if unsupported.
  void Function([FieldFocusOptions? options])? get focus => null;

  /// Resets control-internal state (used by `FieldState.reset`).
  void Function()? get reset => null;
}

/// A custom control editing a value through a `value` model.
abstract interface class FormValueControl<TValue> {
  ModelSignal<TValue> get value;
}

/// A custom control editing a boolean through a `checked` model.
abstract interface class FormCheckboxControl {
  ModelSignal<bool> get checked;
}
