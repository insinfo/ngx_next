// Port of ngx_forms 9.0.0-dev.2 (ngforms 5.0.0-dev.3)
// `test/ng_form_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see
// lib/src/compat/forms/LICENSE.
//
// Adapted to ngx_next as integration_test.dart (TestBed over the server DOM,
// `imports:` instead of `directives:`, element handles instead of
// `dart:html` elements).
import 'package:ngx_next/common.dart';
import 'package:ngx_next/compat/ngx_forms/ngx_forms.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'ng_form_test.ngx.dart';
import 'util.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('NgForm', () {
    late ComponentFixture<NgFormTest> fixture;

    setUp(() async {
      fixture = await create(NgFormTestNgDef);
    });

    test('should reexport control properties', () async {
      await update(fixture, (cmp) {
        final form = cmp.form!;
        final formModel = cmp.formModel;
        expect(form.control, formModel);
        expect(form.value, formModel.value);
        expect(form.valid, formModel.valid);
        expect(form.errors, formModel.errors);
        expect(form.pristine, formModel.pristine);
        expect(form.dirty, formModel.dirty);
        expect(form.touched, formModel.touched);
        expect(form.untouched, formModel.untouched);
      });
    });

    group('addControl & addControlGroup', () {
      test('should create a control with the given name', () async {
        await update(fixture, (cmp) {
          expect(cmp.formModel.findPath(['person', 'login']), isNotNull);
        });
      });
    });

    group('removeControl & removeControlGroup', () {
      test('should remove control', () async {
        await update(fixture, (cmp) {
          cmp.needsLogin = false;
        });
        await update(fixture, (cmp) {
          expect(cmp.formModel.findPath(['person']), isNull);
          expect(cmp.formModel.findPath(['person', 'login']), isNull);
        });
      });
    });

    test('should set up sync validator', () {
      Map<String, dynamic> formValidator(_) => {'custom': true};
      var f = NgForm(
        [formValidator],
        fixture.componentInstance.changeDetectorRef,
      );
      expect(f.form!.errors, {'custom': true});
    });

    test('should disable child elements', () async {
      var readonlyComponent = fixture.componentInstance;
      final inputElement = queryAll(fixture, 'input')[1];
      expect(inputElement.disabled, false);
      expect(readonlyComponent.loginControlDir!.disabled, false);
      await update(fixture, (cmp) => cmp.disabled = true);
      expect(inputElement.disabled, true);
      expect(readonlyComponent.loginControlDir!.disabled, true);
      await update(fixture, (cmp) => cmp.disabled = false);
      expect(inputElement.disabled, false);
      expect(readonlyComponent.loginControlDir!.disabled, false);
    });
  });

  group('OnPush observed form status', () {
    group('with Control', () {
      late ComponentFixture<OnPushControlTest> fixture;

      setUp(() async {
        fixture = await create(OnPushControlTestNgDef);
      });

      test('should be valid before adding required control', () {
        expect(query(fixture, 'button').disabled, isFalse);
      });

      test('should be invalid after adding required control', () async {
        await update(fixture, (component) {
          component.requiresName = true;
        });
        expect(query(fixture, 'button').disabled, isTrue);
      });

      test('should be valid after removing required control', () async {
        await update(fixture, (component) {
          component.requiresName = true;
        });
        await update(fixture, (component) {
          component.requiresName = false;
        });
        expect(query(fixture, 'button').disabled, isFalse);
      });
    });

    group('with ControlGroup', () {
      late ComponentFixture<OnPushControlGroupTest> fixture;

      setUp(() async {
        fixture = await create(OnPushControlGroupTestNgDef);
      });

      test('should be valid before adding required control group', () {
        expect(query(fixture, 'button').disabled, isFalse);
      });

      test('should be invalid after adding required control group', () async {
        await update(fixture, (component) {
          component.requiresGroup = true;
        });
        expect(query(fixture, 'button').disabled, isTrue);
      });

      test('should be valid after removing required control group', () async {
        await update(fixture, (component) {
          component.requiresGroup = true;
        });
        await update(fixture, (component) {
          component.requiresGroup = false;
        });
        expect(query(fixture, 'button').disabled, isFalse);
      });
    });
  });
}

@Component(
  selector: 'ng-form-test',
  imports: [
    formDirectives,
    NgIf,
  ],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<div ngForm #form="ngForm" [ngDisabled]="disabled">
  <div [ngControlGroup]="'person'" *ngIf="needsLogin">
    <input [ngControl]="'login'" #login="ngForm" required />
    <input [ngControl]="'input'" #input />
  </div>
</div>
''',
)
class NgFormTest {
  NgFormTest(this.changeDetectorRef);

  final ChangeDetectorRef changeDetectorRef;

  @ViewChild('form')
  NgForm? form;

  @ViewChild('login')
  NgControlName? loginControlDir;

  bool disabled = false;
  bool needsLogin = true;

  ControlGroup get formModel => form!.form!;
}

@Component(
  selector: 'test',
  imports: [
    formDirectives,
    NgIf,
  ],
  template: '''
    <form #form="ngForm">
      <input *ngIf="requiresName" ngControl="name" required />
      <button #submit [disabled]="!form.valid!">
        Submit
      </button>
    </form>
  ''',
  changeDetection: ChangeDetectionStrategy.onPush,
)
class OnPushControlTest {
  OnPushControlTest(this._changeDetectorRef);

  final ChangeDetectorRef _changeDetectorRef;

  bool _requiresName = false;
  bool get requiresName => _requiresName;

  /// Assigning a field of an OnPush root component does not mark it dirty in
  /// ngx_next (as in Angular, unlike ngtest's `NgTestFixture.update`), so the
  /// setter does; the form status reaching the button afterwards is the
  /// forms' own `markForCheck` under test.
  set requiresName(bool value) {
    _requiresName = value;
    _changeDetectorRef.markForCheck();
  }
}

@Component(
  selector: 'test',
  imports: [
    formDirectives,
    NgIf,
  ],
  template: '''
    <form #form="ngForm">
      <div *ngIf="requiresGroup" ngControlGroup="info">
        <input ngControl="name" required />
      </div>
      <button #submit [disabled]="!form.valid!">
        Submit
      </button>
    </form>
  ''',
  changeDetection: ChangeDetectionStrategy.onPush,
)
class OnPushControlGroupTest {
  OnPushControlGroupTest(this._changeDetectorRef);

  final ChangeDetectorRef _changeDetectorRef;

  bool _requiresGroup = false;
  bool get requiresGroup => _requiresGroup;

  /// Assigning a field of an OnPush root component does not mark it dirty in
  /// ngx_next (as in Angular, unlike ngtest's `NgTestFixture.update`), so the
  /// setter does; the form status reaching the button afterwards is the
  /// forms' own `markForCheck` under test.
  set requiresGroup(bool value) {
    _requiresGroup = value;
    _changeDetectorRef.markForCheck();
  }
}
