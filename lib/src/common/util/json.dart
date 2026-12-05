// `JSON.stringify(value, null, gap)` with ECMAScript semantics, mapped onto
// Dart values:
//  * `null` -> `null`; functions and signals behave like `undefined` (omitted
//    from objects, `null` in arrays, `undefined` result at top level);
//  * numbers use the JS number-to-string conversion; NaN/Infinity -> `null`;
//  * strings use `QuoteJSONString` escaping (incl. lone surrogates);
//  * [DateTime] -> `Date.prototype.toJSON` (ISO string in UTC);
//  * [Map] -> object (keys converted with `String(key)`), [Iterable] -> array;
//  * other objects -> their `toJson()` result when they have one (the Dart
//    convention also used by `dart:convert`).
import '../../core/signals/api.dart' show Signal;
import 'js.dart';

const Object _undefined = _Undefined();

class _Undefined {
  const _Undefined();
}

/// `JSON.stringify(value, null, gap)`; returns null for `undefined` results.
String? jsonStringify(Object? value, [String gap = '']) {
  final sb = StringBuffer();
  final ok = _JsonWriter(sb, gap).write(value, '');
  return ok ? sb.toString() : null;
}

class _JsonWriter {
  _JsonWriter(this.sb, this.gap);
  final StringBuffer sb;
  final String gap;
  final List<Object> _stack = [];

  /// Writes [value]; returns false when it serializes to `undefined`.
  bool write(Object? value, String indent) {
    final v = _toJsonValue(value);
    if (identical(v, _undefined)) return false;
    if (v == null) {
      sb.write('null');
    } else if (v is bool) {
      sb.write(v ? 'true' : 'false');
    } else if (v is String) {
      _quote(v);
    } else if (v is num) {
      sb.write(v.isFinite ? jsNumberToString(v) : 'null');
    } else if (v is Map) {
      _object(v, indent);
    } else if (v is Iterable) {
      _array(v, indent);
    } else {
      // TODO(reflection): JS serializes the own enumerable properties of
      // arbitrary objects; Dart has no reflection in AOT builds, so objects
      // without `toJson()` are serialized as their `toString()`.
      _quote(v.toString());
    }
    return true;
  }

  Object? _toJsonValue(Object? value) {
    if (value == null || value is String || value is num || value is bool) return value;
    if (value is Function || value is Signal<Object?>) return _undefined;
    if (value is DateTime) return dateToIsoString(value);
    if (value is Map || value is Iterable) return value;
    try {
      // ignore: avoid_dynamic_calls
      return _toJsonValue((value as dynamic).toJson());
    } on NoSuchMethodError {
      return value;
    }
  }

  void _enter(Object v) {
    for (final s in _stack) {
      if (identical(s, v)) throw TypeError();
    }
    _stack.add(v);
  }

  void _object(Map<Object?, Object?> map, String indent) {
    _enter(map);
    final stepback = indent;
    final inner = indent + gap;
    var first = true;
    sb.write('{');
    for (final e in map.entries) {
      final v = _toJsonValue(e.value);
      if (identical(v, _undefined)) continue;
      if (!first) sb.write(',');
      first = false;
      if (gap.isNotEmpty) {
        sb
          ..write('\n')
          ..write(inner);
      }
      _quote(jsToString(e.key));
      sb.write(gap.isNotEmpty ? ': ' : ':');
      write(v, inner);
    }
    if (!first && gap.isNotEmpty) {
      sb
        ..write('\n')
        ..write(stepback);
    }
    sb.write('}');
    _stack.removeLast();
  }

  void _array(Iterable<Object?> list, String indent) {
    _enter(list);
    final stepback = indent;
    final inner = indent + gap;
    var first = true;
    sb.write('[');
    for (final item in list) {
      if (!first) sb.write(',');
      first = false;
      if (gap.isNotEmpty) {
        sb
          ..write('\n')
          ..write(inner);
      }
      if (!write(item, inner)) sb.write('null');
    }
    if (!first && gap.isNotEmpty) {
      sb
        ..write('\n')
        ..write(stepback);
    }
    sb.write(']');
    _stack.removeLast();
  }

  void _quote(String s) {
    sb.write('"');
    for (var i = 0; i < s.length; i++) {
      final c = s.codeUnitAt(i);
      switch (c) {
        case 0x08:
          sb.write(r'\b');
        case 0x09:
          sb.write(r'\t');
        case 0x0A:
          sb.write(r'\n');
        case 0x0C:
          sb.write(r'\f');
        case 0x0D:
          sb.write(r'\r');
        case 0x22:
          sb.write(r'\"');
        case 0x5C:
          sb.write(r'\\');
        default:
          if (c < 0x20) {
            sb.write(r'\u');
            sb.write(c.toRadixString(16).padLeft(4, '0'));
          } else if (c >= 0xD800 && c <= 0xDFFF) {
            // Well-formed JSON.stringify: escape lone surrogates.
            final isLead = c <= 0xDBFF;
            final pairOk = isLead
                ? (i + 1 < s.length && (s.codeUnitAt(i + 1) & 0xFC00) == 0xDC00)
                : (i > 0 && (s.codeUnitAt(i - 1) & 0xFC00) == 0xD800);
            if (pairOk) {
              sb.writeCharCode(c);
            } else {
              sb.write(r'\u');
              sb.write(c.toRadixString(16));
            }
          } else {
            sb.writeCharCode(c);
          }
      }
    }
    sb.write('"');
  }
}

/// `Date.prototype.toISOString()` (always UTC, millisecond precision,
/// six-digit signed years outside 0..9999).
String dateToIsoString(DateTime date) {
  final d = date.toUtc();
  final y = d.year;
  final String year;
  if (y >= 0 && y <= 9999) {
    year = y.toString().padLeft(4, '0');
  } else {
    year = '${y < 0 ? '-' : '+'}${y.abs().toString().padLeft(6, '0')}';
  }
  String two(int n) => n.toString().padLeft(2, '0');
  return '$year-${two(d.month)}-${two(d.day)}T${two(d.hour)}:${two(d.minute)}:${two(d.second)}.'
      '${d.millisecond.toString().padLeft(3, '0')}Z';
}
