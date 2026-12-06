// Port of angular/packages/animations/browser/test/dsl/style_normalizer/web_animations_style_normalizer_spec.ts.
import 'package:ngx_next/src/animations/browser/dsl/style_normalization/web_animations_style_normalizer.dart';
import 'package:ngx_next/src/animations/errors.dart';
import 'package:test/test.dart';

import '../../shared.dart';

void main() {
  group('WebAnimationsStyleNormalizer', () {
    const normalizer = WebAnimationsStyleNormalizer();

    group('normalizePropertyName', () {
      test('should normalize CSS property values to camel-case', () {
        expect(normalizer.normalizePropertyName('width', []), 'width');
        expect(normalizer.normalizePropertyName('border-width', []), 'borderWidth');
        expect(normalizer.normalizePropertyName('borderHeight', []), 'borderHeight');
        expect(normalizer.normalizePropertyName('-webkit-animation', []), 'WebkitAnimation');
      });
    });

    group('normalizeStyleValue', () {
      String normalize(String prop, Object val) {
        final errors = <RuntimeError>[];
        final result = normalizer.normalizeStyleValue(prop, prop, val, errors);
        if (errors.isNotEmpty) {
          throw Exception(errors.join('\n'));
        }
        return result;
      }

      test('should normalize number-based dimensional properties to use a `px` suffix if missing', () {
        expect(normalize('width', 10), '10px');
        expect(normalize('height', 20), '20px');
      });

      test('should report an error when a string-based dimensional value does not contain a suffix at all', () {
        expect(() {
          normalize('width', '50');
        }, throwsErrorMatching(RegExp('Please provide a CSS unit value for width:50')));
      });

      test('should not normalize non-dimensional properties with `px` values, but only convert them to string', () {
        expect(normalize('opacity', 0), '0');
        expect(normalize('opacity', '1'), '1');
        expect(normalize('color', 'red'), 'red');
        expect(normalize('fontWeight', '100'), '100');
      });

      test(
          'should not normalize dimensional-based values that already contain a dimensional suffix or a non '
          'dimensional value', () {
        expect(normalize('width', '50em'), '50em');
        expect(normalize('height', '500pt'), '500pt');
        expect(normalize('borderWidth', 'inherit'), 'inherit');
        expect(normalize('paddingTop', 'calc(500px + 200px)'), 'calc(500px + 200px)');
      });

      test('should allow `perspective` to be a numerical property', () {
        expect(normalize('perspective', 10), '10px');
        expect(normalize('perspective', '100pt'), '100pt');
        expect(normalize('perspective', 'none'), 'none');
      });
    });
  });
}
