// Port of angular/packages/common/src/i18n/localization.ts.
import '../../core/di/injector.dart';
import '../errors.dart';
import '../util/js.dart';
import '../util/root_injectables.dart';
import 'locale_data.dart';

/// Returns plural categories for the [NgPlural] directive and the
/// `i18nPlural` pipe (Angular's `NgLocalization`).
///
/// Provided in root by default with [NgLocaleLocalization] (using
/// `LOCALE_ID`); override it with `ClassProvider`/`FactoryProvider`.
abstract class NgLocalization {
  const NgLocalization();

  String getPluralCategory(num value, [String? locale]);

  /// Root injectable definition (Angular's `@Service({factory})`).
  static const InjectableDef<NgLocalization> provider =
      InjectableDef<NgLocalization>(token: NgLocalization, factory: _ngLocalizationFactory);
}

NgLocalization _ngLocalizationFactory() => NgLocaleLocalization(inject<String>(LOCALE_ID));

/// Injects the [NgLocalization] of the current injection context.
NgLocalization injectNgLocalization() => injectProvidedInRoot(NgLocalization.provider);

/// Returns the plural category for a given value.
/// - "=value" when the case exists,
/// - the plural category otherwise
String getPluralCategory(num value, Iterable<String> cases, NgLocalization ngLocalization, [String? locale]) {
  var key = '=${jsNumberToString(value)}';

  if (cases.contains(key)) return key;

  key = ngLocalization.getPluralCategory(value, locale);

  if (cases.contains(key)) return key;

  if (cases.contains('other')) return 'other';

  throw RuntimeError(
      RuntimeErrorCode.noPluralMessageFound, 'No plural message found for value "${jsNumberToString(value)}"');
}

/// Returns the plural case based on the locale (Angular's
/// `NgLocaleLocalization`).
class NgLocaleLocalization extends NgLocalization {
  const NgLocaleLocalization(this.locale);

  final String locale;

  @override
  String getPluralCategory(num value, [String? locale]) {
    final plural = getLocalePluralCase(locale == null || locale.isEmpty ? this.locale : locale)(value);
    return switch (plural) {
      Plural.zero => 'zero',
      Plural.one => 'one',
      Plural.two => 'two',
      Plural.few => 'few',
      Plural.many => 'many',
      Plural.other => 'other',
    };
  }
}
