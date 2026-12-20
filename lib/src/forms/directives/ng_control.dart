// Port of angular/packages/forms/src/directives/ng_control.ts.
import 'dart:async';

import '../../common/util/js.dart' show jsObjectIs;
import '../../core/di/injector.dart';
import '../../core/render/renderer.dart';
import '../../core/signals/signals.dart';
import '../../core/view/view.dart' show ChangeDetectorRef;
import '../model/model.dart';
import 'abstract_control_directive.dart';
import 'control_container.dart';
import '../../core/view/control.dart' show ControlDirective, ControlDirectiveHost;
import 'control_value_accessor.dart';
import 'native.dart';
import 'reactive_validation_error.dart';
import 'shared.dart';
import 'validators.dart';

/// The [FormControlIntegration] an [NgControl] exposes to the custom control
/// on its element.
class _NgControlIntegration implements FormControlIntegration {
  _NgControlIntegration(this._control);

  final NgControl _control;

  @override
  void setParseErrors(Signal<List<FormParseError>>? source) {
    _control.setParseErrorSource(source);
  }

  @override
  set onReset(void Function(Object? value)? callback) {
    _control.onReset = callback;
  }
}

/// Provides the [FORM_CONTROL_INTEGRATION] of the [NgControl] on the same
/// element (declared by `NgModel`, `FormControlDirective` and
/// `FormControlName`).
// ignore: constant_identifier_names
const Provider NG_CONTROL_INTEGRATION_PROVIDER =
    FactoryProvider(FORM_CONTROL_INTEGRATION, _ngControlIntegrationFactory);

FormControlIntegration _ngControlIntegrationFactory() =>
    _NgControlIntegration(inject<NgControl>(NgControl, self: true));

/// A list of teardown callbacks (Angular uses an RxJS `Subscription` as a
/// container of teardowns).
class _Teardowns {
  final List<void Function()> _fns = <void Function()>[];
  bool _closed = false;

  void add(void Function() fn) {
    if (_closed) {
      fn();
    } else {
      _fns.add(fn);
    }
  }

  void addSubscription(StreamSubscription<Object?> subscription) => add(subscription.cancel);

  void unsubscribe() {
    if (_closed) return;
    _closed = true;
    for (final fn in _fns) {
      fn();
    }
    _fns.clear();
  }
}

/// Last values bound to a custom control (avoid unnecessary updates).
class _CustomControlBindings {
  bool hasValue = false;
  Object? value;
  final Map<String, bool> flags = <String, bool>{};
  bool hasErrors = false;
  ValidationErrors? errors;
}

/// A base class that all `FormControl`-based directives extend. It binds a
/// [FormControl] object to a DOM element.
abstract class NgControl extends AbstractControlDirective implements ControlDirective {
  /// [injector], [renderer] and [rawValueAccessors] are given by subclasses
  /// (Angular's constructor parameters).
  NgControl([Injector? injector, Renderer? renderer, Object? rawValueAccessors])
      : _injector = injector,
        _renderer = renderer,
        _rawValueAccessors = rawValueAccessors {
    if (rawValueAccessors is List && rawValueAccessors.isNotEmpty) {
      try {
        valueAccessor = selectedValueAccessor;
      } catch (_) {
        // Defer error reporting (e.g. multiple CVAs) until ngOnChanges /
        // setupWithForm when inputs like `name` are bound, or skip it if
        // `ngNoCva` opts into custom controls.
      }
    }
    _injector?.get<DestroyRef?>(DestroyRef, optional: true)?.onDestroy(() {
      // `control` is only read when there is a validator to remove: the
      // required `form` input of a reactive directive may never have been
      // bound (Angular reads `undefined` there).
      if (parseErrorsValidator != null) removeParseErrorsValidator(control);
      _subscription?.unsubscribe();
    });
  }

  /// The parent form for the control (Angular's `_parent`).
  ControlContainer? parent;

  /// The name for the control (a `String`, an `int` index, or null).
  Object? name;

  /// The value accessor for the control.
  ControlValueAccessor? valueAccessor;

  /// Whether the element is a custom form control (`FormUiControl`) bound
  /// without a ControlValueAccessor.
  bool isCustomControlBased = false;

  ControlDirectiveHost? _customControlHost;
  void Function(Object? value)? _userOnReset;
  _Teardowns? _resetSubscription;

  /// Framework-internal: callback invoked with the control's value when it
  /// is reset (set through [FORM_CONTROL_INTEGRATION]).
  set onReset(void Function(Object? value)? callback) {
    _userOnReset = callback;
    _subscribeToReset(control);
  }

  void _subscribeToReset(AbstractControl<Object?>? control) {
    _resetSubscription?.unsubscribe();
    _resetSubscription = null;

    if (control != null && _userOnReset != null) {
      final teardown = _resetSubscription = _Teardowns();
      teardown.addSubscription(control.events.listen((event) {
        if (event is! FormResetEvent || !identical(this.control, control)) {
          return;
        }

        final value = control.value;
        final bindings = _customControlBindings;
        final host = _customControlHost;
        if (bindings != null && host != null) {
          // Apply the reset to the model before the callback resets the raw
          // value. A later write of the previous value must update the model
          // even if both happen before rendering.
          _discardPendingCustomValue(control);
          bindings
            ..hasValue = true
            ..value = value;
          host.setCustomControlModelInput(value);
        }
        _userOnReset?.call(value);
      }));
      _subscription?.add(teardown.unsubscribe);
    }
  }

  bool _isNativeFormElement = false;

  /// Raw `ControlValueAccessor`s retrieved from DI (the `NG_VALUE_ACCESSOR`
  /// multi-provider list).
  final Object? _rawValueAccessors;

  ControlValueAccessor? _selectedValueAccessor;

  /// The value accessor selected among the raw value accessors (null for
  /// custom-control based directives).
  ControlValueAccessor? get selectedValueAccessor {
    if (isCustomControlBased) {
      return null;
    }
    return _selectedValueAccessor ??= selectValueAccessor(this, _rawValueAccessors);
  }

  /// The callback method to update the model from the view when requested.
  void viewToModelUpdate(Object? newValue);

  /// Validator function that returns current parse errors.
  ValidatorFn? parseErrorsValidator;

  /// Renderer for setting native DOM properties.
  final Renderer? _renderer;

  /// Injector for creating effects.
  final Injector? _injector;

  RequiredValidator? _requiredValidatorViaDi;

  /// Container for any subscriptions related to the current control. This
  /// gets cleaned up and recreated when the control changes.
  _Teardowns? _subscription;

  /// Tracks last bound values to avoid unnecessary custom control updates.
  _CustomControlBindings? _customControlBindings;

  /// Last value emitted by the custom control that has not been committed
  /// to the `FormControl` yet (`updateOn: 'blur' | 'submit'`). Only
  /// meaningful while [_hasPendingCustomValue] is true.
  Object? _pendingCustomValue;
  bool _hasPendingCustomValue = false;

  /// Binds the current control to the custom control of the element.
  void setupCustomControl() {
    _subscription?.unsubscribe();

    final control = this.control;
    final cdr = _injector?.get<ChangeDetectorRef?>(ChangeDetectorRef, optional: true);
    if (control == null || cdr == null) {
      return;
    }

    // Merge the validators collected from DI (validator directives such as
    // `required` or `minlength` on the element, and any `NG_VALIDATORS`
    // provider) into the control, as `setUpControlValueAccessor` does. When
    // FormControlDirective or FormControlName lets go of the control,
    // `cleanUpControl` removes them again.
    setUpValidators(control, this);

    void markForCheck([Object? _]) => cdr.markForCheck();
    final subscription = _subscription = _Teardowns();

    subscription.add(() => _discardPendingCustomValue(control));

    if (control is FormControl<Object?>) {
      void onControlChange(Object? newValue, bool emitModelEvent) {
        _discardPendingCustomValue(control);
        if (emitModelEvent) {
          viewToModelUpdate(newValue);
        }
        markForCheck();
      }

      control.registerOnChange(onControlChange);
      subscription.add(() => control.unregisterOnChange(onControlChange));
    }

    subscription.addSubscription(control.valueChanges.listen(markForCheck));
    subscription.addSubscription(control.statusChanges.listen(markForCheck));

    _subscribeToReset(control);

    // Add parseErrors validator if present.
    final parseErrors = parseErrorsValidator;
    if (parseErrors != null) {
      control.addValidators(parseErrors);
    }
  }

  @override
  String? get controlPassThroughInput => null;

  /// Control directive creation lifecycle hook (Angular's
  /// `ɵngControlCreate`): the ngx compiler calls it once, after the
  /// directives of the element are created, with the element's
  /// [ControlDirectiveHost] (see core/view/control.dart).
  @override
  void ngControlCreate(ControlDirectiveHost host) {
    final renderer = _renderer;
    final hasNgNoCva = renderer != null && renderer.elementHandle(host.nativeElement).hasAttribute('ngNoCva');
    final raw = _rawValueAccessors;
    final hasCva = !hasNgNoCva && ((raw is List && raw.isNotEmpty) || valueAccessor != null);

    if (hasCva || host.customControl == null) {
      // This control is using the CVA pattern, so ngControlCreate is a noop.
      return;
    }

    isCustomControlBased = true;
    _customControlHost = host;
    valueAccessor = null;
    _selectedValueAccessor = null;

    // Listen to custom control value changes -> update FormControl. Note: we
    // access `control` dynamically because it may not be set yet (e.g.,
    // FormControlDirective's form input hasn't been bound).
    host.listenToCustomControlModel((value) {
      final control = this.control;
      if (control == null) {
        return;
      }

      if (control is FormControl<Object?>) {
        control
          ..pendingValue = value
          ..pendingChange = true;
      }
      control.pendingDirty = true;
      _pendingCustomValue = value;
      _hasPendingCustomValue = true;

      if (control.updateOn == FormHooks.change) {
        _updateControlFromCustom(control);
      }
    });

    // Listen to touched changes from the custom control.
    host.listenToCustomControlOutput('touch', () {
      final control = this.control;
      if (control == null) {
        return;
      }

      control.pendingTouched = true;

      if (control.updateOn == FormHooks.blur && control is FormControl<Object?> && control.pendingChange) {
        _updateControlFromCustom(control);
      }

      if (control.updateOn != FormHooks.submit) {
        control.markAsTouched();
      }
    });

    _customControlBindings = _CustomControlBindings();
    _isNativeFormElement =
        renderer != null && isNativeFormElement(renderer.elementHandle(host.nativeElement).tagName);

    for (final v in rawValidators) {
      if (v is RequiredValidator) {
        _requiredValidatorViaDi = v;
        break;
      }
    }
  }

  void _updateControlFromCustom(AbstractControl<Object?> control) {
    final value = control is FormControl<Object?> ? control.pendingValue : null;
    // Clear the pending state before `setValue` so `valueChanges` and
    // `events` subscribers don't observe a committed value that is still
    // marked as pending.
    if (control is FormControl<Object?>) control.pendingChange = false;
    _clearPendingCustomValue();
    // The custom control is the source of `value`, so it already holds it.
    // Record that before `setValue` so a `valueChanges` subscriber that
    // synchronously sets a different value is still propagated by
    // `ngControlUpdate`.
    _customControlBindings
      ?..hasValue = true
      ..value = value;
    if (control.pendingDirty) {
      control.markAsDirty();
    }
    if (control is FormControl<Object?>) {
      control.setValue(value, emitModelToViewChange: false);
    } else {
      control.setValue(value);
    }
    // Read `control.value` rather than `value` in case a `valueChanges`
    // subscriber changed it.
    viewToModelUpdate(control.value);
  }

  void _discardPendingCustomValue(AbstractControl<Object?> control) {
    if (!_hasPendingCustomValue) {
      return;
    }
    _customControlBindings
      ?..hasValue = true
      ..value = _pendingCustomValue;
    _clearPendingCustomValue();
    if (control is FormControl<Object?>) {
      control
        ..pendingValue = control.value
        ..pendingChange = false;
    }
    control.pendingDirty = false;
  }

  void _clearPendingCustomValue() {
    _pendingCustomValue = null;
    _hasPendingCustomValue = false;
  }

  /// Control directive update lifecycle hook (Angular's
  /// `ɵngControlUpdate`), run on every update pass of the element, after
  /// its input bindings.
  @override
  void ngControlUpdate(ControlDirectiveHost host) {
    if (!isCustomControlBased) {
      return;
    }

    final control = this.control;
    final bindings = _customControlBindings;
    if (control == null || bindings == null) {
      return;
    }

    // If a pending custom value was committed externally (e.g. by
    // `syncPendingControls` on form submission), update `bindings.value` to
    // what the custom control already holds.
    if (_hasPendingCustomValue && !(control is FormControl<Object?> && control.pendingChange)) {
      bindings
        ..hasValue = true
        ..value = _pendingCustomValue;
      _clearPendingCustomValue();
    }

    // Track the status and errors signals, so that this update runs again
    // when validation changes later in the same change detection pass (e.g.
    // a validator directive's `ngOnChanges` re-validating the control). The
    // `status` and `errors` getters below are untracked, and a
    // `markForCheck` from `statusChanges` does not re-run a view that is
    // already being refreshed.
    control.statusSignal();
    control.errorsSignal();

    // Bind FormControl value -> custom control.
    if (!bindings.hasValue || !jsObjectIs(bindings.value, control.value)) {
      // Overwriting the custom control discards its pending value, so clear
      // the control's pending state too. Otherwise a later blur would commit
      // the discarded value.
      _discardPendingCustomValue(control);
      bindings
        ..hasValue = true
        ..value = control.value;
      host.setCustomControlModelInput(control.value);
    }

    // Bind all status properties.
    _bindControlProperty(host, bindings, 'touched', control.touched);
    _bindControlProperty(host, bindings, 'dirty', control.dirty);
    _bindControlProperty(host, bindings, 'valid', control.valid);
    _bindControlProperty(host, bindings, 'invalid', control.invalid);
    _bindControlProperty(host, bindings, 'pending', control.pending);
    _bindControlProperty(host, bindings, 'disabled', control.disabled);

    final requiredValidator = _requiredValidatorViaDi;
    if (requiredValidator != null) {
      // The template's `required` binding reaches the custom control too, so
      // compare with the input's current value rather than the last bound
      // one. Skip the validator: its `required` input belongs to the
      // template, and its `[attr.required]` host binding covers the element.
      final required = _isRequired;
      host.setInputOnDirectives(
        'required',
        required,
        (current, directive) => !identical(directive, requiredValidator) && current != required,
      );
    } else {
      _bindControlProperty(host, bindings, 'required', _isRequired);
    }

    // Bind errors - convert Reactive Form errors to Signal Form format.
    final errorObject = control.errors;
    if (!bindings.hasErrors || !identical(bindings.errors, errorObject)) {
      bindings
        ..hasErrors = true
        ..errors = errorObject;
      final errorArray = _convertErrors(errorObject);
      host.setInputOnDirectives('errors', errorArray);
    }
  }

  /// Returns true if the control is currently considered required, false
  /// otherwise.
  ///
  /// A control is required when a `RequiredValidator` on the element is
  /// enabled or the control has `Validators.required`.
  bool get _isRequired =>
      (_requiredValidatorViaDi?.validatorEnabled ?? false) || (control?.hasRequiredSignal() ?? false);

  /// Binds a status property to the custom control, falling back to the
  /// native DOM if the custom control lacks the input.
  void _bindControlProperty(ControlDirectiveHost host, _CustomControlBindings bindings, String name, bool value) {
    if (bindings.flags[name] == value) {
      return;
    }
    bindings.flags[name] = value;

    // Try setting on the custom control first.
    final wasSet = host.setInputOnDirectives(name, value);

    // Fall back to native DOM property for 'disabled' and 'required'.
    final renderer = _renderer;
    if (_isNativeFormElement && !wasSet && (name == 'disabled' || name == 'required') && renderer != null) {
      setNativeDomProperty(renderer, host.nativeElement, name, value);
    }
  }

  /// Converts Reactive Forms errors to Signal Forms error format.
  List<ReactiveValidationError<Object?>> _convertErrors(ValidationErrors? errors) {
    if (errors == null) {
      return const <ReactiveValidationError<Object?>>[];
    }
    final control = this.control!;
    return <ReactiveValidationError<Object?>>[
      for (final entry in errors.entries)
        ReactiveValidationError<Object?>(context: entry.value, kind: entry.key, control: control),
    ];
  }

  /// Framework-internal: uses [parseErrors] (from the custom control on the
  /// element) as an extra validator of the control.
  void setParseErrorSource(Signal<List<FormParseError>>? parseErrors) {
    if (parseErrors == null) {
      return;
    }

    ValidationErrors? lastSeenErrors;
    final convertedParseErrors = computed<ValidationErrors?>(() {
      final rawErrors = parseErrors();
      if (rawErrors.isEmpty) {
        return null;
      }

      return <String, Object?>{
        for (final err in rawErrors) err.kind: err,
      };
    });

    // Create validator that returns current parse errors.
    parseErrorsValidator = (_) {
      lastSeenErrors = untracked(convertedParseErrors.call);
      return lastSeenErrors;
    };

    // Setup effect to watch parseErrors and trigger revalidation.
    void createEffect() {
      effect((_) {
        final currentErrors = convertedParseErrors();
        if (!identical(currentErrors, lastSeenErrors)) {
          lastSeenErrors = currentErrors;
          control?.updateValueAndValidity(emitEvent: false);
          _injector?.get<ChangeDetectorRef?>(ChangeDetectorRef, optional: true)?.markForCheck();
        }
      });
    }

    final injector = _injector;
    if (injector != null) {
      runInInjectionContext(injector, createEffect);
    } else {
      createEffect();
    }
  }

  /// Removes the [parseErrorsValidator] from [control].
  void removeParseErrorsValidator(AbstractControl<Object?>? control) {
    final validator = parseErrorsValidator;
    if (validator != null) {
      control?.removeValidators(validator);
      control?.updateValueAndValidity(emitEvent: false);
    }
  }
}
