// Ported from angular/packages/compiler/test/i18n/i18n_parser_spec.ts

import 'package:test/test.dart';

import 'i18n_test_helpers.dart';

void main() {
  group('I18nParser', () {
    group('elements', () {
      test('should extract from elements', () {
        expect(humanizeMessages('<div i18n="m|d">text</div>'), [
          [
            ['text'],
            'm',
            'd',
            ''
          ]
        ]);
      });

      test('should extract from nested elements', () {
        expect(humanizeMessages('<div i18n="m|d">text<span><b>nested</b></span></div>'), [
          [
            [
              'text',
              '<ph tag name="START_TAG_SPAN"><ph tag name="START_BOLD_TEXT">nested</ph name="CLOSE_BOLD_TEXT"></ph name="CLOSE_TAG_SPAN">',
            ],
            'm',
            'd',
            '',
          ],
        ]);
      });

      test('should not create a message for empty elements', () {
        expect(humanizeMessages('<div i18n="m|d"></div>'), isEmpty);
      });

      test('should not create a message for plain elements', () {
        expect(humanizeMessages('<div></div>'), isEmpty);
      });

      test('should support void elements', () {
        expect(humanizeMessages('<div i18n="m|d"><p><br></p></div>'), [
          [
            [
              '<ph tag name="START_PARAGRAPH"><ph tag name="LINE_BREAK"/></ph name="CLOSE_PARAGRAPH">',
            ],
            'm',
            'd',
            '',
          ],
        ]);
      });

      test('should trim whitespace from custom ids (but not meanings)', () {
        expect(humanizeMessages('<div i18n="\n   m|d@@id\n   ">text</div>'), [
          [
            ['text'],
            '\n   m',
            'd',
            'id'
          ],
        ]);
      });
    });

    group('attributes', () {
      test('should extract from attributes outside of translatable section', () {
        expect(humanizeMessages('<div i18n-title="m|d" title="msg"></div>'), [
          [
            ['msg'],
            'm',
            'd',
            ''
          ],
        ]);
      });

      test('should extract from attributes in translatable element', () {
        expect(humanizeMessages('<div i18n><p><b i18n-title="m|d" title="msg"></b></p></div>'), [
          [
            [
              '<ph tag name="START_PARAGRAPH"><ph tag name="START_BOLD_TEXT"></ph name="CLOSE_BOLD_TEXT"></ph name="CLOSE_PARAGRAPH">',
            ],
            '',
            '',
            '',
          ],
          [
            ['msg'],
            'm',
            'd',
            ''
          ],
        ]);
      });

      test('should extract from attributes in translatable block', () {
        expect(
          humanizeMessages(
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
                '<ph tag name="START_PARAGRAPH"><ph tag name="START_BOLD_TEXT"></ph name="CLOSE_BOLD_TEXT"></ph name="CLOSE_PARAGRAPH">',
              ],
              '',
              '',
              '',
            ],
          ],
        );
      });

      test('should extract from attributes in translatable ICU', () {
        expect(
          humanizeMessages(
            '<!-- i18n -->{count, plural, =0 {<p><b i18n-title="m|d" title="msg"></b></p>}}<!-- /i18n -->',
          ),
          [
            [
              ['msg'],
              'm',
              'd',
              ''
            ],
            [
              [
                '{count, plural, =0 {[<ph tag name="START_PARAGRAPH"><ph tag name="START_BOLD_TEXT"></ph name="CLOSE_BOLD_TEXT"></ph name="CLOSE_PARAGRAPH">]}}',
              ],
              '',
              '',
              '',
            ],
          ],
        );
      });

      test('should extract from attributes in non translatable ICU', () {
        expect(
          humanizeMessages('{count, plural, =0 {<p><b i18n-title="m|d" title="msg"></b></p>}}'),
          [
            [
              ['msg'],
              'm',
              'd',
              ''
            ]
          ],
        );
      });

      test('should not create a message for empty attributes', () {
        expect(humanizeMessages('<div i18n-title="m|d" title></div>'), isEmpty);
      });
    });

    group('interpolation', () {
      test('should replace interpolation with placeholder', () {
        expect(humanizeMessages('<div i18n="m|d">before{{ exp }}after</div>'), [
          [
            ['[before, <ph name="INTERPOLATION"> exp </ph>, after]'],
            'm',
            'd',
            ''
          ],
        ]);
      });

      test('should support named interpolation', () {
        expect(humanizeMessages('<div i18n="m|d">before{{ exp //i18n(ph="teSt") }}after</div>'), [
          [
            ['[before, <ph name="TEST"> exp //i18n(ph="teSt") </ph>, after]'],
            'm',
            'd',
            ''
          ],
        ]);

        expect(humanizeMessages("<div i18n='m|d'>before{{ exp //i18n(ph='teSt') }}after</div>"), [
          [
            ["[before, <ph name=\"TEST\"> exp //i18n(ph='teSt') </ph>, after]"],
            'm',
            'd',
            ''
          ],
        ]);
      });
    });

    group('blocks', () {
      test('should extract from blocks', () {
        expect(
          humanizeMessages('''<!-- i18n: meaning1|desc1 -->message1<!-- /i18n -->
         <!-- i18n: desc2 -->message2<!-- /i18n -->
         <!-- i18n -->message3<!-- /i18n -->'''),
          [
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
          ],
        );
      });

      test('should extract all siblings', () {
        expect(humanizeMessages('<!-- i18n -->text<p>html<b>nested</b></p><!-- /i18n -->'), [
          [
            [
              'text',
              '<ph tag name="START_PARAGRAPH">html, <ph tag name="START_BOLD_TEXT">nested</ph name="CLOSE_BOLD_TEXT"></ph name="CLOSE_PARAGRAPH">',
            ],
            '',
            '',
            '',
          ],
        ]);
      });
    });

    group('ICU messages', () {
      test('should extract as ICU when single child of an element', () {
        expect(humanizeMessages('<div i18n="m|d">{count, plural, =0 {zero}}</div>'), [
          [
            ['{count, plural, =0 {[zero]}}'],
            'm',
            'd',
            ''
          ],
        ]);
      });

      test('should extract as ICU + ph when not single child of an element', () {
        expect(humanizeMessages('<div i18n="m|d">b{count, plural, =0 {zero}}a</div>'), [
          [
            ['b', '<ph icu name="ICU">{count, plural, =0 {[zero]}}</ph>', 'a'],
            'm',
            'd',
            ''
          ],
          [
            ['{count, plural, =0 {[zero]}}'],
            '',
            '',
            ''
          ],
        ]);
      });

      test('should extract as ICU + ph when wrapped in whitespace in an element', () {
        expect(humanizeMessages('<div i18n="m|d"> {count, plural, =0 {zero}} </div>'), [
          [
            [' ', '<ph icu name="ICU">{count, plural, =0 {[zero]}}</ph>', ' '],
            'm',
            'd',
            ''
          ],
          [
            ['{count, plural, =0 {[zero]}}'],
            '',
            '',
            ''
          ],
        ]);
      });

      test('should extract as ICU when single child of a block', () {
        expect(humanizeMessages('<!-- i18n:m|d -->{count, plural, =0 {zero}}<!-- /i18n -->'), [
          [
            ['{count, plural, =0 {[zero]}}'],
            'm',
            'd',
            ''
          ]
        ]);
      });

      test('should extract as ICU + ph when not single child of a block', () {
        expect(humanizeMessages('<!-- i18n:m|d -->b{count, plural, =0 {zero}}a<!-- /i18n -->'), [
          [
            ['{count, plural, =0 {[zero]}}'],
            '',
            '',
            ''
          ],
          [
            ['b', '<ph icu name="ICU">{count, plural, =0 {[zero]}}</ph>', 'a'],
            'm',
            'd',
            ''
          ],
        ]);
      });

      test('should not extract nested ICU messages', () {
        expect(
          humanizeMessages('<div i18n="m|d">b{count, plural, =0 {{sex, select, male {m}}}}a</div>'),
          [
            [
              [
                'b',
                '<ph icu name="ICU">{count, plural, =0 {[{sex, select, male {[m]}}]}}</ph>',
                'a'
              ],
              'm',
              'd',
              '',
            ],
            [
              ['{count, plural, =0 {[{sex, select, male {[m]}}]}}'],
              '',
              '',
              ''
            ],
          ],
        );
      });

      test('should preserve whitespace when preserving significant whitespace', () {
        const html = '<div i18n="m|d">{count, plural, =0 {{{   foo   }}}}</div>';
        expect(humanizeMessages(html, const [], const {}, true), [
          [
            ['{count, plural, =0 {[[<ph name="INTERPOLATION">   foo   </ph>]]}}'],
            'm',
            'd',
            ''
          ],
        ]);
      });

      test('should normalize whitespace when not preserving significant whitespace', () {
        const html = '<div i18n="m|d">{count, plural, =0 {{{   foo   }}}}</div>';
        expect(humanizeMessages(html, const [], const {}, false), [
          [
            ['{count, plural, =0 {[[, <ph name="INTERPOLATION">foo</ph>, ]]}}'],
            'm',
            'd',
            ''
          ],
        ]);
      });
    });

    group('implicit elements', () {
      test('should extract from implicit elements', () {
        expect(humanizeMessages('<b>bold</b><i>italic</i>', ['b']), [
          [
            ['bold'],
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
          humanizeMessages('<b title="bb">bold</b><i title="ii">italic</i>', [], {
            'b': ['title']
          }),
          [
            [
              ['bb'],
              '',
              '',
              ''
            ]
          ],
        );
      });
    });

    group('placeholders', () {
      test('should reuse the same placeholder name for tags', () {
        const html = '<div i18n="m|d"><p>one</p><p>two</p><p other>three</p></div>';
        expect(humanizeMessages(html), [
          [
            [
              '<ph tag name="START_PARAGRAPH">one</ph name="CLOSE_PARAGRAPH">',
              '<ph tag name="START_PARAGRAPH">two</ph name="CLOSE_PARAGRAPH">',
              '<ph tag name="START_PARAGRAPH_1">three</ph name="CLOSE_PARAGRAPH">',
            ],
            'm',
            'd',
            '',
          ],
        ]);

        expect(humanizePlaceholders(html), [
          'START_PARAGRAPH=<p>, CLOSE_PARAGRAPH=</p>, START_PARAGRAPH_1=<p other>',
        ]);
      });

      test('should reuse the same placeholder name for interpolations', () {
        const html = '<div i18n="m|d">{{ a }}{{ a }}{{ b }}</div>';
        expect(humanizeMessages(html), [
          [
            [
              '[<ph name="INTERPOLATION"> a </ph>, <ph name="INTERPOLATION"> a </ph>, <ph name="INTERPOLATION_1"> b </ph>]',
            ],
            'm',
            'd',
            '',
          ],
        ]);

        expect(humanizePlaceholders(html), [
          'INTERPOLATION={{ a }}, INTERPOLATION_1={{ b }}',
        ]);
      });

      test('should reuse the same placeholder name for icu messages', () {
        const html =
            '<div i18n="m|d">{count, plural, =0 {0}}{count, plural, =0 {0}}{count, plural, =1 {1}}</div>';

        expect(humanizeMessages(html), [
          [
            [
              '<ph icu name="ICU">{count, plural, =0 {[0]}}</ph>',
              '<ph icu name="ICU">{count, plural, =0 {[0]}}</ph>',
              '<ph icu name="ICU_1">{count, plural, =1 {[1]}}</ph>',
            ],
            'm',
            'd',
            '',
          ],
          [
            ['{count, plural, =0 {[0]}}'],
            '',
            '',
            ''
          ],
          [
            ['{count, plural, =0 {[0]}}'],
            '',
            '',
            ''
          ],
          [
            ['{count, plural, =1 {[1]}}'],
            '',
            '',
            ''
          ],
        ]);

        expect(humanizePlaceholders(html), [
          '',
          'VAR_PLURAL=count',
          'VAR_PLURAL=count',
          'VAR_PLURAL=count',
        ]);

        expect(humanizePlaceholdersToMessage(html), [
          'ICU=f0f76923009914f1b05f41042a5c7231b9496504, ICU_1=73693d1f78d0fc882f0bcbce4cb31a0aa1995cfe',
          '',
          '',
          '',
        ]);
      });

      test('should preserve whitespace when preserving significant whitespace', () {
        const html = '<div i18n="m|d">hello {{   foo   }}</div>';
        expect(humanizeMessages(html, const [], const {}, true), [
          [
            ['[hello , <ph name="INTERPOLATION">   foo   </ph>]'],
            'm',
            'd',
            ''
          ]
        ]);
      });

      test('should normalize whitespace when not preserving significant whitespace', () {
        const html = '<div i18n="m|d">hello {{   foo   }}</div>';
        expect(humanizeMessages(html, const [], const {}, false), [
          [
            ['[hello , <ph name="INTERPOLATION">foo</ph>, ]'],
            'm',
            'd',
            ''
          ]
        ]);
      });
    });
  });
}
