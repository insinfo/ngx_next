// Ported from angular/packages/compiler/test/ml_parser/html_parser_spec.ts
//
// Mechanically converted from the TypeScript spec; a few cases were adapted
// by hand (visitor tests, `<any>` casts, destructuring).

import 'package:ngx_next/src/compiler/ml_parser/ast.dart' as html;
import 'package:ngx_next/src/compiler/ml_parser/html_parser.dart';
import 'package:ngx_next/src/compiler/ml_parser/lexer.dart';
import 'package:ngx_next/src/compiler/ml_parser/parser.dart';
import 'package:ngx_next/src/compiler/parse_util.dart';
import 'package:test/test.dart';

import 'ast_spec_utils.dart';

void main() {
  group('HtmlParser', () {
    late HtmlParser parser;

    setUp(() {
      parser = HtmlParser();
    });

    group('parse', () {
      group('text nodes', () {
        test('should parse root level text nodes', () {
          expect(humanizeDom(parser.parse('a', 'TestComp')), [
            [
              html.Text,
              'a',
              0,
              ['a']
            ]
          ]);
        });

        test('should parse text nodes inside regular elements', () {
          expect(humanizeDom(parser.parse('<div>a</div>', 'TestComp')), [
            [html.Element, 'div', 0],
            [
              html.Text,
              'a',
              1,
              ['a']
            ],
          ]);
        });

        test('should parse text nodes inside <ng-template> elements', () {
          expect(
              humanizeDom(
                  parser.parse('<ng-template>a</ng-template>', 'TestComp')),
              [
                [html.Element, 'ng-template', 0],
                [
                  html.Text,
                  'a',
                  1,
                  ['a']
                ],
              ]);
        });

        test('should parse CDATA', () {
          expect(humanizeDom(parser.parse('<![CDATA[text]]>', 'TestComp')), [
            [
              html.Text,
              'text',
              0,
              ['text']
            ],
          ]);
        });

        test('should parse text nodes with HTML entities (5+ hex digits)', () {
          // Test with 🛈 (U+1F6C8 - Circled Information Source)
          expect(
              humanizeDom(parser.parse('<div>&#x1F6C8;</div>', 'TestComp')), [
            [html.Element, 'div', 0],
            [
              html.Text,
              '\u{1F6C8}',
              1,
              [''],
              ['\u{1F6C8}', '&#x1F6C8;'],
              ['']
            ],
          ]);
        });

        test('should parse text nodes with decimal HTML entities (5+ digits)',
            () {
          // Test with 🛈 (U+1F6C8 - Circled Information Source) as decimal 128712
          expect(
              humanizeDom(parser.parse('<div>&#128712;</div>', 'TestComp')), [
            [html.Element, 'div', 0],
            [
              html.Text,
              '\u{1F6C8}',
              1,
              [''],
              ['\u{1F6C8}', '&#128712;'],
              ['']
            ],
          ]);
        });

        test('should parse named HTML entities containing digits', () {
          expect(humanizeDom(parser.parse('<div>&sup1;</div>', 'TestComp')), [
            [html.Element, 'div', 0],
            [
              html.Text,
              '\u{B9}',
              1,
              [''],
              ['\u{B9}', '&sup1;'],
              ['']
            ],
          ]);
          expect(humanizeDom(parser.parse('<div>&frac12;</div>', 'TestComp')), [
            [html.Element, 'div', 0],
            [
              html.Text,
              '\u{BD}',
              1,
              [''],
              ['\u{BD}', '&frac12;'],
              ['']
            ],
          ]);
        });

        test('should normalize line endings within CDATA', () {
          final parsed =
              parser.parse('<![CDATA[ line 1 \r\n line 2 ]]>', 'TestComp');
          expect(humanizeDom(parsed), [
            [
              html.Text,
              ' line 1 \n line 2 ',
              0,
              [' line 1 \n line 2 ']
            ],
          ]);
          expect(parsed.errors, []);
        });
      });

      group('elements', () {
        test('should parse root level elements', () {
          expect(humanizeDom(parser.parse('<div></div>', 'TestComp')), [
            [html.Element, 'div', 0],
          ]);
        });

        test('should parse elements inside of regular elements', () {
          expect(
              humanizeDom(parser.parse('<div><span></span></div>', 'TestComp')),
              [
                [html.Element, 'div', 0],
                [html.Element, 'span', 1],
              ]);
        });

        test('should parse elements inside  <ng-template> elements', () {
          expect(
              humanizeDom(parser.parse(
                  '<ng-template><span></span></ng-template>', 'TestComp')),
              [
                [html.Element, 'ng-template', 0],
                [html.Element, 'span', 1],
              ]);
        });

        test('should support void elements', () {
          expect(
              humanizeDom(parser.parse(
                  '<link rel="author license" href="/about">', 'TestComp')),
              [
                [html.Element, 'link', 0],
                [
                  html.Attribute,
                  'rel',
                  'author license',
                  ['author license']
                ],
                [
                  html.Attribute,
                  'href',
                  '/about',
                  ['/about']
                ],
              ]);
        });

        test('should indicate whether an element is void', () {
          final nodes = parser
              .parse('<input><div></div>', 'TestComp')
              .rootNodes
              .cast<html.Element>();
          expect(nodes[0].name, 'input');
          expect(nodes[0].isVoid, true);
          expect(nodes[1].name, 'div');
          expect(nodes[1].isVoid, false);
        });

        test('should not error on void elements from HTML5 spec', () {
          // https://html.spec.whatwg.org/multipage/syntax.html#syntax-elements without:
          // <base> - it can be present in head only
          // <meta> - it can be present in head only
          // <command> - obsolete
          // <keygen> - obsolete
          [
            '<map><area></map>',
            '<div><br></div>',
            '<colgroup><col></colgroup>',
            '<div><embed></div>',
            '<div><hr></div>',
            '<div><img></div>',
            '<div><input></div>',
            '<object><param>/<object>',
            '<audio><source></audio>',
            '<audio><track></audio>',
            '<p><wbr></p>',
          ].forEach((html) {
            expect(parser.parse(html, 'TestComp').errors, []);
          });
        });

        test('should close void elements on text nodes', () {
          expect(
              humanizeDom(parser.parse('<p>before<br>after</p>', 'TestComp')), [
            [html.Element, 'p', 0],
            [
              html.Text,
              'before',
              1,
              ['before']
            ],
            [html.Element, 'br', 1],
            [
              html.Text,
              'after',
              1,
              ['after']
            ],
          ]);
        });

        test('should support optional end tags', () {
          expect(humanizeDom(parser.parse('<div><p>1<p>2</div>', 'TestComp')), [
            [html.Element, 'div', 0],
            [html.Element, 'p', 1],
            [
              html.Text,
              '1',
              2,
              ['1']
            ],
            [html.Element, 'p', 1],
            [
              html.Text,
              '2',
              2,
              ['2']
            ],
          ]);
        });

        test('should support nested elements', () {
          expect(
              humanizeDom(parser.parse(
                  '<ul><li><ul><li></li></ul></li></ul>', 'TestComp')),
              [
                [html.Element, 'ul', 0],
                [html.Element, 'li', 1],
                [html.Element, 'ul', 2],
                [html.Element, 'li', 3],
              ]);
        });

        /**
       * Certain elements (like <tr> or <col>) require parent elements of a certain type (ex. <tr>
       * can only be inside <tbody> / <thead>). The Angular HTML parser doesn't validate those
       * HTML compliancy rules as "problematic" elements can be projected - in such case HTML (as
       * written in an Angular template) might be "invalid" (spec-wise) but the resulting DOM will
       * still be correct.
       */
        test('should not wraps elements in a required parent', () {
          expect(
              humanizeDom(parser.parse('<div><tr></tr></div>', 'TestComp')), [
            [html.Element, 'div', 0],
            [html.Element, 'tr', 1],
          ]);
        });

        test('should support explicit namespace', () {
          expect(
              humanizeDom(parser.parse('<myns:div></myns:div>', 'TestComp')), [
            [html.Element, ':myns:div', 0],
          ]);
        });

        test('should support implicit namespace', () {
          expect(humanizeDom(parser.parse('<svg></svg>', 'TestComp')), [
            [html.Element, ':svg:svg', 0],
          ]);
        });

        test('should propagate the namespace', () {
          expect(
              humanizeDom(
                  parser.parse('<myns:div><p></p></myns:div>', 'TestComp')),
              [
                [html.Element, ':myns:div', 0],
                [html.Element, ':myns:p', 1],
              ]);
        });

        test('should match closing tags case sensitive', () {
          final errors = parser.parse('<DiV><P></p></dIv>', 'TestComp').errors;
          expect(errors.length, 2);
          expect(humanizeErrors(errors), [
            [
              'p',
              'Unexpected closing tag "p". It may happen when the tag has already been closed by another tag. For more info see https://www.w3.org/TR/html5/syntax.html#closing-elements-that-have-implied-end-tags',
              '0:8',
            ],
            [
              'dIv',
              'Unexpected closing tag "dIv". It may happen when the tag has already been closed by another tag. For more info see https://www.w3.org/TR/html5/syntax.html#closing-elements-that-have-implied-end-tags',
              '0:12',
            ],
          ]);
        });

        test('should support self closing void elements', () {
          expect(humanizeDom(parser.parse('<input />', 'TestComp')), [
            [html.Element, 'input', 0, '#selfClosing'],
          ]);
        });

        test('should support self closing foreign elements', () {
          expect(humanizeDom(parser.parse('<math />', 'TestComp')), [
            [html.Element, ':math:math', 0, '#selfClosing'],
          ]);
        });

        test('should ignore LF immediately after textarea, pre and listing',
            () {
          expect(
              humanizeDom(
                parser.parse(
                  '<p>\n</p><textarea>\n</textarea><pre>\n\n</pre><listing>\n\n</listing>',
                  'TestComp',
                ),
              ),
              [
                [html.Element, 'p', 0],
                [
                  html.Text,
                  '\n',
                  1,
                  ['\n']
                ],
                [html.Element, 'textarea', 0],
                [html.Element, 'pre', 0],
                [
                  html.Text,
                  '\n',
                  1,
                  ['\n']
                ],
                [html.Element, 'listing', 0],
                [
                  html.Text,
                  '\n',
                  1,
                  ['\n']
                ],
              ]);
        });

        test('should normalize line endings in text', () {
          late ParseTreeResult parsed;
          parsed =
              parser.parse('<title> line 1 \r\n line 2 </title>', 'TestComp');
          expect(humanizeDom(parsed), [
            [html.Element, 'title', 0],
            [
              html.Text,
              ' line 1 \n line 2 ',
              1,
              [' line 1 \n line 2 ']
            ],
          ]);
          expect(parsed.errors, []);

          parsed =
              parser.parse('<script> line 1 \r\n line 2 </script>', 'TestComp');
          expect(humanizeDom(parsed), [
            [html.Element, 'script', 0],
            [
              html.Text,
              ' line 1 \n line 2 ',
              1,
              [' line 1 \n line 2 ']
            ],
          ]);
          expect(parsed.errors, []);

          parsed = parser.parse('<div> line 1 \r\n line 2 </div>', 'TestComp');
          expect(humanizeDom(parsed), [
            [html.Element, 'div', 0],
            [
              html.Text,
              ' line 1 \n line 2 ',
              1,
              [' line 1 \n line 2 ']
            ],
          ]);
          expect(parsed.errors, []);

          parsed =
              parser.parse('<span> line 1 \r\n line 2 </span>', 'TestComp');
          expect(humanizeDom(parsed), [
            [html.Element, 'span', 0],
            [
              html.Text,
              ' line 1 \n line 2 ',
              1,
              [' line 1 \n line 2 ']
            ],
          ]);
          expect(parsed.errors, []);
        });

        test('should parse element with JavaScript keyword tag name', () {
          expect(
              humanizeDom(
                  parser.parse('<constructor></constructor>', 'TestComp')),
              [
                [html.Element, 'constructor', 0],
              ]);
        });
      });

      group('attributes', () {
        test('should parse attributes on regular elements case sensitive', () {
          expect(
              humanizeDom(
                  parser.parse('<div kEy="v" key2=v2></div>', 'TestComp')),
              [
                [html.Element, 'div', 0],
                [
                  html.Attribute,
                  'kEy',
                  'v',
                  ['v']
                ],
                [
                  html.Attribute,
                  'key2',
                  'v2',
                  ['v2']
                ],
              ]);
        });

        test('should parse attributes containing interpolation', () {
          expect(
              humanizeDom(
                  parser.parse('<div foo="1{{message}}2"></div>', 'TestComp')),
              [
                [html.Element, 'div', 0],
                [
                  html.Attribute,
                  'foo',
                  '1{{message}}2',
                  ['1'],
                  ['{{', 'message', '}}'],
                  ['2']
                ],
              ]);
        });

        test('should parse attributes containing unquoted interpolation', () {
          expect(
              humanizeDom(
                  parser.parse('<div foo={{message}}></div>', 'TestComp')),
              [
                [html.Element, 'div', 0],
                [
                  html.Attribute,
                  'foo',
                  '{{message}}',
                  [''],
                  ['{{', 'message', '}}'],
                  ['']
                ],
              ]);
        });

        test('should parse bound inputs with expressions containing newlines',
            () {
          expect(
              humanizeDom(
                parser.parse(
                  '<app-component\n                        [attr]="[\n                        {text: \'some text\',url:\'//www.google.com\'},\n                        {text:\'other text\',url:\'//www.google.com\'}]">' +
                      '</app-component>',
                  'TestComp',
                ),
              ),
              [
                [html.Element, 'app-component', 0],
                [
                  html.Attribute,
                  '[attr]',
                  '[\n                        {text: \'some text\',url:\'//www.google.com\'},\n                        {text:\'other text\',url:\'//www.google.com\'}]',
                  [
                    '[\n                        {text: \'some text\',url:\'//www.google.com\'},\n                        {text:\'other text\',url:\'//www.google.com\'}]',
                  ],
                ],
              ]);
        });

        test('should parse attributes containing encoded entities', () {
          expect(
              humanizeDom(parser.parse('<div foo="&amp;"></div>', 'TestComp')),
              [
                [html.Element, 'div', 0],
                [
                  html.Attribute,
                  'foo',
                  '&',
                  [''],
                  ['&', '&amp;'],
                  ['']
                ],
              ]);
        });

        test(
            'should parse attributes containing encoded entities (5+ hex digits)',
            () {
          // Test with 🛈 (U+1F6C8 - Circled Information Source)
          expect(
              humanizeDom(
                  parser.parse('<div foo="&#x1F6C8;"></div>', 'TestComp')),
              [
                [html.Element, 'div', 0],
                [
                  html.Attribute,
                  'foo',
                  '\u{1F6C8}',
                  [''],
                  ['\u{1F6C8}', '&#x1F6C8;'],
                  ['']
                ],
              ]);
        });

        test(
            'should parse attributes containing encoded decimal entities (5+ digits)',
            () {
          // Test with 🛈 (U+1F6C8 - Circled Information Source) as decimal 128712
          expect(
              humanizeDom(
                  parser.parse('<div foo="&#128712;"></div>', 'TestComp')),
              [
                [html.Element, 'div', 0],
                [
                  html.Attribute,
                  'foo',
                  '\u{1F6C8}',
                  [''],
                  ['\u{1F6C8}', '&#128712;'],
                  ['']
                ],
              ]);
        });

        test('should decode HTML entities in interpolated attributes', () {
          // Note that the detail of decoding corner-cases is tested in the
          // "should decode HTML entities in interpolations" spec.
          expect(
              humanizeDomSourceSpans(
                  parser.parse('<div foo="{{&amp;}}"></div>', 'TestComp')),
              [
                [
                  html.Element,
                  'div',
                  0,
                  '<div foo="{{&amp;}}"></div>',
                  '<div foo="{{&amp;}}">',
                  '</div>',
                ],
                [
                  html.Attribute,
                  'foo',
                  '{{&}}',
                  [''],
                  ['{{', '&amp;', '}}'],
                  [''],
                  'foo="{{&amp;}}"'
                ],
              ]);
        });

        test('should avoid walking the prototype when looking up entity names',
            () {
          expect(
              humanizeDom(
                  parser.parse('<p>{{ &constructor; }}</p>', 'TestComp')),
              [
                [html.Element, 'p', 0],
                [
                  html.Text,
                  '{{ &constructor; }}',
                  1,
                  [''],
                  ['{{', ' &constructor; ', '}}'],
                  ['']
                ],
              ]);
        });

        test('should normalize line endings within attribute values', () {
          final result = parser.parse(
              '<div key="  \r\n line 1 \r\n   line 2  "></div>', 'TestComp');
          expect(humanizeDom(result), [
            [html.Element, 'div', 0],
            [
              html.Attribute,
              'key',
              '  \n line 1 \n   line 2  ',
              ['  \n line 1 \n   line 2  ']
            ],
          ]);
          expect(result.errors, []);
        });

        test('should parse attributes without values', () {
          expect(humanizeDom(parser.parse('<div k></div>', 'TestComp')), [
            [html.Element, 'div', 0],
            [html.Attribute, 'k', ''],
          ]);
        });

        test('should parse attributes on svg elements case sensitive', () {
          expect(
              humanizeDom(parser.parse('<svg viewBox="0"></svg>', 'TestComp')),
              [
                [html.Element, ':svg:svg', 0],
                [
                  html.Attribute,
                  'viewBox',
                  '0',
                  ['0']
                ],
              ]);
        });

        test('should parse attributes on <ng-template> elements', () {
          expect(
              humanizeDom(parser.parse(
                  '<ng-template k="v"></ng-template>', 'TestComp')),
              [
                [html.Element, 'ng-template', 0],
                [
                  html.Attribute,
                  'k',
                  'v',
                  ['v']
                ],
              ]);
        });

        test('should support namespace', () {
          expect(
              humanizeDom(
                  parser.parse('<svg:use xlink:href="Port" />', 'TestComp')),
              [
                [html.Element, ':svg:use', 0, '#selfClosing'],
                [
                  html.Attribute,
                  ':xlink:href',
                  'Port',
                  ['Port']
                ],
              ]);
        });

        test('should report an error for attributes starting with a colon', () {
          final ParseTreeResult(:errors) = parser.parse(
            '<div :onclick="alert(1)" :[onclick]="alert(1)" :href="javascript:alert(1)"></div>',
            'TestComp',
          );
          expect(humanizeErrors(errors), [
            [
              ':onclick',
              'Invalid attribute name \':onclick\'. Attribute names cannot start with a colon.',
              '0:5',
            ],
            [
              ':[onclick]',
              'Invalid attribute name \':[onclick]\'. Attribute names cannot start with a colon.',
              '0:25',
            ],
            [
              ':href',
              'Invalid attribute name \':href\'. Attribute names cannot start with a colon.',
              '0:47',
            ],
          ]);
        });

        test(
            'should support a prematurely terminated interpolation in attribute',
            () {
          final ParseTreeResult(:errors, :rootNodes) =
              parser.parse('<div p="{{ abc"><span></span>', 'TestComp');
          expect(humanizeNodes(rootNodes, true), [
            [
              html.Element,
              'div',
              0,
              '<div p="{{ abc">',
              '<div p="{{ abc">',
              null
            ],
            [
              html.Attribute,
              'p',
              '{{ abc',
              [''],
              ['{{', ' abc'],
              [''],
              'p="{{ abc"'
            ],
            [html.Element, 'span', 1, '<span></span>', '<span>', '</span>'],
          ]);
          expect(humanizeErrors(errors), []);
        });

        group('animate instructions', () {
          test('should parse animate.enter as a static attribute', () {
            expect(
                humanizeDom(parser.parse(
                    '<div animate.enter="foo"></div>', 'TestComp')),
                [
                  [html.Element, 'div', 0],
                  [
                    html.Attribute,
                    'animate.enter',
                    'foo',
                    ['foo']
                  ],
                ]);
          });

          test('should parse animate.leave as a static attribute', () {
            expect(
                humanizeDom(parser.parse(
                    '<div animate.leave="bar"></div>', 'TestComp')),
                [
                  [html.Element, 'div', 0],
                  [
                    html.Attribute,
                    'animate.leave',
                    'bar',
                    ['bar']
                  ],
                ]);
          });

          test(
              'should not parse any other animate prefix binding as animate.leave',
              () {
            expect(
                humanizeDom(
                    parser.parse('<div animateAbc="bar"></div>', 'TestComp')),
                [
                  [html.Element, 'div', 0],
                  [
                    html.Attribute,
                    'animateAbc',
                    'bar',
                    ['bar']
                  ],
                ]);
          });

          test(
              'should parse both animate.enter and animate.leave as static attributes',
              () {
            expect(
                humanizeDom(
                  parser.parse(
                      '<div animate.enter="foo" animate.leave="bar"></div>',
                      'TestComp'),
                ),
                [
                  [html.Element, 'div', 0],
                  [
                    html.Attribute,
                    'animate.enter',
                    'foo',
                    ['foo']
                  ],
                  [
                    html.Attribute,
                    'animate.leave',
                    'bar',
                    ['bar']
                  ],
                ]);
          });

          test('should parse animate.enter as a property binding', () {
            expect(
                humanizeDom(parser.parse(
                    '<div [animate.enter]="\'foo\'"></div>', 'TestComp')),
                [
                  [html.Element, 'div', 0],
                  [
                    html.Attribute,
                    '[animate.enter]',
                    '\'foo\'',
                    ['\'foo\'']
                  ],
                ]);
          });

          test(
              'should parse animate.leave as a property binding with a string array',
              () {
            expect(
                humanizeDom(parser.parse(
                    '<div [animate.leave]="[\'bar\', \'baz\']"></div>',
                    'TestComp')),
                [
                  [html.Element, 'div', 0],
                  [
                    html.Attribute,
                    '[animate.leave]',
                    '[\'bar\', \'baz\']',
                    ['[\'bar\', \'baz\']']
                  ],
                ]);
          });

          test('should parse animate.enter as an event binding', () {
            expect(
                humanizeDom(
                  parser.parse(
                      '<div (animate.enter)="onAnimation(\$event)"></div>',
                      'TestComp'),
                ),
                [
                  [html.Element, 'div', 0],
                  [
                    html.Attribute,
                    '(animate.enter)',
                    'onAnimation(\$event)',
                    ['onAnimation(\$event)']
                  ],
                ]);
          });

          test('should parse animate.leave as an event binding', () {
            expect(
                humanizeDom(
                  parser.parse(
                      '<div (animate.leave)="onAnimation(\$event)"></div>',
                      'TestComp'),
                ),
                [
                  [html.Element, 'div', 0],
                  [
                    html.Attribute,
                    '(animate.leave)',
                    'onAnimation(\$event)',
                    ['onAnimation(\$event)']
                  ],
                ]);
          });

          test('should not parse other animate prefixes as animate.leave', () {
            expect(
                humanizeDom(parser.parse(
                    '<div (animateXYZ)="onAnimation()"></div>', 'TestComp')),
                [
                  [html.Element, 'div', 0],
                  [
                    html.Attribute,
                    '(animateXYZ)',
                    'onAnimation()',
                    ['onAnimation()']
                  ],
                ]);
          });

          test(
              'should parse a combination of animate property and event bindings',
              () {
            expect(
                humanizeDom(
                  parser.parse(
                    '<div [animate.enter]="\'foo\'" (animate.leave)="onAnimation(\$event)"></div>',
                    'TestComp',
                  ),
                ),
                [
                  [html.Element, 'div', 0],
                  [
                    html.Attribute,
                    '[animate.enter]',
                    '\'foo\'',
                    ['\'foo\'']
                  ],
                  [
                    html.Attribute,
                    '(animate.leave)',
                    'onAnimation(\$event)',
                    ['onAnimation(\$event)']
                  ],
                ]);
          });
        });

        test('should parse square-bracketed attributes more permissively', () {
          expect(
              humanizeDom(
                parser.parse(
                  '<foo [class.text-primary/80]="expr" ' +
                      '[class.data-active:text-green-300/80]="expr2" ' +
                      '[class.data-[size=\'large\']:p-8] = "expr3" some-attr/>',
                  'TestComp',
                ),
              ),
              [
                [html.Element, 'foo', 0, '#selfClosing'],
                [
                  html.Attribute,
                  '[class.text-primary/80]',
                  'expr',
                  ['expr']
                ],
                [
                  html.Attribute,
                  '[class.data-active:text-green-300/80]',
                  'expr2',
                  ['expr2']
                ],
                [
                  html.Attribute,
                  '[class.data-[size=\'large\']:p-8]',
                  'expr3',
                  ['expr3']
                ],
                [html.Attribute, 'some-attr', ''],
              ]);
        });
      });

      group('comments', () {
        test('should preserve comments', () {
          expect(
              humanizeDom(
                  parser.parse('<!-- comment --><div></div>', 'TestComp')),
              [
                [html.Comment, 'comment', 0],
                [html.Element, 'div', 0],
              ]);
        });
        test('should normalize line endings within comments', () {
          expect(
              humanizeDom(
                  parser.parse('<!-- line 1 \r\n line 2 -->', 'TestComp')),
              [
                [html.Comment, 'line 1 \n line 2', 0],
              ]);
        });
      });

      group('expansion forms', () {
        test('should parse out expansion forms (with multiple cases)', () {
          final parsed = parser.parse(
            '<div>before{messages.length, plural, =0 {You have <b>no</b> messages} =1 {One {{message}}}}after</div>',
            'TestComp',
            TokenizeOptions(tokenizeExpansionForms: true),
          );

          expect(humanizeDom(parsed), [
            [html.Element, 'div', 0],
            [
              html.Text,
              'before',
              1,
              ['before']
            ],
            [html.Expansion, 'messages.length', 'plural', 1],
            [html.ExpansionCase, '=0', 2],
            [html.ExpansionCase, '=1', 2],
            [
              html.Text,
              'after',
              1,
              ['after']
            ],
          ]);
          final cases = ((parsed.rootNodes[0] as html.Element).children[1]
                  as html.Expansion)
              .cases;

          expect(humanizeDom(ParseTreeResult(cases[0].expression, [])), [
            [
              html.Text,
              'You have ',
              0,
              ['You have ']
            ],
            [html.Element, 'b', 0],
            [
              html.Text,
              'no',
              1,
              ['no']
            ],
            [
              html.Text,
              ' messages',
              0,
              [' messages']
            ],
          ]);

          expect(humanizeDom(ParseTreeResult(cases[1].expression, [])), [
            [
              html.Text,
              'One {{message}}',
              0,
              ['One '],
              ['{{', 'message', '}}'],
              ['']
            ],
          ]);
        });

        test(
            'should normalize line-endings in expansion forms in inline templates if `i18nNormalizeLineEndingsInICUs` is true',
            () {
          final parsed = parser.parse(
            '<div>\r\n' +
                '  {\r\n' +
                '    messages.length,\r\n' +
                '    plural,\r\n' +
                '    =0 {You have \r\nno\r\n messages}\r\n' +
                '    =1 {One {{message}}}}\r\n' +
                '</div>',
            'TestComp',
            TokenizeOptions(
              tokenizeExpansionForms: true,
              escapedString: true,
              i18nNormalizeLineEndingsInICUs: true,
            ),
          );

          expect(humanizeDom(parsed), [
            [html.Element, 'div', 0],
            [
              html.Text,
              '\n  ',
              1,
              ['\n  ']
            ],
            [html.Expansion, '\n    messages.length', 'plural', 1],
            [html.ExpansionCase, '=0', 2],
            [html.ExpansionCase, '=1', 2],
            [
              html.Text,
              '\n',
              1,
              ['\n']
            ],
          ]);
          final cases = ((parsed.rootNodes[0] as html.Element).children[1]
                  as html.Expansion)
              .cases;

          expect(humanizeDom(ParseTreeResult(cases[0].expression, [])), [
            [
              html.Text,
              'You have \nno\n messages',
              0,
              ['You have \nno\n messages']
            ],
          ]);

          expect(humanizeDom(ParseTreeResult(cases[1].expression, [])), [
            [
              html.Text,
              'One {{message}}',
              0,
              ['One '],
              ['{{', 'message', '}}'],
              ['']
            ],
          ]);

          expect(parsed.errors, []);
        });

        test(
            'should not normalize line-endings in ICU expressions in external templates when `i18nNormalizeLineEndingsInICUs` is not set',
            () {
          final parsed = parser.parse(
            '<div>\r\n' +
                '  {\r\n' +
                '    messages.length,\r\n' +
                '    plural,\r\n' +
                '    =0 {You have \r\nno\r\n messages}\r\n' +
                '    =1 {One {{message}}}}\r\n' +
                '</div>',
            'TestComp',
            TokenizeOptions(tokenizeExpansionForms: true, escapedString: true),
          );

          expect(humanizeDom(parsed), [
            [html.Element, 'div', 0],
            [
              html.Text,
              '\n  ',
              1,
              ['\n  ']
            ],
            [html.Expansion, '\r\n    messages.length', 'plural', 1],
            [html.ExpansionCase, '=0', 2],
            [html.ExpansionCase, '=1', 2],
            [
              html.Text,
              '\n',
              1,
              ['\n']
            ],
          ]);
          final cases = ((parsed.rootNodes[0] as html.Element).children[1]
                  as html.Expansion)
              .cases;

          expect(humanizeDom(ParseTreeResult(cases[0].expression, [])), [
            [
              html.Text,
              'You have \nno\n messages',
              0,
              ['You have \nno\n messages']
            ],
          ]);

          expect(humanizeDom(ParseTreeResult(cases[1].expression, [])), [
            [
              html.Text,
              'One {{message}}',
              0,
              ['One '],
              ['{{', 'message', '}}'],
              ['']
            ],
          ]);

          expect(parsed.errors, []);
        });

        test(
            'should normalize line-endings in expansion forms in external templates if `i18nNormalizeLineEndingsInICUs` is true',
            () {
          final parsed = parser.parse(
            '<div>\r\n' +
                '  {\r\n' +
                '    messages.length,\r\n' +
                '    plural,\r\n' +
                '    =0 {You have \r\nno\r\n messages}\r\n' +
                '    =1 {One {{message}}}}\r\n' +
                '</div>',
            'TestComp',
            TokenizeOptions(
              tokenizeExpansionForms: true,
              escapedString: false,
              i18nNormalizeLineEndingsInICUs: true,
            ),
          );

          expect(humanizeDom(parsed), [
            [html.Element, 'div', 0],
            [
              html.Text,
              '\n  ',
              1,
              ['\n  ']
            ],
            [html.Expansion, '\n    messages.length', 'plural', 1],
            [html.ExpansionCase, '=0', 2],
            [html.ExpansionCase, '=1', 2],
            [
              html.Text,
              '\n',
              1,
              ['\n']
            ],
          ]);
          final cases = ((parsed.rootNodes[0] as html.Element).children[1]
                  as html.Expansion)
              .cases;

          expect(humanizeDom(ParseTreeResult(cases[0].expression, [])), [
            [
              html.Text,
              'You have \nno\n messages',
              0,
              ['You have \nno\n messages']
            ],
          ]);

          expect(humanizeDom(ParseTreeResult(cases[1].expression, [])), [
            [
              html.Text,
              'One {{message}}',
              0,
              ['One '],
              ['{{', 'message', '}}'],
              ['']
            ],
          ]);

          expect(parsed.errors, []);
        });

        test(
            'should not normalize line-endings in ICU expressions in external templates when `i18nNormalizeLineEndingsInICUs` is not set (escapedString:false)',
            () {
          final parsed = parser.parse(
            '<div>\r\n' +
                '  {\r\n' +
                '    messages.length,\r\n' +
                '    plural,\r\n' +
                '    =0 {You have \r\nno\r\n messages}\r\n' +
                '    =1 {One {{message}}}}\r\n' +
                '</div>',
            'TestComp',
            TokenizeOptions(tokenizeExpansionForms: true, escapedString: false),
          );

          expect(humanizeDom(parsed), [
            [html.Element, 'div', 0],
            [
              html.Text,
              '\n  ',
              1,
              ['\n  ']
            ],
            [html.Expansion, '\r\n    messages.length', 'plural', 1],
            [html.ExpansionCase, '=0', 2],
            [html.ExpansionCase, '=1', 2],
            [
              html.Text,
              '\n',
              1,
              ['\n']
            ],
          ]);
          final cases = ((parsed.rootNodes[0] as html.Element).children[1]
                  as html.Expansion)
              .cases;

          expect(humanizeDom(ParseTreeResult(cases[0].expression, [])), [
            [
              html.Text,
              'You have \nno\n messages',
              0,
              ['You have \nno\n messages']
            ],
          ]);

          expect(humanizeDom(ParseTreeResult(cases[1].expression, [])), [
            [
              html.Text,
              'One {{message}}',
              0,
              ['One '],
              ['{{', 'message', '}}'],
              ['']
            ],
          ]);

          expect(parsed.errors, []);
        });

        test('should parse out expansion forms', () {
          final parsed = parser.parse(
              '<div><span>{a, plural, =0 {b}}</span></div>',
              'TestComp',
              TokenizeOptions(
                tokenizeExpansionForms: true,
              ));

          expect(humanizeDom(parsed), [
            [html.Element, 'div', 0],
            [html.Element, 'span', 1],
            [html.Expansion, 'a', 'plural', 2],
            [html.ExpansionCase, '=0', 3],
          ]);
        });

        test('should parse out nested expansion forms', () {
          final parsed = parser.parse(
            '{messages.length, plural, =0 { {p.gender, select, male {m}} }}',
            'TestComp',
            TokenizeOptions(tokenizeExpansionForms: true),
          );
          expect(humanizeDom(parsed), [
            [html.Expansion, 'messages.length', 'plural', 0],
            [html.ExpansionCase, '=0', 1],
          ]);

          final firstCase = (parsed.rootNodes[0] as html.Expansion).cases[0];

          expect(humanizeDom(ParseTreeResult(firstCase.expression, [])), [
            [html.Expansion, 'p.gender', 'select', 0],
            [html.ExpansionCase, 'male', 1],
            [
              html.Text,
              ' ',
              0,
              [' ']
            ],
          ]);
        });

        test(
            'should normalize line endings in nested expansion forms for inline templates, when `i18nNormalizeLineEndingsInICUs` is true',
            () {
          final parsed = parser.parse(
            '{\r\n' +
                '  messages.length, plural,\r\n' +
                '  =0 { zero \r\n' +
                '       {\r\n' +
                '         p.gender, select,\r\n' +
                '         male {m}\r\n' +
                '       }\r\n' +
                '     }\r\n' +
                '}',
            'TestComp',
            TokenizeOptions(
              tokenizeExpansionForms: true,
              escapedString: true,
              i18nNormalizeLineEndingsInICUs: true,
            ),
          );
          expect(humanizeDom(parsed), [
            [html.Expansion, '\n  messages.length', 'plural', 0],
            [html.ExpansionCase, '=0', 1],
          ]);

          final expansion = parsed.rootNodes[0] as html.Expansion;
          expect(
              humanizeDom(ParseTreeResult(expansion.cases[0].expression, [])), [
            [
              html.Text,
              'zero \n       ',
              0,
              ['zero \n       ']
            ],
            [html.Expansion, '\n         p.gender', 'select', 0],
            [html.ExpansionCase, 'male', 1],
            [
              html.Text,
              '\n     ',
              0,
              ['\n     ']
            ],
          ]);

          expect(parsed.errors, []);
        });

        test(
            'should not normalize line endings in nested expansion forms for inline templates, when `i18nNormalizeLineEndingsInICUs` is not defined',
            () {
          final parsed = parser.parse(
            '{\r\n' +
                '  messages.length, plural,\r\n' +
                '  =0 { zero \r\n' +
                '       {\r\n' +
                '         p.gender, select,\r\n' +
                '         male {m}\r\n' +
                '       }\r\n' +
                '     }\r\n' +
                '}',
            'TestComp',
            TokenizeOptions(tokenizeExpansionForms: true, escapedString: true),
          );
          expect(humanizeDom(parsed), [
            [html.Expansion, '\r\n  messages.length', 'plural', 0],
            [html.ExpansionCase, '=0', 1],
          ]);

          final expansion = parsed.rootNodes[0] as html.Expansion;
          expect(
              humanizeDom(ParseTreeResult(expansion.cases[0].expression, [])), [
            [
              html.Text,
              'zero \n       ',
              0,
              ['zero \n       ']
            ],
            [html.Expansion, '\r\n         p.gender', 'select', 0],
            [html.ExpansionCase, 'male', 1],
            [
              html.Text,
              '\n     ',
              0,
              ['\n     ']
            ],
          ]);

          expect(parsed.errors, []);
        });

        test(
            'should not normalize line endings in nested expansion forms for external templates, when `i18nNormalizeLineEndingsInICUs` is not set',
            () {
          final parsed = parser.parse(
            '{\r\n' +
                '  messages.length, plural,\r\n' +
                '  =0 { zero \r\n' +
                '       {\r\n' +
                '         p.gender, select,\r\n' +
                '         male {m}\r\n' +
                '       }\r\n' +
                '     }\r\n' +
                '}',
            'TestComp',
            TokenizeOptions(tokenizeExpansionForms: true),
          );
          expect(humanizeDom(parsed), [
            [html.Expansion, '\r\n  messages.length', 'plural', 0],
            [html.ExpansionCase, '=0', 1],
          ]);

          final expansion = parsed.rootNodes[0] as html.Expansion;
          expect(
              humanizeDom(ParseTreeResult(expansion.cases[0].expression, [])), [
            [
              html.Text,
              'zero \n       ',
              0,
              ['zero \n       ']
            ],
            [html.Expansion, '\r\n         p.gender', 'select', 0],
            [html.ExpansionCase, 'male', 1],
            [
              html.Text,
              '\n     ',
              0,
              ['\n     ']
            ],
          ]);

          expect(parsed.errors, []);
        });

        test('should error when expansion form is not closed', () {
          final p = parser.parse(
              '{messages.length, plural, =0 {one}',
              'TestComp',
              TokenizeOptions(
                tokenizeExpansionForms: true,
              ));
          expect(humanizeErrors(p.errors), [
            [null, 'Invalid ICU message. Missing \'}\'.', '0:34'],
          ]);
        });

        test('should support ICU expressions with cases that contain numbers',
            () {
          final p = parser.parse(
              '{sex, select, male {m} female {f} 0 {other}}',
              'TestComp',
              TokenizeOptions(
                tokenizeExpansionForms: true,
              ));
          expect(p.errors.length, 0);
        });

        test(
            'should support ICU expressions with cases that contain any character except \'}\'',
            () {
          final p = parser.parse(
              '{a, select, b {foo} % bar {% bar}}',
              'TestComp',
              TokenizeOptions(
                tokenizeExpansionForms: true,
              ));
          expect(p.errors.length, 0);
        });

        test('should error when expansion case is not properly closed', () {
          final p = parser.parse(
              '{a, select, b {foo} % { bar {% bar}}',
              'TestComp',
              TokenizeOptions(
                tokenizeExpansionForms: true,
              ));
          expect(humanizeErrors(p.errors), [
            [
              'Unexpected character "EOF" (Do you have an unescaped "{" in your template? Use "{{ \'{\' }}") to escape it.)',
              '0:36',
            ],
            [null, 'Invalid ICU message. Missing \'}\'.', '0:22'],
          ]);
        });

        test('should error when expansion case is not closed', () {
          final p = parser.parse(
              '{messages.length, plural, =0 {one',
              'TestComp',
              TokenizeOptions(
                tokenizeExpansionForms: true,
              ));
          expect(humanizeErrors(p.errors), [
            [null, 'Invalid ICU message. Missing \'}\'.', '0:29'],
          ]);
        });

        test('should error when invalid html in the case', () {
          final p = parser.parse(
              '{messages.length, plural, =0 {<b/>}',
              'TestComp',
              TokenizeOptions(
                tokenizeExpansionForms: true,
              ));
          expect(humanizeErrors(p.errors), [
            [
              'b',
              'Only void, custom and foreign elements can be self closed "b"',
              '0:30'
            ],
          ]);
        });
      });

      group('blocks', () {
        test('should parse a block', () {
          expect(
              humanizeDom(parser.parse('@defer (a b; c d){hello}', 'TestComp')),
              [
                [html.Block, 'defer', 0],
                [html.BlockParameter, 'a b'],
                [html.BlockParameter, 'c d'],
                [
                  html.Text,
                  'hello',
                  1,
                  ['hello']
                ],
              ]);
        });

        test('should parse a block with an HTML element', () {
          expect(humanizeDom(parser.parse('@defer {<my-cmp/>}', 'TestComp')), [
            [html.Block, 'defer', 0],
            [html.Element, 'my-cmp', 1, '#selfClosing'],
          ]);
        });

        test('should parse a block containing mixed plain text and HTML', () {
          expect(
              humanizeDom(
                parser.parse(
                  '@switch (expr) {' +
                      '@case (1) {hello<my-cmp/>there}' +
                      '@case (two) {<p>Two...</p>}' +
                      '@case (isThree(3)) {T<strong>htr<i>e</i>e</strong>!}' +
                      '}',
                  'TestComp',
                ),
              ),
              [
                [html.Block, 'switch', 0],
                [html.BlockParameter, 'expr'],
                [html.Block, 'case', 1],
                [html.BlockParameter, '1'],
                [
                  html.Text,
                  'hello',
                  2,
                  ['hello']
                ],
                [html.Element, 'my-cmp', 2, '#selfClosing'],
                [
                  html.Text,
                  'there',
                  2,
                  ['there']
                ],
                [html.Block, 'case', 1],
                [html.BlockParameter, 'two'],
                [html.Element, 'p', 2],
                [
                  html.Text,
                  'Two...',
                  3,
                  ['Two...']
                ],
                [html.Block, 'case', 1],
                [html.BlockParameter, 'isThree(3)'],
                [
                  html.Text,
                  'T',
                  2,
                  ['T']
                ],
                [html.Element, 'strong', 2],
                [
                  html.Text,
                  'htr',
                  3,
                  ['htr']
                ],
                [html.Element, 'i', 3],
                [
                  html.Text,
                  'e',
                  4,
                  ['e']
                ],
                [
                  html.Text,
                  'e',
                  3,
                  ['e']
                ],
                [
                  html.Text,
                  '!',
                  2,
                  ['!']
                ],
              ]);
        });

        test('should parse nested blocks', () {
          final markup = '<root-sibling-one/>' +
              '@if (root) {' +
              '<outer-child-one/>' +
              '<outer-child-two>' +
              '@if (childParam === 1) {' +
              '@if (innerChild1 === foo) {' +
              '<inner-child-one/>' +
              '@switch (grandChild) {' +
              '@case (innerGrandChild) {' +
              '<inner-grand-child-one/>' +
              '}' +
              '@case (innerGrandChild) {' +
              '<inner-grand-child-two/>' +
              '}' +
              '}' +
              '}' +
              '@if (innerChild) {' +
              '<inner-child-two/>' +
              '}' +
              '}' +
              '</outer-child-two>' +
              '@for (outerChild1; outerChild2) {' +
              '<outer-child-three/>' +
              '}' +
              '} <root-sibling-two/>';

          expect(humanizeDom(parser.parse(markup, 'TestComp')), [
            [html.Element, 'root-sibling-one', 0, '#selfClosing'],
            [html.Block, 'if', 0],
            [html.BlockParameter, 'root'],
            [html.Element, 'outer-child-one', 1, '#selfClosing'],
            [html.Element, 'outer-child-two', 1],
            [html.Block, 'if', 2],
            [html.BlockParameter, 'childParam === 1'],
            [html.Block, 'if', 3],
            [html.BlockParameter, 'innerChild1 === foo'],
            [html.Element, 'inner-child-one', 4, '#selfClosing'],
            [html.Block, 'switch', 4],
            [html.BlockParameter, 'grandChild'],
            [html.Block, 'case', 5],
            [html.BlockParameter, 'innerGrandChild'],
            [html.Element, 'inner-grand-child-one', 6, '#selfClosing'],
            [html.Block, 'case', 5],
            [html.BlockParameter, 'innerGrandChild'],
            [html.Element, 'inner-grand-child-two', 6, '#selfClosing'],
            [html.Block, 'if', 3],
            [html.BlockParameter, 'innerChild'],
            [html.Element, 'inner-child-two', 4, '#selfClosing'],
            [html.Block, 'for', 1],
            [html.BlockParameter, 'outerChild1'],
            [html.BlockParameter, 'outerChild2'],
            [html.Element, 'outer-child-three', 2, '#selfClosing'],
            [
              html.Text,
              ' ',
              0,
              [' ']
            ],
            [html.Element, 'root-sibling-two', 0, '#selfClosing'],
          ]);
        });

        test('should infer namespace through block boundary', () {
          expect(
              humanizeDom(parser.parse(
                  '<svg>@if (cond) {<circle/>}</svg>', 'TestComp')),
              [
                [html.Element, ':svg:svg', 0],
                [html.Block, 'if', 1],
                [html.BlockParameter, 'cond'],
                [html.Element, ':svg:circle', 2, '#selfClosing'],
              ]);
        });

        test('should parse an empty block', () {
          expect(humanizeDom(parser.parse('@defer{}', 'TestComp')), [
            [html.Block, 'defer', 0],
          ]);
        });

        test('should parse a block with void elements', () {
          expect(humanizeDom(parser.parse('@defer {<br>}', 'TestComp')), [
            [html.Block, 'defer', 0],
            [html.Element, 'br', 1],
          ]);
        });

        test('should parse consecutive @case statements', () {
          expect(
              humanizeDom(
                parser.parse(
                    '@switch (expr) {@case (\'foo\') @case (\'bar\') { <input> }}',
                    'TestComp'),
              ),
              [
                [html.Block, 'switch', 0],
                [html.BlockParameter, 'expr'],
                [html.Block, 'case', 1],
                [html.BlockParameter, '\'foo\''],
                [html.Block, 'case', 1],
                [html.BlockParameter, '\'bar\''],
                [
                  html.Text,
                  ' ',
                  2,
                  [' ']
                ],
                [html.Element, 'input', 2],
                [
                  html.Text,
                  ' ',
                  2,
                  [' ']
                ],
              ]);
        });

        test('should parse empty cases in a switch block', () {
          expect(
              humanizeDom(
                parser.parse(
                  '@switch (expr) {@case (\'foo\') {} @case (\'bar\') {bar} @case(\'baz\') { baz }}',
                  'TestComp',
                ),
              ),
              [
                [html.Block, 'switch', 0],
                [html.BlockParameter, 'expr'],
                [html.Block, 'case', 1],
                [html.BlockParameter, '\'foo\''],
                [
                  html.Text,
                  ' ',
                  1,
                  [' ']
                ],
                [html.Block, 'case', 1],
                [html.BlockParameter, '\'bar\''],
                [
                  html.Text,
                  'bar',
                  2,
                  ['bar']
                ],
                [
                  html.Text,
                  ' ',
                  1,
                  [' ']
                ],
                [html.Block, 'case', 1],
                [html.BlockParameter, '\'baz\''],
                [
                  html.Text,
                  ' baz ',
                  2,
                  [' baz ']
                ],
              ]);
        });

        test('should parse exhaustive default checks in a switch block', () {
          expect(
              humanizeDom(
                parser.parse(
                    '@switch (expr) {@case (\'foo\') {} @default never;}',
                    'TestComp'),
              ),
              [
                [html.Block, 'switch', 0],
                [html.BlockParameter, 'expr'],
                [html.Block, 'case', 1],
                [html.BlockParameter, '\'foo\''],
                [
                  html.Text,
                  ' ',
                  1,
                  [' ']
                ],
                [html.Block, 'default never', 1],
              ]);
        });

        test('should close void elements used right before a block', () {
          expect(humanizeDom(parser.parse('<img>@defer {hello}', 'TestComp')), [
            [html.Element, 'img', 0],
            [html.Block, 'defer', 0],
            [
              html.Text,
              'hello',
              1,
              ['hello']
            ],
          ]);
        });

        test('should report an unclosed block', () {
          final errors = parser.parse('@defer {hello', 'TestComp').errors;
          expect(errors.length, 1);
          expect(humanizeErrors(errors), [
            ['defer', 'Unclosed block "defer"', '0:0']
          ]);
        });

        test('should report an unexpected block close', () {
          final errors = parser.parse('hello}', 'TestComp').errors;
          expect(errors.length, 1);
          expect(humanizeErrors(errors), [
            [
              null,
              'Unexpected closing block. The block may have been closed earlier. If you meant to write the `}` character, you should use the "&#125;" HTML entity instead.',
              '0:5',
            ],
          ]);
        });

        test('should report unclosed tags inside of a block', () {
          final errors =
              parser.parse('@defer {<strong>hello}', 'TestComp').errors;
          expect(errors.length, 1);
          expect(humanizeErrors(errors), [
            [
              null,
              'Unexpected closing block. The block may have been closed earlier. Did you forget to close the <strong> element? If you meant to write the `}` character, you should use the "&#125;" HTML entity instead.',
              '0:21',
            ],
          ]);
        });

        test('should report an unexpected closing tag inside a block', () {
          final errors =
              parser.parse('<div>@if (cond) {hello</div>}', 'TestComp').errors;
          expect(errors.length, 2);
          expect(humanizeErrors(errors), [
            [
              'div',
              'Unexpected closing tag "div". It may happen when the tag has already been closed by another tag. For more info see https://www.w3.org/TR/html5/syntax.html#closing-elements-that-have-implied-end-tags',
              '0:22',
            ],
            [
              null,
              'Unexpected closing block. The block may have been closed earlier. If you meant to write the `}` character, you should use the "&#125;" HTML entity instead.',
              '0:28',
            ],
          ]);
        });

        test('should report a final @case without a body', () {
          final errors =
              parser.parse('@switch (expr) {@case (1)}', 'TestComp').errors;
          expect(errors.length, 1);
          expect(humanizeErrors(errors), [
            [
              'case',
              'Incomplete block "case". If you meant to write the @ character, you should use the "&#64;" HTML entity instead.',
              '0:16',
            ],
          ]);
        });

        test('should store the source locations of blocks', () {
          final markup = '@switch (expr) {' +
              '@case (1) {<div>hello</div>world}' +
              '@case (two) {Two}' +
              '@case (isThree(3)) {Placeholde<strong>r</strong>}' +
              '}';

          expect(humanizeDomSourceSpans(parser.parse(markup, 'TestComp')), [
            [
              html.Block,
              'switch',
              0,
              '@switch (expr) {@case (1) {<div>hello</div>world}@case (two) {Two}@case (isThree(3)) {Placeholde<strong>r</strong>}}',
              '@switch (expr) {',
              '}',
            ],
            [html.BlockParameter, 'expr', 'expr'],
            [
              html.Block,
              'case',
              1,
              '@case (1) {<div>hello</div>world}',
              '@case (1) {',
              '}'
            ],
            [html.BlockParameter, '1', '1'],
            [html.Element, 'div', 2, '<div>hello</div>', '<div>', '</div>'],
            [
              html.Text,
              'hello',
              3,
              ['hello'],
              'hello'
            ],
            [
              html.Text,
              'world',
              2,
              ['world'],
              'world'
            ],
            [html.Block, 'case', 1, '@case (two) {Two}', '@case (two) {', '}'],
            [html.BlockParameter, 'two', 'two'],
            [
              html.Text,
              'Two',
              2,
              ['Two'],
              'Two'
            ],
            [
              html.Block,
              'case',
              1,
              '@case (isThree(3)) {Placeholde<strong>r</strong>}',
              '@case (isThree(3)) {',
              '}',
            ],
            [html.BlockParameter, 'isThree(3)', 'isThree(3)'],
            [
              html.Text,
              'Placeholde',
              2,
              ['Placeholde'],
              'Placeholde'
            ],
            [
              html.Element,
              'strong',
              2,
              '<strong>r</strong>',
              '<strong>',
              '</strong>'
            ],
            [
              html.Text,
              'r',
              3,
              ['r'],
              'r'
            ],
          ]);
        });

        test('should parse an incomplete block with no parameters', () {
          final result = parser.parse('This is the @if() block', 'TestComp');

          expect(humanizeNodes(result.rootNodes, true), [
            [
              html.Text,
              'This is the ',
              0,
              ['This is the '],
              'This is the '
            ],
            [html.Block, 'if', 0, '@if() ', '@if() ', null],
            [
              html.Text,
              'block',
              0,
              ['block'],
              'block'
            ],
          ]);

          expect(humanizeErrors(result.errors), [
            [
              'if',
              'Incomplete block "if". If you meant to write the @ character, you should use the "&#64;" HTML entity instead.',
              '0:12',
            ],
          ]);
        });

        test('should parse an incomplete block with no body', () {
          final result = parser.parse(
            'This is the @if({alias: "foo"}) block with params',
            'TestComp',
          );

          expect(humanizeNodes(result.rootNodes, true), [
            [
              html.Text,
              'This is the ',
              0,
              ['This is the '],
              'This is the '
            ],
            [
              html.Block,
              'if',
              0,
              '@if({alias: "foo"}) ',
              '@if({alias: "foo"}) ',
              null
            ],
            [html.BlockParameter, '{alias: "foo"}', '{alias: "foo"}'],
            [
              html.Text,
              'block with params',
              0,
              ['block with params'],
              'block with params'
            ],
          ]);

          expect(humanizeErrors(result.errors), [
            [
              'if',
              'Incomplete block "if". If you meant to write the @ character, you should use the "&#64;" HTML entity instead.',
              '0:12',
            ],
          ]);
        });
      });

      group('let declaration', () {
        test('should parse a let declaration', () {
          expect(humanizeDom(parser.parse('@let foo = 123;', 'TestCmp')), [
            [html.LetDeclaration, 'foo', '123'],
          ]);
        });

        test('should parse a let declaration that is nested in a parent', () {
          expect(
              humanizeDom(parser.parse(
                  '@defer {@if (true) {@let foo = 123;}}', 'TestCmp')),
              [
                [html.Block, 'defer', 0],
                [html.Block, 'if', 1],
                [html.BlockParameter, 'true'],
                [html.LetDeclaration, 'foo', '123'],
              ]);
        });

        test('should store the source location of a @let declaration', () {
          expect(
              humanizeDomSourceSpans(
                  parser.parse('@let foo = 123 + 456;', 'TestCmp')),
              [
                [
                  html.LetDeclaration,
                  'foo',
                  '123 + 456',
                  '@let foo = 123 + 456;',
                  'foo',
                  '123 + 456'
                ],
              ]);
        });

        test('should report an error for an incomplete let declaration', () {
          expect(humanizeErrors(parser.parse('@let foo =', 'TestCmp').errors), [
            [
              'foo',
              'Incomplete @let declaration "foo". @let declarations must be written as `@let <name> = <value>;`',
              '0:0',
            ],
          ]);
        });

        test('should store the locations of an incomplete let declaration', () {
          final parseResult = parser.parse('@let foo =', 'TestCmp');

          // It's expected that errors will be reported for the incomplete declaration,
          // but we still want to check the spans since they're important even for broken templates.
          parseResult.errors = [];

          expect(humanizeDomSourceSpans(parseResult), [
            [html.LetDeclaration, 'foo', '', '@let foo =', 'foo =', ''],
          ]);
        });
      });

      group('ignored syntax', () {
        test('should ignore doctype declaration', () {
          expect(
              humanizeDom(parser.parse('<!DOCTYPE html>hello', 'TestComp')), [
            [
              html.Text,
              'hello',
              0,
              ['hello']
            ],
          ]);
        });

        test('should ignore processing instruction', () {
          expect(
              humanizeDom(parser.parse(
                  '<?xml version="1.0" encoding="UTF-8"?>hello', 'TestComp')),
              [
                [
                  html.Text,
                  'hello',
                  0,
                  ['hello']
                ]
              ]);
        });
      });

      group('source spans', () {
        test('should store the location', () {
          expect(
              humanizeDomSourceSpans(
                parser.parse(
                    '<div [prop]="v1" (e)="do()" attr="v2" noValue>\na\n</div>',
                    ' TestComp'),
              ),
              [
                [
                  html.Element,
                  'div',
                  0,
                  '<div [prop]="v1" (e)="do()" attr="v2" noValue>\na\n</div>',
                  '<div [prop]="v1" (e)="do()" attr="v2" noValue>',
                  '</div>',
                ],
                [
                  html.Attribute,
                  '[prop]',
                  'v1',
                  ['v1'],
                  '[prop]="v1"'
                ],
                [
                  html.Attribute,
                  '(e)',
                  'do()',
                  ['do()'],
                  '(e)="do()"'
                ],
                [
                  html.Attribute,
                  'attr',
                  'v2',
                  ['v2'],
                  'attr="v2"'
                ],
                [html.Attribute, 'noValue', '', 'noValue'],
                [
                  html.Text,
                  '\na\n',
                  1,
                  ['\na\n'],
                  '\na\n'
                ],
              ]);
        });

        test('should set the start and end source spans', () {
          final node = parser.parse('<div>a</div>', 'TestComp').rootNodes[0]
              as html.Element;

          expect(node.startSourceSpan.start.offset, 0);
          expect(node.startSourceSpan.end.offset, 5);

          expect(node.endSourceSpan!.start.offset, 6);
          expect(node.endSourceSpan!.end.offset, 12);
        });

        // This checks backward compatibility with a previous version of the lexer, which would
        // treat interpolation expressions as regular HTML escapable text.
        test('should decode HTML entities in interpolations', () {
          expect(
              humanizeDomSourceSpans(
                parser.parse(
                  '{{&amp;}}' +
                      '{{&#x25BE;}}' +
                      '{{&#9662;}}' +
                      '{{&unknown;}}' +
                      '{{&amp (no semi-colon)}}' +
                      '{{&#xyz; (invalid hex)}}' +
                      '{{&#25BE; (invalid decimal)}}',
                  'TestComp',
                ),
              ),
              [
                [
                  html.Text,
                  '{{&}}' +
                      '{{\u{25BE}}}' +
                      '{{\u{25BE}}}' +
                      '{{&unknown;}}' +
                      '{{&amp (no semi-colon)}}' +
                      '{{&#xyz; (invalid hex)}}' +
                      '{{&#25BE; (invalid decimal)}}',
                  0,
                  [''],
                  ['{{', '&amp;', '}}'],
                  [''],
                  ['{{', '&#x25BE;', '}}'],
                  [''],
                  ['{{', '&#9662;', '}}'],
                  [''],
                  ['{{', '&unknown;', '}}'],
                  [''],
                  ['{{', '&amp (no semi-colon)', '}}'],
                  [''],
                  ['{{', '&#xyz; (invalid hex)', '}}'],
                  [''],
                  ['{{', '&#25BE; (invalid decimal)', '}}'],
                  [''],
                  '{{&amp;}}' +
                      '{{&#x25BE;}}' +
                      '{{&#9662;}}' +
                      '{{&unknown;}}' +
                      '{{&amp (no semi-colon)}}' +
                      '{{&#xyz; (invalid hex)}}' +
                      '{{&#25BE; (invalid decimal)}}',
                ],
              ]);
        });

        test('should decode HTML entities with 5+ hex digits in interpolations',
            () {
          // Test with 🛈 (U+1F6C8 - Circled Information Source)
          expect(
              humanizeDomSourceSpans(
                  parser.parse('{{&#x1F6C8;}}' + '{{&#128712;}}', 'TestComp')),
              [
                [
                  html.Text,
                  '{{\u{1F6C8}}}' + '{{\u{1F6C8}}}',
                  0,
                  [''],
                  ['{{', '&#x1F6C8;', '}}'],
                  [''],
                  ['{{', '&#128712;', '}}'],
                  [''],
                  '{{&#x1F6C8;}}' + '{{&#128712;}}',
                ],
              ]);
        });

        test('should support interpolations in text', () {
          expect(
              humanizeDomSourceSpans(parser.parse(
                  '<div> pre {{ value }} post </div>', 'TestComp')),
              [
                [
                  html.Element,
                  'div',
                  0,
                  '<div> pre {{ value }} post </div>',
                  '<div>',
                  '</div>'
                ],
                [
                  html.Text,
                  ' pre {{ value }} post ',
                  1,
                  [' pre '],
                  ['{{', ' value ', '}}'],
                  [' post '],
                  ' pre {{ value }} post ',
                ],
              ]);
        });

        test('should not set the end source span for void elements', () {
          expect(
              humanizeDomSourceSpans(
                  parser.parse('<div><br></div>', 'TestComp')),
              [
                [html.Element, 'div', 0, '<div><br></div>', '<div>', '</div>'],
                [html.Element, 'br', 1, '<br>', '<br>', null],
              ]);
        });

        test('should not set the end source span for multiple void elements',
            () {
          expect(
              humanizeDomSourceSpans(
                  parser.parse('<div><br><hr></div>', 'TestComp')),
              [
                [
                  html.Element,
                  'div',
                  0,
                  '<div><br><hr></div>',
                  '<div>',
                  '</div>'
                ],
                [html.Element, 'br', 1, '<br>', '<br>', null],
                [html.Element, 'hr', 1, '<hr>', '<hr>', null],
              ]);
        });

        test('should not set the end source span for standalone void elements',
            () {
          expect(humanizeDomSourceSpans(parser.parse('<br>', 'TestComp')), [
            [html.Element, 'br', 0, '<br>', '<br>', null],
          ]);
        });

        test(
            'should set the end source span for standalone self-closing elements',
            () {
          expect(humanizeDomSourceSpans(parser.parse('<br/>', 'TestComp')), [
            [html.Element, 'br', 0, '<br/>', '#selfClosing', '<br/>', '<br/>'],
          ]);
        });

        test('should set the end source span for self-closing elements', () {
          expect(
              humanizeDomSourceSpans(
                  parser.parse('<div><br/></div>', 'TestComp')),
              [
                [html.Element, 'div', 0, '<div><br/></div>', '<div>', '</div>'],
                [
                  html.Element,
                  'br',
                  1,
                  '<br/>',
                  '#selfClosing',
                  '<br/>',
                  '<br/>'
                ],
              ]);
        });

        test(
            'should not include leading trivia from the following node of an element in the end source',
            () {
          expect(
              humanizeDomSourceSpans(
                parser.parse(
                    '<input type="text" />\n\n\n  <span>\n</span>',
                    'TestComp',
                    TokenizeOptions(
                      leadingTriviaChars: [' ', '\n', '\r', '\t'],
                    )),
              ),
              [
                [
                  html.Element,
                  'input',
                  0,
                  '<input type="text" />',
                  '#selfClosing',
                  '<input type="text" />',
                  '<input type="text" />',
                ],
                [
                  html.Attribute,
                  'type',
                  'text',
                  ['text'],
                  'type="text"'
                ],
                [
                  html.Text,
                  '\n\n\n  ',
                  0,
                  ['\n\n\n  '],
                  '',
                  '\n\n\n  '
                ],
                [
                  html.Element,
                  'span',
                  0,
                  '<span>\n</span>',
                  '<span>',
                  '</span>'
                ],
                [
                  html.Text,
                  '\n',
                  1,
                  ['\n'],
                  '',
                  '\n'
                ],
              ]);
        });

        test(
            'should not set the end source span for elements that are implicitly closed',
            () {
          expect(
              humanizeDomSourceSpans(
                  parser.parse('<div><p></div>', 'TestComp')),
              [
                [html.Element, 'div', 0, '<div><p></div>', '<div>', '</div>'],
                [html.Element, 'p', 1, '<p>', '<p>', null],
              ]);
          expect(
              humanizeDomSourceSpans(
                  parser.parse('<div><li>A<li>B</div>', 'TestComp')),
              [
                [
                  html.Element,
                  'div',
                  0,
                  '<div><li>A<li>B</div>',
                  '<div>',
                  '</div>'
                ],
                [html.Element, 'li', 1, '<li>', '<li>', null],
                [
                  html.Text,
                  'A',
                  2,
                  ['A'],
                  'A'
                ],
                [html.Element, 'li', 1, '<li>', '<li>', null],
                [
                  html.Text,
                  'B',
                  2,
                  ['B'],
                  'B'
                ],
              ]);
        });

        test('should support expansion form', () {
          expect(
              humanizeDomSourceSpans(
                parser.parse(
                    '<div>{count, plural, =0 {msg}}</div>',
                    'TestComp',
                    TokenizeOptions(
                      tokenizeExpansionForms: true,
                    )),
              ),
              [
                [
                  html.Element,
                  'div',
                  0,
                  '<div>{count, plural, =0 {msg}}</div>',
                  '<div>',
                  '</div>'
                ],
                [
                  html.Expansion,
                  'count',
                  'plural',
                  1,
                  '{count, plural, =0 {msg}}'
                ],
                [html.ExpansionCase, '=0', 2, '=0 {msg}'],
              ]);
        });

        test('should not report a value span for an attribute without a value',
            () {
          final ast = parser.parse('<div bar></div>', 'TestComp');
          expect((ast.rootNodes[0] as html.Element).attrs[0].valueSpan, isNull);
        });

        test('should report a value span for an attribute with a value', () {
          final ast = parser.parse('<div bar="12"></div>', 'TestComp');
          final attr = (ast.rootNodes[0] as html.Element).attrs[0];
          expect(attr.valueSpan!.start.offset, 10);
          expect(attr.valueSpan!.end.offset, 12);
        });

        test('should report a value span for an unquoted attribute value', () {
          final ast = parser.parse('<div bar=12></div>', 'TestComp');
          final attr = (ast.rootNodes[0] as html.Element).attrs[0];
          expect(attr.valueSpan!.start.offset, 9);
          expect(attr.valueSpan!.end.offset, 11);
        });
      });

      group('visitor', () {
        test('should visit text nodes', () {
          final result = humanizeDom(parser.parse('text', 'TestComp'));
          expect(result, [
            [
              html.Text,
              'text',
              0,
              ['text']
            ]
          ]);
        });

        test('should visit element nodes', () {
          final result = humanizeDom(parser.parse('<div></div>', 'TestComp'));
          expect(result, [
            [html.Element, 'div', 0]
          ]);
        });

        test('should visit attribute nodes', () {
          final result =
              humanizeDom(parser.parse('<div id="foo"></div>', 'TestComp'));
          expect(
              result,
              anyElement(equals([
                html.Attribute,
                'id',
                'foo',
                ['foo']
              ])));
        });

        test('should visit all nodes', () {
          final result = parser.parse(
            '<div id="foo"><span id="bar">a</span><span>b</span></div>',
            'TestComp',
          );
          final accumulator = <html.Node>[];
          final visitor = _AccumulatingVisitor(accumulator);

          html.visitAll(visitor, result.rootNodes);
          expect(accumulator.map((n) => n.runtimeType).toList(), [
            html.Element,
            html.Attribute,
            html.Element,
            html.Attribute,
            html.Text,
            html.Element,
            html.Text,
          ]);
        });

        test('should skip typed visit if visit() returns a truthy value', () {
          final visitor = _ThrowingVisitor();
          final result = parser.parse(
              '<div id="foo"></div><div id="bar"></div>', 'TestComp');
          final traversal = html.visitAll(visitor, result.rootNodes);
          expect(traversal, [true, true]);
        });
      });

      group('errors', () {
        test('should report unexpected closing tags', () {
          final errors = parser.parse('<div></p></div>', 'TestComp').errors;
          expect(errors.length, 1);
          expect(humanizeErrors(errors), [
            [
              'p',
              'Unexpected closing tag "p". It may happen when the tag has already been closed by another tag. For more info see https://www.w3.org/TR/html5/syntax.html#closing-elements-that-have-implied-end-tags',
              '0:5',
            ],
          ]);
        });

        test('gets correct close tag for parent when a child is not closed',
            () {
          final ParseTreeResult(:errors, :rootNodes) =
              parser.parse('<div><span></div>', 'TestComp');
          expect(errors.length, 1);
          expect(humanizeErrors(errors), [
            [
              'div',
              'Unexpected closing tag "div". It may happen when the tag has already been closed by another tag. For more info see https://www.w3.org/TR/html5/syntax.html#closing-elements-that-have-implied-end-tags',
              '0:11',
            ],
          ]);
          expect(humanizeNodes(rootNodes, true), [
            [html.Element, 'div', 0, '<div><span></div>', '<div>', '</div>'],
            [html.Element, 'span', 1, '<span>', '<span>', null],
          ]);
        });

        group('incomplete element tag', () {
          test('should parse and report incomplete tags after the tag name',
              () {
            final ParseTreeResult(:errors, :rootNodes) =
                parser.parse('<div<span><div  </span>', 'TestComp');

            expect(humanizeNodes(rootNodes, true), [
              [html.Element, 'div', 0, '<div', '<div', null],
              [
                html.Element,
                'span',
                0,
                '<span><div  </span>',
                '<span>',
                '</span>'
              ],
              [html.Element, 'div', 1, '<div  ', '<div  ', null],
            ]);

            expect(humanizeErrors(errors), [
              ['div', 'Opening tag "div" not terminated.', '0:0'],
              ['div', 'Opening tag "div" not terminated.', '0:10'],
            ]);
          });

          test('should parse and report incomplete tags after attribute', () {
            final ParseTreeResult(:errors, :rootNodes) =
                parser.parse('<div class="hi" sty<span></span>', 'TestComp');

            expect(humanizeNodes(rootNodes, true), [
              [
                html.Element,
                'div',
                0,
                '<div class="hi" sty',
                '<div class="hi" sty',
                null
              ],
              [
                html.Attribute,
                'class',
                'hi',
                ['hi'],
                'class="hi"'
              ],
              [html.Attribute, 'sty', '', 'sty'],
              [html.Element, 'span', 0, '<span></span>', '<span>', '</span>'],
            ]);

            expect(humanizeErrors(errors), [
              ['div', 'Opening tag "div" not terminated.', '0:0'],
            ]);
          });

          test('should parse and report incomplete tags after quote', () {
            final ParseTreeResult(:errors, :rootNodes) =
                parser.parse('<div "<span></span>', 'TestComp');

            expect(humanizeNodes(rootNodes, true), [
              [html.Element, 'div', 0, '<div ', '<div ', null],
              [
                html.Text,
                '"',
                0,
                ['"'],
                '"'
              ],
              [html.Element, 'span', 0, '<span></span>', '<span>', '</span>'],
            ]);

            expect(humanizeErrors(errors), [
              ['div', 'Opening tag "div" not terminated.', '0:0'],
            ]);
          });

          test('should report subsequent open tags without proper close tag',
              () {
            final errors = parser.parse('<div</div>', 'TestComp').errors;
            expect(errors.length, 2);
            expect(humanizeErrors(errors), [
              ['div', 'Opening tag "div" not terminated.', '0:0'],
              // TODO(ayazhafiz): the following error is unnecessary and can be pruned if we keep
              // track of the incomplete tag names.
              [
                'div',
                'Unexpected closing tag "div". It may happen when the tag has already been closed by another tag. For more info see https://www.w3.org/TR/html5/syntax.html#closing-elements-that-have-implied-end-tags',
                '0:4',
              ],
            ]);
          });
        });

        test('should report closing tag for void elements', () {
          final errors = parser.parse('<input></input>', 'TestComp').errors;
          expect(errors.length, 1);
          expect(humanizeErrors(errors), [
            ['input', 'Void elements do not have end tags "input"', '0:7'],
          ]);
        });

        test('should report self closing html element', () {
          final errors = parser.parse('<p />', 'TestComp').errors;
          expect(errors.length, 1);
          expect(humanizeErrors(errors), [
            [
              'p',
              'Only void, custom and foreign elements can be self closed "p"',
              '0:0'
            ],
          ]);
        });

        test('should not report self closing custom element', () {
          expect(parser.parse('<my-cmp />', 'TestComp').errors, []);
        });

        test('should also report lexer errors', () {
          final errors =
              parser.parse('<!-err--><div></p></div>', 'TestComp').errors;
          expect(errors.length, 2);
          expect(humanizeErrors(errors), [
            ['Unexpected character "e"', '0:3'],
            [
              'p',
              'Unexpected closing tag "p". It may happen when the tag has already been closed by another tag. For more info see https://www.w3.org/TR/html5/syntax.html#closing-elements-that-have-implied-end-tags',
              '0:14',
            ],
          ]);
        });
      });
    });
  });
}

List<List<Object?>> humanizeErrors(List<ParseError> errors) {
  return errors.map((e) {
    if (e is TreeError) {
      // Parser errors
      return <Object?>[e.elementName, e.msg, humanizeLineColumn(e.span.start)];
    }
    // Tokenizer errors
    return <Object?>[e.msg, humanizeLineColumn(e.span.start)];
  }).toList();
}

class _AccumulatingVisitor extends html.Visitor {
  _AccumulatingVisitor(this.accumulator);

  final List<html.Node> accumulator;

  @override
  Object? visit(html.Node node, Object? context) {
    accumulator.add(node);
    return null;
  }

  @override
  Object? visitElement(html.Element element, Object? context) {
    html.visitAll(this, element.attrs);
    html.visitAll(this, element.children);
    return null;
  }

  @override
  Object? visitAttribute(html.Attribute attribute, Object? context) => null;
  @override
  Object? visitText(html.Text text, Object? context) => null;
  @override
  Object? visitComment(html.Comment comment, Object? context) => null;
  @override
  Object? visitExpansion(html.Expansion expansion, Object? context) {
    html.visitAll(this, expansion.cases);
    return null;
  }

  @override
  Object? visitExpansionCase(
          html.ExpansionCase expansionCase, Object? context) =>
      null;
  @override
  Object? visitBlock(html.Block block, Object? context) {
    html.visitAll(this, block.parameters);
    html.visitAll(this, block.children);
    return null;
  }

  @override
  Object? visitBlockParameter(html.BlockParameter parameter, Object? context) =>
      null;
  @override
  Object? visitLetDeclaration(html.LetDeclaration decl, Object? context) =>
      null;
}

class _ThrowingVisitor extends html.Visitor {
  @override
  Object? visit(html.Node node, Object? context) => true;
  @override
  Object? visitElement(html.Element element, Object? context) =>
      throw StateError('Unexpected');
  @override
  Object? visitAttribute(html.Attribute attribute, Object? context) =>
      throw StateError('Unexpected');
  @override
  Object? visitText(html.Text text, Object? context) =>
      throw StateError('Unexpected');
  @override
  Object? visitComment(html.Comment comment, Object? context) =>
      throw StateError('Unexpected');
  @override
  Object? visitExpansion(html.Expansion expansion, Object? context) =>
      throw StateError('Unexpected');
  @override
  Object? visitExpansionCase(
          html.ExpansionCase expansionCase, Object? context) =>
      throw StateError('Unexpected');
  @override
  Object? visitBlock(html.Block block, Object? context) =>
      throw StateError('Unexpected');
  @override
  Object? visitBlockParameter(html.BlockParameter parameter, Object? context) =>
      throw StateError('Unexpected');
  @override
  Object? visitLetDeclaration(html.LetDeclaration decl, Object? context) =>
      throw StateError('Unexpected');
}
