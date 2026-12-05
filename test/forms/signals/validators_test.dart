// Port of angular/packages/forms/signals/test/node/api/validators/*.spec.ts
// (required, min, max, min_length, max_length, pattern, email, min_date,
// max_date, validation_errors). Dart `DateTime` cannot be an "invalid date",
// so the `handles invalid dates` specs have no equivalent.
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/forms/signals/signals.dart';
import 'package:test/test.dart';

import 'test_util.dart';

typedef M = Map<String, Object?>;

/// Structural description of an error including the built-in payload.
List<Object?> d(List<ValidationError> errors) => [
      for (final e in errors)
        (
          e.runtimeType,
          e.kind,
          identityHashCode(e.fieldTree),
          e.message,
          switch (e) {
            MinValidationError(:final min) => min,
            MaxValidationError(:final max) => max,
            MinLengthValidationError(:final minLength) => minLength,
            MaxLengthValidationError(:final maxLength) => maxLength,
            PatternValidationError(:final pattern) => pattern.pattern,
            MinDateValidationError(:final minDate) => minDate,
            MaxDateValidationError(:final maxDate) => maxDate,
            _ => null,
          }
        ),
    ];

M cat([Object? age = 4]) => {'name': 'pirojok-the-cat', 'age': age};

void main() {
  group('required validator', () {
    test('treats null, empty string, false, NaN, and infinite numbers as empty', () {
      final f = form(
          signal<M>({
            'nullable': null,
            'text': '',
            'checkbox': false,
            'num': double.nan,
            'posInf': double.infinity,
            'negInf': double.negativeInfinity,
          }), (p) {
        for (final k in ['nullable', 'text', 'checkbox', 'num', 'posInf', 'negInf']) {
          required(p[k]);
        }
      }, opts());
      for (final k in ['nullable', 'text', 'checkbox', 'num', 'posInf', 'negInf']) {
        expect(d(f[k]().errors()), d([requiredError(fieldTree: f[k])]), reason: k);
      }
    });

    test('treats 0, an empty array and other filled values as non-empty', () {
      final f = form(signal<M>({'zero': 0, 'list': <String>[], 'checkbox': true, 'text': 'a'}), (p) {
        for (final k in ['zero', 'list', 'checkbox', 'text']) {
          required(p[k]);
        }
      }, opts());
      for (final k in ['zero', 'list', 'checkbox', 'text']) {
        expect(f[k]().errors(), isEmpty, reason: k);
      }
    });

    test('returns required Error when the value is not present', () {
      final f = form(signal<M>({'name': ''}), (p) => required(p['name']), opts());
      expect(d(f['name']().errors()), d([requiredError(fieldTree: f['name'])]));
      f['name']().value.set('pirojok-the-cat');
      expect(f['name']().errors(), isEmpty);
    });

    test('supports custom errors', () {
      final f = form(signal<M>({'name': '', 'age': 5}), (p) {
        required(p['name'], error: (FieldContext<Object?> ctx) => ValidationError('required-${ctx.valueOf(p['age'])}'));
      }, opts());
      expect(errs(f['name']().errors()), [err('required-5', f['name'])]);
      f['name']().value.set('pirojok-the-cat');
      expect(f['name']().errors(), isEmpty);
    });

    test('supports custom error messages', () {
      final f = form(signal<M>({'name': '', 'age': 5}), (p) => required(p['name'], message: 'required error'), opts());
      expect(d(f['name']().errors()), d([requiredError(message: 'required error', fieldTree: f['name'])]));
    });

    test('supports custom condition', () {
      final f = form(signal<M>({'name': '', 'age': 5}), (p) {
        required(p['name'], when: (ctx) => (ctx.valueOf(p['age']) as int) > 10);
      }, opts());
      expect(f['name']().errors(), isEmpty);
      f['age']().value.set(15);
      expect(d(f['name']().errors()), d([requiredError(fieldTree: f['name'])]));
    });

    test('supports returning custom plain error', () {
      final f = form(signal<M>({'name': 'meow', 'age': 5}),
          (p) => required(p['name'], error: (FieldContext<Object?> _) => ValidationError('pirojok-the-error')), opts());
      expect(f['name']().errors(), isEmpty);
      f['name']().value.set('');
      expect(errs(f['name']().errors()), [err('pirojok-the-error', f['name'])]);
    });
  });

  for (final isMin in [true, false]) {
    final name = isMin ? 'min' : 'max';
    void rule(SchemaPath<num?> p, Object v, {Object? message, Object? error}) =>
        isMin ? min(p, v, message: message, error: error) : max(p, v, message: message, error: error);
    ValidationError mk(num v, {FieldTree<Object?>? fieldTree, String? message}) => isMin
        ? minError(v, fieldTree: fieldTree, message: message)
        : maxError(v, fieldTree: fieldTree, message: message);
    // Values that violate / satisfy a bound of 5.
    final bad = isMin ? 4 : 6;
    final good = isMin ? 10 : 2;

    group('$name validator', () {
      test('returns $name error when the value is out of range', () {
        final f = form(signal<M>(cat(bad)), (p) => rule(p.child<num?>('age'), 5), opts());
        expect(d(f['age']().errors()), d([mk(5, fieldTree: f['age'])]));
      });

      test('is inclusive', () {
        final f = form(signal<M>(cat(5)), (p) => rule(p.child<num?>('age'), 5), opts());
        expect(f['age']().errors(), isEmpty);
      });

      test('returns no errors when the value is in range', () {
        final f = form(signal<M>(cat(good)), (p) => rule(p.child<num?>('age'), 5), opts());
        expect(f['age']().errors(), isEmpty);
      });

      test('returns custom errors when provided', () {
        final f = form(signal<M>(cat(bad)), (p) {
          rule(p.child<num?>('age'), 5,
              error: (FieldContext<Object?> ctx) => ValidationError('special-$name', message: '${ctx.value()}'));
        }, opts());
        expect(errs(f['age']().errors()), [err('special-$name', f['age'], '$bad')]);
      });

      test('supports custom error messages', () {
        final f = form(signal<M>(cat(bad)), (p) => rule(p.child<num?>('age'), 5, message: '$name error!!'), opts());
        expect(d(f['age']().errors()), d([mk(5, message: '$name error!!', fieldTree: f['age'])]));
      });

      test('supports not returning anything from error function', () {
        final f = form(signal<M>(cat(bad)), (p) {
          rule(p.child<num?>('age'), 5,
              error: (FieldContext<Object?> ctx) => ctx.valueOf(p['name']) == 'disabled'
                  ? <ValidationError>[]
                  : ValidationError('special-$name', message: '${ctx.value()}'));
        }, opts());
        expect(errs(f['age']().errors()), [err('special-$name', f['age'], '$bad')]);
        f['name']().value.set('disabled');
        expect(f['age']().errors(), isEmpty);
      });

      test('treats NaN as no bound', () {
        final f = form(signal<M>(cat(bad)), (p) => rule(p.child<num?>('age'), double.nan), opts());
        expect(f['age']().errors(), isEmpty);
      });

      test('should treat empty value as valid', () {
        final f = form(signal<num?>(double.nan), (p) => rule(p, 10), opts());
        expect(f().errors(), isEmpty);
        final g = form(signal<num?>(null), (p) => rule(p, 10), opts());
        expect(g().errors(), isEmpty);
      });

      test('stores the property', () {
        final f = form(signal<M>(cat(3)), (p) => rule(p.child<num?>('age'), 5), opts());
        expect((isMin ? f['age']().min : f['age']().max)!(), 5);
      });

      test('merges two bounds preferring the stricter option', () {
        final strict = isMin ? 10 : 1;
        final f = form(signal<M>(cat(3)), (p) {
          rule(p.child<num?>('age'), 5);
          rule(p.child<num?>('age'), strict);
        }, opts());
        f['age']().value.set(isMin ? 3 : 7);
        expect(d(f['age']().errors()), d([mk(5, fieldTree: f['age']), mk(strict, fieldTree: f['age'])]));
        f['age']().value.set(isMin ? 7 : 3);
        expect(d(f['age']().errors()), d([mk(strict, fieldTree: f['age'])]));
        f['age']().value.set(isMin ? 15 : 1);
        expect(f['age']().errors(), isEmpty);
        expect((isMin ? f['age']().min : f['age']().max)!(), strict);
      });

      test('merges two bounds dynamically and ignores null', () {
        final s1 = signal<num?>(isMin ? 15 : 1);
        final s2 = signal<num?>(isMin ? 10 : 2);
        final f = form(signal<M>(cat(isMin ? 3 : 20)), (p) {
          rule(p.child<num?>('age'), s1);
          rule(p.child<num?>('age'), s2);
        }, opts());
        expect(d(f['age']().errors()), d([mk(s1()!, fieldTree: f['age']), mk(s2()!, fieldTree: f['age'])]));
        final v2 = s2()!;
        s1.set(null);
        expect(d(f['age']().errors()), d([mk(v2, fieldTree: f['age'])]));
        s2.set(null);
        expect(f['age']().errors(), isEmpty);
      });

      test('disables validation on null and handles dynamic value', () {
        final bound = signal<num?>(5);
        final f = form(signal<M>(cat(bad)), (p) => rule(p.child<num?>('age'), bound), opts());
        expect(d(f['age']().errors()), d([mk(5, fieldTree: f['age'])]));
        bound.set(null);
        expect(f['age']().errors(), isEmpty);
        bound.set(5);
        expect(d(f['age']().errors()), d([mk(5, fieldTree: f['age'])]));
        bound.set(isMin ? 2 : 10);
        expect(f['age']().errors(), isEmpty);
      });

      test('handles dynamic value based on other field', () {
        final f = form(signal<M>(cat(bad)), (p) {
          rule(p.child<num?>('age'),
              (FieldContext<Object?> ctx) => ctx.valueOf(p['name']) == 'pirojok-the-cat' ? 5 : (isMin ? 0 : 100));
        }, opts());
        expect(d(f['age']().errors()), d([mk(5, fieldTree: f['age'])]));
        f['name']().value.set('other cat');
        expect(f['age']().errors(), isEmpty);
      });
    });
  }

  for (final isMin in [true, false]) {
    final name = isMin ? 'minLength' : 'maxLength';
    void rule(SchemaPath<Object?> p, Object v, {Object? message, Object? error}) =>
        isMin ? minLength(p, v, message: message, error: error) : maxLength(p, v, message: message, error: error);
    ValidationError mk(int v, {FieldTree<Object?>? fieldTree, String? message}) => isMin
        ? minLengthError(v, fieldTree: fieldTree, message: message)
        : maxLengthError(v, fieldTree: fieldTree, message: message);
    final bad = isMin ? 'ab' : 'abcdefgh';
    final good = isMin ? 'abcdefgh' : 'ab';

    group('$name validator', () {
      test('returns $name error for strings', () {
        final f = form(signal<M>({'text': bad}), (p) => rule(p['text'], 5), opts());
        expect(d(f['text']().errors()), d([mk(5, fieldTree: f['text'])]));
      });

      test('returns $name error for arrays', () {
        final f = form(signal<M>({'list': bad.split('')}), (p) => rule(p['list'], 5), opts());
        expect(d(f['list']().errors()), d([mk(5, fieldTree: f['list'])]));
      });

      test('is inclusive', () {
        final f = form(signal<M>({'text': 'abcde'}), (p) => rule(p['text'], 5), opts());
        expect(f['text']().errors(), isEmpty);
      });

      test('returns no errors when in range', () {
        final f = form(signal<M>({'text': good}), (p) => rule(p['text'], 5), opts());
        expect(f['text']().errors(), isEmpty);
      });

      test('returns custom errors and messages', () {
        final f = form(signal<M>({'text': bad, 'other': bad}), (p) {
          rule(p['text'], 5, error: (FieldContext<Object?> ctx) => ValidationError('special-$name'));
          rule(p['other'], 5, message: 'custom');
        }, opts());
        expect(errs(f['text']().errors()), [err('special-$name', f['text'])]);
        expect(d(f['other']().errors()), d([mk(5, fieldTree: f['other'], message: 'custom')]));
      });

      test('works with sets', () {
        final f = form(signal<M>({'set': bad.split('').toSet()}), (p) => rule(p['set'], 5), opts());
        expect(d(f['set']().errors()), d([mk(5, fieldTree: f['set'])]));
      });

      test('should treat empty value as valid', () {
        final f = form(signal<String?>(null), (p) => rule(p, 5), opts());
        expect(f().errors(), isEmpty);
      });

      test('stores and merges the property', () {
        final strict = isMin ? 7 : 3;
        final f = form(signal<M>({'text': isMin ? 'abcdef' : 'abcd'}), (p) {
          rule(p['text'], 5);
          rule(p['text'], strict);
        }, opts());
        expect((isMin ? f['text']().minLength : f['text']().maxLength)!(), strict);
        expect(d(f['text']().errors()), d([mk(strict, fieldTree: f['text'])]));
      });

      test('handles dynamic values and null', () {
        final bound = signal<int?>(5);
        final f = form(signal<M>({'text': bad}), (p) => rule(p['text'], bound), opts());
        expect(d(f['text']().errors()), d([mk(5, fieldTree: f['text'])]));
        bound.set(null);
        expect(f['text']().errors(), isEmpty);
        bound.set(isMin ? 1 : 20);
        expect(f['text']().errors(), isEmpty);
      });
    });
  }

  group('pattern validator', () {
    test('validates whether a value matches the pattern', () {
      final f = form(
          signal<M>({'name': 'pirojok-the-cat'}), (p) => pattern(p.child<String?>('name'), RegExp('pir.*jok')), opts());
      expect(f['name']().errors(), isEmpty);
      f['name']().value.set('other cat');
      expect(d(f['name']().errors()), d([patternError(RegExp('pir.*jok'), fieldTree: f['name'])]));
    });

    test('supports custom error and message', () {
      final f = form(signal<M>({'a': 'x', 'b': 'x'}), (p) {
        pattern(p.child<String?>('a'), RegExp('y'), error: (FieldContext<Object?> _) => ValidationError('custom'));
        pattern(p.child<String?>('b'), RegExp('y'), message: 'bad');
      }, opts());
      expect(errs(f['a']().errors()), [err('custom', f['a'])]);
      expect(d(f['b']().errors()), d([patternError(RegExp('y'), fieldTree: f['b'], message: 'bad')]));
    });

    test('should treat empty value as valid', () {
      final f = form(signal(''), (p) => pattern(p, RegExp('y')), opts());
      expect(f().errors(), isEmpty);
    });

    test('merges the PATTERN property and validates independently', () {
      final f = form(signal('abc'), (p) {
        pattern(p, RegExp('abc'));
        pattern(p, RegExp(r'\d+'));
      }, opts());
      expect(f().pattern().map((r) => r.pattern), ['abc', r'\d+']);
      expect(d(f().errors()), d([patternError(RegExp(r'\d+'), fieldTree: f)]));
      f().value.set('xyz');
      expect(
          d(f().errors()), d([patternError(RegExp('abc'), fieldTree: f), patternError(RegExp(r'\d+'), fieldTree: f)]));
      f().value.set('abc123');
      expect(f().errors(), isEmpty);
    });

    test('PATTERN property defaults to empty list', () {
      final f = form(signal<M>({'name': 'x'}),
          (p) => pattern(p.child<String?>('name'), (FieldContext<Object?> _) => null), opts());
      expect(f['name']().pattern(), isEmpty);
    });

    test('updates validation result as the pattern changes', () {
      final patternSignal = signal<RegExp?>(RegExp('pir.*jok'));
      final f = form(signal<M>({'name': 'pelmeni-the-cat'}),
          (p) => pattern(p.child<String?>('name'), (FieldContext<Object?> _) => patternSignal()), opts());
      expect(f['name']().errors().single.kind, 'pattern');
      patternSignal.set(RegExp('pelmeni'));
      expect(f['name']().errors(), isEmpty);
      patternSignal.set(null);
      expect(f['name']().errors(), isEmpty);
    });
  });

  group('email validator', () {
    test('returns email error for invalid emails', () {
      final f = form(signal<M>({'email': 'cat@cat.meow'}), (p) => email(p.child<String?>('email')), opts());
      expect(f['email']().errors(), isEmpty);
      f['email']().value.set('not-real-email');
      expect(d(f['email']().errors()), d([emailError(fieldTree: f['email'])]));
    });

    test('supports custom errors and messages', () {
      final f = form(signal<M>({'a': 'bad', 'b': 'bad'}), (p) {
        email(p.child<String?>('a'), error: (FieldContext<Object?> _) => ValidationError('custom'));
        email(p.child<String?>('b'), message: 'email!');
      }, opts());
      expect(errs(f['a']().errors()), [err('custom', f['a'])]);
      expect(d(f['b']().errors()), d([emailError(fieldTree: f['b'], message: 'email!')]));
    });

    test('should treat empty value as valid', () {
      final f = form(signal(''), (p) => email(p), opts());
      expect(f().errors(), isEmpty);
    });
  });

  group('minDate/maxDate validators', () {
    final bound = DateTime(2026, 4, 1);
    test('minDate', () {
      final f = form(signal<DateTime?>(DateTime(2026, 3, 1)), (p) => minDate(p, bound), opts());
      expect(d(f().errors()), d([minDateError(bound, fieldTree: f)]));
      f().value.set(bound);
      expect(f().errors(), isEmpty);
      f().value.set(DateTime(2026, 5, 1));
      expect(f().errors(), isEmpty);
    });

    test('maxDate', () {
      final f = form(signal<DateTime?>(DateTime(2026, 5, 1)), (p) => maxDate(p, bound), opts());
      expect(d(f().errors()), d([maxDateError(bound, fieldTree: f)]));
      f().value.set(bound);
      expect(f().errors(), isEmpty);
      f().value.set(DateTime(2026, 3, 1));
      expect(f().errors(), isEmpty);
    });
  });

  group('validation errors', () {
    test('supports returning a single error and a list of errors', () {
      final f = form(signal<M>({'a': 1, 'b': 1}), (p) {
        validate(p['a'], (_) => ValidationError('single'));
        validate(p['b'], (_) => [ValidationError('one'), ValidationError('two', message: 'm')]);
      }, opts());
      expect(errs(f['a']().errors()), [err('single', f['a'])]);
      expect(errs(f['b']().errors()), [err('one', f['b']), err('two', f['b'], 'm')]);
    });

    test('supports custom error subclasses', () {
      final f = form(signal(''), (p) => validate(p, (_) => _CustomError(42)), opts());
      final e = f().getError('custom-data');
      expect(e, isA<_CustomError>());
      expect((e as _CustomError).data, 42);
      expect(identical(e.fieldTree, f), isTrue);
    });
  });
}

class _CustomError extends ValidationError {
  _CustomError(this.data) : super('custom-data');
  final int data;
}
