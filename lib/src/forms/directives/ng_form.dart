// Port of angular/packages/forms/src/directives/ng_form.ts.
import 'dart:async';

import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/render/renderer.dart' show DomEvent;
import '../../core/signals/signals.dart';
import '../model/model.dart';
import '../util/event_emitter.dart';
import '../validators.dart';
import 'abstract_form_group_directive.dart';
import 'control_container.dart';
import 'form_interface.dart';
import 'ng_control.dart';
import 'ng_model.dart';
import 'shared.dart';

const Provider ngFormDirectiveProvider = ExistingProvider(ControlContainer, NgForm);

/// Sentinel for an omitted argument (JavaScript `undefined`).
const Object _undefined = Object();

/// Options of [NgForm] (`[ngFormOptions]`).
class NgFormOptions {
  const NgFormOptions({this.updateOn});

  /// Converts the `ngFormOptions` input: an [NgFormOptions], a map with an
  /// `updateOn` key (`'change'`, `'blur'` or `'submit'`, or a [FormHooks]),
  /// or null.
  static NgFormOptions? from(Object? options) {
    if (options == null || options is NgFormOptions) return options as NgFormOptions?;
    if (options is Map) return NgFormOptions(updateOn: FormHooks.parse(options['updateOn']));
    throw ArgumentError.value(options, 'ngFormOptions', 'Expected NgFormOptions or a Map');
  }

  /// The default `updateOn` of the form's controls.
  final FormHooks? updateOn;
}

/// Creates a top-level `FormGroup` instance and binds it to a form to track
/// aggregate form value and validation status.
///
/// As soon as you import the `FormsModule`, this directive becomes active
/// by default on all `<form>` tags. You don't need to add a special
/// selector.
///
/// You optionally export the directive into a local template variable using
/// `ngForm` as the key (ex: `#myForm="ngForm"`). This is optional, but
/// useful. Many properties from the underlying `FormGroup` instance are
/// duplicated on the directive itself, so a reference to it gives you
/// access to the aggregate value and validity status of the form, as well
/// as user interaction properties like `dirty` and `touched`.
///
/// To register child controls with the form, use `NgModel` with a `name`
/// attribute. You may use `NgModelGroup` to create sub-groups within the
/// form.
///
/// If necessary, listen to the directive's `ngSubmit` event to be notified
/// when the user has triggered a form submission. The `ngSubmit` event
/// emits the original form submission event.
///
/// In template driven forms, all `<form>` tags are automatically tagged as
/// `NgForm`. To import the `FormsModule` but skip its usage in some forms,
/// for example, to use native HTML5 validation, add the `ngNoForm` and the
/// `<form>` tags won't create an `NgForm` directive. In reactive forms,
/// using `ngNoForm` is unnecessary because the `<form>` tags are inert. In
/// that case, you would refrain from using the `formGroup` directive.
@Directive(
  selector: 'form:not([ngNoForm]):not([formGroup]):not([formArray]),ng-form,[ngForm]',
  providers: [ngFormDirectiveProvider],
  host: {'(submit)': 'onSubmit(\$event)', '(reset)': 'onReset()'},
  exportAs: 'ngForm',
)
class NgForm extends ControlContainer implements Form, AfterViewInit {
  /// Must be created in the injection context of the host element.
  NgForm()
      : this.withValidators(
          inject<List<Object?>?>(NG_VALIDATORS, optional: true, self: true),
          inject<List<Object?>?>(NG_ASYNC_VALIDATORS, optional: true, self: true),
          inject<SetDisabledStateOption?>(CALL_SET_DISABLED_STATE, optional: true),
        );

  /// Creates a form with explicit dependencies (Angular's constructor
  /// parameters).
  NgForm.withValidators(List<Object?>? validators, List<Object?>? asyncValidators,
      [this._callSetDisabledState])
      : form = FormGroup(<String, AbstractControl<Object?>>{}, composeValidators(validators),
            composeAsyncValidators(asyncValidators));

  final SetDisabledStateOption? _callSetDisabledState;

  /// Returns whether the form submission has been triggered.
  bool get submitted => untracked(_submittedReactive.call);

  /// Framework-internal: the submitted state as a signal (Angular's
  /// `_submitted`).
  late final Signal<bool> submittedSignal = computed<bool>(() => _submittedReactive());
  final WritableSignal<bool> _submittedReactive = signal<bool>(false);

  final Set<NgModel> _directives = <NgModel>{};

  /// The `FormGroup` instance created for this form.
  FormGroup form;

  /// Event emitter for the "ngSubmit" event.
  @Output()
  final EventEmitter<Object?> ngSubmit = EventEmitter<Object?>();

  /// Tracks options for the `NgForm` instance.
  ///
  /// **updateOn**: Sets the default `updateOn` value for all child
  /// `NgModels` below it unless explicitly set by a child `NgModel` using
  /// `ngModelOptions`. Defaults to 'change'. Possible values: `'change'` |
  /// `'blur'` | `'submit'`.
  @Input('ngFormOptions')
  set options(Object? value) => _options = NgFormOptions.from(value);
  NgFormOptions? get options => _options;
  NgFormOptions? _options;

  @override
  void ngAfterViewInit() {
    _setUpdateStrategy();
  }

  /// The directive instance.
  @override
  Form get formDirective => this;

  /// The internal `FormGroup` instance.
  @override
  FormGroup get control => form;

  /// Returns an array representing the path to this group. Because this
  /// directive always lives at the top level of a form, it is always an
  /// empty array.
  @override
  List<String> get path => <String>[];

  /// Returns a map of the controls in this group.
  Map<String, AbstractControl<Object?>> get controls => form.controls;

  /// Method that sets up the control directive in this group, re-calculates
  /// its value and validity, and adds the instance to the internal list of
  /// directives.
  @override
  void addControl(NgModel dir) {
    scheduleMicrotask(() {
      final container = _findContainer(dir.path);
      dir.control = container.registerControl(dir.name, dir.control) as FormControl<Object?>;
      dir.setupWithForm(_callSetDisabledState);
      dir.control.updateValueAndValidity(emitEvent: false);
      _directives.add(dir);
    });
  }

  /// Retrieves the `FormControl` instance from the provided `NgModel`
  /// directive.
  @override
  FormControl<Object?> getControl(NgModel dir) => form.get(dir.path) as FormControl<Object?>;

  /// Removes the `NgModel` instance from the internal list of directives.
  @override
  void removeControl(NgModel dir) {
    scheduleMicrotask(() {
      final container = _findContainerOrNull(dir.path);

      container?.removeControl(dir.name);

      _directives.remove(dir);
    });
  }

  /// Framework-internal: removes the control registered by an `NgModel`
  /// under its previous [name] at [path] (Angular passes an object shaped
  /// like the directive, `{name, path}`, to `removeControl`).
  void removeControlAt(String name, List<String> path) {
    scheduleMicrotask(() {
      _findContainerOrNull(path)?.removeControl(name);
    });
  }

  /// Adds a new `NgModelGroup` directive instance to the form.
  @override
  void addFormGroup(AbstractFormGroupDirective dir) {
    scheduleMicrotask(() {
      final container = _findContainer(dir.path);
      final group = FormGroup(<String, AbstractControl<Object?>>{});
      setUpFormContainer(group, dir);
      container.registerControl(dir.name as String, group);
      group.updateValueAndValidity(emitEvent: false);
    });
  }

  /// Removes the `NgModelGroup` directive instance from the form.
  @override
  void removeFormGroup(AbstractFormGroupDirective dir) {
    scheduleMicrotask(() {
      final container = _findContainerOrNull(dir.path);
      container?.removeControl(dir.name as String);
    });
  }

  /// Retrieves the `FormGroup` for a provided `NgModelGroup` directive
  /// instance.
  ///
  /// Groups are registered asynchronously (see [addFormGroup]): until then
  /// this is null.
  @override
  FormGroup? getFormGroup(AbstractFormGroupDirective dir) => form.get(dir.path) as FormGroup?;

  /// Sets the new value for the provided `NgControl` directive.
  @override
  void updateModel(NgControl dir, Object? value) {
    scheduleMicrotask(() {
      final ctrl = form.get(dir.path) as FormControl<Object?>;
      ctrl.setValue(value);
    });
  }

  /// Sets the value for this `FormGroup`.
  void setValue(Map<String, Object?> value) {
    control.setValue(value);
  }

  /// Method called when the "submit" event is triggered on the form.
  /// Triggers the `ngSubmit` emitter to emit the "submit" event as its
  /// payload. Returns whether the default action of the event must be kept
  /// (forms with `method="dialog"`).
  bool onSubmit(Object? $event) {
    _submittedReactive.set(true);
    syncPendingControls(form, _directives);
    ngSubmit.emit($event);
    form.nextEvent(FormSubmittedEvent(control));
    // Forms with `method="dialog"` have some special behavior that won't
    // reload the page and that shouldn't be prevented.
    return isDialogFormSubmit($event);
  }

  /// Method called when the "reset" event is triggered on the form.
  void onReset() {
    resetForm();
  }

  /// Resets the form to an initial value (the controls' default values when
  /// [value] is omitted) and resets its submitted status.
  void resetForm({Object? value = _undefined}) {
    if (identical(value, _undefined)) {
      form.reset();
    } else {
      form.reset(value: value);
    }
    _submittedReactive.set(false);
  }

  void _setUpdateStrategy() {
    final updateOn = _options?.updateOn;
    if (updateOn != null) {
      form.ownUpdateOn = updateOn;
    }
  }

  FormGroup _findContainer(List<String> path) => _findContainerOrNull(path)!;

  FormGroup? _findContainerOrNull(List<String> path) {
    final parentPath = path.sublist(0, path.length - 1);
    return parentPath.isNotEmpty ? form.get(parentPath) as FormGroup? : form;
  }
}

/// Whether [event] is the submission of a `<form method="dialog">` (the
/// form's `method` IDL attribute is `dialog`).
bool isDialogFormSubmit(Object? event) {
  if (event is! DomEvent) return false;
  return event.target?.getAttribute('method')?.trim().toLowerCase() == 'dialog';
}
