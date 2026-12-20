/// Port of `@angular/core/primitives/signals/src/equality.ts`.
library;

/// A comparison function which can determine if two values are equal.
typedef ValueEqualityFn<T> = bool Function(T a, T b);

/// The default equality function used for `signal` and `computed`.
///
/// Angular uses `Object.is`: reference equality for objects and value
/// equality for JS primitives. Dart strings, numbers and records are not
/// guaranteed to be `identical` when they are equal by value (e.g. a string
/// built at runtime), so for those types this falls back to `==`. So it does
/// for functions and streams: the tear-off of a method and the stream of a
/// `StreamController` are another object on every read. Every other object
/// (including `List`, `Map` and user classes, even if they override `==`) is
/// compared by identity, as in Angular.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
bool defaultEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is String || a is num || a is Record || a is Function || a is Stream) return a == b;
  return false;
}
