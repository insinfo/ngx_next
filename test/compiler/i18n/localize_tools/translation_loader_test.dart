// Ported from angular/packages/localize/tools/test/translate/translation_files/translation_loader_spec.ts
//
// The upstream spec writes the translation files to a mock file system; here the loader's
// injectable `readFile` reads them from an in-memory map instead.

import 'package:ngx_next/src/localize/translations.dart';
import 'package:ngx_next/src/localize/tools/tools.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  runInEachFileSystem(() {
    describe('TranslationLoader', () {
      describe('loadBundles()', () {
        bool alwaysCanParse(String filePath) => true;
        bool neverCanParse(String filePath) => false;

        late Map<String, String> fs;
        String readFile(String path) {
          final contents = fs[path];
          if (contents == null) throw StateError('ENOENT: $path');
          return contents;
        }

        late String enTranslationPath;
        const enTranslationContent =
            '{"locale": "en", "translations": {"a": "A"}}';
        late String frTranslationPath;
        const frTranslationContent =
            '{"locale": "fr", "translations": {"a": "A"}}';
        late String frExtraTranslationPath;
        const frExtraTranslationContent =
            '{"locale": "fr", "translations": {"b": "B"}}';
        late SimpleJsonTranslationParser jsonParser;

        setUp(() {
          fs = <String, String>{};
          enTranslationPath = absoluteFrom('/src/locale/messages.en.json');
          frTranslationPath = absoluteFrom('/src/locale/messages.fr.json');
          frExtraTranslationPath = absoluteFrom('/src/locale/extra.fr.json');
          fs[enTranslationPath] = enTranslationContent;
          fs[frTranslationPath] = frTranslationContent;
          fs[frExtraTranslationPath] = frExtraTranslationContent;
          jsonParser = SimpleJsonTranslationParser();
        });

        it('should call `analyze()` and `parse()` for each file', () {
          final diagnostics = Diagnostics();
          final parser = MockTranslationParser(alwaysCanParse, 'fr');
          final loader = TranslationLoader([parser],
              DiagnosticHandlingStrategy.error, diagnostics, readFile);
          loader.loadBundles([
            [enTranslationPath],
            [frTranslationPath],
          ], []);
          expect(parser.log, [
            'canParse($enTranslationPath, $enTranslationContent)',
            'parse($enTranslationPath, $enTranslationContent)',
            'canParse($frTranslationPath, $frTranslationContent)',
            'parse($frTranslationPath, $frTranslationContent)',
          ]);
        });

        it('should stop at the first parser that can parse each file', () {
          final diagnostics = Diagnostics();
          final parser1 = MockTranslationParser(neverCanParse);
          final parser2 = MockTranslationParser(alwaysCanParse, 'fr');
          final parser3 = MockTranslationParser(alwaysCanParse, 'en');
          final loader = TranslationLoader([parser1, parser2, parser3],
              DiagnosticHandlingStrategy.error, diagnostics, readFile);
          loader.loadBundles([
            [enTranslationPath],
            [frTranslationPath],
          ], []);
          expect(parser1.log, [
            'canParse($enTranslationPath, $enTranslationContent)',
            'canParse($frTranslationPath, $frTranslationContent)',
          ]);
          expect(parser2.log, [
            'canParse($enTranslationPath, $enTranslationContent)',
            'parse($enTranslationPath, $enTranslationContent)',
            'canParse($frTranslationPath, $frTranslationContent)',
            'parse($frTranslationPath, $frTranslationContent)',
          ]);
          expect(parser3.log, isEmpty);
        });

        it('should return locale and translations parsed from each file', () {
          final translations = <String, ParsedTranslation>{};
          final diagnostics = Diagnostics();
          final parser =
              MockTranslationParser(alwaysCanParse, 'pl', translations);
          final loader = TranslationLoader([parser],
              DiagnosticHandlingStrategy.error, diagnostics, readFile);
          final result = loader.loadBundles([
            [enTranslationPath],
            [frTranslationPath],
          ], []);
          expect(result, hasLength(2));
          expectBundle(result[0], 'pl', translations, const []);
          expectBundle(result[1], 'pl', translations, const []);
          expect(result[0].translations, same(translations));
          expect(result[1].translations, same(translations));
        });

        it('should return the provided locale if there is no parsed locale',
            () {
          final translations = <String, ParsedTranslation>{};
          final diagnostics = Diagnostics();
          final parser =
              MockTranslationParser(alwaysCanParse, null, translations);
          final loader = TranslationLoader([parser],
              DiagnosticHandlingStrategy.error, diagnostics, readFile);
          final result = loader.loadBundles([
            [enTranslationPath],
            [frTranslationPath],
          ], [
            'en',
            'fr'
          ]);
          expect(result, hasLength(2));
          expectBundle(result[0], 'en', translations, const []);
          expectBundle(result[1], 'fr', translations, const []);
        });

        it('should merge multiple translation files, if given, for a each locale',
            () {
          final diagnostics = Diagnostics();
          final loader = TranslationLoader([jsonParser],
              DiagnosticHandlingStrategy.error, diagnostics, readFile);
          final result = loader.loadBundles([
            [frTranslationPath, frExtraTranslationPath],
          ], []);
          expect(result, hasLength(1));
          expectBundle(
            result[0],
            'fr',
            {'a': parseTranslation('A'), 'b': parseTranslation('B')},
            const [],
          );
        });

        final allDiagnosticModes = <DiagnosticHandlingStrategy>[
          DiagnosticHandlingStrategy.ignore,
          DiagnosticHandlingStrategy.warning,
          DiagnosticHandlingStrategy.error,
        ];
        for (final mode in allDiagnosticModes) {
          it('should ${mode.name} on duplicate messages when merging multiple translation files',
              () {
            final diagnostics = Diagnostics();
            final loader =
                TranslationLoader([jsonParser], mode, diagnostics, readFile);
            // Change the fs-extra file to have the same translations as fr.
            fs[frExtraTranslationPath] = frTranslationContent;
            final result = loader.loadBundles([
              [frTranslationPath, frExtraTranslationPath],
            ], []);
            expect(result, hasLength(1));
            expectBundle(result[0], 'fr', {'a': parseTranslation('A')}, null);

            if (mode == DiagnosticHandlingStrategy.error ||
                mode == DiagnosticHandlingStrategy.warning) {
              expect(diagnostics.messages, [
                DiagnosticMessage(
                  mode == DiagnosticHandlingStrategy.error
                      ? DiagnosticType.error
                      : DiagnosticType.warning,
                  'Duplicate translations for message "a" when merging "$frExtraTranslationPath".',
                ),
              ]);
            } else {
              expect(diagnostics.messages, isEmpty);
            }
          });
        }

        it('should warn if the provided locales do not match the parsed locales',
            () {
          final diagnostics = Diagnostics();
          final loader = TranslationLoader([jsonParser],
              DiagnosticHandlingStrategy.error, diagnostics, readFile);
          loader.loadBundles([
            [enTranslationPath],
            [frTranslationPath],
          ], [
            null,
            'es'
          ]);
          expect(diagnostics.messages.length, 1);
          expect(
            diagnostics.messages,
            contains(DiagnosticMessage(
              DiagnosticType.warning,
              'The provided locale "es" does not match the target locale "fr" found in the '
              'translation file "$frTranslationPath".',
            )),
          );
        });

        it('should warn on differing target locales when merging multiple translation files',
            () {
          final diagnostics = Diagnostics();

          final fr1 = absoluteFrom('/src/locale/messages-1.fr.json');
          fs[fr1] = '{"locale":"fr", "translations": {"a": "A"}}';

          final fr2 = absoluteFrom('/src/locale/messages-2.fr.json');
          fs[fr2] = '{"locale":"fr", "translations": {"b": "B"}}';

          final de = absoluteFrom('/src/locale/messages.de.json');
          fs[de] = '{"locale":"de", "translations": {"c": "C"}}';

          final loader = TranslationLoader([jsonParser],
              DiagnosticHandlingStrategy.error, diagnostics, readFile);

          final result = loader.loadBundles([
            [fr1, fr2, de],
          ], []);
          expect(result, hasLength(1));
          expectBundle(
            result[0],
            'fr',
            {
              'a': parseTranslation('A'),
              'b': parseTranslation('B'),
              'c': parseTranslation('C'),
            },
            null,
          );

          expect(diagnostics.messages, [
            DiagnosticMessage(
              DiagnosticType.warning,
              'When merging multiple translation files, the target locale "de" found in "$de" '
              'does not match the target locale "fr" found in earlier files ["$fr1", "$fr2"].',
            ),
          ]);
        });

        it('should throw an error if there is no provided nor parsed target locale',
            () {
          final translations = <String, ParsedTranslation>{};
          final diagnostics = Diagnostics();
          final parser =
              MockTranslationParser(alwaysCanParse, null, translations);
          final loader = TranslationLoader([parser],
              DiagnosticHandlingStrategy.error, diagnostics, readFile);
          expect(
            () => loader.loadBundles([
              [enTranslationPath],
            ], []),
            throwsA(errorWithMessage(
              'The translation file "$enTranslationPath" does not contain a target locale and no '
              'explicit locale was provided for this file.',
            )),
          );
        });

        it('should error if none of the parsers can parse the file', () {
          final diagnostics = Diagnostics();
          final parser = MockTranslationParser(neverCanParse);
          final loader = TranslationLoader([parser],
              DiagnosticHandlingStrategy.error, diagnostics, readFile);
          expect(
            () => loader.loadBundles([
              [enTranslationPath],
              [frTranslationPath],
            ], []),
            throwsA(errorWithMessage(
              'There is no "TranslationParser" that can parse this translation file: '
              '$enTranslationPath.\n'
              'MockTranslationParser cannot parse translation file.\n'
              'WARNINGS:\n - This is a mock failure warning.',
            )),
          );
        });

        it('should read the files from disk by default', () {
          // Not part of the upstream spec: the default `readFile` uses `dart:io`.
          final loader =
              TranslationLoader([jsonParser], DiagnosticHandlingStrategy.error);
          expect(
            () => loader.loadBundles([
              ['/this/file/does/not/exist.json'],
            ], []),
            throwsA(anything),
          );
        });
      });
    });
  });
}

/// Upstream compares whole bundles with `toEqual()`; [expectedDiagnostics] `null` means
/// `jasmine.any(Diagnostics)`.
void expectBundle(
  ParsedTranslationBundle bundle,
  String locale,
  Map<String, ParsedTranslation> translations,
  List<DiagnosticMessage>? expectedDiagnostics,
) {
  expect(bundle.locale, locale);
  expect(bundle.translations.keys.toList()..sort(),
      translations.keys.toList()..sort());
  for (final key in translations.keys) {
    expect(bundle.translations[key], isTranslation(translations[key]!));
  }
  if (expectedDiagnostics != null) {
    expect(bundle.diagnostics.messages, expectedDiagnostics);
  }
}

class MockTranslationParser implements TranslationParser<bool> {
  MockTranslationParser(
    this._canParse, [
    this._locale,
    Map<String, ParsedTranslation>? translations,
  ]) : _translations = translations ?? <String, ParsedTranslation>{};

  final List<String> log = <String>[];
  final bool Function(String filePath) _canParse;
  final String? _locale;
  final Map<String, ParsedTranslation> _translations;

  @override
  ParseAnalysis<bool> analyze(String filePath, String fileContents) {
    final diagnostics = Diagnostics();
    diagnostics.warn('This is a mock failure warning.');
    log.add('canParse($filePath, $fileContents)');
    return _canParse(filePath)
        ? CanParseAnalysis<bool>(diagnostics, true)
        : CannotParseAnalysis(diagnostics);
  }

  @override
  ParsedTranslationBundle parse(
      String filePath, String fileContents, bool hint) {
    log.add('parse($filePath, $fileContents)');
    return ParsedTranslationBundle(
      locale: _locale,
      translations: _translations,
      diagnostics: Diagnostics(),
    );
  }
}
