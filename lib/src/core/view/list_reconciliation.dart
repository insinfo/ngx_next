// Ported from angular/packages/core/src/render3/list_reconciliation.ts
//
// Semantics: JS `Object.is` on values is mapped to `identical` (plus NaN
// handling); track keys are compared with `==` so value-type keys such as
// ints and strings behave like JS primitives.

import '../../common/util/console.dart' show consoleWarn;

/// Function used by `@for (...; track expr)` to compute an item's identity.
typedef TrackByFunction<V> = Object? Function(int index, V item);

/// A collection of live items (views) reconciled against a new collection.
abstract class LiveCollection<T, V> {
  int get length;
  V at(int index);
  void attach(int index, T item);
  T detach(int index);
  T create(int index, V value);
  void destroy(T item) {}
  void updateValue(int index, V value) {}

  void swap(int index1, int index2) {
    final startIdx = index1 < index2 ? index1 : index2;
    final endIdx = index1 < index2 ? index2 : index1;
    final endItem = detach(endIdx);
    if (endIdx - startIdx > 1) {
      final startItem = detach(startIdx);
      attach(startIdx, endItem);
      attach(endIdx, startItem);
    } else {
      attach(startIdx, endItem);
    }
  }

  void move(int prevIndex, int newIdx) {
    attach(newIdx, detach(prevIndex));
  }
}

@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
bool _objectIs(Object? a, Object? b) =>
    identical(a, b) || (a is double && b is double && a.isNaN && b.isNaN);

@pragma('vm:prefer-inline')
bool _sameKey(Object? a, Object? b) => _objectIs(a, b) || a == b;

int _valuesMatching<V>(int liveIdx, V liveValue, int newIdx, V newValue, TrackByFunction<V> trackBy) {
  if (liveIdx == newIdx && _objectIs(liveValue, newValue)) {
    // matching and no value identity to update
    return 1;
  } else if (_sameKey(trackBy(liveIdx, liveValue), trackBy(newIdx, newValue))) {
    // matching but requires value identity update
    return -1;
  }
  return 0;
}

void _recordDuplicateKeys(Map<Object?, Set<int>> keyToIdx, Object? key, int idx) {
  (keyToIdx[key] ??= <int>{}).add(idx);
}

/// Set to false in production builds (via `const bool.fromEnvironment`).
const bool ngDevMode = !bool.fromEnvironment('ngx.prod');

/// Reconciles [liveCollection] with [newCollection].
void reconcile<T, V>(
  LiveCollection<T, V> liveCollection,
  Iterable<V>? newCollection,
  TrackByFunction<V> trackByFn,
) {
  UniqueValueMultiKeyMap<Object?, T>? detachedItems;
  Set<Object?>? liveKeysInTheFuture;

  var liveStartIdx = 0;
  var liveEndIdx = liveCollection.length - 1;

  final duplicateKeys = ngDevMode ? <Object?, Set<int>>{} : null;

  if (newCollection is List<V>) {
    var newEndIdx = newCollection.length - 1;

    while (liveStartIdx <= liveEndIdx && liveStartIdx <= newEndIdx) {
      // compare from the beginning
      final liveStartValue = liveCollection.at(liveStartIdx);
      final newStartValue = newCollection[liveStartIdx];

      if (ngDevMode) {
        _recordDuplicateKeys(duplicateKeys!, trackByFn(liveStartIdx, newStartValue), liveStartIdx);
      }

      final isStartMatching =
          _valuesMatching(liveStartIdx, liveStartValue, liveStartIdx, newStartValue, trackByFn);
      if (isStartMatching != 0) {
        if (isStartMatching < 0) {
          liveCollection.updateValue(liveStartIdx, newStartValue);
        }
        liveStartIdx++;
        continue;
      }

      // compare from the end
      final liveEndValue = liveCollection.at(liveEndIdx);
      final newEndValue = newCollection[newEndIdx];

      if (ngDevMode) {
        _recordDuplicateKeys(duplicateKeys!, trackByFn(newEndIdx, newEndValue), newEndIdx);
      }

      final isEndMatching = _valuesMatching(liveEndIdx, liveEndValue, newEndIdx, newEndValue, trackByFn);
      if (isEndMatching != 0) {
        if (isEndMatching < 0) {
          liveCollection.updateValue(liveEndIdx, newEndValue);
        }
        liveEndIdx--;
        newEndIdx--;
        continue;
      }

      // Detect swap and moves:
      final liveStartKey = trackByFn(liveStartIdx, liveStartValue);
      final liveEndKey = trackByFn(liveEndIdx, liveEndValue);
      final newStartKey = trackByFn(liveStartIdx, newStartValue);
      if (_sameKey(newStartKey, liveEndKey)) {
        final newEndKey = trackByFn(newEndIdx, newEndValue);
        // detect swap on both ends;
        if (_sameKey(newEndKey, liveStartKey)) {
          liveCollection.swap(liveStartIdx, liveEndIdx);
          liveCollection.updateValue(liveEndIdx, newEndValue);
          newEndIdx--;
          liveEndIdx--;
        } else {
          // the new item is the same as the live item with the end pointer -
          // this is a move forward to an earlier index;
          liveCollection.move(liveEndIdx, liveStartIdx);
        }
        liveCollection.updateValue(liveStartIdx, newStartValue);
        liveStartIdx++;
        continue;
      }

      // Fallback to the slow path: we need to learn more about the content of
      // the live and new collections.
      detachedItems ??= UniqueValueMultiKeyMap<Object?, T>();
      liveKeysInTheFuture ??= _initLiveItemsInTheFuture(liveCollection, liveStartIdx, liveEndIdx, trackByFn);

      // Check if I'm inserting a previously detached item: if so, attach it here
      if (_attachPreviouslyDetached(liveCollection, detachedItems, liveStartIdx, newStartKey)) {
        liveCollection.updateValue(liveStartIdx, newStartValue);
        liveStartIdx++;
        liveEndIdx++;
      } else if (!liveKeysInTheFuture.contains(newStartKey)) {
        // A new item that doesn't exist in the old collection: INSERT it.
        final newItem = liveCollection.create(liveStartIdx, newCollection[liveStartIdx]);
        liveCollection.attach(liveStartIdx, newItem);
        liveStartIdx++;
        liveEndIdx++;
      } else {
        // The new item exists later on in the old collection but we don't know
        // its index: detach the old item, hoping it unlocks the fast path again.
        detachedItems.set(liveStartKey, liveCollection.detach(liveStartIdx));
        liveEndIdx--;
      }
    }

    // Final cleanup steps:
    // - more items in the new collection => insert
    while (liveStartIdx <= newEndIdx) {
      // Angular reports the duplicated keys of created items in the
      // `checkNoChanges` pass, which does not reconcile here.
      if (ngDevMode) {
        _recordDuplicateKeys(
            duplicateKeys!, trackByFn(liveStartIdx, newCollection[liveStartIdx]), liveStartIdx);
      }
      _createOrAttach(liveCollection, detachedItems, trackByFn, liveStartIdx, newCollection[liveStartIdx]);
      liveStartIdx++;
    }
  } else if (newCollection != null) {
    // iterable - immediately fallback to the slow path
    final it = newCollection.iterator;
    var hasNext = it.moveNext();
    while (hasNext && liveStartIdx <= liveEndIdx) {
      final liveValue = liveCollection.at(liveStartIdx);
      final newValue = it.current;

      if (ngDevMode) {
        _recordDuplicateKeys(duplicateKeys!, trackByFn(liveStartIdx, newValue), liveStartIdx);
      }

      final isStartMatching = _valuesMatching(liveStartIdx, liveValue, liveStartIdx, newValue, trackByFn);
      if (isStartMatching != 0) {
        // found a match - move on, but update value
        if (isStartMatching < 0) {
          liveCollection.updateValue(liveStartIdx, newValue);
        }
        liveStartIdx++;
        hasNext = it.moveNext();
      } else {
        detachedItems ??= UniqueValueMultiKeyMap<Object?, T>();
        liveKeysInTheFuture ??= _initLiveItemsInTheFuture(liveCollection, liveStartIdx, liveEndIdx, trackByFn);

        // Check if I'm inserting a previously detached item: if so, attach it here
        final newKey = trackByFn(liveStartIdx, newValue);
        if (_attachPreviouslyDetached(liveCollection, detachedItems, liveStartIdx, newKey)) {
          liveCollection.updateValue(liveStartIdx, newValue);
          liveStartIdx++;
          liveEndIdx++;
          hasNext = it.moveNext();
        } else if (!liveKeysInTheFuture.contains(newKey)) {
          liveCollection.attach(liveStartIdx, liveCollection.create(liveStartIdx, newValue));
          liveStartIdx++;
          liveEndIdx++;
          hasNext = it.moveNext();
        } else {
          // it is a move forward - detach the current item without advancing in collections
          final liveKey = trackByFn(liveStartIdx, liveValue);
          detachedItems.set(liveKey, liveCollection.detach(liveStartIdx));
          liveEndIdx--;
        }
      }
    }

    // We ran out of items in the old collection: create or attach a
    // previously detached one.
    while (hasNext) {
      if (ngDevMode) {
        _recordDuplicateKeys(
            duplicateKeys!, trackByFn(liveCollection.length, it.current), liveCollection.length);
      }
      _createOrAttach(liveCollection, detachedItems, trackByFn, liveCollection.length, it.current);
      hasNext = it.moveNext();
    }
  }

  // Cleanups common to the array and iterable:
  // - more items in the live collection => delete starting from the end;
  while (liveStartIdx <= liveEndIdx) {
    liveCollection.destroy(liveCollection.detach(liveEndIdx--));
  }

  // - destroy items that were detached but never attached again.
  detachedItems?.forEach((item, key) => liveCollection.destroy(item));

  // report duplicate keys (dev mode only)
  if (ngDevMode) {
    final duplicatedKeysMsg = <String>[];
    duplicateKeys!.forEach((key, idxSet) {
      if (idxSet.length > 1) {
        final idx = idxSet.toList()..sort();
        for (var i = 1; i < idx.length; i++) {
          duplicatedKeysMsg.add('key "$key" at index "${idx[i - 1]}" and "${idx[i]}"');
        }
      }
    });
    if (duplicatedKeysMsg.isNotEmpty) {
      consoleWarn('NG0955: The provided track expression resulted in duplicated keys for a given '
          'collection. Adjust the tracking expression such that it uniquely identifies all the items '
          'in the collection. Duplicated keys were: \n${duplicatedKeysMsg.join(', \n')}.');
    }
  }
}

bool _attachPreviouslyDetached<T, V>(
  LiveCollection<T, V> prevCollection,
  UniqueValueMultiKeyMap<Object?, T>? detachedItems,
  int index,
  Object? key,
) {
  if (detachedItems != null && detachedItems.has(key)) {
    prevCollection.attach(index, detachedItems.get(key) as T);
    detachedItems.delete(key);
    return true;
  }
  return false;
}

void _createOrAttach<T, V>(
  LiveCollection<T, V> liveCollection,
  UniqueValueMultiKeyMap<Object?, T>? detachedItems,
  TrackByFunction<V> trackByFn,
  int index,
  V value,
) {
  if (!_attachPreviouslyDetached(liveCollection, detachedItems, index, trackByFn(index, value))) {
    final newItem = liveCollection.create(index, value);
    liveCollection.attach(index, newItem);
  } else {
    liveCollection.updateValue(index, value);
  }
}

Set<Object?> _initLiveItemsInTheFuture<T, V>(
  LiveCollection<T, V> liveCollection,
  int start,
  int end,
  TrackByFunction<V> trackByFn,
) {
  final keys = <Object?>{};
  for (var i = start; i <= end; i++) {
    keys.add(trackByFn(i, liveCollection.at(i)));
  }
  return keys;
}

/// A map where a key may map to several (unique) values.
class UniqueValueMultiKeyMap<K, V> {
  // A map from a key to the first value corresponding to this key.
  final Map<K, V> _kvMap = {};

  // A linked list of values (each value maps to the next value), allocated
  // lazily to avoid memory consumption when there are no duplicated values.
  Map<V, V>? _vMap;

  bool has(K key) => _kvMap.containsKey(key);

  bool delete(K key) {
    if (!has(key)) return false;
    final value = _kvMap[key] as V;
    final vMap = _vMap;
    if (vMap != null && vMap.containsKey(value)) {
      _kvMap[key] = vMap[value] as V;
      vMap.remove(value);
    } else {
      _kvMap.remove(key);
    }
    return true;
  }

  V? get(K key) => _kvMap[key];

  void set(K key, V value) {
    if (_kvMap.containsKey(key)) {
      var prevValue = _kvMap[key] as V;
      if (ngDevMode && identical(prevValue, value)) {
        throw StateError('Detected a duplicated value $value for the key $key');
      }
      final vMap = _vMap ??= Map<V, V>.identity();
      while (vMap.containsKey(prevValue)) {
        prevValue = vMap[prevValue] as V;
      }
      vMap[prevValue] = value;
    } else {
      _kvMap[key] = value;
    }
  }

  void forEach(void Function(V value, K key) cb) {
    _kvMap.forEach((key, value) {
      cb(value, key);
      final vMap = _vMap;
      if (vMap != null) {
        var v = value;
        while (vMap.containsKey(v)) {
          v = vMap[v] as V;
          cb(v, key);
        }
      }
    });
  }
}
