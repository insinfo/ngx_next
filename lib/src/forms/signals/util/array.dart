// Port of angular/packages/forms/signals/src/util/array.ts.
import 'type_guards.dart';

/// Compares two lists element-wise with `Object.is` semantics.
bool shallowArrayEquals<T>(List<T>? a, List<T>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null) return false;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!objectIs(a[i], b[i])) return false;
  }
  return true;
}
