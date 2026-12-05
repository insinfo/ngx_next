// Port of angular/packages/core/src/change_detection/differs/default_iterable_differ.ts.
//
// `Object.is` comparisons use [jsObjectIs] (identity for objects, value
// equality for strings/numbers/records) and the duplicate map hashes keys
// accordingly, so Dart classes overriding `==` are still tracked by identity
// exactly like JS objects.
import 'dart:collection';

import '../errors.dart';
import '../util/js.dart';
import 'iterable_differs.dart';

class DefaultIterableDifferFactory implements IterableDifferFactory {
  const DefaultIterableDifferFactory();

  @override
  bool supports(Object? obj) => isListLikeIterable(obj);

  @override
  DefaultIterableDiffer<V> create<V>([TrackByFunction<V>? trackByFn]) => DefaultIterableDiffer<V>(trackByFn);
}

/// Angular's `isListLikeIterable`: arrays and iterables, but not maps.
bool isListLikeIterable(Object? obj) => obj is Iterable;

Object? _trackByIdentity(int index, Object? item) => item;

/// The default [IterableDiffer] implementation.
class DefaultIterableDiffer<V> implements IterableDiffer<V>, IterableChanges<V> {
  DefaultIterableDiffer([TrackByFunction<V>? trackByFn]) : _trackByFn = trackByFn ?? _trackByIdentity;

  int _length = 0;

  /// Number of items in the last checked collection.
  int get length => _length;

  Iterable<V>? _collection;

  /// The last checked collection.
  Iterable<V>? get collection => _collection;

  // Keeps track of the used records at any point in time (during & across `_check()` calls)
  _DuplicateMap<V>? _linkedRecords;
  // Keeps track of the removed records at any point in time during `_check()` calls.
  _DuplicateMap<V>? _unlinkedRecords;
  IterableChangeRecord_<V>? _previousItHead;
  IterableChangeRecord_<V>? _itHead;
  IterableChangeRecord_<V>? _itTail;
  IterableChangeRecord_<V>? _additionsHead;
  IterableChangeRecord_<V>? _additionsTail;
  IterableChangeRecord_<V>? _movesHead;
  IterableChangeRecord_<V>? _movesTail;
  IterableChangeRecord_<V>? _removalsHead;
  IterableChangeRecord_<V>? _removalsTail;
  // Keeps track of records where custom track by is the same, but item identity has changed
  IterableChangeRecord_<V>? _identityChangesHead;
  IterableChangeRecord_<V>? _identityChangesTail;
  final TrackByFunction<V> _trackByFn;

  @override
  void forEachItem(void Function(IterableChangeRecord_<V> record) fn) {
    for (var record = _itHead; record != null; record = record._next) {
      fn(record);
    }
  }

  @override
  void forEachOperation(void Function(IterableChangeRecord<V> item, int? previousIndex, int? currentIndex) fn) {
    var nextIt = _itHead;
    var nextRemove = _removalsHead;
    var addRemoveOffset = 0;
    List<int>? moveOffsets;
    while (nextIt != null || nextRemove != null) {
      // Figure out which is the next record to process
      // Order: remove, add, move
      final IterableChangeRecord_<V> record = nextRemove == null ||
              (nextIt != null &&
                  nextIt.currentIndex! < _getPreviousIndex(nextRemove, addRemoveOffset, moveOffsets)!)
          ? nextIt!
          : nextRemove;
      final adjPreviousIndex = _getPreviousIndex(record, addRemoveOffset, moveOffsets);
      final currentIndex = record.currentIndex;

      // consume the item, and adjust the addRemoveOffset and update moveDistance if necessary
      if (identical(record, nextRemove)) {
        addRemoveOffset--;
        nextRemove = nextRemove!._nextRemoved;
      } else {
        nextIt = nextIt!._next;
        if (record.previousIndex == null) {
          addRemoveOffset++;
        } else {
          // INVARIANT:  currentIndex < previousIndex
          moveOffsets ??= <int>[];
          final localMovePreviousIndex = adjPreviousIndex! - addRemoveOffset;
          final localCurrentIndex = currentIndex! - addRemoveOffset;
          if (localMovePreviousIndex != localCurrentIndex) {
            for (var i = 0; i < localMovePreviousIndex; i++) {
              int offset;
              if (i < moveOffsets.length) {
                offset = moveOffsets[i];
              } else {
                _setAt(moveOffsets, i, 0);
                offset = 0;
              }
              final index = offset + i;
              if (localCurrentIndex <= index && index < localMovePreviousIndex) {
                moveOffsets[i] = offset + 1;
              }
            }
            final previousIndex = record.previousIndex!;
            _setAt(moveOffsets, previousIndex, localCurrentIndex - localMovePreviousIndex);
          }
        }
      }

      if (adjPreviousIndex != currentIndex) fn(record, adjPreviousIndex, currentIndex);
    }
  }

  /// JS `array[i] = v`. JS would leave `undefined` holes when growing; they
  /// are filled with 0 here (Angular never reads a hole on valid inputs).
  static void _setAt(List<int> list, int i, int v) {
    while (list.length <= i) {
      list.add(0);
    }
    list[i] = v;
  }

  @override
  void forEachPreviousItem(void Function(IterableChangeRecord_<V> record) fn) {
    for (var record = _previousItHead; record != null; record = record._nextPrevious) {
      fn(record);
    }
  }

  @override
  void forEachAddedItem(void Function(IterableChangeRecord_<V> record) fn) {
    for (var record = _additionsHead; record != null; record = record._nextAdded) {
      fn(record);
    }
  }

  @override
  void forEachMovedItem(void Function(IterableChangeRecord_<V> record) fn) {
    for (var record = _movesHead; record != null; record = record._nextMoved) {
      fn(record);
    }
  }

  @override
  void forEachRemovedItem(void Function(IterableChangeRecord_<V> record) fn) {
    for (var record = _removalsHead; record != null; record = record._nextRemoved) {
      fn(record);
    }
  }

  @override
  void forEachIdentityChange(void Function(IterableChangeRecord_<V> record) fn) {
    for (var record = _identityChangesHead; record != null; record = record._nextIdentityChange) {
      fn(record);
    }
  }

  @override
  DefaultIterableDiffer<V>? diff(Object? collection) {
    collection ??= <V>[];
    if (!isListLikeIterable(collection)) {
      throw RuntimeError(RuntimeErrorCode.invalidDifferInput,
          "Error trying to diff '${stringify(collection)}'. Only arrays and iterables are allowed");
    }
    final Iterable<V> c = collection is Iterable<V> ? collection : (collection as Iterable<Object?>).cast<V>();
    return check(c) ? this : null;
  }

  void onDestroy() {}

  bool check(Iterable<V> collection) {
    _reset();

    var record = _itHead;
    var mayBeDirty = false;
    if (collection is List<V>) {
      _length = collection.length;
      for (var index = 0; index < _length; index++) {
        final item = collection[index];
        final itemTrackBy = _trackByFn(index, item);
        if (record == null || !jsObjectIs(record.trackById, itemTrackBy)) {
          record = _mismatch(record, item, itemTrackBy, index);
          mayBeDirty = true;
        } else {
          if (mayBeDirty) {
            // TODO(misko): can we limit this to duplicates only?
            record = _verifyReinsertion(record, item, itemTrackBy, index);
          }
          if (!jsObjectIs(record.item, item)) _addIdentityChange(record, item);
        }
        record = record._next;
      }
    } else {
      var index = 0;
      for (final item in collection) {
        final itemTrackBy = _trackByFn(index, item);
        if (record == null || !jsObjectIs(record.trackById, itemTrackBy)) {
          record = _mismatch(record, item, itemTrackBy, index);
          mayBeDirty = true;
        } else {
          if (mayBeDirty) {
            // TODO(misko): can we limit this to duplicates only?
            record = _verifyReinsertion(record, item, itemTrackBy, index);
          }
          if (!jsObjectIs(record.item, item)) _addIdentityChange(record, item);
        }
        record = record._next;
        index++;
      }
      _length = index;
    }

    _truncate(record);
    _collection = collection;
    return isDirty;
  }

  /// CollectionChanges is considered dirty if it has any additions, moves,
  /// removals, or identity changes.
  bool get isDirty =>
      _additionsHead != null || _movesHead != null || _removalsHead != null || _identityChangesHead != null;

  /// Reset the state of the change objects to show no changes. This means
  /// set previousKey to currentKey, and clear all of the queues (additions,
  /// moves, removals). Set the previousIndexes of moved and added items to
  /// their currentIndexes. Reset the list of additions, moves and removals.
  void _reset() {
    if (isDirty) {
      IterableChangeRecord_<V>? record;

      for (record = _previousItHead = _itHead; record != null; record = record._next) {
        record._nextPrevious = record._next;
      }

      for (record = _additionsHead; record != null; record = record._nextAdded) {
        record.previousIndex = record.currentIndex;
      }
      _additionsHead = _additionsTail = null;

      for (record = _movesHead; record != null; record = record._nextMoved) {
        record.previousIndex = record.currentIndex;
      }
      _movesHead = _movesTail = null;
      _removalsHead = _removalsTail = null;
      _identityChangesHead = _identityChangesTail = null;
    }
  }

  /// This is the core function which handles differences between collections.
  ///
  /// - `record` is the record which we saw at this position last time. If
  ///   null then it is a new item.
  /// - `item` is the current item in the collection
  /// - `index` is the position of the item in the collection
  IterableChangeRecord_<V> _mismatch(IterableChangeRecord_<V>? record, V item, Object? itemTrackBy, int index) {
    // The previous record after which we will append the current one.
    IterableChangeRecord_<V>? previousRecord;

    if (record == null) {
      previousRecord = _itTail;
    } else {
      previousRecord = record._prev;
      // Remove the record from the collection since we know it does not match the item.
      _remove(record);
    }

    // See if we have evicted the item, which used to be at some anterior position of _itHead list.
    record = _unlinkedRecords?.get(itemTrackBy, null);
    if (record != null) {
      // It is an item which we have evicted earlier: reinsert it back into the list.
      // But first we need to check if identity changed, so we can update in view if necessary.
      if (!jsObjectIs(record.item, item)) _addIdentityChange(record, item);

      _reinsertAfter(record, previousRecord, index);
    } else {
      // Attempt to see if the item is at some posterior position of _itHead list.
      record = _linkedRecords?.get(itemTrackBy, index);
      if (record != null) {
        // We have the item in _itHead at/after `index` position. We need to move it forward in the
        // collection.
        // But first we need to check if identity changed, so we can update in view if necessary.
        if (!jsObjectIs(record.item, item)) _addIdentityChange(record, item);

        _moveAfter(record, previousRecord, index);
      } else {
        // It is a new item: add it.
        record = _addAfter(IterableChangeRecord_<V>(item, itemTrackBy), previousRecord, index);
      }
    }
    return record;
  }

  /// This check is only needed if an array contains duplicates. (Short
  /// circuit of nothing dirty)
  ///
  /// Use case: `[a, a]` => `[b, a, a]`
  ///
  /// If we did not have this check then the insertion of `b` would:
  ///   1) evict first `a`
  ///   2) insert `b` at `0` index.
  ///   3) leave `a` at index `1` as is. <-- this is wrong!
  ///   3) reinsert `a` at index 2. <-- this is correct!
  IterableChangeRecord_<V> _verifyReinsertion(IterableChangeRecord_<V> record, V item, Object? itemTrackBy, int index) {
    final reinsertRecord = _unlinkedRecords?.get(itemTrackBy, null);
    if (reinsertRecord != null) {
      record = _reinsertAfter(reinsertRecord, record._prev, index);
    } else if (record.currentIndex != index) {
      record.currentIndex = index;
      _addToMoves(record, index);
    }
    return record;
  }

  /// Get rid of any excess [IterableChangeRecord_]s from the previous
  /// collection.
  void _truncate(IterableChangeRecord_<V>? record) {
    // Anything after that needs to be removed;
    while (record != null) {
      final nextRecord = record._next;
      _addToRemovals(_unlink(record));
      record = nextRecord;
    }
    _unlinkedRecords?.clear();

    _additionsTail?._nextAdded = null;
    _movesTail?._nextMoved = null;
    _itTail?._next = null;
    _removalsTail?._nextRemoved = null;
    _identityChangesTail?._nextIdentityChange = null;
  }

  IterableChangeRecord_<V> _reinsertAfter(
      IterableChangeRecord_<V> record, IterableChangeRecord_<V>? prevRecord, int index) {
    _unlinkedRecords?.remove(record);
    final prev = record._prevRemoved;
    final next = record._nextRemoved;

    if (prev == null) {
      _removalsHead = next;
    } else {
      prev._nextRemoved = next;
    }
    if (next == null) {
      _removalsTail = prev;
    } else {
      next._prevRemoved = prev;
    }

    _insertAfter(record, prevRecord, index);
    _addToMoves(record, index);
    return record;
  }

  IterableChangeRecord_<V> _moveAfter(IterableChangeRecord_<V> record, IterableChangeRecord_<V>? prevRecord, int index) {
    _unlink(record);
    _insertAfter(record, prevRecord, index);
    _addToMoves(record, index);
    return record;
  }

  IterableChangeRecord_<V> _addAfter(IterableChangeRecord_<V> record, IterableChangeRecord_<V>? prevRecord, int index) {
    _insertAfter(record, prevRecord, index);

    final tail = _additionsTail;
    if (tail == null) {
      _additionsTail = _additionsHead = record;
    } else {
      _additionsTail = tail._nextAdded = record;
    }
    return record;
  }

  IterableChangeRecord_<V> _insertAfter(
      IterableChangeRecord_<V> record, IterableChangeRecord_<V>? prevRecord, int index) {
    final next = prevRecord == null ? _itHead : prevRecord._next;
    record._next = next;
    record._prev = prevRecord;
    if (next == null) {
      _itTail = record;
    } else {
      next._prev = record;
    }
    if (prevRecord == null) {
      _itHead = record;
    } else {
      prevRecord._next = record;
    }

    (_linkedRecords ??= _DuplicateMap<V>()).put(record);

    record.currentIndex = index;
    return record;
  }

  IterableChangeRecord_<V> _remove(IterableChangeRecord_<V> record) => _addToRemovals(_unlink(record));

  IterableChangeRecord_<V> _unlink(IterableChangeRecord_<V> record) {
    _linkedRecords?.remove(record);

    final prev = record._prev;
    final next = record._next;

    if (prev == null) {
      _itHead = next;
    } else {
      prev._next = next;
    }
    if (next == null) {
      _itTail = prev;
    } else {
      next._prev = prev;
    }

    return record;
  }

  IterableChangeRecord_<V> _addToMoves(IterableChangeRecord_<V> record, int toIndex) {
    if (record.previousIndex == toIndex) return record;

    final tail = _movesTail;
    if (tail == null) {
      _movesTail = _movesHead = record;
    } else {
      _movesTail = tail._nextMoved = record;
    }

    return record;
  }

  IterableChangeRecord_<V> _addToRemovals(IterableChangeRecord_<V> record) {
    (_unlinkedRecords ??= _DuplicateMap<V>()).put(record);
    record.currentIndex = null;
    record._nextRemoved = null;

    final tail = _removalsTail;
    if (tail == null) {
      _removalsTail = _removalsHead = record;
      record._prevRemoved = null;
    } else {
      record._prevRemoved = tail;
      _removalsTail = tail._nextRemoved = record;
    }
    return record;
  }

  IterableChangeRecord_<V> _addIdentityChange(IterableChangeRecord_<V> record, V item) {
    record.item = item;
    final tail = _identityChangesTail;
    if (tail == null) {
      _identityChangesTail = _identityChangesHead = record;
    } else {
      _identityChangesTail = tail._nextIdentityChange = record;
    }
    return record;
  }
}

// ignore: camel_case_types
class IterableChangeRecord_<V> implements IterableChangeRecord<V> {
  IterableChangeRecord_(this.item, this.trackById);

  @override
  int? currentIndex;
  @override
  int? previousIndex;

  IterableChangeRecord_<V>? _nextPrevious;
  IterableChangeRecord_<V>? _prev;
  IterableChangeRecord_<V>? _next;
  IterableChangeRecord_<V>? _prevDup;
  IterableChangeRecord_<V>? _nextDup;
  IterableChangeRecord_<V>? _prevRemoved;
  IterableChangeRecord_<V>? _nextRemoved;
  IterableChangeRecord_<V>? _nextAdded;
  IterableChangeRecord_<V>? _nextMoved;
  IterableChangeRecord_<V>? _nextIdentityChange;

  @override
  V item;
  @override
  final Object? trackById;

}

// A linked list of IterableChangeRecords with the same IterableChangeRecord_.item
class _DuplicateItemRecordList<V> {
  IterableChangeRecord_<V>? _head;
  IterableChangeRecord_<V>? _tail;

  /// Append the record to the list of duplicates.
  ///
  /// Note: by design all records in the list of duplicates hold the same
  /// value in record.item.
  void add(IterableChangeRecord_<V> record) {
    final tail = _tail;
    if (_head == null) {
      _head = _tail = record;
      record._nextDup = null;
      record._prevDup = null;
    } else {
      tail!._nextDup = record;
      record._prevDup = tail;
      record._nextDup = null;
      _tail = record;
    }
  }

  // Returns a IterableChangeRecord_ having IterableChangeRecord_.trackById == trackById and
  // IterableChangeRecord_.currentIndex >= atOrAfterIndex
  IterableChangeRecord_<V>? get(Object? trackById, int? atOrAfterIndex) {
    for (var record = _head; record != null; record = record._nextDup) {
      if ((atOrAfterIndex == null || atOrAfterIndex <= record.currentIndex!) &&
          jsObjectIs(record.trackById, trackById)) {
        return record;
      }
    }
    return null;
  }

  /// Remove one [IterableChangeRecord_] from the list of duplicates.
  ///
  /// Returns whether the list of duplicates is empty.
  bool remove(IterableChangeRecord_<V> record) {
    final prev = record._prevDup;
    final next = record._nextDup;
    if (prev == null) {
      _head = next;
    } else {
      prev._nextDup = next;
    }
    if (next == null) {
      _tail = prev;
    } else {
      next._prevDup = prev;
    }
    return _head == null;
  }
}

class _DuplicateMap<V> {
  // JS `Map` keys use SameValueZero: identity for objects, value for
  // primitives.
  final HashMap<Object?, _DuplicateItemRecordList<V>> map =
      HashMap<Object?, _DuplicateItemRecordList<V>>(equals: _sameValueZero, hashCode: jsIdentityHash);

  void put(IterableChangeRecord_<V> record) {
    final key = record.trackById;
    var duplicates = map[key];
    if (duplicates == null) {
      duplicates = _DuplicateItemRecordList<V>();
      map[key] = duplicates;
    }
    duplicates.add(record);
  }

  /// Retrieve the `value` using key. Because the IterableChangeRecord_ value
  /// may be one which we have already iterated over, we use the
  /// `atOrAfterIndex` to pretend it is not there yet.
  IterableChangeRecord_<V>? get(Object? trackById, int? atOrAfterIndex) =>
      map[trackById]?.get(trackById, atOrAfterIndex);

  /// Removes a [IterableChangeRecord_] from the list of duplicates.
  ///
  /// The list of duplicates also is removed from the map if it gets empty.
  IterableChangeRecord_<V> remove(IterableChangeRecord_<V> record) {
    final key = record.trackById;
    final recordList = map[key]!;
    // Remove the list of duplicates when it gets empty
    if (recordList.remove(record)) map.remove(key);
    return record;
  }

  bool get isEmpty => map.isEmpty;

  void clear() => map.clear();
}

bool _sameValueZero(Object? a, Object? b) {
  if (a is num && b is num && a == 0 && b == 0) return true;
  return jsObjectIs(a, b);
}

int? _getPreviousIndex(IterableChangeRecord<Object?> item, int addRemoveOffset, List<int>? moveOffsets) {
  final previousIndex = item.previousIndex;
  if (previousIndex == null) return previousIndex;
  var moveOffset = 0;
  if (moveOffsets != null && previousIndex < moveOffsets.length) {
    moveOffset = moveOffsets[previousIndex];
  }
  return previousIndex + addRemoveOffset + moveOffset;
}
