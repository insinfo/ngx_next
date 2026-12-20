// Port of angular/packages/forms/signals/test/web/signal_form_control_web.spec.ts
// and compat_form.spec.ts, driven through the recording Renderer of
// form_field_test.dart (`[formField]`) and the classic directives'
// test constructors (`[formControl]`), plus tests of the `[formField]`
// control directive hooks with a compiler-like host (custom controls).
import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/metadata.dart' show SimpleChange;
import 'package:ngx_next/src/core/render/renderer.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/core/view/view.dart' show ElementRef;
import 'package:ngx_next/src/forms/signals/directive/control_dom_vm.dart' show createInputValidityMonitor;
import 'package:ngx_next/src/forms/signals/directive/input_validity_monitor.dart';
import 'package:test/test.dart';

import '../../directives/integration_test.dart' show FakeHost;
import '../form_field_test.dart' show FakeElement, FakeRenderer, bind;
import '../test_util.dart';

/// An accessor recording writes and disabled states.
class RecordingAccessor with ControlValueAccessor {
  final List<Object?> writes = [];
  final List<bool> disabledStates = [];
  void Function(Object? value)? onChange;

  @override
  void writeValue(Object? obj) => writes.add(obj);
  @override
  void registerOnChange(void Function(Object? value) fn) => onChange = fn;
  @override
  void registerOnTouched(void Function() fn) {}
  @override
  void setDisabledState(bool isDisabled) => disabledStates.add(isDisabled);
}

/// A host without custom control (e.g. a `<div>`).
class _PlainHost extends FakeHost {
  _PlainHost(super.nativeElement, {this.passThrough = false});
  final bool passThrough;
  @override
  Object? get customControl => null;
  @override
  bool get hasPassThrough => passThrough;
}

/// Creates a `[formField]` on [el] bound to [field], without running its
/// creation hooks.
FormField createFormField(FakeElement el, FieldTree<Object?> field) {
  final injector = Injector.create(providers: [
    ValueProvider(Renderer, FakeRenderer()),
    ValueProvider(ElementRef, ElementRef<Object>(el)),
    const FactoryProvider(INPUT_VALIDITY_MONITOR, createInputValidityMonitor),
  ]);
  final dir = runInInjectionContext(injector, FormField.new);
  dir.field.applyValue(field);
  return dir;
}

void main() {
  group('SignalFormControl (web)', () {
    test('binds to formField directive', () {
      final signalControl = SignalFormControl<String>('initial', null, opts());
      final FormControl<String> control = signalControl;
      final input = FakeElement('input');
      bind(input, signalControl.fieldTree);

      expect(input.value, 'initial');
      control.setValue('changed');
      tick();
      expect(input.value, 'changed');

      input.type('view');
      expect(signalControl.sourceValue(), 'view');
    });

    test('binds inside nested FormGroup', () {
      final signalControl = SignalFormControl<String>('initial', null, opts());
      final group = FormGroup({
        'inner': FormGroup({'control': signalControl}),
      });
      final input = FakeElement('input');
      bind(input, signalControl.fieldTree);

      expect(input.value, 'initial');
      expect(group.dirty, false);

      input.type('updated');
      tick();

      expect(signalControl.sourceValue(), 'updated');
      expect(group.dirty, true);
    });

    test('binds to the formControl directive', () {
      final signalControl = SignalFormControl<int>(10, (p) {
        disabled(p, when: (ctx) => ctx.value() > 15);
      }, opts());
      final accessor = RecordingAccessor();
      final dir = FormControlDirective.withDependencies(valueAccessors: [accessor]);
      dir.form = signalControl;
      dir.ngOnChanges({'form': SimpleChange(null, signalControl, true)});
      tick();

      expect(accessor.writes, [10]);
      expect(accessor.disabledStates, isNot(contains(true)));

      // View -> model.
      accessor.onChange!(12);
      expect(signalControl.value, 12);
      expect(signalControl.dirty, true);

      // Model -> view.
      signalControl.setValue(20);
      tick();
      expect(accessor.writes.last, 20);
      expect(accessor.disabledStates.last, true);
    });

    test('should unregister disabled callback when directive is destroyed', () {
      final signalControl = SignalFormControl<int>(10, (p) {
        disabled(p, when: (ctx) => ctx.value() > 15);
      }, opts());
      final accessor = RecordingAccessor();
      final dir = FormControlDirective.withDependencies(valueAccessors: [accessor]);
      dir.form = signalControl;
      dir.ngOnChanges({'form': SimpleChange(null, signalControl, true)});
      tick();
      final disabledCalls = accessor.disabledStates.length;

      dir.ngOnDestroy();

      expect(() {
        signalControl.setValue(20);
        tick();
      }, returnsNormally);
      expect(accessor.disabledStates.length, disabledCalls);
    });

    test('NgControlStatus reflects and tracks the signal form state', () {
      final signalControl = SignalFormControl<String?>(null, (p) => required(p), opts());
      final dir = FormControlDirective.withDependencies(valueAccessors: [RecordingAccessor()]);
      dir.form = signalControl;
      dir.ngOnChanges({'form': SimpleChange(null, signalControl, true)});
      final status = NgControlStatus.withControl(dir);
      final valid = computed(() => status.isValid);
      final touched = computed(() => status.isTouched);

      expect(valid(), false);
      expect(status.isInvalid, true);
      expect(status.isPristine, true);
      expect(touched(), false);

      signalControl.setValue('x');
      signalControl.markAsTouched();
      expect(valid(), true);
      expect(touched(), true);
    });
  });

  group('compatForm with [formField] directive', () {
    test('should bind compat form to input with [formField] directive', () {
      final cat = signal<Map<String, Object?>>({
        'name': FormControl<String>('pirojok-the-cat', const FormControlOptions(nonNullable: true)),
        'age': FormControl<int>(5, const FormControlOptions(nonNullable: true)),
      });
      final f = compatForm(cat, null, opts());
      final nameInput = FakeElement('input');
      final ageInput = FakeElement('input', {'type': 'number'});
      bind(nameInput, f['name']);
      bind(ageInput, f['age']);

      expect(nameInput.value, 'pirojok-the-cat');
      expect(ageInput.value, '5');
    });

    test('should bind root-level FormControl to input with [formField] directive', () {
      final cat = signal(FormControl<String>('pirojok-the-cat', const FormControlOptions(nonNullable: true)));
      final f = compatForm(cat, null, opts());
      final input = FakeElement('input');
      bind(input, f);
      expect(input.value, 'pirojok-the-cat');
    });

    test('should bind fields when FormControls are mixed with regular values', () {
      final cat = signal<Map<String, Object?>>({
        'name': FormControl<String>('fluffy', const FormControlOptions(nonNullable: true)),
        'age': 3,
        'species': 'cat',
      });
      final f = compatForm(cat, null, opts());
      final nameInput = FakeElement('input');
      final ageInput = FakeElement('input', {'type': 'number'});
      bind(nameInput, f['name']);
      bind(ageInput, f['age']);

      expect(nameInput.value, 'fluffy');
      expect(ageInput.value, '3');
      expect((f().value() as Map)['species'], 'cat');
    });

    test('writes typed values to the classic control', () {
      final name = FormControl<String>('fluffy', const FormControlOptions(nonNullable: true));
      final f = compatForm(signal<Map<String, Object?>>({'name': name}), null, opts());
      final input = FakeElement('input');
      bind(input, f['name']);

      input.type('whiskers');
      expect(name.value, 'whiskers');
      expect(f['name']().value(), 'whiskers');
    });
  });

  group('[formField] control directive hooks', () {
    test('binds a custom control through the host', () {
      final f = form(signal('a'), (p) => required(p), opts());
      final el = FakeElement('custom-control');
      final dir = createFormField(el, f);
      final host = FakeHost(el);

      dir.ngControlCreate(host);
      dir.ngControlUpdate(host);
      expect(host.modelWrites, ['a']);
      expect(host.written['touched'], false);
      expect(host.written['invalid'], false);

      host.modelListener!('');
      dir.ngControlUpdate(host);
      expect(f().value(), '');
      expect(f().dirty(), true);
      // As in Angular, the model input gets the new control value (the
      // host's model input ignores an unchanged value).
      expect(host.modelWrites, ['a', '']);
      expect(host.written['invalid'], true);
      expect((host.written['errors'] as List).map((e) => (e as ValidationError).kind), ['required']);

      host.outputListeners['touch']!();
      dir.ngControlUpdate(host);
      expect(f().touched(), true);
      expect(host.written['touched'], true);

      tick();
      expect(f().formFieldBindings().length, 1);
    });

    test('does nothing for pass-through hosts', () {
      final f = form(signal('a'), null, opts());
      final el = FakeElement('my-cmp');
      final dir = createFormField(el, f);
      dir.ngControlCreate(_PlainHost(el, passThrough: true));
      tick();
      expect(f().formFieldBindings(), isEmpty);
    });

    test('rejects invalid hosts', () {
      final f = form(signal('a'), null, opts());
      final el = FakeElement('div');
      final dir = createFormField(el, f);
      expect(
        () => dir.ngControlCreate(_PlainHost(el)),
        throwsA(isA<SignalFormsError>()
            .having((e) => e.code, 'code', SignalFormsErrorCode.invalidFieldDirectiveHost)
            .having((e) => e.message, 'message', contains('is an invalid [formField] directive host'))),
      );
    });

    test('binds a native control through the host', () {
      final f = form(signal('a'), null, opts());
      final el = FakeElement('input');
      final dir = createFormField(el, f);
      final host = _PlainHost(el);

      dir.ngControlCreate(host);
      dir.ngControlUpdate(host);
      expect(el.value, 'a');
      el.type('b');
      expect(f().value(), 'b');
    });
  });
}
