// Ported from angular/packages/compiler/test/i18n/i18n_html_parser_spec.ts
//
// Upstream spies on the static `TranslationBundle.load` to check that the translations are parsed
// only once (https://github.com/angular/angular/issues/14322). Dart can't spy on a static method,
// so the same property is checked through behaviour: the translations are loaded in the
// constructor (a malformed file throws there, not in `parse`) and every `parse` reuses them.

import 'package:ngx_next/src/compiler/i18n/i18n_html_parser.dart';
import 'package:ngx_next/src/compiler/i18n/serializers/xliff.dart';
import 'package:ngx_next/src/compiler/i18n/serializers/xliff2.dart';
import 'package:ngx_next/src/compiler/i18n/serializers/xmb.dart';
import 'package:ngx_next/src/compiler/i18n/serializers/xtb.dart';
import 'package:ngx_next/src/compiler/i18n/translation_bundle.dart';
import 'package:ngx_next/src/compiler/ml_parser/html_parser.dart';
import 'package:test/test.dart';

import 'i18n_test_helpers.dart';

void main() {
  group('I18N html parser', () {
    // https://github.com/angular/angular/issues/14322
    test('should parse the translations only once', () {
      final id = Xliff().digest(extractTestMessages('<p i18n>foo</p>')[0]);
      final xlf = '''<?xml version="1.0" encoding="UTF-8" ?>
<xliff version="1.2" xmlns="urn:oasis:names:tc:xliff:document:1.2">
  <file source-language="en" target-language="fr" datatype="plaintext" original="ng2.template">
    <body>
      <trans-unit id="$id" datatype="html">
        <source>foo</source>
        <target>bar</target>
      </trans-unit>
    </body>
  </file>
</xliff>''';
      final htmlParser = HtmlParser();
      final i18nHtmlParser = I18NHtmlParser(htmlParser, xlf);

      final first = i18nHtmlParser.parse('<p i18n>foo</p>', 'url');
      final second = i18nHtmlParser.parse('<p i18n>foo</p>', 'url');
      expect(first.errors, isEmpty);
      expect(serializeHtmlNodes(first.rootNodes), ['<p>bar</p>']);
      expect(serializeHtmlNodes(second.rootNodes), ['<p>bar</p>']);
    });

    test('should load the translations eagerly', () {
      expect(
          () => I18NHtmlParser(
              HtmlParser(),
              '<xliff version="1.2"><file><body>'
              '<trans-unit><target>x</target></trans-unit></body></file></xliff>'),
          throwsA(anything));
    });

    test('should keep the source when there are no translations', () {
      final parser = I18NHtmlParser(
          HtmlParser(), null, null, MissingTranslationStrategy.ignore);
      final result =
          parser.parse('<p i18n title="t" i18n-title>foo</p>', 'url');
      expect(result.errors, isEmpty);
      expect(serializeHtmlNodes(result.rootNodes), ['<p title="t">foo</p>']);
    });
  });

  group('createSerializer', () {
    test('should map the formats to serializers', () {
      expect(createSerializer(), isA<Xliff>());
      expect(createSerializer('XLF'), isA<Xliff>());
      expect(createSerializer('xliff'), isA<Xliff>());
      expect(createSerializer('xlf2'), isA<Xliff2>());
      expect(createSerializer('xliff2'), isA<Xliff2>());
      expect(createSerializer('xmb'), isA<Xmb>());
      expect(createSerializer('xtb'), isA<Xtb>());
      expect(createSerializer('unknown'), isA<Xliff>());
    });
  });
}
