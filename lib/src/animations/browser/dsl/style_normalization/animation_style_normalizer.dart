// Port of angular/packages/animations/browser/src/dsl/style_normalization/animation_style_normalizer.ts.
import '../../../errors.dart';

/// Normalizes style property names and values before they reach the driver.
///
/// [normalizeStyleValue] receives a `String` or `num` [value]; Angular types
/// the result as a string, but the noop normalizer returns the value as it
/// is, so the result is an `Object` (`String` or `num`).
abstract class AnimationStyleNormalizer {
  const AnimationStyleNormalizer();

  String normalizePropertyName(String propertyName, List<RuntimeError> errors);

  Object normalizeStyleValue(
      String userProvidedProperty, String normalizedProperty, Object value, List<RuntimeError> errors);
}

class NoopAnimationStyleNormalizer extends AnimationStyleNormalizer {
  const NoopAnimationStyleNormalizer();

  @override
  String normalizePropertyName(String propertyName, List<RuntimeError> errors) => propertyName;

  @override
  Object normalizeStyleValue(
          String userProvidedProperty, String normalizedProperty, Object value, List<RuntimeError> errors) =>
      value;
}
