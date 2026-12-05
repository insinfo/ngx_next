// Golden tests for the `$localize` form of template messages (I18nMetaVisitor + LocalizedMessage),
// against the expected output of Angular's compliance tests:
// angular/packages/compiler-cli/test/compliance/test_cases/r3_view_compiler_i18n/
//
// The expected values are the `$localize` raw strings (split at the substitutions) and the message
// ids of the `MSG_EXTERNAL_<id>` Closure variables (`i18n.Message.id`).

import 'package:ngx_next/src/compiler/i18n/i18n_ast.dart' as i18n;
import 'package:ngx_next/src/compiler/i18n/localize_utils.dart';
import 'package:ngx_next/src/compiler/i18n/meta.dart';
import 'package:ngx_next/src/compiler/i18n/template_extraction.dart';
import 'package:ngx_next/src/compiler/ml_parser/ml_parser.dart' as html;
import 'package:ngx_next/src/compiler/parse_util.dart';
import 'package:ngx_next/src/localize/messages.dart';
import 'package:test/test.dart';

/// Messages of [template] in `$localize` emission order, as (id, raw parts) records.
List<({String id, List<String> raw, List<String> cooked})> localizeMessages(
  String template, {
  bool legacy = false,
  bool preserveWhitespaces = false,
  bool normalizeIcuLineEndings = false,
}) {
  final parsed = html.HtmlParser().parse(
    template,
    'test.ts',
    html.TokenizeOptions(
      tokenizeExpansionForms: true,
      leadingTriviaChars: LEADING_TRIVIA_CHARS,
      i18nNormalizeLineEndingsInICUs: normalizeIcuLineEndings,
    ),
  );
  expect(parsed.errors, isEmpty);
  final meta = runI18nMetaPasses(
    parsed.rootNodes,
    TemplateExtractionOptions(
      enableI18nLegacyMessageIdFormat: legacy,
      preserveWhitespaces: preserveWhitespaces,
    ),
  );
  expect(meta.errors, isEmpty);
  return [
    for (final m in collectLocalizeMessages(meta.nodes))
      () {
        final parts = LocalizedMessage.fromMessage(m).toTemplateStringsArray();
        return (id: m.id, raw: parts.raw, cooked: parts.cooked);
      }(),
  ];
}

const String L = '\u{241F}';

void main() {
  group('localize_legacy_message_ids/legacy_enabled', () {
    const template = """
  <div i18n-title title="Some &amp; attribute"></div>
  <div i18n>Some &amp; message</div>
  <div i18n-title title="Some &amp; {{'interpolated'}} attribute"></div>
  <div i18n>Some &amp; {{'interpolated' }} message</div>
  <div i18n>&amp;</div>
  <div i18n>&amp;&quot;</div>
  <div i18n-title title="&quot;"></div>
  <div i18n-title title="&quot;&quot;"></div>
""";

    test('computes the message ids, legacy ids and \$localize parts', () {
      final byId = {for (final m in localizeMessages(template, legacy: true)) m.id: m.raw};
      expect(byId, {
        '2908931752694090721': [
          ':${L}82ec661067f503a3357ecc159b2128325e9208cd${L}2908931752694090721:Some & attribute',
        ],
        '4700340487900776701': [
          ':${L}10adaf0ad7b8ba40200cd3c0e7c8d0f13280d522${L}4700340487900776701:Some & message',
        ],
        '2334195497629636162': [
          ':${L}57ebd20267116c04cc1dbd7be0b73bf56484f45d${L}2334195497629636162:Some & ',
          ':INTERPOLATION: attribute',
        ],
        '3204054277547499090': [
          ':${L}28d558ca32556f1da67a333e3dada321a97212cd${L}3204054277547499090:Some & ',
          ':INTERPOLATION: message',
        ],
        '2406634758623728945': [
          ':${L}0b3dff7b9382b6217ac97c99f9b04df04381bfdd${L}2406634758623728945:&',
        ],
        '4156372478368653226': [
          ':${L}25b7cbf210e59a931423097cb7f2e1b72991a687${L}4156372478368653226:&"',
        ],
        '2720535395337591908': [
          ':${L}5b30d888e99e7c6cfc6265f89c39b5921805cd2e${L}2720535395337591908:"',
        ],
        '3600934704948217447': [
          ':${L}bdfdbea9161864191756930161fd41b8bc980fde${L}3600934704948217447:""',
        ],
      });
    });

    test('omits the legacy ids when disabled', () {
      final messages = localizeMessages(template);
      expect(messages.map((m) => m.raw.first), contains('Some & attribute'));
      expect(messages.every((m) => !m.raw.first.contains(L)), isTrue);
    });
  });

  group('icu_logic', () {
    test('html_content: ICU sub-message and its associated id', () {
      const template = """
  <div i18n>
    {gender, select, male {male - <b>male</b>} female {female <b>female</b>} other {<div class="other"><i>other</i></div>}}
    <b>Other content</b>
    <div class="other"><i>Another content</i></div>
  </div>
""";
      final messages = localizeMessages(template);
      expect(messages, hasLength(2));
      expect(messages[0].id, '2417296354340576868');
      expect(messages[0].raw, [
        '{VAR_SELECT, select, male {male - {START_BOLD_TEXT}male{CLOSE_BOLD_TEXT}} '
            'female {female {START_BOLD_TEXT}female{CLOSE_BOLD_TEXT}} '
            'other {{START_TAG_DIV}{START_ITALIC_TEXT}other{CLOSE_ITALIC_TEXT}{CLOSE_TAG_DIV}}}',
      ]);
      expect(messages[1].id, '2500076286225379125');
      expect(messages[1].raw, [
        ' ',
        ':ICU@@4731057199984078679: ',
        ':START_BOLD_TEXT:Other content',
        ':CLOSE_BOLD_TEXT:',
        ':START_TAG_DIV:',
        ':START_ITALIC_TEXT:Another content',
        ':CLOSE_ITALIC_TEXT:',
        ':CLOSE_TAG_DIV:',
      ]);
    });

    test('bare_icu: ICUs outside of i18n blocks are messages', () {
      const template = """
  <div>{gender, select, male {male} female {female} other {other}}</div>
  <div *ngIf="visible" title="icu only">
    {age, select, 10 {ten} 20 {twenty} other {other}}
  </div>
  <div *ngIf="available" title="icu and text">
    You have {count, select, 0 {no emails} 1 {one email} other {{{count}} emails}}.
  </div>
""";
      final messages = localizeMessages(template);
      expect(messages.map((m) => m.id), [
        '7842238767399919809',
        '8806993169187953163',
        '1922743304863699161',
      ]);
      expect(messages.map((m) => m.raw.single), [
        '{VAR_SELECT, select, male {male} female {female} other {other}}',
        '{VAR_SELECT, select, 10 {ten} 20 {twenty} other {other}}',
        '{VAR_SELECT, select, 0 {no emails} 1 {one email} other {{INTERPOLATION} emails}}',
      ]);
    });
  });

  test('blocks/conditional: block placeholders', () {
    const template = """
    <div i18n>
      Content:
      @if (count === 0) {
        before<span>zero</span>after
      } @else if (count === 1) {
        before<div>one</div>after
      } @else {
        before<button>otherwise</button>after
      }!

      @if (count === 7) {
        before<span>seven</span>after
      }
    </div>
  """;
    final messages = localizeMessages(template);
    expect(messages, hasLength(1));
    expect(messages[0].id, '4037030454066434177');
    expect(messages[0].raw, [
      ' Content: ',
      ':START_BLOCK_IF: before',
      ':START_TAG_SPAN:zero',
      ':CLOSE_TAG_SPAN:after ',
      ':CLOSE_BLOCK_IF:',
      ':START_BLOCK_ELSE_IF: before',
      ':START_TAG_DIV:one',
      ':CLOSE_TAG_DIV:after ',
      ':CLOSE_BLOCK_ELSE_IF:',
      ':START_BLOCK_ELSE: before',
      ':START_TAG_BUTTON:otherwise',
      ':CLOSE_TAG_BUTTON:after ',
      ':CLOSE_BLOCK_ELSE:! ',
      ':START_BLOCK_IF_1: before',
      ':START_TAG_SPAN:seven',
      ':CLOSE_TAG_SPAN:after ',
      ':CLOSE_BLOCK_IF:',
    ]);
  });

  group('line_ending_normalization (external template with CRLF)', () {
    const template = '<div title="abc\r\ndef" i18n-title i18n>\r\n'
        '  Some Message\r\n'
        '  {\r\n'
        '    value,\r\n'
        '    select,\r\n'
        '    =0 {\r\n'
        '      zero\r\n'
        '    }\r\n'
        '  }</div>';

    test('legacy, normalized', () {
      final messages = localizeMessages(template, legacy: true, normalizeIcuLineEndings: true);
      // Emission order: ICU sub-message, its i18n block, then the element's i18n attributes.
      expect(messages.map((m) => m.id),
          ['2056861121373082280', '6752545234037626269', '7326958852138509669']);
      expect(messages[2].cooked,
          [':${L}4f9ce2c66b187afd9898b25f6336d1eb2be8b5dc${L}7326958852138509669:abc\ndef']);
      expect(messages[0].cooked, [
        ':${L}47e6af99f2e9137a977cf8c7bf39d091d339ae3a${L}2056861121373082280:'
            '{VAR_SELECT, select, =0 {zero\n    }}',
      ]);
      expect(messages[1].cooked, [
        ':${L}23ea0658f9e9f6c61c9e2798fff0f4b11c509fae${L}6752545234037626269: Some Message ',
        ':ICU:',
      ]);
    });

    test('legacy, not normalized', () {
      final messages = localizeMessages(template, legacy: true);
      expect(messages.map((m) => m.id),
          ['2056861121373082280', '6752545234037626269', '7326958852138509669']);
      expect(messages[0].cooked.single,
          startsWith(':${L}ed275132ef4cf80cbcf817e66b74c384e68340b1${L}2056861121373082280:'));
      expect(messages[1].cooked.first,
          ':${L}55d63b098ee4cce61944f086cdd9b60c6bcef20b${L}6752545234037626269: Some Message ');
    });
  });

  group('serializeI18nHead / createCookedRawString', () {
    i18n.Message message(String meaning, String description, String customId,
        [List<String> legacyIds = const []]) {
      final m = i18n.Message(<i18n.Node>[], {}, {}, meaning, description, customId);
      m.legacyIds = legacyIds;
      return m;
    }

    CookedRawString head(i18n.Message meta, String text) => LocalizedMessage(
          meta,
          [LiteralPiece(text, _span())],
          <PlaceholderPiece>[],
        ).serializeI18nHead();

    test('meta block', () {
      expect(head(message('', '', ''), 'abc').cooked, 'abc');
      expect(head(message('m', 'd', 'id'), 'abc').cooked, ':m|d@@id:abc');
      expect(head(message('', 'd', ''), 'abc').cooked, ':d:abc');
      expect(head(message('m', '', ''), 'abc').cooked, ':m|:abc');
      expect(head(message('', '', 'id', ['l1', 'l2']), 'abc').cooked, ':@@id${L}l1${L}l2:abc');
    });

    test('escapes raw strings', () {
      expect(head(message('', '', ''), ':abc').raw, r'\:abc');
      expect(head(message('', '', ''), r'a\b').raw, r'a\\b');
      expect(head(message('', '', ''), r'a`b${c}').raw, r'a\`b$\{c}');
      expect(head(message('m:x', 'd', ''), ':abc').raw, r':m\:x|d::abc');
      expect(head(message('m:x', 'd', ''), ':abc').cooked, ':m:x|d::abc');
    });

    test('raw strings round-trip through parseMetadata', () {
      final h = head(message('meaning', 'desc:ription', 'custom'), 'text');
      final meta = parseMetadata(h.cooked, h.raw);
      expect(meta.text, 'text');
      expect(meta.meaning, 'meaning');
      expect(meta.description, 'desc:ription');
      expect(meta.customId, 'custom');
    });
  });

  group('I18nMetaVisitor', () {
    List<html.Node> parse(String template) => html.HtmlParser()
        .parse(template, 'test.html', const html.TokenizeOptions(tokenizeExpansionForms: true))
        .rootNodes;

    test('parses meaning, description and custom id', () {
      final nodes = parse('<div i18n="meaningA|descA@@idA">Text</div>');
      I18nMetaVisitor().visitAllWithErrors(nodes);
      final m = (nodes[0] as html.Element).i18n! as i18n.Message;
      expect(m.meaning, 'meaningA');
      expect(m.description, 'descA');
      expect(m.customId, 'idA');
      expect(m.id, 'idA');
    });

    test('strips i18n attributes unless keepI18nAttrs', () {
      var nodes = parse('<div i18n i18n-title title="T">Text</div>');
      I18nMetaVisitor().visitAllWithErrors(nodes);
      expect((nodes[0] as html.Element).attrs.map((a) => a.name), ['title']);
      nodes = parse('<div i18n i18n-title title="T">Text</div>');
      I18nMetaVisitor(keepI18nAttrs: true).visitAllWithErrors(nodes);
      expect((nodes[0] as html.Element).attrs.map((a) => a.name), ['i18n', 'i18n-title', 'title']);
    });

    test('reports security sensitive attributes', () {
      final nodes = parse('<a i18n-href href="x" i18n-onclick onclick="y"></a>'
          '<iframe i18n-srcdoc srcdoc="z"></iframe>');
      final result = I18nMetaVisitor().visitAllWithErrors(nodes);
      expect(result.errors.map((e) => e.msg), [
        "Translating attribute 'onclick' is disallowed for security reasons.",
        "Translating attribute 'srcdoc' is disallowed for security reasons.",
      ]);
    });

    test('does not create messages for empty elements and attributes', () {
      final nodes = parse('<div i18n></div><div i18n-title title=""></div>');
      final visitor = I18nMetaVisitor();
      visitor.visitAllWithErrors(nodes);
      expect(visitor.hasI18nMeta, isTrue);
      expect((nodes[0] as html.Element).i18n, isNull);
      expect((nodes[1] as html.Element).attrs.single.i18n, isNull);
    });

    test('names ICU sub-messages', () {
      final nodes = parse('<div i18n>a {n, plural, =0 {zero} other {many}}</div>');
      I18nMetaVisitor().visitAllWithErrors(nodes);
      final root = (nodes[0] as html.Element).i18n! as i18n.Message;
      final sub = root.placeholderToMessage['ICU']!;
      expect((sub.nodes.single as i18n.Icu).name, 'ICU');
      expect(((nodes[0] as html.Element).children[1] as html.Expansion).i18n, same(sub));
    });
  });

  group('parseI18nMeta', () {
    I18nMetaInfo p(String meta) => parseI18nMeta(meta);

    test('parses all the forms', () {
      expect(p('').customId, isNull);
      expect((p('@@id').customId, p('@@id').description, p('@@id').meaning), ('id', '', ''));
      expect((p('desc').customId, p('desc').description, p('desc').meaning), ('', 'desc', ''));
      expect((p('m|d@@id').customId, p('m|d@@id').description, p('m|d@@id').meaning),
          ('id', 'd', 'm'));
      expect((p('  m|d  ').description, p('  m|d  ').meaning), ('d', 'm'));
      expect(p('d@@a|b').customId, 'a|b');
    });
  });
}

ParseSourceSpan _span() {
  final file = ParseSourceFile('', 'test.html');
  final location = ParseLocation(file, 0, 0, 0);
  return ParseSourceSpan(location, location);
}
