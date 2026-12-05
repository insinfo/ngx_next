// Port of angular/packages/forms/test/form_group_spec.ts.
//
// Mapping notes (see also form_control_test.dart):
// * Angular's typed `FormGroup<{...}>` is the heterogeneous [FormGroup];
//   `FormRecord<FormControl<T>>` keeps its control type.
// * RxJS `of(x)` (synchronous delivery) is [syncOf]; `pipe(filter, map)` are
//   the Stream `where`/`map` operators.
// * Statuses are [FormControlStatus] values; logs record their string form.
@TestOn('vm')
library;

import 'dart:convert';

import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/common/util/console.dart' show consoleSink;
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:test/test.dart';

import 'util.dart';

ValidationErrors? simpleValidator(AbstractControl<Object?> c) =>
    c.get('one')!.value == 'correct' ? null : <String, Object?>{'broken': true};

Stream<ValidationErrors?> otherObservableValidator(AbstractControl<Object?> c) =>
    syncOf<ValidationErrors?>(<String, Object?>{'other': true});

Matcher throwsErrorMatching(String pattern) =>
    throwsA(predicate((Object? e) => RegExp(pattern).hasMatch(e.toString()), 'an error matching /$pattern/'));

void main() {
  group('FormGroup', () {
    group('value', () {
      test('should be the reduced value of the child controls', () {
        final g = FormGroup({'one': FormControl<String?>('111'), 'two': FormControl<String?>('222')});
        expect(g.value, {'one': '111', 'two': '222'});
      });

      test('should be empty when there are no child controls', () {
        final g = FormGroup({});
        expect(g.value, <String, Object?>{});
      });

      test('should support nested groups', () {
        final g = FormGroup({
          'one': FormControl<String?>('111'),
          'nested': FormGroup({'two': FormControl<String?>('222')}),
        });
        expect(g.value, {
          'one': '111',
          'nested': {'two': '222'},
        });

        (g.get('nested.two')! as FormControl<String?>).setValue('333');

        expect(g.value, {
          'one': '111',
          'nested': {'two': '333'},
        });
      });
    });

    group('getRawValue', () {
      late FormGroup fg;

      test('should work with nested form groups/arrays', () {
        fg = FormGroup({
          'c1': FormControl<String?>('v1'),
          'group': FormGroup({'c2': FormControl<String?>('v2'), 'c3': FormControl<String?>('v3')}),
          'array': FormArray([FormControl<String?>('v4'), FormControl<String?>('v5')]),
        });
        fg.get('group')!.get('c3')!.disable();
        (fg.get('array')! as FormArray).at(1).disable();

        expect(fg.getRawValue(), {
          'c1': 'v1',
          'group': {'c2': 'v2', 'c3': 'v3'},
          'array': ['v4', 'v5'],
        });
      });
    });

    FormGroup createNestedForm() => FormGroup({
          'c1': FormControl<String?>('v1'),
          'group': FormGroup({'c2': FormControl<String?>('v2'), 'c3': FormControl<String?>('v3')}),
          'array': FormArray<AbstractControl<Object?>>([
            FormControl<String?>('v4'),
            FormControl<String?>('v5'),
            FormGroup({'c4': FormControl<String?>('v4')}),
          ]),
        });

    group('markAllAsDirty', () {
      late FormGroup form;
      late List<Object?> logger;

      setUp(() {
        form = createNestedForm();
        logger = [];
      });

      test('should mark all descendants as dirty', () {
        expect(form.dirty, false);

        final control1 = form.get('c1')! as FormControl;

        expect(control1.dirty, false);

        final innerGroup = form.get('group')! as FormGroup;

        expect(innerGroup.dirty, false);

        final innerGroupFirstChildCtrl = innerGroup.get('c2')! as FormControl;

        expect(innerGroupFirstChildCtrl.dirty, false);

        form.markAllAsDirty();

        expect(form.dirty, true);

        expect(control1.dirty, true);

        expect(innerGroup.dirty, true);

        expect(innerGroupFirstChildCtrl.dirty, true);

        final innerGroupSecondChildCtrl = innerGroup.get('c3')! as FormControl;

        expect(innerGroupSecondChildCtrl.dirty, true);

        final array = form.get('array')! as FormArray;

        expect(array.dirty, true);

        final arrayFirstChildCtrl = array.at(0) as FormControl;

        expect(arrayFirstChildCtrl.dirty, true);

        final arraySecondChildCtrl = array.at(1) as FormControl;

        expect(arraySecondChildCtrl.dirty, true);

        final arrayFirstChildGroup = array.at(2) as FormGroup;

        expect(arrayFirstChildGroup.dirty, true);

        final arrayFirstChildGroupFirstChildCtrl = arrayFirstChildGroup.get('c4')! as FormControl;

        expect(arrayFirstChildGroupFirstChildCtrl.dirty, true);
      });

      test('should not emit events when `FormGroup.markAllAsDirty` is called with `emitEvent: false`', () {
        form.valueChanges.listen((_) => logger.add('form'));
        form.markAllAsDirty(emitEvent: false);
        expect(logger, isEmpty);
      });
    });

    group('markAllAsTouched', () {
      late FormGroup form;
      late List<Object?> logger;

      setUp(() {
        form = createNestedForm();
        logger = [];
      });

      test('should mark all descendants as touched', () {
        expect(form.touched, false);

        final control1 = form.get('c1')! as FormControl;

        expect(control1.touched, false);

        final innerGroup = form.get('group')! as FormGroup;

        expect(innerGroup.touched, false);

        final innerGroupFirstChildCtrl = innerGroup.get('c2')! as FormControl;

        expect(innerGroupFirstChildCtrl.touched, false);

        form.markAllAsTouched();

        expect(form.touched, true);

        expect(control1.touched, true);

        expect(innerGroup.touched, true);

        expect(innerGroupFirstChildCtrl.touched, true);

        final innerGroupSecondChildCtrl = innerGroup.get('c3')! as FormControl;

        expect(innerGroupSecondChildCtrl.touched, true);

        final array = form.get('array')! as FormArray;

        expect(array.touched, true);

        final arrayFirstChildCtrl = array.at(0) as FormControl;

        expect(arrayFirstChildCtrl.touched, true);

        final arraySecondChildCtrl = array.at(1) as FormControl;

        expect(arraySecondChildCtrl.touched, true);

        final arrayFirstChildGroup = array.at(2) as FormGroup;

        expect(arrayFirstChildGroup.touched, true);

        final arrayFirstChildGroupFirstChildCtrl = arrayFirstChildGroup.get('c4')! as FormControl;

        expect(arrayFirstChildGroupFirstChildCtrl.touched, true);
      });

      test('should not emit events when `FormGroup.markAllAsTouched` is called with `emitEvent: false`', () {
        form.valueChanges.listen((_) => logger.add('form'));
        form.markAllAsTouched(emitEvent: false);
        expect(logger, isEmpty);
      });
    });

    group('adding and removing controls', () {
      late List<Object?> logger;

      setUp(() {
        logger = [];
      });

      test('should update value and validity when control is added', () {
        final g = FormGroup({'one': FormControl<String?>('1')});
        expect(g.value, {'one': '1'});
        expect(g.valid, true);

        g.addControl('two', FormControl<String?>('2', Validators.minLength(10)));

        expect(g.value, {'one': '1', 'two': '2'});
        expect(g.valid, false);
      });

      test('should update value and validity when control is removed', () {
        final g = FormGroup({
          'one': FormControl<String?>('1'),
          'two': FormControl<String?>('2', Validators.minLength(10)),
        });
        expect(g.value, {'one': '1', 'two': '2'});
        expect(g.valid, false);

        g.removeControl('two');

        expect(g.value, {'one': '1'});
        expect(g.valid, true);
      });

      test('should not emit events when `FormGroup.addControl` is called with `emitEvent: false`', () {
        final g = FormGroup({'one': FormControl<String?>('1')});
        expect(g.value, {'one': '1'});

        g.valueChanges.listen((_) => logger.add('value change'));
        g.statusChanges.listen((_) => logger.add('status change'));

        g.addControl('two', FormControl<String?>('2'), emitEvent: false);

        expect(g.value, {'one': '1', 'two': '2'});
        expect(logger, isEmpty);
      });

      test('should not emit events when `FormGroup.removeControl` is called with `emitEvent: false`', () {
        final g = FormGroup({
          'one': FormControl<String?>('1'),
          'two': FormControl<String?>('2', Validators.minLength(10)),
        });
        expect(g.value, {'one': '1', 'two': '2'});
        expect(g.valid, false);

        g.valueChanges.listen((_) => logger.add('value change'));
        g.statusChanges.listen((_) => logger.add('status change'));

        g.removeControl('two', emitEvent: false);

        expect(g.value, {'one': '1'});
        expect(g.valid, true);
        expect(logger, isEmpty);
      });

      test('should not emit status change events when `FormGroup.addControl` is called with `emitEvent: false`', () {
        ValidationErrors? validatorFn(AbstractControl<Object?> value) =>
            (value as FormGroup).controls['invalidCtrl'] != null ? <String, Object?>{'invalidCtrl': true} : null;
        Stream<ValidationErrors?> asyncValidatorFn(AbstractControl<Object?> value) =>
            syncOf<ValidationErrors?>(validatorFn(value));
        final g = FormGroup({}, validatorFn, asyncValidatorFn);
        expect(g.valid, true);

        g.statusChanges.listen((_) => logger.add('status change'));

        g.addControl('invalidCtrl', FormControl<String?>(''), emitEvent: false);

        expect(g.value, {'invalidCtrl': ''});
        expect(g.valid, false);
        expect(logger, isEmpty);
      });
    });

    group('dirty', () {
      late FormControl<String?> c;
      late FormGroup g;

      setUp(() {
        c = FormControl<String?>('value');
        g = FormGroup({'one': c});
      });

      test('should be false after creating a control', () {
        expect(g.dirty, false);
      });

      test('should be true after changing the value of the control', () {
        c.markAsDirty();

        expect(g.dirty, true);
      });
    });

    group('touched', () {
      late FormControl<String?> c;
      late FormGroup g;

      setUp(() {
        c = FormControl<String?>('value');
        g = FormGroup({'one': c});
      });

      test('should be false after creating a control', () {
        expect(g.touched, false);
      });

      test('should be true after control is marked as touched', () {
        c.markAsTouched();

        expect(g.touched, true);
      });
    });

    group('setValue', () {
      late FormControl<String?> c;
      late FormControl<String?> c2;
      late FormGroup g;

      setUp(() {
        c = FormControl<String?>('');
        c2 = FormControl<String?>('');
        g = FormGroup({'one': c, 'two': c2});
      });

      test('should set its own value', () {
        g.setValue({'one': 'one', 'two': 'two'});
        expect(g.value, {'one': 'one', 'two': 'two'});
      });

      test('should set child values', () {
        g.setValue({'one': 'one', 'two': 'two'});
        expect(c.value, 'one');
        expect(c2.value, 'two');
      });

      test('should set child control values if disabled', () {
        c2.disable();
        g.setValue({'one': 'one', 'two': 'two'});
        expect(c2.value, 'two');
        expect(g.value, {'one': 'one'});
        expect(g.getRawValue(), {'one': 'one', 'two': 'two'});
      });

      test('should set group value if group is disabled', () {
        g.disable();
        g.setValue({'one': 'one', 'two': 'two'});
        expect(c.value, 'one');
        expect(c2.value, 'two');

        expect(g.value, {'one': 'one', 'two': 'two'});
      });

      test('should set parent values', () {
        final form = FormGroup({'parent': g});
        g.setValue({'one': 'one', 'two': 'two'});
        expect(form.value, {
          'parent': {'one': 'one', 'two': 'two'},
        });
      });

      test('should not update the parent when explicitly specified', () {
        final form = FormGroup({'parent': g});
        g.setValue({'one': 'one', 'two': 'two'}, onlySelf: true);

        expect(form.value, {
          'parent': {'one': '', 'two': ''},
        });
      });

      test('should throw if fields are missing from supplied value (subset)', () {
        expect(
          () => g.setValue({'one': 'one'}),
          throwsErrorMatching("NG01002: Must supply a value for form control with name: 'two'"),
        );
      });

      test('should throw if a value is provided for a missing control (superset)', () {
        expect(
          () => g.setValue({'one': 'one', 'two': 'two', 'three': 'three'}),
          throwsErrorMatching("NG01001: Cannot find form control with name: 'three'"),
        );
      });

      test('should throw if a value is not provided for a disabled control', () {
        c2.disable();
        expect(
          () => g.setValue({'one': 'one'}),
          throwsErrorMatching("NG01002: Must supply a value for form control with name: 'two'"),
        );
      });

      test('should throw if no controls are set yet', () {
        final empty = FormGroup({});
        expect(
          () => empty.setValue({'one': 'one'}),
          throwsErrorMatching('no form controls registered with this group'),
        );
      });

      group('setValue() events', () {
        late FormGroup form;
        late List<Object?> logger;

        setUp(() {
          form = FormGroup({'parent': g});
          logger = [];
        });

        test('should emit one valueChange event per control', () {
          form.valueChanges.listen((_) => logger.add('form'));
          g.valueChanges.listen((_) => logger.add('group'));
          c.valueChanges.listen((_) => logger.add('control1'));
          c2.valueChanges.listen((_) => logger.add('control2'));

          g.setValue({'one': 'one', 'two': 'two'});
          expect(logger, ['control1', 'control2', 'group', 'form']);
        });

        test('should not emit events when `FormGroup.setValue` is called with `emitEvent: false`', () {
          form.valueChanges.listen((_) => logger.add('form'));
          g.valueChanges.listen((_) => logger.add('group'));
          c.valueChanges.listen((_) => logger.add('control'));

          g.setValue({'one': 'one', 'two': 'two'}, emitEvent: false);
          expect(logger, isEmpty);
        });

        test('should emit one statusChange event per control', () {
          form.statusChanges.listen((_) => logger.add('form'));
          g.statusChanges.listen((_) => logger.add('group'));
          c.statusChanges.listen((_) => logger.add('control1'));
          c2.statusChanges.listen((_) => logger.add('control2'));

          g.setValue({'one': 'one', 'two': 'two'});
          expect(logger, ['control1', 'control2', 'group', 'form']);
        });

        test('should not emit events on the parent when called with `emitEvent: false`', () {
          form.valueChanges.listen((_) => logger.add('form value change'));
          g.valueChanges.listen((_) => logger.add('group value change'));
          form.statusChanges.listen((_) => logger.add('form status change'));
          g.statusChanges.listen((_) => logger.add('group status change'));

          g.addControl('three', FormControl<int?>(5), emitEvent: false);
          expect(logger, isEmpty);
        });
      });
    });

    group('patchValue', () {
      late FormControl<String?> c;
      late FormControl<String?> c2;
      late FormGroup g;
      late FormGroup g2;

      setUp(() {
        c = FormControl<String?>('');
        c2 = FormControl<String?>('');
        g = FormGroup({'one': c, 'two': c2});
        g2 = FormGroup({
          'array': FormArray([FormControl<int?>(1), FormControl<int?>(2)]),
          'group': FormGroup({'one': FormControl<int?>(3)}),
        });
      });

      test('should set its own value', () {
        g.patchValue({'one': 'one', 'two': 'two'});
        expect(g.value, {'one': 'one', 'two': 'two'});
      });

      test('should set child values', () {
        g.patchValue({'one': 'one', 'two': 'two'});
        expect(c.value, 'one');
        expect(c2.value, 'two');
      });

      test('should patch disabled control values', () {
        c2.disable();
        g.patchValue({'one': 'one', 'two': 'two'});
        expect(c2.value, 'two');
        expect(g.value, {'one': 'one'});
        expect(g.getRawValue(), {'one': 'one', 'two': 'two'});
      });

      test('should patch disabled control groups', () {
        g.disable();
        g.patchValue({'one': 'one', 'two': 'two'});
        expect(c.value, 'one');
        expect(c2.value, 'two');
        expect(g.value, {'one': 'one', 'two': 'two'});
      });

      test('should set parent values', () {
        final form = FormGroup({'parent': g});
        g.patchValue({'one': 'one', 'two': 'two'});
        expect(form.value, {
          'parent': {'one': 'one', 'two': 'two'},
        });
      });

      test('should not update the parent when explicitly specified', () {
        final form = FormGroup({'parent': g});
        g.patchValue({'one': 'one', 'two': 'two'}, onlySelf: true);

        expect(form.value, {
          'parent': {'one': '', 'two': ''},
        });
      });

      test('should ignore fields that are missing from supplied value (subset)', () {
        g.patchValue({'one': 'one'});
        expect(g.value, {'one': 'one', 'two': ''});
      });

      test('should not ignore fields that are null', () {
        g.patchValue({'one': null});
        expect(g.value, {'one': null, 'two': ''});
      });

      test('should ignore any value provided for a missing control (superset)', () {
        g.patchValue({'three': 'three'});
        expect(g.value, {'one': '', 'two': ''});
      });

      test('should ignore a control if `null` or `undefined` are used as values', () {
        // Dart has no `undefined`: both Angular cases map to null.
        const initialState = {
          'array': [1, 2],
          'group': {'one': 3},
        };

        g2.patchValue({'array': null});
        expect(g2.value, initialState);

        g2.patchValue({'array': null});
        expect(g2.value, initialState);

        g2.patchValue({'group': null});
        expect(g2.value, initialState);

        g2.patchValue({'group': null});
        expect(g2.value, initialState);
      });

      group('patchValue() events', () {
        late FormGroup form;
        late List<Object?> logger;

        setUp(() {
          form = FormGroup({'parent': g});
          logger = [];
        });

        test('should emit one valueChange event per control', () {
          form.valueChanges.listen((_) => logger.add('form'));
          g.valueChanges.listen((_) => logger.add('group'));
          c.valueChanges.listen((_) => logger.add('control1'));
          c2.valueChanges.listen((_) => logger.add('control2'));

          g.patchValue({'one': 'one', 'two': 'two'});
          expect(logger, ['control1', 'control2', 'group', 'form']);
        });

        test('should not emit valueChange events for skipped controls', () {
          form.valueChanges.listen((_) => logger.add('form'));
          g.valueChanges.listen((_) => logger.add('group'));
          c.valueChanges.listen((_) => logger.add('control1'));
          c2.valueChanges.listen((_) => logger.add('control2'));

          g.patchValue({'one': 'one'});
          expect(logger, ['control1', 'group', 'form']);
        });

        test('should not emit valueChange events for skipped controls (represented as `null` or `undefined`)', () {
          void logEvent(Object? _) => logger.add('valueChanges event');

          final arrayControls = (g2.controls['array']! as FormArray).controls;
          final formArrayControl1 = arrayControls[0];
          final formArrayControl2 = arrayControls[1];
          final formGroupControl = (g2.controls['group']! as FormGroup).controls['one']!;

          formArrayControl1.valueChanges.listen(logEvent);
          formArrayControl2.valueChanges.listen(logEvent);
          formGroupControl.valueChanges.listen(logEvent);

          // Dart has no `undefined`: both Angular cases map to null.
          g2.patchValue({'array': null});
          g2.patchValue({'array': null});
          g2.patchValue({'group': null});
          g2.patchValue({'group': null});

          // No events are expected in `valueChanges` since
          // all controls were skipped in `patchValue`.
          expect(logger, isEmpty);
        });

        test('should not emit events when `FormGroup.patchValue` is called with `emitEvent: false`', () {
          form.valueChanges.listen((_) => logger.add('form'));
          g.valueChanges.listen((_) => logger.add('group'));
          c.valueChanges.listen((_) => logger.add('control'));

          g.patchValue({'one': 'one', 'two': 'two'}, emitEvent: false);
          expect(logger, isEmpty);
        });

        test('should emit one statusChange event per control', () {
          form.statusChanges.listen((_) => logger.add('form'));
          g.statusChanges.listen((_) => logger.add('group'));
          c.statusChanges.listen((_) => logger.add('control1'));
          c2.statusChanges.listen((_) => logger.add('control2'));

          g.patchValue({'one': 'one', 'two': 'two'});
          expect(logger, ['control1', 'control2', 'group', 'form']);
        });
      });
    });

    group('reset()', () {
      late FormControl<String?> c;
      late FormControl<String?> c2;
      late FormGroup g;

      setUp(() {
        c = FormControl<String?>('initial value');
        c2 = FormControl<String?>('');
        g = FormGroup({'one': c, 'two': c2});
      });

      test('should set its own value if value passed', () {
        g.setValue({'one': 'new value', 'two': 'new value'});

        g.reset(value: {'one': 'initial value', 'two': ''});
        expect(g.value, {'one': 'initial value', 'two': ''});
      });

      test('should set its own value if boxed value passed', () {
        g.setValue({'one': 'new value', 'two': 'new value'});

        g.reset(value: {'one': const FormControlState('initial value', disabled: false), 'two': ''});
        expect(g.value, {'one': 'initial value', 'two': ''});
      });

      test('should clear its own value if no value passed', () {
        g.setValue({'one': 'new value', 'two': 'new value'});

        g.reset();
        expect(g.value, {'one': null, 'two': null});
      });

      test('should set the value of each of its child controls if value passed', () {
        g.setValue({'one': 'new value', 'two': 'new value'});

        g.reset(value: {'one': 'initial value', 'two': ''});
        expect(c.value, 'initial value');
        expect(c2.value, '');
      });

      test('should clear the value of each of its child controls if no value passed', () {
        g.setValue({'one': 'new value', 'two': 'new value'});

        g.reset();
        expect(c.value, isNull);
        expect(c2.value, isNull);
      });

      test('should set the value of its parent if value passed', () {
        final form = FormGroup({'g': g});
        g.setValue({'one': 'new value', 'two': 'new value'});

        g.reset(value: {'one': 'initial value', 'two': ''});
        expect(form.value, {
          'g': {'one': 'initial value', 'two': ''},
        });
      });

      test('should clear the value of its parent if no value passed', () {
        final form = FormGroup({'g': g});
        g.setValue({'one': 'new value', 'two': 'new value'});

        g.reset();
        expect(form.value, {
          'g': {'one': null, 'two': null},
        });
      });

      test('should not update the parent when explicitly specified', () {
        final form = FormGroup({'g': g});
        g.reset(value: {'one': 'new value', 'two': 'new value'}, onlySelf: true);

        expect(form.value, {
          'g': {'one': 'initial value', 'two': ''},
        });
      });

      test('should mark itself as pristine', () {
        g.markAsDirty();
        expect(g.pristine, false);

        g.reset();
        expect(g.pristine, true);
      });

      test('should mark all child controls as pristine', () {
        c.markAsDirty();
        c2.markAsDirty();
        expect(c.pristine, false);
        expect(c2.pristine, false);

        g.reset();
        expect(c.pristine, true);
        expect(c2.pristine, true);
      });

      test('should mark the parent as pristine if all siblings pristine', () {
        final c3 = FormControl<String?>('');
        final form = FormGroup({'g': g, 'c3': c3});

        g.markAsDirty();
        expect(form.pristine, false);

        g.reset();
        expect(form.pristine, true);
      });

      test('should not mark the parent pristine if any dirty siblings', () {
        final c3 = FormControl<String?>('');
        final form = FormGroup({'g': g, 'c3': c3});

        g.markAsDirty();
        c3.markAsDirty();
        expect(form.pristine, false);

        g.reset();
        expect(form.pristine, false);
      });

      test('should mark itself as untouched', () {
        g.markAsTouched();
        expect(g.untouched, false);

        g.reset();
        expect(g.untouched, true);
      });

      test('should mark all child controls as untouched', () {
        c.markAsTouched();
        c2.markAsTouched();
        expect(c.untouched, false);
        expect(c2.untouched, false);

        g.reset();
        expect(c.untouched, true);
        expect(c2.untouched, true);
      });

      test('should mark the parent untouched if all siblings untouched', () {
        final c3 = FormControl<String?>('');
        final form = FormGroup({'g': g, 'c3': c3});

        g.markAsTouched();
        expect(form.untouched, false);

        g.reset();
        expect(form.untouched, true);
      });

      test('should not mark the parent untouched if any touched siblings', () {
        final c3 = FormControl<String?>('');
        final form = FormGroup({'g': g, 'c3': c3});

        g.markAsTouched();
        c3.markAsTouched();
        expect(form.untouched, false);

        g.reset();
        expect(form.untouched, false);
      });

      test('should retain previous disabled state', () {
        g.disable();
        g.reset();

        expect(g.disabled, true);
      });

      test('should set child disabled state if boxed value passed', () {
        g.disable();
        g.reset(value: {'one': const FormControlState('', disabled: false), 'two': ''});

        expect(c.disabled, false);
        expect(g.disabled, false);
      });

      test('should be able to reset a nested control with null', () {
        final g = FormGroup({
          'id': FormControl<int?>(2),
          'nested': FormGroup({
            'id': FormControl<int?>(3),
          }),
        });

        g.reset(value: {'id': 1, 'nested': null});
        expect(g.get('nested')?.value, {'id': null});
        expect(g.get('nested.id')?.value, isNull);
      });

      group('reset() events', () {
        late FormGroup form;
        late FormControl<String?> c3;
        late List<Object?> logger;

        setUp(() {
          c3 = FormControl<String?>('');
          form = FormGroup({'g': g, 'c3': c3});
          logger = [];
        });

        test('should emit one valueChange event per reset control', () {
          form.valueChanges.listen((_) => logger.add('form'));
          g.valueChanges.listen((_) => logger.add('group'));
          c.valueChanges.listen((_) => logger.add('control1'));
          c2.valueChanges.listen((_) => logger.add('control2'));
          c3.valueChanges.listen((_) => logger.add('control3'));

          g.reset();
          expect(logger, ['control1', 'control2', 'group', 'form']);
        });

        test('should not emit events when `FormGroup.reset` is called with `emitEvent: false`', () {
          form.valueChanges.listen((_) => logger.add('form'));
          g.valueChanges.listen((_) => logger.add('group'));
          c.valueChanges.listen((_) => logger.add('control'));

          g.reset(value: <String, Object?>{}, emitEvent: false);
          expect(logger, isEmpty);
        });

        test('should emit one statusChange event per reset control', () {
          form.statusChanges.listen((_) => logger.add('form'));
          g.statusChanges.listen((_) => logger.add('group'));
          c.statusChanges.listen((_) => logger.add('control1'));
          c2.statusChanges.listen((_) => logger.add('control2'));
          c3.statusChanges.listen((_) => logger.add('control3'));

          g.reset();
          expect(logger, ['control1', 'control2', 'group', 'form']);
        });

        test('should emit one statusChange event per reset control (with value)', () {
          form.statusChanges.listen((_) => logger.add('form'));
          g.statusChanges.listen((_) => logger.add('group'));
          c.statusChanges.listen((_) => logger.add('control1'));
          c2.statusChanges.listen((_) => logger.add('control2'));
          c3.statusChanges.listen((_) => logger.add('control3'));

          g.reset(value: {'one': const FormControlState('', disabled: true)});
          expect(logger, ['control1', 'control2', 'group', 'form']);
        });

        test(
            'should mark as pristine and not dirty before emitting valueChange and statusChange events when resetting',
            () {
          void pristineAndNotDirty(Object? _) {
            expect(form.pristine, true);
            expect(form.dirty, false);
          }

          c3.markAsDirty();
          expect(form.pristine, false);
          expect(form.dirty, true);

          form.valueChanges.listen(pristineAndNotDirty);
          form.statusChanges.listen(pristineAndNotDirty);

          form.reset();
        });

        test('should reset default value when resetting', () {
          final c = FormControl<String>('default', const FormControlOptions(nonNullable: true));
          final g = FormGroup({'one': c});

          expect(g.value, {'one': 'default'});

          g.reset();
          expect(g.value, {'one': 'default'});
          expect(c.defaultValue, 'default');

          g.reset(value: {'one': 'newDefault'}, overwriteDefaultValue: true);
          expect(c.value, 'newDefault');
          expect(c.defaultValue, 'newDefault');
        });
      });
    });

    group('contains', () {
      late FormGroup group;

      setUp(() {
        group = FormGroup({
          'required': FormControl<String?>('requiredValue'),
          'optional': FormControl<String?>.state(const FormControlState('disabled value', disabled: true)),
        });
      });

      test('should return false when the component is disabled', () {
        expect(group.contains('optional'), false);
      });

      test('should return false when there is no component with the given name', () {
        expect(group.contains('something else'), false);
      });

      test('should return true when the component is enabled', () {
        expect(group.contains('required'), true);

        group.enable();

        expect(group.contains('optional'), true);
      });

      test('should support controls with dots in their name', () {
        expect(group.contains('some.name'), false);
        group.addControl('some.name', FormControl<Object?>(null));

        expect(group.contains('some.name'), true);
      });
    });

    group('retrieve', () {
      late FormGroup group;

      setUp(() {
        group = FormGroup({
          'required': FormControl<String?>('requiredValue'),
        });
      });

      test('should not get inherited properties', () {
        expect(group.get('constructor'), isNull);
      });
    });

    group('prototype-shadowed control names', () {
      test('should register a control named toString', () {
        final group = FormGroup({});

        group.addControl('toString', FormControl<String?>('', Validators.required));

        expect(group.contains('toString'), true);
        expect(group.get('toString'), same(group.controls['toString']));
        expect(group.valid, false);
      });

      test('should support contains and get for hasOwnProperty controls', () {
        final group = FormGroup({'hasOwnProperty': FormControl<String?>('value')});

        expect(group.contains('hasOwnProperty'), true);
        expect(group.get('hasOwnProperty'), same(group.controls['hasOwnProperty']));
      });

      test('should support setControl and removeControl for toString', () {
        final group = FormGroup({});

        group.setControl('toString', FormControl<String?>('value'));
        expect((group.get('toString')! as FormControl).value, 'value');

        group.removeControl('toString');
        expect(group.get('toString'), isNull);
      });

      test('should support hasOwnProperty controls in FormRecord', () {
        final record = FormRecord<FormControl<String?>>({});

        record.addControl('hasOwnProperty', FormControl<String?>('value'));

        expect(record.contains('hasOwnProperty'), true);
        expect(record.get('hasOwnProperty')?.value, 'value');
      });

      test('should not crash when patching a shadowed control name', () {
        final group = FormGroup({});
        expect(() => group.patchValue({'toString': 'value'}), returnsNormally);
        expect(group.get('toString'), isNull);
      });

      test('should throw no-controls error when setting value on an empty group with a shadowed key', () {
        final group = FormGroup({});
        expect(
          () => group.setValue({'toString': 'value'}),
          throwsErrorMatching('no form controls registered with this group'),
        );
      });

      test('should throw missing-control error (not crash) for shadowed key in setValue', () {
        final group = FormGroup({'one': FormControl<String?>('')});

        expect(
          () => group.setValue({'one': 'v', 'toString': 'value'}),
          throwsErrorMatching("NG01001: Cannot find form control with name: 'toString'"),
        );
      });
    });

    group('statusChanges', () {
      late FormControl<String?> control;
      late FormGroup group;

      setUp(() {
        control = FormControl<String?>('', null, asyncValidatorReturningObservable);
        group = FormGroup({'one': control});
      });

      test('should fire statusChanges events for async validators added via options object', () => autoTick(() async {
            // The behavior can be tested for each of the model types.
            final statuses = <String>[];

            // Create a form control with an async validator added via options object.
            final asc = FormGroup(
              {},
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

      test('should fire a statusChange if child has async validation change', () => autoTick(() async {
            final loggedValues = <String>[];
            group.statusChanges.listen((status) => loggedValues.add('$status'));

            control.setValue('');
            await timeout();
            expect(loggedValues, ['PENDING', 'INVALID']);
          }));
    });

    group('getError', () {
      test('should return the error when it is present', () {
        final c = FormControl<String?>('', Validators.required);
        final g = FormGroup({'one': c});
        expect(c.getError('required'), true);
        expect(g.getError('required', ['one']), true);
      });

      test('should return null otherwise', () {
        final c = FormControl<String?>('not empty', Validators.required);
        final g = FormGroup({'one': c});
        expect(c.getError('invalid'), isNull);
        expect(g.getError('required', ['one']), isNull);
        expect(g.getError('required', ['invalid']), isNull);
      });

      test('should be able to traverse group with single string', () {
        final c = FormControl<String?>('', Validators.required);
        final g = FormGroup({'one': c});
        expect(c.getError('required'), true);
        expect(g.getError('required', 'one'), true);
      });

      test('should be able to traverse group with string delimited by dots', () {
        final c = FormControl<String?>('', Validators.required);
        final g2 = FormGroup({'two': c});
        final g1 = FormGroup({'one': g2});
        expect(c.getError('required'), true);
        expect(g1.getError('required', 'one.two'), true);
      });

      test('should traverse group with form array using string and numbers', () {
        final c = FormControl<String?>('', Validators.required);
        final g2 = FormGroup({'two': c});
        final a = FormArray([g2]);
        final g1 = FormGroup({'one': a});
        expect(c.getError('required'), true);
        expect(g1.getError('required', ['one', 0, 'two']), true);
      });
    });

    group('hasError', () {
      test('should return true when it is present', () {
        final c = FormControl<String?>('', Validators.required);
        final g = FormGroup({'one': c});
        expect(c.hasError('required'), true);
        expect(g.hasError('required', ['one']), true);
      });

      test('should return false otherwise', () {
        final c = FormControl<String?>('not empty', Validators.required);
        final g = FormGroup({'one': c});
        expect(c.hasError('invalid'), false);
        expect(g.hasError('required', ['one']), false);
        expect(g.hasError('required', ['invalid']), false);
      });

      test('should be able to traverse group with single string', () {
        final c = FormControl<String?>('', Validators.required);
        final g = FormGroup({'one': c});
        expect(c.hasError('required'), true);
        expect(g.hasError('required', 'one'), true);
      });

      test('should be able to traverse group with string delimited by dots', () {
        final c = FormControl<String?>('', Validators.required);
        final g2 = FormGroup({'two': c});
        final g1 = FormGroup({'one': g2});
        expect(c.hasError('required'), true);
        expect(g1.hasError('required', 'one.two'), true);
      });
      test('should traverse group with form array using string and numbers', () {
        final c = FormControl<String?>('', Validators.required);
        final g2 = FormGroup({'two': c});
        final a = FormArray([g2]);
        final g1 = FormGroup({'one': a});
        expect(c.getError('required'), true);
        expect(g1.getError('required', ['one', 0, 'two']), true);
      });
    });

    group('validator', () {
      ValidationErrors? containsValidator(AbstractControl<Object?> c) {
        final value = c.get('one')!.value;
        return value != null && value != '' && (value as String).contains('c')
            ? null
            : <String, Object?>{'missing': true};
      }

      test('should run a single validator when the value changes', () {
        final c = FormControl<String?>(null);
        final g = FormGroup({'one': c}, simpleValidator);

        c.setValue('correct');

        expect(g.valid, true);
        expect(g.errors, isNull);

        c.setValue('incorrect');

        expect(g.valid, false);
        expect(g.errors, {'broken': true});
      });

      test('should support multiple validators from array', () {
        final g = FormGroup({'one': FormControl<String?>(null)}, [simpleValidator, containsValidator]);
        expect(g.valid, false);
        expect(g.errors, {'missing': true, 'broken': true});

        g.setValue({'one': 'c'});
        expect(g.valid, false);
        expect(g.errors, {'broken': true});

        g.setValue({'one': 'correct'});
        expect(g.valid, true);
      });

      test('should set single validator from options obj', () {
        final g = FormGroup({'one': FormControl<String?>(null)}, const AbstractControlOptions(validators: simpleValidator));
        expect(g.valid, false);
        expect(g.errors, {'broken': true});

        g.setValue({'one': 'correct'});
        expect(g.valid, true);
      });

      test('should set multiple validators from options obj', () {
        final g = FormGroup(
          {'one': FormControl<String?>(null)},
          AbstractControlOptions(validators: [simpleValidator, containsValidator]),
        );
        expect(g.valid, false);
        expect(g.errors, {'missing': true, 'broken': true});

        g.setValue({'one': 'c'});
        expect(g.valid, false);
        expect(g.errors, {'broken': true});

        g.setValue({'one': 'correct'});
        expect(g.valid, true);
      });
    });

    group('asyncValidator', () {
      test('should run the async validator', () => autoTick(() async {
            final c = FormControl<String?>('value');
            final g = FormGroup({'one': c}, null, asyncValidator('expected'));

            expect(g.pending, true);

            await timeout(1);

            expect(g.errors, {'async': true});
            expect(g.pending, false);
          }));

      test('should set multiple async validators from array', () => autoTick(() async {
            final g = FormGroup({'one': FormControl<String?>('value')}, null, [
              asyncValidator('expected'),
              otherObservableValidator,
            ]);
            expect(g.pending, true);

            await timeout();
            expect(g.errors, {'async': true, 'other': true});
            expect(g.pending, false);
          }));

      test('should set single async validator from options obj', () => autoTick(() async {
            final g = FormGroup(
              {'one': FormControl<String?>('value')},
              AbstractControlOptions(asyncValidators: asyncValidator('expected')),
            );
            expect(g.pending, true);

            await timeout();
            expect(g.errors, {'async': true});
            expect(g.pending, false);
          }));

      test('should set multiple async validators from options obj', () => autoTick(() async {
            final g = FormGroup(
              {'one': FormControl<String?>('value')},
              AbstractControlOptions(asyncValidators: [asyncValidator('expected'), otherObservableValidator]),
            );
            expect(g.pending, true);

            await timeout();
            expect(g.errors, {'async': true, 'other': true});
            expect(g.pending, false);
          }));

      test("should set the parent group's status to pending", () => autoTick(() async {
            final c = FormControl<String?>('value', null, asyncValidator('expected'));
            final g = FormGroup({'one': c});

            expect(g.pending, true);

            await timeout(1);

            expect(g.pending, false);
          }));

      test("should run the parent group's async validator when children are pending", () => autoTick(() async {
            final c = FormControl<String?>('value', null, asyncValidator('expected'));
            final g = FormGroup({'one': c}, null, asyncValidator('expected'));

            await timeout(1);

            expect(g.errors, {'async': true});
            expect(g.get('one')!.errors, {'async': true});
          }));

      Map<String, Object?> state(Object? errors, bool pending, String status) =>
          {'errors': errors, 'pending': pending, 'status': status};
      final pendingState = state(null, true, 'PENDING');
      final validState = state(null, false, 'VALID');
      final asyncInvalidState = state({'async': true}, false, 'INVALID');

      test(
          'should handle successful async FormGroup resolving synchronously before a successful async child validator',
          () => autoTick(() async {
                final c = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 1, shouldFail: false));
                final g = FormGroup({'one': c}, null, simpleAsyncValidator(timeout: 0, shouldFail: false));

                // Initially, the form control validation is pending, and the form group own validation has
                // synchronously resolved. Still, the form is in pending state due to its child
                expect(currentStateOf([g, g.get('one')!]), [
                  pendingState, // Group
                  pendingState, // Control
                ]);

                await timeout(1);

                // After 1ms, the form control validation has resolved
                expect(currentStateOf([g, g.get('one')!]), [
                  validState, // Group
                  validState, // Control
                ]);
              }));

      test(
          'should handle successful async FormGroup resolving after a synchronously and successfully resolving child validator',
          () => autoTick(() async {
                final c = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 0, shouldFail: false));
                final g = FormGroup({'one': c}, null, simpleAsyncValidator(timeout: 1, shouldFail: false));

                // Initially, form control validator has synchronously resolved. However, g has its own
                // pending validation
                expect(currentStateOf([g, g.get('one')!]), [
                  pendingState, // Group
                  validState, // Control
                ]);

                await timeout(1);

                // After 1ms, the form group validation has resolved
                expect(currentStateOf([g, g.get('one')!]), [
                  validState, // Group
                  validState, // Control
                ]);
              }));

      test('should handle successful async FormGroup and child control validators resolving synchronously', () {
        final c = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 0, shouldFail: false));
        final g = FormGroup({'one': c}, null, simpleAsyncValidator(timeout: 0, shouldFail: false));

        // Both form control and form group successful async validators have resolved synchronously
        expect(currentStateOf([g, g.get('one')!]), [
          validState, // Group
          validState, // Control
        ]);
      });

      test('should handle failing async FormGroup and failing child control validators resolving synchronously', () {
        final c = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 0, shouldFail: true));
        final g = FormGroup({'one': c}, null, simpleAsyncValidator(timeout: 0, shouldFail: true));

        // FormControl async validator has executed and failed synchronously with the default error
        // `{async: true}`. Next, the form group status is calculated. Since one of its children is
        // failing, the form group itself is marked `INVALID`. And its asynchronous validation is
        // not even triggered. Therefore, we end up with form group that is `INVALID` but whose
        // errors are null (child errors do not propagate and own async validation not event
        // triggered).
        expect(currentStateOf([g, g.get('one')!]), [
          state(null, false, 'INVALID'), // Group
          asyncInvalidState, // Control
        ]);
      });

      test('should handle failing async FormGroup and successful child control validators resolving synchronously', () {
        final c = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 0, shouldFail: false));
        final g = FormGroup({'one': c}, null, simpleAsyncValidator(timeout: 0, shouldFail: true));

        expect(currentStateOf([g, g.get('one')!]), [
          asyncInvalidState, // Group
          validState, // Control
        ]);
      });

      test('should handle failing async FormArray and successful children validators resolving synchronously', () {
        final c = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 0, shouldFail: false));
        final g = FormGroup({'one': c}, null, simpleAsyncValidator(timeout: 0, shouldFail: false));

        final c2 = FormControl<String?>('fcVal', null, simpleAsyncValidator(timeout: 0, shouldFail: false));

        final a = FormArray<AbstractControl<Object?>>(
          [g, c2],
          null,
          simpleAsyncValidator(timeout: 0, shouldFail: true),
        );

        expect(currentStateOf([a, a.at(0), a.at(1)]), [
          asyncInvalidState, // Array
          validState, // Group p
          validState, // Control c2
        ]);
      });

      test('should handle failing FormGroup validator resolving after successful child validator', () => autoTick(() async {
            final c = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 1, shouldFail: false));
            final g = FormGroup({'one': c}, null, simpleAsyncValidator(timeout: 2, shouldFail: true));

            // Initially, the form group and nested control are in pending state
            expect(currentStateOf([g, g.get('one')!]), [
              pendingState, // Group
              pendingState, // Control
            ]);

            await timeout(1);

            // After 1ms, only form control validation has resolved
            expect(currentStateOf([g, g.get('one')!]), [
              pendingState, // Group
              validState, // Control
            ]);

            await timeout(1);

            // After 1ms, the form group validation fails
            expect(currentStateOf([g, g.get('one')!]), [
              asyncInvalidState, // Group
              validState, // Control
            ]);
          }));

      test('should handle failing FormArray validator resolving after successful child validator', () => autoTick(() async {
            final c = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 1, shouldFail: false));
            final a = FormArray([c], null, simpleAsyncValidator(timeout: 2, shouldFail: true));

            // Initially, the form array and nested control are in pending state
            expect(currentStateOf([a, a.at(0)]), [
              pendingState, // FormArray
              pendingState, // Control
            ]);

            await timeout(1);

            // After 1ms, only form control validation has resolved
            expect(currentStateOf([a, a.at(0)]), [
              pendingState, // FormArray
              validState, // Control
            ]);

            await timeout(1);

            // After 1ms, the form array validation fails
            expect(currentStateOf([a, a.at(0)]), [
              asyncInvalidState, // FormArray
              validState, // Control
            ]);
          }));

      test('should handle successful FormGroup validator resolving after successful child validator', () => autoTick(() async {
            final c = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 1, shouldFail: false));
            final g = FormGroup({'one': c}, null, simpleAsyncValidator(timeout: 2, shouldFail: false));

            // Initially, the form group and nested control are in pending state
            expect(currentStateOf([g, g.get('one')!]), [
              pendingState, // Group
              pendingState, // Control
            ]);

            await timeout(1);

            // After 1ms, only form control validation has resolved
            expect(currentStateOf([g, g.get('one')!]), [
              pendingState, // Group
              validState, // Control
            ]);

            await timeout(1);
            // After 1ms, the form group validation resolves
            expect(currentStateOf([g, g.get('one')!]), [
              validState, // Group
              validState, // Control
            ]);
          }));

      test('should handle successful FormArray validator resolving after successful child validators', () => autoTick(() async {
            final c1 = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 1, shouldFail: false));
            final g = FormGroup({'one': c1}, null, simpleAsyncValidator(timeout: 2, shouldFail: false));
            final c2 = FormControl<String?>('fcVal', null, simpleAsyncValidator(timeout: 3, shouldFail: false));

            final a = FormArray<AbstractControl<Object?>>(
              [g, c2],
              null,
              simpleAsyncValidator(timeout: 4, shouldFail: false),
            );

            // Initially, the form array and the tested form group and form control c2 are in pending
            // state
            expect(currentStateOf([a, a.at(0), a.at(1)]), [
              pendingState, // FormArray
              pendingState, // g
              pendingState, // c2
            ]);

            await timeout(2);

            // After 2ms, g validation has resolved
            expect(currentStateOf([a, a.at(0), a.at(1)]), [
              pendingState, // FormArray
              validState, // g
              pendingState, // c2
            ]);

            await timeout(1);

            // After 1ms, c2 validation has resolved
            expect(currentStateOf([a, a.at(0), a.at(1)]), [
              pendingState, // FormArray
              validState, // g
              validState, // c2
            ]);

            await timeout(1);

            // After 1ms, FormArray own validation has resolved
            expect(currentStateOf([a, a.at(0), a.at(1)]), [
              validState, // FormArray
              validState, // g
              validState, // c2
            ]);
          }));

      test('should handle failing FormArray validator resolving after successful child validators', () => autoTick(() async {
            final c1 = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 1, shouldFail: false));
            final g = FormGroup({'one': c1}, null, simpleAsyncValidator(timeout: 2, shouldFail: false));
            final c2 = FormControl<String?>('fcVal', null, simpleAsyncValidator(timeout: 3, shouldFail: false));

            final a = FormArray<AbstractControl<Object?>>(
              [g, c2],
              null,
              simpleAsyncValidator(timeout: 4, shouldFail: true),
            );

            // Initially, the form array and the tested form group and form control c2 are in pending
            // state
            expect(currentStateOf([a, a.at(0), a.at(1)]), [
              pendingState, // FormArray
              pendingState, // g
              pendingState, // c2
            ]);

            await timeout(2);

            // After 2ms, g validation has resolved
            expect(currentStateOf([a, a.at(0), a.at(1)]), [
              pendingState, // FormArray
              validState, // g
              pendingState, // c2
            ]);

            await timeout(1);

            // After 1ms, c2 validation has resolved
            expect(currentStateOf([a, a.at(0), a.at(1)]), [
              pendingState, // FormArray
              validState, // g
              validState, // c2
            ]);

            await timeout(1);

            // After 1ms, FormArray own validation has failed
            expect(currentStateOf([a, a.at(0), a.at(1)]), [
              asyncInvalidState, // FormArray
              validState, // g
              validState, // c2
            ]);
          }));

      test('should handle multiple successful FormGroup validators resolving after successful child validator',
          () => autoTick(() async {
                final c = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 1, shouldFail: false));
                final g = FormGroup({'one': c}, null, [
                  simpleAsyncValidator(timeout: 2, shouldFail: false),
                  simpleAsyncValidator(timeout: 3, shouldFail: false),
                ]);

                // Initially, the form group and nested control are in pending state
                expect(currentStateOf([g, g.get('one')!]), [
                  pendingState, // Group
                  pendingState, // Control
                ]);

                await timeout(1);

                // After 1ms, only form control validation has resolved
                expect(currentStateOf([g, g.get('one')!]), [
                  pendingState, // Group
                  validState, // Control
                ]);

                await timeout(1);

                // After 1ms, one form async validator has resolved but not the second
                expect(currentStateOf([g, g.get('one')!]), [
                  pendingState, // Group
                  validState, // Control
                ]);

                await timeout(1);

                // After 1ms, the form group validation resolves
                expect(currentStateOf([g, g.get('one')!]), [
                  validState, // Group
                  validState, // Control
                ]);
              }));

      test(
          'should handle multiple FormGroup validators (success then failure) resolving after successful child validator',
          () => autoTick(() async {
                final c = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 1, shouldFail: false));
                final g = FormGroup({'one': c}, null, [
                  simpleAsyncValidator(timeout: 2, shouldFail: false),
                  simpleAsyncValidator(timeout: 3, shouldFail: true),
                ]);

                // Initially, the form group and nested control are in pending state
                expect(currentStateOf([g, g.get('one')!]), [
                  pendingState, // Group
                  pendingState, // Control
                ]);

                await timeout(1);
                // After 1ms, only form control validation has resolved
                expect(currentStateOf([g, g.get('one')!]), [
                  pendingState, // Group
                  validState, // Control
                ]);

                await timeout(1);

                // After 1ms, one form async validator has resolved but not the second
                expect(currentStateOf([g, g.get('one')!]), [
                  pendingState, // Group
                  validState, // Control
                ]);
                await timeout(1);

                // After 1ms, the form group validation fails
                expect(currentStateOf([g, g.get('one')!]), [
                  asyncInvalidState, // Group
                  validState, // Control
                ]);
              }));

      test(
          'should handle multiple FormGroup validators (failure then success) resolving after successful child validator',
          () => autoTick(() async {
                final c = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 1, shouldFail: false));
                final g = FormGroup({'one': c}, null, [
                  simpleAsyncValidator(timeout: 2, shouldFail: true),
                  simpleAsyncValidator(timeout: 3, shouldFail: false),
                ]);

                // Initially, the form group and nested control are in pending state
                expect(currentStateOf([g, g.get('one')!]), [
                  pendingState, // Group
                  pendingState, // Control
                ]);
                await timeout(1);

                // After 1ms, only form control validation has resolved
                expect(currentStateOf([g, g.get('one')!]), [
                  pendingState, // Group
                  validState, // Control
                ]);

                await timeout(1);

                // All async validators are composed into one function. So, after 2ms, the FormGroup g is
                // still in pending state without errors
                expect(currentStateOf([g, g.get('one')!]), [
                  pendingState, // Group
                  validState, // Control
                ]);

                await timeout(1);

                // After 1ms, the form group validation fails
                expect(currentStateOf([g, g.get('one')!]), [
                  asyncInvalidState, // Group
                  validState, // Control
                ]);
              }));

      test('should handle async validators in nested form groups / arrays', () => autoTick(() async {
            final c1 = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 1, shouldFail: false));

            final g1 = FormGroup({'one': c1}, null, simpleAsyncValidator(timeout: 2, shouldFail: true));

            final c2 = FormControl<String?>('fcVal', null, simpleAsyncValidator(timeout: 3, shouldFail: false));

            final g2 = FormArray([c2], null, simpleAsyncValidator(timeout: 4, shouldFail: false));

            final g = FormGroup({'g1': g1, 'g2': g2}, null, simpleAsyncValidator(timeout: 5, shouldFail: false));

            // Initially, the form group and nested control are in pending state
            expect(currentStateOf([g, g.get('g1')!, g.get('g2')!]), [
              pendingState, // Group g
              pendingState, // Group g1
              pendingState, // Group g2
            ]);

            await timeout(2);

            // After 2ms, g1 validation fails
            expect(currentStateOf([g, g.get('g1')!, g.get('g2')!]), [
              pendingState, // Group g
              asyncInvalidState, // Group g1
              pendingState, // Group g2
            ]);

            await timeout(2);

            // After 2ms, g2 validation resolves
            expect(currentStateOf([g, g.get('g1')!, g.get('g2')!]), [
              pendingState, // Group g
              asyncInvalidState, // Group g1
              validState, // Group g2
            ]);

            await timeout(1);

            // After 1ms, g validation fails because g1 is invalid, but since errors do not cascade, so
            // we still have null errors for g
            expect(currentStateOf([g, g.get('g1')!, g.get('g2')!]), [
              state(null, false, 'INVALID'), // Group g
              asyncInvalidState, // Group g1
              validState, // Group g2
            ]);
          }));

      test('should handle failing FormGroup validator resolving before successful child validator', () => autoTick(() async {
            final c = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 2, shouldFail: false));
            final g = FormGroup({'one': c}, null, simpleAsyncValidator(timeout: 1, shouldFail: true));

            // Initially, the form group and nested control are in pending state
            expect(currentStateOf([g, g.get('one')!]), [
              pendingState, // Group
              pendingState, // Control
            ]);

            await timeout(1);

            // After 1ms, form group validation fails
            expect(currentStateOf([g, g.get('one')!]), [
              asyncInvalidState, // Group
              pendingState, // Control
            ]);

            await timeout(1);

            // After 1ms, child validation resolves
            expect(currentStateOf([g, g.get('one')!]), [
              asyncInvalidState, // Group
              validState, // Control
            ]);
          }));

      test('should handle failing FormArray validator resolving before successful child validator', () => autoTick(() async {
            final c = FormControl<String?>('fcValue', null, simpleAsyncValidator(timeout: 2, shouldFail: false));
            final a = FormArray([c], null, simpleAsyncValidator(timeout: 1, shouldFail: true));

            // Initially, the form array and nested control are in pending state
            expect(currentStateOf([a, a.at(0)]), [
              pendingState, // FormArray
              pendingState, // Control
            ]);
            await timeout(1);

            // After 1ms, form array validation fails
            expect(currentStateOf([a, a.at(0)]), [
              asyncInvalidState, // FormArray
              pendingState, // Control
            ]);

            await timeout(1);

            // After 1ms, child validation resolves
            expect(currentStateOf([a, a.at(0)]), [
              asyncInvalidState, // FormArray
              validState, // Control
            ]);
          }));
    });

    group('disable() & enable()', () {
      test('should mark the group as disabled', () {
        final g = FormGroup({'one': FormControl<Object?>(null)});
        expect(g.disabled, false);
        expect(g.valid, true);

        g.disable();
        expect(g.disabled, true);
        expect(g.valid, false);

        g.enable();
        expect(g.disabled, false);
        expect(g.valid, true);
      });

      test('should set the group status as disabled', () {
        final g = FormGroup({'one': FormControl<Object?>(null)});
        expect(g.status, FormControlStatus.valid);

        g.disable();
        expect(g.status, FormControlStatus.disabled);

        g.enable();
        expect(g.status, FormControlStatus.valid);
      });

      test('should mark children of the group as disabled', () {
        final c1 = FormControl<Object?>(null);
        final c2 = FormControl<Object?>(null);
        final g = FormGroup({'one': c1, 'two': c2});
        expect(c1.disabled, false);
        expect(c2.disabled, false);

        g.disable();
        expect(c1.disabled, true);
        expect(c2.disabled, true);

        g.enable();
        expect(c1.disabled, false);
        expect(c2.disabled, false);
      });

      test('should ignore disabled controls in validation', () {
        final g = FormGroup({
          'nested': FormGroup({'one': FormControl<Object?>(null, Validators.required)}),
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
          'nested': FormGroup({'one': FormControl<String?>('one')}),
          'two': FormControl<String?>('two'),
        });
        expect(g.value, {
          'nested': {'one': 'one'},
          'two': 'two',
        });

        g.get('nested')!.disable();
        expect(g.value, {'two': 'two'});

        g.get('nested')!.enable();
        expect(g.value, {
          'nested': {'one': 'one'},
          'two': 'two',
        });
      });

      test('should update its value when disabled with disabled children', () {
        final g = FormGroup({
          'nested': FormGroup({'one': FormControl<String?>('one'), 'two': FormControl<String?>('two')}),
        });

        g.get('nested.two')!.disable();
        expect(g.value, {
          'nested': {'one': 'one'},
        });

        g.get('nested')!.disable();
        expect(g.value, {
          'nested': {'one': 'one', 'two': 'two'},
        });

        g.get('nested')!.enable();
        expect(g.value, {
          'nested': {'one': 'one', 'two': 'two'},
        });
      });

      test('should update its value when enabled with disabled children', () {
        final g = FormGroup({
          'nested': FormGroup({'one': FormControl<String?>('one'), 'two': FormControl<String?>('two')}),
        });

        g.get('nested.two')!.disable();
        expect(g.value, {
          'nested': {'one': 'one'},
        });

        g.get('nested')!.enable();
        expect(g.value, {
          'nested': {'one': 'one', 'two': 'two'},
        });
      });

      test('should ignore disabled controls when determining dirtiness', () {
        final g = FormGroup({
          'nested': FormGroup({'one': FormControl<String?>('one')}),
          'two': FormControl<String?>('two'),
        });
        g.get('nested.one')!.markAsDirty();
        expect(g.dirty, true);

        g.get('nested')!.disable();
        expect(g.get('nested')!.dirty, true);
        expect(g.dirty, false);

        g.get('nested')!.enable();
        expect(g.dirty, true);
      });

      test('should ignore disabled controls when determining touched state', () {
        final g = FormGroup({
          'nested': FormGroup({'one': FormControl<String?>('one')}),
          'two': FormControl<String?>('two'),
        });
        g.get('nested.one')!.markAsTouched();
        expect(g.touched, true);

        g.get('nested')!.disable();
        expect(g.get('nested')!.touched, true);
        expect(g.touched, false);

        g.get('nested')!.enable();
        expect(g.touched, true);
      });

      test('should keep empty, disabled groups disabled when updating validity', () {
        final group = FormGroup({});
        expect(group.status, FormControlStatus.valid);

        group.disable();
        expect(group.status, FormControlStatus.disabled);

        group.updateValueAndValidity();
        expect(group.status, FormControlStatus.disabled);

        group.addControl('one', FormControl<String?>.state(const FormControlState('', disabled: true)));
        expect(group.status, FormControlStatus.disabled);

        group.addControl('two', FormControl<Object?>(null));
        expect(group.status, FormControlStatus.valid);
      });

      test('should re-enable empty, disabled groups', () {
        final group = FormGroup({});
        group.disable();
        expect(group.status, FormControlStatus.disabled);

        group.enable();
        expect(group.status, FormControlStatus.valid);
      });

      test('should not run validators on disabled controls', () {
        var calls = 0;
        ValidationErrors? validator(AbstractControl<Object?> control) {
          calls++;
          return null;
        }

        final g = FormGroup({'one': FormControl<Object?>(null)}, validator);
        expect(calls, 1);

        g.disable();
        expect(calls, 1);

        g.setValue({'one': 'value'});
        expect(calls, 1);

        g.enable();
        expect(calls, 2);
      });

      group('disabled errors', () {
        ValidationErrors? expectedError(AbstractControl<Object?> c) => <String, Object?>{'expected': true};

        test('should clear out group errors when disabled', () {
          final g = FormGroup({'one': FormControl<Object?>(null)}, expectedError);
          expect(g.errors, {'expected': true});

          g.disable();
          expect(g.errors, isNull);

          g.enable();
          expect(g.errors, {'expected': true});
        });

        test('should re-populate group errors when enabled from a child', () {
          final g = FormGroup({'one': FormControl<Object?>(null)}, expectedError);
          g.disable();
          expect(g.errors, isNull);

          g.addControl('two', FormControl<Object?>(null));
          expect(g.errors, {'expected': true});
        });

        test('should clear out async group errors when disabled', () => autoTick(() async {
              final g = FormGroup({'one': FormControl<Object?>(null)}, null, asyncValidator('expected'));
              await timeout();
              expect(g.errors, {'async': true});

              g.disable();
              expect(g.errors, isNull);

              g.enable();
              await timeout();
              expect(g.errors, {'async': true});
            }));

        test('should re-populate async group errors when enabled from a child', () => autoTick(() async {
              final g = FormGroup({'one': FormControl<Object?>(null)}, null, asyncValidator('expected'));
              await timeout();
              expect(g.errors, {'async': true});

              g.disable();
              expect(g.errors, isNull);

              g.addControl('two', FormControl<Object?>(null));
              await timeout();
              expect(g.errors, {'async': true});
            }));
      });

      group('disabled events', () {
        late List<String> logger;
        late FormControl<String?> c;
        late FormGroup g;
        late FormGroup form;

        setUp(() {
          logger = [];
          c = FormControl<String?>('', Validators.required);
          g = FormGroup({'one': c});
          form = FormGroup({'g': g});
        });

        test('should emit value change events in the right order', () {
          c.valueChanges.listen((_) => logger.add('control'));
          g.valueChanges.listen((_) => logger.add('group'));
          form.valueChanges.listen((_) => logger.add('form'));

          g.disable();
          expect(logger, ['control', 'group', 'form']);
        });

        test('should emit status change events in the right order', () {
          c.statusChanges.listen((_) => logger.add('control'));
          g.statusChanges.listen((_) => logger.add('group'));
          form.statusChanges.listen((_) => logger.add('form'));

          g.disable();
          expect(logger, ['control', 'group', 'form']);
        });

        test('should not emit value change events when called with `emitEvent: false`', () {
          c.valueChanges.listen((_) => logger.add('control'));
          g.valueChanges.listen((_) => logger.add('group'));
          form.valueChanges.listen((_) => logger.add('form'));

          g.disable(emitEvent: false);
          expect(logger, isEmpty);
          g.enable(emitEvent: false);
          expect(logger, isEmpty);
        });

        test('should not emit status change events when called with `emitEvent: false`', () {
          c.statusChanges.listen((_) => logger.add('control'));
          g.statusChanges.listen((_) => logger.add('group'));
          form.statusChanges.listen((_) => logger.add('form'));

          g.disable(emitEvent: false);
          expect(logger, isEmpty);
          g.enable(emitEvent: false);
          expect(logger, isEmpty);
        });
      });
    });

    group('updateTreeValidity()', () {
      late FormControl<String?> c;
      late FormControl<String?> c2;
      late FormControl<String?> c3;
      late FormGroup nested;
      late FormGroup form;
      late List<String> logger;

      setUp(() {
        c = FormControl<String?>('one');
        c2 = FormControl<String?>('two');
        c3 = FormControl<String?>('three');
        nested = FormGroup({'one': c, 'two': c2});
        form = FormGroup({'nested': nested, 'three': c3});
        logger = [];

        c.statusChanges.listen((_) => logger.add('one'));
        c2.statusChanges.listen((_) => logger.add('two'));
        c3.statusChanges.listen((_) => logger.add('three'));
        nested.statusChanges.listen((_) => logger.add('nested'));
        form.statusChanges.listen((_) => logger.add('form'));
      });

      test('should update tree validity', () {
        form.updateTreeValidity();
        expect(logger, ['one', 'two', 'nested', 'three', 'form']);
      });

      test('should not emit events when called with `emitEvent: false`', () {
        form.updateTreeValidity(emitEvent: false);
        expect(logger, isEmpty);
      });
    });

    group('setControl()', () {
      late FormControl<String?> c;
      late FormGroup g;

      setUp(() {
        c = FormControl<String?>('one');
        g = FormGroup({'one': c});
      });

      test('should replace existing control with new control', () {
        final c2 = FormControl<String?>('new!', Validators.minLength(10));
        g.setControl('one', c2);

        expect(g.controls['one'], same(c2));
        expect(g.value, {'one': 'new!'});
        expect(g.valid, false);
      });

      test('should add control if control did not exist before', () {
        final c2 = FormControl<String?>('new!', Validators.minLength(10));
        g.setControl('two', c2);

        expect(g.controls['two'], same(c2));
        expect(g.value, {'one': 'one', 'two': 'new!'});
        expect(g.valid, false);
      });

      test('should remove control if new control is null', () {
        g.setControl('one', null);
        expect(g.controls['one'], isNull);
        expect(g.controls.containsKey('one'), false);
        expect(g.value, <String, Object?>{});
      });

      test('should only emit value change event once', () {
        final logger = <String>[];
        final c2 = FormControl<String?>('new!');
        g.valueChanges.listen((_) => logger.add('change!'));
        g.setControl('one', c2);
        expect(logger, ['change!']);
      });

      test('should not emit event called when `FormGroup.setControl` with `emitEvent: false`', () {
        final logger = <String>[];
        final c2 = FormControl<String?>('new!');
        g.valueChanges.listen((_) => logger.add('value change'));
        g.statusChanges.listen((_) => logger.add('status change'));
        g.setControl('one', c2, emitEvent: false);
        expect(logger, isEmpty);
      });
    });

    group('emit `statusChanges` and `valueChanges` with/without async/sync validators', () {
      void attachEventsLogger(AbstractControl<Object?> control, List<String> log, [String? controlName]) {
        final name = controlName != null ? ' ($controlName)' : '';
        control.statusChanges.listen((status) => log.add('status$name: $status'));
        control.valueChanges.listen((value) => log.add('value$name: ${jsonEncode(value)}'));
      }

      group('stand alone controls', () {
        test('should run the async validator on stand alone controls and set status to `INVALID`', () => autoTick(() async {
              final logs = <String>[];
              final c = FormControl<String?>('', null, simpleAsyncValidator(timeout: 0, shouldFail: true));

              attachEventsLogger(c, logs);

              expect(logs.length, 0);

              await timeout(1);

              c.setValue('new!', emitEvent: true);

              await timeout(1);

              // Note that above `simpleAsyncValidator` is called with `timeout:0`.  When the timeout
              // is set to `0`, the function returns `of(error)`, and the function behaves in a
              // synchronous manner. Because of this there is no `PENDING` state as seen in the
              // `logs`.
              expect(logs, [
                'status: INVALID', // status change emitted as a result of initial async validator run
                'value: "new!"', // value change emitted by `setValue`
                'status: INVALID', // async validator run after `setValue` call
              ]);
            }));

        test('should run the async validator on stand alone controls and set status to `VALID`', () => autoTick(() async {
              final logs = <String>[];
              final c = FormControl<String?>('', null, asyncValidator('new!'));

              attachEventsLogger(c, logs);

              expect(logs.length, 0);

              await timeout(1);

              c.setValue('new!', emitEvent: true);

              await timeout(1);

              expect(logs, [
                'status: INVALID', // status change emitted as a result of initial async validator run
                'value: "new!"', // value change emitted by `setValue`
                'status: PENDING', // status change emitted by `setValue`
                'status: VALID', // async validator run after `setValue` call
              ]);
            }));

        test(
            'should run the async validator on stand alone controls, include `PENDING` and set status to `INVALID`',
            () => autoTick(() async {
                  final logs = <String>[];
                  final c = FormControl<String?>('', null, simpleAsyncValidator(timeout: 1, shouldFail: true));

                  attachEventsLogger(c, logs);

                  expect(logs.length, 0);

                  await timeout(1);

                  c.setValue('new!', emitEvent: true);

                  await timeout(1);

                  expect(logs, [
                    'status: INVALID', // status change emitted as a result of initial async validator run
                    'value: "new!"', // value change emitted by `setValue`
                    'status: PENDING', // status change emitted by `setValue`
                    'status: INVALID', // async validator run after `setValue` call
                  ]);
                }));

        test('should run setValue before the initial async validator and set status to `VALID`', () => autoTick(() async {
              final logs = <String>[];
              final c = FormControl<String?>('', null, asyncValidator('new!'));

              attachEventsLogger(c, logs);

              expect(logs.length, 0);

              c.setValue('new!', emitEvent: true);

              await timeout(1);

              // The `setValue` call invoked synchronously cancels the initial run of the
              // `asyncValidator` (which would cause the control status to be changed to `INVALID`), so
              // the log contains only events after calling `setValue`.
              expect(logs, [
                'value: "new!"', // value change emitted by `setValue`
                'status: PENDING', // status change emitted by `setValue`
                'status: VALID', // async validator run after `setValue` call
              ]);
            }));

        test('should run setValue before the initial async validator and set status to `INVALID`', () => autoTick(() async {
              final logs = <String>[];
              final c = FormControl<String?>('', null, simpleAsyncValidator(timeout: 1, shouldFail: true));

              attachEventsLogger(c, logs);

              expect(logs.length, 0);

              c.setValue('new!', emitEvent: true);

              await timeout(1);

              // The `setValue` call invoked synchronously cancels the initial run of the
              // `asyncValidator` (which would cause the control status to be changed to `INVALID`), so
              // the log contains only events after calling `setValue`.
              expect(logs, [
                'value: "new!"', // value change emitted by `setValue`
                'status: PENDING', // status change emitted by `setValue`
                'status: INVALID', // async validator run after `setValue` call
              ]);
            }));

        test('should cancel initial run of the async validator and not emit anything', () => autoTick(() async {
              final logger = <String>[];
              final c = FormControl<String?>('', null, simpleAsyncValidator(timeout: 1, shouldFail: true));

              attachEventsLogger(c, logger);

              expect(logger.length, 0);

              c.setValue('new!', emitEvent: false);

              await timeout(1);

              // Because we are calling `setValue` with `emitEvent: false`, nothing is emitted
              // and our logger remains empty
              expect(logger, isEmpty);
            }));

        test('should emit status change despite updating the value with emitEvent: false multiple times',
            () => autoTick(() async {
                  final c = FormControl<String?>('', null, simpleAsyncValidator(timeout: 1, shouldFail: false));

                  final statusChange$ =
                      c.events.where((event) => event is StatusChangeEvent).map((event) => (event as StatusChangeEvent).status);

                  c.setValue('foo', emitEvent: false);
                  // This will still emit as the status will be updated because of the initial validator run
                  c.setValue('foo', emitEvent: false);

                  final events = <FormControlStatus>[];
                  statusChange$.listen(events.add);
                  await timeout(1);

                  expect(c.status, FormControlStatus.valid);
                  expect(events.length, 1);
                  expect(events.last, FormControlStatus.valid);

                  c.setValue('foo', emitEvent: false);
                  c.setValue('foo', emitEvent: false);
                  await timeout(1);

                  // We make sure that we're still not emitting if none of the updates requested an emit
                  expect(c.status, FormControlStatus.valid);
                  expect(events.length, 1);
                  expect(events.last, FormControlStatus.valid);
                }));

        test('should cancel initial run of the async validator and emit on the event Observable', () => autoTick(() async {
              final c = FormControl<String?>('', null, simpleAsyncValidator(timeout: 1, shouldFail: true));

              final events = <ControlEvent<Object?>>[];
              c.events.listen(events.add);

              expect(events.length, 0);

              c.setValue('new!');

              await timeout(1);

              // validator was invoked twice (init + setValue)
              // but since we cancel pending validators we only get 1 status update cycle
              expect(events[0], isA<ValueChangeEvent<Object?>>());
              expect(events[1], isA<StatusChangeEvent>());
              expect((events[1] as StatusChangeEvent).status, FormControlStatus.pending);
              expect(events[2], isA<StatusChangeEvent>());
              expect((events[2] as StatusChangeEvent).status, FormControlStatus.invalid);
            }));

        test('should run the sync validator on stand alone controls and set status to `INVALID`', () => autoTick(() async {
              final logs = <String>[];
              final c = FormControl<String?>('new!', Validators.required);

              attachEventsLogger(c, logs);

              expect(logs.length, 0);

              await timeout(1);

              c.setValue('', emitEvent: true);

              await timeout(1);

              expect(logs, [
                'value: ""', // value change emitted by `setValue`
                'status: INVALID', // status change emitted by `setValue`
              ]);
            }));

        test('should run the sync validator on stand alone controls and set status to `VALID`', () => autoTick(() async {
              final logs = <String>[];
              final c = FormControl<String?>('', Validators.required);

              attachEventsLogger(c, logs);

              expect(logs.length, 0);

              await timeout(1);

              c.setValue('new!', emitEvent: true);

              await timeout(1);

              expect(logs, [
                'value: "new!"', // value change emitted by `setValue`
                'status: VALID', // status change emitted by `setValue`
              ]);
            }));
      });

      group('combination of multiple form controls', () {
        Map<String, Object?> state(Object? errors, bool pending, String status) =>
            {'errors': errors, 'pending': pending, 'status': status};

        test('should run the async validator on the FormControl added to the FormGroup and set status to `VALID`',
            () => autoTick(() async {
                  final logs = <String>[];
                  final c1 = FormControl<String?>('one');
                  final g1 = FormGroup({'one': c1});

                  // Initial state of the controls
                  expect(currentStateOf([c1, g1]), [
                    state(null, false, 'VALID'), // Control 1
                    state(null, false, 'VALID'), // Group
                  ]);

                  attachEventsLogger(g1, logs, 'g1');

                  final c2 = FormControl<String?>('new!', null, asyncValidator('new!'));

                  attachEventsLogger(c2, logs, 'c2');

                  // Initial state of the new control
                  expect(currentStateOf([c2]), [
                    state(null, true, 'PENDING'), // Control 2
                  ]);

                  expect(logs.length, 0);

                  g1.setControl('one', c2);

                  await timeout(1);

                  expect(logs, [
                    'value (g1): {"one":"new!"}', // value change emitted by `setControl`
                    'status (g1): PENDING', // value change emitted by `setControl`
                    'status (c2): VALID', // async validator run after `setControl` call
                    'status (g1): VALID', // status changed from the `setControl` call
                  ]);

                  // Final state of all controls
                  expect(currentStateOf([g1, c2]), [
                    state(null, false, 'VALID'), // Group
                    state(null, false, 'VALID'), // Control 2
                  ]);
                }));

        test('should run the async validator on the FormControl added to the FormGroup and set status to `INVALID`',
            () => autoTick(() async {
                  final logs = <String>[];
                  final c1 = FormControl<String?>('one');
                  final g1 = FormGroup({'one': c1});

                  // Initial state of the controls
                  expect(currentStateOf([c1, g1]), [
                    state(null, false, 'VALID'), // Control 1
                    state(null, false, 'VALID'), // Group
                  ]);

                  attachEventsLogger(g1, logs, 'g1');

                  final c2 = FormControl<String?>('new!', null, simpleAsyncValidator(timeout: 1, shouldFail: true));

                  attachEventsLogger(c2, logs, 'c2');

                  // Initial state of the new control
                  expect(currentStateOf([c2]), [
                    state(null, true, 'PENDING'), // Control 2
                  ]);

                  expect(logs.length, 0);

                  g1.setControl('one', c2);

                  await timeout(1);

                  expect(logs, [
                    'value (g1): {"one":"new!"}',
                    'status (g1): PENDING', // g1 async validator is invoked after `g1.setControl` call
                    'status (c2): INVALID', // c2 async validator trigger at c2 init, completed with the
                    // `INVALID` status
                    'status (g1): INVALID', // g1 validator completed with the `INVALID` status
                  ]);

                  // Final state of all controls
                  expect(currentStateOf([g1, c2]), [
                    state(null, false, 'INVALID'), // Group
                    state({'async': true}, false, 'INVALID'), // Control 2
                  ]);
                }));

        test('should run the async validator at `FormControl` and `FormGroup` level and set status to `INVALID`',
            () => autoTick(() async {
                  final logs = <String>[];
                  final c1 = FormControl<String?>('one');
                  final g1 = FormGroup({'one': c1}, null, simpleAsyncValidator(timeout: 1, shouldFail: true));

                  // Initial state of the controls
                  expect(currentStateOf([c1, g1]), [
                    state(null, false, 'VALID'), // Control 1
                    state(null, true, 'PENDING'), // Group
                  ]);

                  attachEventsLogger(g1, logs, 'g1');

                  final c2 = FormControl<String?>('new!', null, simpleAsyncValidator(timeout: 1, shouldFail: true));

                  attachEventsLogger(c2, logs, 'c2');

                  // Initial state of the new control
                  expect(currentStateOf([c2]), [
                    state(null, true, 'PENDING'), // Control 2
                  ]);

                  expect(logs.length, 0);

                  g1.setControl('one', c2);

                  await timeout(1);

                  expect(logs, [
                    'value (g1): {"one":"new!"}',
                    'status (g1): PENDING', // g1 async validator is invoked after `g1.setControl` call
                    'status (c2): INVALID', // c2 async validator trigger at c2 init, completed with the
                    // `INVALID` status
                    'status (g1): PENDING', // c2 update triggered g1 to re-run validation
                    'status (g1): INVALID', // g1 validator completed with the `INVALID` status
                  ]);

                  // Final state of all controls
                  expect(currentStateOf([g1, c2]), [
                    state({'async': true}, false, 'INVALID'), // Group
                    state({'async': true}, false, 'INVALID'), // Control 2
                  ]);
                }));

        test('should run the async validator on a `FormArray` and a `FormControl` and status to `INVALID`',
            () => autoTick(() async {
                  final logs = <String>[];
                  final c1 = FormControl<String?>('one');
                  final g1 = FormGroup({'one': c1}, null, simpleAsyncValidator(timeout: 1, shouldFail: true));
                  final fa = FormArray([g1], null, simpleAsyncValidator(timeout: 1, shouldFail: true));

                  attachEventsLogger(g1, logs, 'g1');

                  // Initial state of the controls
                  expect(currentStateOf([c1, g1, fa]), [
                    state(null, false, 'VALID'), // Control 1
                    state(null, true, 'PENDING'), // Group
                    state(null, true, 'PENDING'), // FormArray
                  ]);

                  attachEventsLogger(fa, logs, 'fa');

                  final c2 = FormControl<String?>('new!', null, simpleAsyncValidator(timeout: 1, shouldFail: true));

                  attachEventsLogger(c2, logs, 'c2');

                  // Initial state of the new control
                  expect(currentStateOf([c2]), [
                    state(null, true, 'PENDING'), // Control 2
                  ]);

                  expect(logs.length, 0);

                  g1.setControl('one', c2);

                  await timeout(1);

                  expect(logs, [
                    'value (g1): {"one":"new!"}', // g1's call to `setControl` triggered value update
                    'status (g1): PENDING', // g1's call to `setControl` triggered status update
                    'value (fa): [{"one":"new!"}]', // g1 update triggers the `FormArray` value update
                    'status (fa): PENDING', // g1 update triggers the `FormArray` status update
                    'status (c2): INVALID', // async validator run after `setControl` call
                    'status (g1): PENDING', // async validator run after `setControl` call
                    'status (fa): PENDING', // async validator run after `setControl` call
                    'status (g1): INVALID', // g1 validator completed with the `INVALID` status
                    'status (fa): PENDING', // fa validator still running
                    'status (fa): INVALID', // fa validator completed with the `INVALID` status
                  ]);

                  // Final state of all controls
                  expect(currentStateOf([g1, fa, c2]), [
                    state({'async': true}, false, 'INVALID'), // Group
                    state({'async': true}, false, 'INVALID'), // FormArray
                    state({'async': true}, false, 'INVALID'), // Control 2
                  ]);
                }));
      });
    });

    group('pending', () {
      late FormControl<String?> c;
      late FormGroup g;

      setUp(() {
        c = FormControl<String?>('value');
        g = FormGroup({'one': c});
      });

      test('should be false after creating a control', () {
        expect(g.pending, false);
      });

      test('should be true after changing the value of the control', () {
        c.markAsPending();
        expect(g.pending, true);
      });

      test('should not update the parent when onlySelf = true', () {
        c.markAsPending(onlySelf: true);
        expect(g.pending, false);
      });

      group('status change events', () {
        late List<String> logger;

        setUp(() {
          logger = [];
          g.statusChanges.listen((status) => logger.add('$status'));
        });

        test('should emit event after marking control as pending', () {
          c.markAsPending();
          expect(logger, ['PENDING']);
        });

        test('should not emit event when onlySelf = true', () {
          c.markAsPending(onlySelf: true);
          expect(logger, isEmpty);
        });

        test('should not emit event when called with `emitEvent: false`', () {
          c.markAsPending(emitEvent: false);
          expect(logger, isEmpty);
        });

        test('should emit event when parent is markedAsPending', () {
          g.markAsPending();
          expect(logger, ['PENDING']);
        });
      });
    });

    group('can be extended', () {
      // These are compile-time checks in Angular: the classes below only have
      // to type-check (see the top-level StringKeyGroup / SpecialGroup).
      test('by a group with string keys', () {});

      test('by a group with generic keys', () {});

      test('by a group with unconstrained generic keys', () {});
    });

    test('should throw with invalid keys', () {
      final warnings = <String>[];
      final previousSink = consoleSink;
      consoleSink = (level, message) {
        if (level == 'warn') warnings.add(message);
      };
      try {
        FormGroup({
          'foo': FormControl<String?>('foo'),
          'bar': FormControl<String?>('foo', [Validators.required]),
          'baz.not.ok': FormControl<String?>('baz'),
        });
      } finally {
        consoleSink = previousSink;
      }
      expect(warnings.length, 1);
    });

    group('FormGroup.setValue is untracked', () {
      // Adapted: see the matching group in form_control_test.dart. The host
      // component binds `[formControl]="control.get('one')"`, so the CVA's
      // writeValue is reached through the child control's onChange callback.
      late WritableSignal<int> cvaSignal;
      late FormGroup control;

      setUp(() {
        cvaSignal = signal(0);
        control = FormGroup({'one': FormControl<String?>('')});
        (control.get('one')! as FormControl).registerOnChange((value, emitModelEvent) {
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
        expect(control.value, {'one': 'B'});

        ref.destroy();
      }

      test('should NOT track signals read inside CVA.writeValue when setValue is called inside an effect', () async {
        await runScenario((value) => control.setValue({'one': value}));
      });

      test('should NOT track signals read inside CVA.writeValue when patchValue is called inside an effect', () async {
        await runScenario((value) => control.patchValue({'one': value}));
      });

      test('should NOT track signals read inside CVA.writeValue when reset is called inside an effect', () async {
        await runScenario((value) => control.reset(value: {'one': value}));
      });
    });
  });
}

// 'can be extended' (compile-time checks): a FormGroup subclass overriding
// registerControl.
abstract class StringKeyGroup extends FormGroup {
  StringKeyGroup() : super({});

  @override
  AbstractControl<Object?> registerControl(String name, AbstractControl<Object?> value) => FormControl<String>('');
}

abstract class SpecialGroup<T> extends FormGroup {
  SpecialGroup() : super({});

  @override
  AbstractControl<Object?> registerControl(String name, AbstractControl<Object?> value) => FormControl<String>('');
}
