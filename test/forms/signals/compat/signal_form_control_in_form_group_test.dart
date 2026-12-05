// Port of angular/packages/forms/signals/test/node/compat/
// signal_form_control_in_form_group.spec.ts.
import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:test/test.dart';

import '../test_util.dart';

late EnvironmentInjector _injector;

SignalFormControl<T> createSignalFormControl<T>(T value, [SchemaFn<T>? schema]) =>
    SignalFormControl<T>(value, schema, FormOptions<T>(injector: _injector));

Matcher throwsInheritedUpdateOn(String updateOn) => throwsA(isA<SignalFormsError>().having((e) => e.message,
    'message', contains('SignalFormControl does not support the "updateOn: \'$updateOn\'" option inherited from its parent')));

void main() {
  setUp(() {
    _injector = newInjector();
  });

  group('SignalFormControl in FormGroup', () {
    test('should reflect value and value changes', () {
      final form = createSignalFormControl(10);
      final group = FormGroup({'n': form});

      expect(group.value, {'n': 10});
      form.setValue(20);
      expect(group.value, {'n': 20});
    });

    test('should propagate patchValue updates from child to parent', () {
      final form = createSignalFormControl(5);
      final value = form.sourceValue;
      final group = FormGroup({'n': form});

      final emissions = <Object?>[];
      group.valueChanges.listen(emissions.add);

      form.patchValue(15);

      expect(group.value, {'n': 15});
      expect(emissions, [
        {'n': 15},
      ]);
      expect(form.value, 15);
      expect(value(), 15);

      form.patchValue(25);

      expect(group.value, {'n': 25});
      expect(emissions, [
        {'n': 15},
        {'n': 25},
      ]);
      expect(form.value, 25);
      expect(value(), 25);
    });

    test('should reflect validity changes', () {
      final form = createSignalFormControl<int?>(10, (p) => required(p));
      final group = FormGroup({'n': form});

      expect(group.status, FormControlStatus.valid);

      final statuses = <FormControlStatus>[];
      group.statusChanges.listen(statuses.add);

      form.setValue(null);
      expect(group.status, FormControlStatus.invalid);

      form.setValue(10);
      expect(group.status, FormControlStatus.valid);

      expect(statuses, [FormControlStatus.invalid, FormControlStatus.valid]);
    });

    test('should update signal when parent setValue is called', () {
      final form = createSignalFormControl(10);
      final value = form.sourceValue;
      final group = FormGroup({'n': form});

      group.setValue({'n': 20});

      expect(value(), 20);
      expect(form.value, 20);
    });

    test('should update signal when parent patchValue is called', () {
      final form = createSignalFormControl(10);
      final value = form.sourceValue;
      final group = FormGroup({'n': form});

      group.patchValue({'n': 30});

      expect(value(), 30);
      expect(form.value, 30);
    });

    test('should reset child value and state when parent reset is called', () {
      final child = createSignalFormControl(10);
      final value = child.sourceValue;
      final group = FormGroup({'n': child});

      child.markAsDirty();
      child.markAsTouched();
      expect(child.dirty, true);
      expect(child.touched, true);

      group.reset(value: {'n': 50});

      expect(value(), 50);
      expect(child.dirty, false);
      expect(child.touched, false);
    });

    test('should mark child as touched when parent markAllAsTouched is called', () {
      final form = createSignalFormControl(10);
      final group = FormGroup({'n': form});

      expect(form.touched, false);
      group.markAllAsTouched();
      expect(form.touched, true);
    });

    test('should mark child as pristine when parent markAsPristine is called', () {
      final form = createSignalFormControl(10);
      final group = FormGroup({'n': form});

      form.markAsDirty();
      expect(form.dirty, true);

      group.markAsPristine();

      expect(form.dirty, false);
      expect(form.pristine, true);
    });

    test('should mark child as untouched when parent markAsUntouched is called', () {
      final form = createSignalFormControl(10);
      final group = FormGroup({'n': form});

      form.markAsTouched();
      expect(form.touched, true);

      group.markAsUntouched();

      expect(form.touched, false);
    });

    test('should include child value in parent getRawValue', () {
      final form = createSignalFormControl(10);
      final group = FormGroup({'n': form});

      expect(group.getRawValue(), {'n': 10});

      form.setValue(99);
      expect(group.getRawValue(), {'n': 99});
    });

    test('should support cross-field validators on parent', () {
      final form = createSignalFormControl(10);
      final group = FormGroup(
        {'n': form},
        AbstractControlOptions(validators: (AbstractControl<Object?> g) {
          final val = g.get('n')?.value as int;
          return val > 5 ? null : {'min': true};
        }),
      );

      expect(group.valid, true);

      form.setValue(1);

      expect(group.valid, false);
      expect(group.errors, {'min': true});
    });

    test('should allow retrieving child control using get()', () {
      final form = createSignalFormControl(10);
      final group = FormGroup({'n': form});

      final retrieved = group.get('n');
      expect(retrieved, same(form));
      expect(retrieved?.value, 10);
    });

    test('should emit parent statusChanges when child validity changes', () {
      final form = createSignalFormControl<int?>(10, (p) => required(p));
      final group = FormGroup({'n': form});

      final statuses = <FormControlStatus>[];
      group.statusChanges.listen(statuses.add);

      form.setValue(null);

      expect(statuses, contains(FormControlStatus.invalid));
      expect(group.status, FormControlStatus.invalid);
    });

    test('should pass sourceControl correctly when signal value changes synchronously', () {
      final form = createSignalFormControl(10);
      final group = FormGroup({'n': form});

      final sourceControls = <Object?>[];
      group.events.listen((event) => sourceControls.add(event.source));

      form.fieldTree().value.set(20);
      expect(sourceControls[0], same(form));
    });

    test('should not notify parent when onlySelf is true', () {
      final form = createSignalFormControl(10);
      final value = form.sourceValue;
      final group = FormGroup({'n': form});

      final parentEmissions = <Object?>[];
      group.valueChanges.listen(parentEmissions.add);

      form.setValue(20, onlySelf: true);

      expect(parentEmissions, isEmpty);
      expect(group.value, {'n': 10});

      expect(value(), 20);
      expect(form.value, 20);
    });

    group('integration with parent', () {
      test('should synchronize value with parent FormGroup immediately', () {
        final child = createSignalFormControl('meow');
        final group = FormGroup({'child': child});

        child.fieldTree().value.set('wuf');
        expect(group.value, {'child': 'wuf'});
      });

      test('should synchronize nested value with parent FormGroup immediately', () {
        final child = createSignalFormControl<Map<String, Object?>>({'name': 'pirojok', 'says': 'meow'});
        final group = FormGroup({'child': child});

        child.fieldTree['says']().value.set('wuf');
        expect(group.value, {
          'child': {'name': 'pirojok', 'says': 'wuf'},
        });
      });

      test('should synchronize multiple value sets with parent FormGroup immediately', () {
        final child = createSignalFormControl<Map<String, Object?>>({'name': 'a', 'count': 0});
        final group = FormGroup({'child': child});

        child.fieldTree['name']().value.set('b');
        expect(group.value, {
          'child': {'name': 'b', 'count': 0},
        });

        child.fieldTree['count']().value.set(1);
        expect(group.value, {
          'child': {'name': 'b', 'count': 1},
        });

        child.fieldTree['name']().value.set('c');
        expect(group.value, {
          'child': {'name': 'c', 'count': 1},
        });

        child.fieldTree['count']().value.set(2);
        expect(group.value, {
          'child': {'name': 'c', 'count': 2},
        });
      });

      test('should return the same child fieldTree instance on repeated access', () {
        final child = createSignalFormControl<Map<String, Object?>>({'name': 'test', 'count': 0});
        final name1 = child.fieldTree['name'];
        final name2 = child.fieldTree['name'];
        expect(identical(name1, name2), true);
      });

      test('should return the same fieldState instance on repeated calls', () {
        final child = createSignalFormControl<Map<String, Object?>>({'name': 'test', 'count': 0});
        final state1 = child.fieldTree();
        final state2 = child.fieldTree();
        expect(identical(state1, state2), true);
      });

      test('should return the same child fieldState instance on repeated calls', () {
        final child = createSignalFormControl<Map<String, Object?>>({'name': 'test', 'count': 0});
        final state1 = child.fieldTree['name']();
        final state2 = child.fieldTree['name']();
        expect(identical(state1, state2), true);
      });

      group('array fieldTree', () {
        test('should access length property', () {
          final child = createSignalFormControl<List<String>>(['a', 'b', 'c']);
          expect(child.fieldTree.length, 3);
        });

        test('should access element children via index', () {
          final child = createSignalFormControl<List<String>>(['first', 'second', 'third']);
          expect(child.fieldTree[0]().value(), 'first');
          expect(child.fieldTree[1]().value(), 'second');
          expect(child.fieldTree[2]().value(), 'third');
        });

        test('should set element value via index', () {
          final child = createSignalFormControl<List<String>>(['a', 'b', 'c']);
          final group = FormGroup({'child': child});

          child.fieldTree[1]().value.set('updated');

          expect(group.value, {
            'child': ['a', 'updated', 'c'],
          });
        });

        test('should iterate over object fields', () {
          final child = createSignalFormControl<Map<String, Object?>>({'x': 'a', 'y': 'b', 'z': 'c'});
          final values = <Object?>[];
          for (final entry in child.fieldTree.entries) {
            values.add(entry.value().value());
          }
          expect(values, ['a', 'b', 'c']);
        });
      });

      test('should propagate validity to parent FormGroup immediately', () {
        final child = createSignalFormControl<String>('meow-meow', (p) => required(p));
        final group = FormGroup({'child': child});

        expect(group.valid, true, reason: 'Valid initially');
        child.fieldTree().value.set('');
        expect(group.valid, false, reason: 'Invalid immediately on value change');
        group.controls['child']!.setValue('meow');
        expect(group.valid, true, reason: 'Valid initially');
      });

      group('FormArray', () {
        test('should synchronize value with parent FormArray immediately', () {
          final child = createSignalFormControl('meow');
          final array = FormArray([child]);

          child.fieldTree().value.set('wuf');
          expect(array.value, ['wuf']);
        });

        test('should propagate validity to parent FormArray immediately', () {
          final child = createSignalFormControl<String>('valid', (p) => required(p));
          final array = FormArray([child]);

          expect(array.valid, true, reason: 'Valid initially');
          child.fieldTree().value.set('');
          expect(array.valid, false, reason: 'Invalid immediately on value change');
          array.at(0).setValue('meow');
          expect(array.valid, true, reason: 'Valid initially');
        });
      });

      group('updateOn', () {
        test('should throw error when parent FormGroup has updateOn: "blur"', () {
          final child = createSignalFormControl('meow');
          expect(() => FormGroup({'child': child}, const AbstractControlOptions(updateOn: FormHooks.blur)),
              throwsInheritedUpdateOn('blur'));
        });

        test('should throw error when parent FormGroup has updateOn: "submit"', () {
          final child = createSignalFormControl('meow');
          expect(() => FormGroup({'child': child}, const AbstractControlOptions(updateOn: FormHooks.submit)),
              throwsInheritedUpdateOn('submit'));
        });

        test('should throw error when added to a FormGroup with updateOn: "blur"', () {
          final group = FormGroup({}, const AbstractControlOptions(updateOn: FormHooks.blur));
          final child = createSignalFormControl('meow');
          expect(() => group.addControl('child', child), throwsInheritedUpdateOn('blur'));
        });

        test('should throw error when setControl in a FormGroup with updateOn: "blur"', () {
          final group = FormGroup({}, const AbstractControlOptions(updateOn: FormHooks.blur));
          final child = createSignalFormControl('meow');
          expect(() => group.setControl('child', child), throwsInheritedUpdateOn('blur'));
        });

        test('should throw error when parent FormArray has updateOn: "blur"', () {
          final child = createSignalFormControl('meow');
          expect(() => FormArray([child], const AbstractControlOptions(updateOn: FormHooks.blur)),
              throwsInheritedUpdateOn('blur'));
        });

        test('should throw error when pushed into a FormArray with updateOn: "blur"', () {
          final array = FormArray<AbstractControl<Object?>>([], const AbstractControlOptions(updateOn: FormHooks.blur));
          final child = createSignalFormControl('meow');
          expect(() => array.push(child), throwsInheritedUpdateOn('blur'));
        });

        test('should not throw error when parent FormGroup has default updateOn ("change")', () {
          final child = createSignalFormControl('meow');
          expect(() => FormGroup({'child': child}), returnsNormally);
          expect(() => FormGroup({'child': child}, const AbstractControlOptions(updateOn: FormHooks.change)),
              returnsNormally);
        });
      });
    });
  });
}
