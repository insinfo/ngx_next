// Formats numbers as `package:intl` does in the number pipes of ngdart
// 8.0.0-dev.4 (lib/src/common/pipes/number_pipe.dart), with the ngx_next
// locale data.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
library;

import '../../common/i18n/format_number.dart';
import '../../common/i18n/locale_data_api.dart' show getCurrencySymbol;

final RegExp _digits = RegExp(r'^(\d+)?\.((\d+)(\-(\d+))?)?$');

/// The digits to format with: unlike in Angular, up to three decimals unless
/// [digits] tells, whatever the style and the currency.
String _digitsInfo(String? digits) {
  if (digits == null) return '1.0-3';
  final m = _digits.firstMatch(digits);
  if (m == null) throw FormatException('$digits is not a valid digit info for number pipes');
  final max = int.parse(m[5] ?? '3');
  final min = int.parse(m[3] ?? '0');
  return '${int.parse(m[1] ?? '1')}.${min < max ? min : max}-$max';
}

String formatCompatDecimal(num value, String locale, String? digits) =>
    formatNumber(value, locale, _digitsInfo(digits));

String formatCompatPercent(num value, String locale, String? digits) {
  final info = _digitsInfo(digits);
  // `NaN` and infinity have no percent sign.
  return value.isFinite ? formatPercent(value, locale, info) : formatNumber(value, locale, info);
}

String formatCompatCurrency(num value, String locale, String code, bool symbolDisplay, String? digits) {
  final info = _digitsInfo(digits);
  if (value.isNaN) return formatNumber(value, locale, info);
  return formatCurrency(value, locale, symbolDisplay ? getCurrencySymbol(code, 'narrow', locale) : code, code, info);
}
