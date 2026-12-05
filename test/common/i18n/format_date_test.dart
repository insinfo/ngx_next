// Port of angular/packages/common/test/i18n/format_date_spec.ts.
//
// JS `new Date(y, m, d, ...)` (0-based month, local time) maps to Dart
// `DateTime(y, m + 1, d, ...)` (1-based month, local time).
import 'package:ngx_next/src/common/i18n/format_date.dart';
import 'package:ngx_next/src/common/i18n/locale_data_api.dart';
import 'package:ngx_next/src/common/locales/ar.dart';
import 'package:ngx_next/src/common/locales/de.dart';
import 'package:ngx_next/src/common/locales/en.dart';
import 'package:ngx_next/src/common/locales/fi.dart';
import 'package:ngx_next/src/common/locales/hu.dart';
import 'package:ngx_next/src/common/locales/sr.dart';
import 'package:ngx_next/src/common/locales/th.dart';
import 'package:ngx_next/src/common/util/console.dart';
import 'package:test/test.dart';

/// Jasmine's `toThrowError(regexp)`.
Matcher _throwsErrorMatching(Pattern pattern) => throwsA(predicate<Object?>(
    (e) => pattern.allMatches(e.toString()).isNotEmpty, 'an error whose message matches "$pattern"'));

void main() {
  group('Format date', () {
    group('toDate', () {
      test('should support date', () {
        expect(isDate(toDate(DateTime.now())), isTrue);
      });

      test('should support int', () {
        expect(isDate(toDate(123456789)), isTrue);
      });

      test('should support numeric strings', () {
        expect(isDate(toDate('123456789')), isTrue);
      });

      test('should support decimal strings', () {
        expect(isDate(toDate('123456789.11')), isTrue);
      });

      test('should support ISO string', () {
        expect(isDate(toDate('2015-06-15T21:43:11Z')), isTrue);
      });

      test('should support strings with a 5-digit date', () {
        expect(isDate(toDate('22015-06-15')), isTrue);
      });

      test('should throw for empty string', () {
        expect(() => toDate(''), throwsA(anything));
      });

      test('should throw for alpha numeric strings', () {
        expect(() => toDate('123456789 hello'), throwsA(anything));
      });

      test('should throw for NaN', () {
        expect(() => toDate(double.nan), throwsA(anything));
      });

      test('should support ISO string without time', () {
        expect(isDate(toDate('2015-01-01')), isTrue);
      });

      test('should throw for objects', () {
        expect(() => toDate(<String, Object?>{}), throwsA(anything));
      });
    });

    group('formatDate', () {
      const isoStringWithoutTime = '2015-01-01';
      const isoStringWithoutTimeOrDate = '2015-01';
      const isoStringWithoutTimeOrDateOrMonth = '2015';
      const defaultFormat = 'mediumDate';
      final date = DateTime(2015, 6, 15, 9, 3, 1, 550);

      // Check the transformation of a date into a pattern
      void expectDateFormatAs(Object date, String pattern, String output) {
        expect(formatDate(date, pattern, DEFAULT_LOCALE_ID), output, reason: 'pattern: "$pattern"');
      }

      setUpAll(() {
        registerLocaleData(localeEn, localeEnExtra);
        registerLocaleData(localeDe);
        registerLocaleData(localeHu);
        registerLocaleData(localeSr);
        registerLocaleData(localeTh);
        registerLocaleData(localeAr);
        registerLocaleData(localeFi);
      });

      tearDownAll(unregisterAllLocaleData);

      test('should format each component correctly', () {
        const dateFixtures = <String, String>{
          'G': 'AD',
          'GG': 'AD',
          'GGG': 'AD',
          'GGGG': 'Anno Domini',
          'GGGGG': 'A',
          'y': '2015',
          'yy': '15',
          'yyy': '2015',
          'yyyy': '2015',
          'Y': '2015',
          'YY': '15',
          'YYY': '2015',
          'YYYY': '2015',
          'M': '6',
          'MM': '06',
          'MMM': 'Jun',
          'MMMM': 'June',
          'MMMMM': 'J',
          'L': '6',
          'LL': '06',
          'LLL': 'Jun',
          'LLLL': 'June',
          'LLLLL': 'J',
          'w': '25',
          'ww': '25',
          'W': '3',
          'd': '15',
          'dd': '15',
          'c': '1',
          'cc': '1',
          'ccc': 'Mon',
          'cccc': 'Monday',
          'ccccc': 'M',
          'cccccc': 'Mo',
          'E': 'Mon',
          'EE': 'Mon',
          'EEE': 'Mon',
          'EEEE': 'Monday',
          'EEEEEE': 'Mo',
          'h': '9',
          'hh': '09',
          'H': '9',
          'HH': '09',
          'm': '3',
          'mm': '03',
          's': '1',
          'ss': '01',
          'S': '5',
          'SS': '55',
          'SSS': '550',
          'a': 'AM',
          'aa': 'AM',
          'aaa': 'AM',
          'aaaa': 'AM',
          'aaaaa': 'a',
          'b': 'morning',
          'bb': 'morning',
          'bbb': 'morning',
          'bbbb': 'morning',
          'bbbbb': 'morning',
          'B': 'in the morning',
          'BB': 'in the morning',
          'BBB': 'in the morning',
          'BBBB': 'in the morning',
          'BBBBB': 'in the morning',
        };

        const isoStringWithoutTimeFixtures = <String, String>{
          'G': 'AD',
          'GG': 'AD',
          'GGG': 'AD',
          'GGGG': 'Anno Domini',
          'GGGGG': 'A',
          'y': '2015',
          'yy': '15',
          'yyy': '2015',
          'yyyy': '2015',
          'Y': '2015',
          'YY': '15',
          'YYY': '2015',
          'YYYY': '2015',
          'M': '1',
          'MM': '01',
          'MMM': 'Jan',
          'MMMM': 'January',
          'MMMMM': 'J',
          'L': '1',
          'LL': '01',
          'LLL': 'Jan',
          'LLLL': 'January',
          'LLLLL': 'J',
          'w': '1',
          'ww': '01',
          'W': '1',
          'd': '1',
          'dd': '01',
          'c': '4',
          'cc': '4',
          'ccc': 'Thu',
          'cccc': 'Thursday',
          'ccccc': 'T',
          'cccccc': 'Th',
          'E': 'Thu',
          'EE': 'Thu',
          'EEE': 'Thu',
          'EEEE': 'Thursday',
          'EEEEE': 'T',
          'EEEEEE': 'Th',
          'h': '12',
          'hh': '12',
          'H': '0',
          'HH': '00',
          'm': '0',
          'mm': '00',
          's': '0',
          'ss': '00',
          'S': '0',
          'SS': '00',
          'SSS': '000',
          'a': 'AM',
          'aa': 'AM',
          'aaa': 'AM',
          'aaaa': 'AM',
          'aaaaa': 'a',
          'b': 'midnight',
          'bb': 'midnight',
          'bbb': 'midnight',
          'bbbb': 'midnight',
          'bbbbb': 'midnight',
          'B': 'midnight',
          'BB': 'midnight',
          'BBB': 'midnight',
          'BBBB': 'midnight',
          'BBBBB': 'mi',
        };

        const midnightCrossingPeriods = <String, String>{
          'b': 'night',
          'bb': 'night',
          'bbb': 'night',
          'bbbb': 'night',
          'bbbbb': 'night',
          'B': 'at night',
          'BB': 'at night',
          'BBB': 'at night',
          'BBBB': 'at night',
          'BBBBB': 'at night',
        };

        // Suppress console warnings for 'YYYY' patterns.
        final consoleError = consoleSink;
        consoleSink = (level, message) {
          if (!(level == 'error' && RegExp('Suspicious use of week-based year').hasMatch(message))) {
            consoleError(level, message);
          }
        };
        addTearDown(() => consoleSink = consoleError);

        dateFixtures.forEach((pattern, output) {
          expectDateFormatAs(date, pattern, output);
        });

        isoStringWithoutTimeFixtures.forEach((pattern, output) {
          expectDateFormatAs(isoStringWithoutTime, pattern, output);
        });

        isoStringWithoutTimeFixtures.forEach((pattern, output) {
          expectDateFormatAs(isoStringWithoutTimeOrDate, pattern, output);
        });

        isoStringWithoutTimeFixtures.forEach((pattern, output) {
          expectDateFormatAs(isoStringWithoutTimeOrDateOrMonth, pattern, output);
        });

        final nightTime = DateTime(2015, 6, 15, 22, 3, 1, 550);
        midnightCrossingPeriods.forEach((pattern, output) {
          expectDateFormatAs(nightTime, pattern, output);
        });
      });

      test('should support non-normalized locales', () {
        expect(formatDate(date, 'short', 'de-DE'), '15.06.15, 09:03');
        expect(formatDate(date, 'short', 'de_DE'), '15.06.15, 09:03');
        expect(formatDate(date, 'short', 'de-de'), '15.06.15, 09:03');
      });

      test('should format with timezones', () {
        final dateFixtures = <String, RegExp>{
          'z': RegExp(r'GMT(\+|-)\d'),
          'zz': RegExp(r'GMT(\+|-)\d'),
          'zzz': RegExp(r'GMT(\+|-)\d'),
          'zzzz': RegExp(r'GMT(\+|-)\d{2}\:30'),
          'Z': RegExp(r'(\+|-)\d{2}30'),
          'ZZ': RegExp(r'(\+|-)\d{2}30'),
          'ZZZ': RegExp(r'(\+|-)\d{2}30'),
          'ZZZZ': RegExp(r'GMT(\+|-)\d{2}\:30'),
          'ZZZZZ': RegExp(r'(\+|-)\d{2}\:30'),
          'O': RegExp(r'GMT(\+|-)\d'),
          'OOOO': RegExp(r'GMT(\+|-)\d{2}\:30'),
        };

        dateFixtures.forEach((pattern, regexp) {
          expect(formatDate(date, pattern, DEFAULT_LOCALE_ID, '+0430'), matches(regexp), reason: 'pattern: "$pattern"');
        });
      });

      test('should format common multi component patterns', () {
        const dateFixtures = <String, String>{
          'EEE, M/d/y': 'Mon, 6/15/2015',
          'EEE, M/d': 'Mon, 6/15',
          'MMM d': 'Jun 15',
          'dd/MM/yyyy': '15/06/2015',
          'MM/dd/yyyy': '06/15/2015',
          'yMEEEd': '20156Mon15',
          'MEEEd': '6Mon15',
          'MMMd': 'Jun15',
          'EEEE, MMMM d, y': 'Monday, June 15, 2015',
          'H:mm a': '9:03 AM',
          'ms': '31',
          'MM/dd/yy hh:mm': '06/15/15 09:03',
          'MM/dd/y': '06/15/2015',
        };

        dateFixtures.forEach((pattern, output) {
          expectDateFormatAs(date, pattern, output);
        });
      });

      test('should format with pattern aliases', () {
        // Jasmine's `toMatch` turns string expectations into regular
        // expressions; `matches` does the same.
        final dateFixtures = <String, Pattern>{
          'MM/dd/yyyy': '06/15/2015',
          'shortDate': '6/15/15',
          'mediumDate': 'Jun 15, 2015',
          'longDate': 'June 15, 2015',
          'fullDate': 'Monday, June 15, 2015',
          'short': '6/15/15, 9:03 AM',
          'medium': 'Jun 15, 2015, 9:03:01 AM',
          'long': RegExp('June 15, 2015, 9:03:01 AM GMT(\\+|-)\\d'),
          'full': RegExp('Monday, June 15, 2015, 9:03:01 AM GMT(\\+|-)\\d{2}:\\d{2}'),
          'shortTime': '9:03 AM',
          'mediumTime': '9:03:01 AM',
          'longTime': RegExp('9:03:01 AM GMT(\\+|-)\\d'),
          'fullTime': RegExp('9:03:01 AM GMT(\\+|-)\\d{2}:\\d{2}'),
        };

        dateFixtures.forEach((pattern, expected) {
          expect(formatDate(date, pattern, DEFAULT_LOCALE_ID), matches(expected), reason: 'pattern: "$pattern"');
        });
      });

      test('should throw if the date format exceeds 256 characters to prevent DoS', () {
        final expectedError = RegExp('Exceeded maximum length of 256 characters');
        expect(() => formatDate(date, 'y' * 257, DEFAULT_LOCALE_ID), _throwsErrorMatching(expectedError));
        expect(() => formatDate(date, "'literal'" * 257, DEFAULT_LOCALE_ID), _throwsErrorMatching(expectedError));
      });

      test('should treat format tokens that collide with Object.prototype members as literals', () {
        // A format token that matches an inherited property name (e.g. `__proto__`) must not
        // resolve to a value off the prototype of the internal format caches.
        expect(formatDate(date, '__proto__', DEFAULT_LOCALE_ID), '__proto__');
        expect(formatDate(date, 'y__proto__', DEFAULT_LOCALE_ID), '2015__proto__');
      });

      test('should format invalid in IE ISO date', () {
        expect(formatDate('2017-01-11T12:00:00.014-0500', defaultFormat, DEFAULT_LOCALE_ID), 'Jan 11, 2017');
      });

      test('should format invalid in Safari ISO date', () {
        expect(formatDate('2017-01-20T12:00:00+0000', defaultFormat, DEFAULT_LOCALE_ID), 'Jan 20, 2017');
      });

      // https://github.com/angular/angular/issues/9524
      test('should format correctly with iso strings that contain time', () {
        expect(formatDate('2017-05-07T22:14:39', 'dd-MM-yyyy HH:mm', DEFAULT_LOCALE_ID),
            matches(RegExp(r'07-05-2017 \d{2}:\d{2}')));
      });

      // https://github.com/angular/angular/issues/21491
      test('should not assume UTC for iso strings in Safari if the timezone is not defined', () {
        // this test only works if the timezone is not in UTC
        if (DateTime.now().timeZoneOffset.inMinutes != 0) {
          expect(formatDate('2018-01-11T13:00:00', 'HH', DEFAULT_LOCALE_ID),
              isNot(formatDate('2018-01-11T13:00:00Z', 'HH', DEFAULT_LOCALE_ID)));
        }
      });

      // https://github.com/angular/angular/issues/16624
      // https://github.com/angular/angular/issues/17478
      test('should show the correct time when the timezone is fixed', () {
        expect(formatDate('2017-06-13T10:14:39+0000', 'shortTime', DEFAULT_LOCALE_ID, '+0000'), '10:14 AM');
        expect(formatDate('2017-06-13T10:14:39+0000', 'h:mm a', DEFAULT_LOCALE_ID, '+0000'), '10:14 AM');
      });

      // This test is to ensure backward compatibility for parsing date-only ISO strings.
      test('should create local timezone date objects when an ISO string is passed with no time components', () {
        final localDate = DateTime(2019, 9, 20, 0, 0, 0, 0);
        expect(formatDate('2019-09-20', 'MMM d, y, h:mm:ss a ZZZZZ', DEFAULT_LOCALE_ID),
            formatDate(localDate, 'MMM d, y, h:mm:ss a ZZZZZ', DEFAULT_LOCALE_ID));
      });

      test('should create local timezone date objects when an ISO string is passed with time components', () {
        final localDate = DateTime(2019, 9, 20, 0, 0, 0, 0);
        expect(formatDate('2019-09-20T00:00:00', 'MMM d, y, h:mm:ss a ZZZZZ', DEFAULT_LOCALE_ID),
            formatDate(localDate, 'MMM d, y, h:mm:ss a ZZZZZ', DEFAULT_LOCALE_ID));
      });

      test('should remove bidi control characters', () {
        expect(formatDate(date, 'MM/dd/yyyy', DEFAULT_LOCALE_ID).length, 10);
      });

      test('should format the date correctly in various locales', () {
        expect(formatDate(date, 'short', 'de'), '15.06.15, 09:03');
        expect(formatDate(date, 'short', 'ar'), '15‏/6‏/2015، 9:03 ص');
        expect(formatDate(date, 'dd-MM-yy', 'th'), '15-06-15');
        expect(formatDate(date, 'a', 'hu'), 'de.');
        expect(formatDate(date, 'a', 'sr'), 'AM');

        // TODO(ocombe): activate this test when we support local numbers
        // expect(formatDate(date, 'hh', 'mr'), '०९');
      });

      test('should throw if we use getExtraDayPeriods without loading extra locale data', () {
        expect(() => formatDate(date, 'b', 'de'),
            _throwsErrorMatching(RegExp('Missing extra locale data for the locale "de"')));
      });

      // https://github.com/angular/angular/issues/24384
      test('should not round fractional seconds', () {
        expect(formatDate(3999, 'm:ss', 'en'), '0:03');
        expect(formatDate(3999, 'm:ss.S', 'en'), '0:03.9');
        expect(formatDate(3999, 'm:ss.SS', 'en'), '0:03.99');
        expect(formatDate(3999, 'm:ss.SSS', 'en'), '0:03.999');
        expect(formatDate(3000, 'm:ss', 'en'), '0:03');
        expect(formatDate(3000, 'm:ss.S', 'en'), '0:03.0');
        expect(formatDate(3000, 'm:ss.SS', 'en'), '0:03.00');
        expect(formatDate(3000, 'm:ss.SSS', 'en'), '0:03.000');
        expect(formatDate(3001, 'm:ss', 'en'), '0:03');
        expect(formatDate(3001, 'm:ss.S', 'en'), '0:03.0');
        expect(formatDate(3001, 'm:ss.SS', 'en'), '0:03.00');
        expect(formatDate(3001, 'm:ss.SSS', 'en'), '0:03.001');
      });

      // https://github.com/angular/angular/issues/38739
      test('should return correct ISO 8601 week-numbering year for dates close to year end/beginning', () {
        expect(formatDate('2013-12-27', "YYYY 'W'ww", 'en'), '2013 W52');
        expect(formatDate('2013-12-29', "YYYY 'W'ww", 'en'), '2013 W52');
        expect(formatDate('2013-12-31', "YYYY 'W'ww", 'en'), '2014 W01');

        // Dec. 31st is a Sunday, last day of the last week of 2023
        expect(formatDate('2023-12-31', "YYYY 'W'ww", 'en'), '2023 W52');

        expect(formatDate('2010-01-02', "YYYY 'W'ww", 'en'), '2009 W53');
        expect(formatDate('2010-01-04', "YYYY 'W'ww", 'en'), '2010 W01');
        expect(formatDate('0049-01-01', "YYYY 'W'ww", 'en'), '0048 W53');
        expect(formatDate('0049-01-04', "YYYY 'W'ww", 'en'), '0049 W01');
      });

      test('should throw an error when using YYYY incorrectly', () {
        expect(() => formatDate('2013-12-31', 'YYYY/MM/dd', DEFAULT_LOCALE_ID),
            _throwsErrorMatching(RegExp('.*Suspicious use of week-based year "Y".*')));
      });

      // https://github.com/angular/angular/issues/53813
      test('should return correct ISO 8601 week number close to year end/beginning', () {
        expect(formatDate('2013-12-27', 'w', 'en'), '52');
        expect(formatDate('2013-12-29', 'w', 'en'), '52');
        expect(formatDate('2013-12-31', 'w', 'en'), '1');

        // Dec. 31st is a Sunday, last day of the last week of 2023
        expect(formatDate('2023-12-31', 'w', 'en'), '52');

        expect(formatDate('2010-01-02', 'w', 'en'), '53');
        expect(formatDate('2010-01-04', 'w', 'en'), '1');
        expect(formatDate('0049-01-01', 'w', 'en'), '53');
        expect(formatDate('0049-01-04', 'w', 'en'), '1');
      });

      // https://github.com/angular/angular/issues/40377
      test('should format date with year between 0 and 99 correctly', () {
        expect(formatDate('0098-01-11', "YYYY 'W'ww", DEFAULT_LOCALE_ID), '0098 W02');
        expect(formatDate('0099-01-11', "YYYY 'W'ww", DEFAULT_LOCALE_ID), '0099 W02');
        expect(formatDate('0100-01-11', "YYYY 'W'ww", DEFAULT_LOCALE_ID), '0100 W02');
        expect(formatDate('0001-01-11', "YYYY 'W'ww", DEFAULT_LOCALE_ID), '0001 W02');
        expect(formatDate('0000-01-11', "YYYY 'W'ww", DEFAULT_LOCALE_ID), '0000 W02');
      });

      // https://github.com/angular/angular/issues/26922
      test('should support fullDate in finnish, which uses standalone week day', () {
        expect(formatDate(date, 'fullDate', 'fi'), matches('maanantai 15. kesäkuuta 2015'));
      });

      test('should wrap negative years', () {
        // `new Date(new Date('2024-01-13').setFullYear(-1))`: `new Date(isoDate)`
        // is UTC midnight, `setFullYear` changes the local year.
        final base = DateTime.utc(2024, 1, 13).toLocal();
        final date = DateTime(-1, base.month, base.day, base.hour, base.minute, base.second, base.millisecond);
        expect(formatDate(date, 'yyyy', DEFAULT_LOCALE_ID), '0002');
      });

      test('should support years < 1000', () {
        // `new Date('0054-02-18')`: date-only ISO strings are parsed as UTC.
        expect(formatDate(DateTime.utc(54, 2, 18), 'yyy', DEFAULT_LOCALE_ID), '054');
        expect(formatDate(DateTime.utc(54, 2, 18), 'yyyy', DEFAULT_LOCALE_ID), '0054');
        expect(formatDate(DateTime.utc(803, 2, 18), 'yyyy', DEFAULT_LOCALE_ID), '0803');
      });

      test('should support timezones', () {
        const isoDate = '2024-02-17T12:00:00Z';

        final dateEst = formatDate(isoDate, 'long', 'en', 'EST');
        expect(dateEst, 'February 17, 2024, 7:00:00 AM GMT-5');

        final dateOffset = formatDate(isoDate, 'long', 'en', '+0500');
        expect(dateOffset, 'February 17, 2024, 5:00:00 PM GMT+5');
      });

      test('should return thursday date of the same week', () {
        // Dec. 31st is a Sunday, last day of the last week of 2023
        expect(getThursdayThisIsoWeek(DateTime(2023, 12, 31)), DateTime(2023, 12, 28));

        // Dec. 29th is a Thursday
        expect(getThursdayThisIsoWeek(DateTime(2022, 12, 29)), DateTime(2022, 12, 29));

        // Jan 01st is a Monday
        expect(getThursdayThisIsoWeek(DateTime(2024, 1, 1)), DateTime(2024, 1, 4));
      });
    });
  });
}
