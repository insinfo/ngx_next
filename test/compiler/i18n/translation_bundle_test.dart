// Ported from angular/packages/compiler/test/i18n/translation_bundle_spec.ts

import 'package:ngx_next/src/compiler/i18n/i18n_ast.dart' as i18n;
import 'package:ngx_next/src/compiler/i18n/serializers/serializer.dart';
import 'package:ngx_next/src/compiler/i18n/translation_bundle.dart';
import 'package:ngx_next/src/compiler/ml_parser/ast.dart' as html;
import 'package:ngx_next/src/compiler/parse_util.dart';
import 'package:test/test.dart';

import 'i18n_test_helpers.dart';

Matcher _throwsMatching(String pattern) =>
    throwsA(predicate((Object? e) => RegExp(pattern).hasMatch(e.toString()), 'matches /$pattern/'));

class _LogConsole implements I18nConsole {
  final List<String> log = [];

  @override
  void warn(String message) => log.add(message);
}

void main() {
  group('TranslationBundle', () {
    final file = ParseSourceFile('content', 'url');
    final startLocation = ParseLocation(file, 0, 0, 0);
    final endLocation = ParseLocation(file, 0, 0, 7);
    final span = ParseSourceSpan(startLocation, endLocation);
    final srcNode = i18n.Text('src', span);
    // TS passes `null!` spans for translated nodes; Dart spans are non-nullable.
    final noSpan = span;

    test('should translate a plain text', () {
      final msgMap = I18nNodesByMsgId({
        'foo': [i18n.Text('bar', noSpan)]
      });
      final tb = TranslationBundle(msgMap, null, (_) => 'foo');
      final msg = i18n.Message([srcNode], {}, {}, 'm', 'd', 'i');
      expect(serializeHtmlNodes(tb.get(msg)), ['bar']);
    });

    test('should translate html-like plain text', () {
      final msgMap = I18nNodesByMsgId({
        'foo': [i18n.Text('<p>bar</p>', noSpan)]
      });
      final tb = TranslationBundle(msgMap, null, (_) => 'foo');
      final msg = i18n.Message([srcNode], {}, {}, 'm', 'd', 'i');
      final nodes = tb.get(msg);
      expect(nodes.length, 1);
      final textNode = nodes[0];
      expect(textNode is html.Text, true);
      expect((textNode as html.Text).value, '<p>bar</p>');
    });

    test('should translate a message with placeholder', () {
      final msgMap = I18nNodesByMsgId({
        'foo': [i18n.Text('bar', noSpan), i18n.Placeholder('', 'ph1', noSpan)],
      });
      final phMap = {
        'ph1': _createPlaceholder('*phContent*'),
      };
      final tb = TranslationBundle(msgMap, null, (_) => 'foo');
      final msg = i18n.Message([srcNode], phMap, {}, 'm', 'd', 'i');
      expect(serializeHtmlNodes(tb.get(msg)), ['bar*phContent*']);
    });

    test('should translate a message with placeholder referencing messages', () {
      final msgMap = I18nNodesByMsgId({
        'foo': [
          i18n.Text('--', noSpan),
          i18n.Placeholder('', 'ph1', noSpan),
          i18n.Text('++', noSpan),
        ],
        'ref': [i18n.Text('*refMsg*', noSpan)],
      });
      final refMsg = i18n.Message([srcNode], {}, {}, 'm', 'd', 'i');
      final msg = i18n.Message([srcNode], {}, {'ph1': refMsg}, 'm', 'd', 'i');
      var count = 0;
      String digest(i18n.Message _) => (count++ != 0) ? 'ref' : 'foo';
      final tb = TranslationBundle(msgMap, null, digest);

      expect(serializeHtmlNodes(tb.get(msg)), ['--*refMsg*++']);
    });

    test('should use the original message or throw when a translation is not found', () {
      const src =
          '<some-tag>some text{{ some_expression }}</some-tag>{count, plural, =0 {no} few {a <b>few</b>}}';
      final messages = extractTestMessages('<div i18n>$src</div>');

      String digest(i18n.Message _) => 'no matching id';
      // Empty message map -> use source messages in Ignore mode
      var tb = TranslationBundle(
          I18nNodesByMsgId(), null, digest, null, MissingTranslationStrategy.ignore);
      expect(serializeHtmlNodes(tb.get(messages[0])).join(''), src);
      // Empty message map -> use source messages in Warning mode
      tb = TranslationBundle(
          I18nNodesByMsgId(), null, digest, null, MissingTranslationStrategy.warning);
      expect(serializeHtmlNodes(tb.get(messages[0])).join(''), src);
      // Empty message map -> throw in Error mode
      tb = TranslationBundle(
          I18nNodesByMsgId(), null, digest, null, MissingTranslationStrategy.error);
      expect(() => serializeHtmlNodes(tb.get(messages[0])).join(''), throwsA(anything));
    });

    group('errors reporting', () {
      test('should report unknown placeholders', () {
        final msgMap = I18nNodesByMsgId({
          'foo': [i18n.Text('bar', noSpan), i18n.Placeholder('', 'ph1', span)],
        });
        final tb = TranslationBundle(msgMap, null, (_) => 'foo');
        final msg = i18n.Message([srcNode], {}, {}, 'm', 'd', 'i');
        expect(() => tb.get(msg), _throwsMatching('Unknown placeholder'));
      });

      test('should report missing translation', () {
        final tb = TranslationBundle(
            I18nNodesByMsgId(), null, (_) => 'foo', null, MissingTranslationStrategy.error);
        final msg = i18n.Message([srcNode], {}, {}, 'm', 'd', 'i');
        expect(() => tb.get(msg), _throwsMatching('Missing translation for message "foo"'));
      });

      test('should report missing translation with MissingTranslationStrategy.Warning', () {
        final console = _LogConsole();

        final tb = TranslationBundle(I18nNodesByMsgId(), 'en', (_) => 'foo', null,
            MissingTranslationStrategy.warning, console);
        final msg = i18n.Message([srcNode], {}, {}, 'm', 'd', 'i');

        expect(() => tb.get(msg), returnsNormally);
        expect(console.log.length, 1);
        expect(console.log[0],
            matches(RegExp('Missing translation for message "foo" for locale "en"')));
      });

      test('should not report missing translation with MissingTranslationStrategy.Ignore', () {
        final tb = TranslationBundle(
            I18nNodesByMsgId(), null, (_) => 'foo', null, MissingTranslationStrategy.ignore);
        final msg = i18n.Message([srcNode], {}, {}, 'm', 'd', 'i');
        expect(() => tb.get(msg), returnsNormally);
      });

      test('should report missing referenced message', () {
        final msgMap = I18nNodesByMsgId({
          'foo': [i18n.Placeholder('', 'ph1', span)],
        });
        final refMsg = i18n.Message([srcNode], {}, {}, 'm', 'd', 'i');
        final msg = i18n.Message([srcNode], {}, {'ph1': refMsg}, 'm', 'd', 'i');
        var count = 0;
        String digest(i18n.Message _) => (count++ != 0) ? 'ref' : 'foo';
        final tb =
            TranslationBundle(msgMap, null, digest, null, MissingTranslationStrategy.error);
        expect(() => tb.get(msg), _throwsMatching('Missing translation for message "ref"'));
      });

      test('should report invalid translated html', () {
        final msgMap = I18nNodesByMsgId({
          'foo': [i18n.Text('text', noSpan), i18n.Placeholder('', 'ph1', noSpan)],
        });
        final phMap = {
          'ph1': _createPlaceholder('</b>'),
        };
        final tb = TranslationBundle(msgMap, null, (_) => 'foo');
        final msg = i18n.Message([srcNode], phMap, {}, 'm', 'd', 'i');
        expect(() => tb.get(msg), _throwsMatching('Unexpected closing tag "b"'));
      });
    });
  });
}

i18n.MessagePlaceholder _createPlaceholder(String text) {
  final file = ParseSourceFile(text, 'file://test');
  final start = ParseLocation(file, 0, 0, 0);
  final end = ParseLocation(file, text.length, 0, text.length);
  return i18n.MessagePlaceholder(text, ParseSourceSpan(start, end));
}
