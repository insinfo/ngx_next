// Port of ngx_forms 9.0.0-dev.2 (ngforms 5.0.0-dev.3)
// `test/ng_control_name_test.dart`.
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

import 'ng_control_name_test.ngx.dart';
import 'util.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('NgControlNameTest', () {
    late ComponentFixture<NgControlNameTest> fixture;

    setUp(() async {
      fixture = await create(NgControlNameTestNgDef);
    });

    test('should reexport control properties', () async {
      await update(fixture, (cmp) {
        var controlName = cmp.controlName!;
        expect(controlName.control, cmp.controlModel);
        expect(controlName.value, cmp.controlModel.value);
        expect(controlName.valid, cmp.controlModel.valid);
        expect(controlName.errors, cmp.controlModel.errors);
        expect(controlName.pristine, cmp.controlModel.pristine);
        expect(controlName.dirty, cmp.controlModel.dirty);
        expect(controlName.touched, cmp.controlModel.touched);
        expect(controlName.untouched, cmp.controlModel.untouched);
      });
    });

    test('should disabled element', () async {
      final input = query(fixture, 'input');
      expect(input.disabled, false);
      await update(fixture, (cmp) => cmp.disabled = true);
      expect(input.disabled, true);
      await update(fixture, (cmp) => cmp.disabled = false);
      expect(input.disabled, false);
    });

    test('should reset element', () async {
      final input = query(fixture, 'input');
      await update(fixture, (cmp) => cmp.loginValue = 'new value');
      expect(input.value, 'new value');
      await update(fixture, (cmp) => cmp.controlName!.reset());
      expect(input.value, '');
    });
  });

  group('NgControl initialization test', () {
    late ComponentFixture<NgControlNameInitTest> fixture;

    setUp(() async {
      fixture = await create(NgControlNameInitTestNgDef);
    });

    test('should initialize with value and not null', () async {
      // Should not throw on initialization with a null value.
      await update(fixture, (cmp) {
        expect(cmp.controlName!.value, 'Test');
        expect(cmp.accessor!.value, 'Test');
      });
    });
  });
}

@Component(
  selector: 'ng-control-name-test',
  imports: [
    formDirectives,
  ],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<div [ngFormModel]="formModel">
  <input [ngControl]="'login'"
      [(ngModel)]="loginValue"
      #login="ngForm"
      #input
      required
      [ngDisabled]="disabled" />
</div>
''',
)
class NgControlNameTest {
  @ViewChild('login')
  NgControlName? controlName;

  String? loginValue;

  ControlGroup formModel = ControlGroup({'login': Control('login')});

  bool disabled = false;

  Control get controlModel => formModel.controls['login'] as Control;
}

@Component(
  selector: 'ng-control-name-accessor-test',
  imports: [
    formDirectives,
    TestAccessor,
  ],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<form>
  <input [ngControl]="'login'" [ngModel]="'Test'" test-accessor />
</form>
''',
)
class NgControlNameInitTest {
  @ViewChild(NgControlName)
  NgControlName? controlName;

  @ViewChild(TestAccessor)
  TestAccessor? accessor;
}

@Directive(
  selector: '[test-accessor]',
  providers: [
    ExistingProvider(ngValueAccessor, TestAccessor, multi: true),
  ],
)
class TestAccessor implements ControlValueAccessor<dynamic> {
  dynamic value;
  @override
  void writeValue(dynamic value) {
    if (value == null) {
      fail('Should not initialize value as null. When model has a value.');
    }
    this.value = value;
  }

  @override
  void onDisabledChanged(bool isDisabled) {}

  @override
  void registerOnChange(ChangeFunction<dynamic> f) {}

  @override
  void registerOnTouched(TouchFunction f) {}
}
