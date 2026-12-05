// Port of angular/packages/common/test/i18n/locale_data_api_spec.ts.
import 'package:ngx_next/src/common/i18n/locale_data_api.dart';
import 'package:ngx_next/src/common/locales/en.dart';
import 'package:ngx_next/src/common/locales/en_au.dart';
import 'package:ngx_next/src/common/locales/fr.dart';
import 'package:ngx_next/src/common/locales/he.dart';
import 'package:ngx_next/src/common/locales/zh.dart';
import 'package:test/test.dart';

void main() {
  group('locale data api', () {
    setUpAll(() {
      registerLocaleData(localeEn);
      registerLocaleData(localeFr);
      registerLocaleData(localeZh);
      registerLocaleData(localeEnAU);
      registerLocaleData(localeHe);
    });

    tearDownAll(unregisterAllLocaleData);

    group('getting currency symbol', () {
      test('should return the correct symbol', () {
        expect(getCurrencySymbol('USD', 'wide'), r'$');
        expect(getCurrencySymbol('USD', 'narrow'), r'$');
        expect(getCurrencySymbol('AUD', 'wide'), r'A$');
        expect(getCurrencySymbol('AUD', 'narrow'), r'$');
        expect(getCurrencySymbol('CRC', 'wide'), 'CRC');
        expect(getCurrencySymbol('CRC', 'narrow'), '₡');
        expect(getCurrencySymbol('unexisting_ISO_code', 'wide'), 'unexisting_ISO_code');
        expect(getCurrencySymbol('unexisting_ISO_code', 'narrow'), 'unexisting_ISO_code');
        expect(getCurrencySymbol('USD', 'wide', 'en-AU'), 'USD');
        expect(getCurrencySymbol('USD', 'narrow', 'en-AU'), r'$');
        expect(getCurrencySymbol('AUD', 'wide', 'en-AU'), r'$');
        expect(getCurrencySymbol('AUD', 'narrow', 'en-AU'), r'$');
        expect(getCurrencySymbol('USD', 'wide', 'fr'), r'$US');
      });
    });

    group('getNbOfCurrencyDigits', () {
      test('should return the correct value', () {
        expect(getNumberOfCurrencyDigits('USD'), 2);
        expect(getNumberOfCurrencyDigits('GNF'), 0);
        expect(getNumberOfCurrencyDigits('BHD'), 3);
        expect(getNumberOfCurrencyDigits('unexisting_ISO_code'), 2);
      });
    });

    group('getLastDefinedValue', () {
      test('should find the last defined date format when format not defined', () {
        expect(getLocaleDateFormat('zh', FormatWidth.long), 'y年M月d日');
      });
    });

    group('getDirectionality', () {
      test('should have correct direction for rtl languages', () {
        expect(getLocaleDirection('he'), 'rtl');
      });

      test('should have correct direction for ltr languages', () {
        expect(getLocaleDirection('en'), 'ltr');
      });
    });

    group('getLocaleDayNames', () {
      test('should return english short list of days', () {
        expect(getLocaleDayNames('en-US', FormStyle.format, TranslationWidth.short),
            ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa']);
      });

      test('should return french short list of days', () {
        expect(getLocaleDayNames('fr-CA', FormStyle.format, TranslationWidth.short),
            ['di', 'lu', 'ma', 'me', 'je', 've', 'sa']);
      });

      test('should return english wide list of days', () {
        expect(getLocaleDayNames('en-US', FormStyle.format, TranslationWidth.wide),
            ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday']);
      });

      test('should return french wide list of days', () {
        expect(getLocaleDayNames('fr-CA', FormStyle.format, TranslationWidth.wide),
            ['dimanche', 'lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi']);
      });

      test('should return the full short list of days after manipulations', () {
        final days = List<String>.of(getLocaleDayNames('en-US', FormStyle.format, TranslationWidth.short));

        days.removeRange(2, days.length); // days.splice(2)
        days.add('unexisting_day');

        final newDays = getLocaleDayNames('en-US', FormStyle.format, TranslationWidth.short);

        expect(newDays.length, 7);

        expect(newDays, ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa']);
      });
    });

    group('getLocaleMonthNames', () {
      test('should return english abbreviated list of month', () {
        expect(getLocaleMonthNames('en-US', FormStyle.format, TranslationWidth.abbreviated),
            ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']);
      });

      test('should return french abbreviated list of month', () {
        expect(getLocaleMonthNames('fr-CA', FormStyle.format, TranslationWidth.abbreviated), [
          'janv.',
          'févr.',
          'mars',
          'avr.',
          'mai',
          'juin',
          'juil.',
          'août',
          'sept.',
          'oct.',
          'nov.',
          'déc.',
        ]);
      });

      test('should return english wide list of month', () {
        expect(getLocaleMonthNames('en-US', FormStyle.format, TranslationWidth.wide), [
          'January',
          'February',
          'March',
          'April',
          'May',
          'June',
          'July',
          'August',
          'September',
          'October',
          'November',
          'December',
        ]);
      });

      test('should return french wide list of month', () {
        expect(getLocaleMonthNames('fr-CA', FormStyle.format, TranslationWidth.wide), [
          'janvier',
          'février',
          'mars',
          'avril',
          'mai',
          'juin',
          'juillet',
          'août',
          'septembre',
          'octobre',
          'novembre',
          'décembre',
        ]);
      });

      test('should return the full abbreviated list of month after manipulations', () {
        final month = List<String>.of(getLocaleMonthNames('en-US', FormStyle.format, TranslationWidth.abbreviated));
        month.removeRange(2, month.length); // month.splice(2)
        month.add('unexisting_month');

        final newMonth = getLocaleMonthNames('en-US', FormStyle.format, TranslationWidth.abbreviated);

        expect(newMonth.length, 12);

        expect(newMonth, ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']);
      });
    });
  });
}
