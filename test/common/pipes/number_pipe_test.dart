// Port of angular/packages/common/test/pipes/number_pipe_spec.ts.
import 'package:ngx_next/src/common/i18n/locale_data.dart' show registerLocaleData, unregisterAllLocaleData;
import 'package:ngx_next/src/common/locales/ar.dart';
import 'package:ngx_next/src/common/locales/da.dart';
import 'package:ngx_next/src/common/locales/de_at.dart';
import 'package:ngx_next/src/common/locales/en.dart';
import 'package:ngx_next/src/common/locales/es_us.dart';
import 'package:ngx_next/src/common/locales/fr.dart';
import 'package:ngx_next/src/common/pipes/number_pipe.dart';
import 'package:ngx_next/src/common/util/console.dart' as console;
import 'package:test/test.dart';

/// `toThrowError(message)`: the thrown error's message equals [message].
Matcher _throwsErrorWithMessage(String message) =>
    throwsA(predicate<Object>((e) => e.toString() == message, 'error with message "$message"'));

void main() {
  group('Number pipes', () {
    setUpAll(() {
      registerLocaleData(localeEn);
      registerLocaleData(localeEsUS);
      registerLocaleData(localeFr);
      registerLocaleData(localeAr);
      registerLocaleData(localeDeAT);
      registerLocaleData(localeDa);
    });

    tearDownAll(unregisterAllLocaleData);

    group('DecimalPipe', () {
      group('transform', () {
        late DecimalPipe pipe;
        setUp(() {
          pipe = DecimalPipe.withLocale('en-US');
        });

        test('should return correct value for numbers', () {
          expect(pipe.transform(12345), '12,345');
          expect(pipe.transform(1.123456, '3.4-5'), '001.12346');
        });

        test('should support strings', () {
          expect(pipe.transform('12345'), '12,345');
          expect(pipe.transform('123', '.2'), '123.00');
          expect(pipe.transform('1', '3.'), '001');
          expect(pipe.transform('1.1', '3.4-5'), '001.1000');
          expect(pipe.transform('1.123456', '3.4-5'), '001.12346');
          expect(pipe.transform('1.1234'), '1.123');
        });

        test('should return null for NaN', () {
          expect(pipe.transform(double.nan), isNull);
        });

        test('should return null for null', () {
          expect(pipe.transform(null), isNull);
        });

        test('should return null for undefined', () {
          // JS `undefined` maps to Dart null.
          expect(pipe.transform(null), isNull);
        });

        test('should not support other objects', () {
          expect(
            () => pipe.transform(<String, Object?>{}),
            _throwsErrorWithMessage(
                "NG02100: InvalidPipeArgument: 'NG02309: [object Object] is not a number' for pipe 'DecimalPipe'"),
          );
          expect(
            () => pipe.transform('123abc'),
            _throwsErrorWithMessage(
                "NG02100: InvalidPipeArgument: 'NG02309: 123abc is not a number' for pipe 'DecimalPipe'"),
          );
        });
      });

      group('transform with custom locales', () {
        test('should return the correct format for es-US', () {
          final pipe = DecimalPipe.withLocale('es-US');
          expect(pipe.transform('9999999.99', '1.2-2'), '9,999,999.99');
        });
      });

      // Pipe-level equivalent of the TestBed check (`{{ 12345 | number }}`).
      test('should be available as a standalone pipe (pipe-level)', () {
        expect(DecimalPipe.withLocale('en-US').transform(12345), '12,345');
      });
    });

    group('PercentPipe', () {
      late PercentPipe pipe;

      setUp(() {
        pipe = PercentPipe.withLocale('en-US');
      });

      group('transform', () {
        test('should return correct value for numbers', () {
          expect(pipe.transform(1.23), '123%');
          expect(pipe.transform(1.234), '123%');
          expect(pipe.transform(1.236), '124%');
          expect(pipe.transform(12.3456, '0.0-10'), '1,234.56%');
        });

        test('should return null for NaN', () {
          expect(pipe.transform(double.nan), isNull);
        });

        test('should return null for null', () {
          expect(pipe.transform(null), isNull);
        });

        test('should return null for undefined', () {
          // JS `undefined` maps to Dart null.
          expect(pipe.transform(null), isNull);
        });

        test('should not support other objects', () {
          expect(
            () => pipe.transform(<String, Object?>{}),
            _throwsErrorWithMessage(
                "NG02100: InvalidPipeArgument: 'NG02309: [object Object] is not a number' for pipe 'PercentPipe'"),
          );
        });
      });

      // Pipe-level equivalent of the TestBed check (`{{ 15 | percent }}`).
      test('should be available as a standalone pipe (pipe-level)', () {
        expect(pipe.transform(15), '1,500%');
      });
    });

    group('CurrencyPipe', () {
      late CurrencyPipe pipe;

      setUp(() {
        pipe = CurrencyPipe.withLocale('en-US', 'USD');
      });

      group('transform', () {
        test('should return correct value for numbers', () {
          expect(pipe.transform(123), r'$123.00');
          expect(pipe.transform(12, 'EUR', 'code', '.1'), 'EUR12.0');
          expect(pipe.transform(5.1234, 'USD', 'code', '.0-3'), 'USD5.123');
          expect(pipe.transform(5.1234, 'USD', 'code'), 'USD5.12');
          expect(pipe.transform(5.1234, 'USD', ''), '5.12');
          expect(pipe.transform(5.1234, 'USD', 'symbol'), r'$5.12');
          expect(pipe.transform(5.1234, 'CAD', 'symbol'), r'CA$5.12');
          expect(pipe.transform(5.1234, 'CAD', 'symbol-narrow'), r'$5.12');
          expect(pipe.transform(5.1234, 'CAD', 'symbol-narrow', '5.2-2'), r'$00,005.12');
          expect(pipe.transform(5.1234, 'CAD', 'symbol-narrow', '5.2-2', 'fr'), '00\u202f005,12\u00a0\$');
          expect(pipe.transform(5, 'USD', 'symbol', '', 'fr'), '5,00\u00a0\$US');
          expect(pipe.transform(123456789, 'EUR', 'symbol', '', 'de-at'), '\u20ac\u00a0123.456.789,00');
          expect(pipe.transform(5.1234, 'EUR', '', '', 'de-at'), '5,12');
          expect(pipe.transform(5.1234, 'DKK', '', '', 'da'), '5,12');

          // CLP doesn't have a subdivision, so it should not display decimals unless explicitly
          // told so
          expect(pipe.transform(5.1234, 'CLP', ''), '5');
          expect(pipe.transform(5.1234, 'CLP', '', '2.0-3'), '05.123');
        });

        test('should use the injected default currency code if none is provided', () {
          final clpPipe = CurrencyPipe.withLocale('en-US', 'CLP');
          expect(clpPipe.transform(1234), 'CLP1,234');
        });

        test('should support any currency code name', () {
          // currency code is unknown, default formatting options will be used
          expect(pipe.transform(5.1234, 'unexisting_ISO_code', 'symbol'), 'unexisting_ISO_code5.12');
          // currency code is USD, the pipe will format based on USD but will display "Custom name"
          expect(pipe.transform(5.1234, 'USD', 'Custom name'), 'Custom name5.12');

          // currency code is unknown, default formatting options will be used and will display
          // "Custom name"
          expect(pipe.transform(5.1234, 'unexisting_ISO_code', 'Custom name'), 'Custom name5.12');
        });

        test('should return null for NaN', () {
          expect(pipe.transform(double.nan), isNull);
        });

        test('should return null for null', () {
          expect(pipe.transform(null), isNull);
        });

        test('should return null for undefined', () {
          // JS `undefined` maps to Dart null.
          expect(pipe.transform(null), isNull);
        });

        test('should not support other objects', () {
          expect(
            () => pipe.transform(<String, Object?>{}),
            _throwsErrorWithMessage(
                "NG02100: InvalidPipeArgument: 'NG02309: [object Object] is not a number' for pipe 'CurrencyPipe'"),
          );
        });

        test('should warn if you are using the v4 signature', () {
          // `spyOn(console, 'warn')`.
          final warnings = <String>[];
          final previousSink = console.consoleSink;
          console.consoleSink = (level, message) {
            if (level == 'warn') warnings.add(message);
          };
          addTearDown(() => console.consoleSink = previousSink);

          pipe.transform(123, 'USD', true);
          expect(
            warnings,
            contains('Warning: the currency pipe has been changed in Angular v5. The symbolDisplay option '
                '(third parameter) is now a string instead of a boolean. The accepted values are "code", '
                '"symbol" or "symbol-narrow".'),
          );
        });
      });

      // Pipe-level equivalent of the TestBed check (`{{ 15 | currency }}`).
      test('should be available as a standalone pipe (pipe-level)', () {
        expect(pipe.transform(15), r'$15.00');
      });
    });
  });
}
