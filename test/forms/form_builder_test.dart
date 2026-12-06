// Port of angular/packages/forms/test/form_builder_spec.ts.
//
// Mapping notes:
// * Boxed `{value, disabled}` → [FormControlState].
// * `b.control(undefined)` → `b.control(null)` (Dart has no `undefined`).
// * Plain-object options (`{updateOn: 'blur'}`) → Dart maps with the same
//   keys (accepted by FormBuilder like Angular's object literals).
// * RxJS `of(x)` → `Stream.value(x)` (asynchronous in Dart).
// * TestBed component injection → a root environment injector, after the
//   generated `ngxInit` of `form_builder.ngx.dart` registered the
//   `providedIn: 'root'` builders (what a compiled component importing forms
//   does before it is created).
import 'dart:async';

import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/forms/form_builder.ngx.dart' as form_builder_ngx;
import 'package:test/test.dart';

ValidationErrors? syncValidator(AbstractControl<Object?> c) => null;

Future<ValidationErrors?> asyncValidator(AbstractControl<Object?> c) => Future<ValidationErrors?>.value(null);

void typedFn(FormBuilder fb) {}

void untypedFn(UntypedFormBuilder fb) {}

void main() {
  group('Form Builder', () {
    late FormBuilder b;

    setUp(() {
      b = FormBuilder();
    });

    test('should create controls from a value', () {
      final g = b.group({'login': 'some value'});

      expect(g.controls['login']!.value, 'some value');
    });

    test('should create controls from a boxed value', () {
      final g = b.group({'login': const FormControlState('some value', disabled: true)});

      expect(g.controls['login']!.value, 'some value');
      expect(g.controls['login']!.disabled, true);
    });

    test('should create controls from an array', () {
      final g = b.group({
        'login': ['some value'],
        'password': ['some value', syncValidator, asyncValidator],
      });

      expect(g.controls['login']!.value, 'some value');
      expect(g.controls['password']!.value, 'some value');
      expect(g.controls['password']!.validator, same(syncValidator));
      expect(g.controls['password']!.asyncValidator, same(asyncValidator));
    });

    test('should use controls whose form state is a primitive value', () {
      final g = b.group({'login': b.control('some value', syncValidator, asyncValidator)});

      expect(g.controls['login']!.value, 'some value');
      expect(g.controls['login']!.validator, same(syncValidator));
      expect(g.controls['login']!.asyncValidator, same(asyncValidator));
    });

    test('should create controls from FormStates', () {
      final c = b.control(const FormControlState('one', disabled: false));
      expect(c.value, 'one');
      c.reset();
      expect(c.value, null);
    });

    test('should work on a directly constructed FormBuilder object', () {
      final g = b.group({'login': 'some value'});
      expect(g.controls['login']!.value, 'some value');
    });

    group('should create control records', () {
      test('from simple values', () {
        final a = b.record({'a': 'one', 'b': 'two'});
        expect(a.value, {'a': 'one', 'b': 'two'});
      });

      test('from boxed values', () {
        final a = b.record({'a': 'one', 'b': const FormControlState('two', disabled: true)});
        expect(a.value, {'a': 'one'});
        a.get('b')?.enable();
        expect(a.value, {'a': 'one', 'b': 'two'});
      });

      test('from an array', () {
        final a = b.record({
          'a': ['one']
        });
        expect(a.value, {'a': 'one'});
      });

      test('from controls whose form state is a primitive value', () {
        final record = b.record({'login': b.control('some value', syncValidator, asyncValidator)});

        expect(record.controls['login']!.value, 'some value');
        expect(record.controls['login']!.validator, same(syncValidator));
        expect(record.controls['login']!.asyncValidator, same(asyncValidator));
      });
    });

    test('should create homogeneous control arrays', () {
      final a = b.array(['one', 'two', 'three']);
      expect(a.value, ['one', 'two', 'three']);
    });

    test('should create control arrays with FormStates and ControlConfigs', () {
      final a = b.array(['one', 'two', const FormControlState('three', disabled: false)]);
      expect(a.value, ['one', 'two', 'three']);
    });

    test('should create control arrays with ControlConfigs', () {
      final a = b.array([
        ['one', syncValidator, asyncValidator]
      ]);
      expect(a.value, ['one']);
      expect(a.controls[0].validator, same(syncValidator));
      expect(a.controls[0].asyncValidator, same(asyncValidator));
    });

    test('should create nested control arrays with ControlConfigs', () {
      final a = b.array([
        'one',
        ['two', syncValidator, asyncValidator]
      ]);
      expect(a.value, ['one', 'two']);
      expect(a.controls[1].validator, same(syncValidator));
      expect(a.controls[1].asyncValidator, same(asyncValidator));
    });

    test('should create control arrays with AbstractControls', () {
      final ctrl = b.control('one');
      final a = b.array([ctrl], syncValidator, asyncValidator);
      expect(a.value, ['one']);
      expect(a.validator, same(syncValidator));
      expect(a.asyncValidator, same(asyncValidator));
    });

    test('should create control arrays with mixed value representations', () {
      final a = b.array([
        'one',
        ['two', syncValidator, asyncValidator],
        const FormControlState('three', disabled: false),
        [const FormControlState('four', disabled: false), syncValidator, asyncValidator],
        ['five'],
        b.control('six'),
        b.control(const FormControlState('seven', disabled: false)),
      ]);
      expect(a.value, ['one', 'two', 'three', 'four', 'five', 'six', 'seven']);
    });

    test('should support controls with no validators and whose form state is null', () {
      final g = b.group({'login': b.control(null)});
      expect(g.controls['login']!.value, isNull);
      expect(g.controls['login']!.validator, isNull);
      expect(g.controls['login']!.asyncValidator, isNull);
    });

    test('should support controls with validators and whose form state is null', () {
      final g = b.group({'login': b.control(null, syncValidator, asyncValidator)});
      expect(g.controls['login']!.value, isNull);
      expect(g.controls['login']!.validator, same(syncValidator));
      expect(g.controls['login']!.asyncValidator, same(asyncValidator));
    });

    test('should support controls with validators that are later modified', () {
      final g = b.group({'login': b.control(null, syncValidator, asyncValidator)});
      expect(g.controls['login']!.value, isNull);
      expect(g.controls['login']!.validator, same(syncValidator));
      expect(g.controls['login']!.asyncValidator, same(asyncValidator));
      g.controls['login']!.addValidators(Validators.required);
      expect(g.controls['login']!.hasValidator(Validators.required), true);
      g.controls['login']!.removeValidators(Validators.required);
      expect(g.controls['login']!.hasValidator(Validators.required), false);
    });

    // `undefined` form state → null in Dart.
    test('should support controls with no validators and whose form state is undefined', () {
      final g = b.group({'login': b.control(null)});
      expect(g.controls['login']!.value, isNull);
      expect(g.controls['login']!.validator, isNull);
      expect(g.controls['login']!.asyncValidator, isNull);
    });

    test('should support controls with validators and whose form state is undefined', () {
      final g = b.group({'login': b.control(null, syncValidator, asyncValidator)});
      expect(g.controls['login']!.value, isNull);
      expect(g.controls['login']!.validator, same(syncValidator));
      expect(g.controls['login']!.asyncValidator, same(asyncValidator));
    });

    test('should create groups with a custom validator', () {
      final g = b.group(
        {'login': 'some value'},
        {'validator': syncValidator, 'asyncValidator': asyncValidator},
      );

      expect(g.validator, same(syncValidator));
      expect(g.asyncValidator, same(asyncValidator));
    });

    test('should create groups with null options', () {
      final g = b.group({'login': 'some value'}, null);

      expect(g.validator, isNull);
      expect(g.asyncValidator, isNull);
    });

    // The "right typings" half of this spec is a TypeScript compile-time
    // check; the runtime behaviour is ported.
    test('should create groups with shorthand parameters and with right typings', () {
      final form = b.group({
        'shorthand': [3, Validators.required],
        'shorthand2': [
          5,
          {'validators': Validators.required}
        ],
      });

      expect(form.get('shorthand')?.value, 3);
      expect((form.get('shorthand2')!.value as int? ?? 0) + 0, 5);

      final form2 = b.group({
        'shorthand2': [
          5,
          {'updateOn': 'blur'}
        ],
      });
      expect((form2.get('shorthand2')!.value as int? ?? 0) + 0, 5);
    });

    test('should create control arrays', () {
      final c = b.control('three');
      final e = b.control(null);
      final f = b.control(null); // `undefined` in Angular.
      final a = b.array(
        [
          'one',
          ['two', syncValidator],
          c,
          b.array(['four']),
          e,
          f
        ],
        syncValidator,
        asyncValidator,
      );

      expect(a.value, [
        'one',
        'two',
        'three',
        ['four'],
        null,
        null
      ]);
      expect(a.validator, same(syncValidator));
      expect(a.asyncValidator, same(asyncValidator));
    });

    test('should create control arrays with multiple async validators', () async {
      Stream<ValidationErrors?> asyncValidator1(AbstractControl<Object?> c) => Stream.value({'async1': true});
      Stream<ValidationErrors?> asyncValidator2(AbstractControl<Object?> c) => Stream.value({'async2': true});

      final a = b.array(['one', 'two'], null, [asyncValidator1, asyncValidator2]);
      expect(a.value, ['one', 'two']);

      await pumpEventQueue();

      expect(a.errors, {'async1': true, 'async2': true});
    });

    test('should create control arrays with multiple sync validators', () {
      ValidationErrors? syncValidator1(AbstractControl<Object?> c) => {'sync1': true};
      ValidationErrors? syncValidator2(AbstractControl<Object?> c) => {'sync2': true};

      final a = b.array(['one', 'two'], [syncValidator1, syncValidator2]);
      expect(a.value, ['one', 'two']);
      expect(a.errors, {'sync1': true, 'sync2': true});
    });

    // Adapted: Angular injects the builder into a TestBed component
    // (ReactiveFormsModule); here it is resolved from a root environment
    // injector. The TypeScript value-type assertions are expressed through
    // the explicit type argument.
    test('should be injectable', () async {
      form_builder_ngx.ngxInit();
      final injector = EnvironmentInjector(const [], Injector.nullInjector, scopes: const {'root'});
      final fb = injector.get<FormBuilder>(FormBuilder);

      expect(fb, isA<FormBuilder>());

      final FormControl<String?> fc = fb.control<String?>('foo');
      fc.reset();
      expect(fc.value, null);
    });

    test('should be injectable as NonNullableFormBuilder', () async {
      form_builder_ngx.ngxInit();
      final injector = EnvironmentInjector(const [], Injector.nullInjector, scopes: const {'root'});
      final fb = injector.get<NonNullableFormBuilder>(NonNullableFormBuilder);

      expect(fb, isA<FormBuilder>());

      final FormControl<String> fc = fb.control<String>('foo');
      fc.reset();
      expect(fc.value, 'foo');
    });

    group('updateOn', () {
      test('should default to on change', () {
        final c = b.control('');
        expect(c.updateOn, FormHooks.change);
      });

      test('should default to on change with an options obj', () {
        final c = b.control('', {'validators': Validators.required});
        expect(c.updateOn, FormHooks.change);
      });

      test('should set updateOn when updating on blur', () {
        final c = b.control('', {'updateOn': 'blur'});
        expect(c.updateOn, FormHooks.blur);
      });

      group('in groups and arrays', () {
        test('should default to group updateOn when not set in control', () {
          final g = b.group({'one': b.control(''), 'two': b.control('')}, {'updateOn': 'blur'});

          expect(g.get('one')!.updateOn, FormHooks.blur);
          expect(g.get('two')!.updateOn, FormHooks.blur);
        });

        test('should default to array updateOn when not set in control', () {
          final a = b.array([b.control(''), b.control('')], {'updateOn': 'blur'});

          expect(a.get([0])!.updateOn, FormHooks.blur);
          expect(a.get([1])!.updateOn, FormHooks.blur);
        });

        test('should set updateOn with nested groups', () {
          final g = b.group(
            {
              'group': b.group({'one': b.control(''), 'two': b.control('')}),
            },
            {'updateOn': 'blur'},
          );

          expect(g.get('group.one')!.updateOn, FormHooks.blur);
          expect(g.get('group.two')!.updateOn, FormHooks.blur);
          expect(g.get('group')!.updateOn, FormHooks.blur);
        });

        test('should set updateOn with nested arrays', () {
          final g = b.group(
            {
              'arr': b.array([b.control(''), b.control('')]),
            },
            {'updateOn': 'blur'},
          );

          expect(g.get(['arr', 0])!.updateOn, FormHooks.blur);
          expect(g.get(['arr', 1])!.updateOn, FormHooks.blur);
          expect(g.get('arr')!.updateOn, FormHooks.blur);
        });

        test('should allow control updateOn to override group updateOn', () {
          final g = b.group(
            {
              'one': b.control('', {'updateOn': 'change'}),
              'two': b.control('')
            },
            {'updateOn': 'blur'},
          );

          expect(g.get('one')!.updateOn, FormHooks.change);
          expect(g.get('two')!.updateOn, FormHooks.blur);
        });

        test('should set updateOn with complex setup', () {
          final g = b.group({
            'group': b.group(
              {
                'one': b.control('', {'updateOn': 'change'}),
                'two': b.control('')
              },
              {'updateOn': 'blur'},
            ),
            'groupTwo': b.group({'one': b.control('')}, {'updateOn': 'submit'}),
            'three': b.control(''),
          });

          expect(g.get('group.one')!.updateOn, FormHooks.change);
          expect(g.get('group.two')!.updateOn, FormHooks.blur);
          expect(g.get('groupTwo.one')!.updateOn, FormHooks.submit);
          expect(g.get('three')!.updateOn, FormHooks.change);
        });
      });
    });
  });

  group('UntypedFormBuilder', () {
    final ufb = UntypedFormBuilder();

    test('can be provided where a FormBuilder is expected and vice versa', () {
      typedFn(ufb);
      // Not ported: `untypedFn(fb)`. TypeScript's structural typing lets a
      // FormBuilder stand in for an UntypedFormBuilder; Dart's nominal
      // subclass `UntypedFormBuilder extends FormBuilder` only allows the
      // first direction.
    });
  });
}
