// Port of angular/packages/forms/src/model/form_control.ts.
part of 'model.dart';

/// FormControlState is a boxed form value. It is an object with a `value`
/// key and a `disabled` key.
class FormControlState<T> {
  const FormControlState(this.value, {this.disabled = false});

  final T value;
  final bool disabled;

  @override
  bool operator ==(Object other) =>
      other is FormControlState && other.value == value && other.disabled == disabled;

  @override
  int get hashCode => Object.hash(value, disabled);

  @override
  String toString() => '{value: $value, disabled: $disabled}';
}

/// Interface for options provided to a [FormControl].
///
/// This interface extends all options from [AbstractControlOptions], plus
/// some options unique to [FormControl].
class FormControlOptions extends AbstractControlOptions {
  const FormControlOptions({
    super.validators,
    super.asyncValidators,
    super.updateOn,
    this.nonNullable = false,
    this.initialValueIsDefault = false,
  });

  /// Whether to use the initial value used to construct the [FormControl] as
  /// its default value as well. If this option is false or not provided, the
  /// default value of a FormControl is `null`. When a FormControl is reset
  /// without an explicit value, its value reverts to its default value.
  ///
  /// In Dart a control whose type parameter is non-nullable always behaves
  /// as if this option were true (it cannot be reset to null).
  final bool nonNullable;

  /// Deprecated alias of [nonNullable].
  final bool initialValueIsDefault;
}

/// Tracks the value and validation status of an individual form control.
///
/// This is one of the four fundamental building blocks of Angular forms,
/// along with [FormGroup], [FormArray] and [FormRecord]. It extends the
/// [AbstractControl] class that implements most of the base functionality
/// for accessing the value, validation status, user interactions and events.
///
/// ```dart
/// final name = FormControl<String?>('Nancy', Validators.required);
/// final age = FormControl(42, FormControlOptions(updateOn: FormHooks.blur));
/// final city = FormControl.state(FormControlState('SF', disabled: true));
/// ```
class FormControl<T> extends AbstractControl<T> {
  /// Creates a new [FormControl] instance with initial value [value].
  ///
  /// [validatorOrOpts] is a synchronous validator function, a `List` of
  /// such functions, or a [FormControlOptions] / [AbstractControlOptions]
  /// object. [asyncValidator] is a single async validator or a `List` of
  /// them (ignored, with a dev-mode warning, when [validatorOrOpts] is an
  /// options object).
  ///
  /// A [FormControlState] passed as [value] is unboxed (Angular's
  /// `{value, disabled}` form state); prefer [FormControl.state] so that `T`
  /// is inferred from the boxed value.
  FormControl(T value, [Object? validatorOrOpts, Object? asyncValidator])
      : this._(value, validatorOrOpts, asyncValidator);

  /// Creates a control from a boxed [FormControlState] (Angular's
  /// `new FormControl({value, disabled}, ...)`).
  FormControl.state(FormControlState<T> state, [Object? validatorOrOpts, Object? asyncValidator])
      : this._(state, validatorOrOpts, asyncValidator);

  /// Angular's exact constructor: [formState] is a `T` or a
  /// [FormControlState]`<T>`. `T` is not inferred from [formState] (give it
  /// explicitly or through the context type).
  FormControl.fromFormState(Object? formState, [Object? validatorOrOpts, Object? asyncValidator])
      : this._(formState, validatorOrOpts, asyncValidator);

  FormControl._(Object? formState, Object? validatorOrOpts, Object? asyncValidator)
      : super(pickValidators(validatorOrOpts), pickAsyncValidators(asyncValidator, validatorOrOpts)) {
    _applyFormState(formState);
    setUpdateStrategy(validatorOrOpts);
    updateValueAndValidity(
      onlySelf: true,
      // If `asyncValidator` is present, it will trigger control status change
      // from `PENDING` to `VALID` or `INVALID`. The status should be
      // broadcasted via the `statusChanges` stream, so we set `emitEvent` to
      // `true` to allow that during the control creation process.
      emitEvent: this.asyncValidator != null,
    );
    final opts = validatorOrOpts;
    final keepInitial = (opts is FormControlOptions && (opts.nonNullable || opts.initialValueIsDefault)) ||
        // A non-nullable `T` cannot be reset to null: it behaves as
        // Angular's `nonNullable: true`.
        null is! T;
    defaultValue = keepInitial ? _unbox(formState) : null as T;
  }

  /// The default value of this FormControl, used whenever the control is
  /// reset without an explicit value.
  late T defaultValue;

  /// Framework-internal: change callbacks registered by directives
  /// (Angular's `_onChange`).
  final List<void Function(Object? value, bool emitModelEvent)> _onChange =
      <void Function(Object? value, bool emitModelEvent)>[];

  /// Framework-internal: the value received from the view that was not yet
  /// applied to the model (`updateOn: 'blur' | 'submit'`), Angular's
  /// `_pendingValue`.
  late T pendingValue;

  /// Framework-internal: whether [pendingValue] holds a change not yet
  /// applied (Angular's `_pendingChange`).
  bool pendingChange = false;

  static Object? _unboxState(Object? formState) => formState is FormControlState ? formState.value : formState;

  T _unbox(Object? formState) {
    final v = _unboxState(formState);
    if (v is T) return v;
    if (formState is FormControlState && formState is T) {
      throw ArgumentError('FormControl<$T> received a FormControlState: use FormControl.state(...) or give the '
          'type argument explicitly (e.g. FormControl<String?>(...)).');
    }
    // Throws the Dart type error.
    return v as T;
  }

  /// Sets a new value for the form control.
  ///
  /// * [onlySelf]: when true, each change only affects this control, and not
  ///   its parent. Default is false.
  /// * [emitEvent]: when true or not supplied (the default), both the
  ///   `statusChanges` and `valueChanges` streams emit events with the
  ///   latest status and value when the control value is updated.
  /// * [emitModelToViewChange]: when true or not supplied (the default),
  ///   each change triggers an `onChange` event to update the view.
  /// * [emitViewToModelChange]: when true or not supplied (the default),
  ///   each change triggers an `ngModelChange` event to update the model.
  @override
  void setValue(T value,
      {bool onlySelf = false,
      bool emitEvent = true,
      bool emitModelToViewChange = true,
      bool emitViewToModelChange = true}) {
    final prev = setActiveConsumer(null);
    try {
      _value = pendingValue = value;
      final onChange = _onChange;
      if (onChange.isNotEmpty && emitModelToViewChange) {
        for (var i = 0; i < onChange.length; i++) {
          onChange[i](this.value, emitViewToModelChange);
        }
      }
      updateValueAndValidity(onlySelf: onlySelf, emitEvent: emitEvent);
    } finally {
      setActiveConsumer(prev);
    }
  }

  /// Patches the value of a control.
  ///
  /// This function is functionally the same as [setValue] at this level. It
  /// exists for symmetry with [FormGroup.patchValue] on `FormGroups` and
  /// `FormArrays`, where it does behave differently.
  @override
  void patchValue(T? value,
      {bool onlySelf = false,
      bool emitEvent = true,
      bool emitModelToViewChange = true,
      bool emitViewToModelChange = true}) {
    setValue(value as T,
        onlySelf: onlySelf,
        emitEvent: emitEvent,
        emitModelToViewChange: emitModelToViewChange,
        emitViewToModelChange: emitViewToModelChange);
  }

  /// Resets the form control, marking it `pristine` and `untouched`, and
  /// resetting the value. The new value will be the provided [value] (a
  /// value or a [FormControlState]) if given, else the [defaultValue].
  ///
  /// [overwriteDefaultValue]: whether the new value should also become the
  /// [defaultValue].
  @override
  void reset({
    Object? value = _undefined,
    bool onlySelf = false,
    bool emitEvent = true,
    bool overwriteDefaultValue = false,
  }) {
    _applyFormState(identical(value, _undefined) ? defaultValue : value);
    markAsPristine(onlySelf: onlySelf, emitEvent: emitEvent);
    markAsUntouched(onlySelf: onlySelf, emitEvent: emitEvent);
    setValue(this.value, onlySelf: onlySelf, emitEvent: emitEvent);
    if (overwriteDefaultValue) {
      defaultValue = this.value;
    }
    pendingChange = false;
    if (emitEvent) {
      _events.emit(FormResetEvent(this));
    }
  }

  /// For a simple FormControl, the raw value is equivalent to the value.
  @override
  T getRawValue() => value;

  @override
  void updateValue() {}

  @override
  bool anyControls(bool Function(AbstractControl<Object?> control) condition) => false;

  @override
  bool allControlsDisabled() => disabled;

  /// Register a listener for change events (framework-internal; used by
  /// forms directives).
  void registerOnChange(void Function(Object? value, bool emitModelEvent) fn) {
    _onChange.add(fn);
  }

  /// Internal function to unregister a change events listener.
  void unregisterOnChange(void Function(Object? value, bool emitModelEvent) fn) {
    _onChange.remove(fn);
  }

  /// Register a listener for disabled events.
  void registerOnDisabledChange(void Function(bool isDisabled) fn) {
    onDisabledChange.add(fn);
  }

  /// Internal function to unregister a disabled event listener.
  void unregisterOnDisabledChange(void Function(bool isDisabled) fn) {
    onDisabledChange.remove(fn);
  }

  @override
  void forEachChild(void Function(AbstractControl<Object?> control, Object key) cb) {}

  @override
  bool syncPendingControls() {
    if (updateOn == FormHooks.submit) {
      if (pendingDirty) markAsDirty();
      if (pendingTouched) markAsTouched();
      if (pendingChange) {
        setValue(pendingValue, onlySelf: true, emitModelToViewChange: false);
        return true;
      }
    }
    return false;
  }

  void _applyFormState(Object? formState) {
    if (formState is FormControlState) {
      _value = pendingValue = _unbox(formState);
      if (formState.disabled) {
        disable(onlySelf: true, emitEvent: false);
      } else {
        enable(onlySelf: true, emitEvent: false);
      }
    } else {
      _value = pendingValue = _unbox(formState);
    }
  }
}

/// UntypedFormControl is a non-strongly-typed version of [FormControl].
typedef UntypedFormControl = FormControl<dynamic>;

/// Asserts that the given control is an instance of [FormControl].
bool isFormControl(Object? control) => control is FormControl;
