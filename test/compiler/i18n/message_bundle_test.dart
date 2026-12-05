// Ported from angular/packages/compiler/test/i18n/message_bundle_spec.ts

import 'package:ngx_next/src/compiler/i18n/digest.dart';
import 'package:ngx_next/src/compiler/i18n/i18n_ast.dart' as i18n;
import 'package:ngx_next/src/compiler/i18n/message_bundle.dart';
import 'package:ngx_next/src/compiler/i18n/serializers/serializer.dart';
import 'package:ngx_next/src/compiler/ml_parser/html_parser.dart';
import 'package:test/test.dart';

void main() {
  group('MessageBundle', () {
    group('Messages', () {
      late MessageBundle messages;

      setUp(() {
        messages = MessageBundle(HtmlParser(), [], {});
      });

      test('should extract the message to the catalog', () {
        messages.updateFromTemplate('<p i18n="m|d">Translate Me</p>', 'url');
        expect(_humanizeMessages(messages), ['Translate Me (m|d)']);
      });

      test('should extract and dedup messages', () {
        messages.updateFromTemplate(
          '<p i18n="m|d@@1">Translate Me</p><p i18n="@@2">Translate Me</p><p i18n="@@2">Translate Me</p>',
          'url',
        );
        expect(_humanizeMessages(messages), ['Translate Me (m|d)', 'Translate Me (|)']);
      });

      // ngx addition: message ids are listed in JS `Object.keys` order.
      test('should list array-index ids first, in ascending order', () {
        messages.updateFromTemplate(
          '<p i18n="@@b">B</p><p i18n="@@10">Ten</p><p i18n="@@2">Two</p>',
          'url',
        );
        expect(_humanizeMessages(messages), ['Two (|)', 'Ten (|)', 'B (|)']);
      });
    });
  });
}

class _TestSerializer extends Serializer {
  @override
  String write(List<i18n.Message> messages, String? locale) => messages
      // TS interpolates the `serializeNodes()` array, i.e. joins it with ','.
      .map((msg) => '${serializeNodes(msg.nodes).join(',')} (${msg.meaning}|${msg.description})')
      .join('//');

  @override
  LoadResult load(String content, String url) => LoadResult(null, I18nNodesByMsgId());

  @override
  String digest(i18n.Message message) => message.id.isNotEmpty ? message.id : 'default';
}

List<String> _humanizeMessages(MessageBundle catalog) =>
    catalog.write(_TestSerializer()).split('//');
