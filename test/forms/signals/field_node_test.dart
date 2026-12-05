// Port of angular/packages/forms/signals/test/node/field_node.spec.ts.
// Type-level checks (`infers built-in error types from getError`) have no
// runtime equivalent and are omitted.
import 'dart:async';

import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/forms/signals/schema/schema.dart' show SchemaImpl;
import 'package:ngx_next/src/forms/signals/signals.dart';
import 'package:test/test.dart';

import 'test_util.dart';

void main() {
  group('FieldNode', () {
    test('can get a child of a key that exists', () {
      final f = form(signal<Map<String, Object?>>({'a': 1, 'b': 2}), null, opts());
      expect(f.childOrNull('a'), isNotNull);
      expect(f['a']().value(), 1);
    });

    group('instances', () {
      test('should get the same instance when asking for a child multiple times', () {
        final f = form(signal<Map<String, Object?>>({'a': 1, 'b': 2}), null, opts());
        final child = f['a'];
        expect(identical(f['a'], child), isTrue);
      });

      test('should get the same instance when asking for a child multiple times (after update)', () {
        final value = signal<Map<String, Object?>>({'a': 1, 'b': 2});
        final f = form(value, null, opts());
        final child = f['a'];
        value.set({'a': 3});
        expect(identical(f['a'], child), isTrue);
      });
    });

    test('cannot get a child of a key that does not exist', () {
      final f = form(signal<Map<String, Object?>>({'a': 1, 'b': 2}), null, opts());
      expect(f.childOrNull('c'), isNull);
    });

    test('can get a child inside of a computed', () {
      final f = form(signal<Map<String, Object?>>({'a': 1, 'b': 2}), null, opts());
      final childA = computed(() => f.childOrNull('a'));
      expect(childA(), isNotNull);
    });

    group('resetting', () {
      test('can be reset with a value', () {
        final model = signal<Map<String, Object?>>({'a': 1, 'b': 2});
        final f = form(model, null, opts());
        f['a']().markAsDirty();
        f['a']().markAsTouched();
        f().reset({'a': 5, 'b': 8});
        expect(f['a']().value(), 5);
        expect(f['a']().dirty(), false);
        expect(f['a']().touched(), false);
      });

      test('can be reset without a value', () {
        final model = signal<Map<String, Object?>>({'a': 1, 'b': 2});
        final f = form(model, null, opts());
        f().reset();
        expect(f['a']().value(), 1);
      });

      test('can reset with empty string', () {
        final f = form(signal('hello'), null, opts());
        f().reset('');
        expect(f().value(), '');
      });

      test('can reset with false', () {
        final f = form(signal(true), null, opts());
        f().reset(false);
        expect(f().value(), false);
      });

      test('can reset with null', () {
        final f = form(signal<String?>('hello'), null, opts());
        f().reset(null);
        expect(f().value(), isNull);
      });

      test('can reset with 0', () {
        final f = form(signal<num>(5), null, opts());
        f().reset(0);
        expect(f().value(), 0);
      });

      test('can reset with NaN', () {
        final f = form(signal<num>(5), null, opts());
        f().reset(double.nan);
        expect(f().value().isNaN, isTrue);
      });
    });

    group('fieldTree', () {
      test('root', () {
        final f = form(signal(''), null, opts());
        expect(identical(f().fieldTree, f), isTrue);
      });
      test('child', () {
        final f = form(signal<Map<String, Object?>>({'a': 1, 'b': 2}), null, opts());
        expect(identical(f['a']().fieldTree, f['a']), isTrue);
      });
      test('array item', () {
        final f = form(signal([1, 2, 3]), null, opts());
        expect(identical(f[0]().fieldTree, f[0]), isTrue);
      });
    });

    group('dirty', () {
      Map<String, Object?> ab() => {'a': 1, 'b': 2};

      test('is not dirty initially', () {
        final f = form(signal(ab()), null, opts());
        expect(f().dirty(), false);
        expect(f['a']().dirty(), false);
      });

      test('can be marked as dirty', () {
        final f = form(signal(ab()), null, opts());
        f().markAsDirty();
        expect(f().dirty(), true);
      });

      test('can be reset', () {
        final f = form(signal(ab()), null, opts());
        f().markAsDirty();
        expect(f().dirty(), true);
        f().reset();
        expect(f().dirty(), false);
      });

      test('propagates from the children', () {
        final f = form(signal(ab()), null, opts());
        f['a']().markAsDirty();
        expect(f().dirty(), true);
      });

      test('does not propagate down', () {
        final f = form(signal(ab()), null, opts());
        f().markAsDirty();
        expect(f['a']().dirty(), false);
      });

      test('does not consider children that get removed', () {
        final value = signal(ab());
        final f = form(value, null, opts());
        f['b']().markAsDirty();
        expect(f().dirty(), true);
        value.set({'a': 2});
        expect(f().dirty(), false);
        expect(f.childOrNull('b'), isNull);
      });

      test('should not be marked as dirty when is readonly', () {
        final f = form(signal(ab()), (p) => readonly(p), opts());
        f().markAsDirty();
        expect(f().dirty(), false);
      });

      test('should not be marked as dirty when is disabled', () {
        final f = form(signal(ab()), (p) => disabled(p), opts());
        f().markAsDirty();
        expect(f().dirty(), false);
      });

      test('should not be marked as dirty when is hidden', () {
        final f = form(signal(ab()), (p) => hidden(p, when: (_) => true), opts());
        f().markAsDirty();
        expect(f().dirty(), false);
      });

      test('should become pristine when field becomes non-interactive after being marked dirty', () {
        final isReadonly = signal(false);
        final f = form(signal(ab()), (p) => readonly(p, when: (_) => isReadonly()), opts());
        expect(f().readonly(), false);
        expect(f().dirty(), false);
        f().markAsDirty();
        expect(f().dirty(), true);
        isReadonly.set(true);
        expect(f().readonly(), true);
        expect(f().dirty(), false);
        isReadonly.set(false);
        expect(f().readonly(), false);
        expect(f().dirty(), true);
      });
    });

    group('touched', () {
      Map<String, Object?> ab() => {'a': 1, 'b': 2};

      test('is untouched initially', () {
        final f = form(signal(ab()), null, opts());
        expect(f().touched(), false);
      });

      test('can be marked as touched', () {
        final f = form(signal(ab()), null, opts());
        f().markAsTouched();
        expect(f().touched(), true);
      });

      test('propagates from the children', () {
        final f = form(signal(ab()), null, opts());
        f['a']().markAsTouched();
        expect(f().touched(), true);
      });

      test('propagates down by default', () {
        final f = form(signal(ab()), null, opts());
        f().markAsTouched();
        expect(f().touched(), true);
        expect(f['a']().touched(), true);
        expect(f['b']().touched(), true);
      });

      test('does not propagate down when skipDescendants is true', () {
        final f = form(signal(ab()), null, opts());
        f().markAsTouched(skipDescendants: true);
        expect(f().touched(), true);
        expect(f['a']().touched(), false);
      });

      test('does not consider children that get removed', () {
        final value = signal(ab());
        final f = form(value, null, opts());
        f['b']().markAsTouched();
        expect(f().touched(), true);
        value.set({'a': 2});
        expect(f().touched(), false);
        expect(f.childOrNull('b'), isNull);
      });

      test('can be reset', () {
        final f = form(signal(ab()), null, opts());
        f().markAsTouched();
        f().reset();
        expect(f().touched(), false);
      });

      test('reset should not track model changes', () {
        final f = form(signal(''), null, opts());
        var calls = 0;
        final ref = effect((_) {
          calls++;
          f().reset();
        }, manualCleanup: true);
        tick();
        expect(calls, 1);
        f().value.set('hi');
        tick();
        expect(calls, 1);
        ref.destroy();
      });

      test('should not be marked as touched when is readonly', () {
        final f = form(signal(ab()), (p) => readonly(p), opts());
        f().markAsTouched();
        expect(f().touched(), false);
      });

      test('should not be marked as touched when is disabled', () {
        final f = form(signal(ab()), (p) => disabled(p), opts());
        f().markAsTouched();
        expect(f().touched(), false);
      });

      test('should not be marked as touched when is hidden', () {
        final f = form(signal(ab()), (p) => hidden(p, when: (_) => true), opts());
        f().markAsTouched();
        expect(f().touched(), false);
      });

      test('should become untouched when field becomes non-interactive after being marked touched', () {
        final isHidden = signal(false);
        final f = form(signal(ab()), (p) => hidden(p, when: (_) => isHidden()), opts());
        f().markAsTouched();
        expect(f().touched(), true);
        isHidden.set(true);
        expect(f().hidden(), true);
        expect(f().touched(), false);
        isHidden.set(false);
        expect(f().touched(), true);
      });

      test('should flush pending control value sync on touch', () {
        final product = <String, Object?>{'id': 'a', 'name': 'a', 'displayName': 'A', 'imgUrl': 'https://a.png'};
        final myForm = form(signal(product), (p) {
          debounce(p['name'], (FieldContext<Object?> ctx, FormAbortSignal abort) => Completer<void>().future);
        }, opts());
        myForm['name']().markAsTouched();
        expect(identical(myForm().value(), product), isTrue);
        myForm['name']().controlValue.set('b');
        expect(identical(myForm().value(), product), isTrue);
        myForm['name']().markAsTouched();
        expect(identical(myForm().value(), product), isFalse);
      });
    });

    group('arrays', () {
      test('should only have child nodes for elements that exist', () {
        final f = form(signal([1, 2]), null, opts());
        expect(f.childOrNull(0), isNotNull);
        expect(f.childOrNull(1), isNotNull);
        expect(f.childOrNull(2), isNull);
        expect(f.length, 2);
      });

      test('should get the element node', () {
        final f = form(
            signal<Map<String, Object?>>({
              'names': [
                <String, Object?>{'name': 'Alex'},
                <String, Object?>{'name': 'Miles'},
              ],
            }), (p) {
          applyEach<Map<String, Object?>>(p['names'], (a) {
            disabled(a['name'], when: (ctx) {
              final el = ctx.fieldTreeOf(a);
              expect(el().value()['name'], ctx.value());
              expect(ctx.fieldTreeOf(p)['names'].items.any((e) => identical(e, el)), isTrue);
              return true;
            });
          });
        }, opts());
        expect(f['names'][0]['name']().disabled(), true);
        expect(f['names'][1]['name']().disabled(), true);
      });

      test('should support element-level logic', () {
        final f = form(signal([1, 2, 3]), (p) {
          applyEach<int>(p, (a) => disabled(a, when: (ctx) => ctx.value() % 2 == 0));
        }, opts());
        expect(f[0]().disabled(), false);
        expect(f[1]().disabled(), true);
        expect(f[2]().disabled(), false);
      });

      test('should support dynamic elements', () {
        final model = signal([1, 2, 3]);
        final f = form(model, (p) {
          applyEach<int>(p, (el) => disabled(el, when: (ctx) => ctx.value() % 2 == 0));
        }, opts());
        model.update((v) => [...v, 4]);
        expect(f[3]().disabled(), true);
      });

      test('should support removing elements', () {
        final value = signal([1, 2, 3]);
        final f = form(value, null, opts());
        f[2]().markAsTouched();
        expect(f().touched(), true);
        value.set([1, 2]);
        expect(f().touched(), false);
      });

      group('tracking', () {
        test('maintains identity across value moves', () {
          final value = signal<List<Map<String, Object?>>>([
            {'name': 'Alex'},
            {'name': 'Kirill'},
          ]);
          final f = form(value, null, opts());
          final alex = f[0];
          final kirill = f[1];
          value.update((old) => [old[1], old[0]]);
          expect(identical(f[0], kirill), isTrue);
          expect(identical(f[1], alex), isTrue);
        });

        test('uses index as identity for primitive values', () {
          final value = signal<List<Object>>([1, 'two']);
          final f = form(value, null, opts());
          final first = f[0];
          final second = f[1];
          value.update((old) => [old[1], old[0]]);
          expect(identical(f[0], first), isTrue);
          expect(identical(f[1], second), isTrue);
        });

        test('uses index as identity for array values', () {
          final value = signal<List<List<Object>>>([
            [1],
            ['two'],
          ]);
          final f = form(value, null, opts());
          final first = f[0];
          final second = f[1];
          value.update((old) => [old[1], old[0]]);
          expect(identical(f[0], first), isTrue);
          expect(identical(f[1], second), isTrue);
        });
        // NOTE: 'maintains identity across value update' relies on JS object
        // spread copying the tracking symbol of an item ({...old[0]}). Dart
        // map copies made by user code do not carry the tracking identity
        // (see util/deep_signal.dart), so that case is not portable.
      });
    });

    group('names', () {
      test('auto-generates a name for the form', () {
        final f = form(signal(<String, Object?>{}), null, opts());
        expect(f().name(), matches(RegExp(r'^ng\.form\d+$')));
      });

      test('uses a specific name for the form when given', () {
        final f = form(signal(<String, Object?>{}), null, opts(name: 'test'));
        expect(f().name(), 'test');
      });

      test('derives child field names from parents', () {
        final f = form(
            signal<Map<String, Object?>>({
              'user': <String, Object?>{'firstName': 'Alex'},
            }),
            null,
            opts(name: 'test'));
        expect(f['user']().name(), 'test.user');
        expect(f['user']['firstName']().name(), 'test.user.firstName');
      });
    });

    group('disabled', () {
      Map<String, Object?> ab() => {'a': 1, 'b': 2};

      test('should allow logic to make a node disabled', () {
        final f = form(signal(ab()), (p) {
          disabled(p.child<int>('a'), when: (ctx) => ctx.value() != 2);
        }, opts());
        final a = f['a'];
        expect(f().disabled(), false);
        expect(a().disabled(), true);
        expect(a().disabledReasons(), [DisabledReason(f['a'])]);
        a().value.set(2);
        expect(f().disabled(), false);
        expect(a().disabled(), false);
      });

      test('should disable with reason', () {
        final f = form(signal(ab()), (p) => disabled(p['a'], when: (_) => 'a cannot be changed'), opts());
        expect(f['a']().disabled(), true);
        expect(f['a']().disabledReasons(), [DisabledReason(f['a'], 'a cannot be changed')]);
      });

      test('should not have disabled reason if not disabled', () {
        final f = form(signal(ab()), (p) {
          disabled(p.child<int>('a'), when: (ctx) => ctx.value() > 5 ? 'a cannot be changed' : false);
        }, opts());
        expect(f['a']().disabled(), false);
        expect(f['a']().disabledReasons(), isEmpty);
        f['a']().value.set(6);
        expect(f['a']().disabled(), true);
        expect(f['a']().disabledReasons(), [DisabledReason(f['a'], 'a cannot be changed')]);
      });

      test('disabled reason should propagate to children', () {
        final f = form(signal(ab()), (p) => disabled(p, when: (_) => 'form unavailable'), opts());
        expect(f().disabled(), true);
        expect(f().disabledReasons(), [DisabledReason(f, 'form unavailable')]);
        expect(f['a']().disabled(), true);
        expect(f['a']().disabledReasons(), [DisabledReason(f, 'form unavailable')]);
      });

      test('should disable unconditionally', () {
        final f = form(signal<Map<String, Object?>>({'a': '', 'b': ''}), (p) {
          disabled(p['a']);
          disabled(p['b'], message: 'disabled!');
        }, opts());
        expect(f['a']().disabledReasons(), [DisabledReason(f['a'])]);
        expect(f['b']().disabledReasons(), [DisabledReason(f['b'], 'disabled!')]);
      });
    });
    group('readonly', () {
      Map<String, Object?> ab() => {'a': 1, 'b': 2};

      test('should allow logic to make a field readonly', () {
        final f = form(signal(ab()), (p) => readonly(p['a']), opts());
        expect(f().readonly(), false);
        expect(f['a']().readonly(), true);
        expect(f['b']().readonly(), false);
      });

      test('should allow logic to make a field conditionally readonly', () {
        final f = form(signal(ab()), (p) => readonly(p.child<int>('a'), when: (ctx) => ctx.value() > 10), opts());
        expect(f['a']().readonly(), false);
        f['a']().value.set(11);
        expect(f['a']().readonly(), true);
      });

      test('should make children of readonly parent readonly', () {
        final f = form(signal(ab()), (p) => readonly(p), opts());
        expect(f().readonly(), true);
        expect(f['a']().readonly(), true);
        expect(f['b']().readonly(), true);
      });

      test('should not validate readonly fields', () {
        final isReadonly = signal(false);
        final f = form(signal(''), (p) {
          readonly(p, when: (_) => isReadonly());
          required(p);
        }, opts());
        expect(f().required(), true);
        expect(f().valid(), false);
        isReadonly.set(true);
        expect(f().required(), true);
        expect(f().valid(), true);
        expect(f().readonly(), true);
      });
    });

    group('validation', () {
      test('should validate field', () {
        final f = form(signal<Map<String, Object?>>({'a': 1, 'b': 2}), (p) {
          validate(p.child<int>('a'), (ctx) => ctx.value() > 10 ? ValidationError('too-damn-high') : null);
        }, opts());
        expect(f['a']().errors(), isEmpty);
        expect(f['a']().valid(), true);
        expect(f().valid(), true);
        f['a']().value.set(11);
        expect(errs(f['a']().errors()), [err('too-damn-high', f['a'])]);
        expect(f['a']().valid(), false);
        expect(f().errors(), isEmpty);
        expect(f().valid(), false);
      });

      test('should validate with multiple errors', () {
        final f = form(signal<Map<String, Object?>>({'a': 1, 'b': 2}), (p) {
          validate(p.child<int>('a'),
              (ctx) => ctx.value() > 10 ? [ValidationError('too-damn-high'), ValidationError('bad')] : null);
        }, opts());
        expect(f['a']().errors(), isEmpty);
        f['a']().value.set(11);
        expect(errs(f['a']().errors()), [err('too-damn-high', f['a']), err('bad', f['a'])]);
        expect(f['a']().valid(), false);
      });

      test('should get error by kind', () {
        final f = form(signal<Map<String, Object?>>({'a': 1}), (p) {
          validate(p.child<int>('a'),
              (ctx) => ctx.value() > 10 ? [ValidationError('too-damn-high'), ValidationError('bad')] : null);
        }, opts());
        expect(f['a']().getError('too-damn-high'), isNull);
        expect(f['a']().getError('bad'), isNull);
        f['a']().value.set(11);
        final errorHigh = f['a']().getError('too-damn-high');
        expect(errorHigh?.kind, 'too-damn-high');
        expect(identical(errorHigh?.fieldTree, f['a']), isTrue);
        final errorBad = f['a']().getError('bad');
        expect(errorBad?.kind, 'bad');
        expect(identical(errorBad?.fieldTree, f['a']), isTrue);
        expect(f['a']().getError('non-existent'), isNull);
      });

      test('should validate required field', () {
        final f = form(signal<Map<String, Object?>>({'first': '', 'last': ''}), (name) {
          required(name['first']);
        }, opts());
        expect(errs(f['first']().errors()), [err('required', f['first'])]);
        expect(f['first']().errors().single, isA<RequiredValidationError>());
        expect(f['first']().valid(), false);
        expect(f['first']().required(), true);
        f['first']().value.set('Bob');
        expect(f['first']().errors(), isEmpty);
        expect(f['first']().valid(), true);
        expect(f['first']().required(), true);
      });

      test('should validate conditionally required field', () {
        final f = form(signal<Map<String, Object?>>({'first': '', 'last': ''}), (name) {
          required(name['first'], when: (ctx) => ctx.valueOf(name['last']) != '');
        }, opts());
        expect(f['first']().errors(), isEmpty);
        expect(f['first']().required(), false);
        f['last']().value.set('Loblaw');
        expect(errs(f['first']().errors()), [err('required', f['first'])]);
        expect(f['first']().required(), true);
        f['first']().value.set('Bob');
        expect(f['first']().errors(), isEmpty);
        expect(f['first']().required(), true);
      });

      test('should link required error messages to their predicate', () {
        final f = form(signal<Map<String, Object?>>({'country': '', 'amount': 0, 'name': ''}), (tx) {
          required(tx['name'],
              when: (ctx) => ctx.valueOf(tx['country']) == 'USA',
              error: (_) => requiredError(message: 'Name is required in your country'));
          required(tx['name'],
              when: (ctx) => ctx.valueOf(tx.child<int>('amount')) >= 1000,
              error: (_) => requiredError(message: 'Name is required for large transactions'));
        }, opts());
        final name = f['name'];
        expect(name().errors(), isEmpty);
        f['country']().value.set('USA');
        expect(errs(name().errors()), [err('required', name, 'Name is required in your country')]);
        f['amount']().value.set(1000);
        expect(errs(name().errors()), [
          err('required', name, 'Name is required in your country'),
          err('required', name, 'Name is required for large transactions'),
        ]);
        f['country']().value.set('Canada');
        expect(errs(name().errors()), [err('required', name, 'Name is required for large transactions')]);
        f['amount']().value.set(100);
        expect(name().errors(), isEmpty);
      });

      group('tree validation', () {
        test('should push errors to children', () {
          final cat = signal<Map<String, Object?>>({'name': 'Fluffy', 'age': 5});
          final f = form(cat, (p) {
            validateTree<Map<String, Object?>>(p, (ctx) {
              final errors = <ValidationError>[];
              if ((ctx.value()['name'] as String).length > 8) {
                errors.add(ValidationError('long_name', fieldTree: ctx.fieldTreeOf(p['name'])));
              }
              if ((ctx.value()['age'] as int) < 0) {
                errors.add(ValidationError('temporal_anomaly', fieldTree: ctx.fieldTreeOf(p['age'])));
              }
              return errors;
            });
          }, opts());
          expect(f['name']().errors(), isEmpty);
          expect(f['age']().errors(), isEmpty);
          f['age']().value.set(-10);
          expect(f['name']().errors(), isEmpty);
          expect(errs(f['age']().errors()), [err('temporal_anomaly', f['age'])]);
          cat.set({'name': 'Fluffy McFluffington', 'age': 10});
          expect(errs(f['name']().errors()), [err('long_name', f['name'])]);
          expect(f['age']().errors(), isEmpty);
        });
      });
    });

    group('errorSummary', () {
      test('should be empty', () {
        final f = form(signal(<String, Object?>{}), null, opts());
        expect(f().errorSummary(), isEmpty);
      });

      test('should contain errors from current field', () {
        final f = form(signal(''), (p) => required(p), opts());
        expect(errs(f().errorSummary()), [err('required', f)]);
      });

      test('should contain errors from child fields', () {
        final f = form(signal<Map<String, Object?>>({'first': '', 'last': ''}), (p) {
          required(p['first']);
          required(p['last']);
        }, opts());
        expect(errs(f().errorSummary()), [err('required', f['first']), err('required', f['last'])]);
      });

      test('should accumulate errors of all descendants', () {
        final f = form(
            signal<Map<String, Object?>>({
              'child': <String, Object?>{'child': <String, Object?>{}},
            }), (p) {
          validate(p, (_) => ValidationError('root'));
          validate(p['child'], (_) => ValidationError('child'));
          validate(p['child']['child'], (_) => ValidationError('grandchild'));
        }, opts());
        expect(errs(f['child']['child']().errorSummary()), [err('grandchild', f['child']['child'])]);
        expect(errs(f['child']().errorSummary()), [err('child', f['child']), err('grandchild', f['child']['child'])]);
        expect(errs(f().errorSummary()),
            [err('root', f), err('child', f['child']), err('grandchild', f['child']['child'])]);
      });
      // 'should sort errors by DOM position' (and the two related specs) need
      // [formField] bound in a rendered component; see the directive tests.
    });

    group('composition', () {
      test('should apply schema to field', () {
        void addressSchema(SchemaPath<Map<String, Object?>> p) => disabled(p['street'], when: (_) => true);
        final f = form(
            signal<Map<String, Object?>>({
              'name': '',
              'address': <String, Object?>{'street': '', 'city': ''},
            }), (p) {
          apply(p.child<Map<String, Object?>>('address'), addressSchema);
        }, opts());
        expect(f['address']['street']().disabled(), true);
      });
    });

    group('predefined schema', () {
      test('should compile schema once per form', () {
        var calls = 0;
        final sub = schema<String>((p) => calls++);
        final s = schema<Map<String, Object?>>((p) {
          apply(p.child<String>('a'), sub);
          apply(p.child<String>('b'), sub);
        });
        final o = opts();
        expect(calls, 0);
        form(signal<Map<String, Object?>>({'a': '', 'b': ''}), s, o);
        expect(calls, 1);
        form(signal<Map<String, Object?>>({'a': '', 'b': ''}), s, o);
        expect(calls, 2);
      });

      test('should resolve predefined schema paths within the local context', () {
        final s = schema<Map<String, Object?>>((p) {
          disabled(p['b'], when: (ctx) => ctx.valueOf(p['a']) == 'disable-b');
        });
        final f = form(
            signal<Map<String, Object?>>({
              'first': <String, Object?>{'a': '', 'b': ''},
              'second': <String, Object?>{'a': 'disable-b', 'b': ''},
            }), (p) {
          apply(p.child<Map<String, Object?>>('first'), s);
          apply(p.child<Map<String, Object?>>('second'), s);
        }, opts());
        expect(f['first']['b']().disabled(), false);
        expect(f['second']['b']().disabled(), true);
      });

      test('should resolve predefined schema paths deeply nested within the schema', () {
        final s = schema<Map<String, Object?>>((p) {
          disabled(p['b'], when: (ctx) => ctx.valueOf(p['a']) == 'disable-b');
        });
        final f = form(
            signal<Map<String, Object?>>({
              'first': <String, Object?>{
                'second': <String, Object?>{'a': 'disable-b', 'b': ''},
              },
            }), (p) {
          apply(p.child<Map<String, Object?>>('first'), (p) {
            apply(p.child<Map<String, Object?>>('second'), s);
          });
        }, opts());
        expect(f['first']['second']['b']().disabled(), true);
      });

      test('should error on resolving predefined schema path that is not part of the form', () {
        late SchemaPath<String> otherP;
        final s = schema<String>((p) => otherP = p);
        SchemaImpl.rootCompile(s);
        final f = form(signal(''), (p) {
          disabled(p, when: (ctx) {
            ctx.fieldTreeOf(otherP);
            return true;
          });
        }, opts());
        expect(() => f().disabled(), throwsA(predicate((e) => '$e'.contains('Path is not part of this field tree.'))));
      });
    });

    group('reset', () {
      test('should propagate to descendants', () {
        final f = form(
            signal<Map<String, Object?>>({
              'a': <String, Object?>{'b': 2},
            }),
            null,
            opts());
        f['a']['b']().markAsDirty();
        expect(f().dirty(), true);
        expect(f['a']().dirty(), true);
        f().reset();
        expect(f().dirty(), false);
        expect(f['a']().dirty(), false);
        expect(f['a']['b']().dirty(), false);
      });

      test('should immediately update value on reset even if a debounce is pending', () async {
        final debounceDone = Completer<void>();
        final model = signal('initial');
        final f =
            form(model, (p) => debounce(p, (FieldContext<String> c, FormAbortSignal a) => debounceDone.future), opts());
        f().controlValue.set('user input');
        expect(f().value(), 'initial');
        f().reset('reset value');
        expect(f().value(), 'reset value');
        expect(f().controlValue(), 'reset value');
        debounceDone.complete();
        await Future<void>.delayed(Duration.zero);
        expect(f().value(), 'reset value');
      });

      test('should immediately update value on reset when "blur" debounce is pending', () {
        final f = form(signal('initial'), (p) => debounce(p, 'blur'), opts());
        f().controlValue.set('user input');
        expect(f().value(), 'initial');
        expect(f().controlValue(), 'user input');
        f().reset('initial');
        expect(f().value(), 'initial');
        expect(f().controlValue(), 'initial');
        f().markAsTouched();
        expect(f().value(), 'initial');
      });

      test('should abort pending debounce on reset without value and not trigger further sync', () async {
        final debounceDone = Completer<void>();
        final model = signal('initial');
        final f =
            form(model, (p) => debounce(p, (FieldContext<String> c, FormAbortSignal a) => debounceDone.future), opts());
        f().controlValue.set('user input');
        var writes = 0;
        final watch = effect((_) {
          model();
          writes++;
        }, manualCleanup: true);
        tick();
        writes = 0;
        f().reset();
        expect(f().value(), 'initial');
        expect(f().controlValue(), 'initial');
        debounceDone.complete();
        await Future<void>.delayed(Duration.zero);
        tick();
        expect(writes, 0);
        expect(f().value(), 'initial');
        watch.destroy();
      });

      test('should abort pending debounce on reset with new value and only set once', () async {
        final debounceDone = Completer<void>();
        final model = signal('initial');
        final f =
            form(model, (p) => debounce(p, (FieldContext<String> c, FormAbortSignal a) => debounceDone.future), opts());
        f().controlValue.set('user input');
        final seen = <String>[];
        final watch = effect((_) => seen.add(model()), manualCleanup: true);
        tick();
        seen.clear();
        f().reset('reset value');
        tick();
        expect(seen, ['reset value']);
        debounceDone.complete();
        await Future<void>.delayed(Duration.zero);
        tick();
        expect(seen, ['reset value']);
        expect(f().value(), 'reset value');
        watch.destroy();
      });
    });
  });
}
