// Port of angular/packages/common/src/pipes/number_pipe.ts.
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/view/view.dart' show ngDevModeEnabled;
import '../errors.dart';
import '../i18n/format_number.dart';
import '../i18n/locale_data_api.dart';
import '../pipe_transform.dart';
import '../util/console.dart';
import '../util/js.dart';
import 'invalid_pipe_argument_error.dart';

/// Formats a value according to digit options and locale rules. Locale
/// determines group sizing and separator, decimal point character, and other
/// locale-specific configurations.
///
/// `digitsInfo` is a string which has a following format:
/// `{minIntegerDigits}.{minFractionDigits}-{maxFractionDigits}` (defaults
/// `1`, `0` and `3`).
@Pipe('number')
class DecimalPipe implements PipeTransform {
  DecimalPipe() : _locale = inject<String>(LOCALE_ID);

  /// Creates the pipe with an explicit locale (outside DI).
  DecimalPipe.withLocale(this._locale);

  final String _locale;

  /// [value] is the value to be formatted (a number or a numeric string);
  /// [digitsInfo] sets digit and decimal representation; [locale] specifies
  /// what locale format rules to use (default `LOCALE_ID`).
  String? transform(Object? value, [String? digitsInfo, String? locale]) {
    if (!_isValue(value)) return null;

    locale = (locale == null || locale.isEmpty) ? _locale : locale;

    try {
      final num = _strToNumber(value!);
      return formatNumber(num, locale, digitsInfo);
    } catch (error) {
      throw invalidPipeArgumentError(DecimalPipe, error.toString());
    }
  }
}

/// Transforms a number to a percentage string, formatted according to
/// locale rules that determine group sizing and separator, decimal-point
/// character, and other locale-specific configurations.
@Pipe('percent')
class PercentPipe implements PipeTransform {
  PercentPipe() : _locale = inject<String>(LOCALE_ID);

  /// Creates the pipe with an explicit locale (outside DI).
  PercentPipe.withLocale(this._locale);

  final String _locale;

  /// [value] is the number to be formatted as a percentage; [digitsInfo]
  /// defaults to `1.0-0`; [locale] defaults to `LOCALE_ID`.
  String? transform(Object? value, [String? digitsInfo, String? locale]) {
    if (!_isValue(value)) return null;
    locale = (locale == null || locale.isEmpty) ? _locale : locale;
    try {
      final num = _strToNumber(value!);
      return formatPercent(num, locale, digitsInfo);
    } catch (error) {
      throw invalidPipeArgumentError(PercentPipe, error.toString());
    }
  }
}

/// Transforms a number to a currency string, formatted according to locale
/// rules that determine group sizing and separator, decimal-point character,
/// and other locale-specific configurations.
@Pipe('currency')
class CurrencyPipe implements PipeTransform {
  CurrencyPipe()
      : _locale = inject<String>(LOCALE_ID),
        _defaultCurrencyCode = inject<String>(DEFAULT_CURRENCY_CODE);

  /// Creates the pipe with explicit dependencies (outside DI).
  CurrencyPipe.withLocale(this._locale, [this._defaultCurrencyCode = 'USD']);

  final String _locale;
  final String _defaultCurrencyCode;

  /// [value] is the number to be formatted as currency.
  ///
  /// [currencyCode] is the ISO 4217 currency code, such as `USD` for the US
  /// dollar and `EUR` for the euro. The default currency code can be
  /// configured using the `DEFAULT_CURRENCY_CODE` injection token.
  ///
  /// [display] is the format for the currency indicator: `'code'`,
  /// `'symbol'` (default), `'symbol-narrow'`, any other string (used as the
  /// indicator), or a `bool` (deprecated: `true` means `'symbol'`, `false`
  /// means `'code'`).
  ///
  /// [digitsInfo] defaults to the currency's number of digits; [locale]
  /// defaults to `LOCALE_ID`.
  String? transform(Object? value,
      [String? currencyCode, Object? display = 'symbol', String? digitsInfo, String? locale]) {
    // JS default parameters also apply to explicit `undefined`.
    currencyCode ??= _defaultCurrencyCode;
    display ??= 'symbol';
    if (!_isValue(value)) return null;

    locale = (locale == null || locale.isEmpty) ? _locale : locale;

    if (display is bool) {
      if (ngDevModeEnabled) {
        consoleWarn('Warning: the currency pipe has been changed in Angular v5. The symbolDisplay option '
            '(third parameter) is now a string instead of a boolean. The accepted values are "code", '
            '"symbol" or "symbol-narrow".');
      }
      display = display ? 'symbol' : 'code';
    }

    var currency = currencyCode.isEmpty ? _defaultCurrencyCode : currencyCode;
    if (display != 'code') {
      if (display == 'symbol' || display == 'symbol-narrow') {
        currency = getCurrencySymbol(currency, display == 'symbol' ? 'wide' : 'narrow', locale);
      } else {
        currency = jsToString(display);
      }
    }

    try {
      final num = _strToNumber(value!);
      return formatCurrency(num, locale, currency, currencyCode, digitsInfo);
    } catch (error) {
      throw invalidPipeArgumentError(CurrencyPipe, error.toString());
    }
  }
}

bool _isValue(Object? value) => !(value == null || value == '' || (value is double && value.isNaN));

/// Transforms a string into a number (if needed).
num _strToNumber(Object value) {
  // Convert strings to numbers
  if (value is String && !(jsStringToNumber(value) - jsParseFloat(value)).isNaN) {
    return jsStringToNumber(value);
  }
  if (value is! num) {
    throw RuntimeError(RuntimeErrorCode.valueNotANumber, '${jsToString(value)} is not a number');
  }
  return value;
}
