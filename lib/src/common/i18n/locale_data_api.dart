// Port of angular/packages/common/src/i18n/locale_data_api.ts.
import '../errors.dart';
import 'currencies.dart';
import 'locale_data.dart';

export 'locale_data.dart'
    show
        CurrencyData,
        DEFAULT_CURRENCY_CODE,
        DEFAULT_LOCALE_ID,
        ExtraLocaleData,
        LOCALE_ID,
        LocaleData,
        Plural,
        PluralFn,
        USD_CURRENCY_CODE,
        findLocaleData,
        getLocaleCurrencyCode,
        getLocalePluralCase,
        registerLocaleData,
        unregisterAllLocaleData;

/// Format styles that can be used to represent numbers.
enum NumberFormatStyle { decimal, percent, currency, scientific }

/// Context-dependant translation forms for strings (`format` is used in a
/// date, `standalone` on its own).
enum FormStyle { format, standalone }

/// String widths available for translations.
enum TranslationWidth {
  /// 1 character for `en-US`. For example: 'S'
  narrow,

  /// 3 characters for `en-US`. For example: 'Sun'
  abbreviated,

  /// Full length for `en-US`. For example: "Sunday"
  wide,

  /// 2 characters for `en-US`, For example: "Su"
  short,
}

/// String widths available for date-time formats.
enum FormatWidth { short, medium, long, full }

/// Symbols that can be used to replace placeholders in number patterns
/// (Angular's `NumberSymbol`; the value is the index in the locale data).
abstract final class NumberSymbol {
  static const int decimal = 0;
  static const int group = 1;
  static const int list = 2;
  static const int percentSign = 3;
  static const int plusSign = 4;
  static const int minusSign = 5;
  static const int exponential = 6;
  static const int superscriptingExponent = 7;
  static const int perMille = 8;
  static const int infinity = 9;
  static const int nan = 10;
  static const int timeSeparator = 11;
  static const int currencyDecimal = 12;
  static const int currencyGroup = 13;
}

/// The value for each day of the week, based on the `en-US` locale.
enum WeekDay { sunday, monday, tuesday, wednesday, thursday, friday, saturday }

/// Retrieves the locale ID from the currently loaded locale.
String getLocaleId(String locale) => findLocaleData(locale).localeId;

/// Retrieves day period strings for the given locale.
List<String> getLocaleDayPeriods(String locale, FormStyle formStyle, TranslationWidth width) {
  final data = findLocaleData(locale);
  return _getLastDefinedValue(_byForm(data.dayPeriodsFormat, data.dayPeriodsStandalone, formStyle), width.index);
}

/// Retrieves days of the week for the given locale, using the Gregorian
/// calendar.
List<String> getLocaleDayNames(String locale, FormStyle formStyle, TranslationWidth width) {
  final data = findLocaleData(locale);
  return _getLastDefinedValue(_byForm(data.daysFormat, data.daysStandalone, formStyle), width.index);
}

/// Retrieves months of the year for the given locale, using the Gregorian
/// calendar.
List<String> getLocaleMonthNames(String locale, FormStyle formStyle, TranslationWidth width) {
  final data = findLocaleData(locale);
  return _getLastDefinedValue(_byForm(data.monthsFormat, data.monthsStandalone, formStyle), width.index);
}

/// `getLastDefinedValue([format, standalone], formStyle)` without allocating.
@pragma('vm:prefer-inline')
List<List<String>?> _byForm(List<List<String>?> format, List<List<String>?>? standalone, FormStyle style) =>
    style == FormStyle.standalone ? (standalone ?? format) : format;

/// Retrieves Gregorian-calendar eras for the given locale.
List<String> getLocaleEraNames(String locale, TranslationWidth width) =>
    _getLastDefinedValue(findLocaleData(locale).eras, width.index);

/// Retrieves the first day of the week for the given locale.
WeekDay getLocaleFirstDayOfWeek(String locale) => WeekDay.values[findLocaleData(locale).firstDayOfWeek];

/// Range of week days that are considered the week-end for the given locale.
(WeekDay, WeekDay) getLocaleWeekEndRange(String locale) {
  final r = findLocaleData(locale).weekendRange;
  return (WeekDay.values[r[0]], WeekDay.values[r[1]]);
}

/// Retrieves a localized date-value formatting string.
String getLocaleDateFormat(String locale, FormatWidth width) =>
    _getLastDefinedValue(findLocaleData(locale).dateFormat, width.index);

/// Retrieves a localized time-value formatting string.
String getLocaleTimeFormat(String locale, FormatWidth width) =>
    _getLastDefinedValue(findLocaleData(locale).timeFormat, width.index);

/// Retrieves a localized date-time formatting string.
String getLocaleDateTimeFormat(String locale, FormatWidth width) =>
    _getLastDefinedValue(findLocaleData(locale).dateTimeFormat, width.index);

/// Retrieves a localized number symbol that can be used to replace
/// placeholders in number formats. [symbol] is a [NumberSymbol] constant.
String getLocaleNumberSymbol(String locale, int symbol) => _numberSymbol(findLocaleData(locale), symbol);

String _numberSymbol(LocaleData data, int symbol) {
  final symbols = data.numberSymbols;
  final res = symbol < symbols.length ? symbols[symbol] : null;
  if (res == null) {
    if (symbol == NumberSymbol.currencyDecimal) {
      return symbols[NumberSymbol.decimal] ?? '';
    } else if (symbol == NumberSymbol.currencyGroup) {
      return symbols[NumberSymbol.group] ?? '';
    }
    // `undefined` in Angular.
    return '';
  }
  return res;
}

/// Retrieves a number format for a given locale.
String getLocaleNumberFormat(String locale, NumberFormatStyle type) =>
    findLocaleData(locale).numberFormats[type.index];

/// Retrieves the symbol used to represent the currency for the main country
/// corresponding to a given locale. For example, '$' for `en-US`.
String? getLocaleCurrencySymbol(String locale) {
  final s = findLocaleData(locale).currencySymbol;
  return (s == null || s.isEmpty) ? null : s;
}

/// Retrieves the name of the currency for the main country corresponding to a
/// given locale. For example, 'US Dollar' for `en-US`.
String? getLocaleCurrencyName(String locale) {
  final s = findLocaleData(locale).currencyName;
  return (s == null || s.isEmpty) ? null : s;
}

Map<String, CurrencyData> _getLocaleCurrencies(String locale) => findLocaleData(locale).currencies;

ExtraLocaleData _checkFullData(LocaleData data) {
  final extra = data.extraData;
  if (extra == null) {
    throw RuntimeError(
      RuntimeErrorCode.missingExtraLocaleDataForLocale,
      'Missing extra locale data for the locale "${data.localeId}". Use "registerLocaleData" '
      'to load new data. See the "I18n guide" on angular.io to know more.',
    );
  }
  return extra;
}

/// Retrieves locale-specific rules used to determine which day period to use
/// when more than one period is defined for a locale.
///
/// Each rule is either an exact [Time] (`(time, null)`) or a range
/// (`(from, to)`), Angular's `Time | [Time, Time]`.
List<(Time, Time?)> getLocaleExtraDayPeriodRules(String locale) {
  final extra = _checkFullData(findLocaleData(locale));
  return _parsedRules[extra] ??= List.unmodifiable([
    for (final rule in extra.dayPeriodsRules ?? const <List<String>>[])
      rule.length == 1 ? (_extractTime(rule[0]), null) : (_extractTime(rule[0]), _extractTime(rule[1])),
  ]);
}

final Expando<List<(Time, Time?)>> _parsedRules = Expando<List<(Time, Time?)>>();

/// Retrieves locale-specific day periods, which indicate roughly how a day is
/// broken up in different languages. For example, for `en-US`, periods are
/// morning, noon, afternoon, evening, and midnight.
List<String> getLocaleExtraDayPeriods(String locale, FormStyle formStyle, TranslationWidth width) {
  final extra = _checkFullData(findLocaleData(locale));
  final formats = extra.dayPeriodFormats;
  final standalone = extra.dayPeriodStandalone;
  final dayPeriods = formStyle == FormStyle.standalone ? (standalone ?? formats) : formats;
  if (dayPeriods == null) _undefined();
  return _getLastDefinedValue(dayPeriods, width.index);
}

/// Retrieves the writing direction of a specified locale.
String getLocaleDirection(String locale) => findLocaleData(locale).directionality;

/// Port of `getLastDefinedValue`: the value at [index], or the closest
/// defined value before it.
T _getLastDefinedValue<T extends Object>(List<T?> data, int index) {
  for (var i = index < data.length ? index : data.length - 1; i > -1; i--) {
    final v = data[i];
    if (v != null) return v;
  }
  _undefined();
}

Never _undefined() =>
    throw RuntimeError(RuntimeErrorCode.localeDataUndefined, 'Locale data API: locale data undefined');

/// Represents a time value with hours and minutes.
final class Time {
  const Time(this.hours, this.minutes);
  final int hours;
  final int minutes;

  @override
  bool operator ==(Object other) => other is Time && other.hours == hours && other.minutes == minutes;

  @override
  int get hashCode => Object.hash(hours, minutes);

  @override
  String toString() => '{hours: $hours, minutes: $minutes}';
}

Time _extractTime(String time) {
  final parts = time.split(':');
  return Time(int.parse(parts[0]), int.parse(parts[1]));
}

/// Retrieves the currency symbol for a given currency code.
///
/// For example, for the default `en-US` locale, the code `USD` can be
/// represented by the narrow symbol `$` or the wide symbol `US$`.
/// [format] is `'wide'` or `'narrow'`.
String getCurrencySymbol(String code, String format, [String locale = 'en']) {
  final currency = _getLocaleCurrencies(locale)[code] ?? currenciesEn[code];
  if (currency == null) return code;
  final symbolNarrow = currency.symbolNarrow;
  if (format == 'narrow' && symbolNarrow != null) return symbolNarrow;
  final symbol = currency.symbol;
  return (symbol == null || symbol.isEmpty) ? code : symbol;
}

// Most currencies have cents, that's why the default is 2
const int _defaultNbOfCurrencyDigits = 2;

/// Reports the number of decimal digits for a given currency. The value
/// depends upon the presence of cents in that particular currency.
int getNumberOfCurrencyDigits(String code) => currenciesEn[code]?.digits ?? _defaultNbOfCurrencyDigits;
