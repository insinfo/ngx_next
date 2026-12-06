// Port of angular/packages/animations/browser/src/dsl/style_normalization/web_animations_style_normalizer.ts.
import '../../../../common/util/js.dart' show jsToString, jsTrim;
import '../../../errors.dart';
import '../../error_helpers.dart';
import '../../util.dart';
import 'animation_style_normalizer.dart';

const Set<String> _dimensionalPropSet = {
  'width',
  'height',
  'minWidth',
  'minHeight',
  'maxWidth',
  'maxHeight',
  'left',
  'top',
  'bottom',
  'right',
  'fontSize',
  'outlineWidth',
  'outlineOffset',
  'paddingTop',
  'paddingLeft',
  'paddingBottom',
  'paddingRight',
  'marginTop',
  'marginLeft',
  'marginBottom',
  'marginRight',
  'borderRadius',
  'borderWidth',
  'borderTopWidth',
  'borderLeftWidth',
  'borderRightWidth',
  'borderBottomWidth',
  'textIndent',
  'perspective',
};

final RegExp _valAndSuffixRegex = RegExp(r'^[+-]?[\d\.]+([a-z]*)$');

class WebAnimationsStyleNormalizer extends AnimationStyleNormalizer {
  const WebAnimationsStyleNormalizer();

  @override
  String normalizePropertyName(String propertyName, List<RuntimeError> errors) => dashCaseToCamelCase(propertyName);

  @override
  String normalizeStyleValue(
      String userProvidedProperty, String normalizedProperty, Object value, List<RuntimeError> errors) {
    var unit = '';
    final strVal = jsTrim(value is String ? value : jsToString(value));

    if (_dimensionalPropSet.contains(normalizedProperty) && value != 0 && value != '0') {
      if (value is num) {
        unit = 'px';
      } else {
        final valAndSuffixMatch = _valAndSuffixRegex.firstMatch(value as String);
        if (valAndSuffixMatch != null && valAndSuffixMatch[1]!.isEmpty) {
          errors.add(invalidCssUnitValue(userProvidedProperty, value));
        }
      }
    }
    return strVal + unit;
  }
}
