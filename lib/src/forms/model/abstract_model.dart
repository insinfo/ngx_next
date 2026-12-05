// Port of angular/packages/forms/src/model/abstract_model.ts.
part of 'model.dart';

/// Validation status of a control (Angular's `FormControlStatus` string
/// union). [toString] returns Angular's string (`'VALID'`, ...).
enum FormControlStatus {
  /// Reports that a control is valid, meaning that no errors exist in the
  /// input value.
  valid('VALID'),

  /// Reports that a control is invalid, meaning that an error exists in the
  /// input value.
  invalid('INVALID'),

  /// Reports that a control is pending, meaning that async validation is
  /// occurring and errors are not yet available for the input value.
  pending('PENDING'),

  /// Reports that a control is disabled, meaning that the control is exempt
  /// from ancestor calculations of validity or value.
  disabled('DISABLED');

  const FormControlStatus(this.value);

  /// Angular's string value of the status.
  final String value;

  /// Parses Angular's string form (`'VALID'`, ...).
  static FormControlStatus parse(String value) => switch (value) {
        'VALID' => valid,
        'INVALID' => invalid,
        'PENDING' => pending,
        'DISABLED' => disabled,
        _ => throw ArgumentError.value(value, 'value', 'Not a FormControlStatus'),
      };

  @override
  String toString() => value;
}

/// Event a control may be updated on (Angular's `FormHooks`:
/// `'change' | 'blur' | 'submit'`).
enum FormHooks {
  change('change'),
  blur('blur'),
  submit('submit');

  const FormHooks(this.value);

  /// Angular's string value.
  final String value;

  /// Parses Angular's string form; null for null.
  static FormHooks? parse(Object? value) {
    if (value == null || value is FormHooks) return value as FormHooks?;
    return switch (value) {
      'change' => change,
      'blur' => blur,
      'submit' => submit,
      _ => throw ArgumentError.value(value, 'updateOn', "Expected 'change', 'blur' or 'submit'"),
    };
  }

  @override
  String toString() => value;
}

/// Base class for every event sent by [AbstractControl.events].
abstract class ControlEvent<T> {
  const ControlEvent();

  /// Form control from which this event is originated.
  ///
  /// Note: the type of the control can't be inferred from T as the event can
  /// be emitted by any of child controls.
  AbstractControl<Object?> get source;
}

/// Event fired when the value of a control changes.
class ValueChangeEvent<T> extends ControlEvent<T> {
  const ValueChangeEvent(this.value, this.source);

  final T value;
  @override
  final AbstractControl<Object?> source;

  @override
  String toString() => 'ValueChangeEvent($value)';
}

/// Event fired when the control's pristine state changes
/// (pristine <=> dirty).
class PristineChangeEvent extends ControlEvent<Never> {
  const PristineChangeEvent(this.pristine, this.source);

  final bool pristine;
  @override
  final AbstractControl<Object?> source;

  @override
  String toString() => 'PristineChangeEvent($pristine)';
}

/// Event fired when the control's touched status changes
/// (touched <=> untouched).
class TouchedChangeEvent extends ControlEvent<Never> {
  const TouchedChangeEvent(this.touched, this.source);

  final bool touched;
  @override
  final AbstractControl<Object?> source;

  @override
  String toString() => 'TouchedChangeEvent($touched)';
}

/// Event fired when the control's status changes.
class StatusChangeEvent extends ControlEvent<Never> {
  const StatusChangeEvent(this.status, this.source);

  final FormControlStatus status;
  @override
  final AbstractControl<Object?> source;

  @override
  String toString() => 'StatusChangeEvent($status)';
}

/// Event fired when a form is submitted.
class FormSubmittedEvent extends ControlEvent<Never> {
  const FormSubmittedEvent(this.source);

  @override
  final AbstractControl<Object?> source;

  @override
  String toString() => 'FormSubmittedEvent';
}

/// Event fired when a form is reset.
class FormResetEvent extends ControlEvent<Never> {
  const FormResetEvent(this.source);

  @override
  final AbstractControl<Object?> source;

  @override
  String toString() => 'FormResetEvent';
}

/// Interface for options provided to an [AbstractControl]
/// (Angular's `AbstractControlOptions`).
class AbstractControlOptions {
  const AbstractControlOptions({this.validators, this.asyncValidators, this.updateOn});

  /// The list of validators applied to a control: a [ValidatorFn], a `List`
  /// of them, or null.
  final Object? validators;

  /// The list of async validators applied to control: an
  /// [AsyncValidatorFn], a `List` of them, or null.
  final Object? asyncValidators;

  /// The event name for control to update upon.
  final FormHooks? updateOn;
}

/// Sentinel standing for JavaScript's `undefined` argument (an omitted
/// value, as opposed to an explicit `null`).
const Object _undefined = _Undefined();

/// Framework-internal: the omitted-argument sentinel passed to
/// [AbstractControl.reset] by [FormGroup]/[FormArray], for control
/// implementations outside this library (signal forms' `SignalFormControl`)
/// that must tell an omitted value from `null`.
const Object undefinedControlValue = _undefined;

final class _Undefined {
  const _Undefined();
  @override
  String toString() => 'undefined';
}

/// Gets validators from either an options object or given validators.
Object? pickValidators(Object? validatorOrOpts) =>
    validatorOrOpts is AbstractControlOptions ? validatorOrOpts.validators : validatorOrOpts;

/// Gets async validators from either an options object or given validators.
Object? pickAsyncValidators(Object? asyncValidator, Object? validatorOrOpts) {
  if (ngDevModeEnabled) {
    if (validatorOrOpts is AbstractControlOptions && asyncValidator != null) {
      consoleWarn(asyncValidatorsDroppedWithOptsWarning);
    }
  }
  return validatorOrOpts is AbstractControlOptions ? validatorOrOpts.asyncValidators : asyncValidator;
}

ValidatorFn? _coerceToValidator(Object? validator) {
  if (validator == null) return null;
  if (validator is List) return composeValidators(validator);
  if (validator is ValidatorFn) return validator;
  throw ArgumentError.value(validator, 'validators', 'Expected a ValidatorFn, a List of ValidatorFn or null');
}

AsyncValidatorFn? _coerceToAsyncValidator(Object? asyncValidator) {
  if (asyncValidator == null) return null;
  if (asyncValidator is List) return composeAsyncValidators(asyncValidator);
  if (asyncValidator is AsyncValidatorFn) return asyncValidator;
  // A function whose result may be null (typically a synchronous ValidatorFn
  // passed where an async validator is expected) is not an AsyncValidatorFn
  // in Dart's type system. Angular accepts it and reports the misuse when it
  // runs (`toObservable` throws NG01101), so do the same.
  if (asyncValidator is Object? Function(AbstractControl<Object?>)) {
    return (AbstractControl<Object?> control) => validatorResultToStream(asyncValidator(control));
  }
  throw ArgumentError.value(
      asyncValidator, 'asyncValidators', 'Expected an AsyncValidatorFn, a List of AsyncValidatorFn or null');
}

/// Whether [validatorOrOpts] is an options object (Angular's `isOptionsObj`).
bool isOptionsObj(Object? validatorOrOpts) => validatorOrOpts is AbstractControlOptions;

void _assertControlPresent(AbstractControl<Object?> parent, bool isGroup, Object key) {
  final int count;
  final bool present;
  if (parent is FormGroup) {
    final controls = parent.controls;
    count = controls.length;
    present = controls.containsKey(key);
  } else {
    final controls = (parent as FormArray).controls;
    count = controls.length;
    present = key is int && key >= 0 && key < count;
  }
  if (count == 0) {
    throw RuntimeError(FormsErrorCode.noControls, ngDevModeEnabled ? noControlsError(isGroup) : '');
  }
  if (!present) {
    throw RuntimeError(FormsErrorCode.missingControl, ngDevModeEnabled ? missingControlError(isGroup, key) : '');
  }
}

void _assertAllValuesPresent(AbstractControl<Object?> control, bool isGroup, Object value) {
  control.forEachChild((_, key) {
    final missing = value is Map ? !value.containsKey(key) : (key as int) >= (value as List).length;
    if (missing) {
      throw RuntimeError(
          FormsErrorCode.missingControlValue, ngDevModeEnabled ? missingControlValueError(isGroup, key) : '');
    }
  });
}

/// Asserts that the given control is an instance of [AbstractControl]
/// (Angular's `ɵisAbstractControl`).
bool isAbstractControl(Object? value) => value is AbstractControl;

/// Runs [fn] outside of any reactive context (Angular's `untracked`), without
/// allocating a closure for the common setter case.
@pragma('vm:prefer-inline')
void _untrackedSet<V>(WritableSignal<V> signal, V value) {
  final prev = setActiveConsumer(null);
  try {
    signal.set(value);
  } finally {
    setActiveConsumer(prev);
  }
}

typedef _PendingAsync = ({bool emitEvent, bool shouldHaveEmitted});

/// This is the base class for [FormControl], [FormGroup], and [FormArray].
///
/// It provides some of the shared behavior that all controls and groups of
/// controls have, like running validators, calculating status, and resetting
/// state. It also defines the properties that are shared between all
/// sub-classes, like `value`, `valid`, and `dirty`. It shouldn't be
/// instantiated directly.
///
/// [T] is the type of the control's value.
abstract class AbstractControl<T> {
  /// Initialize the AbstractControl instance.
  ///
  /// [validators] is the function or list of functions that is used to
  /// determine the validity of this control synchronously;
  /// [asyncValidators] the function or list of functions that is used to
  /// determine validity of this control asynchronously.
  AbstractControl(Object? validators, Object? asyncValidators) {
    _assignValidators(validators);
    _assignAsyncValidators(asyncValidators);
  }

  /// Framework-internal: whether the control has a value change that was not
  /// yet applied (`updateOn: 'submit'`) and should mark it dirty.
  bool pendingDirty = false;

  /// Framework-internal: whether the control received a blur that was not
  /// yet applied (`updateOn: 'submit'`).
  bool pendingTouched = false;

  /// Framework-internal: invoked when the control collection of a parent
  /// changes (Angular's `_onCollectionChange`).
  void Function() onCollectionChange = _noop;

  static void _noop() {}

  FormHooks? _updateOn;

  /// Framework-internal: the `updateOn` set on this very control (not
  /// inherited), Angular's `_updateOn`.
  FormHooks? get ownUpdateOn => _updateOn;
  set ownUpdateOn(FormHooks? value) => _updateOn = value;

  final WritableSignal<bool> _hasRequired = signal(false);

  /// Framework-internal: whether [Validators.required] is among this
  /// control's validators, as a signal (Angular's `_hasRequired`).
  Signal<bool> get hasRequiredSignal => _hasRequired.asReadonly();

  AbstractControl<Object?>? _parent;
  StreamSubscription<Object?>? _asyncValidationSubscription;
  _PendingAsync? _hasOwnPendingAsyncValidator;

  ValidatorFn? _composedValidatorFn;
  AsyncValidatorFn? _composedAsyncValidatorFn;

  // ValidatorFn | List<ValidatorFn> | null (the shape matters to directives).
  Object? _rawValidators;
  Object? _rawAsyncValidators;

  /// Framework-internal: the validators as given (a [ValidatorFn], a `List`
  /// of them or null), Angular's `_rawValidators`.
  Object? get rawValidators => _rawValidators;

  /// Framework-internal: the async validators as given, Angular's
  /// `_rawAsyncValidators`.
  Object? get rawAsyncValidators => _rawAsyncValidators;

  /// The current value of the control.
  ///
  /// * For a [FormControl], the current value.
  /// * For an enabled [FormGroup], the values of enabled controls as a map
  ///   with a key-value pair for each member of the group.
  /// * For a disabled [FormGroup], the values of all controls as a map.
  /// * For a [FormArray], the values of enabled controls as a list.
  T get value => _value;
  late T _value;

  /// Returns the function that is used to determine the validity of this
  /// control synchronously. If multiple validators have been added, this
  /// will be a single composed function.
  ValidatorFn? get validator => _composedValidatorFn;

  set validator(ValidatorFn? validatorFn) {
    _rawValidators = _composedValidatorFn = validatorFn;
    _updateHasRequiredValidator();
  }

  /// Returns the function that is used to determine the validity of this
  /// control asynchronously.
  AsyncValidatorFn? get asyncValidator => _composedAsyncValidatorFn;

  set asyncValidator(AsyncValidatorFn? asyncValidatorFn) {
    _rawAsyncValidators = _composedAsyncValidatorFn = asyncValidatorFn;
  }

  /// The parent control ([FormGroup] or [FormArray]).
  AbstractControl<Object?>? get parent => _parent;

  // Status, errors, pristine and touched are signal-backed (Angular v22) so
  // templates and `computed`s reading the reactive views track them; plain
  // fields mirror the signals for untracked reads on hot paths.
  FormControlStatus _status = FormControlStatus.valid;
  final WritableSignal<FormControlStatus> _statusReactive = signal(FormControlStatus.valid);

  /// The validation status of the control.
  FormControlStatus get status => _status;
  set _statusValue(FormControlStatus v) {
    _status = v;
    _untrackedSet(_statusReactive, v);
  }

  /// Framework-internal: reactive view of [status] (Angular's `_status`).
  Signal<FormControlStatus> get statusSignal => _statusReactive.asReadonly();

  /// A control is `valid` when its `status` is `VALID`.
  bool get valid => status == FormControlStatus.valid;

  /// A control is `invalid` when its `status` is `INVALID`.
  bool get invalid => status == FormControlStatus.invalid;

  /// A control is `pending` when its `status` is `PENDING`.
  bool get pending => status == FormControlStatus.pending;

  /// A control is `disabled` when its `status` is `DISABLED`.
  ///
  /// Disabled controls are exempt from validation checks and are not
  /// included in the aggregate value of their ancestor controls.
  bool get disabled => status == FormControlStatus.disabled;

  /// A control is `enabled` as long as its `status` is not `DISABLED`.
  bool get enabled => status != FormControlStatus.disabled;

  ValidationErrors? _errors;
  final WritableSignal<ValidationErrors?> _errorsReactive = signal(null);

  /// An object containing any errors generated by failing validation, or
  /// null if there are no errors.
  ValidationErrors? get errors => _errors;
  set _errorsValue(ValidationErrors? v) {
    _errors = v;
    _untrackedSet(_errorsReactive, v);
  }

  /// Framework-internal: reactive view of [errors] (Angular's `_errors`).
  Signal<ValidationErrors?> get errorsSignal => _errorsReactive.asReadonly();

  bool _pristine = true;
  final WritableSignal<bool> _pristineReactive = signal(true);

  /// A control is `pristine` if the user has not yet changed the value in
  /// the UI.
  bool get pristine => _pristine;
  set _pristineValue(bool v) {
    _pristine = v;
    _untrackedSet(_pristineReactive, v);
  }

  /// Framework-internal: reactive view of [pristine] (Angular's `_pristine`).
  Signal<bool> get pristineSignal => _pristineReactive.asReadonly();

  /// A control is `dirty` if the user has changed the value in the UI.
  bool get dirty => !pristine;

  bool _touched = false;
  final WritableSignal<bool> _touchedReactive = signal(false);

  /// True if the control is marked as `touched`.
  ///
  /// A control is marked `touched` once the user has triggered a `blur`
  /// event on it.
  bool get touched => _touched;
  set _touchedValue(bool v) {
    _touched = v;
    _untrackedSet(_touchedReactive, v);
  }

  /// Framework-internal: reactive view of [touched] (Angular's `_touched`).
  Signal<bool> get touchedSignal => _touchedReactive.asReadonly();

  /// True if the control has not been marked as touched.
  bool get untouched => !touched;

  final EventEmitter<ControlEvent<T>> _events = EventEmitter<ControlEvent<T>>();

  /// A multicasting stream that emits an event every time the state of the
  /// control changes. It emits for value, status, pristine or touched
  /// changes, and for form submit and reset.
  ///
  /// Note: on value and status change events, the events are emitted for
  /// the control itself and all its ancestors.
  Stream<ControlEvent<T>> get events => _events;

  /// Framework-internal: emits [event] on [events] (Angular's
  /// `_events.next`).
  void nextEvent(ControlEvent<T> event) => _events.emit(event);

  final EventEmitter<T> _valueChanges = EventEmitter<T>();
  final EventEmitter<FormControlStatus> _statusChanges = EventEmitter<FormControlStatus>();

  /// A multicasting stream that emits an event every time the value of the
  /// control changes, in the UI or programmatically. It also emits an event
  /// each time you call [enable] or [disable] without passing along
  /// `emitEvent: false`.
  ///
  /// **Note**: the event is emitted synchronously, before the parent's value
  /// is recalculated.
  Stream<T> get valueChanges => _valueChanges;

  /// A multicasting stream that emits an event every time the validation
  /// [status] of the control recalculates.
  Stream<FormControlStatus> get statusChanges => _statusChanges;

  /// Reports the update strategy of the control (meaning the event on which
  /// the control updates itself). Possible values: `change` | `blur` |
  /// `submit`. Default value: `change`.
  FormHooks get updateOn => _updateOn ?? _parent?.updateOn ?? FormHooks.change;

  /// Sets the synchronous validators that are active on this control.
  /// Calling this overwrites any existing synchronous validators.
  ///
  /// [validators] is a [ValidatorFn], a `List` of them, or null.
  ///
  /// When you add or remove a validator at run time, you must call
  /// [updateValueAndValidity] for the new validation to take effect.
  void setValidators(Object? validators) => _assignValidators(validators);

  /// Sets the asynchronous validators that are active on this control.
  /// Calling this overwrites any existing asynchronous validators.
  void setAsyncValidators(Object? validators) => _assignAsyncValidators(validators);

  /// Add a synchronous validator or validators to this control, without
  /// affecting other validators.
  void addValidators(Object validators) => setValidators(addValidatorsTo(validators, _rawValidators));

  /// Add an asynchronous validator or validators to this control, without
  /// affecting other validators.
  void addAsyncValidators(Object validators) =>
      setAsyncValidators(addValidatorsTo(validators, _rawAsyncValidators));

  /// Remove a synchronous validator from this control, without affecting
  /// other validators. Validators are compared by reference.
  void removeValidators(Object validators) => setValidators(removeValidatorsFrom(validators, _rawValidators));

  /// Remove an asynchronous validator from this control, without affecting
  /// other validators. Validators are compared by reference.
  void removeAsyncValidators(Object validators) =>
      setAsyncValidators(removeValidatorsFrom(validators, _rawAsyncValidators));

  /// Check whether a synchronous validator function is present on this
  /// control. The provided validator must be a reference to the exact same
  /// function that was provided.
  bool hasValidator(ValidatorFn validator) => hasValidatorIn(_rawValidators, validator);

  /// Check whether an asynchronous validator function is present on this
  /// control.
  bool hasAsyncValidator(AsyncValidatorFn validator) => hasValidatorIn(_rawAsyncValidators, validator);

  /// Empties out the synchronous validator list.
  void clearValidators() => validator = null;

  /// Empties out the async validator list.
  void clearAsyncValidators() => asyncValidator = null;

  /// Marks the control as `touched`. A control is touched by focus and blur
  /// events that do not change the value.
  ///
  /// [onlySelf]: when true, mark only this control. When false or not
  /// supplied, marks all direct ancestors.
  /// [emitEvent]: when true or not supplied, the [events] stream emits a
  /// [TouchedChangeEvent].
  void markAsTouched({bool onlySelf = false, bool emitEvent = true, AbstractControl<Object?>? sourceControl}) {
    final changed = touched == false;
    _touchedValue = true;
    final source = sourceControl ?? this;
    if (!onlySelf) {
      _parent?.markAsTouched(emitEvent: emitEvent, sourceControl: source);
    }
    if (changed && emitEvent) {
      _events.emit(TouchedChangeEvent(true, source));
    }
  }

  /// Marks the control and all its descendant controls as `dirty`.
  void markAllAsDirty({bool emitEvent = true}) {
    markAsDirty(onlySelf: true, emitEvent: emitEvent, sourceControl: this);
    forEachChild((control, _) => control.markAllAsDirty(emitEvent: emitEvent));
  }

  /// Marks the control and all its descendant controls as `touched`.
  void markAllAsTouched({bool emitEvent = true}) {
    markAsTouched(onlySelf: true, emitEvent: emitEvent, sourceControl: this);
    forEachChild((control, _) => control.markAllAsTouched(emitEvent: emitEvent));
  }

  /// Marks the control as `untouched`.
  ///
  /// If the control has any children, also marks all children as
  /// `untouched` and recalculates the `touched` status of all parent
  /// controls.
  void markAsUntouched({bool onlySelf = false, bool emitEvent = true, AbstractControl<Object?>? sourceControl}) {
    final changed = touched == true;
    _touchedValue = false;
    pendingTouched = false;
    final source = sourceControl ?? this;
    forEachChild((control, _) {
      control.markAsUntouched(onlySelf: true, emitEvent: emitEvent, sourceControl: source);
    });
    if (!onlySelf) {
      _parent?.updateTouched(sourceControl: source);
    }
    if (changed && emitEvent) {
      _events.emit(TouchedChangeEvent(false, source));
    }
  }

  /// Marks the control as `dirty`. A control becomes dirty when the
  /// control's value is changed through the UI; compare [markAsTouched].
  void markAsDirty({bool onlySelf = false, bool emitEvent = true, AbstractControl<Object?>? sourceControl}) {
    final changed = pristine == true;
    _pristineValue = false;
    final source = sourceControl ?? this;
    if (!onlySelf) {
      _parent?.markAsDirty(emitEvent: emitEvent, sourceControl: source);
    }
    if (changed && emitEvent) {
      _events.emit(PristineChangeEvent(false, source));
    }
  }

  /// Marks the control as `pristine`.
  ///
  /// If the control has any children, marks all children as `pristine`, and
  /// recalculates the `pristine` status of all parent controls.
  void markAsPristine({bool onlySelf = false, bool emitEvent = true, AbstractControl<Object?>? sourceControl}) {
    final changed = pristine == false;
    _pristineValue = true;
    pendingDirty = false;
    final source = sourceControl ?? this;
    forEachChild((control, _) {
      // We don't propagate the source control downwards.
      control.markAsPristine(onlySelf: true, emitEvent: emitEvent);
    });
    if (!onlySelf) {
      _parent?.updatePristine(sourceControl: source);
    }
    if (changed && emitEvent) {
      _events.emit(PristineChangeEvent(true, source));
    }
  }

  /// Marks the control as `pending`. A control is pending while the control
  /// performs async validation.
  void markAsPending({bool onlySelf = false, bool emitEvent = true, AbstractControl<Object?>? sourceControl}) {
    _statusValue = FormControlStatus.pending;
    final source = sourceControl ?? this;
    if (emitEvent) {
      _events.emit(StatusChangeEvent(status, source));
      _statusChanges.emit(status);
    }
    if (!onlySelf) {
      _parent?.markAsPending(emitEvent: emitEvent, sourceControl: source);
    }
  }

  /// Disables the control. This means the control is exempt from validation
  /// checks and excluded from the aggregate value of any parent. Its status
  /// is `DISABLED`.
  ///
  /// If the control has children, all children are also disabled.
  void disable({bool onlySelf = false, bool emitEvent = true, AbstractControl<Object?>? sourceControl}) {
    // If parent has been marked artificially dirty we don't want to
    // re-calculate the parent's dirtiness based on the children.
    final skipPristineCheck = _parentMarkedDirty(onlySelf);
    _statusValue = FormControlStatus.disabled;
    _errorsValue = null;
    forEachChild((control, _) {
      control.disable(onlySelf: true, emitEvent: emitEvent, sourceControl: sourceControl);
    });
    updateValue();
    final source = sourceControl ?? this;
    if (emitEvent) {
      _events.emit(ValueChangeEvent<T>(value, source));
      _events.emit(StatusChangeEvent(status, source));
      _valueChanges.emit(value);
      _statusChanges.emit(status);
    }
    _updateAncestors(onlySelf, emitEvent, skipPristineCheck, this, sourceControl);
    final fns = onDisabledChange;
    for (var i = 0; i < fns.length; i++) {
      fns[i](true);
    }
  }

  /// Enables the control. This means the control is included in validation
  /// checks and the aggregate value of its parent. Its status recalculates
  /// based on its value and its validators.
  ///
  /// By default, if the control has children, all children are enabled.
  void enable({bool onlySelf = false, bool emitEvent = true}) {
    // If parent has been marked artificially dirty we don't want to
    // re-calculate the parent's dirtiness based on the children.
    final skipPristineCheck = _parentMarkedDirty(onlySelf);
    _statusValue = FormControlStatus.valid;
    forEachChild((control, _) {
      control.enable(onlySelf: true, emitEvent: emitEvent);
    });
    updateValueAndValidity(onlySelf: true, emitEvent: emitEvent);
    _updateAncestors(onlySelf, emitEvent, skipPristineCheck, this, null);
    final fns = onDisabledChange;
    for (var i = 0; i < fns.length; i++) {
      fns[i](false);
    }
  }

  void _updateAncestors(bool onlySelf, bool emitEvent, bool skipPristineCheck, AbstractControl<Object?> sourceControl,
      AbstractControl<Object?>? optsSourceControl) {
    if (!onlySelf) {
      _parent?.updateValueAndValidity(emitEvent: emitEvent, sourceControl: optsSourceControl);
      if (!skipPristineCheck) {
        _parent?.updatePristine(sourceControl: sourceControl);
      }
      _parent?.updateTouched(sourceControl: sourceControl);
    }
  }

  /// Sets the parent of the control.
  void setParent(AbstractControl<Object?>? parent) {
    _parent = parent;
  }

  /// Sets the value of the control.
  void setValue(T value, {bool onlySelf = false, bool emitEvent = true});

  /// Patches the value of the control. A `null` value is ignored by groups
  /// and arrays (they can be patched recursively with missing values).
  void patchValue(T? value, {bool onlySelf = false, bool emitEvent = true});

  /// Resets the control.
  ///
  /// [value] is the new value (for a [FormControl], a value or a
  /// [FormControlState]; for a [FormGroup] a map; for a [FormArray] a
  /// list). Omitting it (as opposed to passing `null`) resets to the
  /// default value, like Angular's `undefined`.
  void reset({
    Object? value = _undefined,
    bool onlySelf = false,
    bool emitEvent = true,
    bool overwriteDefaultValue = false,
  });

  /// The raw value of this control. For most control implementations, the
  /// raw value will include disabled children.
  Object? getRawValue() => value;

  /// Recalculates the value and validation status of the control.
  ///
  /// By default, it also updates the value and validity of its ancestors.
  ///
  /// [onlySelf]: when true, only update this control. When false or not
  /// supplied, update all direct ancestors.
  /// [emitEvent]: when true or not supplied (the default), both the
  /// [statusChanges] and [valueChanges] streams emit events with the latest
  /// status and value when the control is updated.
  void updateValueAndValidity(
      {bool onlySelf = false, bool emitEvent = true, AbstractControl<Object?>? sourceControl}) {
    _setInitialStatus();
    updateValue();

    if (enabled) {
      final shouldHaveEmitted = _cancelExistingSubscription();

      _errorsValue = _runValidator();
      _statusValue = _calculateStatus();

      if (status == FormControlStatus.valid || status == FormControlStatus.pending) {
        // If the canceled subscription should have emitted we make sure the
        // async validator emits the status change on completion.
        _runAsyncValidator(shouldHaveEmitted, emitEvent);
      }
    }

    final source = sourceControl ?? this;
    if (emitEvent) {
      _events.emit(ValueChangeEvent<T>(value, source));
      _events.emit(StatusChangeEvent(status, source));
      _valueChanges.emit(value);
      _statusChanges.emit(status);
    }

    if (!onlySelf) {
      _parent?.updateValueAndValidity(onlySelf: false, emitEvent: emitEvent, sourceControl: source);
    }
  }

  /// Framework-internal: recalculates the validity of the whole subtree
  /// (Angular's `_updateTreeValidity`).
  void updateTreeValidity({bool emitEvent = true}) {
    forEachChild((ctrl, _) => ctrl.updateTreeValidity(emitEvent: emitEvent));
    updateValueAndValidity(onlySelf: true, emitEvent: emitEvent);
  }

  void _setInitialStatus() {
    _statusValue = allControlsDisabled() ? FormControlStatus.disabled : FormControlStatus.valid;
  }

  ValidationErrors? _runValidator() {
    final v = validator;
    return v != null ? v(this) : null;
  }

  void _runAsyncValidator(bool shouldHaveEmitted, bool emitEvent) {
    final av = asyncValidator;
    if (av != null) {
      _statusValue = FormControlStatus.pending;
      _hasOwnPendingAsyncValidator = (emitEvent: emitEvent, shouldHaveEmitted: shouldHaveEmitted);
      final stream = validatorResultToStream(av(this));
      _asyncValidationSubscription = stream.listen((errors) {
        _hasOwnPendingAsyncValidator = null;
        // This will trigger the recalculation of the validation status,
        // which depends on the state of the asynchronous validation (whether
        // it is in progress or not). So, it is necessary that we have
        // updated the `_hasOwnPendingAsyncValidator` boolean flag first.
        setErrors(errors, emitEvent: emitEvent, shouldHaveEmitted: shouldHaveEmitted);
      });
    }
  }

  bool _cancelExistingSubscription() {
    final sub = _asyncValidationSubscription;
    if (sub != null) {
      sub.cancel();
      _asyncValidationSubscription = null;
      // We're cancelling the validator subscription, we keep if it should
      // have emitted because we want to emit eventually if it was required
      // at least once.
      final pendingAsync = _hasOwnPendingAsyncValidator;
      final shouldHaveEmitted =
          pendingAsync != null && (pendingAsync.emitEvent || pendingAsync.shouldHaveEmitted);
      _hasOwnPendingAsyncValidator = null;
      return shouldHaveEmitted;
    }
    return false;
  }

  /// Sets errors on a form control when running validations manually,
  /// rather than automatically.
  ///
  /// Calling `setErrors` also updates the validity of the parent control.
  ///
  /// [emitEvent]: when true or not supplied (the default), the
  /// [statusChanges] stream emits an event after the errors are set.
  void setErrors(ValidationErrors? errors, {bool emitEvent = true, bool shouldHaveEmitted = false}) {
    _errorsValue = errors;
    updateControlsErrors(emitEvent, this, shouldHaveEmitted);
  }

  /// Retrieves a child control given the control's name or path.
  ///
  /// [path] is a dot-delimited string (`'address.street'`) or a `List` of
  /// string names and int indexes (`['items', 0, 'price']`).
  AbstractControl<Object?>? get(Object? path) {
    if (path == null) return null;
    final List<Object?> currPath;
    if (path is String) {
      currPath = path.split('.');
    } else if (path is List) {
      currPath = path;
    } else {
      currPath = [path];
    }
    if (currPath.isEmpty) return null;
    AbstractControl<Object?>? control = this;
    for (var i = 0; i < currPath.length; i++) {
      control = control!.find(currPath[i]);
      if (control == null) return null;
    }
    return control;
  }

  /// Reports error data for the control with the given path.
  ///
  /// Returns error data for that particular error. If the control or error
  /// is not present, null is returned.
  Object? getError(String errorCode, [Object? path]) {
    // JavaScript truthiness of `path`: '' is falsy, an empty array is not.
    final control = (path != null && path != '') ? get(path) : this;
    final errors = control?.errors;
    return errors != null ? errors[errorCode] : null;
  }

  /// Reports whether the control with the given path has the error
  /// specified (JavaScript truthiness of the error data).
  bool hasError(String errorCode, [Object? path]) => _truthy(getError(errorCode, path));

  static bool _truthy(Object? v) {
    if (v == null || v == false) return false;
    if (v is String) return v.isNotEmpty;
    if (v is num) return v != 0 && !v.isNaN;
    return true;
  }

  /// Retrieves the top-level ancestor of this control.
  AbstractControl<Object?> get root {
    AbstractControl<Object?> x = this;
    while (x._parent != null) {
      x = x._parent!;
    }
    return x;
  }

  /// Framework-internal: Angular's `_updateControlsErrors`.
  void updateControlsErrors(bool emitEvent, AbstractControl<Object?> changedControl, [bool shouldHaveEmitted = false]) {
    _statusValue = _calculateStatus();

    if (emitEvent) {
      _statusChanges.emit(status);
    }

    // The Events stream exposes a slightly different behavior than the
    // statusChanges stream: an async validator will still emit a
    // StatusChangeEvent if a previously cancelled async validator has
    // emitEvent set to true.
    if (emitEvent || shouldHaveEmitted) {
      _events.emit(StatusChangeEvent(status, changedControl));
    }

    _parent?.updateControlsErrors(emitEvent, changedControl, shouldHaveEmitted);
  }

  FormControlStatus _calculateStatus() {
    if (allControlsDisabled()) return FormControlStatus.disabled;
    if (errors != null) return FormControlStatus.invalid;
    if (_hasOwnPendingAsyncValidator != null || anyControlsHaveStatus(FormControlStatus.pending)) {
      return FormControlStatus.pending;
    }
    if (anyControlsHaveStatus(FormControlStatus.invalid)) return FormControlStatus.invalid;
    return FormControlStatus.valid;
  }

  /// Framework-internal: recomputes [value] from the children (Angular's
  /// `_updateValue`).
  void updateValue();

  /// Framework-internal: invokes [cb] for every child control with its key
  /// (a `String` for groups, an `int` for arrays).
  void forEachChild(void Function(AbstractControl<Object?> control, Object key) cb);

  /// Framework-internal: whether any enabled child satisfies [condition].
  bool anyControls(bool Function(AbstractControl<Object?> control) condition);

  /// Framework-internal: whether all children are disabled (Angular's
  /// `_allControlsDisabled`).
  bool allControlsDisabled();

  /// Framework-internal: applies pending `updateOn: 'submit'` changes.
  /// Returns whether the subtree was updated.
  bool syncPendingControls();

  /// Framework-internal.
  bool anyControlsHaveStatus(FormControlStatus status) => anyControls((control) => control.status == status);

  /// Framework-internal.
  bool anyControlsDirty() => anyControls((control) => control.dirty);

  /// Framework-internal.
  bool anyControlsTouched() => anyControls((control) => control.touched);

  /// Framework-internal: recalculates `pristine` from the children
  /// (Angular's `_updatePristine`).
  void updatePristine({bool onlySelf = false, required AbstractControl<Object?> sourceControl}) {
    final newPristine = !anyControlsDirty();
    final changed = pristine != newPristine;
    _pristineValue = newPristine;

    if (!onlySelf) {
      _parent?.updatePristine(sourceControl: sourceControl);
    }

    if (changed) {
      _events.emit(PristineChangeEvent(pristine, sourceControl));
    }
  }

  /// Framework-internal: recalculates `touched` from the children
  /// (Angular's `_updateTouched`).
  void updateTouched({bool onlySelf = false, required AbstractControl<Object?> sourceControl}) {
    _touchedValue = anyControlsTouched();
    _events.emit(TouchedChangeEvent(touched, sourceControl));

    if (!onlySelf) {
      _parent?.updateTouched(sourceControl: sourceControl);
    }
  }

  /// Framework-internal: callbacks invoked when the control is enabled or
  /// disabled (Angular's `_onDisabledChange`).
  List<void Function(bool isDisabled)> onDisabledChange = <void Function(bool isDisabled)>[];

  /// Framework-internal.
  void registerOnCollectionChange(void Function() fn) {
    onCollectionChange = fn;
  }

  /// Framework-internal: applies the `updateOn` of an options object.
  void setUpdateStrategy(Object? opts) {
    if (opts is AbstractControlOptions && opts.updateOn != null) {
      _updateOn = opts.updateOn;
    }
  }

  /// Check to see if parent has been marked artificially dirty.
  bool _parentMarkedDirty(bool onlySelf) {
    final parent = _parent;
    return !onlySelf && parent != null && parent.dirty && !parent.anyControlsDirty();
  }

  /// Framework-internal: the child named [name], or null (Angular's
  /// `_find`).
  AbstractControl<Object?>? find(Object? name) => null;

  /// Internal implementation of the `setValidators` method. Needs to be
  /// separated out into a different method, because it is called in the
  /// constructor and it can break cases where a control is extended.
  void _assignValidators(Object? validators) {
    _rawValidators = validators is List ? List<Object?>.of(validators) : validators;
    _composedValidatorFn = _coerceToValidator(_rawValidators);
    _updateHasRequiredValidator();
  }

  /// Internal implementation of the `setAsyncValidators` method.
  void _assignAsyncValidators(Object? validators) {
    _rawAsyncValidators = validators is List ? List<Object?>.of(validators) : validators;
    _composedAsyncValidatorFn = _coerceToAsyncValidator(_rawAsyncValidators);
  }

  void _updateHasRequiredValidator() {
    _untrackedSet(_hasRequired, hasValidator(Validators.required));
  }
}
