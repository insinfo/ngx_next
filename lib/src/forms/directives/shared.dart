// Port of angular/packages/forms/src/directives/shared.ts.
import '../../common/util/console.dart' show consoleWarn;
import '../../common/util/js.dart' show jsObjectIs;
import '../../core/di/injector.dart';
import '../../core/metadata.dart' show SimpleChange;
import '../../core/signals/signals.dart';
import '../../core/view/view.dart' show ngDevModeEnabled;
import '../errors.dart';
import '../model/model.dart';
import '../validators.dart' show getControlAsyncValidators, getControlValidators, mergeValidators;
import 'abstract_control_directive.dart';
import 'checkbox_value_accessor.dart';
import 'control_container.dart';
import 'control_value_accessor.dart';
import 'default_value_accessor.dart';
import 'ng_control.dart';
import 'number_value_accessor.dart';
import 'radio_control_value_accessor.dart';
import 'range_value_accessor.dart';
import 'select_control_value_accessor.dart';
import 'select_multiple_control_value_accessor.dart';
import 'validators.dart';

/// A parse error reported by a custom control through
/// [FormControlIntegration.setParseErrors] (Angular's structural
/// `{readonly kind: string}`; signal forms' `ValidationError` implements it).
abstract interface class FormParseError {
  /// The error key (e.g. `parse`).
  String get kind;
}

/// Integration of a custom control (e.g. one using signal forms'
/// `transformedValue`) with the control directive on the same element
/// (`ngModel`, `formControl`, `formControlName` or `[formField]`), which
/// provides it under [FORM_CONTROL_INTEGRATION] (Angular's
/// `ɵFormControlIntegration`).
abstract class FormControlIntegration {
  /// Sets the source of the control's parse errors.
  void setParseErrors(covariant Signal<List<FormParseError>>? source);

  /// Sets a callback invoked with the new value when the form control is
  /// reset (optional in Angular).
  set onReset(void Function(Object? value)? callback);
}

/// Token under which control directives expose a [FormControlIntegration]
/// to the custom control on the same element (Angular's
/// `ɵFORM_CONTROL_INTEGRATION`).
// ignore: constant_identifier_names
const InjectionToken<FormControlIntegration> FORM_CONTROL_INTEGRATION =
    InjectionToken<FormControlIntegration>('FORM_CONTROL_INTEGRATION');

/// The type for [CALL_SET_DISABLED_STATE]. If `always`, then
/// ControlValueAccessor will always call `setDisabledState` when attached,
/// which is the most correct behavior. Otherwise, it will only be called
/// when disabled, which is the legacy behavior for compatibility.
enum SetDisabledStateOption {
  whenDisabledForLegacyCode('whenDisabledForLegacyCode'),
  always('always');

  const SetDisabledStateOption(this.value);

  /// The Angular string value.
  final String value;

  @override
  String toString() => value;
}

/// The default [SetDisabledStateOption] (`always`).
const SetDisabledStateOption setDisabledStateDefault = SetDisabledStateOption.always;

SetDisabledStateOption _callSetDisabledStateFactory() => setDisabledStateDefault;

/// Token to provide to turn off the ControlValueAccessor contract fix,
/// which makes `setDisabledState` always run when attached (provided in root
/// with the default [setDisabledStateDefault]).
// ignore: constant_identifier_names
const InjectionToken<SetDisabledStateOption> CALL_SET_DISABLED_STATE =
    InjectionToken<SetDisabledStateOption>('CallSetDisabledState', factory: _callSetDisabledStateFactory);

/// Returns the path of a control named [name] inside [parent].
///
/// A null [name] becomes `'null'` (the key JavaScript looks up for it).
List<String> controlPath(String? name, ControlContainer parent) => <String>[...parent.path!, name ?? 'null'];

/// Links a [FormControl] and a control directive (its value accessor,
/// validators and change pipelines).
void setUpControlValueAccessor(FormControl<Object?>? control, NgControl dir,
    [SetDisabledStateOption callSetDisabledState = setDisabledStateDefault]) {
  if (ngDevModeEnabled) {
    if (control == null) _throwError(dir, 'Cannot find control with');
    if (dir.valueAccessor == null) _throwMissingValueAccessorError(dir);
  }
  control!;

  setUpValidators(control, dir);

  dir.valueAccessor!.writeValue(control.value);

  // The legacy behavior only calls the CVA's `setDisabledState` if the
  // control is disabled. If the `callSetDisabledState` option is set to
  // `always`, then this bug is fixed and the method is always called.
  if (control.disabled || callSetDisabledState == SetDisabledStateOption.always) {
    dir.valueAccessor!.setDisabledState(control.disabled);
  }

  _setUpViewChangePipeline(control, dir);
  _setUpModelChangePipeline(control, dir);

  _setUpBlurPipeline(control, dir);

  setUpDisabledChangeHandler(control, dir);
}

/// Reverts configuration performed by [setUpControlValueAccessor].
///
/// [validateControlPresenceOnChange] decides whether a view change after
/// the cleanup throws (dev mode) because no control is attached any more.
void cleanUpControl(FormControl<Object?>? control, NgControl dir, [bool validateControlPresenceOnChange = true]) {
  void noop() {
    if (validateControlPresenceOnChange && ngDevModeEnabled) {
      _noControlError(dir);
    }
  }

  // The `valueAccessor` field is typically defined on FormControl and
  // FormControlName directive instances and there is a logic in
  // `selectValueAccessor` function that throws if it's not the case. We
  // still check the presence of `valueAccessor` before invoking its methods
  // to make sure that cleanup works correctly if app code or tests are setup
  // to ignore the error thrown from `selectValueAccessor`.
  dir.valueAccessor?.registerOnChange((_) => noop());
  dir.valueAccessor?.registerOnTouched(noop);

  cleanUpValidators(control, dir);

  if (control != null) {
    dir.invokeOnDestroyCallbacks();
    control.registerOnCollectionChange(() {});
  }
}

void _registerOnValidatorChange(List<Object?> validators, void Function() onChange) {
  for (final validator in validators) {
    if (validator is Validator) {
      validator.registerOnValidatorChange(onChange);
    } else if (validator is AsyncValidator) {
      validator.registerOnValidatorChange(onChange);
    }
  }
}

/// Sets up the disabled change handler function, which will forward
/// disabled change to the accessor's `setDisabledState`.
void setUpDisabledChangeHandler(FormControl<Object?> control, NgControl dir) {
  // `setDisabledState` is optional in Angular; Dart accessors always have
  // it (a no-op by default), so the handler is always registered.
  void onDisabledChange(bool isDisabled) {
    dir.valueAccessor!.setDisabledState(isDisabled);
  }

  control.registerOnDisabledChange(onDisabledChange);

  // Register a callback function to cleanup disabled change handler from a
  // control instance when a directive is destroyed.
  dir.registerOnDestroy(() {
    control.unregisterOnDisabledChange(onDisabledChange);
  });
}

/// Sets up sync and async directive validators on the provided form
/// control. This function merges validators from the directive into the
/// validators of the control.
void setUpValidators(AbstractControl<Object?> control, AbstractControlDirective dir) {
  final validators = getControlValidators(control);
  final dirValidator = dir.validator;
  if (dirValidator != null) {
    control.setValidators(mergeValidators(validators, dirValidator));
  } else if (validators is ValidatorFn) {
    // If sync validators are represented by a single validator function, we
    // force the `Validators.compose` call to happen by executing the
    // `setValidators` function with an array that contains that function.
    // We need this to avoid possible discrepancies in validators behavior,
    // so sync validators are always processed by the `Validators.compose`.
    control.setValidators(<Object?>[validators]);
  }

  final asyncValidators = getControlAsyncValidators(control);
  final dirAsyncValidator = dir.asyncValidator;
  if (dirAsyncValidator != null) {
    control.setAsyncValidators(mergeValidators(asyncValidators, dirAsyncValidator));
  } else if (asyncValidators is Function) {
    control.setAsyncValidators(<Object?>[asyncValidators]);
  }

  // Re-run validation when validator binding changes, e.g. minlength=3 ->
  // minlength=4.
  void onValidatorChange() => control.updateValueAndValidity();
  _registerOnValidatorChange(dir.rawValidators, onValidatorChange);
  _registerOnValidatorChange(dir.rawAsyncValidators, onValidatorChange);
}

/// Cleans up sync and async directive validators on provided form control.
/// This function reverts the setup performed by the [setUpValidators]
/// function, i.e. removes directive-specific validators from a given
/// control instance. Returns whether the control was updated.
bool cleanUpValidators(AbstractControl<Object?>? control, AbstractControlDirective dir) {
  var isControlUpdated = false;
  if (control != null) {
    final dirValidator = dir.validator;
    if (dirValidator != null) {
      final validators = getControlValidators(control);
      if (validators is List && validators.isNotEmpty) {
        // Filter out directive validator function.
        final updatedValidators = <Object?>[
          for (final validator in validators)
            if (!identical(validator, dirValidator)) validator,
        ];
        if (updatedValidators.length != validators.length) {
          isControlUpdated = true;
          control.setValidators(updatedValidators);
        }
      }
    }

    final dirAsyncValidator = dir.asyncValidator;
    if (dirAsyncValidator != null) {
      final asyncValidators = getControlAsyncValidators(control);
      if (asyncValidators is List && asyncValidators.isNotEmpty) {
        // Filter out directive async validator function.
        final updatedAsyncValidators = <Object?>[
          for (final asyncValidator in asyncValidators)
            if (!identical(asyncValidator, dirAsyncValidator)) asyncValidator,
        ];
        if (updatedAsyncValidators.length != asyncValidators.length) {
          isControlUpdated = true;
          control.setAsyncValidators(updatedAsyncValidators);
        }
      }
    }
  }

  // Clear onValidatorChange callbacks by providing a noop function.
  void noop() {}
  _registerOnValidatorChange(dir.rawValidators, noop);
  _registerOnValidatorChange(dir.rawAsyncValidators, noop);

  return isControlUpdated;
}

void _setUpViewChangePipeline(FormControl<Object?> control, NgControl dir) {
  dir.valueAccessor!.registerOnChange((newValue) {
    control.pendingValue = newValue;
    control.pendingChange = true;
    control.pendingDirty = true;

    if (control.updateOn == FormHooks.change) _updateControl(control, dir);
  });
}

void _setUpBlurPipeline(FormControl<Object?> control, NgControl dir) {
  dir.valueAccessor!.registerOnTouched(() {
    control.pendingTouched = true;

    if (control.updateOn == FormHooks.blur && control.pendingChange) _updateControl(control, dir);
    if (control.updateOn != FormHooks.submit) control.markAsTouched();
  });
}

void _updateControl(FormControl<Object?> control, NgControl dir) {
  if (control.pendingDirty) control.markAsDirty();
  control.setValue(control.pendingValue, emitModelToViewChange: false);
  dir.viewToModelUpdate(control.pendingValue);
  control.pendingChange = false;
}

void _setUpModelChangePipeline(FormControl<Object?> control, NgControl dir) {
  void onChange(Object? newValue, bool emitModelEvent) {
    // control -> view
    dir.valueAccessor!.writeValue(newValue);

    // control -> ngModel
    if (emitModelEvent) dir.viewToModelUpdate(newValue);
  }

  control.registerOnChange(onChange);

  // Register a callback function to cleanup onChange handler from a
  // control instance when a directive is destroyed.
  dir.registerOnDestroy(() {
    control.unregisterOnChange(onChange);
  });
}

/// Links a FormGroup or FormArray instance and corresponding Form directive
/// by running validators setup ([dir] is an `AbstractFormGroupDirective` or
/// a `FormArrayName`).
void setUpFormContainer(AbstractControl<Object?>? control, ControlContainer dir) {
  if (control == null && ngDevModeEnabled) _throwError(dir, 'Cannot find control with');
  setUpValidators(control!, dir);
}

/// Reverts the setup performed by the [setUpFormContainer] function.
bool cleanUpFormContainer(AbstractControl<Object?> control, ControlContainer dir) =>
    cleanUpValidators(control, dir);

Never _noControlError(NgControl dir) =>
    _throwError(dir, 'There is no FormControl instance attached to form control element with');

Never _throwError(AbstractControlDirective dir, String message) {
  final messageEnd = _describeControlLocation(dir);
  throw StateError('$message $messageEnd');
}

String _describeControlLocation(AbstractControlDirective dir) {
  final path = dir.path;
  if (path != null && path.length > 1) return "path: '${path.join(' -> ')}'";
  if (path != null && path.isNotEmpty && path[0].isNotEmpty) return "name: '${path.join(',')}'";
  return 'unspecified name attribute';
}

Never _throwMissingValueAccessorError(AbstractControlDirective dir) {
  final loc = _describeControlLocation(dir);
  throw RuntimeError(FormsErrorCode.ngMissingValueAccessor, 'No value accessor for form control $loc.');
}

/// Whether the `model` input in [changes] differs from [viewModel].
bool isPropertyUpdated(Map<String, SimpleChange> changes, Object? viewModel) {
  final change = changes['model'];
  if (change == null) return false;

  if (change.isFirstChange()) return true;
  return !jsObjectIs(viewModel, change.currentValue);
}

/// The built-in accessors shipped with forms (direct subclasses of
/// [BuiltInControlValueAccessor]).
const Set<Type> _builtInAccessorTypes = <Type>{
  CheckboxControlValueAccessor,
  NumberValueAccessor,
  RangeValueAccessor,
  RadioControlValueAccessor,
  SelectControlValueAccessor,
  SelectMultipleControlValueAccessor,
};

/// Whether [valueAccessor] is an instance of a class that directly extends
/// [BuiltInControlValueAccessor].
///
/// Dart has no prototype introspection: an accessor is built-in when it is
/// one of the forms built-ins, or a [BuiltInControlValueAccessor] that does
/// not subclass one of them (an application subclass of a built-in accessor
/// is a custom accessor, as in Angular).
// TODO(forms): a grandchild of an application class that directly extends
// BuiltInControlValueAccessor is classified as built-in (Angular: custom);
// exact parity needs superclass introspection, which Dart lacks.
bool isBuiltInAccessor(ControlValueAccessor valueAccessor) {
  if (valueAccessor is! BuiltInControlValueAccessor) return false;
  if (_builtInAccessorTypes.contains(valueAccessor.runtimeType)) return true;
  return valueAccessor is! CheckboxControlValueAccessor &&
      valueAccessor is! NumberValueAccessor &&
      valueAccessor is! RangeValueAccessor &&
      valueAccessor is! RadioControlValueAccessor &&
      valueAccessor is! SelectControlValueAccessor &&
      valueAccessor is! SelectMultipleControlValueAccessor;
}

/// Commits the pending (`updateOn: 'submit'`) values of [form] and of the
/// controls of [directives].
void syncPendingControls(AbstractControl<Object?> form, Iterable<NgControl> directives) {
  form.syncPendingControls();
  for (final dir in directives) {
    final control = dir.control as FormControl<Object?>;
    if (control.updateOn == FormHooks.submit && control.pendingChange) {
      dir.viewToModelUpdate(control.pendingValue);
      control.pendingChange = false;
    }
  }
}

/// Selects the value accessor of [dir] among [valueAccessors] (the
/// `NG_VALUE_ACCESSOR` multi-provider value): a custom accessor wins over a
/// built-in one, which wins over the [DefaultValueAccessor].
ControlValueAccessor? selectValueAccessor(NgControl dir, Object? valueAccessors) {
  if (valueAccessors == null) return null;

  if (valueAccessors is! List) {
    if (ngDevModeEnabled) {
      throw RuntimeError(
          FormsErrorCode.ngValueAccessorNotProvided,
          'Value accessor was not provided as an array for form control with ${_describeControlLocation(dir)}. '
          'Check that the `NG_VALUE_ACCESSOR` token is configured as a `multi: true` provider.');
    }
    throw ArgumentError.value(valueAccessors, 'valueAccessors', 'Expected a List');
  }

  ControlValueAccessor? defaultAccessor;
  ControlValueAccessor? builtinAccessor;
  ControlValueAccessor? customAccessor;

  for (final v in valueAccessors.cast<ControlValueAccessor>()) {
    if (v.runtimeType == DefaultValueAccessor) {
      defaultAccessor = v;
    } else if (isBuiltInAccessor(v)) {
      if (builtinAccessor != null && ngDevModeEnabled) {
        _throwError(dir, 'More than one built-in value accessor matches form control with');
      }
      builtinAccessor = v;
    } else {
      if (customAccessor != null && ngDevModeEnabled) {
        _throwError(dir, 'More than one custom value accessor matches form control with');
      }
      customAccessor = v;
    }
  }

  if (customAccessor != null) return customAccessor;
  if (builtinAccessor != null) return builtinAccessor;
  if (defaultAccessor != null) return defaultAccessor;

  if (ngDevModeEnabled) {
    _throwError(dir, 'No valid value accessor for form control with');
  }
  return null;
}

/// Removes the first occurrence of [el] from [list].
void removeListItem<T>(List<T> list, T el) {
  final index = list.indexOf(el);
  if (index > -1) list.removeAt(index);
}

/// Mutable "warning sent" flag (Angular keeps these as static and instance
/// fields of the directives: `_ngModelWarningSentOnce`,
/// `_ngModelWarningSent`).
class NgModelWarningFlag {
  bool sent = false;
}

/// Warns that `ngModel` is used together with a reactive form directive,
/// according to [warningConfig] (`'once'` (default), `'always'` or
/// `'never'`). Angular's `_ngModelWarning`.
// TODO(kara): remove after deprecation period
void emitNgModelWarning(
    String name, NgModelWarningFlag type, NgModelWarningFlag instance, String? warningConfig) {
  if (warningConfig == 'never') return;

  if (((warningConfig == null || warningConfig == 'once') && !type.sent) ||
      (warningConfig == 'always' && !instance.sent)) {
    consoleWarn(ngModelWarning(name));
    type.sent = true;
    instance.sent = true;
  }
}
