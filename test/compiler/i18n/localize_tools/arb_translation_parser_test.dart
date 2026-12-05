// Ported from angular/packages/localize/tools/test/translate/translation_files/translation_parsers/arb_translation_parser_spec.ts

import 'package:ngx_next/src/localize/tools/tools.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  describe('SimpleArbTranslationParser', () {
    describe('analyze()', () {
      it('should return true if the file extension  is `.json` and contains `@@locale` property',
          () {
        final parser = ArbTranslationParser();
        expect(parser.analyze('/some/file.xlf', '').canParse, isFalse);
        expect(parser.analyze('/some/file.json', 'xxx').canParse, isFalse);
        expect(
            parser
                .analyze('/some/file.json', '{ "someKey": "someValue" }')
                .canParse,
            isFalse);
        expect(
          parser
              .analyze('/some/file.json',
                  '{ "@@locale": "en", "someKey": "someValue" }')
              .canParse,
          isTrue,
        );
      });

      // Not part of the upstream spec.
      it('should warn if the file is not valid JSON', () {
        final parser = ArbTranslationParser();
        final analysis = parser.analyze('/some/file.json', '{"@@locale": ');
        expect(analysis.canParse, isFalse);
        expect(analysis.diagnostics.messages.single.message,
            'File is not valid JSON.');
        expect(parser.analyze('/some/file.json', '{"@@locale": 1}').canParse,
            isFalse);
      });
    });

    describe('parse()', () {
      it('should extract the locale from the JSON contents', () {
        final parser = ArbTranslationParser();
        final result = parser.parse('/some/file.json', '{"@@locale": "en"}');
        expect(result.locale, 'en');
      });

      it('should extract and process the translations from the JSON contents',
          () {
        final parser = ArbTranslationParser();
        final result = parser.parse(
          '/some/file.json',
          '''{
        "@@locale": "fr",
        "customId": "Bonjour, {\$ph_1}!",
        "@customId": {
          "type": "text",
          "description": "Some description"
        }
      }''',
        );
        expect(result.translations.keys, ['customId']);
        final translation = result.translations['customId']!;
        expect(translation.text, 'Bonjour, {\$ph_1}!');
        expect(translation.messageParts.cooked, ['Bonjour, ', '!']);
        expect(translation.messageParts.raw, ['Bonjour, ', '!']);
        expect(translation.placeholderNames, ['ph_1']);
      });
    });
  });
}
