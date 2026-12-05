// JavaScript built-ins whose exact semantics the worker relies on
// (`parseInt`, `Date.parse`, `String(number)`), so that the Dart worker
// takes the same decisions as Angular's on the same inputs: e.g. an
// unparsable `Date`/`Expires` header yields NaN, and comparisons with NaN
// are false (the response is then *not* considered stale).
import '../js_json.dart' show jsNumberToString;

/// JavaScript's `String(n)`.
String jsNumberString(num n) => n.isNaN ? 'NaN' : (n.isInfinite ? (n > 0 ? 'Infinity' : '-Infinity') : jsNumberToString(n));

/// JavaScript's `String(error)` for a caught value.
String jsErrorString(Object? error) => '$error';

final RegExp _parseIntRe = RegExp(r'^[\s\uFEFF\xA0]*([+-]?)(0[xX][0-9a-fA-F]+|[0-9]+)', unicode: true);

/// JavaScript's `parseInt(s)` (radix 10, or 16 with a `0x` prefix): the
/// leading integer of [s], or NaN.
double jsParseInt(String s) {
  final m = _parseIntRe.firstMatch(s);
  if (m == null) return double.nan;
  final digits = m[2]!;
  final value = digits.length > 2 && (digits[1] == 'x' || digits[1] == 'X')
      ? BigInt.parse(digits.substring(2), radix: 16).toDouble()
      : BigInt.parse(digits).toDouble();
  return m[1] == '-' ? -value : value;
}

const Map<String, int> _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, //
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};

// RFC 7231 IMF-fixdate (`Sun, 06 Nov 1994 08:49:37 GMT`) and obsolete
// RFC 850 (`Sunday, 06-Nov-94 08:49:37 GMT`) dates, with an optional zone.
final RegExp _rfcDate = RegExp(
    r'^\s*(?:[A-Za-z]+,?\s+)?(\d{1,2})[\s-]+([A-Za-z]{3})[A-Za-z]*[\s-]+(\d{2,4})'
    r'(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?\s*(GMT|UTC|UT|Z|[+-]\d{4})?\s*$');

// asctime (`Sun Nov  6 08:49:37 1994`).
final RegExp _asctimeDate = RegExp(
    r'^\s*(?:[A-Za-z]+\s+)?([A-Za-z]{3})[A-Za-z]*\s+(\d{1,2})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s+(\d{4})\s*(GMT|UTC|Z|[+-]\d{4})?\s*$');

final RegExp _isoDateOnly = RegExp(r'^\d{4}(-\d{2}(-\d{2})?)?$');

/// JavaScript's `Date.parse(s)` for the formats browsers agree on: ISO 8601
/// (date-only forms are UTC, date-times without offset are local time) and
/// the HTTP date formats (IMF-fixdate, RFC 850 and asctime). Returns the
/// time in milliseconds since the epoch, or NaN.
double jsDateParse(String s) {
  final trimmed = s.trim();
  if (_isoDateOnly.hasMatch(trimmed)) {
    final parts = trimmed.split('-');
    final year = int.parse(parts[0]);
    final month = parts.length > 1 ? int.parse(parts[1]) : 1;
    final day = parts.length > 2 ? int.parse(parts[2]) : 1;
    if (month < 1 || month > 12 || day < 1 || day > 31) return double.nan;
    return DateTime.utc(year, month, day).millisecondsSinceEpoch.toDouble();
  }
  if (trimmed.length >= 10 && trimmed.codeUnitAt(4) == 0x2d /* - */) {
    final iso = DateTime.tryParse(trimmed);
    if (iso != null) return iso.millisecondsSinceEpoch.toDouble();
  }

  var m = _rfcDate.firstMatch(trimmed);
  if (m != null) {
    final month = _months[m[2]!.toLowerCase()];
    if (month == null) return double.nan;
    var year = int.parse(m[3]!);
    if (m[3]!.length == 2) year += year < 50 ? 2000 : 1900;
    return _compose(year, month, int.parse(m[1]!), m[4], m[5], m[6], m[7]);
  }
  m = _asctimeDate.firstMatch(trimmed);
  if (m != null) {
    final month = _months[m[1]!.toLowerCase()];
    if (month == null) return double.nan;
    return _compose(int.parse(m[6]!), month, int.parse(m[2]!), m[3], m[4], m[5], m[7]);
  }
  return double.nan;
}

double _compose(int year, int month, int day, String? h, String? min, String? sec, String? zone) {
  final hour = h == null ? 0 : int.parse(h);
  final minute = min == null ? 0 : int.parse(min);
  final second = sec == null ? 0 : int.parse(sec);
  if (day < 1 || day > 31 || hour > 24 || minute > 59 || second > 59) return double.nan;
  if (zone == null) {
    // No zone: local time, like JavaScript.
    return DateTime(year, month, day, hour, minute, second).millisecondsSinceEpoch.toDouble();
  }
  var ms = DateTime.utc(year, month, day, hour, minute, second).millisecondsSinceEpoch;
  if (zone.startsWith('+') || zone.startsWith('-')) {
    final offset = int.parse(zone.substring(1, 3)) * 60 + int.parse(zone.substring(3, 5));
    ms -= (zone.startsWith('-') ? -offset : offset) * 60000;
  }
  return ms.toDouble();
}
