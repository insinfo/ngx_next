// Port of angular/packages/forms/signals/src/directive/form_field.ts,
// control_native.ts, control_cva.ts and control_custom.ts.
//
// Angular binds `[formField]` through compiler support
// (`ɵControlDirectiveHost`, `ɵngControlCreate`/`ɵngControlUpdate`): the
// compiler tells the directive whether the host is a native control, a
// custom control (`FormValueControl`/`FormCheckboxControl`), a
// ControlValueAccessor or a pass-through, and calls the update hook during
// the template update pass. This directive implements those hooks
// ([FormField.ngControlCreate]/[FormField.ngControlUpdate], taking the
// forms-level [ControlDirectiveHost]). ngx_next's compiler does not call
// them yet, so when no host was given by `ngOnInit` the directive binds
// itself with a fallback host:
//  * ControlValueAccessor hosts (`NG_VALUE_ACCESSOR` on the element, or an
//    accessor set on the injected `NgControl`) and native
//    `<input>`/`<select>`/`<textarea>` hosts are bound through the
//    [Renderer] and DOM events (platform-neutral);
//  * the update pass runs in an effect instead of the template update pass;
//  * every other host is treated as a pass-through.
//
// TODO(forms): the compiler must implement `ControlDirectiveHost` for
// `[formField]` and call `ngControlCreate`/`ngControlUpdate`: custom
// controls (FormUiControl components on the host), pass-through detection
// (INVALID_FIELD_DIRECTIVE_HOST for other hosts) and `setInputOnDirectives`
// (field state forwarded to the inputs of the host's directives) need it.
import '../../../core/authoring.dart';
import '../../../core/di/injector.dart';
import '../../../core/metadata.dart';
import '../../../core/render/renderer.dart';
import '../../../core/signals/signals.dart';
import '../../../core/view/view.dart' show ElementRef;
import '../../directives/control_directive_host.dart';
import '../../directives/control_value_accessor.dart';
import '../../directives/ng_control.dart';
import '../../directives/shared.dart' show selectValueAccessor;
import '../../directives/validators.dart' show Validator, ValidatorFn;
import '../../validators.dart' show NG_VALIDATORS, Validators;
import '../api/control.dart';
import '../api/di.dart';
import '../api/rules/validation/validation_errors.dart';
import '../api/transformed_value.dart';
import '../api/types.dart';
import '../compat/validation_errors.dart';
import '../controls/interop_ng_control.dart';
import '../errors.dart';
import '../field/node.dart';
import '../util/array.dart';
import '../util/parser.dart';
import 'bindings.dart';
import 'native.dart';

/// Token of the `[formField]` directive on an element (Angular's
/// `FORM_FIELD`).
// ignore: constant_identifier_names
const InjectionToken<FormField> FORM_FIELD = InjectionToken<FormField>('FORM_FIELD');

/// Options of [FormField.registerAsBinding].
class FormFieldBindingOptions {
  const FormFieldBindingOptions({this.focus, this.reset});
  final void Function([FieldFocusOptions? options])? focus;
  final void Function()? reset;
}

/// Binds a field to the control on its host element:
/// `<input [formField]="f.name">`.
@Directive(
  selector: '[formField]',
  exportAs: 'formField',
  providers: [
    ExistingProvider(FORM_FIELD, FormField),
    ExistingProvider(FORM_CONTROL_INTEGRATION, FORM_FIELD),
    FactoryProvider(NgControl, interopNgControlFactory),
  ],
)
class FormField implements FormFieldBinding, FormControlIntegration, OnInit {
  FormField()
      : renderer = inject<Renderer>(Renderer),
        destroyRef = inject<DestroyRef>(DestroyRef),
        injector = inject<Injector>(Injector),
        element = inject<ElementRef<Object>>(ElementRef).nativeElement,
        _config = inject<SignalFormsConfig?>(SIGNAL_FORMS_CONFIG, optional: true),
        _controlValueAccessors = inject<Object?>(NG_VALUE_ACCESSOR, optional: true, self: true) {
    _handle = renderer.elementHandle(element);
    final tag = _handle.tagName.toUpperCase();
    nativeControl = isNativeFormElement(tag) ? NativeControlInfo.of(_handle) : null;
  }

  /// The bound field.
  final InputSignal<FieldTree<Object?>> field = input.required<FieldTree<Object?>>(alias: 'formField');

  /// The state of the bound field.
  @override
  late final Signal<FieldState<Object?>> state = computed<FieldState<Object?>>(() => field()());

  final Renderer renderer;
  final DestroyRef destroyRef;
  @override
  final Injector injector;
  @override
  final Object element;
  final SignalFormsConfig? _config;
  late final ElementHandle _handle;

  /// The `NG_VALUE_ACCESSOR`s of the host element.
  final Object? _controlValueAccessors;

  InteropNgControl? _interopNgControl;

  /// A fake `NgControl` for this form field (provided as [NgControl] to the
  /// host's directives), created lazily.
  InteropNgControl get interopNgControl => _interopNgControl ??= InteropNgControl(state.call);

  /// The `ControlValueAccessor` of the host, if any: selected among the
  /// host's `NG_VALUE_ACCESSOR`s with the logic of classic forms, or the
  /// accessor set on [interopNgControl].
  ControlValueAccessor? get controlValueAccessor {
    final accessors = _controlValueAccessors;
    if (accessors == null || (accessors is List && accessors.isEmpty)) {
      return interopNgControl.valueAccessor;
    }
    return selectValueAccessor(interopNgControl, accessors);
  }

  bool _controlCreated = false;
  void Function()? _controlUpdate;

  /// Facts about the host when it is a native form control.
  late final NativeControlInfo? nativeControl;
  bool? _elementAcceptsMinMax;

  void Function([FieldFocusOptions? options])? _focuser;
  void Function() _resetter = _noop;
  void Function(Object? value)? _parseErrorsResetCallback;
  bool _isFieldBinding = false;
  final List<EffectRef> _effects = [];

  static void _noop() {}

  /// Source of parse errors (set by the control).
  final WritableSignal<Signal<List<ValidationError>>?> parseErrorsSource = signal<Signal<List<ValidationError>>?>(null);

  @override
  late final Signal<List<ValidationError>> parseErrors = computed<List<ValidationError>>(() {
    final source = parseErrorsSource();
    if (source == null) return const [];
    final fieldTree = untracked(state.call).fieldTree;
    return [
      for (final err in source()) _withFormField(err, fieldTree),
    ];
  }, equal: (a, b) => shallowArrayEquals(a, b));

  ValidationError _withFormField(ValidationError err, FieldTree<Object?> fieldTree) {
    // Angular spreads the error into a new object; Dart errors are mutable
    // only through these internal setters, and each parse produces fresh
    // error objects.
    attachFieldTree(err, fieldTree);
    setErrorFormField(err, this);
    return err;
  }

  /// The field errors to display for this control: parse errors from other
  /// bindings of the same field are excluded.
  late final Signal<List<ValidationError>> errors = computed<List<ValidationError>>(
      () => [
            for (final err in state().errors())
              if (err.formField == null || identical(err.formField, this)) err,
          ],
      equal: (a, b) => shallowArrayEquals(a, b));

  @override
  void setParseErrors(covariant Signal<List<ValidationError>>? source) => parseErrorsSource.set(source);

  @override
  set onReset(void Function(Object? value)? callback) => _parseErrorsResetCallback = callback;
  void Function(Object? value)? get onReset => _parseErrorsResetCallback;

  @override
  bool get canFocus => _focuser != null || nativeControl != null;

  @override
  void focus([FieldFocusOptions? options]) {
    final focuser = _focuser;
    if (focuser != null) {
      focuser(options);
    } else {
      // TODO(forms): FocusOptions (preventScroll/focusVisible) need a
      // Renderer/ElementHandle API; the handle only exposes `focus()`.
      _handle.focus();
    }
  }

  @override
  void reset() {
    _resetter();
    _parseErrorsResetCallback?.call(state().value());
  }

  @override
  void ngOnInit() {
    if (_controlCreated) return;
    // No compiler-provided host: bind CVA and native hosts with a fallback
    // host, and run the update pass in an effect.
    // TODO(forms): other hosts are pass-throughs or custom controls, which
    // only a compiler-provided host can tell apart (see the file comment).
    if (controlValueAccessor == null && nativeControl == null) return;
    final host = _FallbackControlDirectiveHost(this);
    ngControlCreate(host);
    final update = _controlUpdate;
    if (update != null) _addEffect((_) => ngControlUpdate(host));
  }

  /// Control directive creation hook (Angular's `ɵngControlCreate`): binds
  /// the host control described by [host].
  void ngControlCreate(ControlDirectiveHost host) {
    _controlCreated = true;
    if (host.hasPassThrough) return;
    if (controlValueAccessor != null) {
      _controlUpdate = _cvaControlCreate(host);
    } else if (host.customControl != null) {
      _controlUpdate = _customControlCreate(host);
    } else if (nativeControl != null) {
      _controlUpdate = _nativeControlCreate(nativeControl!);
    } else {
      throw SignalFormsError(
        SignalFormsErrorCode.invalidFieldDirectiveHost,
        '${host.descriptor} is an invalid [formField] directive host. The host must be a native form control '
        "(such as <input>', '<select>', or '<textarea>') or a custom form control with a 'value' or "
        "'checked' model.",
      );
    }
  }

  /// Control directive update hook (Angular's `ɵngControlUpdate`), run on
  /// every update pass of the host.
  void ngControlUpdate(ControlDirectiveHost host) => _controlUpdate?.call();

  /// Registers this directive as the binding of its field (Angular's
  /// `registerAsBinding`).
  void registerAsBinding([FormFieldBindingOptions? options]) {
    if (_isFieldBinding) {
      throw SignalFormsError(
          SignalFormsErrorCode.bindingAlreadyRegistered, 'FormField already registered as a binding');
    }
    _isFieldBinding = true;
    _installClassBindingEffect();
    final focus = options?.focus;
    if (focus != null) _focuser = focus;
    final reset = options?.reset;
    if (reset != null) _resetter = reset;

    _addEffect((onCleanup) {
      final fieldNode = state() as FieldNode;
      final bindings = fieldNode.nodeState.formFieldBindings;
      bindings.set([...untracked(bindings.call), this]);
      onCleanup(() {
        final remaining = [
          for (final c in untracked(bindings.call))
            if (!identical(c, this)) c,
        ];
        bindings.set(remaining);
        // Once the last control is gone nothing can blur anymore: write any
        // value still waiting for a blur debounce.
        if (remaining.isEmpty && !untracked(fieldNode.structure.isOrphaned.call)) fieldNode.flushSync();
      });
    });
  }

  void _addEffect(void Function(EffectCleanupRegisterFn onCleanup) fn) {
    if (_effects.isEmpty) {
      destroyRef.onDestroy(() {
        for (final e in _effects) {
          e.destroy();
        }
        _effects.clear();
      });
    }
    _effects.add(effect(fn, manualCleanup: true));
  }

  void _installClassBindingEffect() {
    final classes = _config?.classes ?? const {};
    if (classes.isEmpty) return;
    final computations = [
      for (final e in classes.entries) (e.key, computed<bool>(() => e.value(this))),
    ];
    final bindings = <String, Object?>{};
    // TODO(forms): Angular uses `afterRenderEffect({write})`; ngx_next has no
    // after-render effects, so classes are written from a regular effect.
    _addEffect((_) {
      if ((state() as FieldNode).structure.isOrphaned()) return;
      for (final (className, computation) in computations) {
        final active = computation();
        if (bindingUpdated(bindings, className, active)) {
          if (active) {
            renderer.addClass(element, className);
          } else {
            renderer.removeClass(element, className);
          }
        }
      }
    });
  }

  /// Whether the native host accepts the DOM property bound under [key].
  bool elementAcceptsNativeProperty(String key) {
    final info = nativeControl;
    if (info == null) return false;
    switch (key) {
      case 'min':
      case 'max':
        return _elementAcceptsMinMax ??= elementAcceptsMinMax(info);
      case 'minLength':
      case 'maxLength':
        return isTextualFormElement(info);
      case 'disabled':
      case 'required':
      case 'readonly':
      case 'name':
        return true;
      default:
        return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Native controls (control_native.ts)
  // ---------------------------------------------------------------------------

  void Function() _nativeControlCreate(NativeControlInfo info) {
    final bindings = <String, Object?>{};
    DomEventTarget target = _handle;
    final parser = createParser<Object?, Object?>(
      () => state().value(),
      (rawValue) => state().controlValue.set(rawValue),
      // TODO(forms): `badInput` needs the element's `validity` (Angular's
      // InputValidityMonitor); Renderer/DomEventTarget do not expose it.
      (_) => getNativeControlValue(info, target, () => untracked(state().value.call), false),
    );
    parseErrorsSource.set(parser.errors);
    onReset = (_) {
      parser.reset();
      final value = state().value();
      bindings['controlValue'] = value;
      setNativeControlValue(renderer, element, info, value, radioValue: _handle.value);
    };

    final unlistenInput = renderer.listen(element, 'input', (event) {
      target = event.target ?? _handle;
      parser.setRawValue(null);
    });
    final unlistenBlur = renderer.listen(element, 'blur', (_) => state().markAsTouched());
    destroyRef.onDestroy(() {
      unlistenInput();
      unlistenBlur();
    });

    registerAsBinding();

    // TODO(forms): Angular re-syncs a `<select>` when its `<option>`s are
    // created, removed or change value (MutationObserver, gated on the first
    // update pass); needs a DOM mutation observation API in the Renderer.

    return () {
      final s = state();
      for (final name in controlBindingNames) {
        final value = readFieldStateBindingValue(s, name);
        if (bindingUpdated(bindings, name, value)) {
          if (elementAcceptsNativeProperty(name)) {
            setNativeDomProperty(renderer, element, name, formatDateForMinMax(name, value, info.type));
          }
        }
      }
      // The value is written after the attributes: min/max may reject it.
      final controlValue = s.controlValue();
      final controlValueChanged = bindingUpdated(bindings, 'controlValue', controlValue);
      final radioValue = info.type == 'radio' ? untracked(() => _handle.value) : null;
      final radioValueChanged = info.type == 'radio' && bindingUpdated(bindings, 'radioValue', radioValue);
      if (controlValueChanged || radioValueChanged) {
        untracked(() => setNativeControlValue(renderer, element, info, controlValue, radioValue: radioValue));
      }
    };
  }

  // ---------------------------------------------------------------------------
  // ControlValueAccessor hosts (control_cva.ts)
  // ---------------------------------------------------------------------------

  void Function() _cvaControlCreate(ControlDirectiveHost host) {
    final bindings = <String, Object?>{};

    controlValueAccessor!.registerOnChange((value) {
      // Track 'controlValue' here so that the update pass sees that the model
      // value matches the last view value, and does not write it back to the
      // accessor (CVA loopback).
      bindings['controlValue'] = value;
      state().controlValue.set(value);
    });
    controlValueAccessor!.registerOnTouched(() => state().markAsTouched());

    final legacyValidators = injector.get<List<Object?>?>(NG_VALIDATORS, optional: true, self: true);
    if (legacyValidators != null) {
      WritableSignal<int>? version;
      for (final v in legacyValidators) {
        if (v is Validator) {
          final ver = version ??= signal<int>(0);
          v.registerOnValidatorChange(() => ver.update((n) => n + 1));
        }
      }
      final validatorFns = [for (final v in legacyValidators) v is Validator ? v.validate : v as ValidatorFn];
      final mergedValidator = Validators.compose(validatorFns);
      final versionSignal = version;
      parseErrorsSource.set(computed<List<ValidationError>>(() {
        // Re-run the validators when they signal a change.
        versionSignal?.call();
        final control = interopNgControl.control;
        final errors = mergedValidator?.call(control);
        return reactiveErrorsToSignalErrors(errors, control);
      }));
    }

    registerAsBinding(FormFieldBindingOptions(reset: () {
      final value = state().value();
      bindings['controlValue'] = value;
      untracked(() => controlValueAccessor!.writeValue(value));
    }));

    return () {
      final fieldState = state();
      final controlValue = fieldState.controlValue();
      if (bindingUpdated(bindings, 'controlValue', controlValue)) {
        // The accessor may write signals: not in a reactive context.
        untracked(() => controlValueAccessor!.writeValue(controlValue));
      }

      for (final name in controlBindingNames) {
        final value = readFieldStateBindingValue(fieldState, name);
        if (bindingUpdated(bindings, name, value)) {
          final propertyWasSet =
              host.setInputOnDirectives(name, value, name == 'name' ? _isUndefinedPredicate : null);
          // Angular calls `setDisabledState` when the accessor implements it
          // and otherwise falls back to the native property; the Dart
          // `ControlValueAccessor.setDisabledState` always exists (a no-op by
          // default), so it is always called.
          if (name == 'disabled') {
            untracked(() => controlValueAccessor!.setDisabledState(value as bool));
          } else if (!propertyWasSet && elementAcceptsNativeProperty(name)) {
            // Fall back to native DOM properties.
            setNativeDomProperty(renderer, element, name, formatDateForMinMax(name, value, nativeControl!.type));
          }
        }
      }
    };
  }

  /// Writes the `name` input only on directives that do not have one.
  static bool _isUndefinedPredicate(Object? currentValue, Object directive) => currentValue == null;

  // ---------------------------------------------------------------------------
  // Custom controls (control_custom.ts)
  // ---------------------------------------------------------------------------

  void Function() _customControlCreate(ControlDirectiveHost host) {
    host.listenToCustomControlModel((value) => state().controlValue.set(value));
    host.listenToCustomControlOutput('touch', () => state().markAsTouched());

    final custom = host.customControl;
    registerAsBinding(custom is FormUiControl ? FormFieldBindingOptions(focus: custom.focus, reset: custom.reset) : null);

    final bindings = <String, Object?>{};
    return () {
      final s = state();
      // Bind the custom control model ('value' or 'checked').
      final controlValue = s.controlValue();
      if (bindingUpdated(bindings, 'controlValue', controlValue)) {
        host.setCustomControlModelInput(controlValue);
      }

      // Bind the remaining field state properties.
      for (final name in controlBindingNames) {
        final value = name == 'errors' ? errors() : readFieldStateBindingValue(s, name);
        if (bindingUpdated(bindings, name, value)) {
          host.setInputOnDirectives(name, value);
          // A native host gets the properties that are not inputs of the
          // custom control.
          if (elementAcceptsNativeProperty(name) && !host.customControlHasInput(name)) {
            setNativeDomProperty(renderer, element, name, formatDateForMinMax(name, value, nativeControl!.type));
          }
        }
      }
    };
  }
}

Object? interopNgControlFactory() => inject<FormField>(FormField).interopNgControl;

/// The host used when the compiler did not provide one: a ControlValueAccessor
/// or native control host, without pass-through or custom control.
class _FallbackControlDirectiveHost implements ControlDirectiveHost {
  _FallbackControlDirectiveHost(this._formField);

  final FormField _formField;

  @override
  String get descriptor => '<${_formField._handle.tagName.toLowerCase()}>';

  @override
  bool get hasPassThrough => false;

  @override
  Object? get customControl => null;

  @override
  Object get nativeElement => _formField.element;

  // TODO(forms): forwarding the field state to the inputs of the host's
  // directives (e.g. `[formField]` on a component with a `disabled` input)
  // needs the compiler; the fallback host reports that no input was set, so
  // native hosts get the DOM properties instead.
  @override
  bool setInputOnDirectives(String inputName, Object? value,
          [bool Function(Object? currentValue, Object directive)? writePredicate]) =>
      false;

  @override
  bool customControlHasInput(String inputName) => false;

  @override
  void listenToCustomControlModel(void Function(Object? value) listener) =>
      throw StateError('The fallback [formField] host has no custom control.');

  @override
  void listenToCustomControlOutput(String outputName, void Function() listener) =>
      throw StateError('The fallback [formField] host has no custom control.');

  @override
  void setCustomControlModelInput(Object? value) =>
      throw StateError('The fallback [formField] host has no custom control.');
}
