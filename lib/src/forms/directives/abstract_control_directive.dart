// Port of angular/packages/forms/src/directives/abstract_control_directive.ts.
import '../model/model.dart';
import '../validators.dart' show composeAsyncValidators, composeValidators;
import 'validators.dart';

/// Sentinel for an omitted argument (JavaScript `undefined`).
const Object _undefined = Object();

/// Base class for control directives.
///
/// This class is only used internally in the `ReactiveFormsModule` and the
/// `FormsModule`.
abstract class AbstractControlDirective {
  /// A reference to the underlying control.
  AbstractControl<Object?>? get control;

  /// Reports the value of the control if it is present, otherwise null.
  Object? get value => control?.value;

  /// Reports whether the control is valid. A control is considered valid if
  /// no validation errors exist with the current value. If the control is
  /// not present, null is returned.
  bool? get valid => control?.valid;

  /// Reports whether the control is invalid, meaning that an error exists
  /// in the input value. If the control is not present, null is returned.
  bool? get invalid => control?.invalid;

  /// Reports whether a control is pending, meaning that async validation is
  /// occurring and errors are not yet available for the input value. If the
  /// control is not present, null is returned.
  bool? get pending => control?.pending;

  /// Reports whether the control is disabled, meaning that the control is
  /// disabled in the UI and is exempt from validation checks and excluded
  /// from aggregate values of ancestor controls. If the control is not
  /// present, null is returned.
  bool? get disabled => control?.disabled;

  /// Reports whether the control is enabled, meaning that the control is
  /// included in ancestor calculations of validity or value. If the control
  /// is not present, null is returned.
  bool? get enabled => control?.enabled;

  /// Reports the control's validation errors. If the control is not
  /// present, null is returned.
  ValidationErrors? get errors => control?.errors;

  /// Reports whether the control is pristine, meaning that the user has not
  /// yet changed the value in the UI. If the control is not present, null is
  /// returned.
  bool? get pristine => control?.pristine;

  /// Reports whether the control is dirty, meaning that the user has changed
  /// the value in the UI. If the control is not present, null is returned.
  bool? get dirty => control?.dirty;

  /// Reports whether the control is touched, meaning that the user has
  /// triggered a `blur` event on it. If the control is not present, null is
  /// returned.
  bool? get touched => control?.touched;

  /// Reports the validation status of the control. Possible values include:
  /// 'VALID', 'INVALID', 'DISABLED', and 'PENDING'. If the control is not
  /// present, null is returned.
  FormControlStatus? get status => control?.status;

  /// Reports whether the control is untouched, meaning that the user has not
  /// yet triggered a `blur` event on it. If the control is not present, null
  /// is returned.
  bool? get untouched => control?.untouched;

  /// Returns a multicasting stream that emits a validation status whenever
  /// it is calculated for the control. If the control is not present, null
  /// is returned.
  Stream<FormControlStatus>? get statusChanges => control?.statusChanges;

  /// Returns a multicasting stream of value changes for the control. If the
  /// control is not present, null is returned.
  Stream<Object?>? get valueChanges => control?.valueChanges;

  /// Returns an array that represents the path from the top-level form to
  /// this control. Each index is the string name of the control on that
  /// level.
  List<String>? get path => null;

  /// Contains the result of merging synchronous validators into a single
  /// validator function (combined using `Validators.compose`).
  ValidatorFn? _composedValidatorFn;

  /// Contains the result of merging asynchronous validators into a single
  /// validator function (combined using `Validators.composeAsync`).
  AsyncValidatorFn? _composedAsyncValidatorFn;

  /// Set of synchronous validators as they were provided while calling
  /// `setValidators` function (Angular's `_rawValidators`).
  List<Object?> rawValidators = <Object?>[];

  /// Set of asynchronous validators as they were provided while calling
  /// `setAsyncValidators` function (Angular's `_rawAsyncValidators`).
  List<Object?> rawAsyncValidators = <Object?>[];

  /// Sets synchronous validators for this directive (Angular's
  /// `_setValidators`; [Validator]s and/or [ValidatorFn]s).
  void setValidators(List<Object?>? validators) {
    rawValidators = validators ?? <Object?>[];
    _composedValidatorFn = composeValidators(rawValidators);
  }

  /// Sets asynchronous validators for this directive (Angular's
  /// `_setAsyncValidators`).
  void setAsyncValidators(List<Object?>? validators) {
    rawAsyncValidators = validators ?? <Object?>[];
    _composedAsyncValidatorFn = composeAsyncValidators(rawAsyncValidators);
  }

  /// Synchronous validator function composed of all the synchronous
  /// validators registered with this directive.
  ValidatorFn? get validator => _composedValidatorFn;

  /// Asynchronous validator function composed of all the asynchronous
  /// validators registered with this directive.
  AsyncValidatorFn? get asyncValidator => _composedAsyncValidatorFn;

  /// The set of callbacks to be invoked when directive instance is being
  /// destroyed.
  List<void Function()> _onDestroyCallbacks = <void Function()>[];

  /// Internal function to register callbacks that should be invoked when
  /// directive instance is being destroyed (Angular's `_registerOnDestroy`).
  void registerOnDestroy(void Function() fn) {
    _onDestroyCallbacks.add(fn);
  }

  /// Internal function to invoke all registered "on destroy" callbacks
  /// (Angular's `_invokeOnDestroyCallbacks`).
  void invokeOnDestroyCallbacks() {
    final callbacks = _onDestroyCallbacks;
    _onDestroyCallbacks = <void Function()>[];
    for (final fn in callbacks) {
      fn();
    }
  }

  /// Resets the control with the provided value if the control is present
  /// (omitting [value] resets to the control's default value).
  void reset([Object? value = _undefined]) {
    final c = control;
    if (c == null) return;
    if (identical(value, _undefined)) {
      c.reset();
    } else {
      c.reset(value: value);
    }
  }

  /// Reports whether the control with the given path has the error
  /// specified.
  bool hasError(String errorCode, [Object? path]) => control?.hasError(errorCode, path) ?? false;

  /// Reports error data for the control with the given path.
  Object? getError(String errorCode, [Object? path]) => control?.getError(errorCode, path);
}
