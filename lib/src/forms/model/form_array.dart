// Port of angular/packages/forms/src/model/form_array.ts.
part of 'model.dart';

/// Tracks the value and validity state of an array of [FormControl],
/// [FormGroup] or [FormArray] instances.
///
/// A `FormArray` aggregates the values of each child [FormControl] into an
/// array. It calculates its status by reducing the status values of its
/// children. For example, if one of the controls in a `FormArray` is
/// invalid, the entire array becomes invalid.
///
/// [C] is the type of the child controls (Angular's `TControl`). The value
/// of the array is a `List<Object?>` of the enabled children's values.
///
/// ```dart
/// final arr = FormArray([
///   FormControl<String?>('Nancy', Validators.minLength(2)),
///   FormControl<String?>('Drew'),
/// ]);
/// print(arr.value); // [Nancy, Drew]
/// ```
class FormArray<C extends AbstractControl<Object?>> extends AbstractControl<List<Object?>> {
  /// Creates a new `FormArray` instance.
  ///
  /// [controls] is a list of child controls (copied). [validatorOrOpts] is a
  /// synchronous validator function, a `List` of such functions, or an
  /// [AbstractControlOptions] object. [asyncValidator] is a single async
  /// validator or a `List` of them.
  FormArray(List<C> controls, [Object? validatorOrOpts, Object? asyncValidator])
      : controls = List<C>.of(controls),
        super(pickValidators(validatorOrOpts), pickAsyncValidators(asyncValidator, validatorOrOpts)) {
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

  /// The child controls.
  final List<C> controls;

  /// Get the control at the given [index] in the array.
  ///
  /// A negative index counts from the end (`-1` is the last control).
  /// Throws a [RangeError] when out of bounds (Angular returns
  /// `undefined`).
  C at(int index) => controls[_adjustIndex(index)];

  /// The control at [index] (negative counts from the end), or null when
  /// out of bounds.
  C? _atOrNull(int index) {
    final i = _adjustIndex(index);
    return i >= 0 && i < controls.length ? controls[i] : null;
  }

  /// Insert a new control (or controls) at the end of the array.
  ///
  /// [control] is a [C] or a `List<C>`.
  void push(Object control, {bool emitEvent = true}) {
    if (control is List) {
      for (final ctrl in control) {
        final c = ctrl as C;
        controls.add(c);
        _registerControl(c);
      }
    } else {
      final c = control as C;
      controls.add(c);
      _registerControl(c);
    }
    updateValueAndValidity(emitEvent: emitEvent);
    onCollectionChange();
  }

  /// Insert a new control at the given [index] in the array.
  ///
  /// A negative index counts from the end (`insert(-1, c)` inserts before the
  /// last control), like `Array.prototype.splice`.
  void insert(int index, C control, {bool emitEvent = true}) {
    controls.insert(_spliceStart(index), control);
    _registerControl(control);
    updateValueAndValidity(emitEvent: emitEvent);
  }

  /// Remove the control at the given [index] in the array.
  ///
  /// A negative index counts from the end.
  void removeAt(int index, {bool emitEvent = true}) {
    var adjustedIndex = _adjustIndex(index);
    if (adjustedIndex < 0) adjustedIndex = 0;
    if (adjustedIndex < controls.length) {
      controls[adjustedIndex].registerOnCollectionChange(AbstractControl._noop);
      controls.removeAt(adjustedIndex);
    }
    updateValueAndValidity(emitEvent: emitEvent);
  }

  /// Replace an existing control. Passing null removes the control.
  void setControl(int index, C? control, {bool emitEvent = true}) {
    var adjustedIndex = _adjustIndex(index);
    if (adjustedIndex < 0) adjustedIndex = 0;
    if (adjustedIndex < controls.length) {
      controls[adjustedIndex].registerOnCollectionChange(AbstractControl._noop);
      controls.removeAt(adjustedIndex);
    }
    if (control != null) {
      controls.insert(adjustedIndex > controls.length ? controls.length : adjustedIndex, control);
      _registerControl(control);
    }
    updateValueAndValidity(emitEvent: emitEvent);
    onCollectionChange();
  }

  /// Length of the control array.
  int get length => controls.length;

  /// Sets the value of the `FormArray`. It accepts a list that matches the
  /// structure of the control.
  ///
  /// Throws if the list is missing a value for a control, or contains a
  /// value for which there is no control.
  @override
  void setValue(List<Object?> value, {bool onlySelf = false, bool emitEvent = true}) {
    final prev = setActiveConsumer(null);
    try {
      _assertAllValuesPresent(this, false, value);
      for (var index = 0; index < value.length; index++) {
        _assertControlPresent(this, false, index);
        at(index).setValue(value[index], onlySelf: true, emitEvent: emitEvent);
      }
      updateValueAndValidity(onlySelf: onlySelf, emitEvent: emitEvent);
    } finally {
      setActiveConsumer(prev);
    }
  }

  /// Patches the value of the `FormArray`. It accepts a list that matches
  /// the structure of the control, and does its best to match the values to
  /// the correct controls in the group.
  ///
  /// It accepts both super-sets and sub-sets of the array without throwing
  /// an error. A null value is ignored.
  @override
  void patchValue(List<Object?>? value, {bool onlySelf = false, bool emitEvent = true}) {
    // Even though the `value` argument type doesn't allow `null` values in
    // Angular, `patchValue` can be called recursively and inner data
    // structures might have these values, so we just ignore such cases when
    // a field containing FormArray instance receives `null` as a value.
    if (value == null) return;
    for (var index = 0; index < value.length; index++) {
      final control = _atOrNull(index);
      if (control != null) {
        control.patchValue(value[index], onlySelf: true, emitEvent: emitEvent);
      }
    }
    updateValueAndValidity(onlySelf: onlySelf, emitEvent: emitEvent);
  }

  /// Resets the `FormArray` and all descendants are marked `pristine` and
  /// `untouched`, and the value of all descendants to null or null maps.
  ///
  /// You reset to a specific form state by passing in a list of states that
  /// matches the structure of the control. The state is a standalone value
  /// or a [FormControlState] with both a value and a disabled status. A
  /// missing index resets that child to its default; `value: null` resets
  /// every child to null.
  @override
  void reset({
    Object? value = _undefined,
    bool onlySelf = false,
    bool emitEvent = true,
    bool overwriteDefaultValue = false,
  }) {
    final list = identical(value, _undefined) ? const <Object?>[] : value as List<Object?>?;
    forEachChild((control, index) {
      final i = index as int;
      control.reset(
        value: list == null ? null : (i < list.length ? list[i] : _undefined),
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

  /// The aggregate value of the array, including any disabled controls.
  ///
  /// Reports all values regardless of disabled status.
  @override
  List<Object?> getRawValue() => [for (final control in controls) control.getRawValue()];

  /// Remove all controls in the `FormArray`.
  void clear({bool emitEvent = true}) {
    if (controls.isEmpty) return;
    forEachChild((control, _) => control.registerOnCollectionChange(AbstractControl._noop));
    controls.clear();
    updateValueAndValidity(emitEvent: emitEvent);
  }

  /// Adjusts a negative index by summing it with the length of the array.
  /// For very negative indices, the result may remain negative.
  int _adjustIndex(int index) => index < 0 ? index + length : index;

  /// `Array.prototype.splice` start index normalisation.
  int _spliceStart(int index) {
    final len = controls.length;
    if (index < 0) return index + len < 0 ? 0 : index + len;
    return index > len ? len : index;
  }

  @override
  bool syncPendingControls() {
    var subtreeUpdated = false;
    for (var i = 0; i < controls.length; i++) {
      if (controls[i].syncPendingControls()) subtreeUpdated = true;
    }
    if (subtreeUpdated) updateValueAndValidity(onlySelf: true);
    return subtreeUpdated;
  }

  @override
  void forEachChild(void Function(AbstractControl<Object?> control, Object key) cb) {
    // `Array.prototype.forEach` visits indexes up to the initial length and
    // reads the live array.
    final len = controls.length;
    for (var i = 0; i < len && i < controls.length; i++) {
      cb(controls[i], i);
    }
  }

  @override
  void updateValue() {
    final arrayDisabled = disabled;
    _value = [
      for (final control in controls)
        if (control.enabled || arrayDisabled) control.value,
    ];
  }

  @override
  bool anyControls(bool Function(AbstractControl<Object?> control) condition) {
    for (final control in controls) {
      if (control.enabled && condition(control)) return true;
    }
    return false;
  }

  void _setUpControls() {
    for (final control in controls) {
      _registerControl(control);
    }
  }

  @override
  bool allControlsDisabled() {
    for (final control in controls) {
      if (control.enabled) return false;
    }
    return controls.isNotEmpty || disabled;
  }

  void _registerControl(AbstractControl<Object?> control) {
    control.setParent(this);
    control.registerOnCollectionChange(onCollectionChange);
  }

  @override
  AbstractControl<Object?>? find(Object? name) {
    // JavaScript indexes arrays with numbers or canonical numeric strings.
    if (name is int) return _atOrNull(name);
    if (name is String) {
      final i = int.tryParse(name);
      if (i == null || i < 0 || '$i' != name) return null;
      return _atOrNull(i);
    }
    return null;
  }
}

/// UntypedFormArray is a non-strongly-typed version of [FormArray].
typedef UntypedFormArray = FormArray<AbstractControl<dynamic>>;

/// Asserts that the given control is an instance of [FormArray].
bool isFormArray(Object? control) => control is FormArray;
