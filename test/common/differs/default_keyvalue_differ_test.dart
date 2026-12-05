// Port of angular/packages/core/test/change_detection/differs/default_keyvalue_differ_spec.ts.
//
// JS `Map`s and object literals both map to Dart `Map`s (insertion ordered,
// like JS).
import 'package:ngx_next/src/common/differs/default_keyvalue_differ.dart';
import 'package:test/test.dart';

import 'util.dart';

/// Jasmine `toEqual` on number arrays: NaN equals NaN.
Matcher _jsNumbersEqual(List<num> expected) => predicate((Object? actual) {
      if (actual is! List || actual.length != expected.length) return false;
      for (var i = 0; i < expected.length; i++) {
        final a = actual[i];
        final e = expected[i];
        if (a is! num) return false;
        if (e.isNaN ? !a.isNaN : a != e) return false;
      }
      return true;
    }, 'equals $expected (NaN == NaN)');

// TODO(vicb): Update the code & tests for object equality
void main() {
  group('keyvalue differ', () {
    group('DefaultKeyValueDiffer', () {
      late DefaultKeyValueDiffer<Object?, Object?> differ;
      late Map<Object?, Object?> m;

      setUp(() {
        differ = DefaultKeyValueDiffer<Object?, Object?>();
        m = <Object?, Object?>{};
      });

      test('should detect additions', () {
        differ.check(m);

        m['a'] = 1;
        differ.check(m);
        expect(kvChangesAsString(differ), testChangesAsString(map: ['a[null->1]'], additions: ['a[null->1]']));

        m['b'] = 2;
        differ.check(m);
        expect(
          kvChangesAsString(differ),
          testChangesAsString(map: ['a', 'b[null->2]'], previous: ['a'], additions: ['b[null->2]']),
        );
      });

      test('should handle changing key/values correctly', () {
        m[1] = 10;
        m[2] = 20;
        differ.check(m);

        m[2] = 10;
        m[1] = 20;
        differ.check(m);
        expect(
          kvChangesAsString(differ),
          testChangesAsString(
            map: ['1[10->20]', '2[20->10]'],
            previous: ['1[10->20]', '2[20->10]'],
            changes: ['1[10->20]', '2[20->10]'],
          ),
        );
      });

      test('should expose previous and current value', () {
        m[1] = 10;
        differ.check(m);

        m[1] = 20;
        differ.check(m);

        var calls = 0;
        differ.forEachChangedItem((record) {
          calls++;
          expect(record.previousValue, 10);
          expect(record.currentValue, 20);
        });
        // Not in Angular's spec: guards against the callback never running.
        expect(calls, 1);
      });

      test('should do basic map watching', () {
        differ.check(m);

        m['a'] = 'A';
        differ.check(m);
        expect(kvChangesAsString(differ), testChangesAsString(map: ['a[null->A]'], additions: ['a[null->A]']));

        m['b'] = 'B';
        differ.check(m);
        expect(
          kvChangesAsString(differ),
          testChangesAsString(map: ['a', 'b[null->B]'], previous: ['a'], additions: ['b[null->B]']),
        );

        m['b'] = 'BB';
        m['d'] = 'D';
        differ.check(m);
        expect(
          kvChangesAsString(differ),
          testChangesAsString(
            map: ['a', 'b[B->BB]', 'd[null->D]'],
            previous: ['a', 'b[B->BB]'],
            additions: ['d[null->D]'],
            changes: ['b[B->BB]'],
          ),
        );

        m.remove('b');
        differ.check(m);
        expect(
          kvChangesAsString(differ),
          testChangesAsString(
            map: ['a', 'd'],
            previous: ['a', 'b[BB->null]', 'd'],
            removals: ['b[BB->null]'],
          ),
        );

        m.clear();
        differ.check(m);
        expect(
          kvChangesAsString(differ),
          testChangesAsString(
            previous: ['a[A->null]', 'd[D->null]'],
            removals: ['a[A->null]', 'd[D->null]'],
          ),
        );
      });

      test('should not see a NaN value as a change', () {
        m['foo'] = double.nan;
        differ.check(m);

        differ.check(m);
        expect(kvChangesAsString(differ), testChangesAsString(map: ['foo'], previous: ['foo']));
      });

      test('should not report changes for an unchanged Map with a NaN key', () {
        m[double.nan] = 'NaN';
        m[1] = 'one';
        expect(differ.diff(m), isNotNull);
        final addedKeys = <num>[];
        differ.forEachAddedItem((record) => addedKeys.add(record.key! as num));
        expect(addedKeys, _jsNumbersEqual([double.nan, 1]));

        expect(differ.diff(m), isNull);

        final currentKeys = <num>[];
        differ.forEachItem((record) => currentKeys.add(record.key! as num));
        expect(currentKeys, _jsNumbersEqual([double.nan, 1]));
      });

      test('should work regardless key order', () {
        m['a'] = 0;
        m['b'] = 0;
        differ.check(m);

        m = <Object?, Object?>{};
        m['b'] = 1;
        m['a'] = 1;
        differ.check(m);

        expect(
          kvChangesAsString(differ),
          testChangesAsString(
            map: ['b[0->1]', 'a[0->1]'],
            previous: ['a[0->1]', 'b[0->1]'],
            changes: ['b[0->1]', 'a[0->1]'],
          ),
        );
      });

      group('JsObject changes', () {
        test('should support JS Object', () {
          const f = DefaultKeyValueDifferFactory();
          expect(f.supports(<String, Object?>{}), isTrue);
          expect(f.supports('not supported'), isFalse);
          expect(f.supports(0), isFalse);
          expect(f.supports(null), isFalse);
        });

        test('should do basic object watching', () {
          var m = <String, String>{};
          differ.check(m);

          m['a'] = 'A';
          differ.check(m);
          expect(kvChangesAsString(differ), testChangesAsString(map: ['a[null->A]'], additions: ['a[null->A]']));

          m['b'] = 'B';
          differ.check(m);
          expect(
            kvChangesAsString(differ),
            testChangesAsString(
              map: ['a', 'b[null->B]'],
              previous: ['a'],
              additions: ['b[null->B]'],
            ),
          );

          m['b'] = 'BB';
          m['d'] = 'D';
          differ.check(m);
          expect(
            kvChangesAsString(differ),
            testChangesAsString(
              map: ['a', 'b[B->BB]', 'd[null->D]'],
              previous: ['a', 'b[B->BB]'],
              additions: ['d[null->D]'],
              changes: ['b[B->BB]'],
            ),
          );

          m = <String, String>{};
          m['a'] = 'A';
          m['d'] = 'D';
          differ.check(m);
          expect(
            kvChangesAsString(differ),
            testChangesAsString(
              map: ['a', 'd'],
              previous: ['a', 'b[BB->null]', 'd'],
              removals: ['b[BB->null]'],
            ),
          );

          m = <String, String>{};
          differ.check(m);
          expect(
            kvChangesAsString(differ),
            testChangesAsString(
              previous: ['a[A->null]', 'd[D->null]'],
              removals: ['a[A->null]', 'd[D->null]'],
            ),
          );
        });

        test('should work regardless key order for object literals', () {
          differ.check(<String, Object?>{'a': 0, 'b': 0});
          differ.check(<String, Object?>{'b': 1, 'a': 1});

          expect(
            kvChangesAsString(differ),
            testChangesAsString(
              map: ['b[0->1]', 'a[0->1]'],
              previous: ['a[0->1]', 'b[0->1]'],
              changes: ['b[0->1]', 'a[0->1]'],
            ),
          );
        });

        // https://github.com/angular/angular/issues/14997
        test('should work with re-insertion of keys in object literals', () {
          differ.check(<String, Object?>{'a': 1, 'b': 2});
          differ.check(<String, Object?>{'b': 3, 'a': 2});
          differ.check(<String, Object?>{'a': 1, 'b': 2});

          expect(
            kvChangesAsString(differ),
            testChangesAsString(
              map: ['a[2->1]', 'b[3->2]'],
              previous: ['b[3->2]', 'a[2->1]'],
              changes: ['a[2->1]', 'b[3->2]'],
            ),
          );
        });

        test('should when the first item is moved', () {
          differ.check(<String, Object?>{'a': 'a', 'b': 'b'});
          differ.check(<String, Object?>{'c': 'c', 'a': 'a'});

          expect(
            kvChangesAsString(differ),
            testChangesAsString(
              map: ['c[null->c]', 'a'],
              previous: ['a', 'b[b->null]'],
              additions: ['c[null->c]'],
              removals: ['b[b->null]'],
            ),
          );
        });
      });

      group('diff', () {
        test('should return self when there is a change', () {
          m['a'] = 'A';
          expect(differ.diff(m), same(differ));
        });

        test('should return null when there is no change', () {
          m['a'] = 'A';
          differ.diff(m);
          expect(differ.diff(m), isNull);
        });

        test('should treat null as an empty list', () {
          m['a'] = 'A';
          differ.diff(m);
          expect(
            kvChangesAsString(differ.diff(null)!),
            testChangesAsString(previous: ['a[A->null]'], removals: ['a[A->null]']),
          );
        });

        test('should throw when given an invalid collection', () {
          expect(
            () => differ.diff('invalid'),
            throwsA(predicate((Object? e) => e.toString().contains("Error trying to diff 'invalid'"))),
          );
        });
      });
    });
  });
}
