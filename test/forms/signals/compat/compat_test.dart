// Port of angular/packages/forms/signals/test/node/compat/compat.spec.ts.
import 'dart:async';

import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:test/test.dart';

import '../test_util.dart';
import 'compat_util.dart';

void main() {
  group('Forms compat', () {
    test('should not error on a valid value', () {
      final cat = signal<M>({
        'name': 'pirojok-the-cat',
        'age': FormControl<int>(5, const FormControlOptions(nonNullable: true)),
      });
      final f = compatForm(cat, null, opts());
      final age = f['age']();
      expect(age.value(), 5);
      expect(f['age']().valid(), true);
    });

    test('should handle and propagate errors', () {
      final control = FormControl<int?>(5, Validators.min(3));
      final cat = signal<M>({'name': 'pirojok-the-cat', 'age': control});
      final f = compatForm(cat, null, opts());

      expect(f['age']().value(), 5);
      expect(f['age']().valid(), true);
      expect(f().valid(), true);
      control.setValue(2);
      expect(f['age']().value(), 2);
      expect(f['age']().valid(), false);
      expect(f().valid(), false);
      f['age']().value.set(100);
      expect(f['age']().value(), 100);
      expect(f['age']().valid(), true);
      expect(f().valid(), true);
    });

    test('can be in root', () {
      final catControl = FormControl<String?>('meow', Validators.minLength(3));
      final cat = signal(catControl);
      final f = compatForm(cat, null, opts());
      expect(f().value(), 'meow');
      expect(f().valid(), true);
    });

    test('picks up the value from a new form control', () {
      final control = FormControl<int?>(5, Validators.min(3));
      final cat = signal<M>({'name': 'pirojok-the-cat', 'age': control});
      final f = compatForm(cat, null, opts());

      expect(f['age']().value(), 5);
      f().value.set({'age': FormControl<int?>(10), 'name': 'lol'});
      expect(f['age']().value(), 10);

      final fc = FormControl<int?>(25);
      cat.set({'name': 'meow-the-cat', 'age': fc});
      expect(f['age']().value(), 25);
      expect(f().value(), {'name': 'meow-the-cat', 'age': fc});
    });

    test('handles multiple value and control changes', () {
      final control = FormControl<int?>(100, Validators.min(3));
      final cat = signal<FormControl<int?>>(control);
      final f = compatForm(cat, null, opts());

      expect(f().value(), 100);
      control.setValue(101);
      expect(f().value(), 101);
      cat.set(FormControl<int?>(6));
      expect(f().value(), 6);
      cat.set(FormControl<int?>(7));
      expect(f().value(), 7);
      cat.set(FormControl<int?>(8));
      expect(f().value(), 8);
    });

    group('validation', () {
      test('picks up the validation from a new form control', () {
        final control = FormControl<int?>(5, Validators.min(10));
        final cat = signal<M>({'name': 'pirojok-the-cat', 'age': control});
        final f = compatForm(cat, null, opts());

        expect(f['age']().valid(), isFalse);
        expect(ce(f['age']().errors()), [
          compatError('min', {'min': 10, 'actual': 5}, control),
        ]);
        f().value.set({'age': FormControl<int?>(4), 'name': 'lol'});
        expect(f['age']().valid(), isTrue);
      });

      test('picks up the required state from a reactive form control', () {
        final control = FormControl<String?>('pirojok-the-cat', Validators.required);
        final cat = signal<M>({'name': control});
        final f = compatForm(cat, null, opts());

        expect(f['name']().required(), isTrue);

        control.clearValidators();
        control.updateValueAndValidity();
        expect(f['name']().required(), isFalse);

        control.setValidators(Validators.required);
        control.updateValueAndValidity();
        expect(f['name']().required(), isTrue);
      });

      test('allows to manually set errors', () {
        final catControl = FormControl<String?>('meow', Validators.minLength(3));
        final cat = signal(catControl);
        final f = compatForm(cat, null, opts());

        catControl.setErrors({'meow': true});
        expect(ce(f().errors()), [compatError('meow', true, catControl)]);
      });

      test('picks up the multiple errors from a new form control', () {
        final control = FormControl<String?>('pirojok-the-error', [
          (AbstractControl<Object?> c) => <String, Object?>{
                c.value as String: {'meow': true},
                'error-1': 'error-1-content',
                'error-2': 'error-2-content',
              },
        ]);
        final cat = signal<M>({'name': 'pirojok-the-cat', 'mistake': control});
        final f = compatForm(cat, null, opts());

        expect(f['mistake']().valid(), isFalse);
        expect(ce(f['mistake']().errors()), [
          compatError('pirojok-the-error', {'meow': true}, control),
          compatError('error-1', 'error-1-content', control),
          compatError('error-2', 'error-2-content', control),
        ]);
      });

      test('supports async validation', () async {
        void Function([FutureOr<Object?>? value]) resolve = ([value]) {};
        final formControl = FormControl<int>(
          5,
          FormControlOptions(
            nonNullable: true,
            asyncValidators: (AbstractControl<Object?> c) {
              // A new future on every run: the validator runs several times.
              final completer = Completer<Object?>();
              resolve = completer.complete;
              return completer.future;
            },
          ),
        );
        final cat = signal<M>({'name': 'pirojok-the-cat', 'age': formControl});
        final f = compatForm(cat, null, opts());

        expect(f['age']().pending(), isTrue);

        resolve(null);
        await whenStable();

        expect(f['age']().pending(), isFalse);
        expect(f['age']().valid(), isTrue);

        f['age']().control().setValue(18);

        expect(f['age']().pending(), isTrue);
        expect(f['age']().valid(), isFalse);

        resolve({'incorrect-cat': 123});
        await whenStable();

        expect(f['age']().pending(), isFalse);
        expect(ce(f['age']().errors()), [compatError('incorrect-cat', 123, formControl)]);
      });
    });

    group('state propagation', () {
      test('propagates disabled state from parent', () {
        final ageControl = FormControl<int?>(5, Validators.min(3));
        final cat = signal<M>({'name': 'pirojok-the-cat', 'age': ageControl});
        final f = compatForm(cat, (p) {
          disabled(p, when: (ctx) => ctx.value()['name'] == 'disabled-cat');
        }, opts());

        expect(f['name']().disabled(), isFalse, reason: 'name is initially enabled');
        expect(f['age']().disabled(), isFalse, reason: 'age is initially enabled');
        f['name']().value.set('disabled-cat');
        expect(f['name']().disabled(), isTrue, reason: 'name is disabled');
        expect(f['age']().disabled(), isTrue, reason: 'age is disabled');
        f['name']().value.set('enabled-cat');
        expect(f['name']().disabled(), isFalse, reason: 'name is enabled');
        expect(f['age']().disabled(), isFalse, reason: 'age is enabled');
        ageControl.disable();
        expect(f['name']().disabled(), isFalse, reason: 'name is enabled');
        expect(f['age']().disabled(), isTrue, reason: 'age is disabled');
      });

      test('propagates hidden state from parent', () {
        final control = FormControl<int?>(5, Validators.min(3));
        final cat = signal<M>({'name': 'pirojok-the-cat1', 'age': control});
        final f = compatForm(cat, (p) {
          hidden(p, when: (ctx) => ctx.value()['name'] == 'hidden-cat');
        }, opts());

        expect(f['name']().hidden(), isFalse, reason: 'name is initially displayed');
        expect(f['age']().hidden(), isFalse, reason: 'age is initially displayed');
        f['name']().value.set('hidden-cat');
        expect(f['name']().hidden(), isTrue, reason: 'name is hidden');
        expect(f().hidden(), isTrue, reason: 'name is hidden');
        expect(f['age']().hidden(), isTrue, reason: 'age is hidden');
      });

      test('propagates touched state to parent', () {
        final control = FormControl<int?>(5, Validators.min(3));
        final cat = signal<M>({'name': 'pirojok-the-cat', 'age': control});
        final f = compatForm(cat, null, opts());

        expect(f['name']().touched(), isFalse, reason: 'name is initially not touched');
        expect(f().touched(), isFalse, reason: 'form is initially not touched');

        control.markAsTouched();
        expect(f['age']().touched(), isTrue, reason: 'age is touched, when control is touched');
        expect(f().touched(), isTrue, reason: 'form is touched when a child is touched');

        control.markAsUntouched();
        expect(f['age']().touched(), isFalse, reason: 'name is not touched when untouched');
        expect(f().touched(), isFalse, reason: 'name is not touched when child is untouched');

        f['age']().markAsTouched();
        expect(f['age']().touched(), isTrue, reason: 'age is touched, when control is touched');
        expect(f().touched(), isTrue, reason: 'form is touched when a child is touched');
      });

      test('picks up submittedState from parent', () async {
        final control = FormControl<int?>(5, Validators.min(3));
        final cat = signal<M>({'name': 'pirojok-the-cat', 'age': control});
        final f = compatForm(cat, null, opts());

        expect(f().submitting(), false);
        expect(f['age']().submitting(), false);

        final completer = Completer<Object?>();
        final result = submit(
          f,
          FormSubmitOptions<M>(action: (field, detail) {
            expect(field['name']().value(), 'pirojok-the-cat');
            expect(field['age']().control(), same(control));
            return completer.future;
          }),
        );

        expect(f().submitting(), true);
        expect(f['age']().submitting(), true);

        completer.complete(const <Object?>[]);
        await result;

        expect(f().submitting(), false);
        expect(f['age']().submitting(), false);
      });

      test('propagates dirty state to parent', () {
        final control = FormControl<int?>(5, Validators.min(3));
        final cat = signal<M>({'name': 'pirojok-the-cat', 'age': control});
        final f = compatForm(cat, null, opts());

        expect(f['age']().dirty(), isFalse, reason: 'age is initially not dirty');
        expect(f().dirty(), isFalse, reason: 'form is initially not dirty');

        control.markAsDirty();
        expect(f['age']().dirty(), isTrue, reason: 'age is dirty, when control is dirty');
        expect(f().dirty(), isTrue, reason: 'form is dirty when the child is dirty');

        control.markAsPristine();
        expect(f['age']().dirty(), isFalse, reason: 'age is not dirty when marked as pristine');
        expect(f().dirty(), isFalse, reason: 'age is not dirty when age is marked as pristine');

        f['age']().markAsDirty();
        expect(f['age']().dirty(), isTrue, reason: 'age is dirty, when control is dirty');
        expect(f().dirty(), isTrue, reason: 'form is dirty when the child is dirty');
      });

      test('allows resetting state', () {
        final control = FormControl<int?>(5, Validators.min(3));
        final cat = signal<M>({'name': 'pirojok-the-cat', 'age': control});
        final f = compatForm(cat, null, opts());

        control.markAsDirty();
        control.markAsTouched();
        expect(f['age']().dirty(), isTrue);
        expect(f['age']().touched(), isTrue);

        f['age']().reset();

        expect(f['age']().dirty(), isFalse);
        expect(f['age']().touched(), isFalse);
        expect(f().dirty(), isFalse);
        expect(f().touched(), isFalse);
      });
    });

    group('exposing control', () {
      test('works for control', () {
        final control = FormControl<int?>(5, Validators.min(3));
        final cat = signal<M>({
          'name': 'pirojok-the-cat',
          'address': {'house': control},
        });
        final f = compatForm(cat, null, opts());
        expect(f['address']['house']().control(), same(control));
      });

      test('supports getting control from stateOf', () {
        final control = FormControl<int?>(5, Validators.min(3));
        final cat = signal<M>({
          'name': 'pirojok-the-cat',
          'address': {'house': control},
        });
        final f = compatForm(cat, (p) {
          validate(p, (ctx) {
            return ctx.stateOf(p['address']['house']).control().value == 6 ? null : ValidationError('too small');
          });
        }, opts());
        expect(errs(f().errors()), [err('too small', f)]);
      });

      test('supports getting control from fieldTreeOf', () {
        final control = FormControl<int?>(5, Validators.min(3));
        final cat = signal<M>({
          'name': 'pirojok-the-cat',
          'address': {'house': control},
        });
        final f = compatForm(cat, (p) {
          validate(p, (ctx) {
            return ctx.fieldTreeOf(p['address']['house'])().control().value == 6
                ? null
                : ValidationError('too small');
          });
        }, opts());
        expect(errs(f().errors()), [err('too small', f)]);
      });

      test('fails for regular values', () {
        final control = FormControl<int?>(5, Validators.min(3));
        final cat = signal<M>({
          'name': 'pirojok-the-cat',
          'address': {'house': control},
        });
        final f = compatForm(cat, null, opts());
        expect(() => f['name']().control(), throwsStateError);
      });
    });

    // Angular checks at the type level that rules cannot be applied to a
    // control path (`@ts-expect-error`); Dart has no such check: the rules
    // are accepted and the compat field ignores them.
    test('accepts (and ignores) rules on a path holding a FormControl', () {
      final control = FormControl<int>(5, FormControlOptions(nonNullable: true, validators: [Validators.min(3)]));
      final cat = signal<M>({'name': 'pirojok-the-cat', 'age': control});
      final f = compatForm(cat, (path) {
        required(path['age']);
        validate(path['age'], (ctx) => null);
      }, opts());
      expect(f['age']().valid(), isTrue);
      expect(f['age']().errors(), isEmpty);
    });

    test('allows to use form control values for validation', () {
      final control = FormControl<int>(5, FormControlOptions(nonNullable: true, validators: [Validators.min(3)]));
      final cat = signal<M>({'name': 'pirojok-the-cat', 'age': control});
      final f = compatForm(cat, (path) {
        required(path['name']);
        validate(path['name'], (ctx) {
          return ctx.valueOf<int>(path.child<int>('age')) < 8 ? ValidationError('too small') : null;
        });
      }, opts());

      expect(f['name']().valid(), false);
      expect(errs(f['name']().errors()), [err('too small', f['name'])]);

      control.setValue(10);
      expect(f['name']().valid(), true);
      f['age']().value.set(4);
      expect(f['name']().valid(), false);
      f['age']().value.update((value) => (value as int) + 6);
      expect(f['name']().valid(), true);
    });

    group('arrays', () {
      test('works with removing an element and bringing it back', () {
        final validCat = FormControl<String>('valid cat', const FormControlOptions(nonNullable: true));
        final invalidCat = FormControl<String>(
            'invalid cat', FormControlOptions(nonNullable: true, validators: [Validators.maxLength(5)]));
        final cats = signal<M>({
          'cats': [validCat, invalidCat],
        });
        final f = compatForm(cats, null, opts());

        expect(f['cats'][0]().value(), 'valid cat');
        expect(f['cats'][1]().value(), 'invalid cat');

        expect(f['cats'][0]().valid(), true, reason: 'first cat is valid');
        expect(f['cats'][1]().valid(), false, reason: 'second cat is not valid');
        expect(f().valid(), false, reason: 'form is not valid because child validator fails');

        cats.set({'cats': <Object?>[]});
        expect(f().valid(), true, reason: 'form is valid because invalid control has been removed');

        cats.set({
          'cats': [validCat],
        });
        expect(f().valid(), true, reason: 'form is valid because only valid control was brought back');
        expect(f['cats'][0]().value(), 'valid cat');
        expect(f['cats'].childOrNull<Object?>(1), isNull);

        cats.set({
          'cats': [invalidCat],
        });
        expect(f().valid(), false, reason: 'form is invalid again, because invalid child is back');
        expect(f['cats'][0]().value(), 'invalid cat');
        expect(f['cats'].childOrNull<Object?>(1), isNull);
      });
    });

    group('FormGroup', () {
      test('is supported', () {
        final cat = signal(FormGroup({
          'name': FormControl<String?>('pirojok-the-cat'),
          'age': FormControl<int?>(10),
        }));
        final f = compatForm(cat, null, opts());
        expect(f().value(), {'name': 'pirojok-the-cat', 'age': 10});
        expect(f().valid(), true);
      });

      test('uses the actual value, not rawValue', () {
        final ageControl = FormControl<int?>(10);
        final cat = signal(FormGroup({
          'name': FormControl<String?>('pirojok-the-cat'),
          'age': ageControl,
        }));
        final f = compatForm(cat, null, opts());

        ageControl.disable();
        expect(f().value(), {'name': 'pirojok-the-cat', 'age': 10});
        expect(f().valid(), true);
      });

      test('propagates validity and errors from child controls', () {
        final ageControl = FormControl<int?>(1, Validators.min(5));
        final cat = signal(FormGroup({
          'name': FormControl<String?>('pirojok-the-cat'),
          'age': ageControl,
        }));
        final f = compatForm(cat, null, opts());

        expect(f().valid(), false);
        expect(ce(f().errors()), [
          compatError('min', {'min': 5, 'actual': 1}, ageControl),
        ]);
      });
    });

    test("should not interpret 'FormControl' properties as subfields", () {
      final cat = signal(FormControl<String?>('pirojok-the-cat'));
      final f = compatForm(cat, null, opts());

      // Does not pick up form control props as form children.
      expect(f.childOrNull<Object?>('value'), isNull);
      expect(f.childOrNull<Object?>('setValue'), isNull);
      expect(f.childOrNull<Object?>('child'), isNull);
    });

    group('type test all rules', () {
      test('compat form', () {
        final control = FormControl<int>(5, FormControlOptions(nonNullable: true, validators: [Validators.min(3)]));
        final cat = signal<M>({'name': 'pirojok-the-cat', 'age': control});
        compatForm(cat, (path) {
          final age = path.child<int>('age');
          required(path['name']);
          validate(path['name'], (ctx) => ctx.valueOf(age) < 8 ? ValidationError('too small') : null);
          required(path['name'], when: (ctx) => ctx.valueOf(age) < 8);
          validateTree(path['name'], (ctx) => ctx.valueOf(age) < 8 ? const <Object?>[] : const <Object?>[]);
          readonly(path['name'], when: (ctx) => ctx.valueOf(age) < 8);
          email(path.child<String>('name'),
              error: (FieldContext<Object?> ctx) => ctx.valueOf(age) < 8 ? const <Object?>[] : const <Object?>[]);
        }, opts());
      });

      group('regular forms', () {
        test('throws when using valueOf on FormControl', () {
          final control = FormControl<int>(5, FormControlOptions(nonNullable: true, validators: [Validators.min(3)]));
          final cat = signal<M>({'name': 'pirojok-the-cat', 'age': control});
          final f = form(cat, (p) {
            validate(p['name'], (ctx) {
              ctx.valueOf(p['age']);
              return null;
            });
          }, opts());

          expect(
            () => f().valid(),
            throwsA(isA<SignalFormsError>()
                .having((e) => e.message, 'message', contains("Tried to read an 'AbstractControl' value"))),
          );
        });
      });
    });

    group('type tests', () {
      test('uses raw value', () {
        final ageControl = FormControl<int?>(10);
        final cat = signal(FormGroup({
          'name': FormControl<String>('pirojok-the-cat', const FormControlOptions(nonNullable: true)),
          'age': ageControl,
        }));
        final f = compatForm(cat, null, opts());
        final name = (f().value() as Map)['name'] as String;
        expect(name, 'pirojok-the-cat');
      });

      test('unwraps the value', () {
        final ageControl = FormControl<int?>(5, Validators.min(3));
        final cat = signal<M>({'name': 'pirojok-the-cat', 'age': ageControl});
        final f = compatForm(cat, null, opts());
        final age = f['age']().value() as int?;
        expect(age, 5);
      });

      test('allows generic CompatValidationError', () {
        final error = CompatValidationError<({int min, int max})>(
          kind: 'min',
          context: (min: 3, max: 4),
          control: FormControl<Object?>(null),
        );
        final int min = error.context.min;
        expect(min, 3);
      });
    });
  });
}
