// Locale data model and registry.
//
// Ports angular/packages/core/src/i18n/locale_data_api.ts (registerLocaleData,
// findLocaleData, getLocaleData, unregisterAllLocaleData, LocaleDataIndex),
// core/src/i18n/tokens.ts (LOCALE_ID, DEFAULT_CURRENCY_CODE),
// core/src/i18n/localization.ts (DEFAULT_LOCALE_ID, USD_CURRENCY_CODE) and
// common/src/i18n/locale_data.ts.
//
// Angular stores a locale as a positional JS array (`LocaleDataIndex`). In Dart
// the same data is a typed `const` object, so lookups are plain field reads
// (no casts) and unused locales are tree-shaken. Width/form arrays keep their
// JS shape, including `undefined` holes (`null` here), because the
// `getLastDefinedValue` fallback rules depend on them.
import '../../core/di/injector.dart';
import '../../localize/localize.dart' show $localize;
import '../errors.dart';
import '../../../locales/en.dart' show localeEn;

// ignore_for_file: constant_identifier_names

/// Plural categories (Angular's `Plural` enum; the index is the CLDR value
/// returned by the locale plural functions).
enum Plural { zero, one, two, few, many, other }

/// Currency symbols of a locale or of `CURRENCIES_EN`
/// (Angular's `CurrenciesSymbols` / `[symbol, symbolNarrow, nbOfDigits]`).
final class CurrencyData {
  const CurrencyData([this.symbol, this.symbolNarrow, this.digits]);

  /// `CurrencyIndex.Symbol`.
  final String? symbol;

  /// `CurrencyIndex.SymbolNarrow`.
  final String? symbolNarrow;

  /// `CurrencyIndex.NbOfDigits` (only in `CURRENCIES_EN`).
  final int? digits;
}

/// A locale plural function (CLDR plural rules for numbers).
typedef PluralFn = Plural Function(num value);

/// One locale (Angular's locale data array, see `LocaleDataIndex`).
final class LocaleData {
  const LocaleData({
    required this.localeId,
    required this.dayPeriodsFormat,
    this.dayPeriodsStandalone,
    required this.daysFormat,
    this.daysStandalone,
    required this.monthsFormat,
    this.monthsStandalone,
    required this.eras,
    required this.firstDayOfWeek,
    required this.weekendRange,
    required this.dateFormat,
    required this.timeFormat,
    required this.dateTimeFormat,
    required this.numberSymbols,
    required this.numberFormats,
    this.currencyCode,
    this.currencySymbol,
    this.currencyName,
    this.currencies = const {},
    this.directionality = 'ltr',
    required this.pluralCase,
  });

  /// `LocaleDataIndex.LocaleId`.
  final String localeId;

  /// `LocaleDataIndex.DayPeriodsFormat`: widths (narrow, abbreviated, wide)
  /// of `[am, pm]`.
  final List<List<String>?> dayPeriodsFormat;

  /// `LocaleDataIndex.DayPeriodsStandalone`.
  final List<List<String>?>? dayPeriodsStandalone;

  /// `LocaleDataIndex.DaysFormat`: widths (narrow, abbreviated, wide, short).
  final List<List<String>?> daysFormat;

  /// `LocaleDataIndex.DaysStandalone`.
  final List<List<String>?>? daysStandalone;

  /// `LocaleDataIndex.MonthsFormat`: widths (narrow, abbreviated, wide).
  final List<List<String>?> monthsFormat;

  /// `LocaleDataIndex.MonthsStandalone`.
  final List<List<String>?>? monthsStandalone;

  /// `LocaleDataIndex.Eras`: widths (narrow, abbreviated, wide) of `[BC, AD]`.
  final List<List<String>?> eras;

  /// `LocaleDataIndex.FirstDayOfWeek` (0 = Sunday).
  final int firstDayOfWeek;

  /// `LocaleDataIndex.WeekendRange`.
  final List<int> weekendRange;

  /// `LocaleDataIndex.DateFormat`: (short, medium, long, full).
  final List<String?> dateFormat;

  /// `LocaleDataIndex.TimeFormat`.
  final List<String?> timeFormat;

  /// `LocaleDataIndex.DateTimeFormat`.
  final List<String?> dateTimeFormat;

  /// `LocaleDataIndex.NumberSymbols`, indexed by `NumberSymbol`.
  final List<String?> numberSymbols;

  /// `LocaleDataIndex.NumberFormats`, indexed by `NumberFormatStyle`.
  final List<String> numberFormats;

  /// `LocaleDataIndex.CurrencyCode`.
  final String? currencyCode;

  /// `LocaleDataIndex.CurrencySymbol`.
  final String? currencySymbol;

  /// `LocaleDataIndex.CurrencyName`.
  final String? currencyName;

  /// `LocaleDataIndex.Currencies`.
  final Map<String, CurrencyData> currencies;

  /// `LocaleDataIndex.Directionality`: `'ltr'` or `'rtl'`.
  final String directionality;

  /// `LocaleDataIndex.PluralCase`.
  final PluralFn pluralCase;

  /// `LocaleDataIndex.ExtraData`, attached by [registerLocaleData]. Like in
  /// Angular (which writes into the shared locale array) it is attached to
  /// the data object itself, so every id registered with this data sees it.
  ExtraLocaleData? get extraData => _extraData[this];
}

final Expando<ExtraLocaleData> _extraData = Expando<ExtraLocaleData>('ExtraLocaleData');

/// Extra locale data (day period rules), Angular's `locales/extra/*` files
/// (`ExtraLocaleDataIndex`).
final class ExtraLocaleData {
  const ExtraLocaleData({this.dayPeriodFormats, this.dayPeriodStandalone, this.dayPeriodsRules});

  /// `ExtraLocaleDataIndex.ExtraDayPeriodFormats`: widths of period names.
  final List<List<String>?>? dayPeriodFormats;

  /// `ExtraLocaleDataIndex.ExtraDayPeriodStandalone`.
  final List<List<String>?>? dayPeriodStandalone;

  /// `ExtraLocaleDataIndex.ExtraDayPeriodsRules`: each rule is either an
  /// exact time (`['12:00']`) or a range (`['06:00', '12:00']`).
  final List<List<String>>? dayPeriodsRules;
}

/// The default locale id (`DEFAULT_LOCALE_ID`).
const String DEFAULT_LOCALE_ID = 'en-US';

/// The default currency code (`USD_CURRENCY_CODE`).
const String USD_CURRENCY_CODE = 'USD';

// The registry. Like Angular's `LOCALE_DATA` it is keyed by the normalized
// locale id. No global (`ng.common.locales`) fallback exists in Dart.
Map<String, LocaleData> _localeData = <String, LocaleData>{};

/// Registers locale data (Angular's `registerLocaleData`).
///
/// Supports both Angular signatures:
/// `registerLocaleData(data, [localeId], [extraData])` and the deprecated
/// `registerLocaleData(data, extraData)`.
void registerLocaleData(LocaleData data, [Object? localeId, ExtraLocaleData? extraData]) {
  String id;
  if (localeId is String) {
    id = localeId;
  } else {
    if (localeId is ExtraLocaleData) {
      extraData = localeId;
    } else if (localeId != null) {
      throw ArgumentError.value(localeId, 'localeId', 'must be a String or ExtraLocaleData');
    }
    id = data.localeId;
  }
  id = _normalizeLocale(id);
  _localeData[id] = data;
  if (extraData != null) _extraData[data] = extraData;
}

/// Finds the locale data for [locale], falling back to its parent locale
/// (`'fr-CA'` -> `'fr'`) and to the built-in English data for `en-*`
/// (Angular's `findLocaleData`).
LocaleData findLocaleData(String locale) {
  final normalizedLocale = _normalizeLocale(locale);
  var match = _localeData[normalizedLocale];
  if (match != null) return match;
  final dash = normalizedLocale.indexOf('-');
  final parentLocale = dash < 0 ? normalizedLocale : normalizedLocale.substring(0, dash);
  match = _localeData[parentLocale];
  if (match != null) return match;
  if (parentLocale == 'en') return localeEn;
  throw RuntimeError(RuntimeErrorCode.missingLocaleData, 'Missing locale data for the locale "$locale".');
}

/// Returns the registered data for an already normalized locale id, or null
/// (Angular's `getLocaleData`).
LocaleData? getLocaleData(String normalizedLocale) => _localeData[normalizedLocale];

/// Removes all registered locale data (Angular's `unregisterAllLocaleData`).
void unregisterAllLocaleData() {
  _localeData = <String, LocaleData>{};
}

/// Returns the currency code of [locale] (`getLocaleCurrencyCode`).
String? getLocaleCurrencyCode(String locale) {
  final code = findLocaleData(locale).currencyCode;
  return (code == null || code.isEmpty) ? null : code;
}

/// Returns the plural function of [locale] (`getLocalePluralCase`).
PluralFn getLocalePluralCase(String locale) => findLocaleData(locale).pluralCase;

final Map<String, String> _normalized = <String, String>{};

String _normalizeLocale(String locale) {
  final cached = _normalized[locale];
  if (cached != null) return cached;
  final n = locale.toLowerCase().replaceAll('_', '-');
  // Bounded memo: ids come from code (LOCALE_ID, pipe arguments) in practice.
  if (_normalized.length < 256) _normalized[locale] = n;
  return n;
}

/// The locale of the application (Angular's `getGlobalLocale`): [globalLocale]
/// when set, else `$localize.locale` (the locale selected with
/// `-Dngx.locale=<id>` for the translations `ngx build` inlined), else
/// [DEFAULT_LOCALE_ID].
String getGlobalLocale() => globalLocale ?? $localize.locale ?? DEFAULT_LOCALE_ID;

/// Overrides the locale returned by [getGlobalLocale] (the Dart counterpart of
/// `$localize.locale`).
String? globalLocale;

String _localeIdFactory() =>
    inject<String?>(LOCALE_ID, optional: true, skipSelf: true) ?? getGlobalLocale();

String _defaultCurrencyCodeFactory() => USD_CURRENCY_CODE;

/// Provides the locale id used by the i18n pipes (`DatePipe`, `DecimalPipe`,
/// `CurrencyPipe`, `PercentPipe`) and `NgLocaleLocalization`.
///
/// Defaults to the parent injector's value or [getGlobalLocale] (`'en-US'`).
const InjectionToken<String> LOCALE_ID = InjectionToken<String>('LocaleId', factory: _localeIdFactory);

/// Provides the default currency code of `CurrencyPipe` (default `'USD'`).
const InjectionToken<String> DEFAULT_CURRENCY_CODE =
    InjectionToken<String>('DefaultCurrencyCode', factory: _defaultCurrencyCodeFactory);
