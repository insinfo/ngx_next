// Port of angular/packages/forms/signals/test/node/api/when.spec.ts and
// api/structure.spec.ts.
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/forms/signals/field/node.dart';
import 'package:ngx_next/src/forms/signals/signals.dart';
import 'package:test/test.dart';

import 'test_util.dart';

typedef M = Map<String, Object?>;

bool needsLastName(FieldContext<M> ctx) => ctx.value()['needLastName'] == true;

ValidationError? requiredLast(FieldContext<String> ctx) => ctx.value().isNotEmpty ? null : requiredError();

bool materialized(Object field) => (field as FieldNode).structure.areChildrenMaterialized();

void main() {
  group('when', () {
    test('validates child field according to condition', () {
      final f = form(signal<M>({'first': '', 'needLastName': false, 'last': ''}), (path) {
        applyWhen<M>(path, needsLastName, (namePath) => validate(namePath.child<String>('last'), requiredLast));
      }, opts());
      f().value.set({'first': 'meow', 'needLastName': false, 'last': ''});
      expect(f['last']().errors(), isEmpty);
      f().value.set({'first': 'meow', 'needLastName': true, 'last': ''});
      expect(errs(f['last']().errors()), [err('required', f['last'])]);
    });

    test('disallows using non-local paths', () {
      var threw = false;
      form(signal<M>({'first': '', 'needLastName': false, 'last': ''}), (path) {
        applyWhen<M>(path, needsLastName, (_) {
          try {
            validate(path.child<String>('last'), requiredLast);
          } catch (e) {
            threw = true;
          }
        });
      }, opts());
      expect(threw, isTrue);
    });

    test('supports merging two array schemas', () {
      final f = form(
          signal<M>({
            'needLastName': true,
            'items': [
              <String, Object?>{'first': '', 'last': ''},
            ],
          }), (path) {
        applyEach<M>(path['items'], (n) {
          validate(n.child<String>('last'), (ctx) => ctx.value().isNotEmpty ? null : ValidationError('required1'));
        });
        applyWhen<M>(path, needsLastName, (names) {
          applyEach<M>(names['items'], (n) {
            validate(n.child<String>('last'), (ctx) => ctx.value().isNotEmpty ? null : ValidationError('required2'));
          });
        });
      }, opts());
      final last = f['items'][0]['last'];
      f['needLastName']().value.set(true);
      expect(errs(last().errors()), [err('required1', last), err('required2', last)]);
      f['needLastName']().value.set(false);
      expect(errs(last().errors()), [err('required1', last)]);
    });

    test('supports mix of conditional and non conditional validators', () {
      final f = form(signal<M>({'first': '', 'needLastName': false, 'last': ''}), (path) {
        validate(path.child<String>('last'), (ctx) => ctx.value().length > 4 ? null : ValidationError('short'));
        applyWhen<M>(path, needsLastName, (namePath) => validate(namePath.child<String>('last'), requiredLast));
      }, opts());
      f().value.set({'first': 'meow', 'needLastName': false, 'last': ''});
      expect(errs(f['last']().errors()), [err('short', f['last'])]);
      f().value.set({'first': 'meow', 'needLastName': true, 'last': ''});
      expect(errs(f['last']().errors()), [err('short', f['last']), err('required', f['last'])]);
    });

    test('supports array schema', () {
      final f = form(
          signal<M>({
            'needLastName': true,
            'items': [
              <String, Object?>{'first': '', 'last': ''},
            ],
          }), (path) {
        applyWhen<M>(path, needsLastName, (names) {
          applyEach<M>(names['items'], (i) => validate(i.child<String>('last'), requiredLast));
        });
      }, opts());
      final last = f['items'][0]['last'];
      expect(errs(last().errors()), [err('required', last)]);
      f['needLastName']().value.set(false);
      expect(last().errors(), isEmpty);
    });
  });

  group('applyWhenValue', () {
    test('accepts non-narrowing predicate', () {
      final f = form(signal<M>({'numOrNull': null}), (path) {
        applyWhenValue(path.child<int?>('numOrNull'), (v) => v == null || v > 0, (n) {
          validate(n, (ctx) => (ctx.value() ?? 0) < 10 ? ValidationError('too-small') : null);
        });
      }, opts());
      final n = f['numOrNull'];
      expect(errs(n().errors()), [err('too-small', n)]);
      n().value.set(5);
      expect(errs(n().errors()), [err('too-small', n)]);
      n().value.set(null);
      expect(errs(n().errors()), [err('too-small', n)]);
      n().value.set(15);
      expect(n().errors(), isEmpty);
    });

    test('accepts narrowing predicate', () {
      final f = form(signal<M>({'numOrNull': null}), (path) {
        applyWhenValue(path.child<int?>('numOrNull'), (v) => v != null, (n) {
          validate(n, (ctx) => ctx.value()! < 10 ? ValidationError('too-small') : null);
        });
      }, opts());
      final n = f['numOrNull'];
      expect(n().errors(), isEmpty);
      n().value.set(5);
      expect(errs(n().errors()), [err('too-small', n)]);
      n().value.set(null);
      expect(n().errors(), isEmpty);
    });
  });

  group('structure APIs', () {
    group('apply', () {
      test('should maintain order when applying to child of root path', () {
        final s = schema<M>((p) {
          required(p['a'], message: 'before');
          apply(p['a'], (prop) => required(prop, message: 'apply'));
          required(p['a'], message: 'after');
        });
        final f = form(signal<M>({'a': ''}), s, opts());
        expect(f['a']().errors().map((e) => e.message), ['before', 'apply', 'after']);
      });

      test('should maintain order when applying to root path', () {
        final s = schema<M>((p) {
          required(p['a']['b'], message: 'before');
          apply(p, (prop) => required(prop['a']['b'], message: 'apply'));
          required(p['a']['b'], message: 'after');
        });
        final f = form(
            signal<M>({
              'a': <String, Object?>{'b': ''},
            }),
            s,
            opts());
        expect(f['a']['b']().errors().map((e) => e.message), ['before', 'apply', 'after']);
      });

      test('should apply logic to each property', () {
        final s = schema<M>((p) => applyEach<Object?>(p, (prop) => required(prop, message: 'each')));
        final f = form(signal<M>({'a': '', 'b': ''}), s, opts());
        expect(f['a']().errors().map((e) => e.message), ['each']);
        expect(f['b']().errors().map((e) => e.message), ['each']);
      });

      test('should merge each property logic with specific property logic', () {
        final s = schema<M>((p) {
          required(p['a'], message: 'before');
          applyEach<Object?>(p, (prop) => required(prop, message: 'each'));
          required(p['a'], message: 'after');
        });
        final f = form(signal<M>({'a': '', 'b': ''}), s, opts());
        expect(f['a']().errors().map((e) => e.message), ['before', 'each', 'after']);
        expect(f['b']().errors().map((e) => e.message), ['each']);
      });
    });

    group('lazy materialization', () {
      test('should stay unmaterialized after cleanup when children have no schema logic', () async {
        final data = signal<M>({
          'a': <String, Object?>{'b': 'test'},
        });
        final f = form(data, schema<M>((p) {}), opts());
        expect(materialized(f), isFalse);
        await whenStable();
        expect(materialized(f), isFalse);
        data.set({
          'a': <String, Object?>{'b': 'updated'},
        });
        await whenStable();
        expect(materialized(f), isFalse);
        expect(f().value(), {
          'a': {'b': 'updated'},
        });
      });

      test('should keep children of materialized siblings lazy during cleanup', () async {
        final f = form(
            signal<M>({
              'a': <String, Object?>{'b': 'test'},
              'unused': <String, Object?>{
                'nested': <String, Object?>{'value': 'test'},
              },
            }),
            null,
            opts());
        final childA = f['a'] as FieldNode;
        await whenStable();
        final children = (f as FieldNode).structure.materializedChildren();
        expect(children.map((c) => c.structure.keyInParent()), ['a', 'unused']);
        expect(identical(children[0], childA), isTrue);
        expect(childA.structure.materializedChildren(), isEmpty);
        expect(children[1].structure.materializedChildren(), isEmpty);
        final childB = f['a']['b'] as FieldNode;
        expect(childB.value(), 'test');
        expect(childA.structure.materializedChildren(), [childB]);
        await whenStable();
        expect(children[1].structure.materializedChildren(), isEmpty);
      });

      test('should preserve fields moved within an array and drop removed ones', () async {
        final first = <String, Object?>{'name': 'first'};
        final second = <String, Object?>{'name': 'second'};
        final data = signal<List<M>>([first, second]);
        final f = form(data, null, opts());
        await whenStable();
        final firstField = f[0];
        final secondField = f[1];
        final firstNameField = f[0]['name'];
        data.set([second, first]);
        await whenStable();
        expect(identical(f[0], secondField), isTrue);
        expect(identical(f[1], firstField), isTrue);
        expect(identical(f[1]['name'], firstNameField), isTrue);
        data.set([second]);
        await whenStable();
        expect(identical(f[0], secondField), isTrue);
        expect(f.childOrNull(1), isNull);
      });

      test('should materialize children when explicitly accessed', () {
        final f = form(
            signal<M>({
              'a': <String, Object?>{'b': 'test'},
            }),
            schema<M>((p) {}),
            opts());
        expect(materialized(f), isFalse);
        final childA = f['a'];
        expect(materialized(f), isTrue);
        expect(materialized(childA), isFalse);
      });

      test('should eagerly materialize children when they have schema logic', () async {
        final data = signal<M>({
          'a': <String, Object?>{'b': 'test'},
        });
        final f = form(data, schema<M>((p) => required(p['a']['b'], message: 'required')), opts());
        expect(materialized(f), isTrue);
        expect(materialized(f['a']), isTrue);
        await whenStable();
        data.set({
          'a': <String, Object?>{'b': ''},
        });
        await whenStable();
        expect(f['a']['b']().errors().map((e) => e.kind), ['required']);
      });
    });
  });
}
