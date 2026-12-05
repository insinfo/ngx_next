// Port of angular/packages/common/src/i18n/format_date.ts.
//
// A JS `Date` is an instant whose getters read the local time zone; a local
// Dart [DateTime] behaves the same way (`year`, `month`, `hour`...), so
// Angular's algorithms (including its timezone shifting trick and wall-clock
// `setMinutes` arithmetic) are ported one to one.
import '../../core/view/view.dart' show ngDevModeEnabled;
import '../errors.dart';
import '../util/console.dart';
import '../util/js.dart';
import '../util/js_date.dart';
import 'locale_data_api.dart';

// ignore_for_file: non_constant_identifier_names

/// `ISO8601_DATE_REGEX`.
final RegExp ISO8601_DATE_REGEX =
    RegExp(r'^(\d{4,})-?(\d\d)-?(\d\d)(?:T(\d\d)(?::?(\d\d)(?::?(\d\d)(?:\.(\d+))?)?)?(Z|([+-])(\d\d):?(\d\d))?)?$');
//           1        2       3         4          5          6          7          8  9     10      11

final Map<String, Map<String, String>> _namedFormats = <String, Map<String, String>>{};

final RegExp _dateFormatsSplit = RegExp(
    r"((?:[^BEGHLMOSWYZabcdhmswyz']+)|(?:'(?:[^']|'')*')|(?:G{1,5}|y{1,4}|Y{1,4}|M{1,5}|L{1,5}|w{1,2}|W{1}|d{1,2}|E{1,6}|c{1,6}|a{1,5}|b{1,5}|B{1,5}|h{1,2}|H{1,2}|m{1,2}|s{1,2}|S{1,3}|z{1,4}|Z{1,5}|O{1,4}))([\s\S]*)");

const int _maxDateFormatLength = 256;

enum _ZoneWidth { short, shortGMT, long, extended }

enum _DateType { fullYear, month, date, hours, minutes, seconds, fractionalSeconds, day }

enum _TranslationType { dayPeriods, days, months, eras }

/// Formats a date according to locale rules (Angular's `formatDate`).
///
/// [value] is a [DateTime], a number (milliseconds since epoch) or a string
/// (ISO 8601 or anything `new Date(string)` accepts). [format] is a pattern
/// (`'yyyy-MM-dd'`) or a predefined name (`'short'`, `'mediumDate'`...).
/// [timezone] is an offset (`'+0430'`) or a standard UTC/GMT or continental US
/// time zone abbreviation; when omitted the local system timezone is used.
String formatDate(Object value, String format, String locale, [String? timezone]) {
  var date = toDate(value);
  _assertValidDateFormatLength(format);
  final namedFormat = _getNamedFormat(locale, format);
  final parts = _splitFormat(namedFormat.isNotEmpty ? namedFormat : format);

  if (ngDevModeEnabled) _assertValidDateFormat(parts);

  var dateTimezoneOffset = _getTimezoneOffset(date);
  if (timezone != null && timezone.isNotEmpty) {
    dateTimezoneOffset = timezoneToOffset(timezone, dateTimezoneOffset);
    date = convertTimezoneToLocal(date, timezone, true);
  }

  final text = StringBuffer();
  for (final value in parts) {
    final dateFormatter = _getDateFormatter(value);
    if (dateFormatter != null) {
      text.write(dateFormatter(date, locale, dateTimezoneOffset));
    } else if (value == "''") {
      text.write("'");
    } else {
      text.write(value.replaceAll(_quoteEdges, '').replaceAll("''", "'"));
    }
  }
  return text.toString();
}

final RegExp _quoteEdges = RegExp(r"(^'|'$)");

// Splitting a pattern only depends on the pattern, so the result is memoized
// (Angular re-splits on every call).
final Map<String, List<String>> _splitCache = <String, List<String>>{};

List<String> _splitFormat(String format) {
  final cached = _splitCache[format];
  if (cached != null) return cached;
  final parts = <String>[];
  var f = format;
  while (f.isNotEmpty) {
    final match = _dateFormatsSplit.firstMatch(f);
    if (match != null) {
      parts.add(match[1]!);
      final part = match[2];
      if (part == null || part.isEmpty) break;
      f = part;
    } else {
      parts.add(f);
      break;
    }
  }
  final result = List<String>.unmodifiable(parts);
  if (_splitCache.length < 512) _splitCache[format] = result;
  return result;
}

void _assertValidDateFormatLength(String format) {
  if (format.length > _maxDateFormatLength) {
    throw RuntimeError(
      RuntimeErrorCode.suspiciousDateFormat,
      'Date format is too long. Exceeded maximum length of $_maxDateFormatLength characters.',
    );
  }
}

final RegExp _yOnly = RegExp(r'^Y+$');
final RegExp _wOnly = RegExp(r'^w+$');

void _assertValidDateFormat(List<String> parts) {
  if (parts.any(_yOnly.hasMatch) && !parts.any(_wOnly.hasMatch)) {
    // "Y" indicates "week-based year", which differs from the actual calendar
    // year for a few days around Jan 1 most years.  Unless "w" is also
    // present (e.g. a date like "2024-W52") this is likely a mistake.  Users
    // probably meant "y" instead.
    final message = 'Suspicious use of week-based year "Y" in date pattern "${parts.join()}". '
        'Did you mean to use calendar year "y" instead?';
    if (parts.length == 1) {
      // NOTE: allow "YYYY" with just a warning, since it's used in tests.
      consoleError(formatRuntimeError(RuntimeErrorCode.suspiciousDateFormat, message));
    } else {
      throw RuntimeError(RuntimeErrorCode.suspiciousDateFormat, message);
    }
  }
}

/// `new Date(0); setFullYear(year, month, date); setHours(0, 0, 0)`:
/// local midnight of the given (0-based [month]) date, with overflow
/// normalisation and no two-digit-year mapping.
DateTime _createDate(int year, int month, int date) => DateTime(year, month + 1, date);

String _getNamedFormat(String locale, String format) {
  final localeId = getLocaleId(locale);
  final cache = _namedFormats[localeId] ??= <String, String>{};
  final cached = cache[format];
  if (cached != null && cached.isNotEmpty) return cached;

  var formatValue = '';
  switch (format) {
    case 'shortDate':
      formatValue = getLocaleDateFormat(locale, FormatWidth.short);
    case 'mediumDate':
      formatValue = getLocaleDateFormat(locale, FormatWidth.medium);
    case 'longDate':
      formatValue = getLocaleDateFormat(locale, FormatWidth.long);
    case 'fullDate':
      formatValue = getLocaleDateFormat(locale, FormatWidth.full);
    case 'shortTime':
      formatValue = getLocaleTimeFormat(locale, FormatWidth.short);
    case 'mediumTime':
      formatValue = getLocaleTimeFormat(locale, FormatWidth.medium);
    case 'longTime':
      formatValue = getLocaleTimeFormat(locale, FormatWidth.long);
    case 'fullTime':
      formatValue = getLocaleTimeFormat(locale, FormatWidth.full);
    case 'short':
      final shortTime = _getNamedFormat(locale, 'shortTime');
      final shortDate = _getNamedFormat(locale, 'shortDate');
      formatValue = _formatDateTime(getLocaleDateTimeFormat(locale, FormatWidth.short), [shortTime, shortDate]);
    case 'medium':
      final mediumTime = _getNamedFormat(locale, 'mediumTime');
      final mediumDate = _getNamedFormat(locale, 'mediumDate');
      formatValue = _formatDateTime(getLocaleDateTimeFormat(locale, FormatWidth.medium), [mediumTime, mediumDate]);
    case 'long':
      final longTime = _getNamedFormat(locale, 'longTime');
      final longDate = _getNamedFormat(locale, 'longDate');
      formatValue = _formatDateTime(getLocaleDateTimeFormat(locale, FormatWidth.long), [longTime, longDate]);
    case 'full':
      final fullTime = _getNamedFormat(locale, 'fullTime');
      final fullDate = _getNamedFormat(locale, 'fullDate');
      formatValue = _formatDateTime(getLocaleDateTimeFormat(locale, FormatWidth.full), [fullTime, fullDate]);
  }
  if (formatValue.isNotEmpty) cache[format] = formatValue;
  return formatValue;
}

final RegExp _placeholder = RegExp(r'\{([^}]+)}');
final RegExp _arrayIndex = RegExp(r'^(?:0|[1-9]\d*)$');

String _formatDateTime(String str, List<String> optValues) {
  return str.replaceAllMapped(_placeholder, (m) {
    final key = m[1]!;
    // `Object.hasOwn(array, key)`: own indexes and `length`.
    if (key == 'length') return '${optValues.length}';
    if (_arrayIndex.hasMatch(key)) {
      final i = int.parse(key);
      if (i < optValues.length) return optValues[i];
    }
    return m[0]!;
  });
}

String _padNumber(int num, int digits, [String minusSign = '-', bool trim = false, bool negWrap = false]) {
  var neg = '';
  var n = num;
  if (n < 0 || (negWrap && n <= 0)) {
    if (negWrap) {
      n = -n + 1;
    } else {
      n = -n;
      neg = minusSign;
    }
  }
  var strNum = n.toString();
  if (strNum.length < digits) strNum = strNum.padLeft(digits, '0');
  if (trim) strNum = strNum.substring(strNum.length - digits);
  return neg + strNum;
}

String _formatFractionalSeconds(int milliseconds, int digits) {
  final strMs = _padNumber(milliseconds, 3);
  return strMs.length > digits ? strMs.substring(0, digits) : strMs;
}

typedef _DateFormatter = String Function(DateTime date, String locale, int offset);

/// Returns a date formatter that transforms a date into its locale digit
/// representation.
_DateFormatter _dateGetter(_DateType name, int size, [int offset = 0, bool trim = false, bool negWrap = false]) {
  return (DateTime date, String locale, int _) {
    var part = _getDatePart(name, date);
    if (offset > 0 || part > -offset) part += offset;

    if (name == _DateType.hours) {
      if (part == 0 && offset == -12) part = 12;
    } else if (name == _DateType.fractionalSeconds) {
      return _formatFractionalSeconds(part, size);
    }

    final localeMinus = getLocaleNumberSymbol(locale, NumberSymbol.minusSign);
    return _padNumber(part, size, localeMinus, trim, negWrap);
  };
}

int _getDatePart(_DateType part, DateTime date) => switch (part) {
      _DateType.fullYear => date.year,
      _DateType.month => date.month - 1,
      _DateType.date => date.day,
      _DateType.hours => date.hour,
      _DateType.minutes => date.minute,
      _DateType.seconds => date.second,
      _DateType.fractionalSeconds => date.millisecond,
      _DateType.day => date.weekday % 7,
    };

/// Returns a date formatter that transforms a date into its locale string
/// representation.
_DateFormatter _dateStrGetter(_TranslationType name, TranslationWidth width,
    [FormStyle form = FormStyle.format, bool extended = false]) {
  return (DateTime date, String locale, int _) => _getDateTranslation(date, locale, name, width, form, extended);
}

/// Returns the locale translation of a date for a given form, type and width.
String _getDateTranslation(
    DateTime date, String locale, _TranslationType name, TranslationWidth width, FormStyle form, bool extended) {
  switch (name) {
    case _TranslationType.months:
      return getLocaleMonthNames(locale, form, width)[date.month - 1];
    case _TranslationType.days:
      return getLocaleDayNames(locale, form, width)[date.weekday % 7];
    case _TranslationType.dayPeriods:
      final currentHours = date.hour;
      final currentMinutes = date.minute;
      if (extended) {
        final rules = getLocaleExtraDayPeriodRules(locale);
        final dayPeriods = getLocaleExtraDayPeriods(locale, form, width);
        for (var index = 0; index < rules.length; index++) {
          final (from, to) = rules[index];
          var matched = false;
          if (to != null) {
            // morning, afternoon, evening, night
            final afterFrom = currentHours >= from.hours && currentMinutes >= from.minutes;
            final beforeTo =
                currentHours < to.hours || (currentHours == to.hours && currentMinutes < to.minutes);
            // We must account for normal rules that span a period during the
            // day (e.g. 6am-9am) where `from` is less (earlier) than `to`. But
            // also rules that span midnight (e.g. 10pm - 5am) where `from` is
            // greater (later!) than `to`.
            if (from.hours < to.hours) {
              matched = afterFrom && beforeTo;
            } else {
              matched = afterFrom || beforeTo;
            }
          } else {
            // noon or midnight
            matched = from.hours == currentHours && from.minutes == currentMinutes;
          }
          if (matched) {
            // `dayPeriods[index]` (undefined when out of range).
            return index < dayPeriods.length ? dayPeriods[index] : 'undefined';
          }
        }
      }
      // if no rules for the day periods, we use am/pm by default
      return getLocaleDayPeriods(locale, form, width)[currentHours < 12 ? 0 : 1];
    case _TranslationType.eras:
      return getLocaleEraNames(locale, width)[date.year <= 0 ? 0 : 1];
  }
}

/// Returns a date formatter that transforms a date and an offset into a
/// timezone with ISO8601 or GMT format depending on the width (eg: short =
/// +0430, short:GMT = GMT+4, long = GMT+04:30, extended = +04:30).
_DateFormatter _timeZoneGetter(_ZoneWidth width) {
  return (DateTime date, String locale, int offset) {
    final zone = -1 * offset;
    final minusSign = getLocaleNumberSymbol(locale, NumberSymbol.minusSign);
    // `zone > 0 ? Math.floor(zone / 60) : Math.ceil(zone / 60)` truncates.
    final hours = zone ~/ 60;
    final minutes = zone.remainder(60).abs();
    switch (width) {
      case _ZoneWidth.short:
        return '${zone >= 0 ? '+' : ''}${_padNumber(hours, 2, minusSign)}${_padNumber(minutes, 2, minusSign)}';
      case _ZoneWidth.shortGMT:
        return 'GMT${zone >= 0 ? '+' : ''}${_padNumber(hours, 1, minusSign)}';
      case _ZoneWidth.long:
        return 'GMT${zone >= 0 ? '+' : ''}${_padNumber(hours, 2, minusSign)}:${_padNumber(minutes, 2, minusSign)}';
      case _ZoneWidth.extended:
        if (offset == 0) return 'Z';
        return '${zone >= 0 ? '+' : ''}${_padNumber(hours, 2, minusSign)}:${_padNumber(minutes, 2, minusSign)}';
    }
  };
}

const int _january = 0;
const int _thursday = 4;

DateTime _getFirstThursdayOfYear(int year) {
  final firstDayOfYear = _createDate(year, _january, 1).weekday % 7;
  return _createDate(year, 0, 1 + (firstDayOfYear <= _thursday ? _thursday : _thursday + 7) - firstDayOfYear);
}

/// ISO Week starts on day 1 (Monday) and ends with day 0 (Sunday).
DateTime getThursdayThisIsoWeek(DateTime datetime) {
  // getDay returns 0-6 range with sunday as 0.
  final currentDay = datetime.weekday % 7;
  // On a Sunday, read the previous Thursday since ISO weeks start on Monday.
  final deltaToThursday = currentDay == 0 ? -3 : _thursday - currentDay;
  return _createDate(datetime.year, datetime.month - 1, datetime.day + deltaToThursday);
}

_DateFormatter _weekGetter(int size, [bool monthBased = false]) {
  return (DateTime date, String locale, int _) {
    int result;
    if (monthBased) {
      // `new Date(y, m, 1)`: the JS Date constructor maps years 0-99 to
      // 1900-1999.
      final y = date.year;
      final firstOfMonth = DateTime(y >= 0 && y <= 99 ? 1900 + y : y, date.month, 1);
      final nbDaysBefore1stDayOfMonth = firstOfMonth.weekday % 7 - 1;
      final today = date.day;
      result = 1 + ((today + nbDaysBefore1stDayOfMonth) / 7).floor();
    } else {
      final thisThurs = getThursdayThisIsoWeek(date);
      // Some days of a year are part of next year according to ISO 8601.
      // Compute the firstThurs from the year of this week's Thursday
      final firstThurs = _getFirstThursdayOfYear(thisThurs.year);
      final diff = thisThurs.millisecondsSinceEpoch - firstThurs.millisecondsSinceEpoch;
      result = 1 + (diff / 6.048e8 + 0.5).floor(); // Math.round; 6.048e8 ms per week
    }
    return _padNumber(result, size, getLocaleNumberSymbol(locale, NumberSymbol.minusSign));
  };
}

/// Returns a date formatter that provides the week-numbering year for the
/// input date.
_DateFormatter _weekNumberingYearGetter(int size, [bool trim = false]) {
  return (DateTime date, String locale, int _) {
    final thisThurs = getThursdayThisIsoWeek(date);
    final weekNumberingYear = thisThurs.year;
    return _padNumber(weekNumberingYear, size, getLocaleNumberSymbol(locale, NumberSymbol.minusSign), trim);
  };
}

final Map<String, _DateFormatter> _dateFormats = <String, _DateFormatter>{};

// Based on CLDR formats:
// See complete list: http://www.unicode.org/reports/tr35/tr35-dates.html#Date_Field_Symbol_Table
// See also explanations: http://cldr.unicode.org/translation/date-time
// TODO(ocombe): support all missing cldr formats: U, Q, D, F, e, j, J, C, A, v, V, X, x
// (inherited from Angular: these pattern letters are not supported upstream either)
_DateFormatter? _getDateFormatter(String format) {
  final cached = _dateFormats[format];
  if (cached != null) return cached;
  final _DateFormatter formatter;
  switch (format) {
    // Era name (AD/BC)
    case 'G':
    case 'GG':
    case 'GGG':
      formatter = _dateStrGetter(_TranslationType.eras, TranslationWidth.abbreviated);
    case 'GGGG':
      formatter = _dateStrGetter(_TranslationType.eras, TranslationWidth.wide);
    case 'GGGGG':
      formatter = _dateStrGetter(_TranslationType.eras, TranslationWidth.narrow);

    // 1 digit representation of the year, e.g. (AD 1 => 1, AD 199 => 199)
    case 'y':
      formatter = _dateGetter(_DateType.fullYear, 1, 0, false, true);
    // 2 digit representation of the year, padded (00-99). (e.g. AD 2001 => 01, AD 2010 => 10)
    case 'yy':
      formatter = _dateGetter(_DateType.fullYear, 2, 0, true, true);
    // 3 digit representation of the year, padded (000-999). (e.g. AD 2001 => 01, AD 2010 => 10)
    case 'yyy':
      formatter = _dateGetter(_DateType.fullYear, 3, 0, false, true);
    // 4 digit representation of the year (e.g. AD 1 => 0001, AD 2010 => 2010)
    case 'yyyy':
      formatter = _dateGetter(_DateType.fullYear, 4, 0, false, true);

    // 1 digit representation of the week-numbering year, e.g. (AD 1 => 1, AD 199 => 199)
    case 'Y':
      formatter = _weekNumberingYearGetter(1);
    // 2 digit representation of the week-numbering year, padded (00-99).
    case 'YY':
      formatter = _weekNumberingYearGetter(2, true);
    // 3 digit representation of the week-numbering year, padded (000-999).
    case 'YYY':
      formatter = _weekNumberingYearGetter(3);
    // 4 digit representation of the week-numbering year (e.g. AD 1 => 0001, AD 2010 => 2010)
    case 'YYYY':
      formatter = _weekNumberingYearGetter(4);

    // Month of the year (1-12), numeric
    case 'M':
    case 'L':
      formatter = _dateGetter(_DateType.month, 1, 1);
    case 'MM':
    case 'LL':
      formatter = _dateGetter(_DateType.month, 2, 1);

    // Month of the year (January, ...), string, format
    case 'MMM':
      formatter = _dateStrGetter(_TranslationType.months, TranslationWidth.abbreviated);
    case 'MMMM':
      formatter = _dateStrGetter(_TranslationType.months, TranslationWidth.wide);
    case 'MMMMM':
      formatter = _dateStrGetter(_TranslationType.months, TranslationWidth.narrow);

    // Month of the year (January, ...), string, standalone
    case 'LLL':
      formatter = _dateStrGetter(_TranslationType.months, TranslationWidth.abbreviated, FormStyle.standalone);
    case 'LLLL':
      formatter = _dateStrGetter(_TranslationType.months, TranslationWidth.wide, FormStyle.standalone);
    case 'LLLLL':
      formatter = _dateStrGetter(_TranslationType.months, TranslationWidth.narrow, FormStyle.standalone);

    // Week of the year (1, ... 52)
    case 'w':
      formatter = _weekGetter(1);
    case 'ww':
      formatter = _weekGetter(2);

    // Week of the month (1, ...)
    case 'W':
      formatter = _weekGetter(1, true);

    // Day of the month (1-31)
    case 'd':
      formatter = _dateGetter(_DateType.date, 1);
    case 'dd':
      formatter = _dateGetter(_DateType.date, 2);

    // Day of the Week StandAlone (1, 1, Mon, Monday, M, Mo)
    case 'c':
    case 'cc':
      formatter = _dateGetter(_DateType.day, 1);
    case 'ccc':
      formatter = _dateStrGetter(_TranslationType.days, TranslationWidth.abbreviated, FormStyle.standalone);
    case 'cccc':
      formatter = _dateStrGetter(_TranslationType.days, TranslationWidth.wide, FormStyle.standalone);
    case 'ccccc':
      formatter = _dateStrGetter(_TranslationType.days, TranslationWidth.narrow, FormStyle.standalone);
    case 'cccccc':
      formatter = _dateStrGetter(_TranslationType.days, TranslationWidth.short, FormStyle.standalone);

    // Day of the Week
    case 'E':
    case 'EE':
    case 'EEE':
      formatter = _dateStrGetter(_TranslationType.days, TranslationWidth.abbreviated);
    case 'EEEE':
      formatter = _dateStrGetter(_TranslationType.days, TranslationWidth.wide);
    case 'EEEEE':
      formatter = _dateStrGetter(_TranslationType.days, TranslationWidth.narrow);
    case 'EEEEEE':
      formatter = _dateStrGetter(_TranslationType.days, TranslationWidth.short);

    // Generic period of the day (am-pm)
    case 'a':
    case 'aa':
    case 'aaa':
      formatter = _dateStrGetter(_TranslationType.dayPeriods, TranslationWidth.abbreviated);
    case 'aaaa':
      formatter = _dateStrGetter(_TranslationType.dayPeriods, TranslationWidth.wide);
    case 'aaaaa':
      formatter = _dateStrGetter(_TranslationType.dayPeriods, TranslationWidth.narrow);

    // Extended period of the day (midnight, at night, ...), standalone
    case 'b':
    case 'bb':
    case 'bbb':
      formatter =
          _dateStrGetter(_TranslationType.dayPeriods, TranslationWidth.abbreviated, FormStyle.standalone, true);
    case 'bbbb':
      formatter = _dateStrGetter(_TranslationType.dayPeriods, TranslationWidth.wide, FormStyle.standalone, true);
    case 'bbbbb':
      formatter = _dateStrGetter(_TranslationType.dayPeriods, TranslationWidth.narrow, FormStyle.standalone, true);

    // Extended period of the day (midnight, night, ...), standalone
    case 'B':
    case 'BB':
    case 'BBB':
      formatter = _dateStrGetter(_TranslationType.dayPeriods, TranslationWidth.abbreviated, FormStyle.format, true);
    case 'BBBB':
      formatter = _dateStrGetter(_TranslationType.dayPeriods, TranslationWidth.wide, FormStyle.format, true);
    case 'BBBBB':
      formatter = _dateStrGetter(_TranslationType.dayPeriods, TranslationWidth.narrow, FormStyle.format, true);

    // Hour in AM/PM, (1-12)
    case 'h':
      formatter = _dateGetter(_DateType.hours, 1, -12);
    case 'hh':
      formatter = _dateGetter(_DateType.hours, 2, -12);

    // Hour of the day (0-23)
    case 'H':
      formatter = _dateGetter(_DateType.hours, 1);
    // Hour in day, padded (00-23)
    case 'HH':
      formatter = _dateGetter(_DateType.hours, 2);

    // Minute of the hour (0-59)
    case 'm':
      formatter = _dateGetter(_DateType.minutes, 1);
    case 'mm':
      formatter = _dateGetter(_DateType.minutes, 2);

    // Second of the minute (0-59)
    case 's':
      formatter = _dateGetter(_DateType.seconds, 1);
    case 'ss':
      formatter = _dateGetter(_DateType.seconds, 2);

    // Fractional second
    case 'S':
      formatter = _dateGetter(_DateType.fractionalSeconds, 1);
    case 'SS':
      formatter = _dateGetter(_DateType.fractionalSeconds, 2);
    case 'SSS':
      formatter = _dateGetter(_DateType.fractionalSeconds, 3);

    // Timezone ISO8601 short format (-0430)
    case 'Z':
    case 'ZZ':
    case 'ZZZ':
      formatter = _timeZoneGetter(_ZoneWidth.short);
    // Timezone ISO8601 extended format (-04:30)
    case 'ZZZZZ':
      formatter = _timeZoneGetter(_ZoneWidth.extended);

    // Timezone GMT short format (GMT+4)
    case 'O':
    case 'OO':
    case 'OOO':
    // Should be location, but fallback to format O instead because we don't have the data yet
    case 'z':
    case 'zz':
    case 'zzz':
      formatter = _timeZoneGetter(_ZoneWidth.shortGMT);
    // Timezone GMT long format (GMT+0430)
    case 'OOOO':
    case 'ZZZZ':
    // Should be location, but fallback to format O instead because we don't have the data yet
    case 'zzzz':
      formatter = _timeZoneGetter(_ZoneWidth.long);
    default:
      return null;
  }
  _dateFormats[format] = formatter;
  return formatter;
}

/// `date.getTimezoneOffset()`: minutes to add to local time to get UTC.
int _getTimezoneOffset(DateTime date) => -date.timeZoneOffset.inMinutes;

final RegExp _colons = RegExp(':');

/// Converts a timezone (`'+0430'`, `'UTC'`, `'EST'`...) to an offset in
/// minutes with the sign convention of `Date.getTimezoneOffset`; returns
/// [fallback] when the timezone is not understood.
int timezoneToOffset(String timezone, int fallback) {
  // Support: IE 11 only, Edge 13-15+
  // IE/Edge do not "understand" colon (`:`) in timezone
  final tz = timezone.replaceAll(_colons, '');
  final parsed = jsDateParse('Jan 01, 1970 00:00:00 $tz');
  if (parsed == null) return fallback;
  // `Date.parse(...) / 60000` (not necessarily integral for sub-minute offsets).
  return (parsed.toEpochMs() / 60000).truncate();
}

DateTime _addDateMinutes(DateTime date, int minutes) {
  // `setMinutes(getMinutes() + minutes)` works on local wall-clock fields.
  return DateTime(date.year, date.month, date.day, date.hour, date.minute + minutes, date.second, date.millisecond,
      date.microsecond);
}

/// Shifts [date] so that its local fields show the wall-clock time in
/// [timezone] (Angular's `convertTimezoneToLocal`).
DateTime convertTimezoneToLocal(DateTime date, String timezone, bool reverse) {
  final reverseValue = reverse ? -1 : 1;
  final dateTimezoneOffset = _getTimezoneOffset(date);
  final timezoneOffset = timezoneToOffset(timezone, dateTimezoneOffset);
  return _addDateMinutes(date, reverseValue * (timezoneOffset - dateTimezoneOffset));
}

final RegExp _isoDateOnly = RegExp(r'^(\d{4}(-\d{1,2}(-\d{1,2})?)?)$');

/// Converts a value to a [DateTime] (Angular's `toDate`).
///
/// Supported input formats:
/// - [DateTime] (UTC instances are converted to local time, as a JS `Date`
///   always exposes local fields)
/// - number: timestamp
/// - string: numeric (e.g. "1234"), ISO and date strings in a format
///   supported by JS `new Date(string)`.
///
/// Note: ISO strings without time return a date without timeoffset.
///
/// Throws if unable to convert to a date.
DateTime toDate(Object? value) {
  if (value is DateTime) return value.isUtc ? value.toLocal() : value;

  if (value is num && !value.isNaN) return _fromEpoch(value, value);

  if (value is String) {
    final str = jsTrim(value);

    if (_isoDateOnly.hasMatch(str)) {
      // For ISO Strings without time the day, month and year must be
      // extracted from the ISO String before Date creation to avoid time
      // offset and errors in the new Date.
      final parts = str.split('-').map(int.parse).toList();
      final y = parts[0];
      final m = parts.length > 1 ? parts[1] : 1;
      final d = parts.length > 2 ? parts[2] : 1;
      return _createDate(y, m - 1, d);
    }

    final parsedNb = jsParseFloat(str);

    // any string that only contains numbers, like "1234" but not like "1234hello"
    if (!(jsStringToNumber(str) - parsedNb).isNaN) return _fromEpoch(parsedNb, value);

    final match = ISO8601_DATE_REGEX.firstMatch(str);
    if (match != null) return isoStringToDate(match);

    final parsed = jsDateParse(str)?.toDateTime();
    if (parsed != null) return parsed;
  }

  throw RuntimeError(RuntimeErrorCode.invalidToDateConversion, 'Unable to convert "${jsToString(value)}" into a date');
}

/// `new Date(number)`. JS returns an *Invalid Date* outside of +-8.64e15 ms;
/// Dart cannot represent one, so that case throws like any other invalid
/// input.
DateTime _fromEpoch(num ms, Object? original) {
  if (!ms.isFinite || ms.abs() > 8.64e15) {
    throw RuntimeError(
        RuntimeErrorCode.invalidToDateConversion, 'Unable to convert "${jsToString(original)}" into a date');
  }
  return DateTime.fromMillisecondsSinceEpoch(ms.truncate());
}

/// Converts a date in ISO8601 to a [DateTime] (Angular's `isoStringToDate`).
DateTime isoStringToDate(RegExpMatch match) {
  var tzHour = 0;
  var tzMin = 0;

  // if there is a timezone defined like "+01:00" or "+0100"
  if (match[9] != null) {
    tzHour = int.parse('${match[9]}${match[10]}');
    tzMin = int.parse('${match[9]}${match[11]}');
  }
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  final h = int.parse(match[4] ?? '0') - tzHour;
  final m = int.parse(match[5] ?? '0') - tzMin;
  final s = int.parse(match[6] ?? '0');
  // The ECMAScript specification defines that `DateTime` milliseconds should
  // always be rounded down, so that `999.9ms` becomes `999ms`.
  final ms = (double.parse('0.${match[7] ?? 0}') * 1000).floor();
  // match[8] means that the string contains "Z" (UTC) or a timezone like
  // "+01:00" or "+0100"
  if (match[8] != null) return DateTime.utc(year, month, day, h, m, s, ms).toLocal();
  return DateTime(year, month, day, h, m, s, ms);
}

/// Angular's `isDate`: a (valid) date object.
bool isDate(Object? value) => value is DateTime;
