// Port of ngx_forms 9.0.0-dev.2 (ngforms 5.0.0-dev.3)
// `test/ng_form_control_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see
// lib/src/compat/forms/LICENSE.
//
// Adapted to ngx_next as integration_test.dart (TestBed over the server DOM,
// `imports:` instead of `directives:`, element handles instead of
// `dart:html` elements).
import 'package:ngx_next/compat/ngx_forms/ngx_forms.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'ng_form_control_test.ngx.dart';
import 'util.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('NgFormControlTest', () {
    late ComponentFixture<NgFormControlTest> fixture;

    setUp(() async {
      fixture = await create(NgFormControlTestNgDef);
    });

    void checkProperties(NgFormControl controlDir, Control<dynamic> control) {
      expect(controlDir.control, control);
      expect(controlDir.value, control.value);
      expect(controlDir.valid, control.valid);
      expect(controlDir.errors, control.errors);
      expect(controlDir.pristine, control.pristine);
      expect(controlDir.dirty, control.dirty);
      expect(controlDir.touched, control.touched);
      expect(controlDir.untouched, control.untouched);
    }

    test('should reexport control properties', () async {
      await update(fixture, (cmp) {
        checkProperties(cmp.formControl!, cmp.loginControl);
      });
    });

    test('should reexport new control properties', () async {
      var newControl = Control<dynamic>(null);

      await update(fixture, (cmp) {
        cmp.loginControl = newControl;
      });
      await update(fixture, (cmp) {
        checkProperties(cmp.formControl!, newControl);
      });
    });

    test('should set up validator', () async {
      await update(fixture, (cmp) {
        expect(cmp.loginControl.valid, false);
      });
    });

    test('should disable element', () async {
      final inputElement = query(fixture, 'input');
      expect(inputElement.disabled, false);
      await update(fixture, (cmp) => cmp.loginControl.markAsDisabled());
      expect(inputElement.disabled, true);
      await update(fixture, (cmp) => cmp.loginControl.markAsEnabled());
      expect(inputElement.disabled, false);
    });
  });

  group('NgFormControlInitTest', () {
    late ComponentFixture<NgFormControlInitTest> fixture;

    setUp(() async {
      fixture = await create(NgFormControlInitTestNgDef);
    });

    test('should call writeValue once with init value', () async {
      await update(fixture, (cmp) {
        final writeCalls = cmp.valueAccessor!.writeValueCalls;
        expect(writeCalls.length, 1);
        expect(writeCalls, ['Test']);
      });
    });
  });
}

@Component(
  selector: 'ng-form-control-test',
  imports: [
    formDirectives,
  ],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<div ngForm>
  <input [ngFormControl]="loginControl" #login="ngForm" #input required />
</div>
''',
)
class NgFormControlTest {
  @ViewChild('login')
  NgFormControl? formControl;

  Control<dynamic> loginControl = Control(null);
}

@Directive(selector: '[dummy]', providers: [
  ExistingProvider(ngValueAccessor, DummyControlValueAccessor, multi: true),
])
class DummyControlValueAccessor implements ControlValueAccessor<dynamic> {
  final writeValueCalls = <dynamic>[];

  @override
  void writeValue(dynamic obj) {
    writeValueCalls.add(obj);
  }

  @override
  void registerOnChange(ChangeFunction<dynamic> fn) {}
  @override
  void registerOnTouched(TouchFunction fn) {}
  @override
  void onDisabledChanged(bool isDisabled) {}
}

@Component(
  selector: 'ng-form-control-test',
  imports: [
    formDirectives,
    DummyControlValueAccessor,
  ],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<div ngForm>
  <input [ngFormControl]="loginControl" ngModel="Test" dummy />
</div>
''',
)
class NgFormControlInitTest {
  @ViewChild(DummyControlValueAccessor)
  DummyControlValueAccessor? valueAccessor;

  Control<dynamic> loginControl = Control('Test2');
}
