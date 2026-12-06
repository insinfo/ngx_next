// Patterns of the AngularDart applications migrating to the forms
// compatibility layer (template-driven `<form>`s with `ngControl` +
// `[(ngModel)]`, standalone `[(ngModel)]`, custom value accessors built on
// the `TouchHandler`/`ChangeHandler` mixins, `[ngValue]` selects,
// `RadioButtonState` radios, checkboxes, length validators, custom
// `ngValidators` providers and `NgFormModel` + `ControlGroup`), imported
// through the compat entrypoints the applications use after the import
// rewrite.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/compat/ngforms/ngforms.dart';
// The applications import these names with `show`; the generated part
// re-imports the library and would trip `unused_shown_name`.
import 'package:ngx_next/compat/ngx_forms/src/directives/control_value_accessor.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'app_patterns_test.ngx.dart';
import 'util.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('template-driven form with ngControl + [(ngModel)]', () {
    late ComponentFixture<PersonFormComponent> fixture;

    setUp(() async {
      fixture = await create(PersonFormComponentNgDef);
    });

    NgForm form() => fixture.componentInstance.form!;

    test('registers every control under its ngControl name', () {
      expect(form().controls!.keys, unorderedEquals(['name', 'age', 'kind', 'active', 'female', 'male', 'document']));
      expect(form().value!['name'], '');
      expect(form().value!['kind'], fixture.componentInstance.kinds[1]);
      expect(form().value!['active'], isTrue);
    });

    test('validates required, minlength, maxlength and a custom validator', () async {
      expect(form().valid, isFalse);
      expect(form().form!.hasError('required', ['name']), isTrue);

      final name = query(fixture, '#name');
      await update(fixture, (_) {
        name.value = 'Ana';
        dispatch(name, 'input');
      });
      expect(fixture.componentInstance.person.name, 'Ana');
      expect(form().form!.hasError('minlength', ['name']), isTrue);
      expect(form().form!.getError('minlength', ['name']), {'requiredLength': 4, 'actualLength': 3});

      await update(fixture, (_) {
        name.value = 'Ana Maria da Silva Souza';
        dispatch(name, 'input');
      });
      expect(form().form!.hasError('maxlength', ['name']), isTrue);
      expect(name.getAttribute('maxlength'), '20');
      expect(name.getAttribute('minlength'), '4');

      await update(fixture, (_) {
        name.value = 'Ana Maria';
        dispatch(name, 'input');
      });
      expect(form().form!.hasError('maxlength', ['name']), isFalse);
      expect(form().form!.hasError('cpf', ['document']), isTrue);

      final document = query(fixture, '#document');
      await update(fixture, (_) {
        document.value = '12345678901';
        dispatch(document, 'input');
      });
      expect(form().valid, isTrue);
    });

    test('submit marks every control touched (app save loop)', () async {
      final formElement = query(fixture, 'form');
      late bool notPrevented;
      await update(fixture, (_) {
        notPrevented = dispatchEvent(formElement.native, 'submit');
      });
      expect(notPrevented, isFalse);
      expect(fixture.componentInstance.submissions, [false]);
      for (final control in form().controls!.values) {
        expect(control.touched, isTrue);
      }
      expect(query(fixture, '.error').textContent.trim(), 'Name is required');
    });

    test('custom ChangeHandler/TouchHandler accessor replaces the built-in number accessor', () async {
      final age = query(fixture, '#age');
      expect(age.value, '42.0');
      final accessor = fixture.componentInstance.ageControl!.valueAccessor;
      expect(accessor, isA<AppNumberValueAccessor>());

      await update(fixture, (_) {
        age.value = '12.5';
        dispatch(age, 'input');
      });
      expect(fixture.componentInstance.person.age, 12.5);
      expect((form().form!.findPath(['age'])! as Control).rawValue, '12.5');

      await update(fixture, (_) {
        age.value = '';
        dispatch(age, 'change');
      });
      expect(fixture.componentInstance.person.age, isNull);

      await update(fixture, (cmp) => cmp.person.age = 3.14159);
      expect(age.value, '3.14');

      await update(fixture, (cmp) => cmp.ageControl!.control!.markAsDisabled());
      expect(age.disabled, isTrue);
    });

    test(
        'custom accessor marks the control touched on blur through the mixin',
        skip: 'TODO(compat): the compiler does not merge the @HostListener '
            'of mixins (TouchHandler) into the directive', () async {
      final age = query(fixture, '#age');
      await update(fixture, (_) => dispatch(age, 'blur'));
      expect(form().form!.findPath(['age'])!.touched, isTrue);
    });

    test('select with [ngValue] objects', () async {
      final select = query(fixture, 'select');
      final options = queryAll(fixture, 'option');
      expect(select.value, options[1].value);
      await update(fixture, (_) {
        select.value = options[2].value;
        dispatch(select, 'change');
      });
      expect(fixture.componentInstance.person.kind, same(fixture.componentInstance.kinds[2]));

      await update(fixture, (cmp) => cmp.person.kind = cmp.kinds[0]);
      expect(select.value, options[0].value);
    });

    test('checkbox', () async {
      final active = query(fixture, '#active');
      expect(active.checked, isTrue);
      await update(fixture, (_) {
        active.checked = false;
        dispatch(active, 'change');
      });
      expect(fixture.componentInstance.person.active, isFalse);
    });

    test('radios with RadioButtonState', () async {
      final female = query(fixture, '#female');
      final male = query(fixture, '#male');
      expect(female.checked, isTrue);
      expect(male.checked, isFalse);
      await update(fixture, (_) {
        male.checked = true;
        dispatch(male, 'change');
      });
      final cmp = fixture.componentInstance;
      expect(cmp.male.checked, isTrue);
      expect(cmp.male.value, 'M');
      // The registry unchecks the other radios of the group in the model; the
      // browser unchecks their elements (the server DOM has no radio groups).
      expect(cmp.female.checked, isFalse);
      expect(cmp.female.value, 'F');
    });
  });

  group('standalone [(ngModel)]', () {
    late ComponentFixture<StandaloneNgModelComponent> fixture;

    setUp(() async {
      fixture = await create(StandaloneNgModelComponentNgDef);
    });

    test('view -> model with (ngModelChange) and model -> view', () async {
      final input = query(fixture, 'input');
      expect(input.value, 'initial');

      await update(fixture, (_) {
        input.value = 'typed';
        dispatch(input, 'input');
      });
      final cmp = fixture.componentInstance;
      expect(cmp.filter, 'typed');
      expect(cmp.changes, ['typed']);
      expect(query(fixture, 'span').textContent, 'typed');

      await update(fixture, (cmp) => cmp.filter = 'reset');
      expect(input.value, 'reset');
      expect(cmp.changes, ['typed'], reason: 'model changes do not emit ngModelChange');
    });

    test('#ref="ngForm" exposes the control state', () async {
      final input = query(fixture, 'input');
      final model = fixture.componentInstance.model!;
      expect(model.pristine, isTrue);
      await update(fixture, (_) {
        input.value = 'x';
        dispatch(input, 'input');
        dispatch(input, 'blur');
      });
      expect(model.dirty, isTrue);
      expect(model.touched, isTrue);
    });
  });

  group('NgFormModel with ControlGroup', () {
    late ComponentFixture<FormModelComponent> fixture;

    setUp(() async {
      fixture = await create(FormModelComponentNgDef);
    });

    test('binds controls of nested groups and validates', () async {
      final cmp = fixture.componentInstance;
      final street = query(fixture, '#street');
      final email = query(fixture, '#email');
      expect(street.value, 'Main St');
      expect(cmp.form.valid, isFalse);
      expect(cmp.form.hasError('required', ['email']), isTrue);

      await update(fixture, (_) {
        email.value = 'a@b.c';
        dispatch(email, 'input');
      });
      expect(cmp.form.valid, isTrue);
      expect(cmp.form.value, {
        'email': 'a@b.c',
        'address': {'street': 'Main St'}
      });

      await update(fixture, (cmp) => (cmp.form.findPath(['address', 'street']) as Control).updateValue('Elm St'));
      expect(street.value, 'Elm St');

      late bool notPrevented;
      await update(fixture, (_) => notPrevented = dispatchEvent(query(fixture, 'form').native, 'submit'));
      expect(notPrevented, isFalse);
      expect(cmp.submitted, 1);
    });
  });
}

class Kind {
  final int id;
  final String label;
  const Kind(this.id, this.label);
}

class Person {
  String name = '';
  double? age = 42.0;
  Kind? kind;
  bool active = true;
  String document = '';
}

/// A custom accessor written like the applications' (limitless_ui's
/// `LiNumberValueAccessor`): `TouchHandler`/`ChangeHandler` mixins and a
/// multi `ngValueAccessor` provider.
// TODO(compat): the applications inject the host `web.HTMLElement` and
// provide `ExistingProvider.forToken(ngValueAccessor, X)`; this needs the
// AngularDart dialect of the compiler (lib/compat/ngdart).
@Directive(
  selector: 'input[type=number][ngControl],'
      'input[type=number][ngFormControl],'
      'input[type=number][ngModel]',
  providers: [ExistingProvider(ngValueAccessor, AppNumberValueAccessor, multi: true)],
)
class AppNumberValueAccessor extends Object with TouchHandler, ChangeHandler<double?> implements ControlValueAccessor<Object?> {
  final ElementRef<Object> _elementRef;
  final Renderer _renderer;

  AppNumberValueAccessor(this._elementRef, this._renderer);

  @HostListener('change', [r'$event.target!.value'])
  @HostListener('input', [r'$event.target!.value'])
  void handleChange(String value) {
    onChange(value == '' ? null : double.parse(value), rawValue: value);
  }

  @Input('appPrecision')
  int? precision;

  @override
  void writeValue(Object? value) {
    final precision = this.precision;
    final text = value is double && precision != null ? value.toStringAsPrecision(precision) : '$value';
    _renderer.setProperty(_elementRef.nativeElement, 'value', value == null ? '' : text);
  }

  @override
  void onDisabledChanged(bool isDisabled) {
    _renderer.setProperty(_elementRef.nativeElement, 'disabled', isDisabled);
  }
}

/// A custom validator directive provided through `ngValidators`.
@Directive(
  selector: '[cpf][ngControl],[cpf][ngModel]',
  providers: [ExistingProvider(ngValidators, CpfValidator, multi: true)],
)
class CpfValidator implements Validator {
  @override
  Map<String, dynamic>? validate(AbstractControl<dynamic> control) {
    final value = control.value as String?;
    return value != null && RegExp(r'^\d{11}$').hasMatch(value) ? null : {'cpf': true};
  }
}

@Component(
  selector: 'person-form',
  imports: [formDirectives, NgForOf, NgIf, AppNumberValueAccessor, CpfValidator],
  providers: [formProviders],
  template: r'''
<form #f="ngForm" (ngSubmit)="save(f)" novalidate>
  <input [(ngModel)]="person.name" ngControl="name" id="name" name="name" [minlength]="4" [maxlength]="20" required>
  <span class="error" *ngIf="f.controls!['name'] != null && f.controls!['name']!.touched && f.controls!['name']!.hasError('required')">Name is required</span>
  <input type="number" [(ngModel)]="person.age" ngControl="age" #age="ngForm" id="age" [appPrecision]="3">
  <select [(ngModel)]="person.kind" ngControl="kind">
    <option *ngFor="let kind of kinds" [ngValue]="kind">{{kind.label}}</option>
  </select>
  <input type="checkbox" [(ngModel)]="person.active" ngControl="active" id="active">
  <input type="radio" name="sex" [(ngModel)]="female" ngControl="female" id="female" value="F">
  <input type="radio" name="sex" [(ngModel)]="male" ngControl="male" id="male" value="M">
  <input [(ngModel)]="person.document" ngControl="document" id="document" cpf>
  <button type="submit">Save</button>
</form>
''',
)
class PersonFormComponent {
  final kinds = const [Kind(1, 'Person'), Kind(2, 'Company'), Kind(3, 'Other')];
  final person = Person();
  RadioButtonState female = RadioButtonState(true, 'F');
  RadioButtonState male = RadioButtonState(false, 'M');
  final submissions = <bool>[];

  @ViewChild('f')
  NgForm? form;

  @ViewChild('age')
  NgControlName? ageControl;

  PersonFormComponent() {
    person.kind = kinds[1];
  }

  void save(NgForm form) {
    for (final control in form.controls!.values) {
      control.markAsTouched();
      control.updateValueAndValidity();
    }
    submissions.add(form.valid!);
  }
}

@Component(
  selector: 'standalone-ng-model',
  imports: [formDirectives],
  template: r'''
<input [(ngModel)]="filter" (ngModelChange)="filterChanged($event)" #model="ngForm">
<span>{{filter}}</span>
''',
)
class StandaloneNgModelComponent {
  String filter = 'initial';
  final changes = <String>[];

  // TODO(compat): `String value` in the applications; the generated listener
  // passes the `dynamic` `$event` of the `Stream<dynamic>` output as is,
  // which `strict-casts` rejects (the compiler could pass
  // `ngx.typedValue($event)` as it does for two-way bindings).
  void filterChanged(Object? value) => changes.add(value as String);

  @ViewChild('model')
  NgModel? model;
}

@Component(
  selector: 'form-model',
  imports: [formDirectives],
  template: r'''
<form [ngFormModel]="form" (ngSubmit)="submitted = submitted + 1">
  <input ngControl="email" id="email">
  <div ngControlGroup="address">
    <input ngControl="street" id="street">
  </div>
</form>
''',
)
class FormModelComponent {
  int submitted = 0;
  final ControlGroup form = FormBuilder.controlGroup({
    'email': ['', Validators.compose([Validators.required, Validators.maxLength(40)])],
    'address': FormBuilder.controlGroup({'street': 'Main St'}),
  });
}
