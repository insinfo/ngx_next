// Port of angular/packages/forms/src/directives/reactive_directives/form_control_name.ts.
import '../../../common/util/console.dart' show consoleWarn;
import '../../../core/di/injector.dart';
import '../../../core/metadata.dart';
import '../../../core/render/renderer.dart';
import '../../../core/view/view.dart' show ngDevModeEnabled;
import '../../errors.dart';
import '../../model/model.dart';
import '../../util/event_emitter.dart';
import '../../validators.dart';
import '../abstract_form_group_directive.dart';
import '../control_container.dart';
import '../../../core/view/control.dart' show ControlDirectiveHost;
import '../control_value_accessor.dart';
import '../ng_control.dart';
import '../shared.dart';
import 'abstract_form_directive.dart';
import 'form_control_directive.dart' show NG_MODEL_WITH_FORM_CONTROL_WARNING;
import 'form_group_name.dart';

const Provider controlNameBinding = ExistingProvider(NgControl, FormControlName);

/// Syncs a `FormControl` in an existing `FormGroup` to a form control
/// element by name.
///
/// ```html
/// <form [formGroup]="form">
///   <input formControlName="first">
/// </form>
/// ```
@Directive(
  selector: '[formControlName]',
  providers: [controlNameBinding, NG_CONTROL_INTEGRATION_PROVIDER],
)
class FormControlName extends NgControl implements OnChanges, OnDestroy {
  /// Must be created in the injection context of the host element.
  FormControlName()
      : this.withDependencies(
          parent: inject<ControlContainer?>(ControlContainer, optional: true, host: true, skipSelf: true),
          validators: inject<List<Object?>?>(NG_VALIDATORS, optional: true, self: true),
          asyncValidators: inject<List<Object?>?>(NG_ASYNC_VALIDATORS, optional: true, self: true),
          valueAccessors: inject<Object?>(NG_VALUE_ACCESSOR, optional: true, self: true),
          ngModelWarningConfig: inject<String?>(NG_MODEL_WITH_FORM_CONTROL_WARNING, optional: true),
          renderer: inject<Renderer?>(Renderer, optional: true),
          injector: inject<Injector?>(Injector, optional: true),
        );

  /// Creates the directive with explicit dependencies (Angular's
  /// constructor parameters).
  FormControlName.withDependencies({
    ControlContainer? parent,
    List<Object?>? validators,
    List<Object?>? asyncValidators,
    Object? valueAccessors,
    String? ngModelWarningConfig,
    Renderer? renderer,
    Injector? injector,
  })  : _ngModelWarningConfig = ngModelWarningConfig,
        super(injector, renderer, valueAccessors) {
    this.parent = parent;
    setValidators(validators);
    setAsyncValidators(asyncValidators);
  }

  final String? _ngModelWarningConfig;
  bool _added = false;

  /// Internal reference to the view model value.
  Object? viewModel;

  FormControl<Object?>? _control;

  /// Tracks the `FormControl` instance bound to the directive (null until
  /// the control is registered with the parent form).
  @override
  FormControl<Object?>? get control => _control;

  /// Tracks the name of the `FormControl` bound to the directive. The name
  /// corresponds to a key in the parent `FormGroup` or `FormArray`. Accepts
  /// a name as a string or a number. The name in the form of a string is
  /// useful for individual forms, while the numerical form allows for form
  /// controls to be bound to indices when iterating over controls in a
  /// `FormArray`.
  @Input('formControlName')
  @override
  Object? name;

  /// Triggers a warning in dev mode that this input should not be used with
  /// reactive forms.
  @Input('disabled')
  set isDisabled(Object? isDisabled) {
    if (ngDevModeEnabled) {
      consoleWarn(disabledAttrWarning);
    }
  }

  // TODO(kara): remove next 4 properties once deprecation period is over

  /// Deprecated: use reactive forms' `FormControl.setValue` instead.
  @Input('ngModel')
  Object? model;

  /// Deprecated: use `valueChanges` instead.
  @Output('ngModelChange')
  final EventEmitter<Object?> update = EventEmitter<Object?>();

  /// Static property used to track whether any ngModel warnings have been
  /// sent across all instances of FormControlName. Used to support warning
  /// config of "once".
  static final NgModelWarningFlag ngModelWarningSentOnce = NgModelWarningFlag();

  /// Instance property used to track whether an ngModel warning has been
  /// sent out for this particular FormControlName instance. Used to support
  /// warning config of "always".
  final NgModelWarningFlag ngModelWarningSent = NgModelWarningFlag();

  /// Framework-internal: links [control] (registered by the parent form)
  /// with this directive (Angular's `_setupWithForm`).
  void setupWithForm(FormControl<Object?> control, [SetDisabledStateOption? callSetDisabledState]) {
    _control = control;
    if (!isCustomControlBased) {
      valueAccessor ??= selectedValueAccessor;
      setUpControlValueAccessor(control, this, callSetDisabledState ?? setDisabledStateDefault);
    } else {
      setupCustomControl();
    }
  }

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    if (!_added) _setUpControl();
    if (isPropertyUpdated(changes, viewModel)) {
      if (ngDevModeEnabled) {
        emitNgModelWarning('formControlName', ngModelWarningSentOnce, ngModelWarningSent, _ngModelWarningConfig);
      }
      viewModel = model;
      formDirective!.updateModel(this, model);
    }
  }

  @override
  void ngOnDestroy() {
    formDirective?.removeControl(this);
  }

  /// Sets the new value for the view model and emits an `ngModelChange`
  /// event.
  @override
  void viewToModelUpdate(Object? newValue) {
    viewModel = newValue;
    update.emit(newValue);
  }

  /// Returns an array that represents the path from the top-level form to
  /// this control. Each index is the string name of the control on that
  /// level.
  @override
  List<String> get path => controlPath(name?.toString(), parent!);

  /// The top-level directive for this group if present, otherwise null.
  AbstractFormDirective? get formDirective => parent?.formDirective as AbstractFormDirective?;

  void _setUpControl() {
    if (ngDevModeEnabled) {
      _checkParentType(parent, name);
    }
    _control = formDirective!.addControl(this);
    _added = true;
  }

  @override
  void ngControlCreate(ControlDirectiveHost host) {
    super.ngControlCreate(host);
  }

  @override
  void ngControlUpdate(ControlDirectiveHost host) {
    // Ensure behavior is the same if we're not using the custom control
    // codepath.
    if (!isCustomControlBased) {
      return;
    }

    // `ngControlUpdate` runs during the template update pass, before
    // `ngOnChanges` calls `_setUpControl()` (which sets `_added = true`).
    // Resolve `control` early so `super.ngControlUpdate` can bind initial
    // state and track reactive signals, while leaving `_setUpControl()` to
    // `ngOnChanges`.
    if (_control == null) {
      final control = formDirective?.getControl(this);
      if (control == null) return;
      _control = control;
    }
    super.ngControlUpdate(host);
  }
}

void _checkParentType(ControlContainer? parent, Object? name) {
  if (parent is! FormGroupName && parent is AbstractFormGroupDirective) {
    throw ngModelGroupException();
  } else if (parent is! FormGroupName && parent is! AbstractFormDirective && parent is! FormArrayName) {
    throw controlParentException(name);
  }
}
