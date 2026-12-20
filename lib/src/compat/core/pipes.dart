// AngularDart pipes (ngdart 8.0.0-dev.4 lib/src/common/pipes/): the
// `commonPipes` list, and the pipes that differ from Angular's (`AsyncPipe`,
// the number pipes, `DatePipe`, `ReplacePipe`). The others are the ngx_next
// pipes, with the same names and arguments.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
//
// TODO(compat): ngdart formats with `package:intl` in `Intl.defaultLocale`;
// these pipes use the ngx_next locale data of `LOCALE_ID` (provide it, e.g.
// `ValueProvider.forToken(LOCALE_ID, 'pt-BR')` after registering the
// locale data), as package:intl is not a dependency of ngx_next.
library;

import 'dart:async';

import '../../common/i18n/locale_data.dart' show LOCALE_ID;
import '../../common/pipes/case_conversion_pipes.dart' show LowerCasePipe, UpperCasePipe;
import '../../common/pipes/slice_pipe.dart' show SlicePipe;
import '../../core/di/injector.dart' show OnDestroy;
import '../../core/metadata.dart';
import '../../core/view/view.dart' show ChangeDetectorRef;
import 'date_format.dart';
import 'number_format.dart';
import 'pipe_locale.dart';

export '../../common/pipes/case_conversion_pipes.dart' show LowerCasePipe, UpperCasePipe;
export '../../common/pipes/slice_pipe.dart' show SlicePipe;

/// Thrown by a pipe for a value it does not take (ngdart's, which is not
/// exported either: catch [FormatException]).
class InvalidPipeArgumentException extends FormatException {
  InvalidPipeArgumentException(Type type, Object? value) : super("Invalid argument '$value' for pipe '$type'");
}

/// The last value of a `Stream` or a `Future` (ngdart `AsyncPipe`).
///
/// Unlike Angular's, it stays subscribed to a stream that emits an error.
/// Errors are reported as uncaught errors of the zone.
@Pipe('async', pure: false)
class AsyncPipe implements OnDestroy {
  AsyncPipe(this._ref);

  final ChangeDetectorRef _ref;
  Object? _latestValue;
  Object? _obj;
  StreamSubscription<Object?>? _subscription;

  dynamic transform(Object? obj) {
    final current = _obj;
    // `StreamController.stream` is a new object, equal to the others, on each
    // read.
    if (!identical(obj, current) && !(obj is Stream<Object?> && obj == current)) {
      _dispose();
      if (obj != null) _subscribe(obj);
    }
    return _latestValue;
  }

  void _subscribe(Object obj) {
    _obj = obj;
    void update(Object? value) {
      if (!identical(obj, _obj)) return;
      _latestValue = value;
      _ref.markForCheck();
    }

    if (obj is Future<Object?>) {
      obj.then(update);
    } else if (obj is Stream<Object?>) {
      _subscription = obj.listen(update);
    } else {
      throw InvalidPipeArgumentException(AsyncPipe, obj);
    }
  }

  void _dispose() {
    _subscription?.cancel();
    _subscription = null;
    _latestValue = null;
    _obj = null;
  }

  @override
  void ngOnDestroy() => _dispose();
}

/// Formats a number (ngdart `DecimalPipe`): `number:digits`, where `digits` is
/// `{minIntegerDigits}.{minFractionDigits}-{maxFractionDigits}`, `1.0-3` by
/// default.
@Pipe('number')
class DecimalPipe {
  const DecimalPipe([@Optional() @Inject(LOCALE_ID) this._locale]);

  final String? _locale;

  String? transform(Object? value, [String? digits]) {
    if (value == null) return null;
    if (value is! num) throw InvalidPipeArgumentException(DecimalPipe, value);
    return formatCompatDecimal(value, _locale ?? pipeLocale(), digits);
  }
}

/// Formats a number as a percentage (ngdart `PercentPipe`): `percent:digits`,
/// with the `digits` of [DecimalPipe]. Unlike Angular's, it shows up to three
/// decimals by default.
@Pipe('percent')
class PercentPipe {
  const PercentPipe([@Optional() @Inject(LOCALE_ID) this._locale]);

  final String? _locale;

  String? transform(Object? value, [String? digits]) {
    if (value == null) return null;
    if (value is! num) throw InvalidPipeArgumentException(PercentPipe, value);
    return formatCompatPercent(value, _locale ?? pipeLocale(), digits);
  }
}

/// Formats a number as a currency (ngdart `CurrencyPipe`):
/// `currency:currencyCode:symbolDisplay:digits`, where `symbolDisplay`
/// shows the symbol (`$`) instead of the code (`USD`), with the `digits` of
/// [DecimalPipe]. Unlike in Angular, their default does not depend on the
/// currency.
@Pipe('currency')
class CurrencyPipe {
  const CurrencyPipe([@Optional() @Inject(LOCALE_ID) this._locale]);

  final String? _locale;

  String? transform(Object? value, [String currencyCode = 'USD', bool symbolDisplay = false, String? digits]) {
    if (value == null) return null;
    if (value is! num) throw InvalidPipeArgumentException(CurrencyPipe, value);
    return formatCompatCurrency(value, _locale ?? pipeLocale(), currencyCode, symbolDisplay, digits);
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
  const DatePipe([@Optional() @Inject(LOCALE_ID) this._locale]);

  final String? _locale;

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

  /// Whether [obj] is a value this pipe formats.
  bool supports(Object? obj) => obj is DateTime || obj is num;

  String? transform(Object? value, [String pattern = 'mediumDate']) {
    if (value == null) return null;
    final date = switch (value) {
      DateTime() => value,
      num() => DateTime.fromMillisecondsSinceEpoch(value.toInt()),
      _ => throw InvalidPipeArgumentException(DatePipe, value),
    };
    return formatCompatDate(date, _aliases[pattern] ?? pattern, _locale ?? pipeLocale());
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
    if (value is! String && value is! num) throw InvalidPipeArgumentException(ReplacePipe, value);
    final input = value.toString();
    if (pattern is! String && pattern is! RegExp) throw InvalidPipeArgumentException(ReplacePipe, pattern);
    if (replacement is! String && replacement is! Function) throw InvalidPipeArgumentException(ReplacePipe, replacement);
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
