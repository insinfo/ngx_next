// Port of angular/packages/forms/signals/test/node/compat/
// extract_value.spec.ts.
import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:test/test.dart';

import '../test_util.dart';

void main() {
  group('extractValue', () {
    late EnvironmentInjector injector;
    FormOptions<Never> o() => FormOptions<Never>(injector: injector);

    setUp(() {
      injector = newInjector();
    });

    test('should extract a primitive value', () {
      final f = form(signal(123), null, o());
      expect(extractValue(f), 123);
    });

    test('should extract an object with primitives', () {
      final model = <String, Object?>{'a': 1, 'b': 'two'};
      final f = form(signal(model), null, o());
      expect(extractValue(f), model);
    });

    test('should extract nested objects and arrays', () {
      final model = <String, Object?>{
        'nested': {
          'array': [1, 2, 3],
        },
        'other': 'value',
      };
      final f = form(signal(model), null, o());
      expect(extractValue(f), model);
    });

    test('should unwrap AbstractControl in compatForm', () {
      final lastNameControl = FormControl<String?>('Doe');
      final model = <String, Object?>{'firstName': 'John', 'lastName': lastNameControl};
      final f = compatForm(signal(model), null, o());

      expect(extractValue(f), {'firstName': 'John', 'lastName': 'Doe'});

      lastNameControl.setValue('Smith');
      expect(extractValue(f), {'firstName': 'John', 'lastName': 'Smith'});
    });

    test('should notify reactive consumers when AbstractControl value changes', () {
      final formGroup = FormGroup({
        'firstName': FormControl<String?>('Max'),
        'lastName': FormControl<String?>('Maxer'),
      });
      final f = compatForm(signal(formGroup), null, o());
      final unwrapped = computed(() => extractValue(f));

      var runs = 0;
      Object? latest;
      final ref = effect((_) {
        runs++;
        latest = unwrapped();
      }, manualCleanup: true);
      addTearDown(ref.destroy);

      tick();
      expect(runs, 1);
      expect(latest, {'firstName': 'Max', 'lastName': 'Maxer'});

      formGroup.get('lastName')?.setValue('NotMaxer');
      tick();
      expect(runs, 2);
      expect(latest, {'firstName': 'Max', 'lastName': 'NotMaxer'});
    });

    test('should unwrap nested FormGroup in compatForm', () {
      final group = FormGroup({'inner': FormControl<String?>('value')});
      final model = <String, Object?>{'group': group};
      final f = compatForm(signal(model), null, o());

      expect(extractValue(f), {
        'group': {'inner': 'value'},
      });

      group.get('inner')!.setValue('changed');
      expect(extractValue(f), {
        'group': {'inner': 'changed'},
      });
    });

    test('should filter by enabled: true', () {
      final model = <String, Object?>{'a': 1, 'b': 2};
      final f = form(signal(model), (p) => disabled(p['b']), o());
      expect(extractValue(f, const ExtractFilter(enabled: true)), {'a': 1});
    });

    test('should filter by dirty: true', () {
      final model = <String, Object?>{
        'a': 1,
        'b': 2,
        'c': [1, 2],
      };
      final f = form(signal(model), null, o());

      expect(extractValue(f, const ExtractFilter(dirty: true)), isNull);

      f['a']().markAsDirty();
      f['c'][1]().markAsDirty();

      expect(extractValue(f, const ExtractFilter(dirty: true)), {
        'a': 1,
        'c': [null, 2],
      });
    });

    group('filtering by touched (upward propagation)', () {
      test('should drop the entire container if `touched: true` and all children are untouched', () {
        final f = form(signal(<String, Object?>{'a': 1, 'b': 2}), null, o());
        f().markAsTouched(skipDescendants: true);
        expect(extractValue(f, const ExtractFilter(touched: true)), isNull);
      });

      test('should include only touched children if `touched: true`', () {
        final f = form(signal(<String, Object?>{'a': 1, 'b': 2}), null, o());
        f['a']().markAsTouched();
        expect(extractValue(f, const ExtractFilter(touched: true)), {'a': 1});
      });

      test('should traverse into touched containers if `touched: false`', () {
        final f = form(signal(<String, Object?>{'a': 1, 'b': 2}), null, o());
        f['a']().markAsTouched();
        expect(extractValue(f, const ExtractFilter(touched: false)), {'b': 2});
      });

      test('should drop container if `touched: false` and all children are touched', () {
        final f = form(signal(<String, Object?>{'a': 1, 'b': 2}), null, o());
        f['a']().markAsTouched();
        f['b']().markAsTouched();
        // Parent fails filter. All children fail filter.
        expect(extractValue(f, const ExtractFilter(touched: false)), isNull);
      });
    });

    test('should return undefined if the root is filtered out', () {
      final f = form(signal(123), (p) => disabled(p), o());
      expect(extractValue(f, const ExtractFilter(enabled: true)), isNull);
      expect(extractValue(f, const ExtractFilter(enabled: false)), 123);
    });

    test('should handle combined filters (Intersection)', () {
      final f = form(signal(<String, Object?>{'a': 1, 'b': 2, 'c': 3}), (p) => disabled(p['c']), o());
      f['a']().markAsDirty();
      // f.b is enabled but pristine; f.c is disabled and pristine.
      expect(extractValue(f, const ExtractFilter(enabled: true, dirty: true)), {'a': 1});
    });

    group('filtering by enabled (downward propagation)', () {
      test('should drop the entire container if `enabled: true` and all children are disabled', () {
        // Disabling children does NOT disable the parent: it matches
        // `enabled: true`, but has no enabled leaf field.
        final f = form(signal(<String, Object?>{'a': 1, 'b': 2}), (p) {
          disabled(p['a']);
          disabled(p['b']);
        }, o());
        expect(extractValue(f, const ExtractFilter(enabled: true)), isNull);
      });

      test('should traverse into enabled containers if `enabled: false`', () {
        final f = form(signal(<String, Object?>{'a': 1, 'b': 2}), (p) => disabled(p['b']), o());
        expect(extractValue(f, const ExtractFilter(enabled: false)), {'b': 2});
      });

      test('should drop the entire container if `enabled: false` and all children are enabled', () {
        final f = form(signal(<String, Object?>{'a': 1, 'b': 2}), null, o());
        expect(extractValue(f, const ExtractFilter(enabled: false)), isNull);
      });

      test('should preserve array positions when filtering', () {
        final model = <String, Object?>{
          'items': [1, 2, 3, 4],
        };
        final f = form(signal(model), (p) {
          applyEach<int>(p['items'], (item) {
            disabled(item, when: (ctx) => ctx.value() == 2 || ctx.value() == 4);
          });
        }, o());
        expect(extractValue(f, const ExtractFilter(enabled: true)), {
          'items': [1, null, 3, null],
        });
      });

      test('should keep undefined regardless of the position', () {
        final model = <String, Object?>{
          'items': [10, 20, 30, 40],
        };
        final f = form(signal(model), (p) {
          applyEach<int>(p['items'], (item) {
            disabled(item, when: (ctx) => ctx.value() != 30);
          });
        }, o());
        expect(extractValue(f, const ExtractFilter(enabled: true)), {
          'items': [null, null, 30, null],
        });
      });

      test('should handle enabled: false filter', () {
        final model = <String, Object?>{'value': 1};
        final f = form(signal(model), (p) => disabled(p), o());
        expect(extractValue(f, const ExtractFilter(enabled: false)), model);
      });
    });

    test('should handle hybrid deep nesting', () {
      runInInjectionContext(injector, () {
        final sfc = SignalFormControl<String>('sfc-value');
        final group = FormGroup({'inner': sfc});
        final model = <String, Object?>{
          'wrapper': {'group': group},
        };
        final f = compatForm(signal(model), null, o());
        expect(extractValue(f), {
          'wrapper': {
            'group': {'inner': 'sfc-value'},
          },
        });
      });
    });
  });
}
