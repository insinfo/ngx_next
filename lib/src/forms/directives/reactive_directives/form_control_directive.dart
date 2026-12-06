// Port of angular/packages/forms/src/directives/reactive_directives/form_control_directive.ts.
import '../../../common/util/console.dart' show consoleWarn;
import '../../../core/di/injector.dart';
import '../../../core/metadata.dart';
import '../../../core/render/renderer.dart';
import '../../../core/view/view.dart' show ngDevModeEnabled;
import '../../errors.dart';
import '../../model/model.dart';
import '../../util/event_emitter.dart';
import '../../validators.dart';
import '../../../core/view/control.dart' show ControlDirectiveHost;
import '../control_value_accessor.dart';
import '../ng_control.dart';
import '../shared.dart';

/// Token to provide to turn off the ngModel warning on formControl and
/// formControlName (`'once'` (default), `'always'` or `'never'`).
// ignore: constant_identifier_names
const InjectionToken<String> NG_MODEL_WITH_FORM_CONTROL_WARNING =
    InjectionToken<String>('NgModelWithFormControlWarning');

const Provider formControlDirectiveBinding = ExistingProvider(NgControl, FormControlDirective);

/// Synchronizes a standalone `FormControl` instance to a form control
/// element.
///
/// Note that support for using the `ngModel` input property and
/// `ngModelChange` event with reactive form directives was deprecated in
/// Angular v6 and is scheduled for removal in a future version of Angular.
///
/// ```html
/// <input [formControl]="nameControl">
/// ```
@Directive(
  selector: '[formControl]',
  providers: [formControlDirectiveBinding, NG_CONTROL_INTEGRATION_PROVIDER],
  exportAs: 'ngForm',
)
class FormControlDirective extends NgControl implements OnChanges, OnDestroy {
  /// Must be created in the injection context of the host element.
  FormControlDirective()
      : this.withDependencies(
          validators: inject<List<Object?>?>(NG_VALIDATORS, optional: true, self: true),
          asyncValidators: inject<List<Object?>?>(NG_ASYNC_VALIDATORS, optional: true, self: true),
          valueAccessors: inject<Object?>(NG_VALUE_ACCESSOR, optional: true, self: true),
          ngModelWarningConfig: inject<String?>(NG_MODEL_WITH_FORM_CONTROL_WARNING, optional: true),
          callSetDisabledState: inject<SetDisabledStateOption?>(CALL_SET_DISABLED_STATE, optional: true),
          renderer: inject<Renderer?>(Renderer, optional: true),
          injector: inject<Injector?>(Injector, optional: true),
        );

  /// Creates the directive with explicit dependencies (Angular's
  /// constructor parameters).
  FormControlDirective.withDependencies({
    List<Object?>? validators,
    List<Object?>? asyncValidators,
    Object? valueAccessors,
    String? ngModelWarningConfig,
    SetDisabledStateOption? callSetDisabledState,
    Renderer? renderer,
    Injector? injector,
  })  : _ngModelWarningConfig = ngModelWarningConfig,
        _callSetDisabledState = callSetDisabledState,
        super(injector, renderer, valueAccessors) {
    setValidators(validators);
    setAsyncValidators(asyncValidators);
  }

  final String? _ngModelWarningConfig;
  final SetDisabledStateOption? _callSetDisabledState;

  /// Internal reference to the view model value.
  Object? viewModel;

  /// Tracks the `FormControl` instance bound to the directive.
  @Input('formControl')
  FormControl<Object?>? form;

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
  /// sent across all instances of FormControlDirective. Used to support
  /// warning config of "once".
  static final NgModelWarningFlag ngModelWarningSentOnce = NgModelWarningFlag();

  /// Instance property used to track whether an ngModel warning has been
  /// sent out for this particular `FormControlDirective` instance. Used to
  /// support warning config of "always".
  final NgModelWarningFlag ngModelWarningSent = NgModelWarningFlag();

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    if (_isControlChanged(changes)) {
      final previousForm = changes['form']!.previousValue as FormControl<Object?>?;
      if (previousForm != null) {
        cleanUpControl(previousForm, this, /* validateControlPresenceOnChange */ false);
        removeParseErrorsValidator(previousForm);
      }
      // Only set up CVA if not using a custom control.
      if (!isCustomControlBased) {
        // Now that we know we're not using a custom control, select the
        // value accessor.
        valueAccessor ??= selectedValueAccessor;
        setUpControlValueAccessor(form, this, _callSetDisabledState ?? setDisabledStateDefault);
      } else {
        // Set up custom control subscriptions when form changes - mark for
        // check so `ngControlUpdate` runs and syncs values/status to the
        // custom control.
        setupCustomControl();
      }
      form!.updateValueAndValidity(emitEvent: false);
    }
    if (isPropertyUpdated(changes, viewModel)) {
      if (ngDevModeEnabled) {
        emitNgModelWarning('formControl', ngModelWarningSentOnce, ngModelWarningSent, _ngModelWarningConfig);
      }
      form!.setValue(model);
      viewModel = model;
    }
  }

  @override
  void ngOnDestroy() {
    final form = this.form;
    if (form != null) {
      cleanUpControl(form, this, /* validateControlPresenceOnChange */ false);
    }
  }

  /// Returns an array that represents the path from the top-level form to
  /// this control. Each index is the string name of the control on that
  /// level.
  @override
  List<String> get path => <String>[];

  /// The `FormControl` bound to this directive.
  @override
  FormControl<Object?> get control => form!;

  /// Sets the new value for the view model and emits an `ngModelChange`
  /// event.
  @override
  void viewToModelUpdate(Object? newValue) {
    viewModel = newValue;
    update.emit(newValue);
  }

  bool _isControlChanged(Map<String, SimpleChange> changes) => changes.containsKey('form');

  @override
  void ngControlCreate(ControlDirectiveHost host) {
    super.ngControlCreate(host);
  }

  @override
  void ngControlUpdate(ControlDirectiveHost host) {
    super.ngControlUpdate(host);
  }
}
