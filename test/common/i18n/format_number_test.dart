// Port of angular/packages/common/test/i18n/format_number_spec.ts.
import 'package:ngx_next/src/common/i18n/format_number.dart';
import 'package:ngx_next/src/common/i18n/locale_data_api.dart';
import 'package:ngx_next/src/common/locales/ar.dart';
import 'package:ngx_next/src/common/locales/en.dart';
import 'package:ngx_next/src/common/locales/es_us.dart';
import 'package:ngx_next/src/common/locales/fr.dart';
import 'package:test/test.dart';

/// Jasmine's `toThrowError(regexp)`.
Matcher _throwsErrorMatching(Pattern pattern) => throwsA(predicate<Object?>(
    (e) => pattern.allMatches(e.toString()).isNotEmpty, 'an error whose message matches "$pattern"'));

void main() {
  group('Format number', () {
    setUpAll(() {
      registerLocaleData(localeEn);
      registerLocaleData(localeEsUS);
      registerLocaleData(localeFr);
      registerLocaleData(localeAr);
    });

    tearDownAll(unregisterAllLocaleData);

    group('Number', () {
      group('transform', () {
        test('should return correct value for numbers', () {
          expect(formatNumber(12345, DEFAULT_LOCALE_ID), '12,345');
          expect(formatNumber(123, DEFAULT_LOCALE_ID, '.2'), '123.00');
          expect(formatNumber(1, DEFAULT_LOCALE_ID, '3.'), '001');
          expect(formatNumber(1.1, DEFAULT_LOCALE_ID, '3.4-5'), '001.1000');
          expect(formatNumber(1.123456, DEFAULT_LOCALE_ID, '3.4-5'), '001.12346');
          expect(formatNumber(1.1234, DEFAULT_LOCALE_ID), '1.123');
          expect(formatNumber(1.123456, DEFAULT_LOCALE_ID, '.2'), '1.123');
          expect(formatNumber(1.123456, DEFAULT_LOCALE_ID, '.4'), '1.1235');

          expect(formatNumber(1e100, DEFAULT_LOCALE_ID), '1E+100');
        });

        test('should normalize the exponent when rounding carries into a new digit', () {
          expect(formatNumber(9.99999e22, DEFAULT_LOCALE_ID), '1E+23');
          expect(formatNumber(-9.99999e22, DEFAULT_LOCALE_ID), '-1E+23');
          expect(formatNumber(9.99999e22, DEFAULT_LOCALE_ID, '1.2-2'), '1.00E+23');
          expect(formatNumber(9.9999e99, DEFAULT_LOCALE_ID, '1.0-2'), '1E+100');
          expect(formatNumber(9.99999e22, DEFAULT_LOCALE_ID, '1.0-10'), '9.99999E+22');
          expect(formatPercent(9.99999e22, DEFAULT_LOCALE_ID), '1E+25%');
          expect(formatCurrency(9.99999e22, DEFAULT_LOCALE_ID, r'$'), r'$1.00E+23');
        });

        test('should format NaN and Infinity with locale symbols', () {
          expect(formatNumber(double.nan, DEFAULT_LOCALE_ID), 'NaN');
          expect(formatNumber(double.infinity, DEFAULT_LOCALE_ID), '∞');
          expect(formatNumber(double.negativeInfinity, DEFAULT_LOCALE_ID), '-∞');
          expect(formatPercent(double.nan, DEFAULT_LOCALE_ID), 'NaN%');
          expect(formatPercent(double.infinity, DEFAULT_LOCALE_ID), '∞%');
          expect(formatCurrency(double.nan, DEFAULT_LOCALE_ID, r'$'), r'$NaN');
          expect(formatCurrency(double.infinity, DEFAULT_LOCALE_ID, r'$'), '\$∞');
        });

        test('should throw if minFractionDigits is explicitly higher than maxFractionDigits', () {
          expect(() => formatNumber(1.1, DEFAULT_LOCALE_ID, '3.4-2'),
              _throwsErrorMatching(RegExp('is higher than the maximum')));
        });

        test('should throw if minInt, minFraction, or maxFraction exceeds 100 to prevent DoS', () {
          final expectedError = RegExp('Exceeded maximum limits of 100 digits');
          expect(() => formatNumber(1.1, DEFAULT_LOCALE_ID, '101.4-5'), _throwsErrorMatching(expectedError));
          expect(() => formatNumber(1.1, DEFAULT_LOCALE_ID, '3.101-105'), _throwsErrorMatching(expectedError));
          expect(() => formatNumber(1.1, DEFAULT_LOCALE_ID, '3.4-101'), _throwsErrorMatching(expectedError));
          expect(() => formatNumber(1.1, DEFAULT_LOCALE_ID, '1.2000000000-20000000'),
              _throwsErrorMatching(expectedError));
        });
      });

      group('transform with custom locales', () {
        test('should return the correct format for es-US', () {
          expect(formatNumber(9999999.99, 'es-US', '1.2-2'), '9,999,999.99');
        });

        test('should support non-normalized locales', () {
          expect(formatNumber(12345, 'en-US'), '12,345');
          expect(formatNumber(12345, 'en_US'), '12,345');
          expect(formatNumber(12345, 'en_us'), '12,345');
        });
      });
    });

    group('Percent', () {
      group('transform', () {
        test('should return correct value for numbers', () {
          expect(formatPercent(1.23, DEFAULT_LOCALE_ID), '123%');
          expect(formatPercent(1.2, DEFAULT_LOCALE_ID, '.2'), '120.00%');
          expect(formatPercent(1.2, DEFAULT_LOCALE_ID, '4.2'), '0,120.00%');
          expect(formatPercent(0, DEFAULT_LOCALE_ID), '0%');
          expect(formatPercent(-0.0, DEFAULT_LOCALE_ID), '0%');
          expect(formatPercent(1.2, 'fr', '4.2'), '0 120,00 %');
          expect(formatPercent(1.2, 'ar', '4.2'), '0,120.00‎%‎');
          // see issue #20136
          expect(formatPercent(0.12345674, DEFAULT_LOCALE_ID, '0.0-10'), '12.345674%');
          expect(formatPercent(0, DEFAULT_LOCALE_ID, '0.0-10'), '0%');
          expect(formatPercent(0.0, DEFAULT_LOCALE_ID, '0.0-10'), '0%');
          expect(formatPercent(1, DEFAULT_LOCALE_ID, '0.0-10'), '100%');
          expect(formatPercent(0.1, DEFAULT_LOCALE_ID, '0.0-10'), '10%');
          expect(formatPercent(0.12, DEFAULT_LOCALE_ID, '0.0-10'), '12%');
          expect(formatPercent(0.123, DEFAULT_LOCALE_ID, '0.0-10'), '12.3%');
          expect(formatPercent(12.3456, DEFAULT_LOCALE_ID, '0.0-10'), '1,234.56%');
          expect(formatPercent(12.3456, DEFAULT_LOCALE_ID, '0.0-10'), '1,234.56%');
          expect(formatPercent(12.345699999, DEFAULT_LOCALE_ID, '0.0-6'), '1,234.57%');
          expect(formatPercent(12.345699999, DEFAULT_LOCALE_ID, '0.4-6'), '1,234.5700%');
          expect(formatPercent(100, DEFAULT_LOCALE_ID, '0.4-6'), '10,000.0000%');
          expect(formatPercent(100, DEFAULT_LOCALE_ID, '0.0-10'), '10,000%');
          expect(formatPercent(1.5e2, DEFAULT_LOCALE_ID), '15,000%');
          expect(formatPercent(1e100, DEFAULT_LOCALE_ID), '1E+102%');
        });

        test('should support non-normalized locales', () {
          expect(formatPercent(1.23, 'en-US'), '123%');
          expect(formatPercent(1.23, 'en_US'), '123%');
          expect(formatPercent(1.23, 'en_us'), '123%');
        });
      });
    });

    group('Currency', () {
      const defaultCurrencyCode = 'USD';
      group('transform', () {
        test('should return correct value for numbers', () {
          expect(formatCurrency(123, DEFAULT_LOCALE_ID, r'$'), r'$123.00');
          expect(formatCurrency(12, DEFAULT_LOCALE_ID, 'EUR', 'EUR', '.1'), 'EUR12.0');
          expect(formatCurrency(5.1234, DEFAULT_LOCALE_ID, defaultCurrencyCode, defaultCurrencyCode, '.0-3'),
              'USD5.123');
          expect(formatCurrency(5.1234, DEFAULT_LOCALE_ID, defaultCurrencyCode), 'USD5.12');
          expect(formatCurrency(5.1234, DEFAULT_LOCALE_ID, r'$'), r'$5.12');
          expect(formatCurrency(5.1234, DEFAULT_LOCALE_ID, r'CA$'), r'CA$5.12');
          expect(formatCurrency(5.1234, DEFAULT_LOCALE_ID, r'$'), r'$5.12');
          expect(formatCurrency(5.1234, DEFAULT_LOCALE_ID, r'$', defaultCurrencyCode, '5.2-2'), r'$00,005.12');
          expect(formatCurrency(5.1234, 'fr', r'$', defaultCurrencyCode, '5.2-2'), '00 005,12 \$');
          expect(formatCurrency(5, 'fr', r'$US', defaultCurrencyCode), '5,00 \$US');
        });

        test('should support any currency code name', () {
          // currency code is unknown, default formatting options will be used
          expect(formatCurrency(5.1234, DEFAULT_LOCALE_ID, 'unexisting_ISO_code'), 'unexisting_ISO_code5.12');
          // currency code is USD, the pipe will format based on USD but will display "Custom name"
          expect(formatCurrency(5.1234, DEFAULT_LOCALE_ID, 'Custom name'), 'Custom name5.12');
        });

        test('should round to the default number of digits if no digitsInfo', () {
          // GNF has a default number of digits of 0
          expect(formatCurrency(5.1234, DEFAULT_LOCALE_ID, 'GNF', 'GNF'), 'GNF5');
          expect(formatCurrency(5.1234, DEFAULT_LOCALE_ID, 'GNF', 'GNF', '.2'), 'GNF5.12');
          expect(formatCurrency(5.1234, DEFAULT_LOCALE_ID, 'Custom name', 'GNF'), 'Custom name5');
          // BHD has a default number of digits of 3
          expect(formatCurrency(5.1234, DEFAULT_LOCALE_ID, 'BHD', 'BHD'), 'BHD5.123');
          expect(formatCurrency(5.1234, DEFAULT_LOCALE_ID, 'BHD', 'BHD', '.1-2'), 'BHD5.12');
        });

        test('should support non-normalized locales', () {
          expect(formatCurrency(12345, 'en-US', 'USD'), 'USD12,345.00');
          expect(formatCurrency(12345, 'en_US', 'USD'), 'USD12,345.00');
          expect(formatCurrency(12345, 'en_us', 'USD'), 'USD12,345.00');
        });
      });
    });
  });
}
