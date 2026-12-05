// Port of angular/packages/common/src/pipes/keyvalue_pipe.ts.
import '../../core/metadata.dart';
import '../../core/view/view.dart' show ngDevModeEnabled;
import '../differs/keyvalue_differs.dart';
import '../pipe_transform.dart';
import '../util/js.dart';
import '../util/stable_sort.dart';
import 'invalid_pipe_argument_error.dart';

/// A key value pair. Usually used to represent the key value pairs from a
/// Map or Object.
final class KeyValue<K, V> {
  const KeyValue(this.key, this.value);
  final K key;
  final V value;

  @override
  bool operator ==(Object other) =>
      other is KeyValue<Object?, Object?> && jsObjectIs(other.key, key) && jsObjectIs(other.value, value);

  @override
  int get hashCode => Object.hash(jsIdentityHash(key), jsIdentityHash(value));

  /// JSON form (`{"key": ..., "value": ...}`), as the plain JS object
  /// Angular creates.
  Map<String, Object?> toJson() => <String, Object?>{'key': key, 'value': value};

  @override
  String toString() => '{key: $key, value: $value}';
}

/// Comparator used by [KeyValuePipe] to sort entries.
typedef KeyValueComparator<K, V> = int Function(KeyValue<K, V> a, KeyValue<K, V> b);

/// Transforms Object or Map into an array of key value pairs.
///
/// The output array will be ordered by keys. By default the comparator will
/// be by Unicode point value. You can optionally pass a compareFn if your
/// keys are complex types. Passing `null` as the compareFn will use natural
/// ordering of the input.
///
/// ```html
/// <div *ngFor="let item of map | keyvalue">{{item.key}}:{{item.value}}</div>
/// ```
@Pipe('keyvalue', pure: false)
class KeyValuePipe implements PipeTransform {
  KeyValuePipe() : _differs = injectKeyValueDiffers();

  /// Creates the pipe with explicit differs (outside DI).
  KeyValuePipe.withDiffers(this._differs);

  final KeyValueDiffers _differs;

  KeyValueDiffer<Object?, Object?>? _differ;
  List<Object?> _keyValues = const [];
  Object? _compareFn = defaultComparator;

  /// [input] is the map to transform; [compareFn] sorts the entries
  /// (default [defaultComparator]; `null` keeps the natural map order).
  List<KeyValue<K, V>>? transform<K, V>(Map<K, V>? input, [KeyValueComparator<K, V>? compareFn = defaultComparator]) {
    if (ngDevModeEnabled) warnIfSignal('KeyValuePipe', input);

    if (input == null) return null;

    // make a differ for whatever type we've been passed in
    final differ = _differ ??= _differs.find(input).create<Object?, Object?>();

    final differChanges = differ.diff(input);
    final compareFnChanged = !identical(compareFn, _compareFn) && compareFn != _compareFn;

    if (differChanges != null || compareFnChanged || _keyValues is! List<KeyValue<K, V>>) {
      final keyValues = <KeyValue<K, V>>[];
      if (differChanges != null) {
        differChanges.forEachItem((r) => keyValues.add(KeyValue<K, V>(r.key as K, r.currentValue as V)));
      } else {
        // Only `compareFn` changed. Rebuild from the input, since the
        // previous result may be sorted.
        input.forEach((key, value) => keyValues.add(KeyValue<K, V>(key, value)));
      }
      if (compareFn != null) stableSort(keyValues, compareFn);
      _compareFn = compareFn;
      _keyValues = keyValues;
    }
    return _keyValues as List<KeyValue<K, V>>;
  }
}

/// The default [KeyValuePipe] comparator (Angular's `defaultComparator`).
int defaultComparator(KeyValue<Object?, Object?> keyValueA, KeyValue<Object?, Object?> keyValueB) {
  final a = keyValueA.key;
  final b = keyValueB.key;
  // If both keys are the same, return 0 (no sorting needed).
  if (jsStrictEquals(a, b)) return 0;
  // If one of the keys is `null` or `undefined`, place it at the end of the sort.
  if (a == null) return 1; // `a` comes after `b`.
  if (b == null) return -1; // `b` comes after `a`.
  // If both keys are strings, compare them lexicographically.
  if (a is String && b is String) return a.compareTo(b) < 0 ? -1 : 1;
  // If both keys are numbers, sort them numerically.
  if (a is num && b is num) {
    // `a - b` (a NaN comparator result counts as 0).
    final d = a - b;
    return d < 0 ? -1 : (d > 0 ? 1 : 0);
  }
  // If both keys are booleans, sort `false` before `true`.
  if (a is bool && b is bool) return (!a && b) ? -1 : 1;
  // Fallback case: if keys are of different types, compare their string representations.
  final aString = jsToString(a);
  final bString = jsToString(b);
  // Compare the string representations lexicographically.
  return aString == bString ? 0 : (aString.compareTo(bString) < 0 ? -1 : 1);
}
