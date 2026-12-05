// Port of angular/packages/forms/signals/compat/src/api/extract.ts.
//
// Angular types the result with `RawValue<T>` (the model type with classic
// controls replaced by their value types) and `DeepPartial<RawValue<T>>`;
// Dart cannot compute such types, so the result is an `Object?`: `Map`s and
// `List`s mirroring the model, with the values of the fields.
import '../api/types.dart';

/// Criteria that determine whether a field is included by [extractValue].
///
/// Each property is optional; when given, the field must match it.
class ExtractFilter {
  const ExtractFilter({this.dirty, this.touched, this.enabled});

  final bool? dirty;
  final bool? touched;
  final bool? enabled;
}

/// Unwraps [field] into its underlying raw value.
///
/// The function is recursive: when the field tree is an object or an array,
/// the result is a `Map` or `List` of the raw values of its children (the
/// fields of classic controls in a [compatForm] contribute the control
/// value).
///
/// With a [filter], only the fields matching it are included: the result is
/// a partial value, or `null` if no field matches (array items that do not
/// match are `null`).
Object? extractValue(FieldTree<Object?> field, [ExtractFilter? filter]) {
  final result = _visitFieldTree(field, filter);
  return identical(result, _absent) ? null : result;
}

/// Stands for Angular's `undefined` result (no matching field), as opposed
/// to a `null` field value.
const Object _absent = _Absent();

final class _Absent {
  const _Absent();
}

Object? _visitFieldTree(FieldTree<Object?> field, ExtractFilter? filter) {
  final state = field();
  final value = state.value();

  final matchingChildren = _extractChildren(field, value, filter);
  if (!identical(matchingChildren, _absent) || _isContainerNode(field, value)) {
    return matchingChildren;
  }
  if (_matchesFilter(state, filter)) return value;
  return _absent;
}

bool _isContainerNode(FieldTree<Object?> field, Object? value) {
  if (value is List) {
    for (var i = 0; i < value.length; i++) {
      if (field.childOrNull<Object?>(i) != null) return true;
    }
  } else if (value is Map) {
    for (final key in value.keys) {
      if (field.childOrNull<Object?>(key.toString()) != null) return true;
    }
  }
  return false;
}

Object? _extractChildren(FieldTree<Object?> field, Object? value, ExtractFilter? filter) {
  if (value is List) {
    final result = List<Object?>.filled(value.length, null);
    var hasMatch = false;
    for (var i = 0; i < value.length; i++) {
      final child = field.childOrNull<Object?>(i);
      // Angular visits `record[i]` unconditionally; every index of an array
      // value has a child field (unless the node is a compat node, whose
      // value is never visited as an array of fields).
      if (child == null) continue;
      final childResult = _visitFieldTree(child, filter);
      if (!identical(childResult, _absent)) {
        hasMatch = true;
        result[i] = childResult;
      }
    }
    return hasMatch ? result : _absent;
  }

  if (value is Map) {
    final entries = <String, Object?>{};
    for (final key in value.keys) {
      final k = key.toString();
      final child = field.childOrNull<Object?>(k);
      if (child == null) continue;
      final childResult = _visitFieldTree(child, filter);
      if (!identical(childResult, _absent)) entries[k] = childResult;
    }
    return entries.isNotEmpty ? entries : _absent;
  }

  return _absent;
}

bool _matchesFilter(FieldState<Object?> state, ExtractFilter? filter) {
  if (filter == null) return true;
  final dirty = filter.dirty;
  if (dirty != null && state.dirty() != dirty) return false;
  final touched = filter.touched;
  if (touched != null && state.touched() != touched) return false;
  final enabled = filter.enabled;
  if (enabled != null && !state.disabled() != enabled) return false;
  return true;
}
