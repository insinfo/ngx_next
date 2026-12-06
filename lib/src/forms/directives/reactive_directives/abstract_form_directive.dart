// Port of angular/packages/forms/src/directives/reactive_directives/abstract_form.directive.ts.
import '../../../core/di/injector.dart';
import '../../../core/metadata.dart';
import '../../../core/signals/signals.dart';
import '../../errors.dart';
import '../../model/model.dart';
import '../../util/event_emitter.dart';
import '../../validators.dart';
import '../control_container.dart';
import '../form_interface.dart';
import '../ng_form.dart' show isDialogFormSubmit;
import '../shared.dart';
import 'form_control_name.dart';
import 'form_group_name.dart';

/// Sentinel for an omitted argument (JavaScript `undefined`).
const Object _undefined = Object();

/// Base class of [FormGroupDirective] and `FormArrayDirective`: binds an
/// existing `FormGroup` or `FormArray` to a DOM element.
abstract class AbstractFormDirective extends ControlContainer implements Form, OnChanges, OnDestroy {
  /// Must be created in the injection context of the host element.
  AbstractFormDirective()
      : this.withValidators(
          inject<List<Object?>?>(NG_VALIDATORS, optional: true, self: true),
          inject<List<Object?>?>(NG_ASYNC_VALIDATORS, optional: true, self: true),
          inject<SetDisabledStateOption?>(CALL_SET_DISABLED_STATE, optional: true),
        );

  /// Creates the directive with explicit dependencies (Angular's
  /// constructor parameters).
  AbstractFormDirective.withValidators(List<Object?>? validators, List<Object?>? asyncValidators,
      [this._callSetDisabledState]) {
    setValidators(validators);
    setAsyncValidators(asyncValidators);
  }

  final SetDisabledStateOption? _callSetDisabledState;

  /// Reports whether the form submission has been triggered.
  bool get submitted => untracked(_submittedReactive.call);

  /// Framework-internal: the submitted state as a signal (Angular's
  /// `_submitted`).
  late final Signal<bool> submittedSignal = computed<bool>(() => _submittedReactive());
  final WritableSignal<bool> _submittedReactive = signal<bool>(false);

  AbstractControl<Object?>? _oldForm;

  late final void Function() _onCollectionChange = updateDomValue;

  /// Tracks the list of added `FormControlName` instances.
  final List<FormControlName> directives = <FormControlName>[];

  /// The form model bound to this directive (null until the input is set).
  AbstractControl<Object?>? get form;

  /// Emits an event when the form submission has been triggered.
  EventEmitter<Object?> get ngSubmit;

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    onChanges(changes);
  }

  @override
  void ngOnDestroy() {
    onDestroy();
  }

  /// Handles the input changes (Angular's protected `onChanges`).
  void onChanges(Map<String, SimpleChange> changes) {
    final form = this.form;
    if (form == null) {
      throw RuntimeError(FormsErrorCode.formGroupMissingInstance, '''
formGroup expects a FormGroup instance. Please pass one in.

      Example:

      $formControlNameExample''');
    }
    if (changes.containsKey('form')) {
      _updateValidators(form);
      updateDomValue();
      _updateRegistrations(form);
      _oldForm = form;
    }
  }

  /// Cleans up the form (Angular's protected `onDestroy`).
  void onDestroy() {
    final form = this.form;
    if (form != null) {
      cleanUpValidators(form, this);

      // Currently the `onCollectionChange` callback is rewritten each time
      // the `registerOnCollectionChange` function is invoked. The
      // implication is that cleanup should happen *only* when the
      // `onCollectionChange` callback was set by this directive instance.
      // Otherwise it might cause overriding a callback of some other
      // directive instances.
      if (identical(form.onCollectionChange, _onCollectionChange)) {
        form.registerOnCollectionChange(() {});
      }
    }
  }

  /// Returns this directive's instance.
  @override
  Form get formDirective => this;

  /// Returns the form model bound to this directive.
  @override
  AbstractControl<Object?> get control;

  /// Returns an array representing the path to this group. Because this
  /// directive always lives at the top level of a form, it always an empty
  /// array.
  @override
  List<String> get path => <String>[];

  /// Method that sets up the control directive in this group, re-calculates
  /// its value and validity, and adds the instance to the internal list of
  /// directives.
  @override
  FormControl<Object?> addControl(FormControlName dir) {
    final ctrl = form!.get(dir.path);
    if (ctrl is! FormControl<Object?>) {
      throw RuntimeError(FormsErrorCode.formControlNameMissingControl, missingControlForPathError(form!, dir.path));
    }
    dir.setupWithForm(ctrl, _callSetDisabledState);
    ctrl.updateValueAndValidity(emitEvent: false);
    directives.add(dir);
    return ctrl;
  }

  /// Retrieves the `FormControl` instance from the provided
  /// `FormControlName` directive.
  @override
  FormControl<Object?>? getControl(FormControlName dir) => form!.get(dir.path) as FormControl<Object?>?;

  /// Removes the `FormControlName` instance from the internal list of
  /// directives.
  @override
  void removeControl(FormControlName dir) {
    cleanUpControl(dir.control, dir, /* validateControlPresenceOnChange */ false);
    removeListItem(directives, dir);
  }

  /// Adds a new `FormGroupName` directive instance to the form.
  @override
  void addFormGroup(covariant FormGroupName dir) {
    _setUpFormContainer(dir);
  }

  /// Performs the necessary cleanup when a `FormGroupName` directive
  /// instance is removed from the view.
  @override
  void removeFormGroup(covariant FormGroupName dir) {
    _cleanUpFormContainer(dir);
  }

  /// Retrieves the `FormGroup` for a provided `FormGroupName` directive
  /// instance.
  @override
  FormGroup? getFormGroup(covariant FormGroupName dir) => form!.get(dir.path) as FormGroup?;

  /// Retrieves the `FormArray` for a provided `FormArrayName` directive
  /// instance.
  FormArray<AbstractControl<Object?>> getFormArray(FormArrayName dir) =>
      form!.get(dir.path) as FormArray<AbstractControl<Object?>>;

  /// Performs the necessary setup when a `FormArrayName` directive instance
  /// is added to the view.
  void addFormArray(FormArrayName dir) {
    _setUpFormContainer(dir);
  }

  /// Performs the necessary cleanup when a `FormArrayName` directive
  /// instance is removed from the view.
  void removeFormArray(FormArrayName dir) {
    _cleanUpFormContainer(dir);
  }

  /// Sets the new value for the provided `FormControlName` directive.
  @override
  void updateModel(FormControlName dir, Object? value) {
    final ctrl = form!.get(dir.path) as FormControl<Object?>;
    ctrl.setValue(value);
  }

  /// Method called when the "reset" event is triggered on the form.
  void onReset() {
    resetForm();
  }

  /// Resets the form to an initial value (the controls' default values when
  /// [value] is omitted) and resets its submitted status.
  void resetForm({Object? value = _undefined, bool onlySelf = false, bool emitEvent = true}) {
    if (identical(value, _undefined)) {
      form!.reset(onlySelf: onlySelf, emitEvent: emitEvent);
    } else {
      form!.reset(value: value, onlySelf: onlySelf, emitEvent: emitEvent);
    }
    _submittedReactive.set(false);
  }

  /// Method called with the "submit" event is triggered on the form.
  /// Triggers the `ngSubmit` emitter to emit the "submit" event as its
  /// payload. Returns whether the default action of the event must be kept
  /// (forms with `method="dialog"`).
  bool onSubmit(Object? $event) {
    _submittedReactive.set(true);
    syncPendingControls(form!, directives);
    ngSubmit.emit($event);
    form!.nextEvent(FormSubmittedEvent(control));

    // Forms with `method="dialog"` have some special behavior that won't
    // reload the page and that shouldn't be prevented. Note that we need to
    // null check the `event` and the `target`, because some internal apps
    // call this method directly with the wrong arguments.
    return isDialogFormSubmit($event);
  }

  /// Framework-internal: re-links the `FormControlName` directives after the
  /// form's structure changed (Angular's `_updateDomValue`).
  void updateDomValue() {
    final form = this.form!;
    for (final dir in List<FormControlName>.of(directives)) {
      final oldCtrl = dir.control;
      final newCtrl = form.get(dir.path);
      if (!identical(oldCtrl, newCtrl)) {
        // Note: the value of the `dir.control` may not be defined, for
        // example when it's a first `FormControl` that is added to a
        // `FormGroup`/`FormArray` instance (via `addControl` call).
        cleanUpControl(oldCtrl, dir);

        // Check whether new control at the same location inside the
        // corresponding `FormGroup`/`FormArray` is an instance of
        // `FormControl` and perform control setup only if that's the case.
        // Note: we don't need to clear the list of directives
        // (`directives`) here, it would be taken care of in the
        // `removeControl` method invoked when corresponding
        // `formControlName` directive instance is being removed (invoked
        // from `FormControlName.ngOnDestroy`).
        if (newCtrl is FormControl<Object?>) {
          dir.setupWithForm(newCtrl, _callSetDisabledState);
        }
      }
    }

    form.updateTreeValidity(emitEvent: false);
  }

  void _setUpFormContainer(ControlContainer dir) {
    final ctrl = form!.get(dir.path);
    setUpFormContainer(ctrl, dir);
    // NOTE: this operation looks unnecessary in case no new validators were
    // added in `setUpFormContainer` call. Consider updating this code to
    // match the logic in `_cleanUpFormContainer` function.
    ctrl!.updateValueAndValidity(emitEvent: false);
  }

  void _cleanUpFormContainer(ControlContainer dir) {
    final ctrl = form?.get(dir.path);
    if (ctrl != null) {
      final isControlUpdated = cleanUpFormContainer(ctrl, dir);
      if (isControlUpdated) {
        // Run validity check only in case a control was updated (i.e. view
        // validators were removed) as removing view validators might cause
        // validity to change.
        ctrl.updateValueAndValidity(emitEvent: false);
      }
    }
  }

  void _updateRegistrations(AbstractControl<Object?> form) {
    form.registerOnCollectionChange(_onCollectionChange);
    _oldForm?.registerOnCollectionChange(() {});
  }

  void _updateValidators(AbstractControl<Object?> form) {
    setUpValidators(form, this);
    final oldForm = _oldForm;
    if (oldForm != null) {
      cleanUpValidators(oldForm, this);
    }
  }
}
