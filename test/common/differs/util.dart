// Port of angular/packages/core/test/change_detection/util.ts and
// angular/packages/core/test/util/iterable.ts (TestIterable).
//
// Angular's spec helpers stringify change records as `item[prev->curr]`; the
// Dart records have no such `toString`, so the formatting lives here.
import 'dart:collection';

import 'package:ngx_next/src/common/differs/iterable_differs.dart';
import 'package:ngx_next/src/common/differs/keyvalue_differs.dart';
import 'package:ngx_next/src/common/util/js.dart';

/// Port of `TestIterable`: a non-List iterable whose backing list can be
/// swapped.
class TestIterable extends IterableBase<int> {
  List<int> list = <int>[];

  @override
  Iterator<int> get iterator => list.iterator;
}

/// JS `Array.prototype.join(', ')` (elements converted with `String(x)`).
String _join(List<Object?> list) => list.map(jsToString).join(', ');

String iterableDifferToString<V>(IterableChanges<V> iterableChanges) {
  final collection = <String>[];
  iterableChanges.forEachItem((record) => collection.add(_icrAsString(record)));

  final previous = <String>[];
  iterableChanges.forEachPreviousItem((record) => previous.add(_icrAsString(record)));

  final additions = <String>[];
  iterableChanges.forEachAddedItem((record) => additions.add(_icrAsString(record)));

  final moves = <String>[];
  iterableChanges.forEachMovedItem((record) => moves.add(_icrAsString(record)));

  final removals = <String>[];
  iterableChanges.forEachRemovedItem((record) => removals.add(_icrAsString(record)));

  final identityChanges = <String>[];
  iterableChanges.forEachIdentityChange((record) => identityChanges.add(_icrAsString(record)));

  return iterableChangesAsString(
    collection: collection,
    previous: previous,
    additions: additions,
    moves: moves,
    removals: removals,
    identityChanges: identityChanges,
  );
}

String _icrAsString<V>(IterableChangeRecord<V> icr) {
  return icr.previousIndex == icr.currentIndex
      ? stringify(icr.item)
      : '${stringify(icr.item)}[${stringify(icr.previousIndex)}->${stringify(icr.currentIndex)}]';
}

String iterableChangesAsString({
  List<Object?> collection = const <Object?>[],
  List<Object?> previous = const <Object?>[],
  List<Object?> additions = const <Object?>[],
  List<Object?> moves = const <Object?>[],
  List<Object?> removals = const <Object?>[],
  List<Object?> identityChanges = const <Object?>[],
}) {
  return 'collection: ${_join(collection)}\n'
      'previous: ${_join(previous)}\n'
      'additions: ${_join(additions)}\n'
      'moves: ${_join(moves)}\n'
      'removals: ${_join(removals)}\n'
      'identityChanges: ${_join(identityChanges)}\n';
}

String _kvcrAsString<K, V>(KeyValueChangeRecord<K, V> kvcr) {
  return jsObjectIs(kvcr.previousValue, kvcr.currentValue)
      ? stringify(kvcr.key)
      : '${stringify(kvcr.key)}[${stringify(kvcr.previousValue)}->${stringify(kvcr.currentValue)}]';
}

String kvChangesAsString<K, V>(KeyValueChanges<K, V> kvChanges) {
  final map = <String>[];
  final previous = <String>[];
  final changes = <String>[];
  final additions = <String>[];
  final removals = <String>[];

  kvChanges.forEachItem((r) => map.add(_kvcrAsString(r)));
  kvChanges.forEachPreviousItem((r) => previous.add(_kvcrAsString(r)));
  kvChanges.forEachChangedItem((r) => changes.add(_kvcrAsString(r)));
  kvChanges.forEachAddedItem((r) => additions.add(_kvcrAsString(r)));
  kvChanges.forEachRemovedItem((r) => removals.add(_kvcrAsString(r)));

  return testChangesAsString(map: map, previous: previous, additions: additions, changes: changes, removals: removals);
}

String testChangesAsString({
  List<Object?>? map,
  List<Object?>? previous,
  List<Object?>? additions,
  List<Object?>? changes,
  List<Object?>? removals,
}) {
  map ??= const <Object?>[];
  previous ??= const <Object?>[];
  additions ??= const <Object?>[];
  changes ??= const <Object?>[];
  removals ??= const <Object?>[];

  return 'map: ${_join(map)}\n'
      'previous: ${_join(previous)}\n'
      'additions: ${_join(additions)}\n'
      'changes: ${_join(changes)}\n'
      'removals: ${_join(removals)}\n';
}
