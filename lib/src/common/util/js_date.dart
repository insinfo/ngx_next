// JavaScript `Date` parsing semantics (`Date.parse` / `new Date(string)`) as
// implemented by V8 (src/date/dateparser*.{h,cc}): first the ECMAScript
// date-time string format, then the legacy heuristics.
//
// Angular's `toDate` falls back to `new Date(value)` for strings it does not
// recognise itself, and `timezoneToOffset` relies on
// `Date.parse('Jan 01, 1970 00:00:00 ' + timezone)`, so both are needed for
// parity.

/// The result of parsing: either a UTC instant (milliseconds) or a local
/// wall-clock time (no zone information in the string).
final class JsParsedDate {
  JsParsedDate.utc(this.epochMs)
      : isLocal = false,
        year = 0,
        month = 0,
        day = 0,
        hour = 0,
        minute = 0,
        second = 0,
        millisecond = 0;
  JsParsedDate.local(this.year, this.month, this.day, this.hour, this.minute, this.second, this.millisecond)
      : isLocal = true,
        epochMs = 0;

  final bool isLocal;
  final int epochMs;
  final int year;

  /// 1-based.
  final int month;
  final int day;
  final int hour;
  final int minute;
  final int second;
  final int millisecond;

  /// Converts to a (local) [DateTime], or null when out of JS range.
  DateTime? toDateTime() {
    final DateTime d;
    if (isLocal) {
      d = DateTime(year, month, day, hour, minute, second, millisecond);
    } else {
      if (epochMs.abs() > _maxTime) return null;
      d = DateTime.fromMillisecondsSinceEpoch(epochMs);
    }
    if (d.millisecondsSinceEpoch.abs() > _maxTime) return null;
    return d;
  }

  /// `Date.parse` result in milliseconds.
  int toEpochMs() => isLocal ? DateTime(year, month, day, hour, minute, second, millisecond).millisecondsSinceEpoch : epochMs;
}

const int _maxTime = 8640000000000000;

/// `Date.parse(str)`; null for `NaN`.
JsParsedDate? jsDateParse(String str) => _parseEs(str) ?? _LegacyParser(str).parse();

// --- ECMAScript Date Time String Format (V8 ParseES5DateTime) -------------

final RegExp _esDate = RegExp(r'^([+-]\d{6}|\d{4})(?:-(\d\d)(?:-(\d\d))?)?'
    r'(?:T(\d\d):(\d\d)(?::(\d\d)(?:\.(\d+))?)?(Z|[+-]\d\d:\d\d)?)?$');

JsParsedDate? _parseEs(String s) {
  final m = _esDate.firstMatch(s);
  if (m == null) return null;
  final ys = m[1]!;
  if (ys == '-000000') return null;
  final year = int.parse(ys);
  final month = m[2] == null ? 1 : int.parse(m[2]!);
  final day = m[3] == null ? 1 : int.parse(m[3]!);
  if (month < 1 || month > 12 || day < 1 || day > _daysInMonth(year, month)) return null;
  final hasTime = m[4] != null;
  final hour = hasTime ? int.parse(m[4]!) : 0;
  final minute = hasTime ? int.parse(m[5]!) : 0;
  final second = m[6] == null ? 0 : int.parse(m[6]!);
  var ms = 0;
  if (m[7] != null) {
    final frac = '${m[7]!}00';
    ms = int.parse(frac.substring(0, 3));
  }
  if (hour > 24 || minute > 59 || second > 59 || (hour == 24 && (minute != 0 || second != 0 || ms != 0))) {
    return null;
  }
  final tz = m[8];
  if (!hasTime || tz != null) {
    // Date-only forms are UTC; date-time forms with an offset are absolute.
    var offsetMin = 0;
    if (tz != null && tz != 'Z') {
      final sign = tz[0] == '-' ? -1 : 1;
      offsetMin = sign * (int.parse(tz.substring(1, 3)) * 60 + int.parse(tz.substring(4, 6)));
    }
    final utc = DateTime.utc(year, month, day, hour, minute - offsetMin, second, ms).millisecondsSinceEpoch;
    return JsParsedDate.utc(utc);
  }
  return JsParsedDate.local(year, month, day, hour, minute, second, ms);
}

bool _isLeap(int y) => (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;

int _daysInMonth(int y, int m) =>
    const [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1] + (m == 2 && _isLeap(y) ? 1 : 0);

// --- Legacy parser (V8 DateParser::Parse with Day/Time/TimeZone composers) --

const int _none = -0x7fffffff;

const List<String> _monthNames = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

const Map<String, int> _tzNames = {
  'ut': 0,
  'utc': 0,
  'z': 0,
  'gmt': 0,
  'cdt': -5,
  'cst': -6,
  'edt': -4,
  'est': -5,
  'mdt': -6,
  'mst': -7,
  'pdt': -7,
  'pst': -8,
};

class _Token {
  _Token(this.kind, this.text, [this.number = 0]);
  final String kind; // num, word, sign, sym, ws, end
  final String text;
  final int number;
  int get length => text.length;
}

class _LegacyParser {
  _LegacyParser(this.src);
  final String src;
  int _pos = 0;

  _Token _scan() {
    while (_pos < src.length) {
      final c = src.codeUnitAt(_pos);
      if (c == 0x28) {
        // Parenthesized comment.
        var depth = 0;
        while (_pos < src.length) {
          final ch = src.codeUnitAt(_pos++);
          if (ch == 0x28) depth++;
          if (ch == 0x29 && --depth == 0) break;
        }
        continue;
      }
      if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0xA0) {
        _pos++;
        return _Token('ws', ' ');
      }
      if (c >= 0x30 && c <= 0x39) {
        final start = _pos;
        while (_pos < src.length && src.codeUnitAt(_pos) >= 0x30 && src.codeUnitAt(_pos) <= 0x39) {
          _pos++;
        }
        final text = src.substring(start, _pos);
        final n = text.length > 9 ? 0x7fffffff : int.parse(text);
        return _Token('num', text, n);
      }
      if ((c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A)) {
        final start = _pos;
        while (_pos < src.length) {
          final ch = src.codeUnitAt(_pos);
          if (!((ch >= 0x41 && ch <= 0x5A) || (ch >= 0x61 && ch <= 0x7A))) break;
          _pos++;
        }
        return _Token('word', src.substring(start, _pos).toLowerCase());
      }
      _pos++;
      if (c == 0x2B || c == 0x2D) return _Token('sign', String.fromCharCode(c));
      return _Token('sym', String.fromCharCode(c));
    }
    return _Token('end', '');
  }

  final List<_Token> _tokens = [];
  int _i = 0;

  _Token get _peek => _tokens[_i];
  _Token _next() => _tokens[_i++];

  JsParsedDate? parse() {
    for (var t = _scan();; t = _scan()) {
      _tokens.add(t);
      if (t.kind == 'end') break;
    }
    // Day composer
    final comp = <int>[];
    var namedMonth = _none;
    // Time composer
    final time = <int>[];
    var hourOffset = _none; // 0 = am, 12 = pm
    // Timezone composer
    var tzSign = 0;
    var tzHour = _none;
    var tzMinute = _none;
    var tzUtc = false;
    var hasReadNumber = false;

    while (_peek.kind != 'end') {
      final token = _next();
      if (token.kind == 'num') {
        hasReadNumber = true;
        final n = token.number;
        if (_peek.kind == 'sym' && _peek.text == ':') {
          // An hour/minute: "h:m[:s[.ms]]".
          if (time.isNotEmpty) return null; // second time
          time.add(n);
          _next();
          if (_peek.kind != 'num') return null;
          time.add(_next().number);
          if (_peek.kind == 'sym' && _peek.text == ':') {
            _next();
            if (_peek.kind != 'num') return null;
            time.add(_next().number);
            if (_peek.kind == 'sym' && _peek.text == '.') {
              _next();
              if (_peek.kind != 'num') return null;
              final frac = _next().text;
              time.add(int.parse('${frac}00'.substring(0, 3)));
            }
          }
        } else if (_peek.kind == 'sym' && _peek.text == '.' && time.isEmpty && comp.length < 3) {
          comp.add(n);
          _next();
        } else {
          if (comp.length >= 3) return null;
          comp.add(n);
          if (_peek.kind == 'sym' && (_peek.text == '/' || _peek.text == ',' || _peek.text == '-')) _next();
        }
      } else if (token.kind == 'word') {
        final w = token.text;
        final tz = w.length <= 3 ? _tzNames[w] : null;
        if (tz != null) {
          tzUtc = true;
          tzSign = tz < 0 ? -1 : 1;
          tzHour = tz.abs();
          tzMinute = 0;
        } else if (w == 'am' || w == 'pm') {
          hourOffset = w == 'am' ? 0 : 12;
        } else if (w == 't' && hasReadNumber) {
          // ISO-like time separator
        } else if (w.length >= 3 && _monthNames.contains(w.substring(0, 3))) {
          namedMonth = _monthNames.indexOf(w.substring(0, 3)) + 1;
        } else if (hasReadNumber) {
          return null; // Garbage words are illegal after a number.
        }
      } else if (token.kind == 'sign' && (tzUtc || time.isNotEmpty)) {
        // UTC offset (only after UTC or time).
        tzSign = token.text == '-' ? -1 : 1;
        var n = 0;
        var length = 0;
        if (_peek.kind == 'num') {
          final t = _next();
          length = t.length;
          n = t.number;
        }
        hasReadNumber = true;
        if (length == 1 || length == 2) {
          tzHour = n;
          tzMinute = 0;
        } else if (length == 3 || length == 4) {
          tzHour = n ~/ 100;
          tzMinute = n % 100;
        } else {
          return null;
        }
      } else if (token.kind == 'sign' && _peek.kind == 'num' && comp.isNotEmpty) {
        // Date separator ("2015-6-15").
        continue;
      } else if (token.kind == 'ws' || token.kind == 'sym') {
        continue;
      } else if (token.kind == 'sign') {
        continue;
      }
    }

    // DayComposer::Write
    int year;
    int month;
    int day;
    if (comp.isEmpty) return null;
    if (namedMonth == _none) {
      if (comp.length == 3 && !_isDay(comp[0])) {
        year = comp[0];
        month = comp[1];
        day = comp[2];
      } else {
        if (comp.length < 2) return null;
        month = comp[0];
        day = comp[1];
        year = comp.length == 3 ? comp[2] : _none;
      }
    } else {
      month = namedMonth;
      if (comp.length == 1) {
        day = comp[0];
        year = _none;
      } else if (!_isDay(comp[0])) {
        year = comp[0];
        day = comp[1];
      } else {
        day = comp[0];
        year = comp[1];
      }
    }
    if (year == _none) year = 2001; // V8 default
    if (year >= 0 && year <= 49) {
      year += 2000;
    } else if (year >= 50 && year <= 99) {
      year += 1900;
    }
    if (month < 1 || month > 12 || day < 1 || day > _daysInMonth(year, month)) return null;

    // TimeComposer::Write
    var hour = time.isNotEmpty ? time[0] : 0;
    final minute = time.length > 1 ? time[1] : 0;
    final second = time.length > 2 ? time[2] : 0;
    final ms = time.length > 3 ? time[3] : 0;
    if (hourOffset != _none) {
      if (hour < 0 || hour > 12) return null;
      hour = hour % 12 + hourOffset;
    }
    if (hour > 24 || minute > 59 || second > 59 || (hour == 24 && (minute > 0 || second > 0 || ms > 0))) {
      return null;
    }

    // TimeZoneComposer::Write
    if (tzSign == 0 && !tzUtc) return JsParsedDate.local(year, month, day, hour, minute, second, ms);
    var total = tzHour == _none ? 0 : tzHour * 60 + (tzMinute == _none ? 0 : tzMinute);
    total *= tzSign == 0 ? 1 : tzSign;
    return JsParsedDate.utc(DateTime.utc(year, month, day, hour, minute - total, second, ms).millisecondsSinceEpoch);
  }

  static bool _isDay(int x) => x >= 1 && x <= 31;
}
