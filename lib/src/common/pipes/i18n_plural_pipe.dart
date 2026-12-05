// Port of angular/packages/common/src/pipes/i18n_plural_pipe.ts.
import '../../core/metadata.dart';
import '../i18n/localization.dart';
import '../pipe_transform.dart';
import '../util/js.dart';

final RegExp _interpolationRegexp = RegExp('#');

/// Maps a value to a string that pluralizes the value according to locale
/// rules.
///
/// ```html
/// {{ messages.length | i18nPlural: messageMapping }}
/// ```
@Pipe('i18nPlural')
class I18nPluralPipe implements PipeTransform {
  I18nPluralPipe() : _localization = injectNgLocalization();

  /// Creates the pipe with an explicit [NgLocalization] (outside DI).
  I18nPluralPipe.withLocalization(this._localization);

  final NgLocalization _localization;

  /// [value] is the number to be formatted; [pluralMap] an object that
  /// mimics the ICU format (`{'=0': 'No messages.', 'other': '# messages.'}`);
  /// [locale] a `string` defining the locale to use (uses the current
  /// `LOCALE_ID` by default).
  String transform(num? value, Map<String, String> pluralMap, [String? locale]) {
    if (value == null) return '';

    final key = getPluralCategory(value, pluralMap.keys, _localization, locale);

    return pluralMap[key]!.replaceAll(_interpolationRegexp, jsNumberToString(value));
  }
}
