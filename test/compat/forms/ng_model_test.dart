// Port of ngx_forms 9.0.0-dev.2 (ngforms 5.0.0-dev.3) `test/ng_model_test.dart`.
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

import 'ng_model_test.ngx.dart';
import 'util.dart';

// TODO(compat): ngx_next creates a component before the other directives of
// its host element are registered in the element injector, so a component
// injecting a directive of its own host element (here `NgControl`, provided
// by `NgModel`) fails with NG0201; Angular and AngularDart resolve such
// dependencies lazily. Unskip once the view generator registers the sibling
// directive factories before creating the component.
const _componentInjectsHostDirective =
    'ngx_next cannot inject the directives of a component host element into the component yet';

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('NgModelTest', () {
    late ComponentFixture<NgModelTest> fixture;

    setUp(() async {
      fixture = await create(NgModelTestNgDef);
    });

    test('should reexport control properties', () async {
      await update(fixture, (cmp) {
        var model = cmp.ngModel!;
        var control = model.control;
        expect(model.value, control.value);
        expect(model.valid, control.valid);
        expect(model.errors, control.errors);
        expect(model.pristine, control.pristine);
        expect(model.dirty, control.dirty);
        expect(model.touched, control.touched);
        expect(model.untouched, control.untouched);
      });
    });

    test('should set up validator', () async {
      await update(fixture, (cmp) {
        expect(cmp.ngModel!.errors, {'required': true});
        cmp.loginValue = 'someValue';
      });
      await update(fixture, (cmp) {
        expect(cmp.ngModel!.errors, isNull);
      });
    });
  });

  group('NgModelWithNgDisabledTest', skip: _componentInjectsHostDirective, () {
    late ComponentFixture<NgModelWithNgDisabledTestComponent> fixture;
    late NgModelWithNgDisabledTestComponent component;

    setUp(() async {
      fixture = await create(NgModelWithNgDisabledTestComponentNgDef);
      component = fixture.componentInstance;
    });

    test('disables component when ngDisabled initially true', () async {
      expect(component.editor!.isDisabled, isTrue);
    });

    test('enables component when ngDisabled changes to false', () async {
      await update(fixture, (cmp) {
        cmp.isDisabled = false;
      });
      expect(component.editor!.isDisabled, isFalse);
    });
  });

  // The same scenarios with a directive accessor (directives of an element
  // can inject each other in ngx_next).
  group('NgModelWithNgDisabledTest (directive accessor)', () {
    late ComponentFixture<NgModelWithNgDisabledDirectiveTest> fixture;

    setUp(() async {
      fixture = await create(NgModelWithNgDisabledDirectiveTestNgDef);
    });

    test('disables component when ngDisabled initially true', () async {
      expect(fixture.componentInstance.editor!.isDisabled, isTrue);
    });

    test('enables component when ngDisabled changes to false', () async {
      await update(fixture, (cmp) {
        cmp.isDisabled = false;
      });
      expect(fixture.componentInstance.editor!.isDisabled, isFalse);
    });
  });

  test('throws when violating the checkBinding contract (directive accessor)', () async {
    final fixture = await create(NgModelWithCheckBindingDirectiveTestNgDef);
    expect(fixture.componentInstance.value, isNull);

    fixture.componentInstance.value = 'Hello';
    expect(() => fixture.detectChanges(), throwsWith('NG0100'));
  });

  // ngdart's dev-mode `checkBinding` (`UnstableExpressionError`) is
  // ngx_next's dev-mode checkNoChanges pass (NG0100).
  test('throws when violating the checkBinding contract', skip: _componentInjectsHostDirective, () async {
    final fixture = await create(NgModelWithCheckBindingTestNgDef);
    expect(fixture.componentInstance.value, isNull);

    fixture.componentInstance.value = 'Hello';
    expect(
      () => fixture.detectChanges(),
      throwsWith('NG0100'),
      reason: 'Should throw due to checkBinding',
    );
  });
}

@Component(
  selector: 'ng-model-test',
  imports: [
    formDirectives,
  ],
  template: '''
    <div ngForm>
      <input [(ngModel)]="loginValue" #login="ngForm" required />
    </div>
  ''',
)
class NgModelTest {
  @ViewChild('login')
  NgModel? ngModel;

  String? loginValue;
}

@Component(
  selector: 'test',
  imports: [
    CustomEditorWithNgModelSupport,
    NgModel,
  ],
  template: '''
    <custom-editor-with-ng-model [(ngModel)]="value">
    </custom-editor-with-ng-model>
  ''',
)
class NgModelWithCheckBindingTest {
  String? value;
}

@Component(
  selector: 'test',
  imports: [
    CustomEditorWithNgModelSupport,
    NgModel,
  ],
  template: '''
    <custom-editor-with-ng-model
        #editor
        [(ngModel)]="value" [ngDisabled]="isDisabled">
    </custom-editor-with-ng-model>
  ''',
)
class NgModelWithNgDisabledTestComponent {
  String? value;
  bool isDisabled = true;

  @ViewChild('editor')
  CustomEditorWithNgModelSupport? editor;
}

@Component(
  selector: 'custom-editor-with-ng-model',
  template: '',
)
class CustomEditorWithNgModelSupport implements ControlValueAccessor<String> {
  final NgControl _ngControl;
  late ChangeFunction<String> _onChange;

  /// Whether or not the component is disabled.
  ///
  /// Typically, the disabled state would render differently, but for testing
  /// purposes we just set a boolean.
  bool isDisabled = false;

  CustomEditorWithNgModelSupport(this._ngControl) {
    _ngControl.valueAccessor = this;
  }

  @override
  void writeValue(String? value) {
    // Example of bad behavior. We are, synchronously, receiving a write coming
    // from ngModel.model=, and synchronously, responding back to ngModel, which
    // in turn, synchronously, talks back via StreamController(sync: true).
    if (value == 'Hello') {
      value = 'Goodbye';
      _onChange(value);
    }
  }

  @override
  void onDisabledChanged(bool isDisabled) {
    this.isDisabled = isDisabled;
  }

  @override
  void registerOnChange(ChangeFunction<String> function) {
    _onChange = function;
  }

  @override
  void registerOnTouched(TouchFunction fn) {}
}

@Component(
  selector: 'test',
  imports: [CustomEditorDirective, NgModel],
  template: '''
    <div customEditor [(ngModel)]="value"></div>
  ''',
)
class NgModelWithCheckBindingDirectiveTest {
  String? value;
}

@Component(
  selector: 'test',
  imports: [CustomEditorDirective, NgModel],
  template: '''
    <div customEditor [(ngModel)]="value" [ngDisabled]="isDisabled"></div>
  ''',
)
class NgModelWithNgDisabledDirectiveTest {
  String? value;
  bool isDisabled = true;

  @ViewChild(CustomEditorDirective)
  CustomEditorDirective? editor;
}

/// [CustomEditorWithNgModelSupport] as a directive.
@Directive(selector: '[customEditor]')
class CustomEditorDirective extends CustomEditorWithNgModelSupport {
  CustomEditorDirective(NgControl ngControl) : super(ngControl);
}
