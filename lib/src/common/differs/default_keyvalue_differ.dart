// Port of angular/packages/core/src/change_detection/differs/default_keyvalue_differ.ts.
//
// JS objects and `Map`s are both Dart [Map]s. Keys are compared with JS
// semantics (`Object.is`: identity for objects, value for primitives).
import 'dart:collection';

import '../errors.dart';
import '../util/js.dart';
import 'keyvalue_differs.dart';

class DefaultKeyValueDifferFactory implements KeyValueDifferFactory {
  const DefaultKeyValueDifferFactory();

  @override
  bool supports(Object? obj) => obj is Map;

  @override
  KeyValueDiffer<K, V> create<K, V>() => DefaultKeyValueDiffer<K, V>();
}

class DefaultKeyValueDiffer<K, V> implements KeyValueDiffer<K, V>, KeyValueChanges<K, V> {
  final HashMap<Object?, KeyValueChangeRecord_<K, V>> _records =
      HashMap<Object?, KeyValueChangeRecord_<K, V>>(equals: _sameValueZero, hashCode: jsIdentityHash);
  KeyValueChangeRecord_<K, V>? _mapHead;
  // _appendAfter is used in the check loop
  KeyValueChangeRecord_<K, V>? _appendAfter;
  KeyValueChangeRecord_<K, V>? _previousMapHead;
  KeyValueChangeRecord_<K, V>? _changesHead;
  KeyValueChangeRecord_<K, V>? _changesTail;
  KeyValueChangeRecord_<K, V>? _additionsHead;
  KeyValueChangeRecord_<K, V>? _additionsTail;
  KeyValueChangeRecord_<K, V>? _removalsHead;

  bool get isDirty => _additionsHead != null || _changesHead != null || _removalsHead != null;

  @override
  void forEachItem(void Function(KeyValueChangeRecord<K, V> r) fn) {
    for (var record = _mapHead; record != null; record = record._next) {
      fn(record);
    }
  }

  @override
  void forEachPreviousItem(void Function(KeyValueChangeRecord<K, V> r) fn) {
    for (var record = _previousMapHead; record != null; record = record._nextPrevious) {
      fn(record);
    }
  }

  @override
  void forEachChangedItem(void Function(KeyValueChangeRecord<K, V> r) fn) {
    for (var record = _changesHead; record != null; record = record._nextChanged) {
      fn(record);
    }
  }

  @override
  void forEachAddedItem(void Function(KeyValueChangeRecord<K, V> r) fn) {
    for (var record = _additionsHead; record != null; record = record._nextAdded) {
      fn(record);
    }
  }

  @override
  void forEachRemovedItem(void Function(KeyValueChangeRecord<K, V> r) fn) {
    for (var record = _removalsHead; record != null; record = record._nextRemoved) {
      fn(record);
    }
  }

  @override
  DefaultKeyValueDiffer<K, V>? diff(Object? map) {
    if (map == null) {
      map = <K, V>{};
    } else if (map is! Map) {
      throw RuntimeError(RuntimeErrorCode.invalidDifferInput,
          "Error trying to diff '${stringify(map)}'. Only maps and objects are allowed");
    }
    return check(map as Map<Object?, Object?>) ? this : null;
  }

  /// Check the current state of the map vs the previous. The algorithm is
  /// optimised for when the keys do no change.
  bool check(Map<Object?, Object?> map) {
    _reset();

    var insertBefore = _mapHead;
    _appendAfter = null;

    map.forEach((key, value) {
      final k = key as K;
      final v = value as V;
      if (insertBefore != null && jsObjectIs(insertBefore!.key, k)) {
        _maybeAddToChanges(insertBefore!, v);
        _appendAfter = insertBefore;
        insertBefore = insertBefore!._next;
      } else {
        final record = _getOrCreateRecordForKey(k, v);
        insertBefore = _insertBeforeOrAppend(insertBefore, record);
      }
    });

    // Items remaining at the end of the list have been deleted
    final removed = insertBefore;
    if (removed != null) {
      removed._prev?._next = null;

      _removalsHead = removed;

      for (KeyValueChangeRecord_<K, V>? record = removed; record != null; record = record._nextRemoved) {
        if (identical(record, _mapHead)) _mapHead = null;
        _records.remove(record.key);
        record._nextRemoved = record._next;
        record.previousValue = record.currentValue;
        record.currentValue = null;
        record._prev = null;
        record._next = null;
      }
    }

    // Make sure tails have no next records from previous runs
    _changesTail?._nextChanged = null;
    _additionsTail?._nextAdded = null;

    return isDirty;
  }

  /// Inserts a record before `before` or append at the end of the list when
  /// `before` is null.
  ///
  /// Notes:
  /// - This method appends at `this._appendAfter`,
  /// - This method updates `this._appendAfter`,
  /// - The return value is the new value for the insertion pointer.
  KeyValueChangeRecord_<K, V>? _insertBeforeOrAppend(
      KeyValueChangeRecord_<K, V>? before, KeyValueChangeRecord_<K, V> record) {
    if (before != null) {
      final prev = before._prev;
      record._next = before;
      record._prev = prev;
      before._prev = record;
      if (prev != null) prev._next = record;
      if (identical(before, _mapHead)) _mapHead = record;

      _appendAfter = before;
      return before;
    }

    final appendAfter = _appendAfter;
    if (appendAfter != null) {
      appendAfter._next = record;
      record._prev = appendAfter;
    } else {
      _mapHead = record;
    }

    _appendAfter = record;
    return null;
  }

  KeyValueChangeRecord_<K, V> _getOrCreateRecordForKey(K key, V value) {
    final existing = _records[key];
    if (existing != null) {
      _maybeAddToChanges(existing, value);
      final prev = existing._prev;
      final next = existing._next;
      if (prev != null) prev._next = next;
      if (next != null) next._prev = prev;
      existing._next = null;
      existing._prev = null;
      return existing;
    }

    final record = KeyValueChangeRecord_<K, V>(key);
    _records[key] = record;
    record.currentValue = value;
    _addToAdditions(record);
    return record;
  }

  void _reset() {
    if (isDirty) {
      KeyValueChangeRecord_<K, V>? record;
      // let `_previousMapHead` contain the state of the map before the changes
      _previousMapHead = _mapHead;
      for (record = _previousMapHead; record != null; record = record._next) {
        record._nextPrevious = record._next;
      }

      // Update `record.previousValue` with the value of the item before the changes
      // We need to update all changed items (that's those which have been added and changed)
      for (record = _changesHead; record != null; record = record._nextChanged) {
        record.previousValue = record.currentValue;
      }
      for (record = _additionsHead; record != null; record = record._nextAdded) {
        record.previousValue = record.currentValue;
      }

      _changesHead = _changesTail = null;
      _additionsHead = _additionsTail = null;
      _removalsHead = null;
    }
  }

  // Add the record or a given key to the list of changes only when the value has actually changed
  void _maybeAddToChanges(KeyValueChangeRecord_<K, V> record, V newValue) {
    if (!jsObjectIs(newValue, record.currentValue)) {
      record.previousValue = record.currentValue;
      record.currentValue = newValue;
      _addToChanges(record);
    }
  }

  void _addToAdditions(KeyValueChangeRecord_<K, V> record) {
    final tail = _additionsTail;
    if (_additionsHead == null) {
      _additionsHead = _additionsTail = record;
    } else {
      tail!._nextAdded = record;
      _additionsTail = record;
    }
  }

  void _addToChanges(KeyValueChangeRecord_<K, V> record) {
    final tail = _changesTail;
    if (_changesHead == null) {
      _changesHead = _changesTail = record;
    } else {
      tail!._nextChanged = record;
      _changesTail = record;
    }
  }
}

bool _sameValueZero(Object? a, Object? b) {
  if (a is num && b is num && a == 0 && b == 0) return true;
  return jsObjectIs(a, b);
}

// ignore: camel_case_types
class KeyValueChangeRecord_<K, V> implements KeyValueChangeRecord<K, V> {
  KeyValueChangeRecord_(this.key);

  @override
  final K key;
  @override
  V? previousValue;
  @override
  V? currentValue;

  KeyValueChangeRecord_<K, V>? _nextPrevious;
  KeyValueChangeRecord_<K, V>? _next;
  KeyValueChangeRecord_<K, V>? _prev;
  KeyValueChangeRecord_<K, V>? _nextAdded;
  KeyValueChangeRecord_<K, V>? _nextRemoved;
  KeyValueChangeRecord_<K, V>? _nextChanged;
}
