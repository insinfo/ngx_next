// Port of angular/packages/forms/test/form_control_spec.ts.
//
// Mapping notes:
// * `new FormControl(x)` (Angular infers `FormControl<T | null>`) becomes
//   `FormControl<T?>(x)`; `new FormControl()` becomes
//   `FormControl<Object?>(null)`.
// * Boxed `{value, disabled}` states use [FormControlState].
// * `{validators, asyncValidators, updateOn, nonNullable}` option literals use
//   [AbstractControlOptions] / [FormControlOptions].
// * `reset(value, opts)` becomes `reset(value: value, ...)`.
// * `await timeout(ms)` is a real timer (`Future.delayed`).
// * Statuses are [FormControlStatus] values; logs record their string form
//   (`'VALID'`, ...), exactly as Angular's string statuses.
@TestOn('vm')
library;

import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/common/errors.dart' show RuntimeError;
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:test/test.dart';

import 'util.dart';

Future<ValidationErrors?> otherAsyncValidator(AbstractControl<Object?> c) =>
    Future<ValidationErrors?>.value(<String, Object?>{'other': true});

ValidationErrors? syncValidator(AbstractControl<Object?> c) => null;

class FCExt extends FormControl<Object?> {
  FCExt([Object? formState, Object? validatorOrOpts, Object? asyncValidator])
      : super.fromFormState(formState, validatorOrOpts, asyncValidator);
}

void main() {
  group('FormControl', () {
    test('should default the value to null', () {
      final c = FormControl<Object?>(null);
      expect(c.value, isNull);
    });

    group('markAllAsDirty', () {
      test('should mark only the control itself as dirty', () {
        final control = FormControl<String?>('');
        expect(control.dirty, false);
        control.markAllAsDirty();
        expect(control.dirty, true);
      });
    });

    group('markAllAsTouched', () {
      test('should mark only the control itself as touched', () {
        final control = FormControl<String?>('');
        expect(control.touched, false);
        control.markAllAsTouched();
        expect(control.touched, true);
      });
    });

    group('boxed values', () {
      test('should support valid boxed values on creation', () {
        final c = FormControl.state(const FormControlState('some val', disabled: true), null, null);
        expect(c.disabled, true);
        expect(c.value, 'some val');
        expect(c.status, FormControlStatus.disabled);
      });

      test('should not treat objects as boxed values when `disabled` field is present, but `value` is missing', () {
        final c = FormControl<Object?>(<String, Object?>{'disabled': true});
        expect(c.value, {'disabled': true});
        expect(c.disabled, false);
      });

      test('should honor boxed value with disabled control when validating', () {
        final c = FormControl<String?>.state(const FormControlState('', disabled: true), Validators.required);
        expect(c.disabled, true);
        expect(c.valid, false);
        expect(c.status, FormControlStatus.disabled);
      });

      test('should not treat objects as boxed values if they have more than two props', () {
        final c = FormControl<Object?>(<String, Object?>{'value': '', 'disabled': true, 'test': 'test'}, null, null);
        expect(c.value, {'value': '', 'disabled': true, 'test': 'test'});
        expect(c.disabled, false);
      });

      test('should not treat objects as boxed values if disabled is missing', () {
        final c = FormControl<Object?>(<String, Object?>{'value': '', 'test': 'test'}, null, null);
        expect(c.value, {'value': '', 'test': 'test'});
        expect(c.disabled, false);
      });
    });

    group('updateOn', () {
      test('should default to on change', () {
        final c = FormControl<String?>('');
        expect(c.updateOn, FormHooks.change);
      });

      test('should default to on change with an options obj', () {
        final c = FormControl<String?>('', const AbstractControlOptions(validators: Validators.required));
        expect(c.updateOn, FormHooks.change);
      });

      test('should set updateOn when updating on blur', () {
        final c = FormControl<String?>('', const AbstractControlOptions(updateOn: FormHooks.blur));
        expect(c.updateOn, FormHooks.blur);
      });

      group('in groups and arrays', () {
        test('should default to group updateOn when not set in control', () {
          final g = FormGroup(
            {'one': FormControl<Object?>(null), 'two': FormControl<Object?>(null)},
            const AbstractControlOptions(updateOn: FormHooks.blur),
          );

          expect(g.get('one')!.updateOn, FormHooks.blur);
          expect(g.get('two')!.updateOn, FormHooks.blur);
        });

        test('should default to array updateOn when not set in control', () {
          final a = FormArray(
            [FormControl<Object?>(null), FormControl<Object?>(null)],
            const AbstractControlOptions(updateOn: FormHooks.blur),
          );

          expect(a.get([0])!.updateOn, FormHooks.blur);
          expect(a.get([1])!.updateOn, FormHooks.blur);
        });

        test('should set updateOn with nested groups', () {
          final g = FormGroup(
            {
              'group': FormGroup({'one': FormControl<Object?>(null), 'two': FormControl<Object?>(null)}),
            },
            const AbstractControlOptions(updateOn: FormHooks.blur),
          );

          expect(g.get('group.one')!.updateOn, FormHooks.blur);
          expect(g.get('group.two')!.updateOn, FormHooks.blur);
          expect(g.get('group')!.updateOn, FormHooks.blur);
        });

        test('should set updateOn with nested arrays', () {
          final g = FormGroup(
            {
              'arr': FormArray([FormControl<Object?>(null), FormControl<Object?>(null)]),
            },
            const AbstractControlOptions(updateOn: FormHooks.blur),
          );

          expect(g.get(['arr', 0])!.updateOn, FormHooks.blur);
          expect(g.get(['arr', 1])!.updateOn, FormHooks.blur);
          expect(g.get('arr')!.updateOn, FormHooks.blur);
        });

        test('should allow control updateOn to override group updateOn', () {
          final g = FormGroup(
            {
              'one': FormControl<String?>('', const AbstractControlOptions(updateOn: FormHooks.change)),
              'two': FormControl<Object?>(null),
            },
            const AbstractControlOptions(updateOn: FormHooks.blur),
          );

          expect(g.get('one')!.updateOn, FormHooks.change);
          expect(g.get('two')!.updateOn, FormHooks.blur);
        });

        test('should set updateOn with complex setup', () {
          final g = FormGroup({
            'group': FormGroup(
              {
                'one': FormControl<String?>('', const AbstractControlOptions(updateOn: FormHooks.change)),
                'two': FormControl<Object?>(null),
              },
              const AbstractControlOptions(updateOn: FormHooks.blur),
            ),
            'groupTwo': FormGroup(
              {'one': FormControl<Object?>(null)},
              const AbstractControlOptions(updateOn: FormHooks.submit),
            ),
            'three': FormControl<Object?>(null),
          });

          expect(g.get('group.one')!.updateOn, FormHooks.change);
          expect(g.get('group.two')!.updateOn, FormHooks.blur);
          expect(g.get('groupTwo.one')!.updateOn, FormHooks.submit);
          expect(g.get('three')!.updateOn, FormHooks.change);
        });
      });
    });

    group('validator', () {
      test('should run validator with the initial value', () {
        final c = FormControl<String?>('value', Validators.required);
        expect(c.valid, true);
      });

      test('should rerun the validator when the value changes', () {
        final c = FormControl<String?>('value', Validators.required);
        c.setValue(null);
        expect(c.valid, false);
      });

      test('should support arrays of validator functions if passed', () {
        final c = FormControl<String?>('value', [Validators.required, Validators.minLength(3)]);
        c.setValue('a');
        expect(c.valid, false);

        c.setValue('aaa');
        expect(c.valid, true);
      });

      test('should support single validator from options obj', () {
        final c = FormControl<String?>(null, const AbstractControlOptions(validators: Validators.required));
        expect(c.valid, false);
        expect(c.errors, {'required': true});

        c.setValue('value');
        expect(c.valid, true);
      });

      test('should support multiple validators from options obj', () {
        final c = FormControl<String?>(
          null,
          AbstractControlOptions(validators: [Validators.required, Validators.minLength(3)]),
        );
        expect(c.valid, false);
        expect(c.errors, {'required': true});

        c.setValue('aa');
        expect(c.valid, false);
        expect(c.errors, {
          'minlength': {'requiredLength': 3, 'actualLength': 2},
        });

        c.setValue('aaa');
        expect(c.valid, true);
      });

      test('should support a null validators value', () {
        final c = FormControl<Object?>(null, const AbstractControlOptions(validators: null));
        expect(c.valid, true);
      });

      test('should support an empty options obj', () {
        final c = FormControl<Object?>(null, const AbstractControlOptions());
        expect(c.valid, true);
      });

      test('should return errors', () {
        final c = FormControl<Object?>(null, Validators.required);
        expect(c.errors, {'required': true});
      });

      test('should set single validator', () {
        final c = FormControl<String?>(null);
        expect(c.valid, true);

        c.setValidators(Validators.required);

        c.setValue(null);
        expect(c.valid, false);

        c.setValue('abc');
        expect(c.valid, true);
      });

      test('should set multiple validators from array', () {
        final c = FormControl<String?>('');
        expect(c.valid, true);

        c.setValidators([Validators.minLength(5), Validators.required]);

        c.setValue('');
        expect(c.valid, false);

        c.setValue('abc');
        expect(c.valid, false);

        c.setValue('abcde');
        expect(c.valid, true);
      });

      test('should override validators using `setValidators` function', () {
        final c = FormControl<String?>('');
        expect(c.valid, true);

        c.setValidators([Validators.minLength(5), Validators.required]);

        c.setValue('');
        expect(c.valid, false);

        c.setValue('abc');
        expect(c.valid, false);

        c.setValue('abcde');
        expect(c.valid, true);

        // Define new set of validators, overriding previously applied ones.
        c.setValidators([Validators.maxLength(2)]);

        c.setValue('abcdef');
        expect(c.valid, false);

        c.setValue('a');
        expect(c.valid, true);
      });

      test('should not mutate the validators array when overriding using setValidators', () {
        final control = FormControl<String?>('');
        final originalValidators = <ValidatorFn>[Validators.required];

        control.setValidators(originalValidators);
        control.addValidators(Validators.minLength(10));

        expect(originalValidators.length, 1);
      });

      test('should override validators by setting `control.validator` field value', () {
        final c = FormControl<String?>('');
        expect(c.valid, true);

        // Define new set of validators, overriding previously applied ones.
        c.validator = Validators.compose([Validators.minLength(5), Validators.required]);

        c.setValue('');
        expect(c.valid, false);

        c.setValue('abc');
        expect(c.valid, false);

        c.setValue('abcde');
        expect(c.valid, true);

        // Define new set of validators, overriding previously applied ones.
        c.validator = Validators.compose([Validators.maxLength(2)]);

        c.setValue('abcdef');
        expect(c.valid, false);

        c.setValue('a');
        expect(c.valid, true);
      });

      test('should clear validators', () {
        final c = FormControl<String?>('', Validators.required);
        expect(c.valid, false);

        c.clearValidators();
        expect(c.validator, isNull);

        c.setValue('');
        expect(c.valid, true);
      });

      test('should add after clearing', () {
        final c = FormControl<String?>('', Validators.required);
        expect(c.valid, false);

        c.clearValidators();
        expect(c.validator, isNull);

        c.setValidators([Validators.required]);
        expect(c.validator, isNotNull);
      });

      test('should check presence of and remove a validator set in the control constructor', () {
        final c = FormControl<String?>('', Validators.required);
        expect(c.hasValidator(Validators.required), true);

        c.removeValidators(Validators.required);
        expect(c.hasValidator(Validators.required), false);

        c.addValidators(Validators.required);
        expect(c.hasValidator(Validators.required), true);
      });

      test('should check presence of and remove a validator set with addValidators', () {
        final c = FormControl<String?>('');
        expect(c.hasValidator(Validators.required), false);
        c.addValidators(Validators.required);
        expect(c.hasValidator(Validators.required), true);

        c.removeValidators(Validators.required);
        expect(c.hasValidator(Validators.required), false);
      });

      test('should check presence of and remove multiple validators set at the same time', () {
        final c = FormControl<String?>('3');
        final minValidator = Validators.min(4);
        c.addValidators([Validators.required, minValidator]);
        expect(c.hasValidator(Validators.required), true);
        expect(c.hasValidator(minValidator), true);

        c.removeValidators([Validators.required, minValidator]);
        expect(c.hasValidator(Validators.required), false);
        expect(c.hasValidator(minValidator), false);
      });

      test('should be able to remove a validator added multiple times', () {
        final c = FormControl<String?>('', Validators.required);
        c.addValidators(Validators.required);
        c.addValidators(Validators.required);
        expect(c.hasValidator(Validators.required), true);

        c.removeValidators(Validators.required);
        expect(c.hasValidator(Validators.required), false);
      });

      test('should not mutate the validators array when adding/removing sync validators', () {
        final originalValidators = <ValidatorFn>[Validators.required];
        final control = FormControl<String?>('', originalValidators);

        control.addValidators(Validators.min(10));
        expect(originalValidators.length, 1);

        control.removeValidators(Validators.required);
        expect(originalValidators.length, 1);
      });

      test('should not mutate the validators array when adding/removing async validators', () {
        final firstValidator = asyncValidator('one');
        final secondValidator = asyncValidator('two');
        final originalValidators = <AsyncValidatorFn>[firstValidator];
        final control = FormControl<String?>('', null, originalValidators);

        control.addAsyncValidators(secondValidator);
        expect(originalValidators.length, 1);

        control.removeAsyncValidators(firstValidator);
        expect(originalValidators.length, 1);
      });

      test('should return false when checking presence of a validator not identical by reference', () {
        final minValidator = Validators.min(5);
        final c = FormControl<String?>('1', minValidator);
        expect(c.hasValidator(minValidator), true);
        expect(c.hasValidator(Validators.min(5)), false);
      });
    });

    group('asyncValidator', () {
      test('should run validator with the initial value', () async {
        final c = FormControl<String?>('value', null, asyncValidator('expected'));
        await timeout();

        expect(c.valid, false);
        expect(c.errors, {'async': true});
      });

      test('should support validators returning observables', () async {
        final c = FormControl<String?>('value', null, asyncValidatorReturningObservable);
        await timeout();

        expect(c.valid, false);
        expect(c.errors, {'async': true});
      });

      test('should rerun the validator when the value changes', () async {
        final c = FormControl<String?>('value', null, asyncValidator('expected'));

        c.setValue('expected');
        await timeout();

        expect(c.valid, true);
      });

      test('should run the async validator only when the sync validator passes', () async {
        final c = FormControl<String?>('', Validators.required, asyncValidator('expected'));
        await timeout();

        expect(c.errors, {'required': true});

        c.setValue('some value');
        await timeout();

        expect(c.errors, {'async': true});
      });

      test('should mark the control as pending while running the async validation', () async {
        final c = FormControl<String?>('', null, asyncValidator('expected'));

        expect(c.pending, true);

        await timeout();

        expect(c.pending, false);
      });

      test('should only use the latest async validation run', () async {
        final c = FormControl<String?>(
          '',
          null,
          asyncValidator('expected', {'long': 200, 'expected': 100}),
        );

        c.setValue('long');
        c.setValue('expected');

        await timeout(300);

        expect(c.valid, true);
      });

      test('should support arrays of async validator functions if passed', () async {
        final c = FormControl<String?>('value', null, [asyncValidator('expected'), otherAsyncValidator]);
        await timeout();

        expect(c.errors, {'async': true, 'other': true});
      });

      test('should support a single async validator from options obj', () async {
        final c = FormControl<String?>('value', AbstractControlOptions(asyncValidators: asyncValidator('expected')));
        expect(c.pending, true);
        await timeout();

        expect(c.valid, false);
        expect(c.errors, {'async': true});
      });

      test('should support multiple async validators from options obj', () async {
        final c = FormControl<String?>(
          'value',
          AbstractControlOptions(asyncValidators: [asyncValidator('expected'), otherAsyncValidator]),
        );
        expect(c.pending, true);
        await timeout();

        expect(c.valid, false);
        expect(c.errors, {'async': true, 'other': true});
      });

      test('should support a mix of validators from options obj', () async {
        final c = FormControl<String?>(
          '',
          AbstractControlOptions(validators: Validators.required, asyncValidators: asyncValidator('expected')),
        );
        await timeout();
        expect(c.errors, {'required': true});

        c.setValue('value');
        expect(c.pending, true);

        await timeout();
        expect(c.valid, false);
        expect(c.errors, {'async': true});
      });

      test('should add single async validator', () async {
        final c = FormControl<String?>('value', null);

        c.setAsyncValidators(asyncValidator('expected'));
        expect(c.asyncValidator, isNotNull);

        c.setValue('expected');
        await timeout();

        expect(c.valid, true);
      });

      test('should add async validator from array', () async {
        final c = FormControl<String?>('value', null);

        c.setAsyncValidators([asyncValidator('expected')]);
        expect(c.asyncValidator, isNotNull);

        c.setValue('expected');
        await timeout();

        expect(c.valid, true);
      });

      test('should override validators using `setAsyncValidators` function', () async {
        final c = FormControl<String?>('');
        expect(c.valid, true);

        c.setAsyncValidators([asyncValidator('expected')]);

        c.setValue('');
        await timeout();
        expect(c.valid, false);

        c.setValue('expected');
        await timeout();
        expect(c.valid, true);

        // Define new set of validators, overriding previously applied ones.
        c.setAsyncValidators([asyncValidator('new expected')]);

        c.setValue('expected');
        await timeout();
        expect(c.valid, false);

        c.setValue('new expected');
        await timeout();
        expect(c.valid, true);
      });

      test('should not mutate the validators array when overriding using setValidators', () {
        final control = FormControl<String?>('');
        final originalValidators = <AsyncValidatorFn>[asyncValidator('one')];

        control.setAsyncValidators(originalValidators);
        control.addAsyncValidators(asyncValidator('two'));

        expect(originalValidators.length, 1);
      });

      test('should override validators by setting `control.asyncValidator` field value', () async {
        final c = FormControl<String?>('');
        expect(c.valid, true);

        c.asyncValidator = Validators.composeAsync([asyncValidator('expected')]);

        c.setValue('');
        await timeout();
        expect(c.valid, false);

        c.setValue('expected');
        await timeout();
        expect(c.valid, true);

        // Define new set of validators, overriding previously applied ones.
        c.asyncValidator = Validators.composeAsync([asyncValidator('new expected')]);

        c.setValue('expected');
        await timeout();
        expect(c.valid, false);

        c.setValue('new expected');
        await timeout();
        expect(c.valid, true);
      });

      // Not ported: 'should clear async validators' passes async validators in
      // the *sync* validators position (`new FormControl('value',
      // [asyncValidator(...), ...])`) and then checks that `asyncValidator` is
      // null, which it trivially is. Dart's typing rejects an async validator
      // where a ValidatorFn is expected.

      test('should not change validity state if control is disabled while async validating', () async {
        // Adapted: Angular passes the async validator in the sync validators
        // position (its Promise result becomes the "errors"); in Dart it is
        // passed as the async validator, which is what the test name describes.
        final c = FormControl<String?>('value', null, [asyncValidator('expected')]);
        c.disable();
        await timeout();
        expect(c.status, FormControlStatus.disabled);
      });

      test('should check presence of and remove a validator set in the control constructor', () {
        final asyncVal = asyncValidator('expected');
        final c = FormControl<String?>('', null, asyncVal);
        expect(c.hasAsyncValidator(asyncVal), true);

        c.removeAsyncValidators(asyncVal);
        expect(c.hasAsyncValidator(asyncVal), false);

        c.addAsyncValidators(asyncVal);
        expect(c.hasAsyncValidator(asyncVal), true);
      });

      test('should check presence of and remove a validator set with addValidators', () {
        final c = FormControl<String?>('');
        final asyncVal = asyncValidator('expected');
        c.addAsyncValidators(asyncVal);
        expect(c.hasAsyncValidator(asyncVal), true);

        c.removeAsyncValidators(asyncVal);
        expect(c.hasAsyncValidator(asyncVal), false);
      });

      test('should check presence of and remove multiple validators set at the same time', () {
        final c = FormControl<String?>('3');
        final asyncVal1 = asyncValidator('expected1');
        final asyncVal2 = asyncValidator('expected2');
        c.addAsyncValidators([asyncVal1, asyncVal2]);
        expect(c.hasAsyncValidator(asyncVal1), true);
        expect(c.hasAsyncValidator(asyncVal2), true);

        c.removeAsyncValidators([asyncVal1, asyncVal2]);
        expect(c.hasAsyncValidator(asyncVal1), false);
        expect(c.hasAsyncValidator(asyncVal2), false);
      });

      test('should be able to remove a validator added multiple times', () {
        final asyncVal = asyncValidator('expected');
        final c = FormControl<String?>('', null, asyncVal);
        c.addAsyncValidators(asyncVal);
        c.addAsyncValidators(asyncVal);
        expect(c.hasAsyncValidator(asyncVal), true);

        c.removeAsyncValidators(asyncVal);
        expect(c.hasAsyncValidator(asyncVal), false);
      });

      test('should return false when checking presence of a validator not identical by reference', () {
        final asyncVal = asyncValidator('expected');
        final asyncValDifferentFn = asyncValidator('expected');
        final c = FormControl<String?>('1', null, asyncVal);
        expect(c.hasAsyncValidator(asyncVal), true);
        expect(c.hasAsyncValidator(asyncValDifferentFn), false);
      });
    });

    group('dirty', () {
      test('should be false after creating a control', () {
        final c = FormControl<String?>('value');
        expect(c.dirty, false);
      });

      test('should be true after changing the value of the control', () {
        final c = FormControl<String?>('value');
        c.markAsDirty();
        expect(c.dirty, true);
      });
    });

    group('touched', () {
      test('should be false after creating a control', () {
        final c = FormControl<String?>('value');
        expect(c.touched, false);
      });

      test('should be true after markAsTouched runs', () {
        final c = FormControl<String?>('value');
        c.markAsTouched();
        expect(c.touched, true);
      });
    });

    group('setValue', () {
      late FormGroup g;
      late FormControl<String?> c;
      setUp(() {
        c = FormControl<String?>('oldValue');
        g = FormGroup({'one': c});
      });

      test('should set the value of the control', () {
        c.setValue('newValue');
        expect(c.value, 'newValue');
      });

      test('should invoke ngOnChanges if it is present', () {
        Object? ngOnChanges;
        c.registerOnChange((v, emitModelEvent) => ngOnChanges = ['invoked', v]);

        c.setValue('newValue');

        expect(ngOnChanges, ['invoked', 'newValue']);
      });

      test('should not invoke on change when explicitly specified', () {
        Object? onChange;
        c.registerOnChange((v, emitModelEvent) => onChange = ['invoked', v]);

        c.setValue('newValue', emitModelToViewChange: false);

        expect(onChange, isNull);
      });

      test('should set the parent', () {
        c.setValue('newValue');
        expect(g.value, {'one': 'newValue'});
      });

      test('should not set the parent when explicitly specified', () {
        c.setValue('newValue', onlySelf: true);
        expect(g.value, {'one': 'oldValue'});
      });

      test('should fire an event', () async {
        c.valueChanges.listen((value) {
          expect(value, 'newValue');
        });

        c.setValue('newValue');
        await timeout();
      });

      test('should not fire an event when explicitly specified', () async {
        c.valueChanges.listen((value) {
          throw StateError('Should not happen');
        });

        c.setValue('newValue', emitEvent: false);
        await timeout();
      });

      test('should work on a disabled control', () {
        g.addControl('two', FormControl<String?>('two'));
        c.disable();
        c.setValue('new value');
        expect(c.value, 'new value');
        expect(g.value, {'two': 'two'});
      });
    });

    group('patchValue', () {
      late FormGroup g;
      late FormControl<String?> c;
      setUp(() {
        c = FormControl<String?>('oldValue');
        g = FormGroup({'one': c});
      });

      test('should set the value of the control', () {
        c.patchValue('newValue');
        expect(c.value, 'newValue');
      });

      test('should invoke ngOnChanges if it is present', () {
        Object? ngOnChanges;
        c.registerOnChange((v, emitModelEvent) => ngOnChanges = ['invoked', v]);

        c.patchValue('newValue');

        expect(ngOnChanges, ['invoked', 'newValue']);
      });

      test('should not invoke on change when explicitly specified', () {
        Object? onChange;
        c.registerOnChange((v, emitModelEvent) => onChange = ['invoked', v]);

        c.patchValue('newValue', emitModelToViewChange: false);

        expect(onChange, isNull);
      });

      test('should set the parent', () {
        c.patchValue('newValue');
        expect(g.value, {'one': 'newValue'});
      });

      test('should not set the parent when explicitly specified', () {
        c.patchValue('newValue', onlySelf: true);
        expect(g.value, {'one': 'oldValue'});
      });

      test('should fire an event', () async {
        c.valueChanges.listen((value) {
          expect(value, 'newValue');
        });

        c.patchValue('newValue');
        await timeout();
      });

      test('should not fire an event when explicitly specified', () async {
        c.valueChanges.listen((value) {
          throw StateError('Should not happen');
        });

        c.patchValue('newValue', emitEvent: false);

        await timeout();
      });

      test('should patch value on a disabled control', () {
        g.addControl('two', FormControl<String?>('two'));
        c.disable();

        c.patchValue('new value');
        expect(c.value, 'new value');
        expect(g.value, {'two': 'two'});
      });
    });

    group('reset()', () {
      late FormControl<String?> c;

      setUp(() {
        c = FormControl<String?>('initial value');
      });

      test('should reset to a specific value if passed', () {
        c.setValue('new value');
        expect(c.value, 'new value');

        c.reset(value: 'initial value');
        expect(c.value, 'initial value');
      });

      test('should not set the parent when explicitly specified', () {
        final g = FormGroup({'one': c});
        c.patchValue('newValue', onlySelf: true);
        expect(g.value, {'one': 'initial value'});
      });

      test('should reset to a specific value if passed with boxed value', () {
        c.setValue('new value');
        expect(c.value, 'new value');

        c.reset(value: const FormControlState('initial value', disabled: false));
        expect(c.value, 'initial value');
      });

      test('should clear the control value if no value is passed', () {
        c.setValue('new value');
        expect(c.value, 'new value');

        c.reset();
        expect(c.value, isNull);
      });

      test('should reset to the initial value if specified in FormControlOptions', () {
        final c2 = FormControl<String>('foo', const FormControlOptions(nonNullable: true));
        expect(c2.value, 'foo');
        expect(c2.defaultValue, 'foo');

        c2.setValue('bar');
        expect(c2.value, 'bar');
        expect(c2.defaultValue, 'foo');

        c2.reset();
        expect(c2.value, 'foo');
        expect(c2.defaultValue, 'foo');

        c2.reset(value: 'baz', overwriteDefaultValue: true);
        expect(c2.value, 'baz');
        expect(c2.defaultValue, 'baz');

        final c3 = FormControl<String?>('foo', const FormControlOptions(nonNullable: false));
        expect(c3.value, 'foo');
        expect(c3.defaultValue, isNull);

        c3.setValue('bar');
        expect(c3.value, 'bar');
        expect(c3.defaultValue, isNull);

        c3.reset();
        expect(c3.value, isNull);
        expect(c3.defaultValue, isNull);

        c3.reset(value: 'baz', overwriteDefaultValue: true);
        expect(c3.value, 'baz');
        expect(c3.defaultValue, 'baz');
      });

      test('should look inside FormState objects for a default value', () {
        final c2 = FormControl<String?>.state(
          const FormControlState('foo', disabled: false),
          const FormControlOptions(initialValueIsDefault: true),
        );
        expect(c2.value, 'foo');
        expect(c2.defaultValue, 'foo');

        c2.setValue('bar');
        expect(c2.value, 'bar');
        expect(c2.defaultValue, 'foo');

        c2.reset();
        expect(c2.value, 'foo');
        expect(c2.defaultValue, 'foo');
      });

      test('should not alter the disabled state when resetting, even if a default value is provided', () {
        final c2 = FormControl<String>.state(
          const FormControlState('foo', disabled: true),
          const FormControlOptions(nonNullable: true),
        );
        expect(c2.value, 'foo');
        expect(c2.defaultValue, 'foo');
        expect(c2.disabled, true);

        c2.setValue('bar');
        c2.enable();

        c2.reset();
        expect(c2.value, 'foo');
        expect(c2.defaultValue, 'foo');
        expect(c2.disabled, false);
      });

      test('should update the value of any parent controls with passed value', () {
        final g = FormGroup({'one': c});
        c.setValue('new value');
        expect(g.value, {'one': 'new value'});

        c.reset(value: 'initial value');
        expect(g.value, {'one': 'initial value'});
      });

      test('should update the value of any parent controls with null value', () {
        final g = FormGroup({'one': c});
        c.setValue('new value');
        expect(g.value, {'one': 'new value'});

        c.reset();
        expect(g.value, {'one': null});
      });

      test('should mark the control as pristine', () {
        c.markAsDirty();
        expect(c.pristine, false);

        c.reset();
        expect(c.pristine, true);
      });

      test('should set the parent pristine state if all pristine', () {
        final g = FormGroup({'one': c});
        c.markAsDirty();
        expect(g.pristine, false);

        c.reset();
        expect(g.pristine, true);
      });

      test('should not set the parent pristine state if it has other dirty controls', () {
        final c2 = FormControl<String?>('two');
        final g = FormGroup({'one': c, 'two': c2});
        c.markAsDirty();
        c2.markAsDirty();

        c.reset();
        expect(g.pristine, false);
      });

      test('should mark the control as untouched', () {
        c.markAsTouched();
        expect(c.untouched, false);

        c.reset();
        expect(c.untouched, true);
      });

      test('should set the parent untouched state if all untouched', () {
        final g = FormGroup({'one': c});
        c.markAsTouched();
        expect(g.untouched, false);

        c.reset();
        expect(g.untouched, true);
      });

      test('should not set the parent untouched state if other touched controls', () {
        final c2 = FormControl<String?>('two');
        final g = FormGroup({'one': c, 'two': c2});
        c.markAsTouched();
        c2.markAsTouched();

        c.reset();
        expect(g.untouched, false);
      });

      test('should retain the disabled state of the control', () {
        c.disable();
        c.reset();

        expect(c.disabled, true);
      });

      test('should set disabled state based on boxed value if passed', () {
        c.disable();
        c.reset(value: const FormControlState<String?>(null, disabled: false));

        expect(c.disabled, false);
      });

      group('reset() events', () {
        late FormGroup g;
        late FormControl<String?> c2;
        late List<Object?> logger;

        setUp(() {
          c2 = FormControl<String?>('two');
          g = FormGroup({'one': c, 'two': c2});
          logger = [];
        });

        test('should emit one valueChange event per reset control', () {
          g.valueChanges.listen((_) => logger.add('group'));
          c.valueChanges.listen((_) => logger.add('control1'));
          c2.valueChanges.listen((_) => logger.add('control2'));

          c.reset();
          expect(logger, ['control1', 'group']);
        });

        test('should not fire an event when explicitly specified', () async {
          g.valueChanges.listen((value) {
            throw StateError('Should not happen');
          });
          c.valueChanges.listen((value) {
            throw StateError('Should not happen');
          });
          c2.valueChanges.listen((value) {
            throw StateError('Should not happen');
          });

          c.reset(value: null, emitEvent: false);

          await timeout();
        });

        test('should emit one statusChange event per reset control', () {
          g.statusChanges.listen((_) => logger.add('group'));
          c.statusChanges.listen((_) => logger.add('control1'));
          c2.statusChanges.listen((_) => logger.add('control2'));

          c.reset();
          expect(logger, ['control1', 'group']);
        });

        test('should emit one statusChange event per disabled control', () {
          g.statusChanges.listen((_) => logger.add('group'));
          c.statusChanges.listen((_) => logger.add('control1'));
          c2.statusChanges.listen((_) => logger.add('control2'));

          c.reset(value: const FormControlState<String?>(null, disabled: true));
          expect(logger, ['control1', 'group']);
        });
      });
    });

    group('valueChanges & statusChanges', () {
      late FormControl<String?> c;

      setUp(() {
        c = FormControl<String?>('old', Validators.required);
      });

      test('should fire an event after the value has been updated', () {
        c.valueChanges.listen(expectAsync1((value) {
          expect(c.value, 'new');
          expect(value, 'new');
        }));
        c.setValue('new');
      });

      test('should fire an event after the status has been updated to invalid', () async {
        c.statusChanges.listen((status) {
          expect(c.status, FormControlStatus.invalid);
          expect(status, FormControlStatus.invalid);
        });

        c.setValue('');
        await timeout();
      });

      test('should fire statusChanges events for async validators added via options object', () async {
        // The behavior can be tested for each of the model types.
        final statuses = <String>[];

        // Create a form control with an async validator added via options object.
        final asc = FormControl<String?>(
          '',
          AbstractControlOptions(
            asyncValidators: [(AbstractControl<Object?> c) => Future<ValidationErrors?>.value(null)],
          ),
        );

        // Subscribe to status changes.
        asc.statusChanges.listen((status) => statuses.add('$status'));

        // After a tick, the async validator should change status PENDING -> VALID.
        await timeout();
        expect(statuses, ['VALID']);
      });

      test('should fire an event after the status has been updated to pending', () async {
        final c = FormControl<String?>('old', Validators.required, asyncValidator('expected'));

        final log = <String>[];
        c.valueChanges.listen((value) => log.add("value: '$value'"));

        c.statusChanges.listen((status) => log.add("status: '$status'"));

        c.setValue('');
        await timeout();

        c.setValue('nonEmpty');
        await timeout();

        c.setValue('expected');
        await timeout();

        expect(log, [
          "value: ''",
          "status: 'INVALID'",
          "value: 'nonEmpty'",
          "status: 'PENDING'",
          "status: 'INVALID'",
          "value: 'expected'",
          "status: 'PENDING'",
          "status: 'VALID'",
        ]);
      });

      test('should update set errors and status before emitting an event', () async {
        c.setValue('');

        await timeout();
        expect(c.valid, false);
        expect(c.errors, {'required': true});
      });

      test('should return a cold observable', () async {
        String? value;
        c.setValue('will be ignored');
        c.valueChanges.listen((v) => value = v);
        c.setValue('new');
        await timeout();

        expect(value, 'new');
      });
    });

    group('setErrors', () {
      test('should set errors on a control', () {
        final c = FormControl<String?>('someValue');

        c.setErrors({'someError': true});

        expect(c.valid, false);
        expect(c.errors, {'someError': true});
      });

      test('should reset the errors and validity when the value changes', () {
        final c = FormControl<String?>('someValue', Validators.required);

        c.setErrors({'someError': true});
        c.setValue('');

        expect(c.errors, {'required': true});
      });

      test("should update the parent group's validity", () {
        final c = FormControl<String?>('someValue');
        final g = FormGroup({'one': c});

        expect(g.valid, true);

        c.setErrors({'someError': true});

        expect(g.valid, false);
      });

      test("should not reset parent's errors", () {
        final c = FormControl<String?>('someValue');
        final g = FormGroup({'one': c});

        g.setErrors({'someGroupError': true});
        c.setErrors({'someError': true});

        expect(g.errors, {'someGroupError': true});
      });

      test('should reset errors when updating a value', () {
        final c = FormControl<String?>('oldValue');
        final g = FormGroup({'one': c});

        g.setErrors({'someGroupError': true});
        c.setErrors({'someError': true});

        c.setValue('newValue');

        expect(c.errors, isNull);
        expect(g.errors, isNull);
      });
    });

    group('disable() & enable()', () {
      test('should mark the control as disabled', () {
        final c = FormControl<Object?>(null);
        expect(c.disabled, false);
        expect(c.valid, true);

        c.disable();
        expect(c.disabled, true);
        expect(c.valid, false);

        c.enable();
        expect(c.disabled, false);
        expect(c.valid, true);
      });

      test('should set the control status as disabled', () {
        final c = FormControl<Object?>(null);
        expect(c.status, FormControlStatus.valid);

        c.disable();
        expect(c.status, FormControlStatus.disabled);

        c.enable();
        expect(c.status, FormControlStatus.valid);
      });

      test('should retain the original value when disabled', () {
        final c = FormControl<String?>('some value');
        expect(c.value, 'some value');

        c.disable();
        expect(c.value, 'some value');

        c.enable();
        expect(c.value, 'some value');
      });

      test('should keep the disabled control in the group, but return false for contains()', () {
        final c = FormControl<String?>('');
        final g = FormGroup({'one': c});

        expect(g.get('one'), isNotNull);
        expect(g.contains('one'), true);

        c.disable();
        expect(g.get('one'), isNotNull);
        expect(g.contains('one'), false);
      });

      test('should mark the parent group disabled if all controls are disabled', () {
        final c = FormControl<Object?>(null);
        final c2 = FormControl<Object?>(null);
        final g = FormGroup({'one': c, 'two': c2});
        expect(g.enabled, true);

        c.disable();
        expect(g.enabled, true);

        c2.disable();
        expect(g.enabled, false);

        c.enable();
        expect(g.enabled, true);
      });

      test('should update the parent group value when child control status changes', () {
        final c = FormControl<String?>('one');
        final c2 = FormControl<String?>('two');
        final g = FormGroup({'one': c, 'two': c2});
        expect(g.value, {'one': 'one', 'two': 'two'});

        c.disable();
        expect(g.value, {'two': 'two'});

        c2.disable();
        expect(g.value, {'one': 'one', 'two': 'two'});

        c.enable();
        expect(g.value, {'one': 'one'});
      });

      test('should mark the parent array disabled if all controls are disabled', () {
        final c = FormControl<Object?>(null);
        final c2 = FormControl<Object?>(null);
        final a = FormArray([c, c2]);
        expect(a.enabled, true);

        c.disable();
        expect(a.enabled, true);

        c2.disable();
        expect(a.enabled, false);

        c.enable();
        expect(a.enabled, true);
      });

      test('should update the parent array value when child control status changes', () {
        final c = FormControl<String?>('one');
        final c2 = FormControl<String?>('two');
        final a = FormArray([c, c2]);
        expect(a.value, ['one', 'two']);

        c.disable();
        expect(a.value, ['two']);

        c2.disable();
        expect(a.value, ['one', 'two']);

        c.enable();
        expect(a.value, ['one']);
      });

      test('should ignore disabled array controls when determining dirtiness', () {
        final c = FormControl<String?>('one');
        final c2 = FormControl<String?>('two');
        final a = FormArray([c, c2]);
        c.markAsDirty();
        expect(a.dirty, true);

        c.disable();
        expect(c.dirty, true);
        expect(a.dirty, false);

        c.enable();
        expect(a.dirty, true);
      });

      test('should not make a dirty array not dirty when disabling controls', () {
        final c = FormControl<String?>('one');
        final c2 = FormControl<String?>('two');
        final a = FormArray([c, c2]);

        a.markAsDirty();
        expect(a.dirty, true);
        expect(c.dirty, false);

        c.disable();
        expect(a.dirty, true);

        c.enable();
        expect(a.dirty, true);
      });

      test('should ignore disabled controls in validation', () {
        final c = FormControl<Object?>(null, Validators.required);
        final c2 = FormControl<Object?>(null);
        final g = FormGroup({'one': c, 'two': c2});
        expect(g.valid, false);

        c.disable();
        expect(g.valid, true);

        c.enable();
        expect(g.valid, false);
      });

      test('should ignore disabled controls when serializing value in a group', () {
        final c = FormControl<String?>('one');
        final c2 = FormControl<String?>('two');
        final g = FormGroup({'one': c, 'two': c2});
        expect(g.value, {'one': 'one', 'two': 'two'});

        c.disable();
        expect(g.value, {'two': 'two'});

        c.enable();
        expect(g.value, {'one': 'one', 'two': 'two'});
      });

      test('should ignore disabled controls when serializing value in an array', () {
        final c = FormControl<String?>('one');
        final c2 = FormControl<String?>('two');
        final a = FormArray([c, c2]);
        expect(a.value, ['one', 'two']);

        c.disable();
        expect(a.value, ['two']);

        c.enable();
        expect(a.value, ['one', 'two']);
      });

      test('should ignore disabled controls when determining dirtiness', () {
        final c = FormControl<String?>('one');
        final c2 = FormControl<String?>('two');
        final g = FormGroup({'one': c, 'two': c2});
        c.markAsDirty();
        expect(g.dirty, true);

        c.disable();
        expect(c.dirty, true);
        expect(g.dirty, false);

        c.enable();
        expect(g.dirty, true);
      });

      test('should not make a dirty group not dirty when disabling controls', () {
        final c = FormControl<String?>('one');
        final c2 = FormControl<String?>('two');
        final g = FormGroup({'one': c, 'two': c2});

        g.markAsDirty();
        expect(g.dirty, true);
        expect(c.dirty, false);

        c.disable();
        expect(g.dirty, true);

        c.enable();
        expect(g.dirty, true);
      });

      test('should ignore disabled controls when determining touched state', () {
        final c = FormControl<String?>('one');
        final c2 = FormControl<String?>('two');
        final g = FormGroup({'one': c, 'two': c2});
        c.markAsTouched();
        expect(g.touched, true);

        c.disable();
        expect(c.touched, true);
        expect(g.touched, false);

        c.enable();
        expect(g.touched, true);
      });

      test('should not run validators on disabled controls', () {
        var calls = 0;
        ValidationErrors? validator(AbstractControl<Object?> control) {
          calls++;
          return null;
        }

        final c = FormControl<String?>('', validator);
        expect(calls, 1);

        c.disable();
        expect(calls, 1);

        c.setValue('value');
        expect(calls, 1);

        c.enable();
        expect(calls, 2);
      });

      group('disabled errors', () {
        test('should clear out the errors when disabled', () {
          final c = FormControl<String?>('', Validators.required);
          expect(c.errors, {'required': true});

          c.disable();
          expect(c.errors, isNull);

          c.enable();
          expect(c.errors, {'required': true});
        });

        test('should clear out async errors when disabled', () async {
          final c = FormControl<String?>('', null, asyncValidator('expected'));
          await timeout();
          expect(c.errors, {'async': true});

          c.disable();
          expect(c.errors, isNull);

          c.enable();
          await timeout();
          expect(c.errors, {'async': true});
        });
      });

      group('disabled events', () {
        late List<String> logger;
        late FormControl<String?> c;
        late FormGroup g;

        setUp(() {
          logger = [];
          c = FormControl<String?>('', Validators.required);
          g = FormGroup({'one': c});
        });

        test('should emit a statusChange event when disabled status changes', () {
          c.statusChanges.listen((status) => logger.add('$status'));

          c.disable();
          expect(logger, ['DISABLED']);

          c.enable();
          expect(logger, ['DISABLED', 'INVALID']);
        });

        test('should emit status change events in correct order', () {
          c.statusChanges.listen((_) => logger.add('control'));
          g.statusChanges.listen((_) => logger.add('group'));

          c.disable();
          expect(logger, ['control', 'group']);
        });

        test('should throw when sync validator passed into async validator param', () {
          FormControl<String?> fn() => FormControl<String?>('', syncValidator, syncValidator);
          // test for the specific error since without the error check it would still throw an error
          // but
          // not a meaningful one
          expect(
            fn,
            throwsA(isA<RuntimeError>().having(
              (e) => e.toString(),
              'message',
              matches(RegExp(
                r'NG01101: Expected async validator to return Promise or Observable\. Are you using a synchronous '
                r'validator where an async validator is expected\? Find more at https://(?:next\.)?angular\.dev/errors/NG01101',
              )),
            )),
          );
        });

        test('should not emit value change events when emitEvent = false', () {
          c.valueChanges.listen((_) => logger.add('control'));
          g.valueChanges.listen((_) => logger.add('group'));

          c.disable(emitEvent: false);
          expect(logger, isEmpty);
          c.enable(emitEvent: false);
          expect(logger, isEmpty);
        });

        test('should not emit status change events when emitEvent = false', () {
          c.statusChanges.listen((_) => logger.add('control'));
          g.statusChanges.listen((_) => logger.add('form'));

          c.disable(emitEvent: false);
          expect(logger, isEmpty);
          c.enable(emitEvent: false);
          expect(logger, isEmpty);
        });
      });
    });

    group('pending', () {
      late FormControl<String?> c;

      setUp(() {
        c = FormControl<String?>('value');
      });

      test('should be false after creating a control', () {
        expect(c.pending, false);
      });

      test('should be true after changing the value of the control', () {
        c.markAsPending();
        expect(c.pending, true);
      });

      group('status change events', () {
        late List<String> logger;

        setUp(() {
          logger = [];
          c.statusChanges.listen((status) => logger.add('$status'));
        });

        test('should emit event after marking control as pending', () {
          c.markAsPending();
          expect(logger, ['PENDING']);
        });

        test('should not emit event when emitEvent = false', () {
          c.markAsPending(emitEvent: false);
          expect(logger, isEmpty);
        });
      });
    });

    group('can be extended', () {
      // We don't technically support extending Forms classes, but people do it anyway.
      // We need to make sure that there is some way to extend them to avoid causing breakage.

      test('should perform basic FormControl operations', () {
        final nc = FCExt(<String, Object?>{'value': 'foo'});
        nc.setValue('bar');
        // There is no need to assert because, if this test compiles, then it is possible to correctly
        // extend FormControl.
      });
    });

    group('inspecting the prototype still provides FormControl type', () {
      // This is a nullable FormControl, and we want the type test to narrow the type.
      // ignore: unnecessary_nullable_for_final_variable_declarations
      final FormControl<Object?>? fcOrNull = FormControl<Object?>(42);

      test('and is appropriately narrowed', () {
        final value = fcOrNull;
        if (value is FormControl) {
          // If the type test does not narrow, this code will not compile due to null being in the
          // type.
          value.setValue(7);
        }
      });
    });

    // Not ported: 'Function.name' / 'returns FormControl' checks the JavaScript
    // constructor's `name` property, which has no Dart equivalent (a Type's
    // string form depends on type arguments and minification).

    group('FormControl.setValue is untracked', () {
      // Adapted: Angular hosts the control in a TestBed component bound with
      // `[formControl]` to a ControlValueAccessor whose `writeValue` reads a
      // signal. FormControlDirective forwards model changes to `writeValue`
      // through the control's `registerOnChange` callback, so the callback
      // below stands for the CVA (it reads the "dangerous" signal), and
      // `await timeout()` replaces `fixture.whenStable()` (effects flush in a
      // microtask).
      late WritableSignal<int> cvaSignal;
      late FormControl<String?> control;
      Object? lastReadInWriteValue;
      Object? lastWrittenValue;

      setUp(() {
        cvaSignal = signal(0);
        control = FormControl<String?>('');
        control.registerOnChange((value, emitModelEvent) {
          // If setValue() is not untracked, the *caller* effect/computed may accidentally track this read.
          lastReadInWriteValue = cvaSignal();
          lastWrittenValue = value;
        });
      });

      Future<void> runScenario(void Function(String value) update) async {
        final driver = signal('A');
        var runs = 0;

        final ref = effect((onCleanup) {
          runs++;

          // Only dependency we *want* is `driver()`.
          update(driver());
        }, manualCleanup: true);

        await timeout();
        expect(runs, 1);
        expect(lastWrittenValue, 'A');

        // Changing the CVA signal should NOT re-run the effect.
        cvaSignal.set(1);
        await timeout();
        expect(runs, 1);

        // Changing the driver signal SHOULD re-run the effect.
        driver.set('B');
        await timeout();
        expect(runs, 2);
        expect(lastWrittenValue, 'B');
        expect(lastReadInWriteValue, 1);

        ref.destroy();
      }

      test('should NOT track signals read inside CVA.writeValue when setValue is called inside an effect', () async {
        await runScenario((value) => control.setValue(value));
      });

      test('should NOT track signals read inside CVA.writeValue when patchValue is called inside an effect', () async {
        await runScenario((value) => control.patchValue(value));
      });

      test('should NOT track signals read inside CVA.writeValue when reset is called inside an effect', () async {
        await runScenario((value) => control.reset(value: value));
      });
    });
  });
}
