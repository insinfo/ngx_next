// Port of angular/packages/forms/signals/test/node/field_context.spec.ts and
// path.spec.ts.
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/forms/signals/signals.dart';
import 'package:test/test.dart';

import 'test_util.dart';

typedef M = Map<String, Object?>;

void testContext<T>(WritableSignal<T> s, void Function(FieldContext<T> ctx, SchemaPath<T> p) callback) {
  var called = false;
  runInInjectionContext(newInjector(), () {
    final f = form<T>(s, (p) {
      validate<T>(p, (ctx) {
        callback(ctx, p);
        called = true;
        return null;
      });
    });
    f().errors();
  });
  expect(called, isTrue);
}

M cat() => {'name': 'pirojok-the-cat', 'age': 5};

String errorText(Object e) => e is SignalFormsError ? e.toString() : '$e';

void main() {
  group('Field Context', () {
    test('value', () => testContext(signal<M>(cat()), (ctx, p) => expect(ctx.value()['name'], 'pirojok-the-cat')));

    test(
        'state', () => testContext(signal<M>(cat()), (ctx, p) => expect(ctx.state.value()['name'], 'pirojok-the-cat')));

    test('fieldTree', () {
      testContext(signal<M>(cat()), (ctx, p) {
        expect(ctx.fieldTree['name']().value(), 'pirojok-the-cat');
        expect(ctx.fieldTree['age']().value(), 5);
      });
    });

    test('key', () {
      final keys = <String>[];
      Object? recordKey(FieldContext<Object?> ctx) {
        try {
          keys.add(ctx.key());
        } catch (e) {
          keys.add(errorText(e));
        }
        return null;
      }

      final f = form(signal<M>(cat()), (p) {
        validate(p, recordKey);
        validate(p['name'], recordKey);
        validate(p['age'], recordKey);
      }, opts());
      f().valid();
      expect(keys, [contains('NG01905'), 'name', 'age']);
    });

    test('index', () {
      final indices = <Object>[];
      Object? recordIndex(FieldContext<Object?> ctx) {
        try {
          indices.add(ctx.index());
        } catch (e) {
          indices.add(errorText(e));
        }
        return null;
      }

      final f = form(
          signal<M>({
            'cats': [
              <String, Object?>{'name': 'pirojok-the-cat', 'age': 5},
              <String, Object?>{'name': 'mielo', 'age': 10},
            ],
            'owner': 'joe',
          }), (p) {
        validate(p, recordIndex);
        applyEach<Object?>(p['cats'], (c) => validate(c, recordIndex));
        validate(p['owner'], recordIndex);
      }, opts());
      f().valid();
      expect(indices, [contains('NG01905'), 0, 1, contains('NG01906')]);
    });

    test('pathKeys', () {
      final keysKey = createReducedMetadataKey<List<String>, List<String>>(
          MetadataReducer<List<String>, List<String>>.custom(reduce: (acc, n) => n, getInitial: () => const []));
      final f = form(
          signal<M>({
            'x': [1],
          }), (p) {
        metadata(p, keysKey, (ctx) => ctx.pathKeys());
        metadata(p['x'], keysKey, (ctx) => ctx.pathKeys());
        applyEach<Object?>(p['x'], (it) => metadata(it, keysKey, (ctx) => ctx.pathKeys()));
      }, opts());
      expect(f().metadata(keysKey)?.call(), isEmpty);
      expect(f['x']().metadata(keysKey)?.call(), ['x']);
      expect(f['x'][0]().metadata(keysKey)?.call(), ['x', '0']);
    });

    test('valueOf', () {
      testContext(signal<M>(cat()), (ctx, p) {
        expect(ctx.valueOf(p['name']), 'pirojok-the-cat');
        expect(ctx.valueOf(p.child<int>('age')), 5);
      });
    });

    test('stateOf', () {
      testContext(signal<M>(cat()), (ctx, p) {
        expect(ctx.stateOf(p['name']).value(), 'pirojok-the-cat');
        expect(ctx.stateOf(p['age']).value(), 5);
      });
    });

    test('fieldTreeOf', () {
      testContext(signal<M>(cat()), (ctx, p) {
        expect(ctx.fieldTreeOf(p['name'])().value(), 'pirojok-the-cat');
        expect(ctx.fieldTreeOf(p['age'])().value(), 5);
      });
    });

    test('supports tear-offs of valueOf, stateOf and fieldTreeOf', () {
      testContext(signal<M>(cat()), (ctx, p) {
        final valueOf = ctx.valueOf;
        final stateOf = ctx.stateOf;
        final fieldTreeOf = ctx.fieldTreeOf;
        expect(valueOf(p['name']), 'pirojok-the-cat');
        expect(stateOf(p['name']).value(), 'pirojok-the-cat');
        expect(fieldTreeOf(p['name'])().value(), 'pirojok-the-cat');
      });
    });
  });

  group('path', () {
    group('Active path', () {
      M data() => {'first': '', 'needLastName': false, 'last': ''};

      test('Disallows using parent paths for applyWhen', () {
        var threw = false;
        form(signal<M>(data()), (path) {
          applyWhen<M>(path, (ctx) => ctx.value()['needLastName'] == true, (_) {
            expect(() => validate(path['last'], (_) => requiredError()), throwsA(anything));
            threw = true;
          });
        }, opts());
        expect(threw, isTrue);
      });

      test('Disallows using parent paths for apply', () {
        form(signal<M>(data()), (path) {
          apply(path, (_) {
            expect(() => validate(path['last'], (_) => ValidationError('custom')), throwsA(anything));
          });
        }, opts());
      });

      test('Disallows using the same path', () {
        form(signal<M>(data()), (path) {
          apply(path, (_) {
            expect(() => validate(path, (_) => ValidationError('custom')), throwsA(anything));
          });
        }, opts());
      });

      test('Disallows using parent paths for apply with array', () {
        form(
            signal<M>({
              'needLastName': false,
              'items': [
                <String, Object?>{'first': '', 'last': ''},
              ],
            }), (path) {
          applyEach<Object?>(path['items'], (_) {
            expect(() => validate(path['needLastName'], (_) => ValidationError('custom')), throwsA(anything));
          });
        }, opts());
      });
    });
  });
}
