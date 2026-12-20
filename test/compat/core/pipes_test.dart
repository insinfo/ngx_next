// The formatting pipes of AngularDart: the expected texts are those of ngdart
// 8.0.0-dev.4 with package:intl 0.18.1.
import 'package:ngx_next/common.dart' show LOCALE_ID, registerLocaleData;
import 'package:ngx_next/compat/date_formatting.dart';
import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/core.dart' as ng show ValueProvider;
import 'package:ngx_next/locales/ar.dart';
import 'package:ngx_next/locales/ko.dart';
import 'package:ngx_next/locales/pt.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'pipes_test.ngx.dart';

@Component(
  selector: 'pipes-comp',
  template: r'''
<i id="date">{{ $pipe.date(day) }}</i>
<i id="skeleton">{{ $pipe.date(day, 'yMMMMd') }}</i>
<i id="percent">{{ $pipe.percent(ratio) }}</i>
<i id="number">{{ $pipe.number(ratio, '1.1-2') }}</i>
<i id="code">{{ $pipe.currency(price) }}</i>
<i id="symbol">{{ $pipe.currency(price, 'BRL', true, '1.2-2') }}</i>
''',
  pipes: [commonPipes],
)
class PipesComp {
  final day = DateTime(2015, 6, 15);
  final ratio = 0.1234;
  final price = 0.5;
}

T _pipe<T>(T Function() create) {
  TestBed.resetTestingModule();
  return TestBed.runInInjectionContext(create);
}

/// Spaces of CLDR that the eye does not tell from a common one.
String? _spaces(String? text) => text?.replaceAll(RegExp('[\u{a0}\u{202f}]'), ' ');

void main() {
  final date = DateTime(2015, 6, 15, 21, 3, 1, 550);

  setUpAll(() {
    registerLocaleData(localePt);
    registerLocaleData(localeAr);
  });

  test('in a template', () {
    final fixture = TestBed.createComponent(PipesCompNgDef)..detectChanges();
    String text(String id) => _spaces(textContentOf(querySelector(fixture.nativeElement, '#$id')!))!;
    expect(text('date'), 'Jun 15, 2015');
    expect(text('skeleton'), 'June 15, 2015');
    expect(text('percent'), '12.34%');
    expect(text('number'), '0.12');
    expect(text('code'), 'USD0.5');
    expect(text('symbol'), r'R$0.50');
  });

  test('in a template, in the LOCALE_ID of the injector', () {
    TestBed.resetTestingModule();
    addTearDown(TestBed.resetTestingModule);
    TestBed.configureTestingModule(providers: [ng.ValueProvider(LOCALE_ID, 'pt-BR')]);
    final fixture = TestBed.createComponent(PipesCompNgDef)..detectChanges();
    expect(textContentOf(querySelector(fixture.nativeElement, '#date')!), '15 de jun. de 2015');
  });

  group('DatePipe', () {
    const formats = {
      // The names.
      'medium': 'Jun 15, 2015, 9:03:01 PM',
      'short': '6/15/2015, 9:03 PM',
      'fullDate': 'Monday, June 15, 2015',
      'longDate': 'June 15, 2015',
      'mediumDate': 'Jun 15, 2015',
      'shortDate': '6/15/2015',
      'mediumTime': '9:03:01 PM',
      'shortTime': '9:03 PM',
      // Skeletons.
      'yMMMMEEEEd': 'Monday, June 15, 2015',
      'MMMd': 'Jun 15',
      'yMd': '6/15/2015',
      'Hm': '21:03',
      'jm': '9:03 PM',
      'QQQQ': '2nd quarter',
      // A date and a time.
      'yMMMdHm': 'Jun 15, 2015, 21:03',
      // Other patterns.
      'dd/MM/yyyy HH:mm': '15/06/2015 21:03',
      "h 'o''clock' a": "9 o'clock PM",
      'SSSS': '5500',
      'D': '166',
    };
    for (final MapEntry(key: pattern, value: text) in formats.entries) {
      test(pattern, () => expect(_spaces(_pipe(DatePipe.new).transform(date, pattern)), text));
    }

    test('has the order, the words and the digits of the locale', () {
      final pipe = const DatePipe('pt-BR');
      expect(pipe.transform(date), '15 de jun. de 2015');
      expect(pipe.transform(date, 'short'), '15/06/2015, 21:03');
      expect(pipe.transform(date, 'fullDate'), 'segunda-feira, 15 de junho de 2015');
      expect(const DatePipe('ar').transform(date), '١٥ يونيو ٢٠١٥');
    });

    test('has the patterns of every language after initializeDateFormatting()', () async {
      registerLocaleData(localeKo);
      final pipe = _pipe(DatePipe.new, 'ko');
      expect(() => pipe.transform(date), throwsArgumentError);
      await initializeDateFormatting('ko');
      expect(pipe.transform(date), '2015년 6월 15일');
      expect(pipe.transform(date, 'fullDate'), '2015년 6월 15일 월요일');
    });

    test('takes dates and milliseconds only', () {
      final pipe = _pipe(DatePipe.new);
      expect(pipe.transform(null), isNull);
      expect(pipe.transform(date.millisecondsSinceEpoch), 'Jun 15, 2015');
      expect(() => pipe.transform('2015-06-15'), throwsFormatException);
    });
  });

  group('number pipes', () {
    test('show up to three decimals by default', () {
      expect(_pipe(DecimalPipe.new).transform(1234.56789), '1,234.568');
      expect(_pipe(PercentPipe.new).transform(0.1234567), '12.346%');
      expect(_pipe(CurrencyPipe.new).transform(5), 'USD5');
      expect(_pipe(CurrencyPipe.new).transform(5.1234, 'JPY', true), '¥5.123');
    });

    test('take the digits', () {
      final pipe = _pipe(DecimalPipe.new);
      expect(pipe.transform(5, '3.'), '005');
      expect(pipe.transform(1.23456, '1.1'), '1.235');
      expect(pipe.transform(1.2, '1.2-4'), '1.20');
      // The maximum, which is three, wins.
      expect(pipe.transform(1.2, '1.5'), '1.200');
      expect(() => pipe.transform(1, '1'), throwsFormatException);
    });

    test('take null and numbers only', () {
      expect(_pipe(DecimalPipe.new).transform(null), isNull);
      expect(_pipe(PercentPipe.new).transform(double.nan), 'NaN');
      expect(() => _pipe(PercentPipe.new).transform('1'), throwsFormatException);
    });
  });
}
