// Port of angular/packages/forms/signals/src/controls/interop_ng_control.ts.
//
// Angular's `InteropNgControl` is a plain object provided as `NgControl`
// (types are erased) whose `control` is itself. In Dart, it must be an
// [NgControl] to be injected as one, and its [control] an
// [AbstractControl]: [InteropAbstractControl] is a facade over the field
// state, supporting the same subset of the control API.
//
// TODO(forms): as in Angular, consider also supporting (if possible):
// hasError, getError, reset, name, path and markAs[Touched,Dirty,etc.].
import '../../../core/signals/signals.dart';
import '../../directives/ng_control.dart';
import '../../directives/validators.dart' show ValidationErrors, ValidatorFn;
import '../../model/model.dart';
import '../../validators.dart' show Validators;
import '../api/types.dart';
import '../compat/validation_errors.dart';
import '../errors.dart';

/// A fake [NgControl] provided by `[formField]`, implementing a subset of
/// the features of the reactive forms `NgControl`, to improve
/// interoperability with controls (e.g. ControlValueAccessors) that inject
/// it.
class InteropNgControl extends NgControl {
  InteropNgControl(this.field);

  /// The state of the bound field.
  final ReadonlyFieldState<Object?> Function() field;

  @override
  late final InteropAbstractControl control = InteropAbstractControl(this);

  /// The control value: CVA controls are not aware of user debouncing and
  /// expect `NgControl.value` to reflect their latest writes.
  @override
  Object? get value => field().controlValue();

  @override
  bool get valid => field().valid();

  @override
  bool get invalid => field().invalid();

  @override
  bool get pending => field().pending();

  @override
  bool get disabled => field().disabled();

  @override
  bool get enabled => !field().disabled();

  @override
  ValidationErrors? get errors => signalErrorsToValidationErrors(field().errors());

  @override
  bool get pristine => !field().dirty();

  @override
  bool get dirty => field().dirty();

  @override
  bool get touched => field().touched();

  @override
  bool get untouched => !field().touched();

  @override
  FormControlStatus get status {
    if (field().disabled()) return FormControlStatus.disabled;
    if (field().valid()) return FormControlStatus.valid;
    if (field().invalid()) return FormControlStatus.invalid;
    if (field().pending()) return FormControlStatus.pending;
    throw SignalFormsError(SignalFormsErrorCode.unknownStatus, 'Unknown form control status');
  }

  /// Whether [validator] applies. Only `Validators.required` is recognized
  /// (a common way to show a required indicator), from the field's
  /// `required` state.
  bool hasValidator(ValidatorFn validator) {
    if (validator == Validators.required) {
      return field().required();
    }
    return false;
  }

  /// A no-op: the value and validity of signal forms are always up to date
  /// (offered so that reactive forms code calling it does not fail).
  void updateValueAndValidity() {}

  /// Not part of Angular's `InteropNgControl` (the view never writes through
  /// it: `[formField]` writes the field directly).
  @override
  void viewToModelUpdate(Object? newValue) {}
}

/// The [AbstractControl] facade of an [InteropNgControl] (Angular's
/// `control`, which is the `InteropNgControl` itself).
///
/// It reflects the field state; the rest of the control API is inert, and
/// writes are not supported (in Angular, they are not functions of the
/// object).
class InteropAbstractControl extends AbstractControl<Object?> {
  InteropAbstractControl(this._ngControl) : super(null, null);

  final InteropNgControl _ngControl;

  @override
  Object? get value => _ngControl.value;

  @override
  bool get valid => _ngControl.valid;

  @override
  bool get invalid => _ngControl.invalid;

  @override
  bool get pending => _ngControl.pending;

  @override
  bool get disabled => _ngControl.disabled;

  @override
  bool get enabled => _ngControl.enabled;

  @override
  ValidationErrors? get errors => _ngControl.errors;

  @override
  bool get pristine => _ngControl.pristine;

  @override
  bool get dirty => _ngControl.dirty;

  @override
  bool get touched => _ngControl.touched;

  @override
  bool get untouched => _ngControl.untouched;

  @override
  FormControlStatus get status => _ngControl.status;

  @override
  late final Signal<FormControlStatus> statusSignal = computed<FormControlStatus>(() => status);

  @override
  late final Signal<ValidationErrors?> errorsSignal = computed<ValidationErrors?>(() => errors);

  @override
  late final Signal<bool> pristineSignal = computed<bool>(() => pristine);

  @override
  late final Signal<bool> touchedSignal = computed<bool>(() => touched);

  @override
  late final Signal<bool> hasRequiredSignal = computed<bool>(() => _ngControl.field().required());

  @override
  bool hasValidator(ValidatorFn validator) => _ngControl.hasValidator(validator);

  @override
  void updateValueAndValidity({bool onlySelf = false, bool emitEvent = true, AbstractControl<Object?>? sourceControl}) =>
      _ngControl.updateValueAndValidity();

  @override
  void setValue(Object? value, {bool onlySelf = false, bool emitEvent = true}) => throw _unsupported('setValue');

  @override
  void patchValue(Object? value, {bool onlySelf = false, bool emitEvent = true}) => throw _unsupported('patchValue');

  @override
  void reset({Object? value, bool onlySelf = false, bool emitEvent = true, bool overwriteDefaultValue = false}) =>
      throw _unsupported('reset');

  @override
  void updateValue() {}

  @override
  void forEachChild(void Function(AbstractControl<Object?> control, Object key) cb) {}

  @override
  bool anyControls(bool Function(AbstractControl<Object?> control) condition) => false;

  @override
  bool allControlsDisabled() => disabled;

  @override
  bool syncPendingControls() => false;

  static SignalFormsError _unsupported(String method) => SignalFormsError(SignalFormsErrorCode.unsupportedFeature,
      "'$method' is not supported on the NgControl of a [formField]: write the field state instead.");
}
