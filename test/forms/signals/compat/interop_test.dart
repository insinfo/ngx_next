// Port of the ControlValueAccessor parts of
// angular/packages/forms/signals/test/web/interop.spec.ts that do not need a
// compiled template: `[formField]` hosts with `NG_VALUE_ACCESSOR`s (or an
// accessor set on the injected `NgControl`) are bound through the fallback
// control directive host, so the accessors are driven directly here. Plus
// unit tests of the `NgControl` provided by `[formField]`
// (`InteropNgControl`).
import 'dart:async';

import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/render/renderer.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/core/view/view.dart' show ElementRef;
import 'package:ngx_next/src/forms/signals/controls/interop_ng_control.dart';
import 'package:test/test.dart';

import '../form_field_test.dart' show FakeElement, FakeRenderer;
import '../test_util.dart';

/// A ControlValueAccessor recording writes (Angular's `CustomControl`).
class CustomControl with ControlValueAccessor {
  Object? value = '';
  int writeCount = 0;
  final WritableSignal<bool> disabled = signal(false);
  final List<Object?> writeValues = [];

  void Function(Object? value)? _onChangeFn;
  void Function()? _onTouchedFn;

  @override
  void writeValue(Object? newValue) {
    value = newValue;
    writeCount++;
    writeValues.add(newValue);
  }

  @override
  void registerOnChange(void Function(Object? value) fn) => _onChangeFn = fn;

  @override
  void registerOnTouched(void Function() fn) => _onTouchedFn = fn;

  @override
  void setDisabledState(bool isDisabled) => disabled.set(isDisabled);

  void onBlur() => _onTouchedFn?.call();

  void onInput(Object? newValue) {
    value = newValue;
    _onChangeFn?.call(newValue);
  }
}

/// An accessor that is also a legacy validator.
class LegacyControlWithValidators extends CustomControl with Validator {
  LegacyControlWithValidators(this.errors);

  final Signal<ValidationErrors?> errors;
  void Function()? validatorOnChange;

  @override
  ValidationErrors? validate(AbstractControl<Object?> control) => errors();

  @override
  void registerOnValidatorChange(void Function() fn) => validatorOnChange = fn;
}

/// An accessor without behavior (Angular's `CvaDir`).
class CvaDir with ControlValueAccessor {
  @override
  void writeValue(Object? obj) {}
  @override
  void registerOnChange(void Function(Object? value) fn) {}
  @override
  void registerOnTouched(void Function() fn) {}
  @override
  void setDisabledState(bool isDisabled) {}
}

/// Creates a `[formField]` on [el] bound to [field], with the given
/// accessors (`NG_VALUE_ACCESSOR`) and validators (`NG_VALIDATORS`).
/// [beforeInit] runs in the element's injection context, before the control
/// is created (where the host's other directives are created).
FormField bindCva(
  FakeElement el,
  FieldTree<Object?> field, {
  List<Object>? accessors,
  List<Object>? validators,
  void Function()? beforeInit,
}) {
  late final FormField dir;
  final injector = Injector.create(providers: [
    ValueProvider(Renderer, FakeRenderer()),
    ValueProvider(ElementRef, ElementRef<Object>(el)),
    if (accessors != null) ValueProvider(NG_VALUE_ACCESSOR, accessors),
    if (validators != null) ValueProvider(NG_VALIDATORS, validators),
    // `[formField]` provides its `InteropNgControl` as `NgControl`.
    FactoryProvider(NgControl, () => dir.interopNgControl),
  ]);
  dir = runInInjectionContext(injector, FormField.new);
  dir.field.applyValue(field);
  if (beforeInit != null) runInInjectionContext(injector, beforeInit);
  dir.ngOnInit();
  tick();
  return dir;
}

void main() {
  group('ControlValueAccessor', () {
    test('synchronizes value', () {
      final f = form(signal('test'), null, opts());
      final control = CustomControl();
      bindCva(FakeElement('custom-control'), f, accessors: [control]);

      // Initial state
      expect(control.value, 'test');

      // Model -> View
      f().value.set('testing');
      tick();
      expect(control.value, 'testing');

      // View -> Model
      control.onInput('typing');
      tick();
      expect(f().value(), 'typing');
    });

    test('should not write back to CVA on view change', () {
      final f = form(signal('test'), null, opts());
      final control = CustomControl();
      bindCva(FakeElement('custom-control'), f, accessors: [control]);

      expect(control.writeCount, 1); // Initial write

      control.onInput('typing');
      tick();

      expect(f().value(), 'typing');
      expect(control.writeCount, 1); // No write-back
    });

    test('propagates parse errors from legacy NG_VALIDATORS to field', () {
      final legacyErrors = signal<ValidationErrors?>(null);
      final f = form(signal('test'), null, opts());
      final control = LegacyControlWithValidators(legacyErrors);
      bindCva(FakeElement('legacy-control-with-validators'), f, accessors: [control], validators: [control]);

      expect(f().errors(), isEmpty);

      legacyErrors.set({
        'legacy-parse': {'text': 'bad'},
      });
      tick();
      expect(compatErrors(f().errors()), [
        [
          'legacy-parse',
          {'text': 'bad'},
        ],
      ]);
    });

    test('should re-evaluate parse errors when registerOnValidatorChange is called', () {
      final legacyErrors = signal<ValidationErrors?>(null);
      final f = form<String?>(signal<String?>(null), null, opts());
      final control = LegacyControlWithValidators(legacyErrors);
      bindCva(FakeElement('legacy-control-with-on-validator-change'), f, accessors: [control], validators: [control]);

      expect(f().errors(), isEmpty);

      legacyErrors.set({
        'legacy-parse': {'text': 'bad'},
      });
      tick();
      control.validatorOnChange?.call(); // Force recalculation!
      tick();

      expect(compatErrors(f().errors()), [
        [
          'legacy-parse',
          {'text': 'bad'},
        ],
      ]);
    });

    test('should support debounce', () async {
      final completer = Completer<void>();
      final f = form(signal(''), (p) => debounce(p, (FieldContext<Object?> ctx, Object abort) => completer.future),
          opts());
      final control = CustomControl();
      bindCva(FakeElement('custom-control'), f, accessors: [control]);

      control.onInput('typing');
      tick();
      expect(f().value(), '');

      completer.complete();
      await completer.future;
      await Future<void>.delayed(Duration.zero);
      expect(f().value(), 'typing');
    });

    test('should mark field dirty on changes', () {
      final f = form<String>(signal(''), null, opts());
      final control = CustomControl();
      bindCva(FakeElement('custom-control'), f, accessors: [control]);

      expect(f().dirty(), false);
      control.onInput('typing');
      tick();
      expect(f().dirty(), true);
    });

    test('should propagate touched events to field', () {
      final f = form<String>(signal('test'), null, opts());
      final control = CustomControl();
      bindCva(FakeElement('custom-control'), f, accessors: [control]);

      expect(f().touched(), false);
      control.onBlur();
      tick();
      expect(f().touched(), true);
    });

    test('should propagate disabled status from field', () {
      final enabled = signal(true);
      final f = form<String>(signal('test'), (p) => disabled(p, when: (_) => !enabled()), opts());
      final control = CustomControl();
      bindCva(FakeElement('custom-control'), f, accessors: [control]);

      expect(control.disabled(), false);

      enabled.set(false);
      tick();
      expect(control.disabled(), true);

      enabled.set(true);
      tick();
      expect(control.disabled(), false);
    });

    test("should use 'NgControl.valueAccessor' if 'NG_VALUE_ACCESSOR' was not provided", () {
      final f = form(signal('test'), null, opts());
      late final CustomControl control;
      bindCva(FakeElement('custom-control'), f, beforeInit: () {
        control = CustomControl();
        inject<NgControl>(NgControl).valueAccessor = control;
      });

      // Initial state
      expect(control.value, 'test');

      // Model -> View
      f().value.set('testing');
      tick();
      expect(control.value, 'testing');

      // View -> Model
      control.onInput('typing');
      tick();
      expect(f().value(), 'typing');
    });

    test('should not throw if the ControlValueAccessor implementation uses signals', () {
      final isDisabled = signal(false);
      final f = form(signal('test'), (p) => disabled(p, when: (_) => isDisabled()), opts());
      final control = _SignalCustomControl();
      bindCva(FakeElement('signal-custom-control'), f, accessors: [control]);

      expect(() {
        isDisabled.set(true);
        tick();
      }, returnsNormally);
      expect(control.value(), 'test');
      expect(control.disabled(), true);
    });

    test('should pick custom CVA over default CVA when both are present', () {
      final f = form<String>(signal(''), null, opts());
      final el = FakeElement('custom-control');
      final custom = CustomControl();
      final defaultAccessor = runInInjectionContext(
        Injector.create(providers: [
          ValueProvider(Renderer, FakeRenderer()),
          ValueProvider(ElementRef, ElementRef<Object>(el)),
        ]),
        DefaultValueAccessor.new,
      );
      bindCva(el, f, accessors: [defaultAccessor, custom]);

      f().value.set('updated');
      tick();
      expect(custom.writeCount, 2); // 1 initial + 1 update
    });

    test('should reflect latest written value in NgControl.value when debounce is active', () {
      final f = form(signal('initial'), (p) => debounce(p, 'blur'), opts());
      Object? ngControlValueInsideCva;
      late final NgControl ngControl;
      late final CustomControl control;
      bindCva(FakeElement('custom-control-with-debounce'), f, beforeInit: () {
        ngControl = inject<NgControl>(NgControl);
        control = CustomControl();
        ngControl.valueAccessor = control;
      });

      expect(f().value(), 'initial');

      control.onInput('updated');
      ngControlValueInsideCva = ngControl.value;

      // NgControl.value is the latest written value...
      expect(ngControlValueInsideCva, 'updated');
      // ...while the field value waits for the debounce.
      expect(f().value(), 'initial');
    });

    test('should not write stale model values back to a CVA while debounce is pending', () {
      final f = form(signal('initial'), (p) => debounce(p, 'blur'), opts());
      final control = CustomControl();
      bindCva(FakeElement('custom-control-writeback-test'), f, accessors: [control]);

      control.writeValues.clear();
      control.onInput('updated');
      tick();

      expect(control.value, 'updated');
      expect(f().value(), 'initial');
      expect(control.writeValues, isEmpty);
    });

    test('should be able to set the `name` input on a custom CVA', () {},
        skip: 'TODO(forms): forwarding field state to the inputs of the host directives '
            '(ControlDirectiveHost.setInputOnDirectives) needs the compiler.');

    group('properties', () {
      test('should bind to directive inputs', () {},
          skip: 'TODO(forms): forwarding field state to the inputs of the host directives '
              '(ControlDirectiveHost.setInputOnDirectives) needs the compiler.');

      test('disabled should not bind to native property', () {
        final isDisabled = signal(false);
        final f = form(signal(''), (p) => disabled(p, when: (_) => isDisabled()), opts());
        final input = FakeElement('input');
        bindCva(input, f, accessors: [CvaDir()]);

        expect(input.hasAttribute('disabled'), false);
        isDisabled.set(true);
        tick();
        expect(input.hasAttribute('disabled'), false);
      });

      test('name should bind to native property', () {
        final f = form(signal(''), null, opts(name: 'root'));
        final input = FakeElement('input');
        bindCva(input, f, accessors: [CvaDir()]);
        expect(input.getAttribute('name'), 'root');
      });

      test('readonly should bind to native property', () {
        final isReadonly = signal(false);
        final f = form(signal(''), (p) => readonly(p, when: (_) => isReadonly()), opts());
        final input = FakeElement('input');
        bindCva(input, f, accessors: [CvaDir()]);

        expect(input.hasAttribute('readonly'), false);
        isReadonly.set(true);
        tick();
        expect(input.hasAttribute('readonly'), true);
      });

      test('required should bind to native property', () {
        final isRequired = signal(false);
        final f = form(signal(''), (p) => required(p, when: (_) => isRequired()), opts());
        final input = FakeElement('input');
        bindCva(input, f, accessors: [CvaDir()]);

        expect(input.hasAttribute('required'), false);
        isRequired.set(true);
        tick();
        expect(input.hasAttribute('required'), true);
      });

      test('max should bind to native property', () {
        final maxValue = signal(10);
        final f = form<int>(signal(0), (p) => max(p, (_) => maxValue()), opts());
        final input = FakeElement('input', {'type': 'number'});
        bindCva(input, f, accessors: [CvaDir()]);

        expect(input.getAttribute('max'), '10');
        maxValue.set(5);
        tick();
        expect(input.getAttribute('max'), '5');
      });

      test('max should bind a Date to a native date property as a string', () {
        final maxValue = signal(DateTime.utc(2026, 1, 1));
        final f = form<DateTime>(signal(DateTime.utc(2026, 1, 15)), (p) => maxDate(p, (_) => maxValue()), opts());
        final input = FakeElement('input', {'type': 'date'});
        bindCva(input, f, accessors: [CvaDir()]);

        expect(input.getAttribute('max'), '2026-01-01');
        maxValue.set(DateTime.utc(2026, 2, 1));
        tick();
        expect(input.getAttribute('max'), '2026-02-01');
      });

      test('maxLength should bind to native property', () {
        final maxLengthValue = signal(10);
        final f = form(signal(''), (p) => maxLength(p, (_) => maxLengthValue()), opts());
        final input = FakeElement('input');
        bindCva(input, f, accessors: [CvaDir()]);

        expect(input.getAttribute('maxLength'), '10');
        maxLengthValue.set(5);
        tick();
        expect(input.getAttribute('maxLength'), '5');
      });

      test('min should bind to native property', () {
        final minValue = signal(1);
        final f = form<int>(signal(5), (p) => min(p, (_) => minValue()), opts());
        final input = FakeElement('input', {'type': 'number'});
        bindCva(input, f, accessors: [CvaDir()]);

        expect(input.getAttribute('min'), '1');
        minValue.set(2);
        tick();
        expect(input.getAttribute('min'), '2');
      });

      test('minLength should bind to native property', () {
        final minLengthValue = signal(1);
        final f = form(signal(''), (p) => minLength(p, (_) => minLengthValue()), opts());
        final input = FakeElement('input');
        bindCva(input, f, accessors: [CvaDir()]);

        expect(input.getAttribute('minLength'), '1');
        minLengthValue.set(2);
        tick();
        expect(input.getAttribute('minLength'), '2');
      });
    });

    group('reset', () {
      test('should unconditionally call writeValue on CVA during reset', () {
        final f = form(signal('initial'), null, opts());
        final control = CustomControl();
        bindCva(FakeElement('custom-control'), f, accessors: [control]);

        expect(control.value, 'initial');
        expect(control.writeCount, 1); // Initial write

        // Resetting explicitly to the same value writes.
        f().reset('initial');
        tick();
        expect(control.value, 'initial');
        expect(control.writeCount, 2);

        // Resetting without a value writes again.
        f().reset();
        tick();
        expect(control.value, 'initial');
        expect(control.writeCount, 3);
      });
    });
  });

  group('InteropNgControl', () {
    test('reflects the field state', () {
      final f = form(signal<String?>(''), (p) => required(p), opts());
      final ngControl = InteropNgControl(f.call);

      expect(ngControl.value, '');
      expect(ngControl.valid, false);
      expect(ngControl.invalid, true);
      expect(ngControl.pending, false);
      expect(ngControl.disabled, false);
      expect(ngControl.enabled, true);
      expect(ngControl.pristine, true);
      expect(ngControl.dirty, false);
      expect(ngControl.touched, false);
      expect(ngControl.untouched, true);
      expect(ngControl.status, FormControlStatus.invalid);
      expect(ngControl.errors!.keys, ['required']);

      f().controlValue.set('x');
      f().markAsTouched();
      expect(ngControl.value, 'x');
      expect(ngControl.valid, true);
      expect(ngControl.errors, isNull);
      expect(ngControl.dirty, true);
      expect(ngControl.touched, true);
      expect(ngControl.status, FormControlStatus.valid);
    });

    test('reports DISABLED for disabled fields', () {
      final f = form(signal(''), (p) => disabled(p), opts());
      expect(InteropNgControl(f.call).status, FormControlStatus.disabled);
    });

    test('recognizes Validators.required from the required state', () {
      final isRequired = signal(true);
      final f = form(signal(''), (p) => required(p, when: (_) => isRequired()), opts());
      final ngControl = InteropNgControl(f.call);

      expect(ngControl.hasValidator(Validators.required), true);
      expect(ngControl.control.hasValidator(Validators.required), true);
      expect(ngControl.hasValidator(Validators.requiredTrue), false);
      isRequired.set(false);
      expect(ngControl.hasValidator(Validators.required), false);
    });

    test('exposes a control facade', () {
      final f = form(signal(''), (p) => required(p), opts());
      final ngControl = InteropNgControl(f.call);
      final control = ngControl.control;

      expect(control.value, '');
      expect(control.status, FormControlStatus.invalid);
      expect(control.errors!.keys, ['required']);
      expect(control.statusSignal(), FormControlStatus.invalid);
      expect(control.hasRequiredSignal(), true);
      expect(() => control.updateValueAndValidity(), returnsNormally);
      expect(() => control.setValue('x'), throwsA(isA<SignalFormsError>()));
    });
  });
}

/// `[kind, context]` of compat errors.
List<List<Object?>> compatErrors(List<ValidationError> errors) => [
      for (final e in errors) [e.kind, (e as CompatValidationError).context],
    ];

/// An accessor whose state lives in signals.
class _SignalCustomControl with ControlValueAccessor {
  final WritableSignal<Object?> value = signal<Object?>('');
  final WritableSignal<bool> disabled = signal(false);

  @override
  void writeValue(Object? newValue) => value.set(newValue);
  @override
  void registerOnChange(void Function(Object? value) fn) {}
  @override
  void registerOnTouched(void Function() fn) {}
  @override
  void setDisabledState(bool isDisabled) => disabled.set(isDisabled);
}
