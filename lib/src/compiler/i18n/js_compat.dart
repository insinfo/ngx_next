// JavaScript semantics needed to keep the i18n output (serialized files and message ids)
// byte-for-byte identical with Angular's TypeScript implementation.

/// Returns the keys of [map] in the order JavaScript's `Object.keys` would list them for an object
/// literal populated in the same insertion order.
///
/// ECMAScript orders own property keys as: array-index keys (canonical numeric strings of an
/// integer in `[0, 2^32 - 2]`) in ascending numeric order first, then every other string key in
/// insertion order. Dart maps keep plain insertion order, so ICU cases like
/// `{n, select, 10 {..} 2 {..} other {..}}` would otherwise serialize (and hash) differently.
///
/// Fast path: when no key is an array index (the overwhelmingly common case) the map's own key
/// iterable is returned without copying.
Iterable<String> jsObjectKeys(Map<String, Object?> map) {
  List<String>? indexKeys;
  for (final key in map.keys) {
    if (isJsArrayIndex(key)) (indexKeys ??= <String>[]).add(key);
  }
  if (indexKeys == null) return map.keys;
  indexKeys.sort((a, b) => int.parse(a).compareTo(int.parse(b)));
  return <String>[
    ...indexKeys,
    for (final key in map.keys)
      if (!isJsArrayIndex(key)) key,
  ];
}

/// Whether [key] is an ECMAScript array index: the canonical decimal representation (no sign, no
/// leading zeros) of an integer in `[0, 2^32 - 2]`.
bool isJsArrayIndex(String key) {
  final len = key.length;
  if (len == 0 || len > 10) return false;
  final first = key.codeUnitAt(0);
  if (first < 0x30 || first > 0x39) return false;
  if (first == 0x30) return len == 1;
  var value = 0;
  for (var i = 0; i < len; i++) {
    final c = key.codeUnitAt(i);
    if (c < 0x30 || c > 0x39) return false;
    value = value * 10 + (c - 0x30);
  }
  return value <= 4294967294;
}

/// String conversion of an optional value as done by a JS template literal: `null` (TS
/// `undefined`) becomes `'undefined'`.
String jsUndefinedToString(Object? value) => value == null ? 'undefined' : value.toString();
