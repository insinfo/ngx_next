// Port of ngx_forms 9.0.0-dev.2 (ngforms 5.0.0-dev.3)
// `test/memorized_form_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see
// lib/src/compat/forms/LICENSE.
//
// Adapted to ngx_next as integration_test.dart (TestBed over the server DOM,
// `imports:` instead of `directives:`).
import 'package:ngx_next/common.dart';
import 'package:ngx_next/compat/ngx_forms/ngx_forms.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'memorized_form_test.ngx.dart';
import 'util.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('MemorizedForm', () {
    group('Controls', () {
      late ComponentFixture<TestControlComponent> fixture;
      late TestControlComponent readonlyCmp;

      void showControls(TestControlComponent component, bool show) {
        component
          ..showInputOne = show
          ..showInputTwo = show;
      }

      setUp(() async {
        fixture = await create(TestControlComponentNgDef);
        readonlyCmp = fixture.componentInstance;
      });

      test('Initial should have no controls', () async {
        expect(readonlyCmp.form!.form!.controls.length, 0);
        expect(readonlyCmp.form!.value, <String, dynamic>{});
      });

      test('Adding controls adds them to the form', () async {
        await update(fixture, (component) {
          component.one = 'one';
          showControls(component, true);
        });
        expect(readonlyCmp.form!.form!.controls.length, 2);
        expect(readonlyCmp.form!.value, {'one': 'one', 'two': null});
      });

      test('Adding then removing controls does not remove control', () async {
        await update(fixture, (component) {
          component.one = 'one';
          showControls(component, true);
        });
        await update(fixture, (component) => showControls(component, false));

        expect(readonlyCmp.form!.form!.controls.length, 2);
        expect(readonlyCmp.form!.value, {'one': 'one', 'two': null});
      });

      test('Readding a control preserves the value', () async {
        await update(fixture, (component) => showControls(component, true));
        await update(fixture, (component) => (component.form!.controls!['two'] as Control).updateValue('two'));
        await update(fixture, (component) => showControls(component, false));
        await update(fixture, (component) => showControls(component, true));
        expect(readonlyCmp.form!.form!.controls.length, 2);
        expect(readonlyCmp.form!.value, {'one': null, 'two': 'two'}, reason: 'Should still have the same values');
      });
    });

    group('ControlGroup', () {
      late ComponentFixture<TestGroupComponent> fixture;
      late TestGroupComponent readonlyCmp;

      void showGroups(TestGroupComponent component, bool show) {
        component
          ..showGroupOne = show
          ..showGroupTwo = show;
      }

      setUp(() async {
        fixture = await create(TestGroupComponentNgDef);
        readonlyCmp = fixture.componentInstance;
      });

      test('Initial should have no controls', () {
        expect(readonlyCmp.form!.form!.controls.length, 0);
        expect(readonlyCmp.form!.value, <String, dynamic>{});
      });

      test('Adding control groups adds them to the form', () async {
        await update(fixture, (component) {
          component.one = 'one';
          showGroups(component, true);
        });
        expect(readonlyCmp.form!.form!.controls.length, 2);
        expect(readonlyCmp.form!.value, {
          'one': {'one': 'one'},
          'two': {'two': null}
        });
      });

      test('Adding then removing control groups does not remove control', () async {
        await update(fixture, (component) {
          component.one = 'one';
          showGroups(component, true);
        });
        await update(fixture, (component) => showGroups(component, false));
        expect(readonlyCmp.form!.form!.controls.length, 2);
        expect(readonlyCmp.form!.value, {
          'one': {'one': 'one'},
          'two': {'two': null}
        });
      });

      test('Readding a control group preserves the value', () async {
        await update(fixture, (component) => showGroups(component, true));
        await update(
            fixture,
            (component) =>
                ((component.form!.controls!['two'] as ControlGroup).controls['two'] as Control).updateValue('two'));
        await update(fixture, (component) => showGroups(component, false));
        await update(fixture, (component) => showGroups(component, true));

        expect(readonlyCmp.form!.form!.controls.length, 2);
        expect(
            readonlyCmp.form!.value,
            {
              'one': {'one': null},
              'two': {'two': 'two'}
            },
            reason: 'Should still have the same values');
      });
    });
  });
}

@Component(
  selector: 'test-control-component',
  imports: [MemorizedForm, formDirectives, NgIf],
  template: r'''
<div memorizedForm>
  <div *ngIf="showInputOne">One: <input ngControl="one" [ngModel]="one"></div>
  <div *ngIf="showInputTwo">Two: <input ngControl="two"></div>
</div>
''',
)
class TestControlComponent {
  String? one;
  var showInputOne = false;
  bool showInputTwo = false;

  // TODO(compat): `@ViewChild(NgForm)` in ngforms: queries by type match the
  // providers of an element too (MemorizedForm provides NgForm), but the
  // ngx_next compiler resolves type queries to directive types only.
  @ViewChild(MemorizedForm)
  NgForm? form;
}

@Component(
  selector: 'test-group-component',
  imports: [MemorizedForm, formDirectives, NgIf],
  template: r'''
<div memorizedForm>
  <div *ngIf="showGroupOne" ngControlGroup="one">One: <input ngControl="one" [ngModel]="one"></div>
  <div *ngIf="showGroupTwo" ngControlGroup="two">Two: <input ngControl="two"></div>
</div>
''',
)
class TestGroupComponent {
  String? one;
  var showGroupOne = false;
  bool showGroupTwo = false;

  // TODO(compat): `@ViewChild(NgForm)` in ngforms: queries by type match the
  // providers of an element too (MemorizedForm provides NgForm), but the
  // ngx_next compiler resolves type queries to directive types only.
  @ViewChild(MemorizedForm)
  NgForm? form;
}
