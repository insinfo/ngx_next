// Port of angular/packages/forms/signals/test/node/compat/
// compat_validation_error.spec.ts.
import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/forms/signals/compat/validation_errors.dart';
import 'package:test/test.dart';

import 'compat_util.dart';

void main() {
  group('destroy\$', () {
    test('converts an error to a custom error', () {
      final control = FormControl<Object?>(null);
      expect(ce(reactiveErrorsToSignalErrors({'min': true}, control)), [compatError('min', true, control)]);
    });

    test('converts multiple errors', () {
      final control = FormControl<Object?>(null);
      expect(
        ce(reactiveErrorsToSignalErrors({
          'min': true,
          'max': {'max': 1, 'actual': 0},
        }, control)),
        [
          compatError('min', true, control),
          compatError('max', {'max': 1, 'actual': 0}, control),
        ],
      );
    });
  });

  group('extracts validation errors', () {
    ValidationErrors failingValidator(AbstractControl<Object?> c) => {'fail': true};

    test('should extract errors from nested controls', () {
      final cityControl = FormControl<String?>('', failingValidator);
      final catControl = FormControl<String?>('', failingValidator);
      final fg = FormGroup({
        'name': FormControl<String?>(''),
        'address': FormGroup({'city': cityControl}),
        'cats': FormArray([catControl]),
      });

      expect(ce(extractNestedReactiveErrors(fg)), [
        compatError('fail', true, cityControl),
        compatError('fail', true, catControl),
      ]);
    });

    test('should extract errors from the actual control', () {
      final control = FormControl<int?>(1, failingValidator);
      expect(ce(extractNestedReactiveErrors(control)), [compatError('fail', true, control)]);
    });

    test('should extract errors from the a group', () {
      final control = FormGroup({}, failingValidator);
      expect(ce(extractNestedReactiveErrors(control)), [compatError('fail', true, control)]);
    });
  });

  group('signalErrorsToValidationErrors', () {
    test('should return null for empty errors array', () {
      expect(signalErrorsToValidationErrors([]), isNull);
    });

    test('should convert standard ValidationError to an object matching its kind', () {
      final error = ValidationError('required', message: 'Field is required');
      expect(signalErrorsToValidationErrors([error]), {'required': error});
    });

    test('should unwrap CompatValidationError context', () {
      final control = FormControl<Object?>(null);
      final errorDetails = {'min': 10, 'actual': 5};
      final compatError = CompatValidationError(kind: 'min', context: errorDetails, control: control);
      expect(signalErrorsToValidationErrors([compatError]), {'min': errorDetails});
    });

    test('should handle mixed standard and compat errors', () {
      final control = FormControl<Object?>(null);
      final requiredError = ValidationError('required');
      final minDetails = {'min': 10, 'actual': 5};
      final minCompatError = CompatValidationError(kind: 'min', context: minDetails, control: control);
      expect(signalErrorsToValidationErrors([requiredError, minCompatError]), {
        'required': requiredError,
        'min': minDetails,
      });
    });

    test('should let the last error of the same kind win', () {
      final error1 = ValidationError('custom', message: 'error 1');
      final error2 = ValidationError('custom', message: 'error 2');
      expect(signalErrorsToValidationErrors([error1, error2]), {'custom': error2});
    });
  });
}
