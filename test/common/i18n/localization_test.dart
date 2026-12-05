// Port of angular/packages/common/test/i18n/localization_spec.ts.
//
// `TestBed.configureTestingModule({providers: [{provide: LOCALE_ID, ...}]})`
// + `TestBed.inject(NgLocalization)` maps to a root environment injector
// providing `LOCALE_ID`, from which `NgLocalization` is injected.
import 'package:ngx_next/src/common/i18n/locale_data_api.dart';
import 'package:ngx_next/src/common/i18n/localization.dart';
import 'package:ngx_next/src/common/locales/fr.dart';
import 'package:ngx_next/src/common/locales/ro.dart';
import 'package:ngx_next/src/common/locales/sr.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:test/test.dart';

void main() {
  group('l10n', () {
    setUpAll(() {
      registerLocaleData(localeRo);
      registerLocaleData(localeSr);
      // registerLocaleData(localeZgh): no `zgh` locale data is available in ngx_next.
      registerLocaleData(localeFr);
    });

    tearDownAll(unregisterAllLocaleData);

    group('NgLocalization', () {
      late EnvironmentInjector testInjector;

      void configureTestingModule(String localeId) {
        testInjector = EnvironmentInjector(
          [ValueProvider(LOCALE_ID, localeId)],
          Injector.nullInjector,
          name: 'TestBed',
          scopes: const {'root'},
        );
      }

      NgLocalization injectFromTestBed() => runInInjectionContext(testInjector, injectNgLocalization);

      void roTests() {
        test('should return plural cases for the provided locale', () {
          final l10n = injectFromTestBed();
          expect(l10n.getPluralCategory(0), 'few');
          expect(l10n.getPluralCategory(1), 'one');
          expect(l10n.getPluralCategory(1212), 'few');
          expect(l10n.getPluralCategory(1223), 'other');
        });
      }

      group('ro', () {
        setUp(() {
          configureTestingModule('ro');
        });

        roTests();
      });

      void srTests() {
        test('should return plural cases for the provided locale', () {
          final l10n = injectFromTestBed();

          expect(l10n.getPluralCategory(1), 'one');
          expect(l10n.getPluralCategory(2.1), 'one');

          expect(l10n.getPluralCategory(3), 'few');
          expect(l10n.getPluralCategory(0.2), 'few');

          expect(l10n.getPluralCategory(2.11), 'other');
          expect(l10n.getPluralCategory(2.12), 'other');
        });
      }

      group('sr', () {
        setUp(() {
          configureTestingModule('sr');
        });

        srTests();
      });
    });

    group('NgLocaleLocalization', () {
      test('should return the correct values for the "en" locale', () {
        const l10n = NgLocaleLocalization('en-US');

        expect(l10n.getPluralCategory(0), 'other');
        expect(l10n.getPluralCategory(1), 'one');
        expect(l10n.getPluralCategory(2), 'other');
      });

      test('should return the correct values for the "ro" locale', () {
        const l10n = NgLocaleLocalization('ro');

        expect(l10n.getPluralCategory(0), 'few');
        expect(l10n.getPluralCategory(1), 'one');
        expect(l10n.getPluralCategory(2), 'few');
        expect(l10n.getPluralCategory(12), 'few');
        expect(l10n.getPluralCategory(23), 'other');
        expect(l10n.getPluralCategory(1212), 'few');
        expect(l10n.getPluralCategory(1223), 'other');
      });

      test('should return the correct values for the "sr" locale', () {
        const l10n = NgLocaleLocalization('sr');

        expect(l10n.getPluralCategory(1), 'one');
        expect(l10n.getPluralCategory(31), 'one');
        expect(l10n.getPluralCategory(0.1), 'one');
        expect(l10n.getPluralCategory(1.1), 'one');
        expect(l10n.getPluralCategory(2.1), 'one');

        expect(l10n.getPluralCategory(3), 'few');
        expect(l10n.getPluralCategory(33), 'few');
        expect(l10n.getPluralCategory(0.2), 'few');
        expect(l10n.getPluralCategory(0.3), 'few');
        expect(l10n.getPluralCategory(0.4), 'few');
        expect(l10n.getPluralCategory(2.2), 'few');

        expect(l10n.getPluralCategory(2.11), 'other');
        expect(l10n.getPluralCategory(2.12), 'other');
        expect(l10n.getPluralCategory(2.13), 'other');
        expect(l10n.getPluralCategory(2.14), 'other');
        expect(l10n.getPluralCategory(2.15), 'other');

        expect(l10n.getPluralCategory(0), 'other');
        expect(l10n.getPluralCategory(5), 'other');
        expect(l10n.getPluralCategory(10), 'other');
        expect(l10n.getPluralCategory(35), 'other');
        expect(l10n.getPluralCategory(37), 'other');
        expect(l10n.getPluralCategory(40), 'other');
        expect(l10n.getPluralCategory(0.0), 'other');
        expect(l10n.getPluralCategory(0.5), 'other');
        expect(l10n.getPluralCategory(0.6), 'other');

        expect(l10n.getPluralCategory(2), 'few');
        expect(l10n.getPluralCategory(2.1), 'one');
        expect(l10n.getPluralCategory(2.2), 'few');
        expect(l10n.getPluralCategory(2.3), 'few');
        expect(l10n.getPluralCategory(2.4), 'few');
        expect(l10n.getPluralCategory(2.5), 'other');

        expect(l10n.getPluralCategory(20), 'other');
        expect(l10n.getPluralCategory(21), 'one');
        expect(l10n.getPluralCategory(22), 'few');
        expect(l10n.getPluralCategory(23), 'few');
        expect(l10n.getPluralCategory(24), 'few');
        expect(l10n.getPluralCategory(25), 'other');
      });

      test('should return the default value for a locale with no rule', () {
        const l10n = NgLocaleLocalization('zgh');

        expect(l10n.getPluralCategory(0), 'other');
        expect(l10n.getPluralCategory(1), 'other');
        expect(l10n.getPluralCategory(3), 'other');
        expect(l10n.getPluralCategory(5), 'other');
        expect(l10n.getPluralCategory(10), 'other');
      }, skip: 'no `zgh` locale data is available in ngx_next (lib/src/common/locales)');
    });

    group('getPluralCategory', () {
      test('should return plural category', () {
        const l10n = NgLocaleLocalization('fr');

        expect(getPluralCategory(0, ['one', 'other'], l10n), 'one');
        expect(getPluralCategory(1, ['one', 'other'], l10n), 'one');
        expect(getPluralCategory(5, ['one', 'other'], l10n), 'other');
      });

      test('should return discrete cases', () {
        const l10n = NgLocaleLocalization('fr');

        expect(getPluralCategory(0, ['one', 'other', '=0'], l10n), '=0');
        expect(getPluralCategory(1, ['one', 'other'], l10n), 'one');
        expect(getPluralCategory(5, ['one', 'other', '=5'], l10n), '=5');
        expect(getPluralCategory(6, ['one', 'other', '=5'], l10n), 'other');
      });

      test('should fallback to other when the case is not present', () {
        const l10n = NgLocaleLocalization('ro');
        expect(getPluralCategory(1, ['one', 'other'], l10n), 'one');
        // 2 -> 'few'
        expect(getPluralCategory(2, ['one', 'other'], l10n), 'other');
      });

      group('errors', () {
        test('should report an error when the "other" category is not present', () {
          expect(
            () {
              const l10n = NgLocaleLocalization('ro');
              // 2 -> 'few'
              getPluralCategory(2, ['one'], l10n);
            },
            throwsA(predicate<Object?>((e) => e.toString() == 'NG02308: No plural message found for value "2"',
                'an error with message \'NG02308: No plural message found for value "2"\'')),
          );
        });
      });
    });
  });
}
