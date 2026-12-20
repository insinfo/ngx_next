// Port of ngx_forms 9.0.0-dev.2 (ngforms 5.0.0-dev.3)
// `test/integration_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see
// lib/src/compat/forms/LICENSE.
//
// Adapted to ngx_next: the components are compiled by `ngx build` (into
// integration_test.ngx.dart) and run against the server DOM through
// TestBed; `directives:` is `imports:`, `NgFor` is `NgForOf`, elements are
// read and written through their platform-neutral `ElementHandle`, and
// custom accessors use `ElementRef` + `Renderer` instead of `dart:html`.
// The `<option>.selected` checks of the original depend on the browser's
// `<select>` implementation (the selected option follows `select.value`);
// on the server DOM the tests check the `value` written to the `<select>`.
import 'dart:async';

import 'package:ngx_next/common.dart';
import 'package:ngx_next/compat/ngx_forms/ngx_forms.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'integration_test.ngx.dart';
import 'util.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('ngForm', () {
    test('should initialze DOM elements with the given form object', () async {
      var fixture = await create(InputFormTestNgDef, beforeChangeDetection: (InputFormTest component) {
        component.form = ControlGroup({'login': Control('loginValue')});
      });
      var input = query(fixture, 'input');
      expect(input.value, 'loginValue');
    });

    test('should update the control group values on DOM change', () async {
      var form = ControlGroup({'login': Control('oldValue')});
      var fixture = await create(InputFormTestNgDef, beforeChangeDetection: (InputFormTest component) {
        component.form = form;
      });
      await update(fixture, (_) {
        var input = query(fixture, 'input');
        input.value = 'updatedValue';
        dispatch(input, 'input');
      });
      expect(form.value, {'login': 'updatedValue'});
    });

    test('should ignore the change event for <input type=text>', () async {
      var form = ControlGroup({'login': Control('oldValue')});
      var fixture = await create(InputFormTestNgDef, beforeChangeDetection: (InputFormTest component) {
        component.form = form;
      });
      var input = query(fixture, 'input');
      form.valueChanges.listen((_) {
        throw UnsupportedError('should not happen');
      });
      await update(fixture, (_) {
        input.value = 'updatedValue';
        dispatch(input, 'change');
      });
    });

    test('should emit ngSubmit event on submit', () async {
      var fixture = await create(SubmitFormTestNgDef, beforeChangeDetection: (SubmitFormTest component) {
        component.form = ControlGroup({});
        component.name = 'old';
      });
      expect(textContentOf(fixture.nativeElement).trim(), 'old');
      var form = query(fixture, 'form');
      late bool notPrevented;
      await update(fixture, (_) {
        notPrevented = dispatchEvent(form.native, 'submit');
      });
      expect(textContentOf(fixture.nativeElement).trim(), 'updated');
      expect(notPrevented, isFalse, reason: 'the submit event is prevented');
    });

    test('should work with single controls', () async {
      var control = Control('loginValue');
      var fixture = await create(SingleControlTestNgDef, beforeChangeDetection: (SingleControlTest component) {
        component.form = control;
      });
      var input = query(fixture, 'input');
      expect(input.value, 'loginValue');
      await update(fixture, (_) {
        input.value = 'updatedValue';
        dispatch(input, 'input');
      });
      expect(control.value, 'updatedValue');
    });

    test('should update DOM elements when rebinding the control group', () async {
      var fixture = await create(InputFormTestNgDef, beforeChangeDetection: (InputFormTest component) {
        component.form = ControlGroup({'login': Control('oldValue')});
      });
      await update(fixture, (InputFormTest component) {
        component.form = ControlGroup({'login': Control('newValue')});
      });
      var input = query(fixture, 'input');
      expect(input.value, 'newValue');
    });

    test('should update DOM elements when updating the value of a control', () async {
      var login = Control('oldValue');
      var form = ControlGroup({'login': login});
      var fixture = await create(InputFormTestNgDef, beforeChangeDetection: (InputFormTest component) {
        component.form = form;
      });
      await update(fixture, (_) {
        login.updateValue('newValue');
      });
      var input = query(fixture, 'input');
      expect(input.value, 'newValue');
    });

    test(
        'should mark controls as touched after '
        'interacting with the DOM control', () async {
      var login = Control('oldValue');
      var form = ControlGroup({'login': login});
      var fixture = await create(InputFormTestNgDef, beforeChangeDetection: (InputFormTest component) {
        component.form = form;
      });
      expect(login.touched, false);
      await update(fixture, (_) {
        var input = query(fixture, 'input');
        dispatch(input, 'blur');
      });
      expect(login.touched, true);
    });

    test('should support <input type=text>', () async {
      var form = ControlGroup({'login': Control('old')});
      var fixture = await create(InputFormTestNgDef, beforeChangeDetection: (InputFormTest component) {
        component.form = form;
      });
      var input = query(fixture, 'input');
      expect(input.value, 'old');
      await update(fixture, (InputFormTest component) {
        input.value = 'new';
        dispatch(input, 'input');
      });
      expect(form.value, equals({'login': 'new'}));
    });

    test('should support <input> without type', () async {
      var form = ControlGroup({'text': Control('old')});
      var fixture = await create(InputWithoutTypeTestNgDef, beforeChangeDetection: (InputWithoutTypeTest component) {
        component.form = form;
      });
      var input = query(fixture, 'input');
      expect(input.value, 'old');
      await update(fixture, (InputWithoutTypeTest component) {
        input.value = 'new';
        dispatch(input, 'input');
      });
      expect(form.value, equals({'text': 'new'}));
    });

    test('should support <textarea>', () async {
      var form = ControlGroup({'text': Control('old')});
      var fixture = await create(TextAreaTestNgDef, beforeChangeDetection: (TextAreaTest component) {
        component.form = form;
      });
      var textarea = query(fixture, 'textarea');
      expect(textarea.value, 'old');
      await update(fixture, (_) {
        textarea.value = 'new';
        dispatch(textarea, 'input');
      });
      expect(form.value, equals({'text': 'new'}));
    });

    test('should support <type=checkbox>', () async {
      var form = ControlGroup({'checkbox': Control(true)});
      var fixture = await create(CheckboxTestNgDef, beforeChangeDetection: (CheckboxTest component) {
        component.form = form;
      });
      var input = query(fixture, 'input');
      expect(input.checked, true);
      await update(fixture, (_) {
        input.checked = false;
        dispatch(input, 'change');
      });
      expect(form.value, equals({'checkbox': false}));
    });

    test('should support <type=number>', () async {
      var form = ControlGroup({'num': Control(10)});
      var fixture = await create(NumberTestNgDef, beforeChangeDetection: (NumberTest component) {
        component.form = form;
      });
      var input = query(fixture, 'input');
      expect(input.value, '10');
      await update(fixture, (_) {
        input.value = '20';
        dispatch(input, 'input');
      });
      expect(form.value, equals({'num': 20}));
    });

    test('should support <type=number> when value is cleared in the UI', () async {
      var form = ControlGroup({'num': Control(10)});
      var fixture = await create(NumberRequiredTestNgDef, beforeChangeDetection: (NumberRequiredTest component) {
        component.form = form;
      });
      var input = query(fixture, 'input');
      await update(fixture, (_) {
        input.value = '';
        dispatch(input, 'input');
      });
      expect(form.valid, false);
      expect(form.value, equals({'num': null}));
      await update(fixture, (_) {
        input.value = '0';
        dispatch(input, 'input');
      });
      expect(form.valid, true);
      expect(form.value, equals({'num': 0}));
    });

    test('should support <type=number> when value is cleared programmatically', () async {
      var form = ControlGroup({'num': Control(10)});
      var fixture = await create(NumberModelTestNgDef, beforeChangeDetection: (NumberModelTest component) {
        component.form = form;
        component.data = '';
      });
      var input = query(fixture, 'input');
      expect(input.value, '');
    });

    test('should support <type=radio>', () async {
      var form = ControlGroup({
        'foodChicken': Control(RadioButtonState(false, 'chicken')),
        'foodFish': Control(RadioButtonState(true, 'fish'))
      });
      var fixture = await create(RadioTestNgDef, beforeChangeDetection: (RadioTest component) {
        component.form = form;
      });
      var input = query(fixture, 'input');
      expect(input.checked, false);
      await update(fixture, (_) {
        dispatch(input, 'change');
      });
      var value = form.value!;
      expect((value['foodChicken'] as RadioButtonState).checked, true);
      expect((value['foodFish'] as RadioButtonState).checked, false);
    });

    group('should support select', () {
      test('with basic selection', () async {
        var fixture = await create(BasicSelectTestNgDef);
        var options = queryAll(fixture, 'option');
        expect(options.map((o) => o.value), ['SF', 'NYC']);
      });

      test('with basic selection and value bindings', () async {
        var fixture = await create(SelectForTestNgDef);
        var sfOption = query(fixture, 'option');
        expect(sfOption.value, '0');
        await update(fixture, (SelectForTest component) {
          component.cities.first['id'] = '2';
        });
        expect(sfOption.value, '2');
      });

      test('with ngControl', () async {
        var form = ControlGroup({'city': Control('SF')});
        var fixture = await create(SelectControlTestNgDef, beforeChangeDetection: (SelectControlTest component) {
          component.form = form;
        });
        var select = query(fixture, 'select');
        expect(select.value, 'SF');
        await update(fixture, (_) {
          select.value = 'NYC';
          dispatch(select, 'change');
        });
        expect(form.value, equals({'city': 'NYC'}));
      });

      test('with a dynamic list of options', () async {
        var fixture = await create(SelectControlDynamicDataTestNgDef);
        var select = query(fixture, 'select');
        expect(select.value, 'NYC');
      });

      test('with option values that are maps', () async {
        var fixture = await create(SelectOptionValueMapTestNgDef);
        await update(fixture, (SelectOptionValueMapTest component) {
          component.selectedCity = component.cities[1];
        });
        var select = query(fixture, 'select');
        var nycOption = queryAll(fixture, 'option')[1];
        expect(select.value, '1: Object');
        expect(nycOption.value, '1: Object');
        await update(fixture, (_) {
          select.value = '2: Object';
          dispatch(select, 'change');
        });
        await update(fixture, (SelectOptionValueMapTest component) {
          expect(component.selectedCity!['name'], 'Buffalo');
        });
      });

      test('when new options are added', () async {
        var fixture =
            await create(SelectOptionValueMapTestNgDef, beforeChangeDetection: (SelectOptionValueMapTest component) {
          component.cities = [
            {'name': 'SF'},
            {'name': 'NYC'}
          ];
          component.selectedCity = component.cities[1];
        });
        await update(fixture, (SelectOptionValueMapTest component) {
          component.cities.add({'name': 'Buffalo'});
          component.selectedCity = component.cities[2];
        });
        var select = query(fixture, 'select');
        var buffalo = queryAll(fixture, 'option')[2];
        expect(select.value, '2: Object');
        expect(buffalo.value, '2: Object');
      });

      test('when options are removed', () async {
        var fixture =
            await create(SelectOptionValueMapTestNgDef, beforeChangeDetection: (SelectOptionValueMapTest component) {
          component.cities = [
            {'name': 'SF'},
            {'name': 'NYC'}
          ];
          component.selectedCity = component.cities[1];
        });
        var select = query(fixture, 'select');
        expect(select.value, '1: Object');
        await update(fixture, (SelectOptionValueMapTest component) {
          component.cities.removeLast();
        });
        expect(select.value, isNot('1: Object'));
      });

      test('when option values change identity while tracking by index', () async {
        var fixture = await create(SelectTrackByTestNgDef, beforeChangeDetection: (SelectTrackByTest component) {
          component.selectedCity = component.cities.first;
        });
        await update(fixture, (SelectTrackByTest component) {
          component.cities[1] = 'Buffalo';
          component.selectedCity = component.cities[1];
        });
        var select = query(fixture, 'select');
        var buffalo = queryAll(fixture, 'option')[1];
        expect(select.value, '1: Buffalo');
        expect(buffalo.value, '1: Buffalo');
      });

      test('with duplicate option values', () async {
        var fixture =
            await create(SelectOptionValueMapTestNgDef, beforeChangeDetection: (SelectOptionValueMapTest component) {
          component.cities = [
            {'name': 'NYC'},
            {'name': 'SF'},
            {'name': 'SF'},
          ];
          component.selectedCity = component.cities.first;
        });
        await update(fixture, (SelectOptionValueMapTest component) {
          component.selectedCity = component.cities[1];
        });
        var select = query(fixture, 'select');
        var firstSF = queryAll(fixture, 'option')[1];
        expect(select.value, '1: Object');
        expect(firstSF.value, '1: Object');
      });

      test('when option values have same content, but different identities', () async {
        var fixture =
            await create(SelectOptionValueMapTestNgDef, beforeChangeDetection: (SelectOptionValueMapTest component) {
          component.cities = [
            {'name': 'SF'},
            {'name': 'NYC'},
            {'name': 'NYC'},
          ];
          component.selectedCity = component.cities.first;
        });
        await update(fixture, (SelectOptionValueMapTest component) {
          component.selectedCity = component.cities[2];
        });
        var select = query(fixture, 'select');
        var secondNYC = queryAll(fixture, 'option')[2];
        expect(select.value, '2: Object');
        expect(secondNYC.value, '2: Object');
      });
    });

    test('should support custom value accessors', () async {
      var form = ControlGroup({'name': Control('aa')});
      var fixture = await create(CustomAccessorTestNgDef, beforeChangeDetection: (CustomAccessorTest component) {
        component.form = form;
      });
      var input = query(fixture, 'input');
      expect(input.getAttribute('value'), '!aa!');
      await update(fixture, (_) {
        input.value = '!bb!';
        dispatch(input, 'input');
      });
      expect(form.value, equals({'name': 'bb'}));
    });

    test(
        'should support custom value accessors on non builtin input '
        'elements that fire a change event without a "target" property', () async {
      var fixture = await create(MyInputTestNgDef);
      var called = false;
      await update(fixture, (MyInputTest component) {
        final myInput = component.myInput!;
        expect(myInput.value, '!aa!');
        myInput.value = '!bb!';
        myInput.onInput.stream.listen((value) {
          expect(component.form.value, equals({'name': 'bb'}));
          called = true;
        });
        myInput.dispatchChangeEvent();
      });
      expect(called, isTrue);
    });

    group('validations', () {
      test('should use sync validators defined in html', () async {
        var form = ControlGroup({'login': Control(''), 'min': Control(''), 'max': Control('')});
        var fixture =
            await create(SyncValidatorsHtmlTestNgDef, beforeChangeDetection: (SyncValidatorsHtmlTest component) {
          component.form = form;
        });
        var required = query(fixture, '[required]');
        var minLength = query(fixture, '[ngControl=min]');
        var maxLength = query(fixture, '[ngControl=max]');
        await update(fixture, (_) {
          required.value = '';
          minLength.value = '1';
          maxLength.value = '1234';
          dispatch(required, 'input');
          dispatch(minLength, 'input');
          dispatch(maxLength, 'input');
        });
        expect(form.hasError('required', ['login']), true);
        expect(form.hasError('minlength', ['min']), true);
        expect(form.hasError('maxlength', ['max']), true);
        expect(form.hasError('loginIsEmpty'), true);
        await update(fixture, (_) {
          required.value = '1';
          minLength.value = '123';
          maxLength.value = '123';
          dispatch(required, 'input');
          dispatch(minLength, 'input');
          dispatch(maxLength, 'input');
        });
        expect(form.valid, true);
        // The validators reflect their configuration as attributes.
        expect(minLength.getAttribute('minlength'), '3');
        expect(maxLength.getAttribute('maxlength'), '3');
      });

      test('should use sync validators defined in the model', () async {
        var form = ControlGroup({'login': Control('aa', Validators.required)});
        var fixture = await create(InputFormTestNgDef, beforeChangeDetection: (InputFormTest component) {
          component.form = form;
        });
        expect(form.valid, true);
        await update(fixture, (_) {
          var input = query(fixture, 'input');
          input.value = '';
          dispatch(input, 'input');
        });
        expect(form.valid, false);
      });
    });

    group('nested forms', () {
      test('should init DOM with the given form object', () async {
        var fixture = await create(NestedFormTestNgDef);
        var input = query(fixture, 'input');
        expect(input.value, 'value');
      });

      test('should update the control group values on DOM change', () async {
        var fixture = await create(NestedFormTestNgDef);
        var input = query(fixture, 'input');
        late ControlGroup form;
        await update(fixture, (NestedFormTest component) {
          input.value = 'updatedValue';
          dispatch(input, 'input');
          form = component.form;
        });
        expect(
            form.value,
            equals({
              'nested': {'login': 'updatedValue'}
            }));
      });
    });

    test('should support ngModel for complex forms', () async {
      var fixture = await create(ComplexNgModelTestNgDef);
      await update(fixture, (ComplexNgModelTest component) {
        component.name = 'oldValue';
      });
      var input = query(fixture, 'input');
      expect(input.value, 'oldValue');
      late ComplexNgModelTest comp;
      await update(fixture, (ComplexNgModelTest component) {
        input.value = 'updatedValue';
        dispatch(input, 'input');
        comp = component;
      });
      expect(comp.name, 'updatedValue');
    });

    test('should support ngModel for single fields', () async {
      var fixture = await create(SingleFieldNgModelTestNgDef);
      await update(fixture, (SingleFieldNgModelTest component) {
        component.name = 'oldValue';
      });
      var input = query(fixture, 'input');
      expect(input.value, 'oldValue');

      late SingleFieldNgModelTest comp;
      await update(fixture, (SingleFieldNgModelTest component) {
        input.value = 'updatedValue';
        dispatch(input, 'input');
        comp = component;
      });
      expect(comp.name, 'updatedValue');
    });

    group('template-driven forms', () {
      test('should add new controls and control groups', () async {
        var fixture = await create(TemplateFormTestNgDef);
        late NgForm form;
        await update(fixture, (TemplateFormTest component) {
          form = component.form!;
        });
        expect(form.controls, contains('user'));
        expect((form.controls!['user'] as ControlGroup).controls, contains('login'));
      });

      test('should emit ngSubmit event on submit', () async {
        var fixture = await create(TemplateSubmitTestNgDef);
        await update(fixture, (TemplateSubmitTest component) {
          component.name = 'old';
        });
        late TemplateSubmitTest comp;
        await update(fixture, (TemplateSubmitTest component) {
          var form = query(fixture, 'form');
          dispatch(form, 'submit');
          comp = component;
        });
        expect(comp.name, 'updated');
      });

      test('should not create a form when ngNoForm is used', () async {
        var fixture = await create(NgNoFormTestNgDef);
        await update(fixture, (form) {
          expect(form.hasForm!.ngForm, isNotNull);
          expect(form.noForm!.ngForm, isNull);
        });
      });

      test('should remove controls', () async {
        var fixture = await create(RemoveControlsTestNgDef);
        late NgForm form;
        await update(fixture, (RemoveControlsTest component) {
          component.name = 'show';
          form = component.myForm!;
        });
        expect(form.controls, contains('login'));
        await update(fixture, (RemoveControlsTest component) {
          component.name = 'hide';
        });
        expect(form.controls, isNot(contains('login')));
      });

      test('should remove control groups', () async {
        var fixture = await create(RemoveControlGroupTestNgDef);
        late NgForm form;
        await update(fixture, (RemoveControlGroupTest component) {
          component.name = 'show';
          form = component.myForm!;
        });
        expect(form.controls, contains('user'));
        await update(fixture, (RemoveControlGroupTest component) {
          component.name = 'hide';
        });
        expect(form.controls, isNot(contains('user')));
      });

      test('should support ngModel for complex forms', () async {
        var fixture = await create(NgModelComplexTestNgDef);
        await update(fixture, (NgModelComplexTest component) {
          component.name = 'oldValue';
        });
        var input = query(fixture, 'input');
        expect(input.value, 'oldValue');
        late NgModelComplexTest comp;
        await update(fixture, (NgModelComplexTest component) {
          input.value = 'updatedValue';
          dispatch(input, 'input');
          comp = component;
        });
        expect(comp.name, 'updatedValue');
      });

      test('should support ngModel for single fields', () async {
        var fixture = await create(NgModelSingleFieldTestNgDef);
        await update(fixture, (NgModelSingleFieldTest component) {
          component.name = 'oldValue';
        });
        var input = query(fixture, 'input');
        expect(input.value, 'oldValue');
        late NgModelSingleFieldTest comp;
        await update(fixture, (NgModelSingleFieldTest component) {
          input.value = 'updatedValue';
          dispatch(input, 'input');
          comp = component;
        });
        expect(comp.name, 'updatedValue');
      });

      test('should support <type=radio>', () async {
        var data = <String, RadioButtonState>{
          'chicken1': RadioButtonState(false, 'chicken'),
          'fish1': RadioButtonState(true, 'fish'),
          'chicken2': RadioButtonState(false, 'chicken'),
          'fish2': RadioButtonState(true, 'fish'),
        };
        var fixture = await create(TemplateRadioTestNgDef, beforeChangeDetection: (TemplateRadioTest component) {
          component.data = data;
        });
        var input = query(fixture, 'input');
        expect(input.checked, false);
        await update(fixture, (_) {
          dispatch(input, 'change');
        });
        data = fixture.componentInstance.data;
        expect(data['chicken1']!.checked, true);
        expect(data['chicken1']!.value, 'chicken');
        expect(data['fish1']!.checked, false);
        expect(data['fish1']!.value, 'fish');
        expect(data['chicken2']!.checked, false);
        expect(data['chicken2']!.value, 'chicken');
        expect(data['fish2']!.checked, true);
        expect(data['fish2']!.value, 'fish');
      });
    });
    group('ngModel corner cases', () {
      test(
          'should not update the view when the value '
          'initially came from the view', () async {
        var fixture = await create(NgModelInitialViewTestNgDef);
        var input = query(fixture, 'input');
        await update(fixture, (_) {
          input.value = 'aa';
          dispatch(input, 'input');
          // The original checks that the caret (`selectionStart`) survives:
          // any model -> view write of the value would reset this marker.
          input.value = 'caret';
        });
        expect(input.value, 'caret');
        expect(fixture.componentInstance.name, 'aa');
      });

      test(
          'should update the view when the model is set '
          'back to what used to be in the view', () async {
        var fixture = await create(NgModelRevertViewTestNgDef);
        await update(fixture, (NgModelRevertViewTest component) {
          component.name = '';
        });
        var input = query(fixture, 'input');
        late NgModelRevertViewTest comp;
        await update(fixture, (NgModelRevertViewTest component) {
          input.value = 'aa';
          dispatch(input, 'input');
          comp = component;
        });
        expect(comp.name, 'aa');
        await update(fixture, (NgModelRevertViewTest component) {
          component.name = 'bb';
        });
        expect(input.value, 'bb');
        await update(fixture, (NgModelRevertViewTest component) {
          component.name = 'aa';
        });
        expect(input.value, 'aa');
      });

      test('should not crash when validity is checked from a binding', () async {
        // {{x.valid}} used to crash because valid() tried to read a property
        // from form.control before it was set. This test verifies this bug is
        // fixed.
        await create(NgModelValidityTestNgDef);
      });
    });
  });
}

@Directive(
  selector: '[wrapped-value]',
  providers: [
    ExistingProvider(ngValueAccessor, WrappedAccessor, multi: true),
  ],
  host: {'[attr.value]': 'value', '(input)': r'handleOnInput($event.target!.value)'},
)
class WrappedAccessor implements ControlValueAccessor<dynamic> {
  dynamic value;

  late Function onChange;

  @override
  void writeValue(dynamic value) {
    this.value = '!$value!';
  }

  @override
  void registerOnChange(ChangeFunction<dynamic> fn) {
    onChange = fn;
  }

  @override
  void registerOnTouched(TouchFunction fn) {}

  void handleOnInput(String value) {
    onChange(value.substring(1, value.length - 1));
  }

  @override
  void onDisabledChanged(bool isDisabled) {}
}

@Component(selector: 'my-input', template: '', changeDetection: ChangeDetectionStrategy.eager, providers: [
  ExistingProvider(ngValueAccessor, MyInput, multi: true),
])
class MyInput implements ControlValueAccessor<dynamic> {
  final onInput = StreamController<dynamic>.broadcast();

  @Output('input')
  Stream<dynamic> get input => onInput.stream;

  late String value;

  @override
  void writeValue(dynamic value) {
    this.value = '!$value!';
  }

  @override
  void registerOnChange(ChangeFunction<dynamic> fn) {
    onInput.stream.listen(fn);
  }

  @override
  void registerOnTouched(TouchFunction fn) {}

  void dispatchChangeEvent() {
    onInput.add(value.substring(1, value.length - 1));
  }

  @override
  void onDisabledChanged(bool isDisabled) {}
}

Map<String, dynamic>? loginIsEmptyGroupValidator(AbstractControl c) {
  final group = c as ControlGroup;
  return group.controls['login']!.value == '' ? {'loginIsEmpty': true} : null;
}

@Directive(
  selector: '[login-is-empty-validator]',
  providers: [
    ValueProvider(ngValidators, loginIsEmptyGroupValidator, multi: true),
  ],
)
class LoginIsEmptyValidator {}

@Component(selector: 'input-form-test', imports: [formDirectives], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div [ngFormModel]="form">
  <input type="text" ngControl="login">
</div>''')
class InputFormTest {
  late ControlGroup form;
}

@Component(selector: 'submit-form-test', imports: [formDirectives], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div>
  <form [ngFormModel]="form" (ngSubmit)="name = 'updated'"></form>
  <span>{{name}}</span>
</div>''')
class SubmitFormTest {
  late ControlGroup form;
  late String name;
}

@Component(
  selector: 'single-control-test',
  imports: [formDirectives],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<div><input type="text" [ngFormControl]="form"></div>',
)
class SingleControlTest {
  late Control form;
}

@Component(selector: 'input-without-type-test', imports: [formDirectives], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div [ngFormModel]="form">
  <input ngControl="text">
</div>''')
class InputWithoutTypeTest {
  late ControlGroup form;
}

@Component(selector: 'textarea-test', imports: [formDirectives], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div [ngFormModel]="form">
  <textarea ngControl="text"></textarea>
</div>''')
class TextAreaTest {
  late ControlGroup form;
}

@Component(selector: 'checkbox-test', imports: [formDirectives], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div [ngFormModel]="form">
  <input type="checkbox" ngControl="checkbox">
</div>''')
class CheckboxTest {
  late ControlGroup form;
}

@Component(selector: 'number-test', imports: [formDirectives], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div [ngFormModel]="form">
  <input type="number" ngControl="num">
</div>''')
class NumberTest {
  late ControlGroup form;
}

@Component(selector: 'number-required-test', imports: [formDirectives], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div [ngFormModel]="form">
  <input type="number" ngControl="num" required>
</div>''')
class NumberRequiredTest {
  late ControlGroup form;
}

@Component(selector: 'number-required-test', imports: [formDirectives], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div [ngFormModel]="form">
  <input type="number" ngControl="num" [(ngModel)]="data">
</div>''')
class NumberModelTest {
  late ControlGroup form;
  late String data;
}

@Component(selector: 'radio-test', imports: [formDirectives], providers: formProviders, changeDetection: ChangeDetectionStrategy.eager, template: '''
<form [ngFormModel]="form">
  <input type="radio" ngControl="foodChicken" name="food">
  <input type="radio" ngControl="foodFish" name="food">
</form>''')
class RadioTest {
  late ControlGroup form;
}

@Component(selector: 'basic-select-test', imports: [formDirectives], changeDetection: ChangeDetectionStrategy.eager, template: '''
<select>
  <option value="SF"></option>
  <option value="NYC"></option>
</select>''')
class BasicSelectTest {}

@Component(selector: 'select-for-test', imports: [formDirectives, NgForOf], changeDetection: ChangeDetectionStrategy.eager, template: '''
<select>
  <option *ngFor="let city of cities" [value]="city['id']">
    {{city['name']}}
  </option>
</select>''')
class SelectForTest {
  List<Map<String, String>> cities = [
    {'id': '0', 'name': 'SF'},
    {'id': '1', 'name': 'NYC'}
  ];
}

@Component(selector: 'select-control-test', imports: [formDirectives], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div [ngFormModel]="form">
  <select ngControl="city">
    <option value="SF"></option>
    <option value="NYC"></option>
  </select>
</div>''')
class SelectControlTest {
  late ControlGroup form;
}

@Component(selector: 'select-control-dynamic-data-test', imports: [formDirectives, NgForOf], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div [ngFormModel]="form">
  <select ngControl="city">
    <option *ngFor="let c of cities" [value]="c"></option>
  </select>
</div>''')
class SelectControlDynamicDataTest {
  ControlGroup form = ControlGroup({'city': Control('NYC')});
  List<String> cities = ['SF', 'NYC'];
}

@Component(selector: 'select-option-value-map-test', imports: [formDirectives, NgForOf], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div>
  <select [(ngModel)]="selectedCity">
    <option *ngFor="let c of cities" [ngValue]="c">{{c['name']}}</option>
  </select>
</div>''')
class SelectOptionValueMapTest {
  Map<String, String>? selectedCity;

  List<Map<String, String>> cities = [
    {'name': 'SF'},
    {'name': 'NYC'},
    {'name': 'Buffalo'}
  ];
}

@Component(selector: 'select-trackby-test', imports: [formDirectives, NgForOf], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div>
  <select [(ngModel)]="selectedCity">
    <option *ngFor="let c of cities; trackBy:customTrackBy" [ngValue]="c">{{c}}</option>
  </select>
</div>''')
class SelectTrackByTest {
  dynamic selectedCity;

  // Cannot be typed because it is overwritten in various tests.
  List<dynamic> cities = [
    {'name': 'SF'},
    {'name': 'NYC'},
  ];

  Object? customTrackBy(int index, dynamic obj) {
    return index;
  }


}

@Component(selector: 'custom-accessor-test', imports: [formDirectives, WrappedAccessor], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div [ngFormModel]="form">
  <input type="text" ngControl="name" wrapped-value>
</div>''')
class CustomAccessorTest {
  late ControlGroup form;
}

@Component(selector: 'my-input-test', imports: [formDirectives, MyInput], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div [ngFormModel]="form">
  <my-input #input ngControl="name"></my-input>
</div>''')
class MyInputTest {
  ControlGroup form = ControlGroup({'name': Control('aa')});

  @ViewChild('input')
  MyInput? myInput;
}

@Component(selector: 'sync-validators-html-test', imports: [formDirectives, LoginIsEmptyValidator], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div [ngFormModel]="form" login-is-empty-validator>
  <input type="text" ngControl="login" required>
  <input type="text" ngControl="min" [minlength]="3">
  <input type="text" ngControl="max" [maxlength]="3">
</div>''')
class SyncValidatorsHtmlTest {
  late ControlGroup form;
}

@Component(selector: 'nested-form-test', imports: [formDirectives], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div [ngFormModel]="form">
  <div ngControlGroup="nested">
    <input type="text" ngControl="login">
  </div>
</div>''')
class NestedFormTest {
  ControlGroup form = ControlGroup({
    'nested': ControlGroup({'login': Control('value')})
  });
}

@Component(selector: 'complex-ngmodel-test', imports: [formDirectives], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div [ngFormModel]="form">
  <input type="text" ngControl="name" [(ngModel)]="name">
</div>''')
class ComplexNgModelTest {
  ControlGroup form = ControlGroup({'name': Control('')});

  String? name;
}

@Component(selector: 'single-field-ngmodel-test', imports: [formDirectives], changeDetection: ChangeDetectionStrategy.eager, template: '''
<div>
  <input type="text" [ngFormControl]="form" [(ngModel)]="name">
</div>''')
class SingleFieldNgModelTest {
  Control form = Control('');
  String? name;
}

@Component(selector: 'template-form-test', imports: [formDirectives], changeDetection: ChangeDetectionStrategy.eager, template: '''
<form #myForm="ngForm">
  <div ngControlGroup="user">
    <input type="text" ngControl="login">
  </div>
</form>''')
class TemplateFormTest {
  @ViewChild('myForm')
  NgForm? form;
}

@Component(
  selector: 'template-submit-test',
  imports: [formDirectives],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''<div><form (ngSubmit)="name = 'updated'"></form></div>''',
)
class TemplateSubmitTest {
  late String name;
}

@Component(
  selector: 'ngnoform-test',
  imports: [formDirectives, NoNgFormChild],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
  <form>
    <ng-form-child #hasForm></ng-form-child>
  </form>
  <form ngNoForm>
      <ng-form-child #noForm></ng-form-child>
  </form>''',
)
class NgNoFormTest {
  @ViewChild('hasForm')
  NoNgFormChild? hasForm;

  @ViewChild('noForm')
  NoNgFormChild? noForm;
}

@Component(
  selector: 'ng-form-child',
  changeDetection: ChangeDetectionStrategy.eager,
  template: '',
)
class NoNgFormChild {
  final ControlContainer? ngForm;

  NoNgFormChild(@Optional() this.ngForm);
}

@Component(selector: 'remove-controls-test', imports: [formDirectives, NgIf], changeDetection: ChangeDetectionStrategy.eager, template: '''
<form #myForm="ngForm">
  <div *ngIf="name == 'show'">
    <input type="text" ngControl="login">
  </div>
</form>''')
class RemoveControlsTest {
  String? name;

  @ViewChild('myForm')
  NgForm? myForm;
}

@Component(selector: 'remove-control-group-test', imports: [formDirectives, NgIf], changeDetection: ChangeDetectionStrategy.eager, template: '''
<form #myForm="ngForm">
  <div *ngIf="name == 'show'" ngControlGroup="user">
    <input type="text" ngControl="login">
  </div>
</form>''')
class RemoveControlGroupTest {
  String? name;

  @ViewChild('myForm')
  NgForm? myForm;
}

@Component(selector: 'ngmodel-complex-test', imports: [formDirectives], changeDetection: ChangeDetectionStrategy.eager, template: '''
<form>
  <input type="text" ngControl="name" [(ngModel)]="name">
</form>''')
class NgModelComplexTest {
  String? name;
}

@Component(
  selector: 'ngmodel-single-field-test',
  imports: [formDirectives],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<div><input type="text" [(ngModel)]="name"></div>',
)
class NgModelSingleFieldTest {
  String? name;
}

@Component(selector: 'template-radio-test', imports: [formDirectives], providers: formProviders, changeDetection: ChangeDetectionStrategy.eager, template: '''
<form>
  <input type="radio" name="food" ngControl="chicken" [(ngModel)]="data['chicken1']">
  <input type="radio" name="food" ngControl="fish" [(ngModel)]="data['fish1']">
</form>
<form>
  <input type="radio" name="food" ngControl="chicken" [(ngModel)]="data['chicken2']">
  <input type="radio" name="food" ngControl="fish" [(ngModel)]="data['fish2']">
</form>''')
class TemplateRadioTest {
  late Map<String, RadioButtonState> data;
}

@Component(
  selector: 'ngmodel-initial-view-test',
  imports: [formDirectives],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<div>
  <input type="text" [ngFormControl]="form" [(ngModel)]="name">
</div>''',
)
class NgModelInitialViewTest {
  Control form = Control('');
  String? name;
}

@Component(
  selector: 'ngmodel-revert-view-test',
  imports: [formDirectives],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<input type="text" [(ngModel)]="name">',
)
class NgModelRevertViewTest {
  String? name;
}

@Component(selector: 'ngmodel-validity-test', imports: [formDirectives], changeDetection: ChangeDetectionStrategy.eager, template: '''
<form>
  <div ngControlGroup="x" #x="ngForm">
    <input type="text" ngControl="test">
  </div>{{x.valid}}
</form>''')
class NgModelValidityTest {}
