// Port of angular/packages/forms/signals/src/util/type_guards.ts.
//
// Signal forms models are JSON-like: objects are `Map<String, Object?>` and
// arrays are `List`. Every other value (strings, numbers, DateTime, user
// classes) is a leaf.

/// Whether [value] is an array (a Dart `List`).
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
bool isArray(Object? value) => value is List;

/// Whether [value] is a structured value with child fields (`Map` or `List`).
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
bool isObject(Object? value) => value is Map || value is List;

/// JavaScript `Object.is`: identity for objects, value equality for strings
/// and numbers (NaN is equal to itself).
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
bool objectIs(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is String && b is String) return a == b;
  if (a is num && b is num) return a == b || (a.isNaN && b.isNaN);
  if (a is bool && b is bool) return a == b;
  return false;
}
