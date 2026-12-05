// Port of angular/packages/forms/test/form_array_spec.ts.
//
// Mapping notes (see also form_control_test.dart):
// * `new FormArray<any>([])` becomes `FormArray<AbstractControl<Object?>>([])`.
// * JavaScript sparse arrays (`[, 'two']`) have no Dart counterpart: specs
//   whose meaning depends on array holes (`undefined` entries skipped by
//   `forEach`) are not ported; `[undefined]` maps to `[null]`.
// * RxJS `of(x)` is [syncOf]; async specs run under [autoTick] (Angular's
//   `useAutoTick()`).
@TestOn('vm')
library;

import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:test/test.dart';

import 'util.dart';

Matcher throwsErrorMatching(String pattern) =>
    throwsA(predicate((Object? e) => RegExp(pattern).hasMatch(e.toString()), 'an error matching /$pattern/'));

void main() {
  group('FormArray', () {
    group('adding/removing', () {
      late FormArray<AbstractControl<Object?>> a;
      late FormControl<int?> c1;
      late FormControl<int?> c2;
      late FormControl<int?> c3;
      late List<String> logger;

      setUp(() {
        a = FormArray<AbstractControl<Object?>>([]);
        c1 = FormControl<int?>(1);
        c2 = FormControl<int?>(2);
        c3 = FormControl<int?>(3);
        logger = [];
      });

      test('should support pushing', () {
        a.push(c1);
        expect(a.length, 1);
        expect(a.controls, [c1]);
      });

      test('should support pushing an array', () {
        a.push([c1, c2]);
        expect(a.length, 2);
        expect(a.controls, [c1, c2]);
      });

      test('should support removing', () {
        a.push(c1);
        a.push(c2);
        a.push(c3);

        a.removeAt(1);

        expect(a.controls, [c1, c3]);
      });

      test('should support clearing', () {
        a.push(c1);
        a.push(c2);
        a.push(c3);

        a.clear();

        expect(a.controls, isEmpty);

        a.clear();

        expect(a.controls, isEmpty);
      });

      test('should support inserting', () {
        a.push(c1);
        a.push(c3);

        a.insert(1, c2);

        expect(a.controls, [c1, c2, c3]);
      });

      test('should not emit events when calling `FormArray.push` with `emitEvent: false`', () {
        a.valueChanges.listen((_) => logger.add('value change'));
        a.statusChanges.listen((_) => logger.add('status change'));

        a.push(c1, emitEvent: false);

        expect(a.length, 1);
        expect(a.controls, [c1]);
        expect(logger, isEmpty);
      });

      test('should not emit events when calling `FormArray.removeAt` with `emitEvent: false`', () {
        a.push(c1);
        a.push(c2);
        a.push(c3);

        a.valueChanges.listen((_) => logger.add('value change'));
        a.statusChanges.listen((_) => logger.add('status change'));

        a.removeAt(1, emitEvent: false);

        expect(a.controls, [c1, c3]);
        expect(logger, isEmpty);
      });

      test('should not emit events when calling `FormArray.clear` with `emitEvent: false`', () {
        a.push(c1);
        a.push(c2);
        a.push(c3);

        a.valueChanges.listen((_) => logger.add('value change'));
        a.statusChanges.listen((_) => logger.add('status change'));

        a.clear(emitEvent: false);

        expect(a.controls, isEmpty);
        expect(logger, isEmpty);
      });

      test('should not emit events when calling `FormArray.insert` with `emitEvent: false`', () {
        a.push(c1);
        a.push(c3);

        a.valueChanges.listen((_) => logger.add('value change'));
        a.statusChanges.listen((_) => logger.add('status change'));

        a.insert(1, c2, emitEvent: false);

        expect(a.controls, [c1, c2, c3]);
        expect(logger, isEmpty);
      });

      test('should not emit events when calling `FormArray.setControl` with `emitEvent: false`', () {
        a.push(c1);
        a.push(c3);

        a.valueChanges.listen((_) => logger.add('value change'));
        a.statusChanges.listen((_) => logger.add('status change'));

        a.setControl(1, c2, emitEvent: false);

        expect(a.controls, [c1, c2]);
        expect(logger, isEmpty);
      });

      test('should not emit status change events when `FormArray.push` is called with `emitEvent: false`', () {
        // Adding validators to make sure there are no status change event submitted when form
        // becomes invalid.
        ValidationErrors? validatorFn(AbstractControl<Object?> value) =>
            (value as FormArray).controls.isNotEmpty ? <String, Object?>{'controls': true} : null;
        Stream<ValidationErrors?> asyncValidatorFn(AbstractControl<Object?> value) =>
            syncOf<ValidationErrors?>(validatorFn(value));
        final arr = FormArray<AbstractControl<Object?>>([], validatorFn, asyncValidatorFn);
        expect(arr.valid, true);

        arr.statusChanges.listen((_) => logger.add('status change'));

        arr.push(c1, emitEvent: false);

        expect(arr.valid, false);
        expect(logger, isEmpty);
      });

      test('should not emit events on the parent when called with `emitEvent: false`', () {
        final form = FormGroup({'child': a});

        form.valueChanges.listen((_) => logger.add('form value change'));
        a.valueChanges.listen((_) => logger.add('array value change'));
        form.statusChanges.listen((_) => logger.add('form status change'));
        a.statusChanges.listen((_) => logger.add('array status change'));

        a.push(FormControl<int?>(5), emitEvent: false);
        expect(logger, isEmpty);
      });
    });

    group('value', () {
      test('should be the reduced value of the child controls', () {
        final a = FormArray([FormControl<int?>(1), FormControl<int?>(2)]);
        expect(a.value, [1, 2]);
      });

      test('should be an empty array when there are no child controls', () {
        final a = FormArray<AbstractControl<Object?>>([]);
        expect(a.value, isEmpty);
      });
    });

    group('getRawValue()', () {
      late FormArray<AbstractControl<Object?>> a;

      test('should work with nested form groups/arrays', () {
        a = FormArray<AbstractControl<Object?>>([
          FormGroup({
            'c2': FormControl<String?>('v2'),
            'c3': FormControl<String?>('v3'),
          }),
          FormArray([FormControl<String?>('v4'), FormControl<String?>('v5')]),
        ]);
        a.at(0).get('c3')!.disable();
        (a.at(1) as FormArray).at(1).disable();

        expect(a.getRawValue(), [
          {'c2': 'v2', 'c3': 'v3'},
          ['v4', 'v5'],
        ]);
      });
    });

    FormArray<AbstractControl<Object?>> createNestedArray() => FormArray<AbstractControl<Object?>>([
          FormControl<String?>('v1'),
          FormControl<String?>('v2'),
          FormGroup({'c1': FormControl<String?>('v1')}),
          FormArray([
            FormGroup({'c2': FormControl<String?>('v2')}),
          ]),
        ]);

    group('markAllAsDirty', () {
      test('should mark all descendants as dirty', () {
        final formArray = createNestedArray();

        expect(formArray.dirty, false);

        final control1 = formArray.at(0) as FormControl;

        expect(control1.dirty, false);

        final group1 = formArray.at(2) as FormGroup;

        expect(group1.dirty, false);

        final group1Control1 = group1.get('c1')! as FormControl;

        expect(group1Control1.dirty, false);

        final innerFormArray = formArray.at(3) as FormArray;

        expect(innerFormArray.dirty, false);

        final innerFormArrayGroup = innerFormArray.at(0) as FormGroup;

        expect(innerFormArrayGroup.dirty, false);

        final innerFormArrayGroupControl1 = innerFormArrayGroup.get('c2')! as FormControl;

        expect(innerFormArrayGroupControl1.dirty, false);

        formArray.markAllAsDirty();

        expect(formArray.dirty, true);

        expect(control1.dirty, true);

        expect(group1.dirty, true);

        expect(group1Control1.dirty, true);

        expect(innerFormArray.dirty, true);

        expect(innerFormArrayGroup.dirty, true);

        expect(innerFormArrayGroupControl1.dirty, true);
      });
    });

    group('markAllAsTouched', () {
      test('should mark all descendants as touched', () {
        final formArray = createNestedArray();

        expect(formArray.touched, false);

        final control1 = formArray.at(0) as FormControl;

        expect(control1.touched, false);

        final group1 = formArray.at(2) as FormGroup;

        expect(group1.touched, false);

        final group1Control1 = group1.get('c1')! as FormControl;

        expect(group1Control1.touched, false);

        final innerFormArray = formArray.at(3) as FormArray;

        expect(innerFormArray.touched, false);

        final innerFormArrayGroup = innerFormArray.at(0) as FormGroup;

        expect(innerFormArrayGroup.touched, false);

        final innerFormArrayGroupControl1 = innerFormArrayGroup.get('c2')! as FormControl;

        expect(innerFormArrayGroupControl1.touched, false);

        formArray.markAllAsTouched();

        expect(formArray.touched, true);

        expect(control1.touched, true);

        expect(group1.touched, true);

        expect(group1Control1.touched, true);

        expect(innerFormArray.touched, true);

        expect(innerFormArrayGroup.touched, true);

        expect(innerFormArrayGroupControl1.touched, true);
      });
    });

    group('setValue', () {
      late FormControl<String?> c;
      late FormControl<String?> c2;
      late FormArray<FormControl<String?>> a;

      setUp(() {
        c = FormControl<String?>('');
        c2 = FormControl<String?>('');
        a = FormArray([c, c2]);
      });

      test('should set its own value', () {
        a.setValue(['one', 'two']);
        expect(a.value, ['one', 'two']);
      });

      test('should set child values', () {
        a.setValue(['one', 'two']);
        expect(c.value, 'one');
        expect(c2.value, 'two');
      });

      test('should set values for disabled child controls', () {
        c2.disable();
        a.setValue(['one', 'two']);
        expect(c2.value, 'two');
        expect(a.value, ['one']);
        expect(a.getRawValue(), ['one', 'two']);
      });

      test('should set value for disabled arrays', () {
        a.disable();
        a.setValue(['one', 'two']);
        expect(c.value, 'one');
        expect(c2.value, 'two');
        expect(a.value, ['one', 'two']);
      });

      test('should set parent values', () {
        final form = FormGroup({'parent': a});
        a.setValue(['one', 'two']);
        expect(form.value, {
          'parent': ['one', 'two'],
        });
      });

      test('should not update the parent explicitly specified', () {
        final form = FormGroup({'parent': a});
        a.setValue(['one', 'two'], onlySelf: true);

        expect(form.value, {
          'parent': ['', ''],
        });
      });

      // Not ported: 'should throw if fields are missing from supplied value
      // (subset)' calls `setValue([, 'two'])`; the missing value is a sparse
      // array hole (`undefined`), which Dart lists cannot express (a null
      // entry is a value, as in Angular).

      test('should throw if a value is provided for a missing control (superset)', () {
        expect(
          () => a.setValue(['one', 'two', 'three']),
          throwsErrorMatching('NG01001: Cannot find form control at index: 2'),
        );
      });

      test('should throw if a value is not provided for a disabled control', () {
        c2.disable();
        expect(
          () => a.setValue(['one']),
          throwsErrorMatching('NG01002: Must supply a value for form control at index: 1'),
        );
      });

      test('should throw if no controls are set yet', () {
        final empty = FormArray<AbstractControl<Object?>>([]);
        expect(() => empty.setValue(['one']), throwsErrorMatching('no form controls registered with this array'));
      });

      group('setValue() events', () {
        late FormGroup form;
        late List<Object?> logger;

        setUp(() {
          form = FormGroup({'parent': a});
          logger = [];
        });

        test('should emit one valueChange event per control', () {
          form.valueChanges.listen((_) => logger.add('form'));
          a.valueChanges.listen((_) => logger.add('array'));
          c.valueChanges.listen((_) => logger.add('control1'));
          c2.valueChanges.listen((_) => logger.add('control2'));

          a.setValue(['one', 'two']);
          expect(logger, ['control1', 'control2', 'array', 'form']);
        });

        test('should not fire events when called with `emitEvent: false`', () {
          form.valueChanges.listen((_) => logger.add('form'));
          a.valueChanges.listen((_) => logger.add('array'));
          c.valueChanges.listen((_) => logger.add('control1'));
          c2.valueChanges.listen((_) => logger.add('control2'));

          a.setValue(['one', 'two'], emitEvent: false);
          expect(logger, isEmpty);
        });

        test('should emit one statusChange event per control', () {
          form.statusChanges.listen((_) => logger.add('form'));
          a.statusChanges.listen((_) => logger.add('array'));
          c.statusChanges.listen((_) => logger.add('control1'));
          c2.statusChanges.listen((_) => logger.add('control2'));

          a.setValue(['one', 'two']);
          expect(logger, ['control1', 'control2', 'array', 'form']);
        });
      });
    });

    group('patchValue', () {
      late FormControl<String?> c;
      late FormControl<String?> c2;
      late FormArray<FormControl<String?>> a;
      late FormArray<FormArray<FormControl<String?>>> a2;

      setUp(() {
        c = FormControl<String?>('');
        c2 = FormControl<String?>('');
        a = FormArray([c, c2]);
        a2 = FormArray([a]);
      });

      test('should set its own value', () {
        a.patchValue(['one', 'two']);
        expect(a.value, ['one', 'two']);
      });

      test('should set child values', () {
        a.patchValue(['one', 'two']);
        expect(c.value, 'one');
        expect(c2.value, 'two');
      });

      test('should patch disabled control values', () {
        c2.disable();
        a.patchValue(['one', 'two']);
        expect(c2.value, 'two');
        expect(a.value, ['one']);
        expect(a.getRawValue(), ['one', 'two']);
      });

      test('should patch disabled control arrays', () {
        a.disable();
        a.patchValue(['one', 'two']);
        expect(c.value, 'one');
        expect(c2.value, 'two');
        expect(a.value, ['one', 'two']);
      });

      test('should set parent values', () {
        final form = FormGroup({'parent': a});
        a.patchValue(['one', 'two']);
        expect(form.value, {
          'parent': ['one', 'two'],
        });
      });

      test('should not update the parent explicitly specified', () {
        final form = FormGroup({'parent': a});
        a.patchValue(['one', 'two'], onlySelf: true);

        expect(form.value, {
          'parent': ['', ''],
        });
      });

      // Not ported: 'should ignore fields that are missing from supplied value
      // (subset)' (`patchValue([, 'two'])`) and 'should ignore any value
      // provided for a missing control (superset)' (`patchValue([, ,
      // 'three'])`) rely on sparse-array holes being skipped by `forEach`;
      // Dart lists have no holes.

      test('should not ignore fields that are null', () {
        a.patchValue([null]);
        expect(a.value, [null, '']);
      });

      test('should ignore a array if `null` or `undefined` are used as values', () {
        // Dart has no `undefined`: both Angular cases map to null.
        const initialState = [
          ['', ''],
        ];

        a2.patchValue([null]);
        expect(a2.value, initialState);

        a2.patchValue([null]);
        expect(a2.value, initialState);
      });

      group('patchValue() events', () {
        late FormGroup form;
        late List<Object?> logger;

        setUp(() {
          form = FormGroup({'parent': a});
          logger = [];
        });

        test('should emit one valueChange event per control', () {
          form.valueChanges.listen((_) => logger.add('form'));
          a.valueChanges.listen((_) => logger.add('array'));
          c.valueChanges.listen((_) => logger.add('control1'));
          c2.valueChanges.listen((_) => logger.add('control2'));

          a.patchValue(['one', 'two']);
          expect(logger, ['control1', 'control2', 'array', 'form']);
        });

        test('should not emit valueChange events for skipped controls', () {
          form.valueChanges.listen((_) => logger.add('form'));
          a.valueChanges.listen((_) => logger.add('array'));
          c.valueChanges.listen((_) => logger.add('control1'));
          c2.valueChanges.listen((_) => logger.add('control2'));

          a.patchValue(['one']);
          expect(logger, ['control1', 'array', 'form']);
        });

        test('should not emit valueChange events for skipped controls (represented as `null` or `undefined`)', () {
          void logEvent(Object? _) => logger.add('valueChanges event');

          final innerControls = a2.controls[0].controls;
          final formArrayControl1 = innerControls[0];
          final formArrayControl2 = innerControls[1];

          formArrayControl1.valueChanges.listen(logEvent);
          formArrayControl2.valueChanges.listen(logEvent);

          // Dart has no `undefined`: both Angular cases map to null.
          a2.patchValue([null]);
          a2.patchValue([null]);

          // No events are expected in `valueChanges` since
          // all controls were skipped in `patchValue`.
          expect(logger, isEmpty);
        });

        test('should not fire events when called with `emitEvent: false`', () {
          form.valueChanges.listen((_) => logger.add('form'));
          a.valueChanges.listen((_) => logger.add('array'));
          c.valueChanges.listen((_) => logger.add('control1'));
          c2.valueChanges.listen((_) => logger.add('control2'));

          a.patchValue(['one', 'two'], emitEvent: false);
          expect(logger, isEmpty);
        });

        test('should emit one statusChange event per control', () {
          form.statusChanges.listen((_) => logger.add('form'));
          a.statusChanges.listen((_) => logger.add('array'));
          c.statusChanges.listen((_) => logger.add('control1'));
          c2.statusChanges.listen((_) => logger.add('control2'));

          a.patchValue(['one', 'two']);
          expect(logger, ['control1', 'control2', 'array', 'form']);
        });
      });
    });

    group('reset()', () {
      late FormControl<String?> c;
      late FormControl<String?> c2;
      late FormArray<FormControl<String?>> a;

      setUp(() {
        c = FormControl<String?>('initial value');
        c2 = FormControl<String?>('');
        a = FormArray([c, c2]);
      });

      test('should set its own value if value passed', () {
        a.setValue(['new value', 'new value']);

        a.reset(value: ['initial value', '']);
        expect(a.value, ['initial value', '']);
      });

      test('should not update the parent when explicitly specified', () {
        final form = FormGroup({'a': a});
        a.reset(value: ['one', 'two'], onlySelf: true);

        expect(form.value, {
          'a': ['initial value', ''],
        });
      });

      test('should set its own value if boxed value passed', () {
        a.setValue(['new value', 'new value']);

        a.reset(value: [const FormControlState('initial value', disabled: false), '']);
        expect(a.value, ['initial value', '']);
      });

      test('should clear its own value if no value passed', () {
        a.setValue(['new value', 'new value']);

        a.reset();
        expect(a.value, [null, null]);
      });

      test('should set the value of each of its child controls if value passed', () {
        a.setValue(['new value', 'new value']);

        a.reset(value: ['initial value', '']);
        expect(c.value, 'initial value');
        expect(c2.value, '');
      });

      test('should clear the value of each of its child controls if no value', () {
        a.setValue(['new value', 'new value']);

        a.reset();
        expect(c.value, isNull);
        expect(c2.value, isNull);
      });

      test('should set the value of its parent if value passed', () {
        final form = FormGroup({'a': a});
        a.setValue(['new value', 'new value']);

        a.reset(value: ['initial value', '']);
        expect(form.value, {
          'a': ['initial value', ''],
        });
      });

      test('should clear the value of its parent if no value passed', () {
        final form = FormGroup({'a': a});
        a.setValue(['new value', 'new value']);

        a.reset();
        expect(form.value, {
          'a': [null, null],
        });
      });

      test('should mark itself as pristine', () {
        a.markAsDirty();
        expect(a.pristine, false);

        a.reset();
        expect(a.pristine, true);
      });

      test('should mark all child controls as pristine', () {
        c.markAsDirty();
        c2.markAsDirty();
        expect(c.pristine, false);
        expect(c2.pristine, false);

        a.reset();
        expect(c.pristine, true);
        expect(c2.pristine, true);
      });

      test('should mark the parent as pristine if all siblings pristine', () {
        final c3 = FormControl<String?>('');
        final form = FormGroup({'a': a, 'c3': c3});

        a.markAsDirty();
        expect(form.pristine, false);

        a.reset();
        expect(form.pristine, true);
      });

      test('should not mark the parent pristine if any dirty siblings', () {
        final c3 = FormControl<String?>('');
        final form = FormGroup({'a': a, 'c3': c3});

        a.markAsDirty();
        c3.markAsDirty();
        expect(form.pristine, false);

        a.reset();
        expect(form.pristine, false);
      });

      test('should mark itself as untouched', () {
        a.markAsTouched();
        expect(a.untouched, false);

        a.reset();
        expect(a.untouched, true);
      });

      test('should mark all child controls as untouched', () {
        c.markAsTouched();
        c2.markAsTouched();
        expect(c.untouched, false);
        expect(c2.untouched, false);

        a.reset();
        expect(c.untouched, true);
        expect(c2.untouched, true);
      });

      test('should mark the parent untouched if all siblings untouched', () {
        final c3 = FormControl<String?>('');
        final form = FormGroup({'a': a, 'c3': c3});

        a.markAsTouched();
        expect(form.untouched, false);

        a.reset();
        expect(form.untouched, true);
      });

      test('should not mark the parent untouched if any touched siblings', () {
        final c3 = FormControl<String?>('');
        final form = FormGroup({'a': a, 'c3': c3});

        a.markAsTouched();
        c3.markAsTouched();
        expect(form.untouched, false);

        a.reset();
        expect(form.untouched, false);
      });

      test('should retain previous disabled state', () {
        a.disable();
        a.reset();

        expect(a.disabled, true);
      });

      test('should set child disabled state if boxed value passed', () {
        a.disable();
        a.reset(value: [const FormControlState('', disabled: false), '']);

        expect(c.disabled, false);
        expect(a.disabled, false);
      });

      group('reset() events', () {
        late FormGroup form;
        late FormControl<String?> c3;
        late List<Object?> logger;

        setUp(() {
          c3 = FormControl<String?>('');
          form = FormGroup({'a': a, 'c3': c3});
          logger = [];
        });

        test('should emit one valueChange event per reset control', () {
          form.valueChanges.listen((_) => logger.add('form'));
          a.valueChanges.listen((_) => logger.add('array'));
          c.valueChanges.listen((_) => logger.add('control1'));
          c2.valueChanges.listen((_) => logger.add('control2'));
          c3.valueChanges.listen((_) => logger.add('control3'));

          a.reset();
          expect(logger, ['control1', 'control2', 'array', 'form']);
        });

        test('should not fire events when called with `emitEvent: false`', () {
          form.valueChanges.listen((_) => logger.add('form'));
          a.valueChanges.listen((_) => logger.add('array'));
          c.valueChanges.listen((_) => logger.add('control1'));
          c2.valueChanges.listen((_) => logger.add('control2'));
          c3.valueChanges.listen((_) => logger.add('control3'));

          a.reset(value: <Object?>[], emitEvent: false);
          expect(logger, isEmpty);
        });

        test('should emit one statusChange event per reset control', () {
          form.statusChanges.listen((_) => logger.add('form'));
          a.statusChanges.listen((_) => logger.add('array'));
          c.statusChanges.listen((_) => logger.add('control1'));
          c2.statusChanges.listen((_) => logger.add('control2'));
          c3.statusChanges.listen((_) => logger.add('control3'));

          a.reset();
          expect(logger, ['control1', 'control2', 'array', 'form']);
        });

        test(
            'should mark as pristine and not dirty before emitting valueChange and statusChange events when resetting',
            () {
          void pristineAndNotDirty(Object? _) {
            expect(a.pristine, true);
            expect(a.dirty, false);
          }

          c2.markAsDirty();
          expect(a.pristine, false);
          expect(a.dirty, true);

          a.valueChanges.listen(pristineAndNotDirty);
          a.statusChanges.listen(pristineAndNotDirty);

          a.reset();
        });
      });
    });

    group('errors', () {
      test('should run the validator when the value changes', () {
        ValidationErrors? simpleValidator(AbstractControl<Object?> c) =>
            (c as FormArray).controls[0].value != 'correct' ? <String, Object?>{'broken': true} : null;

        final c = FormControl<String?>('');
        final g = FormArray([c], simpleValidator);

        c.setValue('correct');

        expect(g.valid, true);
        expect(g.errors, isNull);

        c.setValue('incorrect');

        expect(g.valid, false);
        expect(g.errors, {'broken': true});
      });
    });

    group('dirty', () {
      late FormControl<String?> c;
      late FormArray<FormControl<String?>> a;

      setUp(() {
        c = FormControl<String?>('value');
        a = FormArray([c]);
      });

      test('should be false after creating a control', () {
        expect(a.dirty, false);
      });

      test('should be true after changing the value of the control', () {
        c.markAsDirty();

        expect(a.dirty, true);
      });
    });

    group('touched', () {
      late FormControl<String?> c;
      late FormArray<FormControl<String?>> a;

      setUp(() {
        c = FormControl<String?>('value');
        a = FormArray([c]);
      });

      test('should be false after creating a control', () {
        expect(a.touched, false);
      });

      test('should be true after child control is marked as touched', () {
        c.markAsTouched();

        expect(a.touched, true);
      });
    });

    group('pending', () {
      late FormControl<String?> c;
      late FormArray<FormControl<String?>> a;

      setUp(() {
        c = FormControl<String?>('value');
        a = FormArray([c]);
      });

      test('should be false after creating a control', () {
        expect(c.pending, false);
        expect(a.pending, false);
      });

      test('should be true after changing the value of the control', () {
        c.markAsPending();

        expect(c.pending, true);
        expect(a.pending, true);
      });

      test('should not update the parent when onlySelf = true', () {
        c.markAsPending(onlySelf: true);

        expect(c.pending, true);
        expect(a.pending, false);
      });

      group('status change events', () {
        late List<String> logger;

        setUp(() {
          logger = [];
          a.statusChanges.listen((status) => logger.add('$status'));
        });

        test('should emit event after marking control as pending', () {
          c.markAsPending();
          expect(logger, ['PENDING']);
        });

        test('should not emit event from parent when onlySelf is true', () {
          c.markAsPending(onlySelf: true);
          expect(logger, isEmpty);
        });

        test('should not emit events when called with `emitEvent: false`', () {
          c.markAsPending(emitEvent: false);
          expect(logger, isEmpty);
        });

        test('should emit event when parent is markedAsPending', () {
          a.markAsPending();
          expect(logger, ['PENDING']);
        });
      });
    });

    group('valueChanges', () {
      late FormArray<FormControl<String?>> a;
      late FormControl<String?> c1;
      late FormControl<String?> c2;

      setUp(() {
        c1 = FormControl<String?>('old1');
        c2 = FormControl<String?>('old2');
        a = FormArray([c1, c2]);
      });

      test('should fire an event after the value has been updated', () {
        a.valueChanges.listen(expectAsync1((value) {
          expect(a.value, ['new1', 'old2']);
          expect(value, ['new1', 'old2']);
        }));
        c1.setValue('new1');
      });

      test("should fire an event after the control's observable fired an event", () {
        var controlCallbackIsCalled = false;

        c1.valueChanges.listen((value) {
          controlCallbackIsCalled = true;
        });

        a.valueChanges.listen(expectAsync1((value) {
          expect(controlCallbackIsCalled, true);
        }));

        c1.setValue('new1');
      });

      test('should fire an event when a control is removed', () {
        a.valueChanges.listen(expectAsync1((value) {
          expect(value, ['old1']);
        }));

        a.removeAt(1);
      });

      test('should fire an event when a control is added', () {
        a.removeAt(1);

        a.valueChanges.listen(expectAsync1((value) {
          expect(value, ['old1', 'old2']);
        }));

        a.push(c2);
      });

      test('should fire an event once when calling `FormArray.push` with an array of controls', () {
        a = FormArray<FormControl<String?>>([]);
        a.valueChanges.listen(expectAsync1((value) {
          expect(value, ['old1', 'old2']);
        }));

        a.push([c1, c2]);
      });
    });

    group('get', () {
      test('should return null when path is null', () {
        final g = FormGroup({});
        expect(g.get(null), isNull);
      });

      test('should return null when path is empty', () {
        final g = FormGroup({});
        expect(g.get(<Object?>[]), isNull);
      });

      test('should return null when path is invalid', () {
        final g = FormGroup({});
        expect(g.get('invalid'), isNull);
      });

      test('should return a child of a control group', () {
        final g = FormGroup({
          'one': FormControl<String?>('111'),
          'nested': FormGroup({'two': FormControl<String?>('222')}),
        });

        expect(g.get(['one'])!.value, '111');
        expect(g.get('one')!.value, '111');
        expect(g.get(['nested', 'two'])!.value, '222');
        expect(g.get('nested.two')!.value, '222');
      });

      test('should return an element of an array', () {
        final g = FormGroup({
          'array': FormArray([FormControl<String?>('111')]),
        });

        expect(g.get(['array', 0])!.value, '111');
      });
    });

    group('validator', () {
      ValidationErrors? simpleValidator(AbstractControl<Object?> c) =>
          c.get([0])!.value == 'correct' ? null : <String, Object?>{'broken': true};

      ValidationErrors? arrayRequiredValidator(AbstractControl<Object?> c) => Validators.required(c.get([0])!);

      test('should set a single validator', () {
        final a = FormArray([FormControl<String?>(null)], simpleValidator);
        expect(a.valid, false);
        expect(a.errors, {'broken': true});

        a.setValue(['correct']);
        expect(a.valid, true);
      });

      test('should set a single validator from options obj', () {
        final a = FormArray([FormControl<String?>(null)], AbstractControlOptions(validators: simpleValidator));
        expect(a.valid, false);
        expect(a.errors, {'broken': true});

        a.setValue(['correct']);
        expect(a.valid, true);
      });

      test('should set multiple validators from an array', () {
        final a = FormArray([FormControl<String?>(null)], [simpleValidator, arrayRequiredValidator]);
        expect(a.valid, false);
        expect(a.errors, {'required': true, 'broken': true});

        a.setValue(['c']);
        expect(a.valid, false);
        expect(a.errors, {'broken': true});

        a.setValue(['correct']);
        expect(a.valid, true);
      });

      test('should set multiple validators from options obj', () {
        final a = FormArray(
          [FormControl<String?>(null)],
          AbstractControlOptions(validators: [simpleValidator, arrayRequiredValidator]),
        );
        expect(a.valid, false);
        expect(a.errors, {'required': true, 'broken': true});

        a.setValue(['c']);
        expect(a.valid, false);
        expect(a.errors, {'broken': true});

        a.setValue(['correct']);
        expect(a.valid, true);
      });
    });

    group('asyncValidator', () {
      Stream<ValidationErrors?> otherObservableValidator(AbstractControl<Object?> c) =>
          syncOf<ValidationErrors?>(<String, Object?>{'other': true});

      test('should run the async validator', () => autoTick(() async {
            final c = FormControl<String?>('value');
            final g = FormArray([c], null, asyncValidator('expected'));

            expect(g.pending, true);

            await timeout();

            expect(g.errors, {'async': true});
            expect(g.pending, false);
          }));

      test('should set a single async validator from options obj', () => autoTick(() async {
            final g = FormArray(
              [FormControl<String?>('value')],
              AbstractControlOptions(asyncValidators: asyncValidator('expected')),
            );

            expect(g.pending, true);

            await timeout();

            expect(g.errors, {'async': true});
            expect(g.pending, false);
          }));

      test('should set multiple async validators from an array', () => autoTick(() async {
            final g = FormArray([FormControl<String?>('value')], null, [
              asyncValidator('expected'),
              otherObservableValidator,
            ]);

            expect(g.pending, true);

            await timeout();

            expect(g.errors, {'async': true, 'other': true});
            expect(g.pending, false);
          }));

      test('should set multiple async validators from options obj', () => autoTick(() async {
            final g = FormArray(
              [FormControl<String?>('value')],
              AbstractControlOptions(asyncValidators: [asyncValidator('expected'), otherObservableValidator]),
            );

            expect(g.pending, true);

            await timeout();

            expect(g.errors, {'async': true, 'other': true});
            expect(g.pending, false);
          }));

      test('should fire statusChanges events when async validators are added via options object', () => autoTick(() async {
            // The behavior is tested (in other spec files) for each of the model types (`FormControl`,
            // `FormGroup` and `FormArray`).
            final statuses = <String>[];

            // Create a form control with an async validator added via options object.
            final asc = FormArray<AbstractControl<Object?>>(
              [],
              AbstractControlOptions(
                asyncValidators: [(AbstractControl<Object?> c) => Future<ValidationErrors?>.value(null)],
              ),
            );

            // Subscribe to status changes.
            asc.statusChanges.listen((status) => statuses.add('$status'));

            // After a tick, the async validator should change status PENDING -> VALID.
            await timeout();
            expect(statuses, ['VALID']);
          }));
    });

    group('disable() & enable()', () {
      late FormArray<FormControl<Object?>> a;
      late FormControl<Object?> c;
      late FormControl<Object?> c2;

      setUp(() {
        c = FormControl<Object?>(null);
        c2 = FormControl<Object?>(null);
        a = FormArray([c, c2]);
      });

      test('should mark the array as disabled', () {
        expect(a.disabled, false);
        expect(a.valid, true);

        a.disable();
        expect(a.disabled, true);
        expect(a.valid, false);

        a.enable();
        expect(a.disabled, false);
        expect(a.valid, true);
      });

      test('should set the array status as disabled', () {
        expect(a.status, FormControlStatus.valid);

        a.disable();
        expect(a.status, FormControlStatus.disabled);

        a.enable();
        expect(a.status, FormControlStatus.valid);
      });

      test('should mark children of the array as disabled', () {
        expect(c.disabled, false);
        expect(c2.disabled, false);

        a.disable();
        expect(c.disabled, true);
        expect(c2.disabled, true);

        a.enable();
        expect(c.disabled, false);
        expect(c2.disabled, false);
      });

      test('should ignore disabled controls in validation', () {
        final g = FormGroup({
          'nested': FormArray([FormControl<Object?>(null, Validators.required)]),
          'two': FormControl<String?>('two'),
        });
        expect(g.valid, false);

        g.get('nested')!.disable();
        expect(g.valid, true);

        g.get('nested')!.enable();
        expect(g.valid, false);
      });

      test('should ignore disabled controls when serializing value', () {
        final g = FormGroup({
          'nested': FormArray([FormControl<String?>('one')]),
          'two': FormControl<String?>('two'),
        });
        expect(g.value, {
          'nested': ['one'],
          'two': 'two',
        });

        g.get('nested')!.disable();
        expect(g.value, {'two': 'two'});

        g.get('nested')!.enable();
        expect(g.value, {
          'nested': ['one'],
          'two': 'two',
        });
      });

      test('should ignore disabled controls when determining dirtiness', () {
        final g = FormGroup({'nested': a, 'two': FormControl<String?>('two')});
        g.get(['nested', 0])!.markAsDirty();
        expect(g.dirty, true);

        g.get('nested')!.disable();
        expect(g.get('nested')!.dirty, true);
        expect(g.dirty, false);

        g.get('nested')!.enable();
        expect(g.dirty, true);
      });

      test('should ignore disabled controls when determining touched state', () {
        final g = FormGroup({'nested': a, 'two': FormControl<String?>('two')});
        g.get(['nested', 0])!.markAsTouched();
        expect(g.touched, true);

        g.get('nested')!.disable();
        expect(g.get('nested')!.touched, true);
        expect(g.touched, false);

        g.get('nested')!.enable();
        expect(g.touched, true);
      });

      test('should keep empty, disabled arrays disabled when updating validity', () {
        final arr = FormArray<AbstractControl<Object?>>([]);
        expect(arr.status, FormControlStatus.valid);

        arr.disable();
        expect(arr.status, FormControlStatus.disabled);

        arr.updateValueAndValidity();
        expect(arr.status, FormControlStatus.disabled);

        arr.push(FormControl<String?>.state(const FormControlState('', disabled: true)));
        expect(arr.status, FormControlStatus.disabled);

        arr.push(FormControl<Object?>(null));
        expect(arr.status, FormControlStatus.valid);
      });

      test('should re-enable empty, disabled arrays', () {
        final arr = FormArray<AbstractControl<Object?>>([]);
        arr.disable();
        expect(arr.status, FormControlStatus.disabled);

        arr.enable();
        expect(arr.status, FormControlStatus.valid);
      });

      test('should not run validators on disabled controls', () {
        var calls = 0;
        ValidationErrors? validator(AbstractControl<Object?> control) {
          calls++;
          return null;
        }

        final arr = FormArray([FormControl<Object?>(null)], validator);
        expect(calls, 1);

        arr.disable();
        expect(calls, 1);

        arr.setValue(['value']);
        expect(calls, 1);

        arr.enable();
        expect(calls, 2);
      });

      group('disabled errors', () {
        ValidationErrors? expectedError(AbstractControl<Object?> c) => <String, Object?>{'expected': true};

        test('should clear out array errors when disabled', () {
          final arr = FormArray([FormControl<Object?>(null)], expectedError);
          expect(arr.errors, {'expected': true});

          arr.disable();
          expect(arr.errors, isNull);

          arr.enable();
          expect(arr.errors, {'expected': true});
        });

        test('should re-populate array errors when enabled from a child', () {
          final arr = FormArray([FormControl<Object?>(null)], expectedError);
          arr.disable();
          expect(arr.errors, isNull);

          arr.push(FormControl<Object?>(null));
          expect(arr.errors, {'expected': true});
        });

        test('should clear out async array errors when disabled', () => autoTick(() async {
              final arr = FormArray([FormControl<Object?>(null)], null, asyncValidator('expected'));
              await timeout();
              expect(arr.errors, {'async': true});

              arr.disable();
              expect(arr.errors, isNull);

              arr.enable();
              await timeout();
              expect(arr.errors, {'async': true});
            }));

        test('should re-populate async array errors when enabled from a child', () => autoTick(() async {
              final arr = FormArray([FormControl<Object?>(null)], null, asyncValidator('expected'));
              await timeout();
              expect(arr.errors, {'async': true});

              arr.disable();
              expect(arr.errors, isNull);

              arr.push(FormControl<Object?>(null));
              await timeout();
              expect(arr.errors, {'async': true});
            }));
      });

      group('disabled events', () {
        late List<String> logger;
        late FormControl<String?> c;
        late FormArray<FormControl<String?>> a;
        late FormGroup form;

        setUp(() {
          logger = [];
          c = FormControl<String?>('', Validators.required);
          a = FormArray([c]);
          form = FormGroup({'a': a});
        });

        test('should emit value change events in the right order', () {
          c.valueChanges.listen((_) => logger.add('control'));
          a.valueChanges.listen((_) => logger.add('array'));
          form.valueChanges.listen((_) => logger.add('form'));

          a.disable();
          expect(logger, ['control', 'array', 'form']);
        });

        test('should emit status change events in the right order', () {
          c.statusChanges.listen((_) => logger.add('control'));
          a.statusChanges.listen((_) => logger.add('array'));
          form.statusChanges.listen((_) => logger.add('form'));

          a.disable();
          expect(logger, ['control', 'array', 'form']);
        });

        test('should not emit value change events when called with `emitEvent: false`', () {
          c.valueChanges.listen((_) => logger.add('control'));
          a.valueChanges.listen((_) => logger.add('array'));
          form.valueChanges.listen((_) => logger.add('form'));

          a.disable(emitEvent: false);
          expect(logger, isEmpty);
          a.enable(emitEvent: false);
          expect(logger, isEmpty);
        });

        test('should not emit status change events when called with `emitEvent: false`', () {
          c.statusChanges.listen((_) => logger.add('control'));
          a.statusChanges.listen((_) => logger.add('array'));
          form.statusChanges.listen((_) => logger.add('form'));

          a.disable(emitEvent: false);
          expect(logger, isEmpty);
          a.enable(emitEvent: false);
          expect(logger, isEmpty);
        });
      });

      group('setControl()', () {
        late FormControl<String?> c;
        late FormArray<FormControl<String?>> a;

        setUp(() {
          c = FormControl<String?>('one');
          a = FormArray([c]);
        });

        test('should replace existing control with new control', () {
          final c2 = FormControl<String?>('new!', Validators.minLength(10));
          a.setControl(0, c2);

          expect(a.controls[0], same(c2));
          expect(a.value, ['new!']);
          expect(a.valid, false);
        });

        test('should add control if control did not exist before', () {
          final c2 = FormControl<String?>('new!', Validators.minLength(10));
          a.setControl(1, c2);

          expect(a.controls[1], same(c2));
          expect(a.value, ['one', 'new!']);
          expect(a.valid, false);
        });

        test('should remove control if new control is null', () {
          a.setControl(0, null);
          expect(a.controls, isEmpty);
          expect(a.value, isEmpty);
        });

        test('should only emit value change event once', () {
          final logger = <String>[];
          final c2 = FormControl<String?>('new!');
          a.valueChanges.listen((_) => logger.add('change!'));
          a.setControl(0, c2);
          expect(logger, ['change!']);
        });
      });
    });

    group('out of bounds positive indices', () {
      final c1 = FormControl<int?>(1);
      final c2 = FormControl<int?>(2);
      final c3 = FormControl<int?>(3);
      final c4 = FormControl<int?>(4);
      final c99 = FormControl<int?>(99);

      late FormArray<FormControl<int?>> fa;

      setUp(() {
        fa = FormArray([c1, c2, c3, c4]);
      });

      // This spec checks the behavior is identical to `Array.prototype.at(index)`
      test('should work with at', () {
        // Adapted: `at` returns a non-nullable control in Dart, so an out of
        // range index throws a RangeError where Angular returns `undefined`.
        expect(() => fa.at(4), throwsRangeError);
      });

      // This spec checks the behavior is identical to `Array.prototype.splice(index, 1, ...)`
      test('should work with setControl', () {
        fa.setControl(4, c99);
        expect(fa.value, [1, 2, 3, 4, 99]);
      });

      // This spec checks the behavior is identical to `Array.prototype.splice(index, 1)`
      test('should work with removeAt', () {
        fa.removeAt(4);
        expect(fa.value, [1, 2, 3, 4]);
      });

      // This spec checks the behavior is identical to `Array.prototype.splice(index, 0, ...)`
      test('should work with insert', () {
        fa.insert(4, c99);
        expect(fa.value, [1, 2, 3, 4, 99]);
      });
    });

    group('negative indices', () {
      final c1 = FormControl<int?>(1);
      final c2 = FormControl<int?>(2);
      final c3 = FormControl<int?>(3);
      final c4 = FormControl<int?>(4);
      final c99 = FormControl<int?>(99);

      late FormArray<FormControl<int?>> fa;

      setUp(() {
        fa = FormArray([c1, c2, c3, c4]);
      });

      // This spec checks the behavior is identical to `Array.prototype.at(index)`
      group('should work with at', () {
        test('wrapping from the back between [-length, 0)', () {
          expect(fa.at(-1), same(c4));
          expect(fa.at(-2), same(c3));
          expect(fa.at(-3), same(c2));
          expect(fa.at(-4), same(c1));
        });

        test('becoming undefined when less than -length', () {
          // Adapted: a RangeError instead of `undefined` (see above).
          expect(() => fa.at(-5), throwsRangeError);
          expect(() => fa.at(-10), throwsRangeError);
        });
      });

      // This spec checks the behavior is identical to `Array.prototype.splice(index, 1, ...)`
      group('should work with setControl', () {
        group('wrapping from the back between [-length, 0)', () {
          test('at -1', () {
            fa.setControl(-1, c99);
            expect(fa.value, [1, 2, 3, 99]);
          });
          test('at -2', () {
            fa.setControl(-2, c99);
            expect(fa.value, [1, 2, 99, 4]);
          });
          test('at -3', () {
            fa.setControl(-3, c99);
            expect(fa.value, [1, 99, 3, 4]);
          });
          test('at -4', () {
            fa.setControl(-4, c99);
            expect(fa.value, [99, 2, 3, 4]);
          });
        });

        group('replacing the first item when less than -length', () {
          test('at -5', () {
            fa.setControl(-5, c99);
            expect(fa.value, [99, 2, 3, 4]);
          });
          test('at -10', () {
            fa.setControl(-10, c99);
            expect(fa.value, [99, 2, 3, 4]);
          });
        });
      });

      // This spec checks the behavior is identical to `Array.prototype.splice(index, 1)`
      group('should work with removeAt', () {
        group('wrapping from the back between [-length, 0)', () {
          test('at -1', () {
            fa.removeAt(-1);
            expect(fa.value, [1, 2, 3]);
          });
          test('at -2', () {
            fa.removeAt(-2);
            expect(fa.value, [1, 2, 4]);
          });
          test('at -3', () {
            fa.removeAt(-3);
            expect(fa.value, [1, 3, 4]);
          });
          test('at -4', () {
            fa.removeAt(-4);
            expect(fa.value, [2, 3, 4]);
          });
        });

        group('removing the first item when less than -length', () {
          test('at -5', () {
            fa.removeAt(-5);
            expect(fa.value, [2, 3, 4]);
          });
          test('at -10', () {
            fa.removeAt(-10);
            expect(fa.value, [2, 3, 4]);
          });
        });
      });

      // This spec checks the behavior is identical to `Array.prototype.splice(index, 0, ...)`
      group('should work with insert', () {
        group('wrapping from the back between [-length, 0)', () {
          test('at -1', () {
            fa.insert(-1, c99);
            expect(fa.value, [1, 2, 3, 99, 4]);
          });
          test('at -2', () {
            fa.insert(-2, c99);
            expect(fa.value, [1, 2, 99, 3, 4]);
          });
          test('at -3', () {
            fa.insert(-3, c99);
            expect(fa.value, [1, 99, 2, 3, 4]);
          });
          test('at -4', () {
            fa.insert(-4, c99);
            expect(fa.value, [99, 1, 2, 3, 4]);
          });
        });

        group('prepending when less than -length', () {
          test('at -5', () {
            fa.insert(-5, c99);
            expect(fa.value, [99, 1, 2, 3, 4]);
          });
          test('at -10', () {
            fa.insert(-10, c99);
            expect(fa.value, [99, 1, 2, 3, 4]);
          });
        });

        group('can be extended', () {
          // Compile-time checks in Angular (see StringFormArray /
          // OtherTypedFormArray below).
          test('by a simple strongly-typed array', () {});

          test('by a class that redefines many properties', () {});
        });
      });
    });

    group('FormArray.setValue is untracked', () {
      // Adapted: see the matching group in form_control_test.dart. The host
      // component binds `[formControl]="control.at(0)"`, so the CVA's
      // writeValue is reached through the child control's onChange callback.
      late WritableSignal<int> cvaSignal;
      late FormArray<FormControl<String?>> control;

      setUp(() {
        cvaSignal = signal(0);
        control = FormArray([FormControl<String?>('')]);
        control.at(0).registerOnChange((value, emitModelEvent) {
          // If setValue() is not untracked, the *caller* effect/computed may accidentally track this read.
          cvaSignal();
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

        // Changing the CVA signal should NOT re-run the effect.
        cvaSignal.set(1);
        await timeout();
        expect(runs, 1);

        // Changing the driver signal SHOULD re-run the effect.
        driver.set('B');
        await timeout();
        expect(runs, 2);
        expect(control.value, ['B']);

        ref.destroy();
      }

      test('should NOT track signals read inside CVA.writeValue when setValue is called inside an effect', () async {
        await runScenario((value) => control.setValue([value]));
      });

      test('should NOT track signals read inside CVA.writeValue when patchValue is called inside an effect', () async {
        await runScenario((value) => control.patchValue([value]));
      });

      test('should NOT track signals read inside CVA.writeValue when reset is called inside an effect', () async {
        await runScenario((value) => control.reset(value: [value]));
      });
    });
  });
}

// 'can be extended' (compile-time checks in Angular).
abstract class StringFormArray extends FormArray<FormControl<String>> {
  StringFormArray() : super([]);

  @override
  List<String> get value => super.value.cast<String>();
}

abstract class OtherTypedFormArray<C extends AbstractControl<Object?>> extends FormArray<C> {
  OtherTypedFormArray() : super([]);

  @override
  List<String> get value => super.value.cast<String>();
}
