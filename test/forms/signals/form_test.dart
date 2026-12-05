// Port of angular/packages/forms/signals/test/node/form.spec.ts,
// recursive_logic.spec.ts, deep_signal.spec.ts and dynamic.spec.ts.
//
// Dart maps distinguish a missing key (Angular's `undefined` property) from
// a key holding null (Angular's `null`): only present keys have fields.
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/forms/signals/signals.dart';
import 'package:ngx_next/src/forms/signals/util/deep_signal.dart';
import 'package:test/test.dart';

import 'test_util.dart';

typedef M = Map<String, Object?>;

M tree(int level, M? next) => {'level': level, 'next': next};

bool? disabledAt(FieldTree<Object?> f, List<Object> path) {
  FieldTree<Object?>? cur = f;
  for (final k in path) {
    cur = cur?.childOrNull(k);
    if (cur == null) return null;
  }
  return cur!().disabled();
}

void main() {
  group('form', () {
    group('injection context', () {
      test('throws when there is no injection context', () {
        expect(() => form(signal(123)), throwsA(anything));
      });

      test('is not present in rules', () {
        final f = form(signal(123), (p) {
          validate(p, (_) {
            expect(() => inject<Injector>(Injector), throwsA(anything));
            return null;
          });
        }, opts());
        f().valid();
      });

      test('uses provided injection context to run the form', () {
        final injector = newInjector();
        Object? seen;
        form(signal(123), (_) => seen = inject<Injector>(Injector), opts(injector: injector));
        expect(identical(seen, injector), isTrue);
      });

      test('uses provided injection context over the one it is run in', () {
        final injector = newInjector();
        final injector2 = Injector.create(providers: const [], parent: injector);
        Object? seen;
        runInInjectionContext(injector2, () {
          form(signal(123), (_) => seen = inject<Injector>(Injector), opts(injector: injector));
        });
        expect(identical(seen, injector), isTrue);
      });
    });

    test('should infer schema type', () {
      runInInjectionContext(newInjector(), () {
        final f = form(signal<M>({'x': ''}), schema<M>((p) => required(p['x'])));
        expect(f['x']().valid(), false);
      });
    });

    test('should throw if the same error object is returned by multiple validators', () {
      final error = ValidationError('invalid');
      final one = form(signal('one'), (p) => validate(p, (_) => error), opts());
      final two = form(signal('two'), (p) => validate(p, (_) => error), opts());
      one().errors();
      expect(
          () => two().errors(),
          throwsA(
              predicate((e) => '$e'.contains('Attempting to assign different field trees to the same error object'))));
    });
  });

  group('recursive schema logic', () {
    bool isNonNull(Object? v) => v != null;

    test('should support recursive logic', () {
      late final Schema<M?> s;
      s = schema<M?>((p) {
        disabled(p.child<int>('level'), when: (ctx) => ctx.valueOf(p.child<int>('level')) % 2 == 0);
        applyWhenValue(p.child<M?>('next'), isNonNull, s);
      });
      final f = form<M?>(signal<M?>(tree(0, tree(1, tree(2, tree(3, null))))), s, opts());
      expect(disabledAt(f, ['level']), true);
      expect(disabledAt(f, ['next', 'level']), false);
      expect(disabledAt(f, ['next', 'next', 'level']), true);
      expect(disabledAt(f, ['next', 'next', 'next', 'level']), false);
    });

    test('should support co-recursive logic', () {
      late final Schema<M?> s1;
      late final Schema<M?> s2;
      s1 = schema<M?>((p) {
        disabled(p.child<int>('level'), when: (ctx) => ctx.valueOf(p.child<int>('level')) % 2 == 0);
        applyWhenValue(p.child<M?>('next'), isNonNull, s2);
      });
      s2 = schema<M?>((p) {
        disabled(p.child<int>('level'), when: (ctx) => ctx.valueOf(p.child<int>('level')) % 2 == 0);
        applyWhenValue(p.child<M?>('next'), isNonNull, s1);
      });
      final f = form<M?>(signal<M?>(tree(0, tree(1, tree(2, tree(3, null))))), s1, opts());
      expect(disabledAt(f, ['level']), true);
      expect(disabledAt(f, ['next', 'level']), false);
      expect(disabledAt(f, ['next', 'next', 'level']), true);
      expect(disabledAt(f, ['next', 'next', 'next', 'level']), false);
    });

    test('should support recursive logic with arrays', () {
      M dom(String tag, [List<M> children = const []]) => {'tag': tag, 'children': children};
      late final Schema<M> domSchema;
      domSchema = schema<M>((p) {
        applyEach(p['children'], domSchema);
        applyWhen<Object?>(p['children'], (ctx) => ctx.valueOf(p['tag']) == 'table', (children) {
          applyEach<M>(children, (c) {
            validate(c.child<String>('tag'), (ctx) => ctx.value() != 'tr' ? ValidationError('invalid-child') : null);
          });
        });
        applyWhen<Object?>(p['children'], (ctx) => ctx.valueOf(p['tag']) == 'tr', (children) {
          applyEach<M>(children, (c) {
            validate(c.child<String>('tag'), (ctx) => ctx.value() != 'td' ? ValidationError('invalid-child') : null);
          });
        });
      });
      final data = signal<M>(dom('div', [dom('span')]));
      final f = form(data, domSchema, opts());
      expect(f().valid(), true);
      data.set(dom('table', [dom('span')]));
      expect(f().valid(), false);
      data.set(dom('table', [
        dom('tr', [dom('span')]),
      ]));
      expect(f().valid(), false);
      data.set(dom('table', [
        dom('tr', [dom('td')]),
      ]));
      expect(f().valid(), true);
    });
  });

  group('deepSignal', () {
    test('should allow reading and writing', () {
      final source = signal<M>({'foo': 'bar'});
      final deep = deepSignal(source, signal('foo'));
      expect(deep(), 'bar');
      deep.set('baz');
      expect(deep(), 'baz');
      expect(source()['foo'], 'baz');
    });

    test('should optimize sets with same value on objects', () {
      final source = signal<M>({'foo': 'bar'});
      final deep = deepSignal(source, signal('foo'));
      var count = 0;
      final derived = computed(() {
        source();
        count++;
        return source()['foo'];
      });
      derived();
      expect(count, 1);
      deep.set('baz');
      derived();
      expect(source()['foo'], 'baz');
      expect(count, 2);
      deep.set('baz');
      derived();
      expect(count, 2);
    });

    test('should optimize sets with same value on arrays', () {
      final source = signal<List<String>>(['a', 'b', 'c']);
      final deep = deepSignal(source, signal('1'));
      var count = 0;
      final derived = computed(() {
        source();
        count++;
        return source()[1];
      });
      derived();
      expect(count, 1);
      deep.set('x');
      derived();
      expect(deep(), 'x');
      expect(source()[1], 'x');
      expect(count, 2);
      deep.set('x');
      derived();
      expect(count, 2);
    });
  });

  group('dynamic data patterns', () {
    test('has no field for a missing key', () {
      final f = form(signal<M>({}), (_) {}, opts());
      expect(f.childOrNull('data'), isNull);
      expect(() => f['data'], throwsA(isA<SignalFormsError>()));
    });

    test('has a field for a present key', () {
      final f = form(signal<M>({'data': 'test'}), (_) {}, opts());
      expect(f.child<String>('data')().value(), 'test');
    });

    test('should write to the right key after a move', () {
      final data = signal<List<M>>([
        {'name': 'Alex', 'counter': 0},
        {'name': 'Miles', 'counter': 0},
      ]);
      final f = form(data, null, opts());
      final c0 = f[0]['counter']();
      data.update((v) => [v[1], v[0]]);
      c0.value.set(1);
      expect(data()[0]['name'], 'Miles');
      expect(data()[0]['counter'], 0);
      expect(data()[1]['name'], 'Alex');
      expect(data()[1]['counter'], 1);
    });
  });
}
