// Port of angular/packages/forms/signals/compat/src/signal_form_control/
// signal_form_control.ts.
//
// Dart notes:
//  * Angular's `SignalFormControl` extends `AbstractControl` and is accepted
//    by `[formControl]` because TypeScript types are erased; the Dart
//    classic directives require a `FormControl`, so this class also
//    implements [FormControl].
//  * Angular wraps the field tree in a `Proxy` so that writes through
//    `fieldTree...().value` update the classic parent synchronously
//    (`wrapFieldTreeForSyncUpdates`). Field trees are extension types here,
//    so the form's `FormFieldManager.valueWriteListener` does it instead.
//  * Angular rejects an `updateOn` smuggled into the form options
//    (`{updateOn: 'blur'} as any`); [FormOptions] has no `updateOn` in Dart,
//    so only the inherited `updateOn` of a parent is checked at runtime.
import '../../../core/di/injector.dart';
import '../../../core/signals/signals.dart';
import '../../directives/validators.dart' show ValidationErrors;
import '../../model/model.dart';
import '../../util/event_emitter.dart';
import '../api/structure.dart';
import '../api/types.dart';
import '../errors.dart';
import '../field/node.dart';
import 'compat_form.dart';
import 'validation_errors.dart';

/// A [FormControl] whose value and state come from a signal form: it can be
/// used in a classic [FormGroup]/[FormArray] or bound with `[formControl]`,
/// while its rules (validation, disabled, ...) are signal forms rules.
///
/// ```dart
/// final age = SignalFormControl<int>(0, (p) => min(p, 18));
/// final group = FormGroup({'age': age});
/// age.fieldTree().value.set(20); // group.value == {'age': 20}
/// ```
///
/// Imperative state changes that signal forms derive from rules (`disable`,
/// validators, `setErrors`, `markAsPending`) are not supported.
class SignalFormControl<T> extends AbstractControl<T> implements FormControl<T> {
  /// Creates a control holding [value], with the rules of [schema].
  SignalFormControl(T value, [SchemaFn<T>? schema, FormOptions<T>? options])
      : this._(signal<T>(value), value, schema, options);

  /// Creates a control holding [value], with [options] and no schema
  /// (Angular's `new SignalFormControl(value, options)`).
  SignalFormControl.withOptions(T value, FormOptions<T> options) : this._(signal<T>(value), value, null, options);

  SignalFormControl._(this.sourceValue, T value, SchemaFn<T>? schema, FormOptions<T>? options)
      : defaultValue = value,
        pendingValue = value,
        super(null, null) {
    final injector = options?.injector ?? inject<Injector>(Injector);
    final formOptions = FormOptions<T>(
      injector: injector,
      name: options?.name,
      submission: options?.submission,
      experimentalWebMcpTool: options?.experimentalWebMcpTool,
    );
    final rawTree = compatForm<T>(sourceValue, schema, formOptions);

    // Writes through `fieldTree...().value` update the parent synchronously
    // (Angular's `wrapFieldTreeForSyncUpdates`).
    (rawTree as FieldNode).structure.fieldManager.valueWriteListener = _onFieldValueWrite;
    fieldTree = rawTree as FieldTree<T>;
    _fieldState = fieldTree();
    _node = rawTree as FieldNode;

    final destroyRef = injector.get<DestroyRef?>(DestroyRef, optional: true);
    void addEffect(void Function() fn) {
      final ref = effect((_) => fn(), manualCleanup: true);
      destroyRef?.onDestroy(ref.destroy);
    }

    addEffect(() {
      final value = sourceValue();
      untracked(() {
        _notifyParentUnlessPending();
        _valueChanges.emit(value);
        _emitControlEvent(ValueChangeEvent<T>(value, this));
      });
    });

    addEffect(() {
      final status = this.status;
      untracked(() => _statusChanges.emit(status));
      _emitControlEvent(StatusChangeEvent(status, this));
    });

    addEffect(() {
      final isDisabled = disabled;
      untracked(() {
        for (final fn in List.of(_onDisabledChangeCallbacks)) {
          fn(isDisabled);
        }
      });
    });

    addEffect(() {
      final isTouched = _fieldState.touched();
      _emitControlEvent(TouchedChangeEvent(isTouched, this));
      final parent = this.parent;
      if (parent == null) return;
      if (!isTouched) {
        parent.markAsUntouched();
      } else {
        parent.markAsTouched();
      }
    });

    addEffect(() {
      final isDirty = _fieldState.dirty();
      _emitControlEvent(PristineChangeEvent(!isDirty, this));
      final parent = this.parent;
      if (parent == null) return;
      if (isDirty) {
        parent.markAsDirty();
      } else {
        parent.markAsPristine();
      }
    });
  }

  /// The field tree of the control's signal form.
  late final FieldTree<T> fieldTree;

  /// The model of the control's signal form.
  final WritableSignal<T> sourceValue;

  late final FieldState<T> _fieldState;
  late final FieldNode _node;

  int _pendingParentNotifications = 0;
  final List<void Function(Object? value, bool emitModelEvent)> _onChangeCallbacks = [];
  final List<void Function(bool isDisabled)> _onDisabledChangeCallbacks = [];
  final EventEmitter<T> _valueChanges = EventEmitter<T>();
  final EventEmitter<FormControlStatus> _statusChanges = EventEmitter<FormControlStatus>();

  /// The value the control is reset to when [reset] gets no value (the
  /// initial value).
  @override
  T defaultValue;

  /// Framework-internal ([FormControl] contract): the view value not yet
  /// applied. Signal form controls always update on `change`, so it is
  /// applied immediately.
  @override
  T pendingValue;

  /// Framework-internal ([FormControl] contract).
  @override
  bool pendingChange = false;

  @override
  Stream<T> get valueChanges => _valueChanges;

  @override
  Stream<FormControlStatus> get statusChanges => _statusChanges;

  @override
  T get value => sourceValue();

  @override
  ValidationErrors? get errors => signalErrorsToValidationErrors(_fieldState.errors());

  void _onFieldValueWrite() => parent?.updateValueAndValidity(sourceControl: this);

  void _emitControlEvent(ControlEvent<T> event) => untracked(() => nextEvent(event));

  @override
  void setValue(T value,
      {bool onlySelf = false,
      bool emitEvent = true,
      bool emitModelToViewChange = true,
      bool emitViewToModelChange = true}) {
    _updateValue(value, onlySelf, emitEvent, emitModelToViewChange);
  }

  @override
  void patchValue(T? value,
      {bool onlySelf = false,
      bool emitEvent = true,
      bool emitModelToViewChange = true,
      bool emitViewToModelChange = true}) {
    _updateValue(value as T, onlySelf, emitEvent, emitModelToViewChange);
  }

  void _updateValue(T value, bool onlySelf, bool emitEvent, bool emitModelToViewChange) {
    final parent = _scheduleParentUpdate(onlySelf);
    sourceValue.set(value);
    if (parent != null) _updateParentValueAndValidity(parent, emitEvent);
    if (emitModelToViewChange) {
      for (final fn in List.of(_onChangeCallbacks)) {
        fn(value, true);
      }
    }
  }

  @override
  void registerOnChange(void Function(Object? value, bool emitModelEvent) fn) => _onChangeCallbacks.add(fn);

  @override
  void unregisterOnChange(void Function(Object? value, bool emitModelEvent) fn) => _onChangeCallbacks.remove(fn);

  @override
  void registerOnDisabledChange(void Function(bool isDisabled) fn) => _onDisabledChangeCallbacks.add(fn);

  @override
  void unregisterOnDisabledChange(void Function(bool isDisabled) fn) => _onDisabledChangeCallbacks.remove(fn);

  @override
  T getRawValue() => value;

  /// Resets the control: its field becomes pristine and untouched, and its
  /// value becomes [value] (when given) or the initial value.
  ///
  /// A [FormControlState] (boxed value with a disabled state) is not
  /// supported. [overwriteDefaultValue] is ignored, as in Angular.
  @override
  void reset({
    Object? value = undefinedControlValue,
    bool onlySelf = false,
    bool emitEvent = true,
    bool overwriteDefaultValue = false,
  }) {
    if (value is FormControlState) throw _unsupportedDisableEnableError();
    final omitted = identical(value, undefinedControlValue);
    final resetValue = omitted || value == null ? defaultValue : value as T;
    _fieldState.reset(resetValue);
    // Angular resets through the wrapped field state, whose value write
    // updates the parent synchronously.
    _onFieldValueWrite();

    if (!omitted) {
      _updateValue(value as T, onlySelf, emitEvent, true);
    } else if (!onlySelf) {
      final parent = this.parent;
      if (parent != null) _updateParentValueAndValidity(parent, emitEvent);
    }

    if (emitEvent) _emitControlEvent(FormResetEvent(this));
  }

  AbstractControl<Object?>? _scheduleParentUpdate(bool onlySelf) {
    final parent = onlySelf ? null : this.parent;
    if (onlySelf || parent != null) _pendingParentNotifications++;
    return parent;
  }

  void _notifyParentUnlessPending() {
    if (_pendingParentNotifications > 0) {
      _pendingParentNotifications--;
      return;
    }
    final parent = this.parent;
    if (parent != null) _updateParentValueAndValidity(parent);
  }

  void _updateParentValueAndValidity(AbstractControl<Object?> parent, [bool emitEvent = true]) {
    parent.updateValueAndValidity(emitEvent: emitEvent, sourceControl: this);
  }

  @override
  FormControlStatus get status {
    if (_fieldState.disabled()) return FormControlStatus.disabled;
    if (_fieldState.valid()) return FormControlStatus.valid;
    if (_fieldState.invalid()) return FormControlStatus.invalid;
    return FormControlStatus.pending;
  }

  @override
  bool get valid => _fieldState.valid();

  @override
  bool get invalid => _fieldState.invalid();

  @override
  bool get pending => _fieldState.pending();

  @override
  bool get disabled => _fieldState.disabled();

  @override
  bool get enabled => !disabled;

  @override
  bool get dirty => _fieldState.dirty();

  set dirty(bool value) =>
      throw _unsupportedFeatureError('Setting dirty directly is not supported. Instead use markAsDirty().');

  @override
  bool get pristine => !dirty;

  set pristine(bool value) =>
      throw _unsupportedFeatureError('Setting pristine directly is not supported. Instead use reset().');

  @override
  bool get touched => _fieldState.touched();

  set touched(bool value) => throw _unsupportedFeatureError(
      'Setting touched directly is not supported. Instead use markAsTouched() or reset().');

  @override
  bool get untouched => !touched;

  set untouched(bool value) =>
      throw _unsupportedFeatureError('Setting untouched directly is not supported. Instead use reset().');

  // The reactive views of the state read by the classic directives
  // (`NgControlStatus`, `NgControl`); Angular's directives read the getters
  // above, which track the field signals.
  @override
  late final Signal<FormControlStatus> statusSignal = computed<FormControlStatus>(() => status);

  @override
  late final Signal<ValidationErrors?> errorsSignal = computed<ValidationErrors?>(() => errors);

  @override
  late final Signal<bool> pristineSignal = computed<bool>(() => pristine);

  @override
  late final Signal<bool> touchedSignal = computed<bool>(() => touched);

  @override
  Signal<bool> get hasRequiredSignal => _node.required;

  @override
  void markAsTouched({bool onlySelf = false, bool emitEvent = true, AbstractControl<Object?>? sourceControl}) {
    _fieldState.markAsTouched();
    _propagateToParent(onlySelf, (parent) => parent.markAsTouched(emitEvent: emitEvent));
  }

  @override
  void markAsDirty({bool onlySelf = false, bool emitEvent = true, AbstractControl<Object?>? sourceControl}) {
    _fieldState.markAsDirty();
    _propagateToParent(onlySelf, (parent) => parent.markAsDirty(emitEvent: emitEvent));
  }

  @override
  void markAsPristine({bool onlySelf = false, bool emitEvent = true, AbstractControl<Object?>? sourceControl}) {
    _node.markAsPristine();
    _propagateToParent(onlySelf, (parent) => parent.markAsPristine(emitEvent: emitEvent));
  }

  @override
  void markAsUntouched({bool onlySelf = false, bool emitEvent = true, AbstractControl<Object?>? sourceControl}) {
    _node.markAsUntouched();
    _propagateToParent(onlySelf, (parent) => parent.markAsUntouched(emitEvent: emitEvent));
  }

  void _propagateToParent(bool onlySelf, void Function(AbstractControl<Object?> parent) fn) {
    final parent = this.parent;
    if (parent != null && !onlySelf) fn(parent);
  }

  @override
  void setParent(AbstractControl<Object?>? parent) {
    super.setParent(parent);
    if (parent != null && parent.updateOn != FormHooks.change) {
      throw _unsupportedUpdateOnError(parent.updateOn.value, isInherited: true);
    }
  }

  @override
  FormHooks get updateOn => FormHooks.change;

  /// A no-op: the value and validity of a signal form are always up to date.
  @override
  void updateValueAndValidity({bool onlySelf = false, bool emitEvent = true, AbstractControl<Object?>? sourceControl}) {}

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

  @override
  void disable({bool onlySelf = false, bool emitEvent = true, AbstractControl<Object?>? sourceControl}) =>
      throw _unsupportedDisableEnableError();

  @override
  void enable({bool onlySelf = false, bool emitEvent = true}) => throw _unsupportedDisableEnableError();

  @override
  void setValidators(Object? validators) => throw _unsupportedValidatorsError();

  @override
  void setAsyncValidators(Object? validators) => throw _unsupportedValidatorsError();

  @override
  void addValidators(Object validators) => throw _unsupportedValidatorsError();

  @override
  void addAsyncValidators(Object validators) => throw _unsupportedValidatorsError();

  @override
  void removeValidators(Object validators) => throw _unsupportedValidatorsError();

  @override
  void removeAsyncValidators(Object validators) => throw _unsupportedValidatorsError();

  @override
  void clearValidators() => throw _unsupportedValidatorsError();

  @override
  void clearAsyncValidators() => throw _unsupportedValidatorsError();

  @override
  void setErrors(ValidationErrors? errors, {bool emitEvent = true, bool shouldHaveEmitted = false}) =>
      throw _unsupportedFeatureError('Imperatively setting errors is not supported in signal forms. '
          'Errors are derived from validation rules.');

  @override
  void markAsPending({bool onlySelf = false, bool emitEvent = true, AbstractControl<Object?>? sourceControl}) =>
      throw _unsupportedFeatureError('Imperatively marking as pending is not supported in signal forms. '
          'Pending state is derived from async validation status.');
}

SignalFormsError _unsupportedFeatureError(String message) =>
    SignalFormsError(SignalFormsErrorCode.unsupportedFeature, message);

SignalFormsError _unsupportedDisableEnableError() => _unsupportedFeatureError(
    'Imperatively changing enabled/disabled status in form control is not supported in signal forms. '
    'Instead use a "disabled" rule to derive the disabled status from a signal.');

SignalFormsError _unsupportedValidatorsError() => _unsupportedFeatureError(
    'Dynamically adding and removing validators is not supported in signal forms. '
    'Instead use the "applyWhen" rule to conditionally apply validators based on a signal.');

SignalFormsError _unsupportedUpdateOnError(String updateOn, {bool isInherited = false}) {
  final source = isInherited ? ' inherited from its parent' : '';
  return _unsupportedFeatureError('SignalFormControl does not support the "updateOn: \'$updateOn\'" option$source. ');
}
