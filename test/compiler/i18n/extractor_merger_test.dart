// Ported from angular/packages/compiler/test/i18n/extractor_merger_spec.ts
// ignore_for_file: non_constant_identifier_names

import 'package:ngx_next/src/compiler/i18n/digest.dart';
import 'package:ngx_next/src/compiler/i18n/extractor_merger.dart';
import 'package:ngx_next/src/compiler/i18n/i18n_ast.dart' as i18n;
import 'package:ngx_next/src/compiler/i18n/serializers/serializer.dart';
import 'package:ngx_next/src/compiler/i18n/translation_bundle.dart';
import 'package:ngx_next/src/compiler/ml_parser/ast.dart' as html;
import 'package:ngx_next/src/compiler/ml_parser/html_parser.dart';
import 'package:ngx_next/src/compiler/ml_parser/lexer.dart';
import 'package:test/test.dart';

import 'i18n_test_helpers.dart' show serializeHtmlNodes;

void main() {
  setUpAll(() {
    // Silence the one-time i18n comments deprecation warning.
    i18nWarn = (_) {};
  });

  group('Extractor', () {
    group('elements', () {
      test('should extract from elements', () {
        expect(extract('<div i18n="m|d|e">text<span>nested</span></div>'), [
          [
            [
              'text',
              '<ph tag name="START_TAG_SPAN">nested</ph name="CLOSE_TAG_SPAN">'
            ],
            'm',
            'd|e',
            '',
          ],
        ]);
      });

      test('should extract from attributes', () {
        expect(
            extract(
              '<div i18n="m1|d1"><span i18n-title="m2|d2" title="single child">nested</span></div>',
            ),
            [
              [
                [
                  '<ph tag name="START_TAG_SPAN">nested</ph name="CLOSE_TAG_SPAN">'
                ],
                'm1',
                'd1',
                ''
              ],
              [
                ['single child'],
                'm2',
                'd2',
                ''
              ],
            ]);
      });

      test('should extract from attributes with id', () {
        expect(
            extract(
              '<div i18n="m1|d1@@i1"><span i18n-title="m2|d2@@i2" title="single child">nested</span></div>',
            ),
            [
              [
                [
                  '<ph tag name="START_TAG_SPAN">nested</ph name="CLOSE_TAG_SPAN">'
                ],
                'm1',
                'd1',
                'i1'
              ],
              [
                ['single child'],
                'm2',
                'd2',
                'i2'
              ],
            ]);
      });

      test('should trim whitespace from custom ids (but not meanings)', () {
        expect(extract('<div i18n="\n   m1|d1@@i1\n   ">test</div>'), [
          [
            ['test'],
            '\n   m1',
            'd1',
            'i1'
          ],
        ]);
      });

      test('should extract from attributes without meaning and with id', () {
        expect(
            extract(
              '<div i18n="d1@@i1"><span i18n-title="d2@@i2" title="single child">nested</span></div>',
            ),
            [
              [
                [
                  '<ph tag name="START_TAG_SPAN">nested</ph name="CLOSE_TAG_SPAN">'
                ],
                '',
                'd1',
                'i1'
              ],
              [
                ['single child'],
                '',
                'd2',
                'i2'
              ],
            ]);
      });

      test('should extract from attributes with id only', () {
        expect(
            extract(
              '<div i18n="@@i1"><span i18n-title="@@i2" title="single child">nested</span></div>',
            ),
            [
              [
                [
                  '<ph tag name="START_TAG_SPAN">nested</ph name="CLOSE_TAG_SPAN">'
                ],
                '',
                '',
                'i1'
              ],
              [
                ['single child'],
                '',
                '',
                'i2'
              ],
            ]);
      });

      test('should extract from ICU messages', () {
        expect(
            extract(
              '<div i18n="m|d">{count, plural, =0 { <p i18n-title i18n-desc title="title" desc="desc"></p>}}</div>',
            ),
            [
              [
                [
                  '{count, plural, =0 {[<ph tag name="START_PARAGRAPH"></ph name="CLOSE_PARAGRAPH">]}}'
                ],
                'm',
                'd',
                '',
              ],
              [
                ['title'],
                '',
                '',
                ''
              ],
              [
                ['desc'],
                '',
                '',
                ''
              ],
            ]);
      });

      test('should not create a message for empty elements', () {
        expect(extract('<div i18n="m|d"></div>'), []);
      });

      test('should not create a message for placeholder-only elements', () {
        expect(extract('<div i18n="m|d">{{ foo }}</div>'), []);
      });

      test('should ignore implicit elements in translatable elements', () {
        expect(extract('<div i18n="m|d"><p></p></div>', ['p']), [
          [
            ['<ph tag name="START_PARAGRAPH"></ph name="CLOSE_PARAGRAPH">'],
            'm',
            'd',
            ''
          ],
        ]);
      });
    });

    group('blocks', () {
      test('should extract from elements inside blocks', () {
        expect(
            extract(
              '@switch (value) {' +
                  '@case (1) {<div i18n="a|b|c">one <span>nested</span></div>}' +
                  '@case (2) {<strong i18n="d|e|f">two <span>nested</span></strong>}' +
                  '@default {<strong i18n="g|h|i">default <span>nested</span></strong>}' +
                  '}',
            ),
            [
              [
                [
                  'one ',
                  '<ph tag name="START_TAG_SPAN">nested</ph name="CLOSE_TAG_SPAN">'
                ],
                'a',
                'b|c',
                '',
              ],
              [
                [
                  'two ',
                  '<ph tag name="START_TAG_SPAN">nested</ph name="CLOSE_TAG_SPAN">'
                ],
                'd',
                'e|f',
                '',
              ],
              [
                [
                  'default ',
                  '<ph tag name="START_TAG_SPAN">nested</ph name="CLOSE_TAG_SPAN">'
                ],
                'g',
                'h|i',
                '',
              ],
            ]);
      });

      test('should extract from i18n comment blocks inside blocks', () {
        expect(
            extract(
              '@switch (value) {' +
                  '@case (1) {<!-- i18n: oneMeaning|oneDesc -->one message<!-- /i18n -->}' +
                  '@case (2) {<!-- i18n: twoMeaning|twoDesc -->two message<!-- /i18n -->}' +
                  '@default {<!-- i18n: defaultMeaning|defaultDesc -->default message<!-- /i18n -->}' +
                  '}',
            ),
            [
              [
                ['one message'],
                'oneMeaning',
                'oneDesc',
                ''
              ],
              [
                ['two message'],
                'twoMeaning',
                'twoDesc',
                ''
              ],
              [
                ['default message'],
                'defaultMeaning',
                'defaultDesc',
                ''
              ],
            ]);
      });

      test('should extract ICUs from elements inside blocks', () {
        expect(
            extract(
              '@switch (value) {' +
                  '@case (1) {<div i18n="a|b">{count, plural, =0 {oneText}}</div>}' +
                  '@case (2) {<div i18n="c|d">{count, plural, =0 {twoText}}</div>}' +
                  '@default {<div i18n="e|f">{count, plural, =0 {defaultText}}</div>}' +
                  '}',
            ),
            [
              [
                ['{count, plural, =0 {[oneText]}}'],
                'a',
                'b',
                ''
              ],
              [
                ['{count, plural, =0 {[twoText]}}'],
                'c',
                'd',
                ''
              ],
              [
                ['{count, plural, =0 {[defaultText]}}'],
                'e',
                'f',
                ''
              ],
            ]);
      });

      test('should not extract messages from ICUs directly inside blocks', () {
        const expression = '{count, plural, =0 {text}}';

        expect(
            extract(
              '''@switch (value) {''' +
                  '''@case (1) {${expression}}''' +
                  '''@case (2) {${expression}}''' +
                  '''@default {${expression}}''' +
                  '''}''',
            ),
            []);
      });

      test('should handle blocks inside of translated elements', () {
        expect(
            extract(
                '<span i18n="a|b|c">@if (cond) {main content} @else {else content}</span>`'),
            [
              [
                [
                  '<ph block name="START_BLOCK_IF">main content</ph name="CLOSE_BLOCK_IF">',
                  ' ',
                  '<ph block name="START_BLOCK_ELSE">else content</ph name="CLOSE_BLOCK_ELSE">',
                ],
                'a',
                'b|c',
                '',
              ],
            ]);
      });
    });

    group('i18n comment blocks', () {
      test('should extract from blocks', () {
        expect(extract('''<!-- i18n: meaning1|desc1 -->message1<!-- /i18n -->
           <!-- i18n: desc2 -->message2<!-- /i18n -->
           <!-- i18n -->message3<!-- /i18n -->
           <!-- i18n: meaning4|desc4@@id4 -->message4<!-- /i18n -->
           <!-- i18n: @@id5 -->message5<!-- /i18n -->'''), [
          [
            ['message1'],
            'meaning1',
            'desc1',
            ''
          ],
          [
            ['message2'],
            '',
            'desc2',
            ''
          ],
          [
            ['message3'],
            '',
            '',
            ''
          ],
          [
            ['message4'],
            'meaning4',
            'desc4',
            'id4'
          ],
          [
            ['message5'],
            '',
            '',
            'id5'
          ],
        ]);
      });

      test('should ignore implicit elements in blocks', () {
        expect(extract('<!-- i18n:m|d --><p></p><!-- /i18n -->', ['p']), [
          [
            ['<ph tag name="START_PARAGRAPH"></ph name="CLOSE_PARAGRAPH">'],
            'm',
            'd',
            ''
          ],
        ]);
      });

      test('should extract siblings', () {
        expect(
            extract(
              '''<!-- i18n -->text<p>html<b>nested</b></p>{count, plural, =0 {<span>html</span>}}{{interp}}<!-- /i18n -->''',
            ),
            [
              [
                [
                  '{count, plural, =0 {[<ph tag name="START_TAG_SPAN">html</ph name="CLOSE_TAG_SPAN">]}}'
                ],
                '',
                '',
                '',
              ],
              [
                [
                  'text',
                  '<ph tag name="START_PARAGRAPH">html, <ph tag' +
                      ' name="START_BOLD_TEXT">nested</ph name="CLOSE_BOLD_TEXT"></ph name="CLOSE_PARAGRAPH">',
                  '<ph icu name="ICU">{count, plural, =0 {[<ph tag' +
                      ' name="START_TAG_SPAN">html</ph name="CLOSE_TAG_SPAN">]}}</ph>',
                  '[<ph name="INTERPOLATION">interp</ph>]',
                ],
                '',
                '',
                '',
              ],
            ]);
      });

      test('should ignore other comments', () {
        expect(
            extract(
                '''<!-- i18n: meaning1|desc1@@id1 --><!-- other -->message1<!-- /i18n -->'''),
            [
              [
                ['message1'],
                'meaning1',
                'desc1',
                'id1'
              ]
            ]);
      });

      test('should not create a message for empty blocks', () {
        expect(extract('''<!-- i18n: meaning1|desc1 --><!-- /i18n -->'''), []);
      });
    });

    group('ICU messages', () {
      test('should extract ICU messages from translatable elements', () {
        // single message when ICU is the only children
        expect(extract('<div i18n="m|d">{count, plural, =0 {text}}</div>'), [
          [
            ['{count, plural, =0 {[text]}}'],
            'm',
            'd',
            ''
          ],
        ]);

        // single message when ICU is the only (implicit) children
        expect(extract('<div>{count, plural, =0 {text}}</div>', ['div']), [
          [
            ['{count, plural, =0 {[text]}}'],
            '',
            '',
            ''
          ],
        ]);

        // one message for the element content and one message for the ICU
        expect(
            extract(
                '<div i18n="m|d@@i">before{count, plural, =0 {text}}after</div>'),
            [
              [
                [
                  'before',
                  '<ph icu name="ICU">{count, plural, =0 {[text]}}</ph>',
                  'after'
                ],
                'm',
                'd',
                'i',
              ],
              [
                ['{count, plural, =0 {[text]}}'],
                '',
                '',
                ''
              ],
            ]);
      });

      test('should extract ICU messages from translatable block', () {
        // single message when ICU is the only children
        expect(
            extract(
                '<!-- i18n:m|d -->{count, plural, =0 {text}}<!-- /i18n -->'),
            [
              [
                ['{count, plural, =0 {[text]}}'],
                'm',
                'd',
                ''
              ],
            ]);

        // one message for the block content and one message for the ICU
        expect(
            extract(
                '<!-- i18n:m|d -->before{count, plural, =0 {text}}after<!-- /i18n -->'),
            [
              [
                ['{count, plural, =0 {[text]}}'],
                '',
                '',
                ''
              ],
              [
                [
                  'before',
                  '<ph icu name="ICU">{count, plural, =0 {[text]}}</ph>',
                  'after'
                ],
                'm',
                'd',
                ''
              ],
            ]);
      });

      test('should not extract ICU messages outside of i18n sections', () {
        expect(extract('{count, plural, =0 {text}}'), []);
      });

      test('should ignore nested ICU messages', () {
        expect(
            extract(
                '<div i18n="m|d">{count, plural, =0 { {sex, select, male {m}} }}</div>'),
            [
              [
                ['{count, plural, =0 {[{sex, select, male {[m]}},  ]}}'],
                'm',
                'd',
                ''
              ]
            ]);
      });

      test('should ignore implicit elements in non translatable ICU messages',
          () {
        expect(
            extract(
              '<div i18n="m|d@@i">{count, plural, =0 { {sex, select, male {<p>ignore</p>}}' +
                  ' }}</div>',
              ['p'],
            ),
            [
              [
                [
                  '{count, plural, =0 {[{sex, select, male {[<ph tag name="START_PARAGRAPH">ignore</ph name="CLOSE_PARAGRAPH">]}},  ]}}',
                ],
                'm',
                'd',
                'i',
              ],
            ]);
      });

      test('should ignore implicit elements in non translatable ICU messages 2',
          () {
        expect(
          extract('{count, plural, =0 { {sex, select, male {<p>ignore</p>}} }}',
              ['p']),
          [],
        );
      });
    });

    group('attributes', () {
      test('should extract from attributes outside of translatable sections',
          () {
        expect(extract('<div i18n-title="m|d@@i" title="msg"></div>'), [
          [
            ['msg'],
            'm',
            'd',
            'i'
          ],
        ]);
      });

      test('should extract from attributes in translatable elements', () {
        expect(
            extract(
                '<div i18n><p><b i18n-title="m|d@@i" title="msg"></b></p></div>'),
            [
              [
                [
                  '<ph tag name="START_PARAGRAPH"><ph tag name="START_BOLD_TEXT"></ph' +
                      ' name="CLOSE_BOLD_TEXT"></ph name="CLOSE_PARAGRAPH">',
                ],
                '',
                '',
                '',
              ],
              [
                ['msg'],
                'm',
                'd',
                'i'
              ],
            ]);
      });

      test('should extract from attributes in translatable blocks', () {
        expect(
            extract(
                '<!-- i18n --><p><b i18n-title="m|d" title="msg"></b></p><!-- /i18n -->'),
            [
              [
                ['msg'],
                'm',
                'd',
                ''
              ],
              [
                [
                  '<ph tag name="START_PARAGRAPH"><ph tag name="START_BOLD_TEXT"></ph' +
                      ' name="CLOSE_BOLD_TEXT"></ph name="CLOSE_PARAGRAPH">',
                ],
                '',
                '',
                '',
              ],
            ]);
      });

      test('should extract from attributes in translatable ICUs', () {
        expect(
            extract(
                '''<!-- i18n -->{count, plural, =0 {<p><b i18n-title="m|d@@i"
                   title="msg"></b></p>}}<!-- /i18n -->'''),
            [
              [
                ['msg'],
                'm',
                'd',
                'i'
              ],
              [
                [
                  '{count, plural, =0 {[<ph tag name="START_PARAGRAPH"><ph tag' +
                      ' name="START_BOLD_TEXT"></ph name="CLOSE_BOLD_TEXT"></ph name="CLOSE_PARAGRAPH">]}}',
                ],
                '',
                '',
                '',
              ],
            ]);
      });

      test('should extract from attributes in non translatable ICUs', () {
        expect(
            extract(
                '{count, plural, =0 {<p><b i18n-title="m|d" title="msg"></b></p>}}'),
            [
              [
                ['msg'],
                'm',
                'd',
                ''
              ],
            ]);
      });

      test('should not create a message for empty attributes', () {
        expect(extract('<div i18n-title="m|d" title></div>'), []);
      });

      test('should not create a message for placeholder-only attributes', () {
        expect(extract('<div i18n-title="m|d" title="{{ foo }}"></div>'), []);
      });
    });

    group('implicit elements', () {
      test('should extract from implicit elements', () {
        expect(extract('<b>bold</b><i>italic</i>', ['b']), [
          [
            ['bold'],
            '',
            '',
            ''
          ]
        ]);
      });

      test('should allow nested implicit elements', () {
        late List<List<Object>> result;

        expect(() {
          result = extract('<div>outer<div>inner</div></div>', ['div']);
        }, returnsNormally);

        expect(result, [
          [
            [
              'outer',
              '<ph tag name="START_TAG_DIV">inner</ph name="CLOSE_TAG_DIV">'
            ],
            '',
            '',
            ''
          ],
        ]);
      });
    });

    group('implicit attributes', () {
      test('should extract implicit attributes', () {
        expect(
            extract('<b title="bb">bold</b><i title="ii">italic</i>', [], {
              'b': ['title']
            }),
            [
              [
                ['bb'],
                '',
                '',
                ''
              ]
            ]);
      });
    });

    group('errors', () {
      group('elements', () {
        test('should report nested translatable elements', () {
          expect(extractErrors('''<p i18n><b i18n></b></p>'''), [
            [
              'Could not mark an element as translatable inside a translatable section',
              '<b i18n></b>',
            ],
          ]);
        });

        test('should report translatable elements in implicit elements', () {
          expect(extractErrors('''<p><b i18n></b></p>''', ['p']), [
            [
              'Could not mark an element as translatable inside a translatable section',
              '<b i18n></b>',
            ],
          ]);
        });

        test('should report translatable elements in translatable blocks', () {
          expect(extractErrors('''<!-- i18n --><b i18n></b><!-- /i18n -->'''), [
            [
              'Could not mark an element as translatable inside a translatable section',
              '<b i18n></b>',
            ],
          ]);
        });
      });

      group('blocks', () {
        test('should report nested blocks', () {
          expect(
              extractErrors(
                  '''<!-- i18n --><!-- i18n --><!-- /i18n --><!-- /i18n -->'''),
              [
                [
                  'Could not start a block inside a translatable section',
                  '<!-- i18n -->'
                ],
                ['Trying to close an unopened block', '<!-- /i18n -->'],
              ]);
        });

        test('should report unclosed blocks', () {
          expect(extractErrors('''<!-- i18n -->'''), [
            ['Unclosed block', '<!-- i18n -->']
          ]);
        });

        test('should report translatable blocks in translatable elements', () {
          expect(extractErrors('''<p i18n><!-- i18n --><!-- /i18n --></p>'''), [
            [
              'Could not start a block inside a translatable section',
              '<!-- i18n -->'
            ],
            ['Trying to close an unopened block', '<!-- /i18n -->'],
          ]);
        });

        test('should report translatable blocks in implicit elements', () {
          expect(
              extractErrors('''<p><!-- i18n --><!-- /i18n --></p>''', ['p']), [
            [
              'Could not start a block inside a translatable section',
              '<!-- i18n -->'
            ],
            ['Trying to close an unopened block', '<!-- /i18n -->'],
          ]);
        });

        test(
            'should report when start and end of a block are not at the same level',
            () {
          expect(extractErrors('''<!-- i18n --><p><!-- /i18n --></p>'''), [
            [
              'I18N blocks should not cross element boundaries',
              '<!-- /i18n -->'
            ],
            ['Unclosed block', '<p><!-- /i18n --></p>'],
          ]);

          expect(extractErrors('''<p><!-- i18n --></p><!-- /i18n -->'''), [
            [
              'I18N blocks should not cross element boundaries',
              '<!-- /i18n -->'
            ],
            ['Unclosed block', '<!-- /i18n -->'],
          ]);
        });
      });
    });
  });

  group('Merger', () {
    group('elements', () {
      test('should merge elements', () {
        const HTML = '''<p i18n="m|d">foo</p>''';
        expect(fakeTranslate(HTML), '<p>**foo**</p>');
      });

      test('should merge nested elements', () {
        const HTML =
            '''<div>before<p i18n="m|d">foo</p><!-- comment --></div>''';
        expect(fakeTranslate(HTML), '<div>before<p>**foo**</p></div>');
      });

      test('should merge empty messages', () {
        const HTML = '''<div i18n>some element</div>''';
        final htmlNodes = parseHtml(HTML);
        final messages = extractMessages(
          htmlNodes,
          [],
          {},
          /* preserveSignificantWhitespace */ true,
        ).messages;

        expect(messages.length, 1);
        final i18nMsgMap = I18nNodesByMsgId();
        i18nMsgMap[digest(messages[0])] = [];
        final translations = TranslationBundle(i18nMsgMap, null, digest);

        final output = mergeTranslations(htmlNodes, translations, [], {});
        expect(output.errors, isEmpty);

        expect(
            serializeHtmlNodes(output.rootNodes).join(''), '''<div></div>''');
      });
    });

    group('i18n comment blocks', () {
      test('should console.warn if we use i18n comments', () {
        // TODO(ocombe): expect a warning message when we have a proper log service
        // ngx: the warning goes through the overridable `i18nWarn` hook, once per process.
        final warnings = <String>[];
        final previous = i18nWarn;
        i18nWarn = warnings.add;
        resetI18nCommentsWarning();
        try {
          extract(
              '<!-- i18n --><p><b i18n-title="m|d" title="msg"></b></p><!-- /i18n -->');
          extract(
              '<!-- i18n --><p><b i18n-title="m|d" title="msg"></b></p><!-- /i18n -->');
        } finally {
          i18nWarn = previous;
        }
        expect(warnings.length, 1);
        expect(warnings[0], startsWith('I18n comments are deprecated'));
      });

      test('should merge blocks', () {
        const HTML =
            '''before<!-- i18n --><p>foo</p><span><i>bar</i></span><!-- /i18n -->after''';
        expect(
          fakeTranslate(HTML),
          'before**[ph tag name="START_PARAGRAPH">foo[/ph name="CLOSE_PARAGRAPH">[ph tag' +
              ' name="START_TAG_SPAN">[ph tag name="START_ITALIC_TEXT">bar[/ph' +
              ' name="CLOSE_ITALIC_TEXT">[/ph name="CLOSE_TAG_SPAN">**after',
        );
      });

      test('should merge nested blocks', () {
        const HTML =
            '''<div>before<!-- i18n --><p>foo</p><span><i>bar</i></span><!-- /i18n -->after</div>''';
        expect(
          fakeTranslate(HTML),
          '<div>before**[ph tag name="START_PARAGRAPH">foo[/ph name="CLOSE_PARAGRAPH">[ph' +
              ' tag name="START_TAG_SPAN">[ph tag name="START_ITALIC_TEXT">bar[/ph' +
              ' name="CLOSE_ITALIC_TEXT">[/ph name="CLOSE_TAG_SPAN">**after</div>',
        );
      });
    });

    group('attributes', () {
      test('should merge attributes', () {
        const HTML = '''<p i18n-title="m|d" title="foo"></p>''';
        expect(fakeTranslate(HTML), '<p title="**foo**"></p>');
      });

      test('should merge attributes with ids', () {
        const HTML = '''<p i18n-title="@@id" title="foo"></p>''';
        expect(fakeTranslate(HTML), '<p title="**foo**"></p>');
      });

      test('should merge nested attributes', () {
        const HTML =
            '''<div>{count, plural, =0 {<p i18n-title title="foo"></p>}}</div>''';
        expect(
          fakeTranslate(HTML),
          '<div>{count, plural, =0 {<p title="**foo**"></p>}}</div>',
        );
      });

      test('should merge attributes without values', () {
        const HTML = '''<p i18n-title="m|d" title=""></p>''';
        expect(fakeTranslate(HTML), '<p title=""></p>');
      });

      test('should merge empty attributes', () {
        const HTML =
            '''<div i18n-title title="some attribute">some element</div>''';
        final htmlNodes = parseHtml(HTML);
        final messages = extractMessages(
          htmlNodes,
          [],
          {},
          /* preserveSignificantWhitespace */ true,
        ).messages;

        expect(messages.length, 1);
        final i18nMsgMap = I18nNodesByMsgId();
        i18nMsgMap[digest(messages[0])] = [];
        final translations = TranslationBundle(i18nMsgMap, null, digest);

        final output = mergeTranslations(htmlNodes, translations, [], {});
        expect(output.errors, isEmpty);

        expect(
          serializeHtmlNodes(output.rootNodes).join(''),
          '''<div title="">some element</div>''',
        );
      });
    });

    group('no translations', () {
      test('should remove i18n attributes', () {
        const HTML = '''<p i18n="m|d">foo</p>''';
        expect(fakeNoTranslate(HTML), '<p>foo</p>');
      });

      test('should remove i18n- attributes', () {
        const HTML = '''<p i18n-title="m|d" title="foo"></p>''';
        expect(fakeNoTranslate(HTML), '<p title="foo"></p>');
      });

      test('should remove i18n comment blocks', () {
        const HTML =
            '''before<!-- i18n --><p>foo</p><span><i>bar</i></span><!-- /i18n -->after''';
        expect(fakeNoTranslate(HTML),
            'before<p>foo</p><span><i>bar</i></span>after');
      });

      test('should remove nested i18n markup', () {
        const HTML =
            '''<!-- i18n --><span someAttr="ok">foo</span><div>{count, plural, =0 {<p i18n-title title="foo"></p>}}</div><!-- /i18n -->''';
        expect(
          fakeNoTranslate(HTML),
          '<span someAttr="ok">foo</span><div>{count, plural, =0 {<p title="foo"></p>}}</div>',
        );
      });
    });
  });
}

List<html.Node> parseHtml(String html) {
  final htmlParser = HtmlParser();
  final parseResult = htmlParser.parse(html, 'extractor spec',
      const TokenizeOptions(tokenizeExpansionForms: true));
  if (parseResult.errors.length > 1) {
    throw StateError(
        'unexpected parse errors: ${parseResult.errors.join('\n')}');
  }
  return parseResult.rootNodes;
}

String fakeTranslate(
  String content, [
  List<String> implicitTags = const [],
  Map<String, List<String>> implicitAttrs = const {},
]) {
  final htmlNodes = parseHtml(content);
  final messages = extractMessages(
    htmlNodes,
    implicitTags,
    implicitAttrs,
    /* preserveSignificantWhitespace */ true,
  ).messages;

  final i18nMsgMap = I18nNodesByMsgId();
  final span = htmlNodes[0].sourceSpan; // TS: `null!`

  for (final message in messages) {
    final id = digest(message);
    final text = serializeNodes(message.nodes).join('').replaceAll('<', '[');
    i18nMsgMap[id] = [i18n.Text('**$text**', span)];
  }

  final translationBundle = TranslationBundle(i18nMsgMap, null, digest);
  final output = mergeTranslations(
      htmlNodes, translationBundle, implicitTags, implicitAttrs);
  expect(output.errors, isEmpty);

  return serializeHtmlNodes(output.rootNodes).join('');
}

String fakeNoTranslate(
  String content, [
  List<String> implicitTags = const [],
  Map<String, List<String>> implicitAttrs = const {},
]) {
  final htmlNodes = parseHtml(content);
  final translationBundle = TranslationBundle(
    I18nNodesByMsgId(),
    null,
    digest,
    null,
    MissingTranslationStrategy.ignore,
  );
  final output = mergeTranslations(
      htmlNodes, translationBundle, implicitTags, implicitAttrs);
  expect(output.errors, isEmpty);

  return serializeHtmlNodes(output.rootNodes).join('');
}

List<List<Object>> extract(
  String html, [
  List<String> implicitTags = const [],
  Map<String, List<String>> implicitAttrs = const {},
]) {
  final result = extractMessages(
    parseHtml(html),
    implicitTags,
    implicitAttrs,
    /* preserveSignificantWhitespace */ true,
  );

  if (result.errors.isNotEmpty) {
    throw StateError('unexpected errors: ${result.errors.join('\n')}');
  }

  return [
    for (final message in result.messages)
      [
        serializeNodes(message.nodes),
        message.meaning,
        message.description,
        message.id
      ],
  ];
}

List<List<String>> extractErrors(
  String html, [
  List<String> implicitTags = const [],
  Map<String, List<String>> implicitAttrs = const {},
]) {
  final errors = extractMessages(
    parseHtml(html),
    implicitTags,
    implicitAttrs,
    /* preserveSignificantWhitespace */ true,
  ).errors;

  return [
    for (final e in errors) [e.msg, e.span.toString()],
  ];
}
