// Port of angular/packages/forms/src/directives/ng_model.ts.
import 'dart:async';

import '../../common/util/console.dart' show consoleWarn;
import '../../core/authoring.dart' show booleanAttribute;
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/render/renderer.dart';
import '../../core/view/view.dart' show ChangeDetectorRef, ngDevModeEnabled;
import '../errors.dart';
import '../model/model.dart';
import '../util/event_emitter.dart';
import '../validators.dart';
import 'abstract_form_group_directive.dart';
import 'control_container.dart';
import '../../core/view/control.dart' show ControlDirectiveHost;
import 'control_value_accessor.dart';
import 'ng_control.dart';
import 'ng_form.dart';
import 'ng_model_group.dart';
import 'reactive_directives/form_group_directive.dart';
import 'shared.dart';

const Provider ngModelControlBinding = ExistingProvider(NgControl, NgModel);

/// Options of [NgModel] (`[ngModelOptions]`).
class NgModelOptions {
  const NgModelOptions({this.name, this.standalone, this.updateOn});

  /// Converts the `ngModelOptions` input: an [NgModelOptions], a map with
  /// `name`, `standalone` and `updateOn` keys (`updateOn` is `'change'`,
  /// `'blur'`, `'submit'` or a [FormHooks]), or null.
  static NgModelOptions? from(Object? options) {
    if (options == null || options is NgModelOptions) return options as NgModelOptions?;
    if (options is Map) {
      return NgModelOptions(
        name: options['name'] as String?,
        standalone: options['standalone'] as bool?,
        updateOn: FormHooks.parse(options['updateOn']),
      );
    }
    throw ArgumentError.value(options, 'ngModelOptions', 'Expected NgModelOptions or a Map');
  }

  /// An alternative to setting the name attribute on the form control
  /// element.
  final String? name;

  /// When set to true, the `ngModel` will not register itself with its
  /// parent form, and acts as if it's not in the form.
  final bool? standalone;

  /// Defines the event upon which the form control value and validity
  /// update.
  final FormHooks? updateOn;
}

/// Creates a `FormControl` instance from a [domain model] and binds it to a
/// form control element.
///
/// The `FormControl` instance tracks the value, user interaction, and
/// validation status of the control and keeps the view synced with the
/// model. If used within a parent form, the directive also registers itself
/// with the form as a child control.
///
/// This directive is used by itself or as part of a larger form. Use the
/// `ngModel` selector to activate it.
///
/// It accepts a domain model as an optional `Input`. If you have a one-way
/// binding to `ngModel` with `[]` syntax, changing the domain model's value
/// in the component class sets the value in the view. If you have a two-way
/// binding with `[()]` syntax (also known as 'banana-in-a-box syntax'), the
/// value in the UI always syncs back to the domain model in your class.
///
/// To inspect the properties of the associated `FormControl` (like the
/// validity state), export the directive into a local template variable
/// using `ngModel` as the key (ex: `#myVar="ngModel"`). You can then access
/// the control using the directive's `control` property. However, the most
/// commonly used properties (like `valid` and `dirty`) also exist on the
/// control for direct access.
///
/// When using `ngModel` within `<form>` tags, you'll also need to supply a
/// `name` attribute so that the control can be registered with the parent
/// form under that name. In the context of a parent form, it's often
/// unnecessary to include one-way or two-way binding, as the parent form
/// syncs the value for you. You access its properties by exporting it into
/// a local template variable using `ngForm` such as (`#f="ngForm"`). Use
/// the variable where needed on form submission.
///
/// If you do need to populate initial values into your form, using a
/// one-way binding for `ngModel` tends to be sufficient as long as you use
/// the exported form's value rather than the domain model's value on
/// submit.
@Directive(
  selector: '[ngModel]:not([formControlName]):not([formControl])',
  providers: [ngModelControlBinding, NG_CONTROL_INTEGRATION_PROVIDER],
  exportAs: 'ngModel',
)
class NgModel extends NgControl implements OnChanges, OnDestroy {
  /// Must be created in the injection context of the host element.
  NgModel()
      : this.withDependencies(
          parent: inject<ControlContainer?>(ControlContainer, optional: true, host: true),
          validators: inject<List<Object?>?>(NG_VALIDATORS, optional: true, self: true),
          asyncValidators: inject<List<Object?>?>(NG_ASYNC_VALIDATORS, optional: true, self: true),
          valueAccessors: inject<Object?>(NG_VALUE_ACCESSOR, optional: true, self: true),
          changeDetectorRef: inject<ChangeDetectorRef?>(ChangeDetectorRef, optional: true),
          callSetDisabledState: inject<SetDisabledStateOption?>(CALL_SET_DISABLED_STATE, optional: true),
          injector: inject<Injector?>(Injector, optional: true),
          renderer: inject<Renderer?>(Renderer, optional: true),
        );

  /// Creates the directive with explicit dependencies (Angular's
  /// constructor parameters).
  NgModel.withDependencies({
    ControlContainer? parent,
    List<Object?>? validators,
    List<Object?>? asyncValidators,
    Object? valueAccessors,
    ChangeDetectorRef? changeDetectorRef,
    SetDisabledStateOption? callSetDisabledState,
    Injector? injector,
    Renderer? renderer,
  })  : _changeDetectorRef = changeDetectorRef,
        _callSetDisabledState = callSetDisabledState,
        super(injector, renderer, valueAccessors) {
    this.parent = parent;
    if (ngDevModeEnabled) {
      _ngModelInjector = injector;
    }

    setValidators(validators);
    setAsyncValidators(asyncValidators);
  }

  final ChangeDetectorRef? _changeDetectorRef;
  final SetDisabledStateOption? _callSetDisabledState;

  FormControl<Object?> _control = FormControl<Object?>(null);

  /// The `FormControl` instance tracking this directive's state.
  @override
  FormControl<Object?> get control => _control;

  /// Framework-internal: replaces the control (NgForm reuses a control
  /// already registered under the same name).
  set control(FormControl<Object?> value) => _control = value;

  /// Framework-internal: whether the directive registered its control
  /// (Angular's `_registered`).
  bool registered = false;

  Injector? _ngModelInjector;

  /// Internal reference to the view model value.
  Object? viewModel;

  /// Tracks the name bound to the directive. If a parent form exists, it
  /// uses this name as a key to retrieve this control's value.
  @Input()
  @override
  covariant String name = '';

  /// Tracks whether the control is disabled (any value: `''`, `'true'` or
  /// `true` disable it; `0` does not, to avoid a breaking change).
  @Input('disabled')
  Object? isDisabled;

  /// Tracks the value bound to this directive.
  @Input('ngModel')
  Object? model;

  /// Tracks the configuration options for this `ngModel` instance (an
  /// [NgModelOptions] or a map with `name`, `standalone` and `updateOn`
  /// keys).
  ///
  /// **name**: An alternative to setting the name attribute on the form
  /// control element.
  ///
  /// **standalone**: When set to true, the `ngModel` will not register
  /// itself with its parent form, and acts as if it's not in the form.
  ///
  /// **updateOn**: Defines the event upon which the form control value and
  /// validity update. Defaults to 'change'. Possible values: `'change'` |
  /// `'blur'` | `'submit'`.
  @Input('ngModelOptions')
  set options(Object? value) => _options = NgModelOptions.from(value);
  NgModelOptions? get options => _options;
  NgModelOptions? _options;

  /// Event emitter for producing the `ngModelChange` event after the view
  /// model updates.
  @Output('ngModelChange')
  final EventEmitter<Object?> update = EventEmitter<Object?>();

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    if (!registered && ngDevModeEnabled && parent == null && !(_options?.standalone ?? false)) {
      final parentContainer = _ngModelInjector?.get<ControlContainer?>(ControlContainer, optional: true);
      if (parentContainer != null) {
        final typeName = parentContainer is NgForm
            ? 'NgForm'
            : parentContainer is FormGroupDirective
                ? 'FormGroupDirective'
                : parentContainer is NgModelGroup
                    ? 'NgModelGroup'
                    : parentContainer.runtimeType.toString();
        consoleWarn(ngModelInChildComponentWarning(typeName));
      }
    }
    _checkForErrors();
    if (!registered || changes.containsKey('name')) {
      if (registered) {
        _checkName();
        final formDirective = this.formDirective;
        if (formDirective != null) {
          // We can't call `formDirective.removeControl(this)`, because the
          // `name` has already been changed. We also can't reset the name
          // temporarily since the logic in `removeControl` is inside a
          // microtask and it won't run immediately. We work around it by
          // removing the control at its old name and path.
          final oldName = changes['name']!.previousValue as String;
          formDirective.removeControlAt(oldName, _getPath(oldName));
        }
      }
      _setUpControl();
    }
    if (changes.containsKey('isDisabled')) {
      _updateDisabled(changes);
    }

    if (isPropertyUpdated(changes, viewModel)) {
      _updateValue(model);
      viewModel = model;
    }
  }

  @override
  void ngOnDestroy() {
    formDirective?.removeControl(this);
  }

  /// Returns an array that represents the path from the top-level form to
  /// this control. Each index is the string name of the control on that
  /// level.
  @override
  List<String> get path => _getPath(name);

  /// The top-level directive for this control if present, otherwise null.
  NgForm? get formDirective => parent?.formDirective as NgForm?;

  /// Sets the new value for the view model and emits an `ngModelChange`
  /// event.
  @override
  void viewToModelUpdate(Object? newValue) {
    viewModel = newValue;
    update.emit(newValue);
  }

  @override
  void ngControlCreate(ControlDirectiveHost host) {
    super.ngControlCreate(host);
  }

  @override
  void ngControlUpdate(ControlDirectiveHost host) {
    super.ngControlUpdate(host);
  }

  void _setUpControl() {
    _setUpdateStrategy();
    if (_isStandalone()) {
      _setUpStandalone();
    } else {
      formDirective!.addControl(this);
    }
    registered = true;
  }

  void _setUpdateStrategy() {
    final updateOn = _options?.updateOn;
    if (updateOn != null) {
      control.ownUpdateOn = updateOn;
    }
  }

  bool _isStandalone() => parent == null || (_options?.standalone ?? false);

  void _setUpStandalone() {
    if (!isCustomControlBased) {
      valueAccessor ??= selectedValueAccessor;
      setUpControlValueAccessor(control, this, _callSetDisabledState ?? setDisabledStateDefault);
    } else {
      // Custom control path - set up subscriptions for value/status sync.
      setupCustomControl();
    }
    control.updateValueAndValidity(emitEvent: false);
  }

  /// Framework-internal: links the control registered by the parent form
  /// (Angular's `_setupWithForm`).
  void setupWithForm([SetDisabledStateOption? callSetDisabledState]) {
    if (!isCustomControlBased) {
      valueAccessor ??= selectedValueAccessor;
      setUpControlValueAccessor(control, this, callSetDisabledState ?? setDisabledStateDefault);
    } else {
      setupCustomControl();
    }
  }

  void _checkForErrors() {
    if (ngDevModeEnabled && !_isStandalone()) {
      _checkParentType(parent);
    }
    _checkName();
  }

  void _checkName() {
    final optionsName = _options?.name;
    if (optionsName != null && optionsName.isNotEmpty) name = optionsName;

    if (!_isStandalone() && name.isEmpty && ngDevModeEnabled) {
      throw missingNameException();
    }
  }

  void _updateValue(Object? value) {
    scheduleMicrotask(() {
      control.setValue(value, emitViewToModelChange: false);
      _changeDetectorRef?.markForCheck();
    });
  }

  void _updateDisabled(Map<String, SimpleChange> changes) {
    final disabledValue = changes['isDisabled']!.currentValue;
    // checking for 0 to avoid breaking change
    final isDisabled = disabledValue != 0 && booleanAttribute(disabledValue);

    scheduleMicrotask(() {
      if (isDisabled && !control.disabled) {
        control.disable();
      } else if (!isDisabled && control.disabled) {
        control.enable();
      }

      _changeDetectorRef?.markForCheck();
    });
  }

  List<String> _getPath(String controlName) {
    final parent = this.parent;
    return parent != null ? controlPath(controlName, parent) : <String>[controlName];
  }
}

void _checkParentType(ControlContainer? parent) {
  if (parent is! NgModelGroup && parent is AbstractFormGroupDirective) {
    throw formGroupNameException();
  } else if (parent is! NgModelGroup && parent is! NgForm) {
    throw modelParentException();
  }
}
