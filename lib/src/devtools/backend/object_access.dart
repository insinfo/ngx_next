// Property access on Dart values for the DevTools property explorer.
//
// Angular DevTools walks JS objects with `Object.getOwnPropertyNames` and
// property descriptors. Dart has no runtime reflection on the web, so:
// - components/directives expose the compiler-generated accessors of their
//   ClassDebugInfo (fields, getters and setters, typed and tree-shaken in
//   release builds);
// - lists and maps are walked natively;
// - other objects are inspected through their `toJson()` when they have one
//   (read-only snapshot);
// - anything else is opaque.
import '../../core/debug/debug.dart';
import '../../core/signals/api.dart' show Signal;

/// What is known about a member, the analogue of a JS property descriptor.
class MemberInfo {
  const MemberInfo({required this.isAccessor, required this.writable});

  /// A getter/setter rather than a field (DevTools does not edit those and
  /// previews them as `(...)`).
  final bool isAccessor;
  final bool writable;
}

/// Reflection-free accessors of a Dart value.
abstract final class DebugObjectAccess {
  /// The property keys of [value] (`String`s, or `int` indexes for lists).
  static List<Object> keys(Object? value) {
    value = unwrapSignal(value);
    if (value == null) return const [];
    if (value is List) return [for (var i = 0; i < value.length; i++) i];
    if (value is Map) return isObjectLikeMap(value) ? [for (final k in value.keys) k as String] : const [];
    final props = debugPropertiesOf(value);
    if (props != null) return [for (final p in props) p.name];
    final json = _toJson(value);
    if (json != null) return [for (final k in json.keys) k];
    return const [];
  }

  /// Whether [value] has key [key].
  static bool has(Object? value, Object key) {
    value = unwrapSignal(value);
    if (value is List) {
      final i = key is int ? key : int.tryParse('$key');
      return i != null && i >= 0 && i < value.length;
    }
    if (value is Map) return value.containsKey(key) || value.containsKey('$key');
    return keys(value).any((k) => '$k' == '$key');
  }

  /// Reads member [key] of [value]. Throws [ArgumentError] when it does
  /// not exist; rethrows what the getter throws.
  static Object? read(Object? value, Object key) {
    if (value is List) {
      final i = key is int ? key : int.parse('$key');
      return value[i];
    }
    if (value is Map) {
      if (value.containsKey(key)) return value[key];
      return value['$key'];
    }
    if (value == null) throw ArgumentError('Cannot read $key of null');
    final props = debugPropertiesOf(value);
    if (props != null) {
      for (final p in props) {
        if (p.name == '$key') return p.read(value);
      }
      throw ArgumentError('Property `$key` is not defined on the object.');
    }
    final json = _toJson(value);
    if (json != null && json.containsKey('$key')) return json['$key'];
    throw ArgumentError('Property `$key` is not defined on the object.');
  }

  /// Describes member [key] of [value].
  static MemberInfo? info(Object? value, Object key) {
    if (value is List) return const MemberInfo(isAccessor: false, writable: true);
    if (value is Map) return const MemberInfo(isAccessor: false, writable: true);
    if (value == null) return null;
    final props = debugPropertiesOf(value);
    if (props != null) {
      for (final p in props) {
        if (p.name == '$key') return MemberInfo(isAccessor: p.isGetter, writable: p.isWritable);
      }
      return null;
    }
    // `toJson()` snapshots cannot be written back.
    if (_toJson(value) != null) return const MemberInfo(isAccessor: false, writable: false);
    return null;
  }

  /// Writes member [key] of [value].
  static void write(Object? value, Object key, Object? newValue) {
    if (value is List) {
      final i = key is int ? key : int.parse('$key');
      value[i] = newValue;
      return;
    }
    if (value is Map) {
      value[value.containsKey(key) ? key : '$key'] = newValue;
      return;
    }
    if (value == null) throw ArgumentError('Cannot write $key of null');
    final props = debugPropertiesOf(value);
    if (props != null) {
      for (final p in props) {
        if (p.name != '$key') continue;
        final write = p.write;
        if (write == null) throw StateError('Cannot mutate getter property: $key');
        write(value, newValue);
        return;
      }
    }
    throw StateError('Cannot mutate property `$key` of ${className(value)}');
  }

  /// Display name of the class of [value].
  static String className(Object value) {
    if (debugDirectiveDefOf(value) != null || debugComponentRefOf(value) != null) {
      return debugClassNameOf(value);
    }
    return value.runtimeType.toString();
  }

  /// Maps whose keys are all strings behave like JS object literals.
  static bool isObjectLikeMap(Map<Object?, Object?> map) => map.keys.every((k) => k is String);

  static Map<String, Object?>? _toJson(Object value) {
    if (value is num || value is String || value is bool || value is Function || value is Enum) return null;
    try {
      // Plain Dart models commonly implement `toJson()`; a dynamic call
      // needs no reflection (dart2js/dart2wasm keep the selector).
      final Object? json = (value as dynamic).toJson();
      if (json is Map && isObjectLikeMap(json)) return json.cast<String, Object?>();
    } on NoSuchMethodError {
      // No toJson.
    } on Object {
      // toJson threw: treat as opaque.
    }
    return null;
  }
}

/// The value of a signal, or [value] itself.
Object? unwrapSignal(Object? value) => value is Signal<Object?> ? value() : value;

/// Reads a signal, capturing errors (Angular's `safelyReadSignalValue`).
({Object? value, Object? error}) safelyReadSignalValue(Signal<Object?> signal) {
  try {
    return (value: signal(), error: null);
  } on Object catch (e) {
    return (value: null, error: e);
  }
}

/// Adapts a number received from JS to the numeric type of [current]:
/// JS has one number type, so an `int` field edited from DevTools arrives
/// as a `double` under dart2wasm (and `1.0` would not fit an `int` field).
Object? coerceNumber(Object? value, Object? current) {
  if (value is double && current is int && value.isFinite && value == value.truncateToDouble()) return value.toInt();
  if (value is int && current is double) return value.toDouble();
  return value;
}
