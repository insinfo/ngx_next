// JavaScript semantics used by generated template code, so templates written
// for Angular (TypeScript) behave the same in ngx_next.
import 'dart:math' as math;

/// JS truthiness: false, null, 0, NaN and '' are falsy.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
bool truthy(Object? v) {
  if (v is bool) return v;
  if (v == null) return false;
  if (v is num) return v != 0 && !v.isNaN;
  if (v is String) return v.isNotEmpty;
  return true;
}

/// `a ** b`.
num pow(num a, num b) => math.pow(a, b);

/// Unary `+x`.
num toNumber(Object? v) {
  if (v is num) return v;
  if (v is bool) return v ? 1 : 0;
  if (v == null) return 0;
  if (v is String) {
    final t = v.trim();
    if (t.isEmpty) return 0;
    return num.tryParse(t) ?? double.nan;
  }
  return double.nan;
}

/// `key in obj`: map keys, list indexes, or set membership.
bool jsIn(Object? key, Object? obj) {
  if (obj is Map) return obj.containsKey(key);
  if (obj is List) return key is int && key >= 0 && key < obj.length;
  if (obj is Set) return obj.contains(key);
  throw ArgumentError("Cannot use 'in' operator to search for '$key' in $obj");
}

/// `typeof v`.
String jsTypeof(Object? v) {
  if (v == null) return 'undefined';
  if (v is bool) return 'boolean';
  if (v is num) return 'number';
  if (v is String) return 'string';
  if (v is Function) return 'function';
  return 'object';
}

/// `void expr`.
Null voidOf(Object? v) => null;

/// Returns a cast function whose type is inferred from [source]'s element
/// type. Generated views use it to declare statically typed loop variables
/// without the compiler having to name the type:
/// `late final _cast = ngx.caster(declaration._for0src);`
@pragma('vm:prefer-inline')
T Function(Object?) caster<T>(Iterable<T>? Function() source) => _castTo<T>;

// The values come from the iterable the type was inferred from: the cast
// cannot fail, dart2js need not check it.
@pragma('dart2js:as:trust')
T _castTo<T>(Object? v) => v as T;

/// The static type of an expression, for type inference only (generated
/// code never creates one at runtime). See [TypeWitnessOf].
final class TypeWitness<T> {
  const TypeWitness._();
}

/// `expr.ngxWitness` has the type `TypeWitness<S>` for an expression of
/// static type `S`. Generated views pass witnesses of the expressions bound
/// to a generic directive's inputs to its type constructor, in a branch
/// never taken (`false ? expr.ngxWitness : null`), so Dart infers the
/// directive's type arguments from them (Angular's inline type
/// constructors). Extensions do not apply to `dynamic` receivers: a
/// `dynamic` expression gives a `dynamic` witness, which constrains nothing,
/// like `any` in TypeScript.
extension TypeWitnessOf<T> on T {
  TypeWitness<T> get ngxWitness => const TypeWitness._();
}
