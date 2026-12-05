// Ported from angular/packages/compiler/test/ml_parser/html_whitespaces_spec.ts

import 'package:ngx_next/src/compiler/ml_parser/ast.dart' as html;
import 'package:ngx_next/src/compiler/ml_parser/entities.dart';
import 'package:ngx_next/src/compiler/ml_parser/html_parser.dart';
import 'package:ngx_next/src/compiler/ml_parser/html_whitespaces.dart';
import 'package:ngx_next/src/compiler/ml_parser/lexer.dart';
import 'package:test/test.dart';

import 'ast_spec_utils.dart';

void main() {
  group('removeWhitespaces', () {
    List<List<Object?>> parseAndRemoveWS(String template,
        [TokenizeOptions? options]) {
      return humanizeDom(
        removeWhitespaces(
          HtmlParser().parse(template, 'TestComp', options),
          true /* preserveSignificantWhitespace */,
        ),
      );
    }

    test('should remove blank text nodes', () {
      expect(parseAndRemoveWS(' '), []);
      expect(parseAndRemoveWS('\n'), []);
      expect(parseAndRemoveWS('\t'), []);
      expect(parseAndRemoveWS('    \t    \n '), []);
    });

    test('should remove whitespaces (space, tab, new line) between elements',
        () {
      expect(parseAndRemoveWS('<br>  <br>\t<br>\n<br>'), [
        [html.Element, 'br', 0],
        [html.Element, 'br', 0],
        [html.Element, 'br', 0],
        [html.Element, 'br', 0],
      ]);
    });

    test('should remove whitespaces from child text nodes', () {
      expect(parseAndRemoveWS('<div><span> </span></div>'), [
        [html.Element, 'div', 0],
        [html.Element, 'span', 1],
      ]);
    });

    test('should remove whitespaces from the beginning and end of a template',
        () {
      expect(parseAndRemoveWS(' <br>\t'), [
        [html.Element, 'br', 0]
      ]);
    });

    test('should convert &ngsp; to a space and preserve it', () {
      expect(
          parseAndRemoveWS('<div><span>foo</span>&ngsp;<span>bar</span></div>'),
          [
            [html.Element, 'div', 0],
            [html.Element, 'span', 1],
            [
              html.Text,
              'foo',
              2,
              ['foo']
            ],
            [
              html.Text,
              ' ',
              1,
              [''],
              [NGSP_UNICODE, '&ngsp;'],
              ['']
            ],
            [html.Element, 'span', 1],
            [
              html.Text,
              'bar',
              2,
              ['bar']
            ],
          ]);
    });

    test('should replace multiple whitespaces with one space', () {
      expect(parseAndRemoveWS('\n\n\nfoo\t\t\t'), [
        [
          html.Text,
          ' foo ',
          0,
          [' foo ']
        ]
      ]);
      expect(parseAndRemoveWS('   \n foo  \t '), [
        [
          html.Text,
          ' foo ',
          0,
          [' foo ']
        ]
      ]);
    });

    test('should remove whitespace inside of blocks', () {
      final markup = '@if (cond) {<br>  <br>\t<br>\n<br>}';

      expect(parseAndRemoveWS(markup), [
        [html.Block, 'if', 0],
        [html.BlockParameter, 'cond'],
        [html.Element, 'br', 1],
        [html.Element, 'br', 1],
        [html.Element, 'br', 1],
        [html.Element, 'br', 1],
      ]);
    });

    test('should not replace &nbsp;', () {
      expect(parseAndRemoveWS('&nbsp;'), [
        [
          html.Text,
          '\u{A0}',
          0,
          [''],
          ['\u{A0}', '&nbsp;'],
          ['']
        ],
      ]);
    });

    test('should not replace sequences of &nbsp;', () {
      expect(parseAndRemoveWS('&nbsp;&nbsp;foo&nbsp;&nbsp;'), [
        [
          html.Text,
          '\u{A0}\u{A0}foo\u{A0}\u{A0}',
          0,
          [''],
          ['\u{A0}', '&nbsp;'],
          [''],
          ['\u{A0}', '&nbsp;'],
          ['foo'],
          ['\u{A0}', '&nbsp;'],
          [''],
          ['\u{A0}', '&nbsp;'],
          [''],
        ],
      ]);
    });

    test('should not replace single tab and newline with spaces', () {
      expect(parseAndRemoveWS('\nfoo'), [
        [
          html.Text,
          '\nfoo',
          0,
          ['\nfoo']
        ]
      ]);
      expect(parseAndRemoveWS('\tfoo'), [
        [
          html.Text,
          '\tfoo',
          0,
          ['\tfoo']
        ]
      ]);
    });

    test('should preserve single whitespaces between interpolations', () {
      expect(parseAndRemoveWS('{{fooExp}} {{barExp}}'), [
        [
          html.Text,
          '{{fooExp}} {{barExp}}',
          0,
          [''],
          ['{{', 'fooExp', '}}'],
          [' '],
          ['{{', 'barExp', '}}'],
          [''],
        ],
      ]);
      expect(parseAndRemoveWS('{{fooExp}}\t{{barExp}}'), [
        [
          html.Text,
          '{{fooExp}}\t{{barExp}}',
          0,
          [''],
          ['{{', 'fooExp', '}}'],
          ['\t'],
          ['{{', 'barExp', '}}'],
          [''],
        ],
      ]);
      expect(parseAndRemoveWS('{{fooExp}}\n{{barExp}}'), [
        [
          html.Text,
          '{{fooExp}}\n{{barExp}}',
          0,
          [''],
          ['{{', 'fooExp', '}}'],
          ['\n'],
          ['{{', 'barExp', '}}'],
          [''],
        ],
      ]);
    });

    test('should preserve whitespaces around interpolations', () {
      expect(parseAndRemoveWS(' {{exp}} '), [
        [
          html.Text,
          ' {{exp}} ',
          0,
          [' '],
          ['{{', 'exp', '}}'],
          [' ']
        ],
      ]);
    });

    test('should preserve whitespaces around ICU expansions', () {
      expect(
          parseAndRemoveWS('<span> {a, b, =4 {c}} </span>',
              TokenizeOptions(tokenizeExpansionForms: true)),
          [
            [html.Element, 'span', 0],
            [
              html.Text,
              ' ',
              1,
              [' ']
            ],
            [html.Expansion, 'a', 'b', 1],
            [html.ExpansionCase, '=4', 2],
            [
              html.Text,
              ' ',
              1,
              [' ']
            ],
          ]);
    });

    test('should preserve whitespaces inside <pre> elements', () {
      expect(
          parseAndRemoveWS(
              '<pre><strong>foo</strong>\n<strong>bar</strong></pre>'),
          [
            [html.Element, 'pre', 0],
            [html.Element, 'strong', 1],
            [
              html.Text,
              'foo',
              2,
              ['foo']
            ],
            [
              html.Text,
              '\n',
              1,
              ['\n']
            ],
            [html.Element, 'strong', 1],
            [
              html.Text,
              'bar',
              2,
              ['bar']
            ],
          ]);
    });

    test('should skip whitespace trimming in <textarea>', () {
      expect(parseAndRemoveWS('<textarea>foo\n\n  bar</textarea>'), [
        [html.Element, 'textarea', 0],
        [
          html.Text,
          'foo\n\n  bar',
          1,
          ['foo\n\n  bar']
        ],
      ]);
    });

    test(
        'should preserve whitespaces inside elements annotated with $PRESERVE_WS_ATTR_NAME',
        () {
      expect(
          parseAndRemoveWS('<div $PRESERVE_WS_ATTR_NAME><img> <img></div>'), [
        [html.Element, 'div', 0],
        [html.Element, 'img', 1],
        [
          html.Text,
          ' ',
          1,
          [' ']
        ],
        [html.Element, 'img', 1],
      ]);
    });
  });
}
