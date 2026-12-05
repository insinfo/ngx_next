// Port of angular/packages/core/test/change_detection/differs/default_iterable_differ_spec.ts.
import 'package:ngx_next/src/common/differs/default_iterable_differ.dart';
import 'package:ngx_next/src/common/differs/iterable_differs.dart';
import 'package:test/test.dart';

import 'util.dart';

abstract class _Identified {
  String get id;
}

class ItemWithId implements _Identified {
  ItemWithId(this.id);

  @override
  final String id;

  @override
  String toString() => '{id: $id}';
}

class ComplexItem implements _Identified {
  ComplexItem(this.id, this.color);

  @override
  final String id;
  final String color;

  @override
  String toString() => '{id: $id, color: $color}';
}

/// JS `arr.splice(index, 0, value)`: clamps the index to the array bounds.
void _jsInsert(List<int> arr, int index, int value) {
  arr.insert(index < 0 ? 0 : (index > arr.length ? arr.length : index), value);
}

String _stringifyItemChange(IterableChangeRecord<Object?> record, int? p, int? c, int? originalIndex) {
  final suffix = originalIndex == null ? '' : ' [o=$originalIndex]';
  final value = record.item;
  if (record.currentIndex == null) {
    return 'REMOVE $value ($p -> VOID)$suffix';
  } else if (record.previousIndex == null) {
    return 'INSERT $value (VOID -> $c)$suffix';
  } else {
    return 'MOVE $value ($p -> $c)$suffix';
  }
}

int _modifyArrayUsingOperation(List<int> arr, List<int> endData, int? prev, int? next) {
  int value;
  if (prev == null) {
    // "next" index is guaranteed to be set since the previous index is
    // not defined and therefore a new entry is added.
    value = endData[next!];
    _jsInsert(arr, next, value);
  } else if (next == null) {
    value = arr[prev];
    arr.removeAt(prev);
  } else {
    value = arr[prev];
    arr.removeAt(prev);
    _jsInsert(arr, next, value);
  }
  return value;
}

// TODO(vicb): UnmodifiableListView / frozen object when implemented
void main() {
  group('iterable differ', () {
    group('DefaultIterableDiffer', () {
      late DefaultIterableDiffer<Object?> differ;

      setUp(() {
        differ = DefaultIterableDiffer<Object?>();
      });

      test('should support list and iterables', () {
        const f = DefaultIterableDifferFactory();
        expect(f.supports(<Object?>[]), isTrue);
        expect(f.supports(TestIterable()), isTrue);
        expect(f.supports(<Object?, Object?>{}), isFalse);
        expect(f.supports(null), isFalse);
      });

      test('should support iterables', () {
        final l = TestIterable();

        differ.check(l);
        expect(iterableDifferToString(differ), iterableChangesAsString(collection: []));

        l.list = [1];
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(collection: ['1[null->0]'], additions: ['1[null->0]']),
        );

        l.list = [2, 1];
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['2[null->0]', '1[0->1]'],
            previous: ['1[0->1]'],
            additions: ['2[null->0]'],
            moves: ['1[0->1]'],
          ),
        );
      });

      test('should detect additions', () {
        final l = <Object?>[];
        differ.check(l);
        expect(iterableDifferToString(differ), iterableChangesAsString(collection: []));

        l.add('a');
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(collection: ['a[null->0]'], additions: ['a[null->0]']),
        );

        l.add('b');
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['a', 'b[null->1]'],
            previous: ['a'],
            additions: ['b[null->1]'],
          ),
        );
      });

      test('should support changing the reference', () {
        var l = <Object?>[0];
        differ.check(l);

        l = <Object?>[1, 0];
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['1[null->0]', '0[0->1]'],
            previous: ['0[0->1]'],
            additions: ['1[null->0]'],
            moves: ['0[0->1]'],
          ),
        );

        l = <Object?>[2, 1, 0];
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['2[null->0]', '1[0->1]', '0[1->2]'],
            previous: ['1[0->1]', '0[1->2]'],
            additions: ['2[null->0]'],
            moves: ['1[0->1]', '0[1->2]'],
          ),
        );
      });

      test('should handle swapping element', () {
        final l = <Object?>[1, 2];
        differ.check(l);

        l.clear();
        l.add(2);
        l.add(1);
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['2[1->0]', '1[0->1]'],
            previous: ['1[0->1]', '2[1->0]'],
            moves: ['2[1->0]', '1[0->1]'],
          ),
        );
      });

      test('should handle incremental swapping element', () {
        final l = <Object?>['a', 'b', 'c'];
        differ.check(l);

        l.removeAt(1);
        l.insert(0, 'b');
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['b[1->0]', 'a[0->1]', 'c'],
            previous: ['a[0->1]', 'b[1->0]', 'c'],
            moves: ['b[1->0]', 'a[0->1]'],
          ),
        );

        l.removeAt(1);
        l.add('a');
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['b', 'c[2->1]', 'a[1->2]'],
            previous: ['b', 'a[1->2]', 'c[2->1]'],
            moves: ['c[2->1]', 'a[1->2]'],
          ),
        );
      });

      test('should detect changes in list', () {
        final l = <Object?>[];
        differ.check(l);

        l.add('a');
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(collection: ['a[null->0]'], additions: ['a[null->0]']),
        );

        l.add('b');
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['a', 'b[null->1]'],
            previous: ['a'],
            additions: ['b[null->1]'],
          ),
        );

        l.add('c');
        l.add('d');
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['a', 'b', 'c[null->2]', 'd[null->3]'],
            previous: ['a', 'b'],
            additions: ['c[null->2]', 'd[null->3]'],
          ),
        );

        l.removeAt(2);
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['a', 'b', 'd[3->2]'],
            previous: ['a', 'b', 'c[2->null]', 'd[3->2]'],
            moves: ['d[3->2]'],
            removals: ['c[2->null]'],
          ),
        );

        l.clear();
        l.add('d');
        l.add('c');
        l.add('b');
        l.add('a');
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['d[2->0]', 'c[null->1]', 'b[1->2]', 'a[0->3]'],
            previous: ['a[0->3]', 'b[1->2]', 'd[2->0]'],
            additions: ['c[null->1]'],
            moves: ['d[2->0]', 'b[1->2]', 'a[0->3]'],
          ),
        );
      });

      test('should ignore [NaN] != [NaN]', () {
        final l = <Object?>[double.nan];
        differ.check(l);
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(collection: [double.nan], previous: [double.nan]),
        );
      });

      test('should detect [NaN] moves', () {
        final l = <Object?>[double.nan, double.nan];
        differ.check(l);

        l.insert(0, 'foo');
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['foo[null->0]', 'NaN[0->1]', 'NaN[1->2]'],
            previous: ['NaN[0->1]', 'NaN[1->2]'],
            additions: ['foo[null->0]'],
            moves: ['NaN[0->1]', 'NaN[1->2]'],
          ),
        );
      });

      test('should remove and add same item', () {
        final l = <Object?>['a', 'b', 'c'];
        differ.check(l);

        l.removeAt(1);
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['a', 'c[2->1]'],
            previous: ['a', 'b[1->null]', 'c[2->1]'],
            moves: ['c[2->1]'],
            removals: ['b[1->null]'],
          ),
        );

        l.insert(1, 'b');
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['a', 'b[null->1]', 'c[1->2]'],
            previous: ['a', 'c[1->2]'],
            additions: ['b[null->1]'],
            moves: ['c[1->2]'],
          ),
        );
      });

      test('should support duplicates', () {
        final l = <Object?>['a', 'a', 'a', 'b', 'b'];
        differ.check(l);

        l.removeAt(0);
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['a', 'a', 'b[3->2]', 'b[4->3]'],
            previous: ['a', 'a', 'a[2->null]', 'b[3->2]', 'b[4->3]'],
            moves: ['b[3->2]', 'b[4->3]'],
            removals: ['a[2->null]'],
          ),
        );
      });

      test('should support insertions/moves', () {
        final l = <Object?>['a', 'a', 'b', 'b'];
        differ.check(l);

        l.insert(0, 'b');
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['b[2->0]', 'a[0->1]', 'a[1->2]', 'b', 'b[null->4]'],
            previous: ['a[0->1]', 'a[1->2]', 'b[2->0]', 'b'],
            additions: ['b[null->4]'],
            moves: ['b[2->0]', 'a[0->1]', 'a[1->2]'],
          ),
        );
      });

      test('should not report unnecessary moves', () {
        final l = <Object?>['a', 'b', 'c'];
        differ.check(l);

        l.clear();
        l.add('b');
        l.add('a');
        l.add('c');
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['b[1->0]', 'a[0->1]', 'c'],
            previous: ['a[0->1]', 'b[1->0]', 'c'],
            moves: ['b[1->0]', 'a[0->1]'],
          ),
        );
      });

      // https://github.com/angular/angular/issues/17852
      test('support re-insertion', () {
        final l = <Object?>['a', '*', '*', 'd', '-', '-', '-', 'e'];
        differ.check(l);
        l[1] = 'b';
        l[5] = 'c';
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['a', 'b[null->1]', '*[1->2]', 'd', '-', 'c[null->5]', '-[5->6]', 'e'],
            previous: ['a', '*[1->2]', '*[2->null]', 'd', '-', '-[5->6]', '-[6->null]', 'e'],
            additions: ['b[null->1]', 'c[null->5]'],
            moves: ['*[1->2]', '-[5->6]'],
            removals: ['*[2->null]', '-[6->null]'],
          ),
        );
      });

      group('forEachOperation', () {
        List<String> collectOperations(List<int> startData, List<int> endData) {
          final operations = <String>[];
          differ.forEachOperation((item, prev, next) {
            _modifyArrayUsingOperation(startData, endData, prev, next);
            operations.add(_stringifyItemChange(item, prev, next, item.previousIndex));
          });
          return operations;
        }

        test('should trigger a series of insert/move/remove changes for inputs that have been diffed', () {
          final startData = <int>[0, 1, 2, 3, 4, 5];
          final endData = <int>[6, 2, 7, 0, 4, 8];

          differ = differ.diff(startData)!;
          differ = differ.diff(endData)!;

          final operations = collectOperations(startData, endData);

          expect(operations, [
            'INSERT 6 (VOID -> 0)',
            'MOVE 2 (3 -> 1) [o=2]',
            'INSERT 7 (VOID -> 2)',
            'REMOVE 1 (4 -> VOID) [o=1]',
            'REMOVE 3 (4 -> VOID) [o=3]',
            'REMOVE 5 (5 -> VOID) [o=5]',
            'INSERT 8 (VOID -> 5)',
          ]);

          expect(startData, endData);
        });

        test('should consider inserting/removing/moving items with respect to items that have not moved at all', () {
          final startData = <int>[0, 1, 2, 3];
          final endData = <int>[2, 1];

          differ = differ.diff(startData)!;
          differ = differ.diff(endData)!;

          final operations = collectOperations(startData, endData);

          expect(operations, [
            'REMOVE 0 (0 -> VOID) [o=0]',
            'MOVE 2 (1 -> 0) [o=2]',
            'REMOVE 3 (2 -> VOID) [o=3]',
          ]);

          expect(startData, endData);
        });

        test('should be able to manage operations within a criss/cross of move operations', () {
          final startData = <int>[1, 2, 3, 4, 5, 6];
          final endData = <int>[3, 6, 4, 9, 1, 2];

          differ = differ.diff(startData)!;
          differ = differ.diff(endData)!;

          final operations = collectOperations(startData, endData);

          expect(operations, [
            'MOVE 3 (2 -> 0) [o=2]',
            'MOVE 6 (5 -> 1) [o=5]',
            'MOVE 4 (4 -> 2) [o=3]',
            'INSERT 9 (VOID -> 3)',
            'REMOVE 5 (6 -> VOID) [o=4]',
          ]);

          expect(startData, endData);
        });

        test('should skip moves for multiple nodes that have not moved', () {
          final startData = <int>[0, 1, 2, 3, 4];
          final endData = <int>[4, 1, 2, 3, 0, 5];

          differ = differ.diff(startData)!;
          differ = differ.diff(endData)!;

          final operations = collectOperations(startData, endData);

          expect(operations, [
            'MOVE 4 (4 -> 0) [o=4]',
            'MOVE 1 (2 -> 1) [o=1]',
            'MOVE 2 (3 -> 2) [o=2]',
            'MOVE 3 (4 -> 3) [o=3]',
            'INSERT 5 (VOID -> 5)',
          ]);

          expect(startData, endData);
        });

        test('should not fail', () {
          final startData = <int>[0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];
          final endData = <int>[10, 11, 1, 5, 7, 8, 0, 5, 3, 6];

          differ = differ.diff(startData)!;
          differ = differ.diff(endData)!;

          final operations = collectOperations(startData, endData);

          expect(operations, [
            'MOVE 10 (10 -> 0) [o=10]',
            'MOVE 11 (11 -> 1) [o=11]',
            'MOVE 1 (3 -> 2) [o=1]',
            'MOVE 5 (7 -> 3) [o=5]',
            'MOVE 7 (9 -> 4) [o=7]',
            'MOVE 8 (10 -> 5) [o=8]',
            'REMOVE 2 (7 -> VOID) [o=2]',
            'INSERT 5 (VOID -> 7)',
            'REMOVE 4 (9 -> VOID) [o=4]',
            'REMOVE 9 (10 -> VOID) [o=9]',
          ]);

          expect(startData, endData);
        });

        test('should trigger nothing when the list is completely full of replaced items that are tracked by the index',
            () {
          differ = DefaultIterableDiffer<Object?>((int index, Object? item) => index);

          final startData = <int>[1, 2, 3, 4];
          final endData = <int>[5, 6, 7, 8];

          differ = differ.diff(startData)!;
          differ = differ.diff(endData)!;

          final operations = collectOperations(startData, endData);

          expect(operations, isEmpty);
        });
      });

      group('diff', () {
        test('should return self when there is a change', () {
          expect(differ.diff(<Object?>['a', 'b']), same(differ));
        });

        test('should return null when there is no change', () {
          differ.diff(<Object?>['a', 'b']);
          expect(differ.diff(<Object?>['a', 'b']), isNull);
        });

        test('should treat null as an empty list', () {
          differ.diff(<Object?>['a', 'b']);
          expect(
            iterableDifferToString(differ.diff(null)!),
            iterableChangesAsString(
              previous: ['a[0->null]', 'b[1->null]'],
              removals: ['a[0->null]', 'b[1->null]'],
            ),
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

    group('trackBy function by id', () {
      late DefaultIterableDiffer<_Identified> differ;

      Object? trackByItemId(int index, _Identified item) => item.id;

      List<_Identified> buildItemList(List<String> list) => <_Identified>[for (final val in list) ItemWithId(val)];

      setUp(() {
        differ = DefaultIterableDiffer<_Identified>(trackByItemId);
      });

      test('should treat the collection as dirty if identity changes', () {
        differ.diff(buildItemList(['a']));
        expect(differ.diff(buildItemList(['a'])), same(differ));
      });

      test('should treat seen records as identity changes, not additions', () {
        var l = buildItemList(['a', 'b', 'c']);
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['{id: a}[null->0]', '{id: b}[null->1]', '{id: c}[null->2]'],
            additions: ['{id: a}[null->0]', '{id: b}[null->1]', '{id: c}[null->2]'],
          ),
        );

        l = buildItemList(['a', 'b', 'c']);
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['{id: a}', '{id: b}', '{id: c}'],
            identityChanges: ['{id: a}', '{id: b}', '{id: c}'],
            previous: ['{id: a}', '{id: b}', '{id: c}'],
          ),
        );
      });

      test('should have updated properties in identity change collection', () {
        var l = <_Identified>[ComplexItem('a', 'blue'), ComplexItem('b', 'yellow')];
        differ.check(l);

        l = <_Identified>[ComplexItem('a', 'orange'), ComplexItem('b', 'red')];
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['{id: a, color: orange}', '{id: b, color: red}'],
            identityChanges: ['{id: a, color: orange}', '{id: b, color: red}'],
            previous: ['{id: a, color: orange}', '{id: b, color: red}'],
          ),
        );
      });

      test('should track moves normally', () {
        var l = buildItemList(['a', 'b', 'c']);
        differ.check(l);

        l = buildItemList(['b', 'a', 'c']);
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['{id: b}[1->0]', '{id: a}[0->1]', '{id: c}'],
            identityChanges: ['{id: b}[1->0]', '{id: a}[0->1]', '{id: c}'],
            previous: ['{id: a}[0->1]', '{id: b}[1->0]', '{id: c}'],
            moves: ['{id: b}[1->0]', '{id: a}[0->1]'],
          ),
        );
      });

      test('should track duplicate reinsertion normally', () {
        var l = buildItemList(['a', 'a']);
        differ.check(l);

        l = buildItemList(['b', 'a', 'a']);
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['{id: b}[null->0]', '{id: a}[0->1]', '{id: a}[1->2]'],
            identityChanges: ['{id: a}[0->1]', '{id: a}[1->2]'],
            previous: ['{id: a}[0->1]', '{id: a}[1->2]'],
            moves: ['{id: a}[0->1]', '{id: a}[1->2]'],
            additions: ['{id: b}[null->0]'],
          ),
        );
      });

      test('should keep the order of duplicates', () {
        final l1 = <_Identified>[
          ComplexItem('a', 'blue'),
          ComplexItem('b', 'yellow'),
          ComplexItem('c', 'orange'),
          ComplexItem('a', 'red'),
        ];
        differ.check(l1);

        final l2 = <_Identified>[
          ComplexItem('b', 'yellow'),
          ComplexItem('a', 'blue'),
          ComplexItem('c', 'orange'),
          ComplexItem('a', 'red'),
        ];
        differ.check(l2);

        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: [
              '{id: b, color: yellow}[1->0]',
              '{id: a, color: blue}[0->1]',
              '{id: c, color: orange}',
              '{id: a, color: red}',
            ],
            identityChanges: [
              '{id: b, color: yellow}[1->0]',
              '{id: a, color: blue}[0->1]',
              '{id: c, color: orange}',
              '{id: a, color: red}',
            ],
            previous: [
              '{id: a, color: blue}[0->1]',
              '{id: b, color: yellow}[1->0]',
              '{id: c, color: orange}',
              '{id: a, color: red}',
            ],
            moves: ['{id: b, color: yellow}[1->0]', '{id: a, color: blue}[0->1]'],
          ),
        );
      });

      test('should not have identity changed', () {
        final l1 = <_Identified>[
          ComplexItem('a', 'blue'),
          ComplexItem('b', 'yellow'),
          ComplexItem('c', 'orange'),
          ComplexItem('a', 'red'),
        ];
        differ.check(l1);

        final l2 = <_Identified>[l1[1], l1[0], l1[2], l1[3]];
        differ.check(l2);

        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: [
              '{id: b, color: yellow}[1->0]',
              '{id: a, color: blue}[0->1]',
              '{id: c, color: orange}',
              '{id: a, color: red}',
            ],
            previous: [
              '{id: a, color: blue}[0->1]',
              '{id: b, color: yellow}[1->0]',
              '{id: c, color: orange}',
              '{id: a, color: red}',
            ],
            moves: ['{id: b, color: yellow}[1->0]', '{id: a, color: blue}[0->1]'],
          ),
        );
      });

      test('should track removals normally', () {
        final l = buildItemList(['a', 'b', 'c']);
        differ.check(l);

        l.removeAt(2);
        differ.check(l);
        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['{id: a}', '{id: b}'],
            previous: ['{id: a}', '{id: b}', '{id: c}[2->null]'],
            removals: ['{id: c}[2->null]'],
          ),
        );
      });
    });

    group('trackBy function by index', () {
      late DefaultIterableDiffer<String> differ;

      Object? trackByIndex(int index, String item) => index;

      setUp(() {
        differ = DefaultIterableDiffer<String>(trackByIndex);
      });

      test('should track removals normally', () {
        differ.check(['a', 'b', 'c', 'd']);
        differ.check(['e', 'f', 'g', 'h']);
        differ.check(['e', 'f', 'h']);

        expect(
          iterableDifferToString(differ),
          iterableChangesAsString(
            collection: ['e', 'f', 'h'],
            previous: ['e', 'f', 'h', 'h[3->null]'],
            removals: ['h[3->null]'],
            identityChanges: ['h'],
          ),
        );
      });
    });
  });
}
