// Port of ngx_forms 9.0.0-dev.2 (ngforms 5.0.0-dev.3)
// `test/ng_form_model_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see
// lib/src/compat/forms/LICENSE.
//
// Adapted to ngx_next as integration_test.dart (TestBed over the server DOM,
// `imports:` instead of `directives:`); `ExistingProvider.forToken(token, X)`
// and `ValueProvider.forToken(token, v)` of the multi token are
// `ExistingProvider(token, X, multi: true)` and
// `ValueProvider(token, v, multi: true)`.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/compat/ngx_forms/ngx_forms.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'ng_form_model_test.ngx.dart';
import 'util.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('NgFormModel', () {
    late ComponentFixture<NgFormModelTest> fixture;

    setUp(() async {
      fixture = await create(NgFormModelTestNgDef);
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

    group('addControl', () {
      test('should throw when no value accessor', () async {
        await update(fixture, (cmp) {
          var dir = NgControlName(cmp.form!, null, null);
          dir.name = 'login';
          expect(() => cmp.form!.addControl(dir), throwsWith('No value accessor for (login)'));
        });
      });

      test('should set up validators', () async {
        await update(fixture, (cmp) {
          // sync validators are set
          expect(cmp.formModel.hasError('required', ['login']), true);
          (cmp.formModel.findPath(['login']) as Control).updateValue('invalid value');
        });
      });

      test('should write value to the DOM', () async {
        await update(fixture, (cmp) {
          (cmp.formModel.findPath(['login']) as Control).updateValue('initValue');
          expect((cmp.loginControlDir!.valueAccessor as DummyControlValueAccessor).writtenValue, 'initValue');
        });
      });

      test(
          'should add the directive to the list of directives '
          'included in the form', () async {
        await update(fixture, (cmp) {
          expect(cmp.form!.directives, [cmp.loginControlDir]);
        });
      });
    });

    group('addControlGroup', () {
      test('should set up validator', () async {
        await update(fixture, (cmp) {
          (cmp.formModel.findPath(['passwords', 'password']) as Control).updateValue('somePassword');
          (cmp.formModel.findPath(['passwords', 'passwordConfirm']) as Control).updateValue('someOtherPassword');
        });

        await update(fixture, (cmp) {
          // sync validators are set
          expect(cmp.formModel.hasError('differentPasswords', ['passwords']), true);

          (cmp.formModel.findPath(['passwords', 'passwordConfirm']) as Control).updateValue('somePassword');

          expect(cmp.formModel.hasError('differentPasswords', ['passwords']), false);
        });
      });
    });

    group('removeControl', () {
      test(
          'should remove the directive to the list of directives included in '
          'the form', () async {
        await update(fixture, (cmp) {
          cmp.needsLogin = false;
        });

        await update(fixture, (cmp) {
          expect(cmp.form!.directives, isEmpty);
        });
      });
    });

    group('ngAfterChanges', () {
      test('should update dom values of all the directives', () async {
        await update(fixture, (cmp) {
          (cmp.formModel.findPath(['login']) as Control).updateValue('new value');
        });
        await update(fixture, (cmp) {
          expect((cmp.loginControlDir!.valueAccessor as DummyControlValueAccessor).writtenValue, 'new value');
        });
      });
    });
  });
}

@Component(
  selector: 'ng-form-model-test',
  imports: [
    formDirectives,
    DummyControlValueAccessor,
    MatchingPasswordsValidator,
    NgIf,
  ],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<div [ngFormModel]="formModel" #form="ngForm">
  <div *ngIf="needsLogin">
    <input [ngControl]="'login'" #login="ngForm" required dummy />
  </div>
  <div [ngControlGroup]="'passwords'" #passwords="ngForm" matchingPasswords>
  </div>
</div>
''',
)
class NgFormModelTest {
  @ViewChild('form')
  NgFormModel? form;

  @ViewChild('login')
  NgControlName? loginControlDir;

  @ViewChild('passwords')
  NgControlGroup? passwords;

  bool needsLogin = true;

  var formModel = ControlGroup({
    'login': Control<dynamic>(),
    'passwords': ControlGroup({'password': Control<dynamic>(), 'passwordConfirm': Control<dynamic>()})
  });
}

@Directive(selector: '[dummy]', providers: [
  ExistingProvider(ngValueAccessor, DummyControlValueAccessor, multi: true),
])
class DummyControlValueAccessor implements ControlValueAccessor<dynamic> {
  dynamic writtenValue;

  @override
  void writeValue(dynamic obj) {
    writtenValue = obj;
  }

  @override
  void registerOnChange(ChangeFunction<dynamic> fn) {}
  @override
  void registerOnTouched(TouchFunction fn) {}
  @override
  void onDisabledChanged(bool isDisabled) {}
}

@Directive(selector: '[matchingPasswords]', providers: [
  ValueProvider(ngValidators, MatchingPasswordsValidator.matchingPasswordsValidator, multi: true),
])
class MatchingPasswordsValidator {
  static Map<String, dynamic>? matchingPasswordsValidator(AbstractControl<dynamic> control) {
    if (control is! ControlGroup) throw StateError('Must be ControlGroup');
    var group = control;
    if (group.controls['password']!.value != group.controls['passwordConfirm']!.value) {
      return {'differentPasswords': true};
    } else {
      return null;
    }
  }
}
