// Exact JavaScript semantics needed to port @angular/common faithfully:
// Number -> String conversion (`String(n)`), `Number(str)`, `parseFloat`,
// `parseInt`, `Math.floor`, truthiness, `===` and `Object.is`.
//
// Angular's formatting code depends on these precisely (e.g. `parseNumber`
// splits `String(Math.abs(n))` into digits, plural rules inspect
// `n.toString()`), so they are re-implemented here instead of relying on Dart's
// slightly different `toString`/`tryParse` behaviour.

/// `String(value)` for a JS number.
///
/// Dart's VM `double.toString()` already produces the shortest round-trip
/// representation with the same exponent thresholds as ECMAScript
/// (`Number::toString`: exponent form when the exponent is >= 21 or <= -7);
/// it only differs by printing integral doubles with a trailing `.0`, and
/// `-0.0` with a sign.
String jsNumberToString(num value) {
  if (value is int) {
    // JS numbers above 1e21 switch to exponent notation (web ints only; VM
    // ints are 64-bit).
    if (value >= 1e21 || value <= -1e21) {
      return jsNumberToString(value.toDouble());
    }
    return value.toString();
  }
  if (value.isNaN) return 'NaN';
  if (value == double.infinity) return 'Infinity';
  if (value == double.negativeInfinity) return '-Infinity';
  if (value == 0) return '0'; // also -0
  final s = value.toString();
  if (s.endsWith('.0')) return s.substring(0, s.length - 2);
  final e = s.indexOf('e');
  // dart2js may print `1.0e+21`-like forms; normalise `x.0e` to `xe`.
  if (e > 1 && s.startsWith('.0', e - 2)) return s.substring(0, e - 2) + s.substring(e);
  return s;
}

/// `String(value)` for any JS-like value (numbers use JS formatting).
String jsToString(Object? value) {
  if (value == null) return 'null';
  if (value is String) return value;
  if (value is num) return jsNumberToString(value);
  return _objectToString(value);
}

/// `String(object)`: Dart maps stand for JS plain objects
/// (`[object Object]`), lists for arrays (`Array.prototype.join`), sets for
/// JS `Set`s; other objects use their own `toString()` (as a JS class
/// overriding `toString` would).
String _objectToString(Object value) {
  if (value is Map) return '[object Object]';
  if (value is List) {
    final sb = StringBuffer();
    for (var i = 0; i < value.length; i++) {
      if (i > 0) sb.write(',');
      final item = value[i];
      if (item != null) sb.write(jsToString(item));
    }
    return sb.toString();
  }
  if (value is Set) return '[object Set]';
  return value.toString();
}

bool _isJsWhitespace(int c) =>
    c == 0x09 ||
    c == 0x0A ||
    c == 0x0B ||
    c == 0x0C ||
    c == 0x0D ||
    c == 0x20 ||
    c == 0xA0 ||
    c == 0x1680 ||
    (c >= 0x2000 && c <= 0x200A) ||
    c == 0x2028 ||
    c == 0x2029 ||
    c == 0x202F ||
    c == 0x205F ||
    c == 0x3000 ||
    c == 0xFEFF;

/// `String.prototype.trim` (ECMAScript WhiteSpace + LineTerminator).
String jsTrim(String s) {
  var start = 0;
  var end = s.length;
  while (start < end && _isJsWhitespace(s.codeUnitAt(start))) {
    start++;
  }
  while (end > start && _isJsWhitespace(s.codeUnitAt(end - 1))) {
    end--;
  }
  return (start == 0 && end == s.length) ? s : s.substring(start, end);
}

String _jsTrimStart(String s) {
  var start = 0;
  while (start < s.length && _isJsWhitespace(s.codeUnitAt(start))) {
    start++;
  }
  return start == 0 ? s : s.substring(start);
}

final RegExp _decimalLiteral = RegExp(r'^[+-]?(?:Infinity|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)$');
final RegExp _decimalPrefix = RegExp(r'^[+-]?(?:Infinity|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)');
final RegExp _nonDecimalLiteral = RegExp(r'^0([xXoObB])([0-9a-fA-F]+)$');

double _parseDecimal(String s) {
  var t = s;
  var sign = 1.0;
  if (t.startsWith('+')) {
    t = t.substring(1);
  } else if (t.startsWith('-')) {
    t = t.substring(1);
    sign = -1.0;
  }
  if (t == 'Infinity') return sign * double.infinity;
  // Dart's parser rejects a trailing '.' before an exponent/end ("5." / "5.e3").
  final dot = t.indexOf('.');
  if (dot >= 0 && (dot == t.length - 1 || t[dot + 1] == 'e' || t[dot + 1] == 'E')) {
    t = t.substring(0, dot) + t.substring(dot + 1);
  }
  return sign * double.parse(t);
}

/// `Number(string)` (ECMAScript `StringToNumber`).
double jsStringToNumber(String input) {
  final s = jsTrim(input);
  if (s.isEmpty) return 0;
  if (_decimalLiteral.hasMatch(s)) return _parseDecimal(s);
  final m = _nonDecimalLiteral.firstMatch(s);
  if (m != null) {
    final radix = switch (m[1]!.toLowerCase()) { 'x' => 16, 'o' => 8, _ => 2 };
    final digits = m[2]!;
    var result = 0.0;
    for (var i = 0; i < digits.length; i++) {
      final d = _digitValue(digits.codeUnitAt(i));
      if (d >= radix) return double.nan;
      result = result * radix + d;
    }
    return result;
  }
  return double.nan;
}

/// `Number(value)` / unary `+value` for the value kinds templates produce.
double jsToNumber(Object? value) {
  if (value == null) return 0; // Number(null) (undefined would be NaN)
  if (value is num) return value.toDouble();
  if (value is bool) return value ? 1 : 0;
  if (value is String) return jsStringToNumber(value);
  if (value is DateTime) return value.millisecondsSinceEpoch.toDouble();
  if (value is List) {
    // Number([]) == 0, Number([x]) == Number(String(x)), otherwise NaN.
    if (value.isEmpty) return 0;
    if (value.length == 1) return jsStringToNumber(jsToString(value[0]));
    return double.nan;
  }
  return double.nan;
}

/// `parseFloat(string)`.
double jsParseFloat(String input) {
  final s = _jsTrimStart(input);
  final m = _decimalPrefix.firstMatch(s);
  if (m == null) return double.nan;
  return _parseDecimal(m[0]!);
}

int _digitValue(int c) {
  if (c >= 0x30 && c <= 0x39) return c - 0x30;
  if (c >= 0x61 && c <= 0x7A) return c - 0x61 + 10;
  if (c >= 0x41 && c <= 0x5A) return c - 0x41 + 10;
  return 99;
}

/// `parseInt(string, radix)`. Returns `double.nan` when no digit is found.
/// Results are integral; very large values are returned as doubles (like JS).
num jsParseInt(String input, [int? radix]) {
  var s = _jsTrimStart(input);
  var sign = 1;
  if (s.startsWith('-')) {
    sign = -1;
    s = s.substring(1);
  } else if (s.startsWith('+')) {
    s = s.substring(1);
  }
  var r = radix ?? 0;
  var stripPrefix = true;
  if (r != 0) {
    if (r < 2 || r > 36) return double.nan;
    if (r != 16) stripPrefix = false;
  } else {
    r = 10;
  }
  if (stripPrefix && s.length >= 2 && s[0] == '0' && (s[1] == 'x' || s[1] == 'X')) {
    s = s.substring(2);
    r = 16;
  }
  var end = 0;
  while (end < s.length && _digitValue(s.codeUnitAt(end)) < r) {
    end++;
  }
  if (end == 0) return double.nan;
  final digits = s.substring(0, end);
  if (r == 10 && end <= 15) return sign * int.parse(digits);
  final big = BigInt.parse(digits, radix: r);
  if (big.bitLength <= 53) return sign * big.toInt();
  return sign * big.toDouble();
}

/// `Math.floor(x)` returning an `int` when representable (fast path) and a
/// double for non-finite or huge values (so it never throws like
/// `double.floor()` does for NaN/Infinity).
@pragma('vm:prefer-inline')
num jsFloor(num x) {
  if (x is int) return x;
  if (x.isFinite && x.abs() < 9007199254740992) return x.floor();
  return x.isFinite ? x.floorToDouble() : x;
}

/// `Math.ceil(x)`, see [jsFloor].
num jsCeil(num x) {
  if (x is int) return x;
  if (x.isFinite && x.abs() < 9007199254740992) return x.ceil();
  return x.isFinite ? x.ceilToDouble() : x;
}

/// `Math.round(x)` (rounds half up, towards +Infinity).
num jsRound(num x) {
  if (x is int) return x;
  if (!x.isFinite) return x;
  return jsFloor(x + 0.5);
}

/// `a || b` where both operands are numbers.
@pragma('vm:prefer-inline')
num jsOrNum(num a, num b) => (a == 0 || a.isNaN) ? b : a;

/// JS truthiness: `false`, `null`, `0`, `NaN` and `''` are falsy.
@pragma('vm:prefer-inline')
bool jsTruthy(Object? v) {
  if (v is bool) return v;
  if (v == null) return false;
  if (v is num) return v != 0 && !v.isNaN;
  if (v is String) return v.isNotEmpty;
  return true;
}

/// JS `a === b`: identity for objects, value equality for primitives (strings
/// and numbers, with `NaN !== NaN`). Dart records have no identity and are
/// compared by value.
@pragma('vm:prefer-inline')
bool jsStrictEquals(Object? a, Object? b) {
  if (identical(a, b)) return !(a is double && a.isNaN);
  if (a is String) return b is String && a == b;
  if (a is num) return b is num && a == b;
  if (a is Record) return b is Record && a == b;
  return false;
}

/// JS `Object.is(a, b)`: like `===` but `NaN` equals `NaN` (and +0/-0 differ).
@pragma('vm:prefer-inline')
bool jsObjectIs(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is String) return b is String && a == b;
  if (a is num) {
    if (b is! num) return false;
    if (a.isNaN) return b.isNaN;
    if (a == 0 && b == 0) return (1 / a) == (1 / b);
    return a == b;
  }
  if (a is Record) return b is Record && a == b;
  return false;
}

/// Hash code compatible with [jsObjectIs]/[jsStrictEquals]: value hash for
/// primitives and records, identity hash for everything else.
@pragma('vm:prefer-inline')
int jsIdentityHash(Object? a) {
  if (a is String || a is num || a is bool || a is Record || a == null) return a.hashCode;
  return identityHashCode(a);
}

/// `typeof value` for the kinds of values Dart templates produce.
String jsTypeOf(Object? v) {
  if (v == null) return 'undefined';
  if (v is bool) return 'boolean';
  if (v is num) return 'number';
  if (v is String) return 'string';
  if (v is Function) return 'function';
  return 'object';
}

/// Angular's `ɵstringify`.
String stringify(Object? token) {
  if (token is String) return token;
  if (token is List) return '[${token.map(stringify).join(', ')}]';
  if (token == null) return '$token';
  if (token is num) return jsNumberToString(token);
  if (token is Type) return token.toString();
  final result = _objectToString(token);
  final newLineIndex = result.indexOf('\n');
  return newLineIndex >= 0 ? result.substring(0, newLineIndex) : result;
}

/// `Array.prototype.slice(start, end)` index normalisation.
(int, int) jsSliceRange(int length, int start, int? end) {
  var from = start < 0 ? (length + start < 0 ? 0 : length + start) : (start > length ? length : start);
  final e = end ?? length;
  final to = e < 0 ? (length + e < 0 ? 0 : length + e) : (e > length ? length : e);
  if (to < from) from = to;
  return (from, to);
}

/// `str.replace(search, replacement)` with a string pattern: replaces the
/// first occurrence, expanding `$$`, `$&`, `` $` `` and `$'` in
/// [replacement] (ECMAScript `GetSubstitution`).
String jsReplaceFirst(String str, String search, String replacement) {
  final pos = str.indexOf(search);
  if (pos < 0) return str;
  final String sub;
  if (!replacement.contains(r'$')) {
    sub = replacement;
  } else {
    final sb = StringBuffer();
    for (var i = 0; i < replacement.length; i++) {
      final c = replacement[i];
      if (c == r'$' && i + 1 < replacement.length) {
        final n = replacement[i + 1];
        if (n == r'$') {
          sb.write(r'$');
          i++;
          continue;
        } else if (n == '&') {
          sb.write(search);
          i++;
          continue;
        } else if (n == '`') {
          sb.write(str.substring(0, pos));
          i++;
          continue;
        } else if (n == "'") {
          sb.write(str.substring(pos + search.length));
          i++;
          continue;
        }
      }
      sb.write(c);
    }
    sub = sb.toString();
  }
  return str.substring(0, pos) + sub + str.substring(pos + search.length);
}
