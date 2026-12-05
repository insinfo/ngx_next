// Extra (non-ported) checks for the public barrel, the XML parser and
// Dart-specific API adaptations of the ml_parser port.

import 'package:ngx_next/src/compiler/ml_parser/ml_parser.dart' as html;
import 'package:ngx_next/src/compiler/parse_util.dart';
import 'package:test/test.dart';

import 'ast_spec_utils.dart';

void main() {
  group('barrel', () {
    test('parses a template with blocks, @let, ICU and interpolation', () {
      final result = html.HtmlParser().parse(
        '@let total = a + b;'
            '@if (cond) {<span title="{{x}}">{{ total }}</span>} @else {none}'
            '<p>{count, plural, =0 {none} other {many}}</p>',
        'url',
        const html.TokenizeOptions(tokenizeExpansionForms: true),
      );
      expect(humanizeDom(result), [
        [html.LetDeclaration, 'total', 'a + b'],
        [html.Block, 'if', 0],
        [html.BlockParameter, 'cond'],
        [html.Element, 'span', 1],
        [
          html.Attribute,
          'title',
          '{{x}}',
          [''],
          ['{{', 'x', '}}'],
          ['']
        ],
        [
          html.Text,
          '{{ total }}',
          2,
          [''],
          ['{{', ' total ', '}}'],
          ['']
        ],
        [
          html.Text,
          ' ',
          0,
          [' ']
        ],
        [html.Block, 'else', 0],
        [
          html.Text,
          'none',
          1,
          ['none']
        ],
        [html.Element, 'p', 0],
        [html.Expansion, 'count', 'plural', 1],
        [html.ExpansionCase, '=0', 2],
        [html.ExpansionCase, 'other', 2],
      ]);
    });

    test('tag definitions', () {
      expect(html.getHtmlTagDefinition('br').isVoid, isTrue);
      expect(html.getHtmlTagDefinition('BR').isVoid, isTrue);
      expect(html.getHtmlTagDefinition('textarea').getContentType(),
          html.TagContentType.ESCAPABLE_RAW_TEXT);
      expect(html.getHtmlTagDefinition('title').getContentType('svg'),
          html.TagContentType.PARSABLE_DATA);
      expect(html.getHtmlTagDefinition('title').getContentType(),
          html.TagContentType.ESCAPABLE_RAW_TEXT);
      expect(html.getHtmlTagDefinition('p').isClosedByChild('DIV'), isTrue);
      // Known DOM elements cannot self close, unknown (custom) ones can.
      expect(html.getHtmlTagDefinition('div').canSelfClose, isFalse);
      expect(html.getHtmlTagDefinition('my-cmp').canSelfClose, isTrue);
    });

    test('splitNsName / mergeNsAndName', () {
      expect(html.splitNsName(':svg:rect'), (('svg', 'rect')));
      expect(html.splitNsName('div'), ((null, 'div')));
      expect(() => html.splitNsName(':svg'), throwsStateError);
      expect(html.mergeNsAndName('svg', 'rect'), ':svg:rect');
      expect(html.mergeNsAndName(null, 'rect'), 'rect');
      expect(html.isNgTemplate(':svg:ng-template'), isTrue);
    });

    test('NAMED_ENTITIES stores astral characters as surrogate pairs', () {
      expect(html.NAMED_ENTITIES['Afr'], '\u{1D504}');
      expect(html.NAMED_ENTITIES['Afr']!.length, 2);
      expect(html.NAMED_ENTITIES['ngsp'], html.NGSP_UNICODE);
      expect(html.NAMED_ENTITIES.length, 2126);
    });

    test('closing an element replaces (not mutates) its sourceSpan', () {
      final result = html.HtmlParser().parse('<div>a</div>', 'url');
      final div = result.rootNodes.single as html.Element;
      expect(div.sourceSpan.toString(), '<div>a</div>');
      expect(div.startSourceSpan.toString(), '<div>');
      expect(div.endSourceSpan.toString(), '</div>');
    });

    test('errors are ParseError / TreeError with spans', () {
      // Note: the `</div>` pops the (unclosed) `@if` block too, as in TS.
      final result = html.HtmlParser().parse('<div>@if (a) {</div>', 'url');
      expect(result.errors.map((e) => e.msg).toList(), [
        'Unexpected closing tag "div". It may happen when the tag has already been closed by another tag. For more info see https://www.w3.org/TR/html5/syntax.html#closing-elements-that-have-implied-end-tags',
      ]);
      expect(result.errors.first, isA<html.TreeError>());
      expect(result.errors.first, isA<ParseError>());
      expect(humanizeLineColumn(result.errors.first.span.start), '0:14');
    });
  });

  group('XmlParser', () {
    test('parses self-closing elements and namespaces', () {
      final result = html.XmlParser().parse(
          '<root xmlns:x="u"><x:item a="1"/><item>t</item></root>', 'url');
      expect(humanizeDom(result), [
        [html.Element, 'root', 0],
        [
          html.Attribute,
          ':xmlns:x',
          'u',
          ['u']
        ],
        [html.Element, ':x:item', 1, '#selfClosing'],
        [
          html.Attribute,
          'a',
          '1',
          ['1']
        ],
        [html.Element, 'item', 1],
        [
          html.Text,
          't',
          2,
          ['t']
        ],
      ]);
    });

    test('does not tokenize blocks or @let', () {
      final result =
          html.XmlParser().parse('<a>@if (x) {y} @let z = 1;</a>', 'url');
      expect(humanizeDom(result), [
        [html.Element, 'a', 0],
        [
          html.Text,
          '@if (x) {y} @let z = 1;',
          1,
          ['@if (x) {y} @let z = 1;']
        ],
      ]);
    });
  });

  group('removeWhitespaces (not preserving significant whitespace)', () {
    test('trims leading/trailing whitespace of text nodes', () {
      final result = html.removeWhitespaces(
          html.HtmlParser().parse('<div>\n  hello   world \n</div>', 'url'),
          false);
      expect(humanizeDom(result), [
        [html.Element, 'div', 0],
        [
          html.Text,
          'hello world',
          1,
          ['hello world']
        ],
      ]);
    });

    test('keeps &ngsp; as a space', () {
      final result = html.removeWhitespaces(
          html.HtmlParser().parse('<a>x</a>&ngsp;<a>y</a>', 'url'), true);
      final text = result.rootNodes[1] as html.Text;
      expect(text.value, ' ');
    });
  });
}
