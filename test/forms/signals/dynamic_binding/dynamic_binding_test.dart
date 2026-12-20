// Port of angular/packages/forms/signals/test/web/dynamic_binding.spec.ts, of
// the "field bindings" cases of form_field.spec.ts and of the `formField` case
// of core/test/acceptance/create_component_spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/forms/signals/directive/form_field.ngx.dart' show FormFieldNgDef;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  ComponentRef<C> create<C>(ComponentDef<C> component, FieldTree<Object?> Function() field) =>
      createComponent(component, environmentInjector: TestBed.inject<EnvironmentInjector>(EnvironmentInjector), directives: [
        DirectiveWithBindings(FormFieldNgDef, [inputBinding('formField', field)]),
      ]);

  Future<ApplicationRef> render(ComponentRef<Object?> ref) async {
    final app = TestBed.inject<ApplicationRef>(ApplicationRef)..attachView(ref.hostView);
    await app.whenStable();
    return app;
  }

  FieldTree<T> formOf<T>(T value, [SchemaFn<T>? schema]) =>
      TestBed.runInInjectionContext(() => form<T>(signal(value), schema));

  group('createComponent', () {
    test('synchronizes the value of a FormValueControl', () async {
      final control = formOf('initial value');
      final ref = create(CustomInputNgDef, () => control);
      final app = await render(ref);
      expect(control().formFieldBindings(), hasLength(1));
      expect(ref.instance.value(), 'initial value');

      control().value.set('new value');
      await app.whenStable();
      expect(ref.instance.value(), 'new value');

      ref.instance.value.set('from component');
      await app.whenStable();
      expect(control().value(), 'from component');
    });

    test('synchronizes the properties of a FormValueControl', () async {
      final isDisabled = signal(false);
      final control = formOf<String>('initial value', (p) => disabled(p, when: (_) => isDisabled()));
      final ref = create(CustomInputNgDef, () => control);
      final app = await render(ref);
      expect(control().formFieldBindings(), hasLength(1));
      expect(ref.instance.disabled(), isFalse);

      isDisabled.set(true);
      await app.whenStable();
      expect(ref.instance.disabled(), isTrue);
    });

    test('synchronizes the value of a FormCheckboxControl', () async {
      final control = formOf(true);
      final ref = create(CustomCheckboxNgDef, () => control);
      final app = await render(ref);
      expect(control().formFieldBindings(), hasLength(1));
      expect(ref.instance.checked(), isTrue);

      control().value.set(false);
      await app.whenStable();
      expect(ref.instance.checked(), isFalse);

      ref.instance.checked.set(true);
      await app.whenStable();
      expect(control().value(), isTrue);
    });

    test('synchronizes the properties of a FormCheckboxControl', () async {
      final isRequired = signal(false);
      final control = formOf<bool>(true, (p) => required(p, when: (_) => isRequired()));
      final ref = create(CustomCheckboxNgDef, () => control);
      final app = await render(ref);
      expect(control().formFieldBindings(), hasLength(1));
      expect(ref.instance.required(), isFalse);

      isRequired.set(true);
      await app.whenStable();
      expect(ref.instance.required(), isTrue);
    });

    test('synchronizes a model exposed by a host directive', () async {
      final control = formOf('initial');
      final ref = create(StateControlNgDef, () => control);
      final app = await render(ref);
      expect(ref.instance.dir.state(), 'initial');

      ref.instance.dir.state.set('typed');
      await app.whenStable();
      expect(control().value(), 'typed');
    });

    test('a component with a formField input is not a control', () async {
      final control = formOf('initial value');
      final ref = create(ComplexControlNgDef, () => control);
      await render(ref);
      expect(control().formFieldBindings(), isEmpty);
    });

    test('throws for a host that is not a control', () {
      final control = formOf('initial value');
      expect(
          () => create(InvalidFieldHostNgDef, () => control),
          throwsA(predicate((e) => '$e'
              .contains(RegExp(r'Component InvalidFieldHost(.*) is an invalid \[formField\] directive host\.')))));
    });

    test('formField is a plain input without a control directive', () {
      final value = signal('hello');
      final ref = createComponent(PlainInputNgDef,
          environmentInjector: TestBed.inject<EnvironmentInjector>(EnvironmentInjector),
          bindings: [inputBinding('formField', value.call)])
        ..changeDetectorRef.detectChanges();
      expect(ref.instance.formField, 'hello');

      value.set('goodbye');
      ref.changeDetectorRef.detectChanges();
      expect(ref.instance.formField, 'goodbye');
    });
  });

  group('field bindings', () {
    ComponentFixture<StringControl> bind(FieldTree<Object?> Function() field) {
      final fixture =
          TestBed.createComponent(StringControlNgDef, bindings: [inputBinding('formField', field)]);
      TestBed.tick();
      return fixture;
    }

    test('follow the creation and destruction of the bound controls', () {
      final f = formOf('');
      expect(f().formFieldBindings(), isEmpty);
      final first = bind(() => f);
      expect(f().formFieldBindings(), [first.componentInstance.fieldDirective]);
      final second = bind(() => f);
      expect(f().formFieldBindings(),
          [first.componentInstance.fieldDirective, second.componentInstance.fieldDirective]);

      first.destroy();
      TestBed.tick();
      expect(f().formFieldBindings(), [second.componentInstance.fieldDirective]);
    });

    test('follow the bound field', () {
      final f1 = formOf('one'), f2 = formOf('two');
      final field = signal(f1);
      final fixture = bind(field.call);
      expect(f1().formFieldBindings(), [fixture.componentInstance.fieldDirective]);
      expect(f2().formFieldBindings(), isEmpty);
      expect(fixture.componentInstance.value(), 'one');

      field.set(f2);
      TestBed.tick();
      expect(f1().formFieldBindings(), isEmpty);
      expect(f2().formFieldBindings(), [fixture.componentInstance.fieldDirective]);
      expect(fixture.componentInstance.value(), 'two');
    });
  });
}
