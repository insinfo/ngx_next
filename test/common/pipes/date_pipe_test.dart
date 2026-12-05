// Port of angular/packages/common/test/pipes/date_pipe_spec.ts.
//
// JS `new Date(y, m, d, ...)` (0-based month, local time) maps to
// `DateTime(y, m + 1, d, ...)`.
import 'package:ngx_next/src/common/i18n/locale_data.dart'
    show LOCALE_ID, registerLocaleData, unregisterAllLocaleData;
import 'package:ngx_next/src/common/locales/en.dart';
import 'package:ngx_next/src/common/pipes/date_pipe.dart';
import 'package:ngx_next/src/common/pipes/date_pipe_config.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:test/test.dart';

/// `toThrowError(regexp)`: the thrown error's message matches [pattern].
Matcher _throwsErrorMatching(Pattern pattern) =>
    throwsA(predicate<Object>((e) => e.toString().contains(pattern), 'error matching $pattern'));

/// Creates a `DatePipe` through DI, as a template would: [componentProviders]
/// play the role of the component's `providers`, [moduleProviders] those of
/// `TestBed.configureTestingModule` (a parent injector).
DatePipe _injectDatePipe({List<Object> componentProviders = const [], List<Object> moduleProviders = const []}) {
  final module = Injector.create(providers: [const ValueProvider(LOCALE_ID, 'en-US'), ...moduleProviders]);
  final component = Injector.create(providers: componentProviders, parent: module);
  return runInInjectionContext(component, DatePipe.new);
}

void main() {
  group('DatePipe', () {
    const isoStringWithoutTime = '2015-01-01';
    late DatePipe pipe;
    late DateTime date;

    setUpAll(() => registerLocaleData(localeEn, localeEnExtra));
    tearDownAll(unregisterAllLocaleData);

    setUp(() {
      date = DateTime(2015, 6, 15, 9, 3, 1, 550);
      pipe = DatePipe.withConfig('en-US', null);
    });

    group('supports', () {
      test('should support date', () {
        expect(() => pipe.transform(date), returnsNormally);
      });

      test('should support int', () {
        expect(() => pipe.transform(123456789), returnsNormally);
      });

      test('should support numeric strings', () {
        expect(() => pipe.transform('123456789'), returnsNormally);
      });

      test('should support decimal strings', () {
        expect(() => pipe.transform('123456789.11'), returnsNormally);
      });

      test('should support ISO string', () => expect(() => pipe.transform('2015-06-15T21:43:11Z'), returnsNormally));

      test('should return null for empty string', () {
        expect(pipe.transform(''), isNull);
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

      test('should support ISO string without time', () {
        expect(() => pipe.transform(isoStringWithoutTime), returnsNormally);
      });

      test('should not support other objects', () {
        expect(() => pipe.transform(<String, Object?>{}), _throwsErrorMatching(RegExp('InvalidPipeArgument')));
      });
    });

    group('transform', () {
      test('should use "mediumDate" as the default format if no format is provided',
          () => expect(pipe.transform('2017-01-11T10:14:39+0000'), 'Jan 11, 2017'));

      test('should give precedence to the passed in format',
          () => expect(pipe.transform('2017-01-11T10:14:39+0000', 'shortDate'), '1/11/17'));

      test('should reject date formats that are too long', () {
        expect(
          () => pipe.transform(date, 'y' * 257),
          _throwsErrorMatching(RegExp("InvalidPipeArgument: 'NG02300: Date format is too long")),
        );
      });

      // The spec renders `{{ value | date }}` in a component providing
      // DATE_PIPE_DEFAULT_OPTIONS; here the pipe is created through DI with
      // the same providers.
      test('should use format provided in component as default format when no format is passed in (DI-level)', () {
        final pipe = _injectDatePipe(componentProviders: [
          const ValueProvider(DATE_PIPE_DEFAULT_OPTIONS, DatePipeConfig(dateFormat: 'shortDate')),
        ]);
        expect(pipe.transform('2017-01-11T10:14:39+0000'), '1/11/17');
      });

      test('should use format provided in module as default format when no format is passed in (DI-level)', () {
        final pipe = _injectDatePipe(moduleProviders: [
          const ValueProvider(DATE_PIPE_DEFAULT_OPTIONS, DatePipeConfig(dateFormat: 'shortDate')),
        ]);
        expect(pipe.transform('2017-01-11T10:14:39+0000'), '1/11/17');
      });

      test(
          'should return first week if some dates fall in previous year but belong to next year according to ISO 8601 format',
          () {
        expect(pipe.transform('2019-12-28T00:00:00', 'w'), '52');

        // December 29th is a Sunday, week number is from previous thursday
        expect(pipe.transform('2019-12-29T00:00:00', 'w'), '52');

        // December 30th is a monday, week number is from next thursday
        expect(pipe.transform('2019-12-30T00:00:00', 'w'), '1');
      });

      test(
          'should return first week if some dates fall in previous leap year but belong to next year according to ISO 8601 format',
          () {
        expect(pipe.transform('2012-12-29T00:00:00', 'w'), '52');

        // December 30th is a Sunday, week number is from previous thursday
        expect(pipe.transform('2012-12-30T00:00:00', 'w'), '52');

        // December 31th is a monday, week number is from next thursday
        expect(pipe.transform('2012-12-31T00:00:00', 'w'), '1');
      });

      test('should round milliseconds down to the nearest millisecond', () {
        expect(pipe.transform('2020-08-01T23:59:59.999', 'yyyy-MM-dd'), '2020-08-01');
        expect(pipe.transform('2020-08-01T23:59:59.9999', 'yyyy-MM-dd, h:mm:ss SSS'), '2020-08-01, 11:59:59 999');
      });

      test('should take timezone into account with timezone offset', () {
        expect(pipe.transform('2017-01-11T00:00:00', 'mediumDate', '-1200'), 'Jan 10, 2017');
      });

      test('should support an empty string for the timezone', () {
        expect(pipe.transform('2017-01-11T00:00:00', 'mediumDate', ''), 'Jan 11, 2017');
      });

      test('should take timezone into account', () {
        expect(pipe.transform('2017-01-11T00:00:00', 'mediumDate', '-1200'), 'Jan 10, 2017');
      });

      test('should take the default timezone into account when no timezone is passed in', () {
        pipe = DatePipe.withConfig('en-US', '-1200');
        expect(pipe.transform('2017-01-11T00:00:00', 'mediumDate'), 'Jan 10, 2017');
      });

      test('should give precedence to the passed in timezone over the default one', () {
        pipe = DatePipe.withConfig('en-US', '-1200');
        expect(pipe.transform('2017-01-11T00:00:00', 'mediumDate', '+0100'), 'Jan 11, 2017');
      });

      test('should use timezone provided in component as default timezone when no format is passed in (DI-level)',
          () {
        final pipe = _injectDatePipe(componentProviders: [
          const ValueProvider(DATE_PIPE_DEFAULT_OPTIONS, DatePipeConfig(timezone: '-1200')),
        ]);
        expect(pipe.transform('2017-01-11T00:00:00'), 'Jan 10, 2017');
      });

      test('should use timezone provided in module as default timezone when no format is passed in (DI-level)', () {
        final pipe = _injectDatePipe(moduleProviders: [
          const ValueProvider(DATE_PIPE_DEFAULT_OPTIONS, DatePipeConfig(timezone: '-1200')),
        ]);
        expect(pipe.transform('2017-01-11T00:00:00'), 'Jan 10, 2017');
      });
    });

    // Pipe-level equivalent of the TestBed check (`{{ value | date }}`), with
    // the pipe created through DI.
    test('should be available as a standalone pipe (DI-level)', () {
      final pipe = _injectDatePipe();
      expect(pipe.transform('2017-01-11T10:14:39+0000'), 'Jan 11, 2017');
    });
  });
}
