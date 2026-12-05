// Port of angular/packages/forms/test/directives_spec.ts.
//
// Mapping notes:
// * Directives are created with their `withDependencies`/`withValidators`
//   constructors (Angular's constructor parameters); value accessors need
//   the element and renderer, so they are created in a [FormsTestBed]
//   injection context.
// * `{} as ControlValueAccessor` custom accessors → a class mixing in
//   [ControlValueAccessor].
// * `selectValueAccessor(dir, {})` (not an array) → a non-`List` value.
// * `(dir as Writable<FormControlName>).control = c` → `setupWithForm(c)`.
import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/core/metadata.dart' show SimpleChange;
import 'package:ngx_next/src/forms/directives/shared.dart' show selectValueAccessor;
import 'package:ngx_next/src/forms/validators.dart' show composeValidators;
import 'package:test/test.dart';

import '../model/util.dart';
import 'util.dart';

class CustomValidatorDirective with Validator {
  @override
  ValidationErrors? validate(AbstractControl<Object?> c) => {'custom': true};
}

class CustomAccessor with ControlValueAccessor {
  @override
  void registerOnChange(void Function(Object? value) fn) {}

  @override
  void registerOnTouched(void Function() fn) {}

  @override
  void writeValue(Object? obj) {}
}

void main() {
  late FormsTestBed tb;
  late DefaultValueAccessor defaultAccessor;

  setUp(() async {
    tb = await FormsTestBed.start();
    defaultAccessor = tb.defaultAccessor();
  });

  tearDown(() => tb.destroy());

  group('Form Directives', () {
    group('shared', () {
      group('selectValueAccessor', () {
        late NgControl dir;

        setUp(() {
          dir = NgModel.withDependencies();
        });

        test('should throw when given an empty array', () {
          expect(() => selectValueAccessor(dir, <Object?>[]), throwsA(anything));
        });

        test('should throw when accessor is not provided as array', () {
          expect(
            () => selectValueAccessor(dir, <String, Object?>{}),
            throwsA(predicate((e) =>
                e.toString().startsWith('NG01200: Value accessor was not provided as an array for form control '
                    'with unspecified name attribute. Check that the `NG_VALUE_ACCESSOR` token is configured as a '
                    '`multi: true` provider.'))),
          );
        });

        test('should return the default value accessor when no other provided', () {
          expect(selectValueAccessor(dir, [defaultAccessor]), same(defaultAccessor));
        });

        test('should return checkbox accessor when provided', () {
          final checkboxAccessor = tb.create(tb.element('input'), CheckboxControlValueAccessor.new);
          expect(selectValueAccessor(dir, [defaultAccessor, checkboxAccessor]), same(checkboxAccessor));
        });

        test('should return select accessor when provided', () {
          final selectAccessor = tb.create(tb.element('select'), SelectControlValueAccessor.new);
          expect(selectValueAccessor(dir, [defaultAccessor, selectAccessor]), same(selectAccessor));
        });

        test('should return select multiple accessor when provided', () {
          final selectMultipleAccessor = tb.create(tb.element('select'), SelectMultipleControlValueAccessor.new);
          expect(selectValueAccessor(dir, [defaultAccessor, selectMultipleAccessor]), same(selectMultipleAccessor));
        });

        test('should throw when more than one build-in accessor is provided', () {
          final checkboxAccessor = tb.create(tb.element('input'), CheckboxControlValueAccessor.new);
          final selectAccessor = tb.create(tb.element('select'), SelectControlValueAccessor.new);
          expect(() => selectValueAccessor(dir, [checkboxAccessor, selectAccessor]), throwsA(anything));
        });

        test('should return custom accessor when provided', () {
          final customAccessor = CustomAccessor();
          final checkboxAccessor = tb.create(tb.element('input'), CheckboxControlValueAccessor.new);
          expect(selectValueAccessor(dir, [defaultAccessor, customAccessor, checkboxAccessor]), same(customAccessor));
        });

        test('should return custom accessor when provided with select multiple', () {
          final customAccessor = CustomAccessor();
          final selectMultipleAccessor = tb.create(tb.element('select'), SelectMultipleControlValueAccessor.new);
          expect(selectValueAccessor(dir, [defaultAccessor, customAccessor, selectMultipleAccessor]),
              same(customAccessor));
        });

        test('should throw when more than one custom accessor is provided', () {
          final customAccessor = CustomAccessor();
          expect(() => selectValueAccessor(dir, [customAccessor, customAccessor]), throwsA(anything));
        });
      });

      group('composeValidators', () {
        test('should compose functions', () {
          ValidationErrors? dummy1(AbstractControl<Object?> _) => {'dummy1': true};
          ValidationErrors? dummy2(AbstractControl<Object?> _) => {'dummy2': true};
          final v = composeValidators([dummy1, dummy2])!;
          expect(v(FormControl('')), {'dummy1': true, 'dummy2': true});
        });

        test('should compose validator directives', () {
          ValidationErrors? dummy1(AbstractControl<Object?> _) => {'dummy1': true};
          final v = composeValidators([dummy1, CustomValidatorDirective()])!;
          expect(v(FormControl('')), {'dummy1': true, 'custom': true});
        });
      });
    });

    group('formGroup', () {
      late FormGroupDirective form;
      late FormGroup formModel;
      late FormControlName loginControlDir;

      setUp(() {
        form = FormGroupDirective.withValidators([], []);
        formModel = FormGroup({
          'login': FormControl<Object?>(null),
          'passwords': FormGroup({
            'password': FormControl<Object?>(null),
            'passwordConfirm': FormControl<Object?>(null),
          }),
        });
        form.form = formModel;

        loginControlDir = FormControlName.withDependencies(
          parent: form,
          validators: [Validators.required],
          asyncValidators: [asyncValidator('expected')],
          valueAccessors: [defaultAccessor],
        );
        loginControlDir.name = 'login';
        loginControlDir.valueAccessor = DummyControlValueAccessor();
      });

      test('should reexport control properties', () {
        expect(form.control, same(formModel));
        expect(form.value, same(formModel.value));
        expect(form.valid, formModel.valid);
        expect(form.invalid, formModel.invalid);
        expect(form.pending, formModel.pending);
        expect(form.errors, same(formModel.errors));
        expect(form.pristine, formModel.pristine);
        expect(form.dirty, formModel.dirty);
        expect(form.touched, formModel.touched);
        expect(form.untouched, formModel.untouched);
        expect(form.statusChanges, same(formModel.statusChanges));
        expect(form.valueChanges, same(formModel.valueChanges));
      });

      test('should reexport control methods', () {
        expect(form.hasError('required'), formModel.hasError('required'));
        expect(form.getError('required'), formModel.getError('required'));

        formModel.setErrors({'required': true});
        expect(form.hasError('required'), formModel.hasError('required'));
        expect(form.getError('required'), formModel.getError('required'));
      });

      group('addControl', () {
        test('should throw when no control found', () {
          final dir = FormControlName.withDependencies(parent: form, valueAccessors: [defaultAccessor]);
          dir.name = 'invalidName';

          expect(() => form.addControl(dir),
              throwsA(predicate((e) => RegExp("Cannot find control with path: 'invalidName'").hasMatch('$e'))));
        });

        test('should throw for a named control when no value accessor', () {
          final dir = FormControlName.withDependencies(parent: form);
          dir.name = 'login';

          expect(
              () => form.addControl(dir),
              throwsA(predicate((e) => RegExp(r"NG01203: No value accessor for form control name: 'login'\. "
                      r'Find more at https:\/\/(?:next\.)?angular\.dev\/errors\/NG01203')
                  .hasMatch('$e'))));
        });

        test('should throw when no value accessor with path', () {
          final group = FormGroupName.withDependencies(form, null, null);
          final dir = FormControlName.withDependencies(parent: group);
          group.name = 'passwords';
          dir.name = 'password';

          expect(
              () => form.addControl(dir),
              throwsA(predicate((e) =>
                  RegExp(r"NG01203: No value accessor for form control path: 'passwords -> password'\. "
                          r'Find more at https:\/\/(?:next\.)?angular\.dev\/errors\/NG01203')
                      .hasMatch('$e'))));
        });

        test('should set up validators', () => autoTick(() async {
              form.addControl(loginControlDir);

              // sync validators are set
              expect(formModel.hasError('required', ['login']), isTrue);
              expect(formModel.hasError('async', ['login']), isFalse);

              (formModel.get('login')! as FormControl<Object?>).setValue('invalid value');

              // sync validator passes, running async validators
              expect(formModel.pending, isTrue);

              await timeout();

              expect(formModel.hasError('required', ['login']), isFalse);
              expect(formModel.hasError('async', ['login']), isTrue);
            }));

        test('should write value to the DOM', () {
          (formModel.get(['login'])! as FormControl<Object?>).setValue('initValue');

          form.addControl(loginControlDir);

          expect((loginControlDir.valueAccessor! as DummyControlValueAccessor).writtenValue, 'initValue');
        });

        test('should add the directive to the list of directives included in the form', () {
          form.addControl(loginControlDir);
          expect(form.directives, [loginControlDir]);
        });
      });

      group('addFormGroup', () {
        ValidationErrors? matchingPasswordsValidator(AbstractControl<Object?> g) {
          final controls = (g as FormGroup).controls;
          if (controls['password']!.value != controls['passwordConfirm']!.value) {
            return {'differentPasswords': true};
          } else {
            return null;
          }
        }

        test('should set up validator', () => autoTick(() async {
              final group = FormGroupName.withDependencies(
                form,
                [matchingPasswordsValidator],
                [asyncValidator('expected')],
              );
              group.name = 'passwords';
              form.addFormGroup(group);

              (formModel.get(['passwords', 'password'])! as FormControl<Object?>).setValue('somePassword');
              (formModel.get(['passwords', 'passwordConfirm'])! as FormControl<Object?>)
                  .setValue('someOtherPassword');

              // sync validators are set
              expect(formModel.hasError('differentPasswords', ['passwords']), isTrue);

              (formModel.get(['passwords', 'passwordConfirm'])! as FormControl<Object?>).setValue('somePassword');

              // sync validators pass, running async validators
              expect(formModel.pending, isTrue);

              await timeout();

              expect(formModel.hasError('async', ['passwords']), isTrue);
            }));
      });

      group('removeControl', () {
        test('should remove the directive to the list of directives included in the form', () {
          form.addControl(loginControlDir);
          form.removeControl(loginControlDir);
          expect(form.directives, isEmpty);
        });
      });

      group('ngOnChanges', () {
        test('should update dom values of all the directives', () {
          form.addControl(loginControlDir);

          (formModel.get(['login'])! as FormControl<Object?>).setValue('new value');

          form.ngOnChanges({});

          expect((loginControlDir.valueAccessor! as DummyControlValueAccessor).writtenValue, 'new value');
        });

        test('should set up a sync validator', () {
          ValidationErrors? formValidator(AbstractControl<Object?> c) => {'custom': true};
          final f = FormGroupDirective.withValidators([formValidator], []);
          f.form = formModel;
          f.ngOnChanges({'form': SimpleChange(null, null, false)});

          expect(formModel.errors, {'custom': true});
        });

        test('should set up an async validator', () => autoTick(() async {
              final f = FormGroupDirective.withValidators([], [asyncValidator('expected')]);
              f.form = formModel;
              f.ngOnChanges({'form': SimpleChange(null, null, false)});

              await timeout();

              expect(formModel.errors, {'async': true});
            }));
      });
    });

    group('NgForm', () {
      late NgForm form;
      late FormGroup formModel;
      late NgModel loginControlDir;
      late NgModelGroup personControlGroupDir;

      setUp(() {
        form = NgForm.withValidators([], []);
        formModel = form.form;

        personControlGroupDir = NgModelGroup.withDependencies(form, [], []);
        personControlGroupDir.name = 'person';

        loginControlDir = NgModel.withDependencies(parent: personControlGroupDir, valueAccessors: [defaultAccessor]);
        loginControlDir.name = 'login';
        loginControlDir.valueAccessor = DummyControlValueAccessor();
      });

      test('should reexport control properties', () {
        expect(form.control, same(formModel));
        expect(form.value, same(formModel.value));
        expect(form.valid, formModel.valid);
        expect(form.invalid, formModel.invalid);
        expect(form.pending, formModel.pending);
        expect(form.errors, same(formModel.errors));
        expect(form.pristine, formModel.pristine);
        expect(form.dirty, formModel.dirty);
        expect(form.touched, formModel.touched);
        expect(form.untouched, formModel.untouched);
        expect(form.statusChanges, same(formModel.statusChanges));
        expect(form.status, formModel.status);
        expect(form.valueChanges, same(formModel.valueChanges));
        expect(form.disabled, formModel.disabled);
        expect(form.enabled, formModel.enabled);
      });

      test('should reexport control methods', () {
        expect(form.hasError('required'), formModel.hasError('required'));
        expect(form.getError('required'), formModel.getError('required'));

        formModel.setErrors({'required': true});
        expect(form.hasError('required'), formModel.hasError('required'));
        expect(form.getError('required'), formModel.getError('required'));
      });

      group('addControl & addFormGroup', () {
        test('should create a control with the given name', () => autoTick(() async {
              form.addFormGroup(personControlGroupDir);
              form.addControl(loginControlDir);

              await timeout();

              expect(formModel.get(['person', 'login']), isNotNull);
            }));
      });

      group('removeControl & removeFormGroup', () {
        test('should remove control', () => autoTick(() async {
              form.addFormGroup(personControlGroupDir);
              form.addControl(loginControlDir);

              form.removeFormGroup(personControlGroupDir);
              form.removeControl(loginControlDir);

              await timeout();

              expect(formModel.get(['person']), isNull);
              expect(formModel.get(['person', 'login']), isNull);
            }));
      });

      test('should set up sync validator', () => autoTick(() async {
            ValidationErrors? formValidator(AbstractControl<Object?> _) => {'custom': true};
            final f = NgForm.withValidators([formValidator], []);

            await timeout();

            expect(f.form.errors, {'custom': true});
          }));

      test('should set up async validator', () => autoTick(() async {
            final f = NgForm.withValidators([], [asyncValidator('expected')]);

            await timeout();

            expect(f.form.errors, {'async': true});
          }));

      group('events emissions', () {
        test('formControl should emit an event when resetting a form', () {
          final f = NgForm.withValidators([], []);
          final events = <ControlEvent<Object?>>[];

          f.form.events.listen(events.add);
          f.resetForm();

          expect(events.length, 4);
          expect(events[0], isA<TouchedChangeEvent>());
          expect(events[1], isA<ValueChangeEvent<Object?>>());
          expect(events[2], isA<StatusChangeEvent>());

          // The event that matters
          expect(events[3], isA<FormResetEvent>());
          expect(events[3].source, same(f.form));
        });

        test('formControl should emit an event when submitting a form', () {
          final f = NgForm.withValidators([], []);
          final events = <ControlEvent<Object?>>[];

          f.form.events.listen(events.add);
          f.onSubmit(null);

          expect(events.length, 1);
          expect(events[0], isA<FormSubmittedEvent>());
          expect(events[0].source, same(f.form));
        });
      });
    });

    group('FormGroupName', () {
      late FormGroup formModel;
      late FormGroupName controlGroupDir;

      setUp(() {
        formModel = FormGroup({'login': FormControl<Object?>(null)});

        final parent = FormGroupDirective.withValidators([], []);
        parent.form = FormGroup({'group': formModel});
        controlGroupDir = FormGroupName.withDependencies(parent, [], []);
        controlGroupDir.name = 'group';
      });

      test('should reexport control properties', () {
        expect(controlGroupDir.control, same(formModel));
        expect(controlGroupDir.value, same(formModel.value));
        expect(controlGroupDir.valid, formModel.valid);
        expect(controlGroupDir.invalid, formModel.invalid);
        expect(controlGroupDir.pending, formModel.pending);
        expect(controlGroupDir.errors, same(formModel.errors));
        expect(controlGroupDir.pristine, formModel.pristine);
        expect(controlGroupDir.dirty, formModel.dirty);
        expect(controlGroupDir.touched, formModel.touched);
        expect(controlGroupDir.untouched, formModel.untouched);
        expect(controlGroupDir.statusChanges, same(formModel.statusChanges));
        expect(controlGroupDir.status, formModel.status);
        expect(controlGroupDir.valueChanges, same(formModel.valueChanges));
        expect(controlGroupDir.disabled, formModel.disabled);
        expect(controlGroupDir.enabled, formModel.enabled);
      });

      test('should reexport control methods', () {
        expect(controlGroupDir.hasError('required'), formModel.hasError('required'));
        expect(controlGroupDir.getError('required'), formModel.getError('required'));

        formModel.setErrors({'required': true});
        expect(controlGroupDir.hasError('required'), formModel.hasError('required'));
        expect(controlGroupDir.getError('required'), formModel.getError('required'));
      });
    });

    group('FormArrayName', () {
      late FormArray<AbstractControl<Object?>> formModel;
      late FormArrayName formArrayDir;

      setUp(() {
        final parent = FormGroupDirective.withValidators([], []);
        formModel = FormArray<AbstractControl<Object?>>([FormControl('')]);
        parent.form = FormGroup({'array': formModel});
        formArrayDir = FormArrayName.withDependencies(parent, [], []);
        formArrayDir.name = 'array';
      });

      test('should reexport control properties', () {
        expect(formArrayDir.control, same(formModel));
        expect(formArrayDir.value, same(formModel.value));
        expect(formArrayDir.valid, formModel.valid);
        expect(formArrayDir.invalid, formModel.invalid);
        expect(formArrayDir.pending, formModel.pending);
        expect(formArrayDir.errors, same(formModel.errors));
        expect(formArrayDir.pristine, formModel.pristine);
        expect(formArrayDir.dirty, formModel.dirty);
        expect(formArrayDir.touched, formModel.touched);
        expect(formArrayDir.status, formModel.status);
        expect(formArrayDir.untouched, formModel.untouched);
        expect(formArrayDir.disabled, formModel.disabled);
        expect(formArrayDir.enabled, formModel.enabled);
      });

      test('should reexport control methods', () {
        expect(formArrayDir.hasError('required'), formModel.hasError('required'));
        expect(formArrayDir.getError('required'), formModel.getError('required'));

        formModel.setErrors({'required': true});
        expect(formArrayDir.hasError('required'), formModel.hasError('required'));
        expect(formArrayDir.getError('required'), formModel.getError('required'));
      });
    });

    group('FormControlDirective', () {
      late FormControlDirective controlDir;
      late FormControl<Object?> control;
      void checkProperties(FormControl<Object?> control) {
        expect(controlDir.control, same(control));
        expect(controlDir.value, control.value);
        expect(controlDir.valid, control.valid);
        expect(controlDir.invalid, control.invalid);
        expect(controlDir.pending, control.pending);
        expect(controlDir.errors, same(control.errors));
        expect(controlDir.pristine, control.pristine);
        expect(controlDir.dirty, control.dirty);
        expect(controlDir.touched, control.touched);
        expect(controlDir.untouched, control.untouched);
        expect(controlDir.statusChanges, same(control.statusChanges));
        expect(controlDir.status, control.status);
        expect(controlDir.valueChanges, same(control.valueChanges));
        expect(controlDir.disabled, control.disabled);
        expect(controlDir.enabled, control.enabled);
      }

      setUp(() {
        controlDir = FormControlDirective.withDependencies(
          validators: [Validators.required],
          asyncValidators: [],
          valueAccessors: [defaultAccessor],
        );
        controlDir.valueAccessor = DummyControlValueAccessor();

        control = FormControl<Object?>(null);
        controlDir.form = control;
      });

      test('should reexport control properties', () {
        checkProperties(control);
      });

      test('should reexport control methods', () {
        expect(controlDir.hasError('required'), control.hasError('required'));
        expect(controlDir.getError('required'), control.getError('required'));

        control.setErrors({'required': true});
        expect(controlDir.hasError('required'), control.hasError('required'));
        expect(controlDir.getError('required'), control.getError('required'));
      });

      test('should reexport new control properties', () {
        final newControl = FormControl<Object?>(null);
        controlDir.form = newControl;
        controlDir.ngOnChanges({'form': SimpleChange(control, newControl, false)});

        checkProperties(newControl);
      });

      test('should set up validator', () {
        expect(control.valid, isTrue);

        // this will add the required validator and recalculate the validity
        controlDir.ngOnChanges({'form': SimpleChange(null, control, false)});

        expect(control.valid, isFalse);
      });
    });

    group('NgModel', () {
      late NgModel ngModel;
      late FormControl<Object?> control;

      setUp(() {
        ngModel = NgModel.withDependencies(
          validators: [Validators.required],
          asyncValidators: [asyncValidator('expected')],
          valueAccessors: [defaultAccessor],
        );
        ngModel.valueAccessor = DummyControlValueAccessor();
        control = ngModel.control;
      });

      test('should reexport control properties', () {
        expect(ngModel.control, same(control));
        expect(ngModel.value, control.value);
        expect(ngModel.valid, control.valid);
        expect(ngModel.invalid, control.invalid);
        expect(ngModel.pending, control.pending);
        expect(ngModel.errors, same(control.errors));
        expect(ngModel.pristine, control.pristine);
        expect(ngModel.dirty, control.dirty);
        expect(ngModel.touched, control.touched);
        expect(ngModel.untouched, control.untouched);
        expect(ngModel.statusChanges, same(control.statusChanges));
        expect(ngModel.status, control.status);
        expect(ngModel.valueChanges, same(control.valueChanges));
        expect(ngModel.disabled, control.disabled);
        expect(ngModel.enabled, control.enabled);
      });

      test('should reexport control methods', () {
        expect(ngModel.hasError('required'), control.hasError('required'));
        expect(ngModel.getError('required'), control.getError('required'));

        control.setErrors({'required': true});
        expect(ngModel.hasError('required'), control.hasError('required'));
        expect(ngModel.getError('required'), control.getError('required'));
      });

      test('should throw when no value accessor with named control', () {
        final namedDir = NgModel.withDependencies();
        namedDir.name = 'one';

        expect(
            () => namedDir.ngOnChanges({}),
            throwsA(predicate((e) => RegExp(r"NG01203: No value accessor for form control name: 'one'\. "
                    r'Find more at https:\/\/(?:next\.)?angular\.dev\/errors\/NG01203')
                .hasMatch('$e'))));
      });

      test('should throw when no value accessor with unnamed control', () {
        final unnamedDir = NgModel.withDependencies();

        expect(
            () => unnamedDir.ngOnChanges({}),
            throwsA(predicate((e) => RegExp(r'NG01203: No value accessor for form control unspecified name '
                    r'attribute\. Find more at https:\/\/(?:next\.)?angular\.dev\/errors\/NG01203')
                .hasMatch('$e'))));
      });

      test('should set up validator', () => autoTick(() async {
            // this will add the required validator and recalculate the validity
            ngModel.ngOnChanges({});
            await timeout();

            expect(ngModel.control.errors, {'required': true});

            ngModel.control.setValue('someValue');
            await timeout();

            expect(ngModel.control.errors, {'async': true});
          }));

      test('should mark as disabled properly', () => autoTick(() async {
            // Angular's `undefined` → null.
            ngModel.ngOnChanges({'isDisabled': SimpleChange('', null, false)});
            await timeout();
            expect(ngModel.control.disabled, isFalse);

            ngModel.ngOnChanges({'isDisabled': SimpleChange('', null, false)});
            await timeout();
            expect(ngModel.control.disabled, isFalse);

            ngModel.ngOnChanges({'isDisabled': SimpleChange('', false, false)});
            await timeout();
            expect(ngModel.control.disabled, isFalse);

            ngModel.ngOnChanges({'isDisabled': SimpleChange('', 'false', false)});
            await timeout();
            expect(ngModel.control.disabled, isFalse);

            ngModel.ngOnChanges({'isDisabled': SimpleChange('', 0, false)});
            await timeout();
            expect(ngModel.control.disabled, isFalse);

            ngModel.ngOnChanges({'isDisabled': SimpleChange(null, '', false)});
            await timeout();
            expect(ngModel.control.disabled, isTrue);

            ngModel.ngOnChanges({'isDisabled': SimpleChange(null, 'true', false)});
            await timeout();
            expect(ngModel.control.disabled, isTrue);

            ngModel.ngOnChanges({'isDisabled': SimpleChange(null, true, false)});
            await timeout();
            expect(ngModel.control.disabled, isTrue);

            ngModel.ngOnChanges({'isDisabled': SimpleChange(null, 'anything else', false)});
            await timeout();
            expect(ngModel.control.disabled, isTrue);
          }));
    });

    group('FormControlName', () {
      late FormControl<Object?> formModel;
      late FormControlName controlNameDir;

      setUp(() {
        formModel = FormControl<Object?>('name');

        final parent = FormGroupDirective.withValidators([], []);
        parent.form = FormGroup({'name': formModel});
        controlNameDir =
            FormControlName.withDependencies(parent: parent, validators: [], asyncValidators: [], valueAccessors: [
          defaultAccessor,
        ]);
        controlNameDir.name = 'name';
        controlNameDir.setupWithForm(formModel);
      });

      test('should reexport control properties', () {
        expect(controlNameDir.control, same(formModel));
        expect(controlNameDir.value, formModel.value);
        expect(controlNameDir.valid, formModel.valid);
        expect(controlNameDir.invalid, formModel.invalid);
        expect(controlNameDir.pending, formModel.pending);
        expect(controlNameDir.errors, same(formModel.errors));
        expect(controlNameDir.pristine, formModel.pristine);
        expect(controlNameDir.dirty, formModel.dirty);
        expect(controlNameDir.touched, formModel.touched);
        expect(controlNameDir.untouched, formModel.untouched);
        expect(controlNameDir.statusChanges, same(formModel.statusChanges));
        expect(controlNameDir.status, formModel.status);
        expect(controlNameDir.valueChanges, same(formModel.valueChanges));
        expect(controlNameDir.disabled, formModel.disabled);
        expect(controlNameDir.enabled, formModel.enabled);
      });

      test('should reexport control methods', () {
        expect(controlNameDir.hasError('required'), formModel.hasError('required'));
        expect(controlNameDir.getError('required'), formModel.getError('required'));

        formModel.setErrors({'required': true});
        expect(controlNameDir.hasError('required'), formModel.hasError('required'));
        expect(controlNameDir.getError('required'), formModel.getError('required'));
      });
    });
  });
}
