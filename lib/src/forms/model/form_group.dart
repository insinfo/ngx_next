// Port of angular/packages/forms/src/model/form_group.ts.
part of 'model.dart';

/// Tracks the value and validity state of a group of [FormControl]
/// instances.
///
/// A `FormGroup` aggregates the values of each child [FormControl] into one
/// map, with each control name as the key. It calculates its status by
/// reducing the status values of its children. For example, if one of the
/// controls in a group is invalid, the entire group becomes invalid.
///
/// Angular types each key separately
/// (`FormGroup<{first: FormControl<string>, age: FormControl<number>}>`).
/// Dart has no mapped types, so a `FormGroup` holds heterogeneous
/// `AbstractControl<Object?>` children; typed access to an individual child
/// is done with a cast (`group.controls['age'] as FormControl<int>`), and a
/// homogeneous, typed collection of controls is a [FormRecord]`<C>`.
///
/// ```dart
/// final form = FormGroup({
///   'first': FormControl<String?>('Nancy', Validators.minLength(2)),
///   'last': FormControl<String?>('Drew'),
/// });
/// print(form.value); // {first: Nancy, last: Drew}
/// ```
class FormGroup extends AbstractControl<Map<String, Object?>> {
  /// Creates a new `FormGroup` instance.
  ///
  /// [controls] is a map of child controls (copied: later changes go
  /// through [addControl], [removeControl], ...). [validatorOrOpts] is a
  /// synchronous validator function, a `List` of such functions, or an
  /// [AbstractControlOptions] object. [asyncValidator] is a single async
  /// validator or a `List` of them.
  FormGroup(Map<String, AbstractControl<Object?>> controls, [Object? validatorOrOpts, Object? asyncValidator])
      : this._(Map<String, AbstractControl<Object?>>.of(controls), validatorOrOpts, asyncValidator);

  FormGroup._(this._controls, Object? validatorOrOpts, Object? asyncValidator)
      : super(pickValidators(validatorOrOpts), pickAsyncValidators(asyncValidator, validatorOrOpts)) {
    if (ngDevModeEnabled) _validateFormGroupControls(_controls);
    setUpdateStrategy(validatorOrOpts);
    _setUpControls();
    updateValueAndValidity(
      onlySelf: true,
      // If `asyncValidator` is present, it will trigger control status change
      // from `PENDING` to `VALID` or `INVALID`. The status should be
      // broadcasted via the `statusChanges` stream, so we set `emitEvent` to
      // `true` to allow that during the control creation process.
      emitEvent: this.asyncValidator != null,
    );
  }

  // For a FormRecord<C> this is a Map<String, C>.
  final Map<String, AbstractControl<Object?>> _controls;

  /// The child controls, keyed by name.
  Map<String, AbstractControl<Object?>> get controls => _controls;

  /// Registers a control with the group's list of controls. In a strongly
  /// typed group, the control must be in the group's type.
  ///
  /// This method does not update the value or validity of the control. Use
  /// [addControl] instead.
  ///
  /// Returns the existing control if one is already registered under
  /// [name].
  AbstractControl<Object?> registerControl(String name, covariant AbstractControl<Object?> control) {
    final existing = controls[name];
    if (existing != null) return existing;
    controls[name] = control;
    control.setParent(this);
    control.registerOnCollectionChange(onCollectionChange);
    return control;
  }

  /// Add a control to this group. In a strongly-typed group, the control
  /// must be in the group's type.
  ///
  /// If a control with a given name already exists, it would *not* be
  /// replaced with a new one. If you want to replace an existing control,
  /// use [setControl] instead.
  ///
  /// This method also updates the value and validity of the control.
  void addControl(String name, covariant AbstractControl<Object?> control, {bool emitEvent = true}) {
    registerControl(name, control);
    updateValueAndValidity(emitEvent: emitEvent);
    onCollectionChange();
  }

  /// Remove a control from this group.
  ///
  /// This method also updates the value and validity of the control.
  void removeControl(String name, {bool emitEvent = true}) {
    final existing = controls[name];
    if (existing != null) existing.registerOnCollectionChange(AbstractControl._noop);
    controls.remove(name);
    updateValueAndValidity(emitEvent: emitEvent);
    onCollectionChange();
  }

  /// Replace an existing control. Passing null removes the control.
  void setControl(String name, covariant AbstractControl<Object?>? control, {bool emitEvent = true}) {
    final existing = controls[name];
    if (existing != null) existing.registerOnCollectionChange(AbstractControl._noop);
    controls.remove(name);
    if (control != null) registerControl(name, control);
    updateValueAndValidity(emitEvent: emitEvent);
    onCollectionChange();
  }

  /// Check whether there is an enabled control with the given name in the
  /// group.
  ///
  /// Reports false for disabled controls. If you'd like to check for
  /// existence in the group only, use [AbstractControl.get] instead.
  bool contains(String controlName) => find(controlName)?.enabled == true;

  /// Sets the value of the `FormGroup`. It accepts a map that matches the
  /// structure of the group, with control names as keys.
  ///
  /// Throws if the map is missing a key for a control, or contains a key
  /// for which there is no control.
  @override
  void setValue(Map<String, Object?> value, {bool onlySelf = false, bool emitEvent = true}) {
    final prev = setActiveConsumer(null);
    try {
      _assertAllValuesPresent(this, true, value);
      for (final name in value.keys.toList(growable: false)) {
        _assertControlPresent(this, true, name);
        controls[name]!.setValue(value[name], onlySelf: true, emitEvent: emitEvent);
      }
      updateValueAndValidity(onlySelf: onlySelf, emitEvent: emitEvent);
    } finally {
      setActiveConsumer(prev);
    }
  }

  /// Patches the value of the `FormGroup`. It accepts a map with control
  /// names as keys, and does its best to match the values to the correct
  /// controls in the group.
  ///
  /// It accepts both super-sets and sub-sets of the group without throwing
  /// an error. A null value is ignored.
  @override
  void patchValue(Map<String, Object?>? value, {bool onlySelf = false, bool emitEvent = true}) {
    // Even though the `value` argument type doesn't allow `null` values in
    // Angular, `patchValue` can be called recursively and inner data
    // structures might have these values, so we just ignore such cases when
    // a field containing FormGroup instance receives `null` as a value.
    if (value == null) return;
    for (final name in value.keys.toList(growable: false)) {
      final existing = find(name);
      if (existing != null) {
        existing.patchValue(value[name], onlySelf: true, emitEvent: emitEvent);
      }
    }
    updateValueAndValidity(onlySelf: onlySelf, emitEvent: emitEvent);
  }

  /// Resets the `FormGroup`, marks all descendants `pristine` and
  /// `untouched` and sets the value of all descendants to their default
  /// values, or null if no defaults were provided.
  ///
  /// You reset to a specific form state by passing in a map of states that
  /// matches the structure of your form, with control names as keys. The
  /// state is a standalone value or a [FormControlState] with both a value
  /// and a disabled status. A missing key resets that child to its default;
  /// `value: null` resets every child to null.
  @override
  void reset({
    Object? value = _undefined,
    bool onlySelf = false,
    bool emitEvent = true,
    bool overwriteDefaultValue = false,
  }) {
    final map = identical(value, _undefined) ? const <String, Object?>{} : value as Map<Object?, Object?>?;
    forEachChild((control, name) {
      control.reset(
        value: map == null ? null : (map.containsKey(name) ? map[name] : _undefined),
        onlySelf: true,
        emitEvent: emitEvent,
        overwriteDefaultValue: overwriteDefaultValue,
      );
    });
    updatePristine(onlySelf: onlySelf, sourceControl: this);
    updateTouched(onlySelf: onlySelf, sourceControl: this);
    updateValueAndValidity(onlySelf: onlySelf, emitEvent: emitEvent);
    if (emitEvent) {
      _events.emit(FormResetEvent(this));
    }
  }

  /// The aggregate value of the `FormGroup`, including any disabled
  /// controls.
  ///
  /// Retrieves all values regardless of disabled status.
  @override
  Map<String, Object?> getRawValue() {
    final acc = <String, Object?>{};
    forEachChild((control, name) {
      acc[name as String] = control.getRawValue();
    });
    return acc;
  }

  @override
  bool syncPendingControls() {
    var subtreeUpdated = false;
    forEachChild((child, _) {
      if (child.syncPendingControls()) subtreeUpdated = true;
    });
    if (subtreeUpdated) updateValueAndValidity(onlySelf: true);
    return subtreeUpdated;
  }

  @override
  void forEachChild(void Function(AbstractControl<Object?> control, Object key) cb) {
    final keys = controls.keys.toList(growable: false);
    for (var i = 0; i < keys.length; i++) {
      final key = keys[i];
      // The list of controls can change (for ex. controls might be removed)
      // while the loop is running (as a result of invoking Forms API in
      // `valueChanges` subscription), so we have to null check before
      // invoking the callback.
      final control = controls[key];
      if (control != null) cb(control, key);
    }
  }

  void _setUpControls() {
    for (final control in controls.values) {
      control.setParent(this);
      control.registerOnCollectionChange(onCollectionChange);
    }
  }

  @override
  void updateValue() {
    _value = _reduceValue();
  }

  @override
  bool anyControls(bool Function(AbstractControl<Object?> control) condition) {
    for (final control in controls.values) {
      if (control.enabled && condition(control)) return true;
    }
    return false;
  }

  Map<String, Object?> _reduceValue() {
    final acc = <String, Object?>{};
    final groupDisabled = disabled;
    controls.forEach((name, control) {
      if (control.enabled || groupDisabled) {
        acc[name] = control.value;
      }
    });
    return acc;
  }

  @override
  bool allControlsDisabled() {
    for (final control in controls.values) {
      if (control.enabled) return false;
    }
    return controls.isNotEmpty || disabled;
  }

  @override
  AbstractControl<Object?>? find(Object? name) {
    if (name == null) return null;
    return controls[name is String ? name : name.toString()];
  }
}

void _validateFormGroupControls(Map<String, Object?> controls) {
  final invalidKeys = controls.keys.where((key) => key.contains('.')).toList();
  if (invalidKeys.isNotEmpty) {
    // TODO: make this an error once there are no more uses in G3
    consoleWarn('FormGroup keys cannot include `.`, please replace the keys for: ${invalidKeys.join(',')}.');
  }
}

/// UntypedFormGroup is a non-strongly-typed version of [FormGroup].
typedef UntypedFormGroup = FormGroup;

/// Asserts that the given control is an instance of [FormGroup].
bool isFormGroup(Object? control) => control is FormGroup;

/// Tracks the value and validity state of a collection of [FormControl]
/// instances, each of which has the same value type.
///
/// `FormRecord` is very similar to [FormGroup], except it can be used with a
/// dynamic keys, with controls added and removed as needed.
///
/// `FormRecord` accepts one generic argument, which describes the type of
/// the controls it contains.
///
/// ```dart
/// final numbers = FormRecord({'bill': FormControl('415-123-456')});
/// numbers.addControl('bob', FormControl('415-234-567'));
/// numbers.removeControl('bill');
/// ```
class FormRecord<C extends AbstractControl<Object?>> extends FormGroup {
  FormRecord(Map<String, C> controls, [Object? validatorOrOpts, Object? asyncValidator])
      : super._(Map<String, C>.of(controls), validatorOrOpts, asyncValidator);

  /// The child controls, keyed by name.
  @override
  Map<String, C> get controls => _controls as Map<String, C>;

  /// Registers a control with the records's list of controls.
  @override
  C registerControl(String name, C control) => super.registerControl(name, control) as C;

  /// Add a control to this record.
  @override
  void addControl(String name, C control, {bool emitEvent = true}) =>
      super.addControl(name, control, emitEvent: emitEvent);

  /// Replace an existing control. Passing null removes the control.
  @override
  void setControl(String name, C? control, {bool emitEvent = true}) =>
      super.setControl(name, control, emitEvent: emitEvent);
}

/// Asserts that the given control is an instance of [FormRecord].
bool isFormRecord(Object? control) => control is FormRecord;
