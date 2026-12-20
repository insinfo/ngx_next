// Formats dates as `package:intl` does in the `date` pipe of ngdart
// 8.0.0-dev.4 (lib/src/common/pipes/date_pipe.dart, `_formatDate`), with the
// names of the ngx_next locale data.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
library;

import '../../common/i18n/locale_data_api.dart';
import 'date_patterns.dart';

final RegExp _multiPart = RegExp(r'^([yMdE]+)([Hjms]+)$');

/// The fields of a pattern; the rest is literal (intl's `DateFormat`).
final RegExp _fields = RegExp(r"'(?:[^']|'')*'|G+|y+|M+|k+|S+|E+|a+|h+|K+|H+|c+|L+|Q+|d+|D+|m+|s+|v+|z+|Z+");

final Map<(String, String), String> _resolved = {};

/// Formats [date] with [pattern], which may be a skeleton such as `yMMMd`: the
/// pattern the [locale] has for these fields.
String formatCompatDate(DateTime date, String pattern, String locale) {
  final resolved = _resolved[(locale, pattern)] ??= _resolve(pattern, locale);
  final zero = _patternsOf(locale)?.zero ?? '0';
  return resolved.splitMapJoin(_fields, onMatch: (m) {
    final field = m[0]!;
    if (field.startsWith("'")) {
      return field == "''" ? "'" : field.substring(1, field.length - 1).replaceAll("''", "'");
    }
    return _format(date, field[0], field.length, locale, zero);
  });
}

String _resolve(String pattern, String locale) {
  String skeleton(String text) {
    final i = dateSkeletons.indexOf(text);
    if (i < 0) return text;
    final patterns = _patternsOf(locale);
    if (patterns == null) {
      throw ArgumentError.value(text, 'pattern',
          'The date pipe has no pattern for these fields in the locale "$locale": write it out (for example "dd/MM/yyyy"), '
              'or call initializeDateFormatting()');
    }
    return patterns.patterns[i];
  }

  final parts = _multiPart.firstMatch(pattern);
  return parts == null ? skeleton(pattern) : '${skeleton(parts[1]!)}, ${skeleton(parts[2]!)}';
}

Map<String, DatePatterns> _others = const {};

/// Adds the patterns that [formatCompatDate] does not have.
void addCompatDatePatterns(Map<String, DatePatterns> patterns) {
  _others = patterns;
  _resolved.clear();
}

DatePatterns? _patternsOf(String locale) {
  final parts = locale.replaceAll('-', '_').split('_');
  final language = parts.first.toLowerCase();
  DatePatterns? find(String name) => datePatterns[name] ?? _others[name];
  return (parts.length < 2 ? null : find('${language}_${parts.last.toUpperCase()}')) ?? find(language);
}

/// Formats the field [letter], written [width] times (intl's
/// `_DateFormatPatternField`).
String _format(DateTime date, String letter, int width, String locale, String zero) {
  String number(int width, int value) {
    final text = '$value'.padLeft(width, '0');
    if (zero == '0') return text;
    final offset = zero.codeUnitAt(0) - 0x30;
    return String.fromCharCodes([for (final c in text.codeUnits) c >= 0x30 && c <= 0x39 ? c + offset : c]);
  }

  String day(FormStyle style, TranslationWidth width) => getLocaleDayNames(locale, style, width)[date.weekday % 7];
  String month(FormStyle style) => switch (width) {
        5 => getLocaleMonthNames(locale, style, TranslationWidth.narrow)[date.month - 1],
        4 => getLocaleMonthNames(locale, style, TranslationWidth.wide)[date.month - 1],
        3 => getLocaleMonthNames(locale, style, TranslationWidth.abbreviated)[date.month - 1],
        _ => number(width, date.month),
      };
  switch (letter) {
    case 'G':
      return getLocaleEraNames(
          locale, width >= 4 ? TranslationWidth.wide : TranslationWidth.abbreviated)[date.year > 0 ? 1 : 0];
    case 'y':
      final year = date.year.abs();
      return width == 2 ? number(2, year % 100) : number(width, year);
    case 'M':
      return month(FormStyle.format);
    case 'L':
      return month(FormStyle.standalone);
    case 'Q':
      final quarter = (date.month - 1) ~/ 3;
      final patterns = _patternsOf(locale);
      if (width == 3 && patterns != null) return patterns.shortQuarters[quarter];
      if (width == 4 && patterns != null) return patterns.quarters[quarter];
      return number(width, quarter + 1);
    case 'd':
      return number(width, date.day);
    case 'D':
      return number(width, DateTime.utc(date.year, date.month, date.day).difference(DateTime.utc(date.year)).inDays + 1);
    case 'E':
      return day(FormStyle.format, width >= 4 ? TranslationWidth.wide : TranslationWidth.abbreviated);
    case 'c':
      return switch (width) {
        5 => day(FormStyle.standalone, TranslationWidth.narrow),
        4 => day(FormStyle.standalone, TranslationWidth.wide),
        3 => day(FormStyle.standalone, TranslationWidth.abbreviated),
        _ => number(1, date.day),
      };
    case 'a':
      return getLocaleDayPeriods(locale, FormStyle.format, TranslationWidth.wide)[date.hour >= 12 ? 1 : 0];
    case 'h':
      return number(width, date.hour % 12 == 0 ? 12 : date.hour % 12);
    case 'H':
      return number(width, date.hour);
    case 'K':
      return number(width, date.hour % 12);
    case 'k':
      return number(width, date.hour == 0 ? 24 : date.hour);
    case 'm':
      return number(width, date.minute);
    case 's':
      return number(width, date.second);
    case 'S':
      return '${number(3, date.millisecond)}${width > 3 ? number(width - 3, 0) : ''}';
    // intl formats no time zones.
    default:
      return '';
  }
}
