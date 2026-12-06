// Port of ngx_forms 9.0.0-dev.2 (ngforms 5.0.0-dev.3)
// `test/accessor_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see
// lib/src/compat/forms/LICENSE.
//
// Adapted to ngx_next as integration_test.dart (TestBed over the server DOM,
// `imports:` instead of `directives:`); the accessor writes the element
// value through `ElementRef` + `Renderer` instead of an injected
// `HTMLElement`, and `ExistingProvider.forToken(token, X)` of the multi
// tokens is `ExistingProvider(token, X, multi: true)`.
import 'package:ngx_next/compat/ngx_forms/ngx_forms.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'accessor_test.ngx.dart';
import 'util.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('accessor test', () {
    test('should have error on invalid input', () async {
      final fixture = await create(AccessorTestComponentNgDef);

      await update(fixture, (AccessorTestComponent c) {
        var model = c.model!;
        (model.valueAccessor as IntValueAccessor).onChange('aaa');

        expect(model.value, null);
        expect(model.control.rawValue, 'aaa');
        expect(model.control.errors!.values.single, 'aaa');
        expect(model.control.errors!.keys.single, 'int-error');
      });
    });

    test('shouldn\'t have error on valid input', () async {
      final fixture = await create(AccessorTestComponentNgDef);

      await update(fixture, (AccessorTestComponent c) {
        var model = c.model!;
        (model.valueAccessor as IntValueAccessor).onChange('5');

        expect(c.value, 5);
        expect(model.value, 5);
        expect(model.control.rawValue, '5');
        expect(model.control.errors, null, reason: 'Valid value should not have an error');
      });
    });

    test('writes the model value to the element', () async {
      final fixture = await create(AccessorTestComponentNgDef);
      expect(query(fixture, 'input').value, '1');
    });
  });
}

@Component(
  selector: 'accessor-test',
  template: '<input type="text" integer [(ngModel)]="value">',
  imports: [IntValueAccessor, NgModel],
)
class AccessorTestComponent {
  @ViewChild(NgModel)
  NgModel? model;
  int? value = 1;
}

typedef ChangeFunctionSimple = dynamic Function(dynamic value);

@Directive(
  selector: 'input[integer]',
  providers: [
    ExistingProvider(ngValueAccessor, IntValueAccessor, multi: true),
    ExistingProvider(ngValidators, IntValueAccessor, multi: true),
  ],
)
class IntValueAccessor implements ControlValueAccessor<dynamic>, Validator {
  final ElementRef<Object> _elementRef;
  final Renderer _renderer;

  @HostListener('input')
  void onChangeBinding() => onChange(null);

  // ignore: prefer_function_declarations_over_variables
  ChangeFunctionSimple onChange = (_) {};

  @HostListener('blur')
  void touchHandler() {
    onTouched();
  }

  // ignore: prefer_function_declarations_over_variables
  TouchFunction onTouched = () {};

  IntValueAccessor(this._elementRef, this._renderer);

  @override
  void writeValue(dynamic value) {
    var normalizedValue = value!.toString();
    _renderer.setProperty(_elementRef.nativeElement, 'value', normalizedValue);
  }

  @override
  void registerOnChange(ChangeFunction<dynamic> fn) {
    onChange = (input) {
      final value = input as String;
      final result = int.tryParse(value);
      fn(result, rawValue: value);
    };
  }

  @override
  void registerOnTouched(TouchFunction fn) {
    onTouched = fn;
  }

  @override
  Map<String, dynamic>? validate(AbstractControl<dynamic> c) {
    if (c is Control && c.value == null && c.rawValue != null) {
      // We couldn't parse the input there must have been an error
      return {'int-error': c.rawValue};
    }
    return null;
  }

  @override
  void onDisabledChanged(bool isDisabled) {}
}
