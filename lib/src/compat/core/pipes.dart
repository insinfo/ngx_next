// AngularDart pipes (ngdart 8.0.0-dev.4 lib/src/common/pipes/): the
// `commonPipes` list, and the pipes whose AngularDart API differs from
// Angular's (`CurrencyPipe`, `ReplacePipe`). The others are the ngx_next
// pipes, with the same names and arguments.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
//
// TODO(compat): ngdart formats with `package:intl` in `Intl.defaultLocale`;
// these pipes use the ngx_next locale data of `LOCALE_ID` (provide it, e.g.
// `ValueProvider.forToken(LOCALE_ID, 'pt-BR')` after registering the
// locale data), as package:intl is not a dependency of ngx_next.
library;

import '../../common/i18n/format_number.dart' show formatCurrency;
import '../../common/i18n/locale_data_api.dart' show getCurrencySymbol;
import '../../common/pipes/async_pipe.dart' show AsyncPipe;
import '../../common/pipes/case_conversion_pipes.dart' show LowerCasePipe, UpperCasePipe;
import '../../common/pipes/date_pipe.dart' show DatePipe;
import '../../common/pipes/invalid_pipe_argument_error.dart' show invalidPipeArgumentError;
import '../../common/pipes/number_pipe.dart' show DecimalPipe, PercentPipe;
import '../../common/pipes/slice_pipe.dart' show SlicePipe;
import '../../core/di/injector.dart' show inject;
import '../../common/i18n/locale_data.dart' show LOCALE_ID;
import '../../core/metadata.dart';

export '../../common/pipes/async_pipe.dart' show AsyncPipe;
export '../../common/pipes/case_conversion_pipes.dart' show LowerCasePipe, UpperCasePipe;
export '../../common/pipes/date_pipe.dart' show DatePipe;
export '../../common/pipes/number_pipe.dart' show DecimalPipe, PercentPipe;
export '../../common/pipes/slice_pipe.dart' show SlicePipe;

/// Formats a number as a currency (ngdart `CurrencyPipe`):
/// `currency:currencyCode:symbolDisplay:digits`, where `symbolDisplay`
/// shows the symbol (`$`) instead of the code (`USD`).
@Pipe('currency')
class CurrencyPipe {
  CurrencyPipe() : _locale = inject<String>(LOCALE_ID);

  final String _locale;

  String? transform(Object? value, [String currencyCode = 'USD', bool symbolDisplay = false, String? digits]) {
    if (value == null) return null;
    if (value is! num) throw invalidPipeArgumentError(CurrencyPipe, value);
    final display = symbolDisplay ? getCurrencySymbol(currencyCode, 'narrow', _locale) : currencyCode;
    return formatCurrency(value, _locale, display, currencyCode, digits);
  }
}

/// Replaces matches of a pattern (ngdart `ReplacePipe`):
/// `replace:pattern:replacement`, where pattern is a `String` (first match)
/// or a `RegExp` (all matches) and replacement a `String` or a
/// `String Function(Match)`.
@Pipe('replace')
class ReplacePipe {
  const ReplacePipe();

  Object? transform(Object? value, Object pattern, Object replacement) {
    if (value == null) return value;
    if (value is! String && value is! num) throw invalidPipeArgumentError(ReplacePipe, value);
    final input = value.toString();
    if (pattern is! String && pattern is! RegExp) throw invalidPipeArgumentError(ReplacePipe, pattern);
    if (replacement is! String && replacement is! Function) throw invalidPipeArgumentError(ReplacePipe, replacement);
    if (replacement is String Function(Match)) {
      final regExp = pattern is String ? RegExp(pattern) : pattern as RegExp;
      return input.replaceAllMapped(regExp, replacement);
    }
    if (pattern is RegExp) return input.replaceAll(pattern, replacement as String);
    return input.replaceFirst(pattern as String, replacement as String);
  }
}

/// The AngularDart common pipes (ngdart `commonPipes`).
const commonPipes = [
  AsyncPipe,
  UpperCasePipe,
  LowerCasePipe,
  SlicePipe,
  DecimalPipe,
  PercentPipe,
  CurrencyPipe,
  DatePipe,
  ReplacePipe,
];
