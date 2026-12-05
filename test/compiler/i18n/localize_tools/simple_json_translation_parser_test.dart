// Ported from angular/packages/localize/tools/test/translate/translation_files/translation_parsers/simple_json_spec.ts

import 'package:ngx_next/src/localize/translations.dart';
import 'package:ngx_next/src/localize/tools/tools.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  describe('SimpleJsonTranslationParser', () {
    describe('analyze()', () {
      it('should return true if the file extension  is `.json` and contains top level `locale` and `translations` properties',
          () {
        final parser = SimpleJsonTranslationParser();
        expect(parser.analyze('/some/file.xlf', '').canParse, isFalse);
        expect(parser.analyze('/some/file.json', '{}').canParse, isFalse);
        expect(
            parser
                .analyze('/some/file.json', '{ "translations" : {} }')
                .canParse,
            isFalse);
        expect(
            parser.analyze('/some/file.json', '{ "locale" : "fr" }').canParse,
            isFalse);
        expect(
          parser
              .analyze(
                  '/some/file.json', '{ "locale" : "fr", "translations" : {}}')
              .canParse,
          isTrue,
        );
      });

      it('should return a success object if the file extension  is `.json` and contains top level `locale` and `translations` properties',
          () {
        final parser = SimpleJsonTranslationParser();
        final analysis = parser.analyze(
            '/some/file.json', '{ "locale" : "fr", "translations" : {}}');
        expect(analysis.canParse, isTrue);
        expect(analysis, isA<CanParseAnalysis<SimpleJsonFile>>());
        expect((analysis as CanParseAnalysis<SimpleJsonFile>).hint,
            isA<Map<String, Object?>>());
      });

      it('should return a failure object if the file is not a valid format',
          () {
        final parser = SimpleJsonTranslationParser();
        expect(
            parser.analyze('/some/file.xlf', ''), isA<CannotParseAnalysis>());
        expect(parser.analyze('/some/file.json', '{}'),
            isA<CannotParseAnalysis>());
        expect(
          parser.analyze('/some/file.json', '{ "translations" : {} }'),
          isA<CannotParseAnalysis>(),
        );
        expect(parser.analyze('/some/file.json', '{ "locale" : "fr" }'),
            isA<CannotParseAnalysis>());
      });

      // Not part of the upstream spec: the diagnostics reported for each failure.
      it('should report why the file cannot be parsed', () {
        final parser = SimpleJsonTranslationParser();
        String warning(String path, String contents) =>
            parser.analyze(path, contents).diagnostics.messages.single.message;
        expect(warning('/some/file.xlf', ''),
            'File does not have .json extension.');
        expect(warning('/some/file.json', '{"locale": "translations"'),
            'File is not valid JSON.');
        expect(warning('/some/file.json', '["locale", "translations"]'),
            'Required "locale" property missing.');
        expect(warning('/some/file.json', '{"locale": 1, "translations": {}}'),
            'The "locale" property is not a string.');
        expect(
            warning('/some/file.json', '{"locale": "fr", "x": "translations"}'),
            'Required "translations" property missing.');
        expect(
            warning('/some/file.json', '{"locale": "fr", "translations": "x"}'),
            'The "translations" is not an object.');
      });
    });

    describe('parse()', () {
      ParsedTranslationBundle doParse(String fileName, String contents) {
        final parser = SimpleJsonTranslationParser();
        final analysis = parser.analyze(fileName, contents);
        if (analysis is! CanParseAnalysis<SimpleJsonFile>) {
          throw StateError('expected contents to be valid');
        }

        return parser.parse(fileName, contents, analysis.hint);
      }

      it('should extract the locale from the JSON contents', () {
        final result =
            doParse('/some/file.json', '{"locale": "en", "translations": {}}');
        expect(result.locale, 'en');
      });

      it('should extract and process the translations from the JSON contents',
          () {
        final result = doParse(
          '/some/file.json',
          '''{
        "locale": "fr",
        "translations": {
          "Hello, {\$ph_1}!": "Bonjour, {\$ph_1}!"
        }
      }''',
        );
        expect(result.translations.keys, ['Hello, {\$ph_1}!']);
        final translation = result.translations['Hello, {\$ph_1}!']!;
        expect(translation.text, 'Bonjour, {\$ph_1}!');
        expect(translation.messageParts.cooked, ['Bonjour, ', '!']);
        expect(translation.messageParts.raw, ['Bonjour, ', '!']);
        expect(translation.placeholderNames, ['ph_1']);
        expect(
          translation,
          isTranslation(makeParsedTranslation(['Bonjour, ', '!'], ['ph_1'])),
        );
      });
    });
  });
}
