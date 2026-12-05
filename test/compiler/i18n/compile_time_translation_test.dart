// Tests of compile-time translation (lib/src/compiler/i18n/compile_time_translation.dart).

import 'package:ngx_next/src/compiler/i18n/compile_time_translation.dart';
import 'package:ngx_next/src/compiler/i18n/i18n_ast.dart' as i18n;
import 'package:ngx_next/src/compiler/i18n/template_extraction.dart';
import 'package:ngx_next/src/compiler/ml_parser/ml_parser.dart' as html;
import 'package:ngx_next/src/localize/messages.dart';
import 'package:ngx_next/src/localize/tools/diagnostics.dart';
import 'package:ngx_next/src/localize/translations.dart';
import 'package:test/test.dart';

List<i18n.Message> messagesOf(String template) {
  final parsed = html.HtmlParser().parse(
      template, 'app.html', const html.TokenizeOptions(tokenizeExpansionForms: true));
  final meta = runI18nMetaPasses(
      parsed.rootNodes, const TemplateExtractionOptions(enableI18nLegacyMessageIdFormat: false));
  return collectLocalizeMessages(meta.nodes);
}

void main() {
  const template = '<p i18n="@@greet">Hello <b>{{ name }}</b>, you have {{ count }} items</p>';

  test('translates and reorders placeholders', () {
    final message = messagesOf(template).single;
    final translator = CompileTimeTranslator({
      'greet': parseTranslation(
          r'Vous avez {$INTERPOLATION_1} articles, {$START_BOLD_TEXT}{$INTERPOLATION}{$CLOSE_BOLD_TEXT}'),
    }, locale: 'fr');
    final translated = translator.translateMessage<String>(message, (ph) => '<${ph.text}>');
    expect(translated.messageParts, ['Vous avez ', ' articles, ', '', '', '']);
    expect(translated.substitutions,
        ['<INTERPOLATION_1>', '<START_BOLD_TEXT>', '<INTERPOLATION>', '<CLOSE_BOLD_TEXT>']);
    expect(translator.diagnostics.messages, isEmpty);
  });

  test('a fully static translation has a static text', () {
    final message = messagesOf('<h1 i18n>Hello</h1>').single;
    final translator = CompileTimeTranslator({
      computeMsgId('Hello'): parseTranslation('Bonjour'),
    });
    final translated = translator.translateMessage<String>(message, (ph) => ph.text);
    expect(translated.staticText, 'Bonjour');
  });

  test('missing translations are reported and fall back to the source (meta stripped)', () {
    final message = messagesOf(template).single;
    final translator =
        CompileTimeTranslator({}, missingTranslation: DiagnosticHandlingStrategy.warning);
    final translated = translator.translateMessage<String>(message, (ph) => ph.text);
    expect(translated.messageParts, ['Hello ', '', '', ', you have ', ' items']);
    expect(translated.substitutions,
        ['START_BOLD_TEXT', 'INTERPOLATION', 'CLOSE_BOLD_TEXT', 'INTERPOLATION_1']);
    expect(translator.diagnostics.messages.single.type, DiagnosticType.warning);
    expect(translator.diagnostics.messages.single.message, startsWith('No translation found for "greet"'));
  });

  test('placeholder mismatches are errors', () {
    final message = messagesOf(template).single;
    final translator = CompileTimeTranslator({'greet': parseTranslation(r'{$UNKNOWN}')});
    final translated = translator.translateMessage<String>(message, (ph) => ph.text);
    expect(translated.messageParts.first, ':@@greet:Hello ');
    expect(translator.diagnostics.hasErrors, isTrue);
  });

  test('legacy ids match translations of legacy files', () {
    final parsed = html.HtmlParser().parse(
        '<h1 i18n>Hello</h1>', 'app.html', const html.TokenizeOptions(tokenizeExpansionForms: true));
    final meta = runI18nMetaPasses(parsed.rootNodes, const TemplateExtractionOptions());
    final message = collectLocalizeMessages(meta.nodes).single;
    final sha1Id = message.legacyIds.first;
    expect(sha1Id, hasLength(40));
    final translator = CompileTimeTranslator({sha1Id: parseTranslation('Bonjour')});
    expect(translator.translateMessage<String>(message, (ph) => ph.text).staticText, 'Bonjour');
  });

  test('loads XLIFF 2.0 and JSON translation files', () {
    final files = {
      '/t/messages.fr.xlf': '''<?xml version="1.0" encoding="UTF-8" ?>
<xliff version="2.0" xmlns="urn:oasis:names:tc:xliff:document:2.0" srcLang="en" trgLang="fr">
  <file original="ng.template" id="ngi18n">
    <unit id="greet">
      <segment>
        <source>Hello</source>
        <target>Bonjour <ph id="0" equiv="INTERPOLATION" disp="{{ name }}"/></target>
      </segment>
    </unit>
  </file>
</xliff>
''',
      '/t/messages.de.json': '{"locale": "de", "translations": {"greet": "Hallo {\$INTERPOLATION}"}}',
    };
    final bundles = loadTranslationBundles(
      [
        ['/t/messages.fr.xlf'],
        ['/t/messages.de.json'],
      ],
      readFile: (path) => files[path]!,
    );
    expect(bundles.map((b) => b.locale), ['fr', 'de']);
    final fr = CompileTimeTranslator.forBundle(bundles[0]);
    final translated = fr.translate<String>(
      const TemplateStringsArray([':@@greet:Hello ', ':INTERPOLATION:'], [':@@greet:Hello ', ':INTERPOLATION:']),
      ['name'],
    );
    expect(translated.messageParts, ['Bonjour ', '']);
    expect(translated.substitutions, ['name']);
    expect(fr.locale, 'fr');
    expect(bundles[1].translations['greet']!.text, r'Hallo {$INTERPOLATION}');
  });
}
