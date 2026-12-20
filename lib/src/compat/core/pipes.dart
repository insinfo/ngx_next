// AngularDart pipes (ngdart 8.0.0-dev.4 lib/src/common/pipes/): the
// `commonPipes` list, and the pipes that differ from Angular's (the number
// pipes, `DatePipe`, `ReplacePipe`). The others are the ngx_next pipes, with
// the same names and arguments.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
//
// TODO(compat): ngdart formats with `package:intl` in `Intl.defaultLocale`;
// these pipes use the ngx_next locale data of `LOCALE_ID` (provide it, e.g.
// `ValueProvider.forToken(LOCALE_ID, 'pt-BR')` after registering the
// locale data), as package:intl is not a dependency of ngx_next.
library;

import '../../common/i18n/locale_data.dart' show LOCALE_ID;
import '../../common/pipes/async_pipe.dart' show AsyncPipe;
import '../../common/pipes/case_conversion_pipes.dart' show LowerCasePipe, UpperCasePipe;
import '../../common/pipes/invalid_pipe_argument_error.dart' show invalidPipeArgumentError;
import '../../common/pipes/slice_pipe.dart' show SlicePipe;
import '../../core/di/injector.dart' show inject;
import '../../core/metadata.dart';
import 'date_format.dart';
import 'number_format.dart';

export '../../common/pipes/async_pipe.dart' show AsyncPipe;
export '../../common/pipes/case_conversion_pipes.dart' show LowerCasePipe, UpperCasePipe;
export '../../common/pipes/slice_pipe.dart' show SlicePipe;

/// Formats a number (ngdart `DecimalPipe`): `number:digits`, where `digits` is
/// `{minIntegerDigits}.{minFractionDigits}-{maxFractionDigits}`, `1.0-3` by
/// default.
@Pipe('number')
class DecimalPipe {
  DecimalPipe() : _locale = inject<String>(LOCALE_ID);

  final String _locale;

  String? transform(Object? value, [String? digits]) {
    if (value == null) return null;
    if (value is! num) throw invalidPipeArgumentError(DecimalPipe, value);
    return formatCompatDecimal(value, _locale, digits);
  }
}

/// Formats a number as a percentage (ngdart `PercentPipe`): `percent:digits`,
/// with the `digits` of [DecimalPipe]. Unlike Angular's, it shows up to three
/// decimals by default.
@Pipe('percent')
class PercentPipe {
  PercentPipe() : _locale = inject<String>(LOCALE_ID);

  final String _locale;

  String? transform(Object? value, [String? digits]) {
    if (value == null) return null;
    if (value is! num) throw invalidPipeArgumentError(PercentPipe, value);
    return formatCompatPercent(value, _locale, digits);
  }
}

/// Formats a number as a currency (ngdart `CurrencyPipe`):
/// `currency:currencyCode:symbolDisplay:digits`, where `symbolDisplay`
/// shows the symbol (`$`) instead of the code (`USD`), with the `digits` of
/// [DecimalPipe]. Unlike in Angular, their default does not depend on the
/// currency.
@Pipe('currency')
class CurrencyPipe {
  CurrencyPipe() : _locale = inject<String>(LOCALE_ID);

  final String _locale;

  String? transform(Object? value, [String currencyCode = 'USD', bool symbolDisplay = false, String? digits]) {
    if (value == null) return null;
    if (value is! num) throw invalidPipeArgumentError(CurrencyPipe, value);
    return formatCompatCurrency(value, _locale, currencyCode, symbolDisplay, digits);
  }
}

/// Formats a date (ngdart `DatePipe`): `date:pattern`, where the value is a
/// `DateTime` or a number of milliseconds since the epoch.
///
/// The pattern is one of `package:intl`, which Angular's differ from: the
/// order and the punctuation of the fields of a skeleton, such as `yMMMd` or
/// `jm`, are those of the locale. It may be `medium`, `short`, `fullDate`,
/// `longDate`, `mediumDate` (the default), `shortDate`, `mediumTime` or
/// `shortTime`, which name skeletons.
@Pipe('date')
class DatePipe {
  DatePipe() : _locale = inject<String>(LOCALE_ID);

  final String _locale;

  static const Map<String, String> _aliases = {
    'medium': 'yMMMdjms',
    'short': 'yMdjm',
    'fullDate': 'yMMMMEEEEd',
    'longDate': 'yMMMMd',
    'mediumDate': 'yMMMd',
    'shortDate': 'yMd',
    'mediumTime': 'jms',
    'shortTime': 'jm',
  };

  String? transform(Object? value, [String pattern = 'mediumDate']) {
    if (value == null) return null;
    final date = switch (value) {
      DateTime() => value,
      num() => DateTime.fromMillisecondsSinceEpoch(value.toInt()),
      _ => throw invalidPipeArgumentError(DatePipe, value),
    };
    return formatCompatDate(date, _aliases[pattern] ?? pattern, _locale);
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
