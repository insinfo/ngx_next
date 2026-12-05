// Port of angular/packages/common/test/pipes/i18n_plural_pipe_spec.ts.
import 'package:ngx_next/src/common/i18n/localization.dart';
import 'package:ngx_next/src/common/pipes/i18n_plural_pipe.dart';
import 'package:test/test.dart';

class _TestLocalization extends NgLocalization {
  @override
  String getPluralCategory(num value, [String? locale]) => value > 1 && value < 6 ? 'many' : 'other';
}

void main() {
  group('I18nPluralPipe', () {
    late NgLocalization localization;
    late I18nPluralPipe pipe;

    const mapping = <String, String>{
      '=0': 'No messages.',
      '=1': 'One message.',
      'many': 'Many messages.',
      'other': 'There are # messages, that is #.',
    };

    setUp(() {
      localization = _TestLocalization();
      pipe = I18nPluralPipe.withLocalization(localization);
    });

    group('transform', () {
      test('should return 0 text if value is 0', () {
        final val = pipe.transform(0, mapping);
        expect(val, 'No messages.');
      });

      test('should return 1 text if value is 1', () {
        final val = pipe.transform(1, mapping);
        expect(val, 'One message.');
      });

      test('should return category messages', () {
        final val = pipe.transform(4, mapping);
        expect(val, 'Many messages.');
      });

      test('should interpolate the value into the text where indicated', () {
        final val = pipe.transform(6, mapping);
        expect(val, 'There are 6 messages, that is 6.');
      });

      test('should use "" if value is undefined', () {
        // JS `undefined` maps to Dart null.
        final val = pipe.transform(null, mapping);
        expect(val, '');
      });

      test('should use "" if value is null', () {
        final val = pipe.transform(null, mapping);
        expect(val, '');
      });

      test('should not support bad arguments', () {},
          skip: 'A non-map `pluralMap` (\'hey\') is rejected statically by Dart types '
              '(`Map<String, String> pluralMap`).');
    });

    // Pipe-level equivalent of the TestBed check (`{{ 1 | i18nPlural:mapping }}`),
    // using the default locale-based NgLocalization (en-US).
    test('should be available as a standalone pipe (pipe-level)', () {
      final defaultPipe = I18nPluralPipe.withLocalization(const NgLocaleLocalization('en-US'));
      expect(defaultPipe.transform(1, mapping), 'One message.');
    });
  });
}
