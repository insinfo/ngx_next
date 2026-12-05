// Port of angular/packages/forms/test/validators_spec.ts.
//
// Mapping notes:
// * `new FormControl(undefined)` → `FormControl(null)` (Dart has no
//   `undefined`).
// * Observables → Streams. RxJS `of(x)` delivers synchronously; Dart
//   streams deliver asynchronously, so the "observables" cases await the
//   first value instead of reading it synchronously.
// * `timer(n)` → `Future.delayed`.
import 'dart:async';

import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/forms/validators.dart' show normalizeAsyncValidators;
import 'package:test/test.dart';

ValidatorFn validator(String key, Object? error) {
  return (AbstractControl<Object?> c) {
    final r = <String, Object?>{};
    r[key] = error;
    return r;
  };
}

class AsyncValidatorDirective with AsyncValidator {
  AsyncValidatorDirective(this.expected, this.error);

  final String expected;
  final Object? error;

  @override
  Object validate(AbstractControl<Object?> c) {
    final controller = StreamController<ValidationErrors?>();
    final err = expected != c.value ? error as ValidationErrors? : null;
    controller.add(err);
    controller.close();
    return controller.stream;
  }
}

/// Subscribes to the stream returned by an async validator and returns the
/// first emitted value (RxJS `.pipe(first()).subscribe(...)`).
Future<ValidationErrors?> firstErrors(Object result) => (result as Stream<ValidationErrors?>).first;

void main() {
  group('Validators', () {
    group('min', () {
      test('should not error on an empty string', () {
        expect(Validators.min(2)(FormControl('')), isNull);
      });

      test('should not error on null', () {
        expect(Validators.min(2)(FormControl(null)), isNull);
      });

      test('should not error on undefined', () {
        expect(Validators.min(2)(FormControl<Object?>(null)), isNull);
      });

      test('should return null if NaN after parsing', () {
        expect(Validators.min(2)(FormControl('a')), isNull);
      });

      test('should return a validation error on small values', () {
        expect(Validators.min(2)(FormControl(1)), {
          'min': {'min': 2, 'actual': 1}
        });
      });

      test('should return a validation error on small values converted from strings', () {
        expect(Validators.min(2)(FormControl('1')), {
          'min': {'min': 2, 'actual': '1'}
        });
      });

      test('should not error on small float number validation', () {
        expect(Validators.min(1.2)(FormControl(1.25)), isNull);
      });

      test('should not error on equal float values', () {
        expect(Validators.min(1.25)(FormControl(1.25)), isNull);
      });

      test('should return a validation error on big values', () {
        expect(Validators.min(1.25)(FormControl(1.2)), {
          'min': {'min': 1.25, 'actual': 1.2},
        });
      });

      test('should not error on big values', () {
        expect(Validators.min(2)(FormControl(3)), isNull);
      });

      test('should not error on equal values', () {
        expect(Validators.min(2)(FormControl(2)), isNull);
      });

      test('should not error on equal values when value is string', () {
        expect(Validators.min(2)(FormControl('2')), isNull);
      });

      // Not ported: 'should validate as expected when min value is a string',
      // 'should return null if min value is undefined' and 'should return
      // null if min value is null' pass a non-number through `as any`;
      // `Validators.min` takes a `num` in Dart.
    });

    group('max', () {
      test('should not error on an empty string', () {
        expect(Validators.max(2)(FormControl('')), isNull);
      });

      test('should not error on null', () {
        expect(Validators.max(2)(FormControl(null)), isNull);
      });

      test('should not error on undefined', () {
        expect(Validators.max(2)(FormControl<Object?>(null)), isNull);
      });

      test('should return null if NaN after parsing', () {
        expect(Validators.max(2)(FormControl('aaa')), isNull);
      });

      test('should not error on small float number validation', () {
        expect(Validators.max(1.2)(FormControl(1.15)), isNull);
      });

      test('should not error on equal float values', () {
        expect(Validators.max(1.25)(FormControl(1.25)), isNull);
      });

      test('should return a max validation error on decimal values', () {
        expect(Validators.max(1.25)(FormControl(1.3)), {
          'max': {'max': 1.25, 'actual': 1.3},
        });
      });

      test('should return a max validation error on integer', () {
        expect(Validators.max(2)(FormControl(3)), {
          'max': {'max': 2, 'actual': 3}
        });
      });

      test('should return a max validation error values converted from strings', () {
        expect(Validators.max(2)(FormControl('3')), {
          'max': {'max': 2, 'actual': '3'}
        });
      });

      test('should not error on small values', () {
        expect(Validators.max(2)(FormControl(1)), isNull);
      });

      test('should not error on equal values', () {
        expect(Validators.max(2)(FormControl(2)), isNull);
      });

      test('should not error on equal values when value is string', () {
        expect(Validators.max(2)(FormControl('2')), isNull);
      });

      // Not ported: the 'max value is a string/undefined/null' cases (`as
      // any` casts; `Validators.max` takes a `num` in Dart).
    });

    group('required', () {
      test('should error on an empty string', () {
        expect(Validators.required(FormControl('')), {'required': true});
      });

      test('should error on null', () {
        expect(Validators.required(FormControl(null)), {'required': true});
      });

      test('should not error on undefined', () {
        expect(Validators.required(FormControl<Object?>(null)), {'required': true});
      });

      test('should not error on a non-empty string', () {
        expect(Validators.required(FormControl('not empty')), isNull);
      });

      test('should accept zero as valid', () {
        expect(Validators.required(FormControl(0)), isNull);
      });

      test('should error on an empty array', () {
        expect(Validators.required(FormControl(<Object?>[])), {'required': true});
      });

      test('should not error on a non-empty array', () {
        expect(Validators.required(FormControl([1, 2])), isNull);
      });

      test('should not error on an object containing a length attribute that is zero', () {
        expect(Validators.required(FormControl({'id': 1, 'length': 0, 'width': 0})), isNull);
      });

      test('should error on an empty set', () {
        expect(Validators.required(FormControl(<Object?>{})), {'required': true});
      });

      test('should not error on a non-empty set', () {
        expect(Validators.required(FormControl({1, 2})), isNull);
      });

      test('should not error on an object containing a size attribute that is zero', () {
        expect(Validators.required(FormControl({'id': 1, 'size': 0, 'width': 0})), isNull);
      });
    });

    group('requiredTrue', () {
      test('should error on false', () {
        expect(Validators.requiredTrue(FormControl(false)), {'required': true});
      });

      test('should not error on true', () {
        expect(Validators.requiredTrue(FormControl(true)), isNull);
      });
    });

    group('email', () {
      test('should not error on an empty string', () {
        expect(Validators.email(FormControl('')), isNull);
      });

      test('should not error on null', () {
        expect(Validators.email(FormControl(null)), isNull);
      });

      test('should error on invalid email', () {
        expect(Validators.email(FormControl('some text')), {'email': true});
      });

      test('should not error on valid email', () {
        expect(Validators.email(FormControl('test@gmail.com')), isNull);
      });
    });

    group('minLength', () {
      test('should not error on an empty string', () {
        expect(Validators.minLength(2)(FormControl('')), isNull);
      });

      test('should not error on null', () {
        expect(Validators.minLength(2)(FormControl(null)), isNull);
      });

      test('should not error on undefined', () {
        expect(Validators.minLength(2)(FormControl<Object?>(null)), isNull);
      });

      test('should not error on empty array', () {
        expect(Validators.minLength(2)(FormControl(<Object?>[])), isNull);
      });

      test('should not error on valid strings', () {
        expect(Validators.minLength(2)(FormControl('aa')), isNull);
      });

      test('should error on short strings', () {
        expect(Validators.minLength(2)(FormControl('a')), {
          'minlength': {'requiredLength': 2, 'actualLength': 1},
        });
      });

      test('should not error when FormArray has valid length', () {
        final fa = FormArray([FormControl(''), FormControl('')]);
        expect(Validators.minLength(2)(fa), isNull);
      });

      test('should error when FormArray has invalid length', () {
        final fa = FormArray([FormControl('')]);
        expect(Validators.minLength(2)(fa), {
          'minlength': {'requiredLength': 2, 'actualLength': 1},
        });
      });

      test('should always return null with numeric values', () {
        expect(Validators.minLength(1)(FormControl(0)), isNull);
        expect(Validators.minLength(1)(FormControl(1)), isNull);
        expect(Validators.minLength(1)(FormControl(-1)), isNull);
        expect(Validators.minLength(1)(FormControl(1)), isNull);
      });

      // Adapted: JavaScript duck-types any object with a numeric `length`;
      // the Dart counterpart of "a value with a numeric length" is an
      // Iterable.
      test('should trigger validation for an object that contains numeric length property', () {
        final value = Iterable<int>.generate(5, (i) => i + 1);
        expect(Validators.minLength(1)(FormControl(value)), isNull);
        expect(Validators.minLength(10)(FormControl(value)), {
          'minlength': {'requiredLength': 10, 'actualLength': 5},
        });
      });

      test('should return null when passing a boolean', () {
        expect(Validators.minLength(1)(FormControl(true)), isNull);
        expect(Validators.minLength(1)(FormControl(false)), isNull);
      });

      test('should trigger validation for an object that contains numeric size property', () {
        final value = {1, 2, 3, 4, 5};
        expect(Validators.minLength(1)(FormControl(value)), isNull);
        expect(Validators.minLength(10)(FormControl(value)), {
          'minlength': {'requiredLength': 10, 'actualLength': 5},
        });
      });

      test('should not error on empty set', () {
        final value = <Object?>{};
        expect(Validators.minLength(1)(FormControl(value)), isNull);
      });
    });

    group('maxLength', () {
      test('should not error on an empty string', () {
        expect(Validators.maxLength(2)(FormControl('')), isNull);
      });

      test('should not error on null', () {
        expect(Validators.maxLength(2)(FormControl(null)), isNull);
      });

      test('should not error on undefined', () {
        expect(Validators.maxLength(2)(FormControl<Object?>(null)), isNull);
      });

      test('should not error on valid strings', () {
        expect(Validators.maxLength(2)(FormControl('aa')), isNull);
      });

      test('should error on long strings', () {
        expect(Validators.maxLength(2)(FormControl('aaa')), {
          'maxlength': {'requiredLength': 2, 'actualLength': 3},
        });
      });

      test('should not error when FormArray has valid length', () {
        final fa = FormArray([FormControl(''), FormControl('')]);
        expect(Validators.maxLength(2)(fa), isNull);
      });

      test('should error when FormArray has invalid length', () {
        final fa = FormArray([FormControl(''), FormControl('')]);
        expect(Validators.maxLength(1)(fa), {
          'maxlength': {'requiredLength': 1, 'actualLength': 2},
        });
      });

      test('should always return null with numeric values', () {
        expect(Validators.maxLength(1)(FormControl(0)), isNull);
        expect(Validators.maxLength(1)(FormControl(1)), isNull);
        expect(Validators.maxLength(1)(FormControl(-1)), isNull);
        expect(Validators.maxLength(1)(FormControl(1)), isNull);
      });

      // Adapted: see the minLength counterpart (Iterable instead of a
      // duck-typed `{length: 5}` object).
      test('should trigger validation for an object that contains numeric length property', () {
        final value = Iterable<int>.generate(5, (i) => i + 1);
        expect(Validators.maxLength(10)(FormControl(value)), isNull);
        expect(Validators.maxLength(1)(FormControl(value)), {
          'maxlength': {'requiredLength': 1, 'actualLength': 5},
        });
      });

      test('should trigger validation for an object that contains numeric size property', () {
        final value = {1, 2, 3, 4, 5};
        expect(Validators.maxLength(10)(FormControl(value)), isNull);
        expect(Validators.maxLength(1)(FormControl(value)), {
          'maxlength': {'requiredLength': 1, 'actualLength': 5},
        });
      });

      test('should return null when passing a boolean', () {
        expect(Validators.maxLength(1)(FormControl(true)), isNull);
        expect(Validators.maxLength(1)(FormControl(false)), isNull);
      });
    });

    group('pattern', () {
      test('should not error on an empty string', () {
        expect(Validators.pattern('[a-zA-Z ]+')(FormControl('')), isNull);
      });

      test('should not error on null', () {
        expect(Validators.pattern('[a-zA-Z ]+')(FormControl(null)), isNull);
      });

      test('should not error on undefined', () {
        expect(Validators.pattern('[a-zA-Z ]+')(FormControl<Object?>(null)), isNull);
      });

      test('should not error on null value and "null" pattern', () {
        expect(Validators.pattern('null')(FormControl(null)), isNull);
      });

      test('should not error on valid strings', () {
        expect(Validators.pattern('[a-zA-Z ]*')(FormControl('aaAA')), isNull);
      });

      test('should error on failure to match string', () {
        expect(Validators.pattern('[a-zA-Z ]*')(FormControl('aaa0')), {
          'pattern': {'requiredPattern': r'^[a-zA-Z ]*$', 'actualValue': 'aaa0'},
        });
      });

      test('should accept RegExp object', () {
        final pattern = RegExp('[a-zA-Z ]+');
        expect(Validators.pattern(pattern)(FormControl('aaAA')), isNull);
      });

      test('should error on failure to match RegExp object', () {
        final pattern = RegExp(r'^[a-zA-Z ]*$');
        expect(Validators.pattern(pattern)(FormControl('aaa0')), {
          'pattern': {'requiredPattern': r'/^[a-zA-Z ]*$/', 'actualValue': 'aaa0'},
        });
      });

      test('should not error on "null" pattern', () {
        expect(Validators.pattern(null)(FormControl('aaAA')), isNull);
      });

      test('should not error on "undefined" pattern', () {
        expect(Validators.pattern(null)(FormControl('aaAA')), isNull);
      });

      test('should work with pattern string containing both boundary symbols', () {
        expect(Validators.pattern(r'^[aA]*$')(FormControl('aaAA')), isNull);
      });

      test('should work with pattern string containing only start boundary symbols', () {
        expect(Validators.pattern('^[aA]*')(FormControl('aaAA')), isNull);
      });

      test('should work with pattern string containing only end boundary symbols', () {
        expect(Validators.pattern(r'[aA]*$')(FormControl('aaAA')), isNull);
      });

      test('should work with pattern string not containing any boundary symbols', () {
        expect(Validators.pattern('[aA]*')(FormControl('aaAA')), isNull);
      });
    });

    group('compose', () {
      test('should return null when given null', () {
        expect(Validators.compose(null), isNull);
      });

      test('should collect errors from all the validators', () {
        final c = Validators.compose([validator('a', true), validator('b', true)])!;
        expect(c(FormControl('')), {'a': true, 'b': true});
      });

      test('should run validators left to right', () {
        final c = Validators.compose([validator('a', 1), validator('a', 2)])!;
        expect(c(FormControl('')), {'a': 2});
      });

      test('should return null when no errors', () {
        final c = Validators.compose([Validators.nullValidator, Validators.nullValidator])!;
        expect(c(FormControl('')), isNull);
      });

      test('should ignore nulls', () {
        final c = Validators.compose([null, Validators.required])!;
        expect(c(FormControl('')), {'required': true});
      });
    });

    group('composeAsync', () {
      group('promises', () {
        AsyncValidatorFn promiseValidator(Map<String, Object?> response) {
          return (AbstractControl<Object?> c) {
            final res = c.value != 'expected' ? response : null;
            return Future<ValidationErrors?>.value(res);
          };
        }

        test('should return null when given null', () {
          expect(Validators.composeAsync(null), isNull);
        });

        test('should collect errors from all the validators', () async {
          final v = Validators.composeAsync([
            promiseValidator({'one': true}),
            promiseValidator({'two': true}),
          ])!;

          final errorMap = await firstErrors(v(FormControl('invalid')));
          expect(errorMap, {'one': true, 'two': true});
        });

        test('should normalize and evaluate async validator-directives correctly', () async {
          final normalizedValidators = normalizeAsyncValidators([
            AsyncValidatorDirective('expected', {'one': true}),
          ]);
          final validatorFn = Validators.composeAsync(normalizedValidators)!;

          final errorMap = await firstErrors(validatorFn(FormControl('invalid')));
          expect(errorMap, {'one': true});
        });

        test('should return null when no errors', () async {
          final v = Validators.composeAsync([promiseValidator({'one': true})])!;

          final errorMap = await firstErrors(v(FormControl('expected')));
          expect(errorMap, isNull);
        });

        test('should ignore nulls', () async {
          final v = Validators.composeAsync([promiseValidator({'one': true}), null])!;

          final errorMap = await firstErrors(v(FormControl('invalid')));
          expect(errorMap, {'one': true});
        });
      });

      group('observables', () {
        AsyncValidatorFn observableValidator(Map<String, Object?> response) {
          return (AbstractControl<Object?> c) {
            final res = c.value != 'expected' ? response : null;
            return Stream<ValidationErrors?>.value(res);
          };
        }

        test('should return null when given null', () {
          expect(Validators.composeAsync(null), isNull);
        });

        // RxJS `of()` emits synchronously; Dart streams emit asynchronously,
        // so the following cases await the first value.
        test('should collect errors from all the validators', () async {
          final v = Validators.composeAsync([
            observableValidator({'one': true}),
            observableValidator({'two': true}),
          ])!;

          final errorMap = await firstErrors(v(FormControl('invalid')));
          expect(errorMap, {'one': true, 'two': true});
        });

        test('should normalize and evaluate async validator-directives correctly', () async {
          final normalizedValidators = normalizeAsyncValidators([
            AsyncValidatorDirective('expected', {'one': true}),
          ]);
          final validatorFn = Validators.composeAsync(normalizedValidators)!;

          final errorMap = await firstErrors(validatorFn(FormControl('invalid')));
          expect(errorMap, {'one': true});
        });

        test('should return null when no errors', () async {
          final v = Validators.composeAsync([observableValidator({'one': true})])!;

          final errorMap = await firstErrors(v(FormControl('expected')));
          expect(errorMap, isNull);
        });

        test('should ignore nulls', () async {
          final v = Validators.composeAsync([observableValidator({'one': true}), null])!;

          final errorMap = await firstErrors(v(FormControl('invalid')));
          expect(errorMap, {'one': true});
        });

        test('should wait for all validators before setting errors', () async {
          AsyncValidatorFn getTimerObs(int time, Map<String, Object?> errorMap) {
            return (AbstractControl<Object?> c) => Future<ValidationErrors?>.delayed(
                  Duration(milliseconds: time),
                  () => errorMap,
                ).asStream();
          }

          final v = Validators.composeAsync([
            getTimerObs(50, {'one': true}),
            getTimerObs(150, {'two': true}),
          ])!;

          var received = false;
          ValidationErrors? errorMap;
          firstErrors(v(FormControl('invalid'))).then((errors) {
            received = true;
            errorMap = errors;
          });

          await Future<void>.delayed(const Duration(milliseconds: 100));
          expect(received, isFalse, reason: 'Expected errors not to be set until all validators came back.');

          await Future<void>.delayed(const Duration(milliseconds: 100));
          expect(received, isTrue);
          expect(errorMap, {'one': true, 'two': true},
              reason: 'Expected errors to merge once all validators resolved.');
        });
      });
    });
  });
}
