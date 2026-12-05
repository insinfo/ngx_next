// Ported from angular/packages/compiler/test/ml_parser/lexer_spec.ts
//
// Mechanically converted from the TypeScript spec (see the port notes in
// lib/src/compiler/ml_parser/); a few cases were adapted by hand.

import 'package:ngx_next/src/compiler/ml_parser/html_tags.dart';
import 'package:ngx_next/src/compiler/ml_parser/lexer.dart';
import 'package:ngx_next/src/compiler/ml_parser/tokens.dart';
import 'package:ngx_next/src/compiler/parse_util.dart';
import 'package:test/test.dart';

void main() {
  group('line/column numbers', () {
    test('should work without newlines', () {
      expect(tokenizeAndHumanizeLineColumn('<t>a</t>'), [
        [TokenType.TAG_OPEN_START, '0:0'],
        [TokenType.TAG_OPEN_END, '0:2'],
        [TokenType.TEXT, '0:3'],
        [TokenType.TAG_CLOSE, '0:4'],
        [TokenType.EOF, '0:8'],
      ]);
    });

    test('should work with one newline', () {
      expect(tokenizeAndHumanizeLineColumn('<t>\na</t>'), [
        [TokenType.TAG_OPEN_START, '0:0'],
        [TokenType.TAG_OPEN_END, '0:2'],
        [TokenType.TEXT, '0:3'],
        [TokenType.TAG_CLOSE, '1:1'],
        [TokenType.EOF, '1:5'],
      ]);
    });

    test('should work with multiple newlines', () {
      expect(tokenizeAndHumanizeLineColumn('<t\n>\na</t>'), [
        [TokenType.TAG_OPEN_START, '0:0'],
        [TokenType.TAG_OPEN_END, '1:0'],
        [TokenType.TEXT, '1:1'],
        [TokenType.TAG_CLOSE, '2:1'],
        [TokenType.EOF, '2:5'],
      ]);
    });

    test('should work with CR and LF', () {
      expect(tokenizeAndHumanizeLineColumn('<t\n>\r\na\r</t>'), [
        [TokenType.TAG_OPEN_START, '0:0'],
        [TokenType.TAG_OPEN_END, '1:0'],
        [TokenType.TEXT, '1:1'],
        [TokenType.TAG_CLOSE, '2:1'],
        [TokenType.EOF, '2:5'],
      ]);
    });

    test('should skip over leading trivia for source-span start', () {
      expect(
          tokenizeAndHumanizeFullStart('<t>\n \t a</t>',
              TokenizeOptions(leadingTriviaChars: ['\n', ' ', '\t'])),
          [
            [TokenType.TAG_OPEN_START, '0:0', '0:0'],
            [TokenType.TAG_OPEN_END, '0:2', '0:2'],
            [TokenType.TEXT, '1:3', '0:3'],
            [TokenType.TAG_CLOSE, '1:4', '1:4'],
            [TokenType.EOF, '1:8', '1:8'],
          ]);
    });
  });

  group('content ranges', () {
    test('should only process the text within the range', () {
      expect(
          tokenizeAndHumanizeSourceSpans(
            'pre 1\npre 2\npre 3 `line 1\nline 2\nline 3` post 1\n post 2\n post 3',
            TokenizeOptions(
                range: LexerRange(
                    startPos: 19, startLine: 2, startCol: 7, endPos: 39)),
          ),
          [
            [TokenType.TEXT, 'line 1\nline 2\nline 3'],
            [TokenType.EOF, ''],
          ]);
    });

    test('should take into account preceding (non-processed) lines and columns',
        () {
      expect(
          tokenizeAndHumanizeLineColumn(
            'pre 1\npre 2\npre 3 `line 1\nline 2\nline 3` post 1\n post 2\n post 3',
            TokenizeOptions(
                range: LexerRange(
                    startPos: 19, startLine: 2, startCol: 7, endPos: 39)),
          ),
          [
            [TokenType.TEXT, '2:7'],
            [TokenType.EOF, '4:6'],
          ]);
    });
  });

  group('comments', () {
    test('should parse comments', () {
      expect(tokenizeAndHumanizeParts('<!--t\ne\rs\r\nt-->'), [
        [TokenType.COMMENT_START],
        [TokenType.RAW_TEXT, 't\ne\ns\nt'],
        [TokenType.COMMENT_END],
        [TokenType.EOF],
      ]);
    });

    test('should store the locations', () {
      expect(tokenizeAndHumanizeSourceSpans('<!--t\ne\rs\r\nt-->'), [
        [TokenType.COMMENT_START, '<!--'],
        [TokenType.RAW_TEXT, 't\ne\rs\r\nt'],
        [TokenType.COMMENT_END, '-->'],
        [TokenType.EOF, ''],
      ]);
    });

    test('should report <!- without -', () {
      expect(tokenizeAndHumanizeErrors('<!-a'), [
        ['Unexpected character "a"', '0:3']
      ]);
    });

    test('should report missing end comment', () {
      expect(tokenizeAndHumanizeErrors('<!--'), [
        ['Unexpected character "EOF"', '0:4']
      ]);
    });

    test('should accept comments finishing by too many dashes (even number)',
        () {
      expect(tokenizeAndHumanizeSourceSpans('<!-- test ---->'), [
        [TokenType.COMMENT_START, '<!--'],
        [TokenType.RAW_TEXT, ' test --'],
        [TokenType.COMMENT_END, '-->'],
        [TokenType.EOF, ''],
      ]);
    });

    test('should accept comments finishing by too many dashes (odd number)',
        () {
      expect(tokenizeAndHumanizeSourceSpans('<!-- test --->'), [
        [TokenType.COMMENT_START, '<!--'],
        [TokenType.RAW_TEXT, ' test -'],
        [TokenType.COMMENT_END, '-->'],
        [TokenType.EOF, ''],
      ]);
    });
  });

  group('doctype', () {
    test('should parse doctypes', () {
      expect(tokenizeAndHumanizeParts('<!DOCTYPE html>'), [
        [TokenType.DOC_TYPE, 'DOCTYPE html'],
        [TokenType.EOF],
      ]);
    });

    test('should store the locations', () {
      expect(tokenizeAndHumanizeSourceSpans('<!DOCTYPE html>'), [
        [TokenType.DOC_TYPE, '<!DOCTYPE html>'],
        [TokenType.EOF, ''],
      ]);
    });

    test('should report missing end doctype', () {
      expect(tokenizeAndHumanizeErrors('<!'), [
        ['Unexpected character "EOF"', '0:2']
      ]);
    });
  });

  group('processing instructions', () {
    test('should parse a processing instruction', () {
      expect(
          tokenizeAndHumanizeParts('<?xml version="1.0" encoding="UTF-8"?>'), [
        [
          TokenType.PROCESSING_INSTRUCTION,
          'xml version="1.0" encoding="UTF-8"'
        ],
        [TokenType.EOF],
      ]);
    });

    test('should parse a processing instruction ending with > instead of ?>',
        () {
      expect(
          tokenizeAndHumanizeParts('<?xml version="1.0" encoding="UTF-8">'), [
        [
          TokenType.PROCESSING_INSTRUCTION,
          'xml version="1.0" encoding="UTF-8"'
        ],
        [TokenType.EOF],
      ]);
    });

    test('should parse a processing instruction surrounded by other content',
        () {
      expect(
          tokenizeAndHumanizeParts(
              '<!DOCTYPE html>\n<?xml version="1.0" encoding="UTF-8"?> hello'),
          [
            [TokenType.DOC_TYPE, 'DOCTYPE html'],
            [TokenType.TEXT, '\n'],
            [
              TokenType.PROCESSING_INSTRUCTION,
              'xml version="1.0" encoding="UTF-8"'
            ],
            [TokenType.TEXT, ' hello'],
            [TokenType.EOF],
          ]);
    });

    test(
        'should parse a processing instruction that contains question marks inside quoted content',
        () {
      expect(
          tokenizeAndHumanizeParts('<?xml version="?" encoding="UTF?>-8"?>'), [
        [
          TokenType.PROCESSING_INSTRUCTION,
          'xml version="?" encoding="UTF?>-8"'
        ],
        [TokenType.EOF],
      ]);
    });

    test('should store the location of a processing instruction', () {
      expect(
          tokenizeAndHumanizeSourceSpans(
              '<?xml version="1.0" encoding="UTF-8"?>'),
          [
            [
              TokenType.PROCESSING_INSTRUCTION,
              '<?xml version="1.0" encoding="UTF-8"?>'
            ],
            [TokenType.EOF, ''],
          ]);
    });

    test('should report missing end of a processing instruction', () {
      expect(tokenizeAndHumanizeErrors('<?'), [
        ['Unexpected character "EOF"', '0:2']
      ]);
    });
  });

  group('CDATA', () {
    test('should parse CDATA', () {
      expect(tokenizeAndHumanizeParts('<![CDATA[t\ne\rs\r\nt]]>'), [
        [TokenType.CDATA_START],
        [TokenType.RAW_TEXT, 't\ne\ns\nt'],
        [TokenType.CDATA_END],
        [TokenType.EOF],
      ]);
    });

    test('should store the locations', () {
      expect(tokenizeAndHumanizeSourceSpans('<![CDATA[t\ne\rs\r\nt]]>'), [
        [TokenType.CDATA_START, '<![CDATA['],
        [TokenType.RAW_TEXT, 't\ne\rs\r\nt'],
        [TokenType.CDATA_END, ']]>'],
        [TokenType.EOF, ''],
      ]);
    });

    test('should report <![ without CDATA[', () {
      expect(tokenizeAndHumanizeErrors('<![a'), [
        ['Unexpected character "a"', '0:3']
      ]);
    });

    test('should report missing end cdata', () {
      expect(tokenizeAndHumanizeErrors('<![CDATA['), [
        ['Unexpected character "EOF"', '0:9'],
      ]);
    });
  });

  group('open tags', () {
    test('should parse open tags without prefix', () {
      expect(tokenizeAndHumanizeParts('<test>'), [
        [TokenType.TAG_OPEN_START, '', 'test'],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse namespace prefix', () {
      expect(tokenizeAndHumanizeParts('<ns1:test>'), [
        [TokenType.TAG_OPEN_START, 'ns1', 'test'],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse void tags', () {
      expect(tokenizeAndHumanizeParts('<test/>'), [
        [TokenType.TAG_OPEN_START, '', 'test'],
        [TokenType.TAG_OPEN_END_VOID],
        [TokenType.EOF],
      ]);
    });

    test('should allow whitespace after the tag name', () {
      expect(tokenizeAndHumanizeParts('<test >'), [
        [TokenType.TAG_OPEN_START, '', 'test'],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should store the locations', () {
      expect(tokenizeAndHumanizeSourceSpans('<test>'), [
        [TokenType.TAG_OPEN_START, '<test'],
        [TokenType.TAG_OPEN_END, '>'],
        [TokenType.EOF, ''],
      ]);
    });

    group('tags', () {
      test('terminated with EOF', () {
        expect(tokenizeAndHumanizeSourceSpans('<div'), [
          [TokenType.INCOMPLETE_TAG_OPEN, '<div'],
          [TokenType.EOF, ''],
        ]);
      });

      test('after tag name', () {
        expect(tokenizeAndHumanizeSourceSpans('<div<span><div</span>'), [
          [TokenType.INCOMPLETE_TAG_OPEN, '<div'],
          [TokenType.TAG_OPEN_START, '<span'],
          [TokenType.TAG_OPEN_END, '>'],
          [TokenType.INCOMPLETE_TAG_OPEN, '<div'],
          [TokenType.TAG_CLOSE, '</span>'],
          [TokenType.EOF, ''],
        ]);
      });

      test('in attribute', () {
        expect(
            tokenizeAndHumanizeSourceSpans('<div class="hi" sty<span></span>'),
            [
              [TokenType.INCOMPLETE_TAG_OPEN, '<div'],
              [TokenType.ATTR_NAME, 'class'],
              [TokenType.ATTR_QUOTE, '"'],
              [TokenType.ATTR_VALUE_TEXT, 'hi'],
              [TokenType.ATTR_QUOTE, '"'],
              [TokenType.ATTR_NAME, 'sty'],
              [TokenType.TAG_OPEN_START, '<span'],
              [TokenType.TAG_OPEN_END, '>'],
              [TokenType.TAG_CLOSE, '</span>'],
              [TokenType.EOF, ''],
            ]);
      });

      test('after quote', () {
        expect(tokenizeAndHumanizeSourceSpans('<div "<span></span>'), [
          [TokenType.INCOMPLETE_TAG_OPEN, '<div'],
          [TokenType.TEXT, '"'],
          [TokenType.TAG_OPEN_START, '<span'],
          [TokenType.TAG_OPEN_END, '>'],
          [TokenType.TAG_CLOSE, '</span>'],
          [TokenType.EOF, ''],
        ]);
      });
    });

    group('escapable raw text', () {
      test('should parse text', () {
        expect(tokenizeAndHumanizeParts('<title>t\ne\rs\r\nt</title>'), [
          [TokenType.TAG_OPEN_START, '', 'title'],
          [TokenType.TAG_OPEN_END],
          [TokenType.ESCAPABLE_RAW_TEXT, 't\ne\ns\nt'],
          [TokenType.TAG_CLOSE, '', 'title'],
          [TokenType.EOF],
        ]);
      });

      test('should detect entities', () {
        expect(tokenizeAndHumanizeParts('<title>&amp;</title>'), [
          [TokenType.TAG_OPEN_START, '', 'title'],
          [TokenType.TAG_OPEN_END],
          [TokenType.ESCAPABLE_RAW_TEXT, ''],
          [TokenType.ENCODED_ENTITY, '&', '&amp;'],
          [TokenType.ESCAPABLE_RAW_TEXT, ''],
          [TokenType.TAG_CLOSE, '', 'title'],
          [TokenType.EOF],
        ]);
      });

      test('should ignore other opening tags', () {
        expect(tokenizeAndHumanizeParts('<title>a<div></title>'), [
          [TokenType.TAG_OPEN_START, '', 'title'],
          [TokenType.TAG_OPEN_END],
          [TokenType.ESCAPABLE_RAW_TEXT, 'a<div>'],
          [TokenType.TAG_CLOSE, '', 'title'],
          [TokenType.EOF],
        ]);
      });

      test('should ignore other closing tags', () {
        expect(tokenizeAndHumanizeParts('<title>a</test></title>'), [
          [TokenType.TAG_OPEN_START, '', 'title'],
          [TokenType.TAG_OPEN_END],
          [TokenType.ESCAPABLE_RAW_TEXT, 'a</test>'],
          [TokenType.TAG_CLOSE, '', 'title'],
          [TokenType.EOF],
        ]);
      });

      test('should store the locations', () {
        expect(tokenizeAndHumanizeSourceSpans('<title>a</title>'), [
          [TokenType.TAG_OPEN_START, '<title'],
          [TokenType.TAG_OPEN_END, '>'],
          [TokenType.ESCAPABLE_RAW_TEXT, 'a'],
          [TokenType.TAG_CLOSE, '</title>'],
          [TokenType.EOF, ''],
        ]);
      });
    });

    group('parsable data', () {
      test('should parse an SVG <title> tag', () {
        expect(tokenizeAndHumanizeParts('<svg:title>test</svg:title>'), [
          [TokenType.TAG_OPEN_START, 'svg', 'title'],
          [TokenType.TAG_OPEN_END],
          [TokenType.TEXT, 'test'],
          [TokenType.TAG_CLOSE, 'svg', 'title'],
          [TokenType.EOF],
        ]);
      });

      test('should parse an SVG <title> tag with children', () {
        expect(tokenizeAndHumanizeParts('<svg:title><f>test</f></svg:title>'), [
          [TokenType.TAG_OPEN_START, 'svg', 'title'],
          [TokenType.TAG_OPEN_END],
          [TokenType.TAG_OPEN_START, '', 'f'],
          [TokenType.TAG_OPEN_END],
          [TokenType.TEXT, 'test'],
          [TokenType.TAG_CLOSE, '', 'f'],
          [TokenType.TAG_CLOSE, 'svg', 'title'],
          [TokenType.EOF],
        ]);
      });
    });

    group('expansion forms', () {
      test('should parse an expansion form', () {
        expect(
            tokenizeAndHumanizeParts(
                '{one.two, three, =4 {four} =5 {five} foo {bar} }',
                TokenizeOptions(
                  tokenizeExpansionForms: true,
                )),
            [
              [TokenType.EXPANSION_FORM_START],
              [TokenType.RAW_TEXT, 'one.two'],
              [TokenType.RAW_TEXT, 'three'],
              [TokenType.EXPANSION_CASE_VALUE, '=4'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'four'],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_CASE_VALUE, '=5'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'five'],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_CASE_VALUE, 'foo'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'bar'],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_FORM_END],
              [TokenType.EOF],
            ]);
      });

      test('should parse an expansion form with text elements surrounding it',
          () {
        expect(
            tokenizeAndHumanizeParts(
                'before{one.two, three, =4 {four}}after',
                TokenizeOptions(
                  tokenizeExpansionForms: true,
                )),
            [
              [TokenType.TEXT, 'before'],
              [TokenType.EXPANSION_FORM_START],
              [TokenType.RAW_TEXT, 'one.two'],
              [TokenType.RAW_TEXT, 'three'],
              [TokenType.EXPANSION_CASE_VALUE, '=4'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'four'],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_FORM_END],
              [TokenType.TEXT, 'after'],
              [TokenType.EOF],
            ]);
      });

      test('should parse an expansion form as a tag single child', () {
        expect(
            tokenizeAndHumanizeParts(
                '<div><span>{a, b, =4 {c}}</span></div>',
                TokenizeOptions(
                  tokenizeExpansionForms: true,
                )),
            [
              [TokenType.TAG_OPEN_START, '', 'div'],
              [TokenType.TAG_OPEN_END],
              [TokenType.TAG_OPEN_START, '', 'span'],
              [TokenType.TAG_OPEN_END],
              [TokenType.EXPANSION_FORM_START],
              [TokenType.RAW_TEXT, 'a'],
              [TokenType.RAW_TEXT, 'b'],
              [TokenType.EXPANSION_CASE_VALUE, '=4'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'c'],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_FORM_END],
              [TokenType.TAG_CLOSE, '', 'span'],
              [TokenType.TAG_CLOSE, '', 'div'],
              [TokenType.EOF],
            ]);
      });

      test('should parse an expansion form with whitespace surrounding it', () {
        expect(
            tokenizeAndHumanizeParts(
                '<div><span> {a, b, =4 {c}} </span></div>',
                TokenizeOptions(
                  tokenizeExpansionForms: true,
                )),
            [
              [TokenType.TAG_OPEN_START, '', 'div'],
              [TokenType.TAG_OPEN_END],
              [TokenType.TAG_OPEN_START, '', 'span'],
              [TokenType.TAG_OPEN_END],
              [TokenType.TEXT, ' '],
              [TokenType.EXPANSION_FORM_START],
              [TokenType.RAW_TEXT, 'a'],
              [TokenType.RAW_TEXT, 'b'],
              [TokenType.EXPANSION_CASE_VALUE, '=4'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'c'],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_FORM_END],
              [TokenType.TEXT, ' '],
              [TokenType.TAG_CLOSE, '', 'span'],
              [TokenType.TAG_CLOSE, '', 'div'],
              [TokenType.EOF],
            ]);
      });

      test('should parse an expansion forms with elements in it', () {
        expect(
            tokenizeAndHumanizeParts(
                '{one.two, three, =4 {four <b>a</b>}}',
                TokenizeOptions(
                  tokenizeExpansionForms: true,
                )),
            [
              [TokenType.EXPANSION_FORM_START],
              [TokenType.RAW_TEXT, 'one.two'],
              [TokenType.RAW_TEXT, 'three'],
              [TokenType.EXPANSION_CASE_VALUE, '=4'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'four '],
              [TokenType.TAG_OPEN_START, '', 'b'],
              [TokenType.TAG_OPEN_END],
              [TokenType.TEXT, 'a'],
              [TokenType.TAG_CLOSE, '', 'b'],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_FORM_END],
              [TokenType.EOF],
            ]);
      });

      test('should parse an expansion forms containing an interpolation', () {
        expect(
            tokenizeAndHumanizeParts(
                '{one.two, three, =4 {four {{a}}}}',
                TokenizeOptions(
                  tokenizeExpansionForms: true,
                )),
            [
              [TokenType.EXPANSION_FORM_START],
              [TokenType.RAW_TEXT, 'one.two'],
              [TokenType.RAW_TEXT, 'three'],
              [TokenType.EXPANSION_CASE_VALUE, '=4'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'four '],
              [TokenType.INTERPOLATION, '{{', 'a', '}}'],
              [TokenType.TEXT, ''],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_FORM_END],
              [TokenType.EOF],
            ]);
      });

      test('should parse nested expansion forms', () {
        expect(
            tokenizeAndHumanizeParts(
                '{one.two, three, =4 { {xx, yy, =x {one}} }}',
                TokenizeOptions(
                  tokenizeExpansionForms: true,
                )),
            [
              [TokenType.EXPANSION_FORM_START],
              [TokenType.RAW_TEXT, 'one.two'],
              [TokenType.RAW_TEXT, 'three'],
              [TokenType.EXPANSION_CASE_VALUE, '=4'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.EXPANSION_FORM_START],
              [TokenType.RAW_TEXT, 'xx'],
              [TokenType.RAW_TEXT, 'yy'],
              [TokenType.EXPANSION_CASE_VALUE, '=x'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'one'],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_FORM_END],
              [TokenType.TEXT, ' '],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_FORM_END],
              [TokenType.EOF],
            ]);
      });

      group('[line ending normalization', () {
        group('{escapedString: true}', () {
          test(
              'should normalize line-endings in expansion forms if `i18nNormalizeLineEndingsInICUs` is true',
              () {
            final result = tokenizeWithoutErrors(
              '{\r\n' +
                  '    messages.length,\r\n' +
                  '    plural,\r\n' +
                  '    =0 {You have \r\nno\r\n messages}\r\n' +
                  '    =1 {One {{message}}}}\r\n',
              TokenizeOptions(
                tokenizeExpansionForms: true,
                escapedString: true,
                i18nNormalizeLineEndingsInICUs: true,
              ),
            );

            expect(humanizeParts(result.tokens), [
              [TokenType.EXPANSION_FORM_START],
              [TokenType.RAW_TEXT, '\n    messages.length'],
              [TokenType.RAW_TEXT, 'plural'],
              [TokenType.EXPANSION_CASE_VALUE, '=0'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'You have \nno\n messages'],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_CASE_VALUE, '=1'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'One '],
              [TokenType.INTERPOLATION, '{{', 'message', '}}'],
              [TokenType.TEXT, ''],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_FORM_END],
              [TokenType.TEXT, '\n'],
              [TokenType.EOF],
            ]);

            expect(result.nonNormalizedIcuExpressions, []);
          });

          test(
              'should not normalize line-endings in ICU expressions when `i18nNormalizeLineEndingsInICUs` is not defined',
              () {
            final result = tokenizeWithoutErrors(
              '{\r\n' +
                  '    messages.length,\r\n' +
                  '    plural,\r\n' +
                  '    =0 {You have \r\nno\r\n messages}\r\n' +
                  '    =1 {One {{message}}}}\r\n',
              TokenizeOptions(
                  tokenizeExpansionForms: true, escapedString: true),
            );

            expect(humanizeParts(result.tokens), [
              [TokenType.EXPANSION_FORM_START],
              [TokenType.RAW_TEXT, '\r\n    messages.length'],
              [TokenType.RAW_TEXT, 'plural'],
              [TokenType.EXPANSION_CASE_VALUE, '=0'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'You have \nno\n messages'],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_CASE_VALUE, '=1'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'One '],
              [TokenType.INTERPOLATION, '{{', 'message', '}}'],
              [TokenType.TEXT, ''],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_FORM_END],
              [TokenType.TEXT, '\n'],
              [TokenType.EOF],
            ]);

            expect(result.nonNormalizedIcuExpressions.length, 1);
            expect(
              result.nonNormalizedIcuExpressions[0].sourceSpan.toString(),
              '\r\n    messages.length',
            );
          });

          test(
              'should not normalize line endings in nested expansion forms when `i18nNormalizeLineEndingsInICUs` is not defined',
              () {
            final result = tokenizeWithoutErrors(
              '{\r\n' +
                  '  messages.length, plural,\r\n' +
                  '  =0 { zero \r\n' +
                  '       {\r\n' +
                  '         p.gender, select,\r\n' +
                  '         male {m}\r\n' +
                  '       }\r\n' +
                  '     }\r\n' +
                  '}',
              TokenizeOptions(
                  tokenizeExpansionForms: true, escapedString: true),
            );
            expect(humanizeParts(result.tokens), [
              [TokenType.EXPANSION_FORM_START],
              [TokenType.RAW_TEXT, '\r\n  messages.length'],
              [TokenType.RAW_TEXT, 'plural'],
              [TokenType.EXPANSION_CASE_VALUE, '=0'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'zero \n       '],
              [TokenType.EXPANSION_FORM_START],
              [TokenType.RAW_TEXT, '\r\n         p.gender'],
              [TokenType.RAW_TEXT, 'select'],
              [TokenType.EXPANSION_CASE_VALUE, 'male'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'm'],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_FORM_END],
              [TokenType.TEXT, '\n     '],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_FORM_END],
              [TokenType.EOF],
            ]);

            expect(result.nonNormalizedIcuExpressions.length, 2);
            expect(
              result.nonNormalizedIcuExpressions[0].sourceSpan.toString(),
              '\r\n  messages.length',
            );
            expect(
              result.nonNormalizedIcuExpressions[1].sourceSpan.toString(),
              '\r\n         p.gender',
            );
          });
        });

        group('{escapedString: false}', () {
          test(
              'should normalize line-endings in expansion forms if `i18nNormalizeLineEndingsInICUs` is true',
              () {
            final result = tokenizeWithoutErrors(
              '{\r\n' +
                  '    messages.length,\r\n' +
                  '    plural,\r\n' +
                  '    =0 {You have \r\nno\r\n messages}\r\n' +
                  '    =1 {One {{message}}}}\r\n',
              TokenizeOptions(
                tokenizeExpansionForms: true,
                escapedString: false,
                i18nNormalizeLineEndingsInICUs: true,
              ),
            );

            expect(humanizeParts(result.tokens), [
              [TokenType.EXPANSION_FORM_START],
              [TokenType.RAW_TEXT, '\n    messages.length'],
              [TokenType.RAW_TEXT, 'plural'],
              [TokenType.EXPANSION_CASE_VALUE, '=0'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'You have \nno\n messages'],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_CASE_VALUE, '=1'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'One '],
              [TokenType.INTERPOLATION, '{{', 'message', '}}'],
              [TokenType.TEXT, ''],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_FORM_END],
              [TokenType.TEXT, '\n'],
              [TokenType.EOF],
            ]);

            expect(result.nonNormalizedIcuExpressions, []);
          });

          test(
              'should not normalize line-endings in ICU expressions when `i18nNormalizeLineEndingsInICUs` is not defined (escapedString:false)',
              () {
            final result = tokenizeWithoutErrors(
              '{\r\n' +
                  '    messages.length,\r\n' +
                  '    plural,\r\n' +
                  '    =0 {You have \r\nno\r\n messages}\r\n' +
                  '    =1 {One {{message}}}}\r\n',
              TokenizeOptions(
                  tokenizeExpansionForms: true, escapedString: false),
            );

            expect(humanizeParts(result.tokens), [
              [TokenType.EXPANSION_FORM_START],
              [TokenType.RAW_TEXT, '\r\n    messages.length'],
              [TokenType.RAW_TEXT, 'plural'],
              [TokenType.EXPANSION_CASE_VALUE, '=0'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'You have \nno\n messages'],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_CASE_VALUE, '=1'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'One '],
              [TokenType.INTERPOLATION, '{{', 'message', '}}'],
              [TokenType.TEXT, ''],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_FORM_END],
              [TokenType.TEXT, '\n'],
              [TokenType.EOF],
            ]);

            expect(result.nonNormalizedIcuExpressions.length, 1);
            expect(
              result.nonNormalizedIcuExpressions[0].sourceSpan.toString(),
              '\r\n    messages.length',
            );
          });

          test(
              'should not normalize line endings in nested expansion forms when `i18nNormalizeLineEndingsInICUs` is not defined',
              () {
            final result = tokenizeWithoutErrors(
              '{\r\n' +
                  '  messages.length, plural,\r\n' +
                  '  =0 { zero \r\n' +
                  '       {\r\n' +
                  '         p.gender, select,\r\n' +
                  '         male {m}\r\n' +
                  '       }\r\n' +
                  '     }\r\n' +
                  '}',
              TokenizeOptions(tokenizeExpansionForms: true),
            );

            expect(humanizeParts(result.tokens), [
              [TokenType.EXPANSION_FORM_START],
              [TokenType.RAW_TEXT, '\r\n  messages.length'],
              [TokenType.RAW_TEXT, 'plural'],
              [TokenType.EXPANSION_CASE_VALUE, '=0'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'zero \n       '],
              [TokenType.EXPANSION_FORM_START],
              [TokenType.RAW_TEXT, '\r\n         p.gender'],
              [TokenType.RAW_TEXT, 'select'],
              [TokenType.EXPANSION_CASE_VALUE, 'male'],
              [TokenType.EXPANSION_CASE_EXP_START],
              [TokenType.TEXT, 'm'],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_FORM_END],
              [TokenType.TEXT, '\n     '],
              [TokenType.EXPANSION_CASE_EXP_END],
              [TokenType.EXPANSION_FORM_END],
              [TokenType.EOF],
            ]);

            expect(result.nonNormalizedIcuExpressions.length, 2);
            expect(
              result.nonNormalizedIcuExpressions[0].sourceSpan.toString(),
              '\r\n  messages.length',
            );
            expect(
              result.nonNormalizedIcuExpressions[1].sourceSpan.toString(),
              '\r\n         p.gender',
            );
          });
        });
      });
    });

    group('errors', () {
      test('should report unescaped "{" on error', () {
        expect(
            tokenizeAndHumanizeErrors('<p>before { after</p>',
                TokenizeOptions(tokenizeExpansionForms: true)),
            [
              [
                'Unexpected character "EOF" (Do you have an unescaped "{" in your template? Use "{{ \'{\' }}") to escape it.)',
                '0:21',
              ],
            ]);
      });

      test(
          'should report unescaped "{" as an error, even after a prematurely terminated interpolation',
          () {
        expect(
            tokenizeAndHumanizeErrors(
                '<code>{{b}<!---->}</code><pre>import {a} from \'a\';</pre>',
                TokenizeOptions(
                  tokenizeExpansionForms: true,
                )),
            [
              [
                'Unexpected character "EOF" (Do you have an unescaped "{" in your template? Use "{{ \'{\' }}") to escape it.)',
                '0:56',
              ],
            ]);
      });

      test('should include 2 lines of context in message', () {
        final src = '111\n222\n333\nE\n444\n555\n666\n';
        final file = ParseSourceFile(src, 'file://');
        final location = ParseLocation(file, 12, 123, 456);
        final span = ParseSourceSpan(location, location);
        final error = ParseError(span, '**ERROR**');
        expect(
          error.toString(),
          '**ERROR** ("\n222\n333\n[ERROR ->]E\n444\n555\n"): file://@123:456',
        );
      });
    });

    group('unicode characters', () {
      test('should support unicode characters', () {
        expect(tokenizeAndHumanizeSourceSpans('<p>\u{130}</p>'), [
          [TokenType.TAG_OPEN_START, '<p'],
          [TokenType.TAG_OPEN_END, '>'],
          [TokenType.TEXT, '\u{130}'],
          [TokenType.TAG_CLOSE, '</p>'],
          [TokenType.EOF, ''],
        ]);
      });
    });

    group('(processing escaped strings)', () {
      test('should unescape standard escape sequences', () {
        expect(
            tokenizeAndHumanizeParts(
                '\\\' \\\' \\\'', TokenizeOptions(escapedString: true)),
            [
              [TokenType.TEXT, '\' \' \''],
              [TokenType.EOF],
            ]);
        expect(
            tokenizeAndHumanizeParts(
                '\\" \\" \\"', TokenizeOptions(escapedString: true)),
            [
              [TokenType.TEXT, '" " "'],
              [TokenType.EOF],
            ]);
        expect(
            tokenizeAndHumanizeParts(
                '\\` \\` \\`', TokenizeOptions(escapedString: true)),
            [
              [TokenType.TEXT, '` ` `'],
              [TokenType.EOF],
            ]);
        expect(
            tokenizeAndHumanizeParts(
                '\\\\ \\\\ \\\\', TokenizeOptions(escapedString: true)),
            [
              [TokenType.TEXT, '\\ \\ \\'],
              [TokenType.EOF],
            ]);
        expect(
            tokenizeAndHumanizeParts(
                '\\n \\n \\n', TokenizeOptions(escapedString: true)),
            [
              [TokenType.TEXT, '\n \n \n'],
              [TokenType.EOF],
            ]);
        expect(
            tokenizeAndHumanizeParts(
                '\\r{{\\r}}\\r', TokenizeOptions(escapedString: true)),
            [
              // post processing converts `\r` to `\n`
              [TokenType.TEXT, '\n'],
              [TokenType.INTERPOLATION, '{{', '\n', '}}'],
              [TokenType.TEXT, '\n'],
              [TokenType.EOF],
            ]);
        expect(
            tokenizeAndHumanizeParts(
                '\\v \\v \\v', TokenizeOptions(escapedString: true)),
            [
              [TokenType.TEXT, '\v \v \v'],
              [TokenType.EOF],
            ]);
        expect(
            tokenizeAndHumanizeParts(
                '\\t \\t \\t', TokenizeOptions(escapedString: true)),
            [
              [TokenType.TEXT, '\t \t \t'],
              [TokenType.EOF],
            ]);
        expect(
            tokenizeAndHumanizeParts(
                '\\b \\b \\b', TokenizeOptions(escapedString: true)),
            [
              [TokenType.TEXT, '\b \b \b'],
              [TokenType.EOF],
            ]);
        expect(
            tokenizeAndHumanizeParts(
                '\\f \\f \\f', TokenizeOptions(escapedString: true)),
            [
              [TokenType.TEXT, '\f \f \f'],
              [TokenType.EOF],
            ]);
        expect(
            tokenizeAndHumanizeParts(
                '\\\' \\" \\` \\\\ \\n \\r \\v \\t \\b \\f',
                TokenizeOptions(
                  escapedString: true,
                )),
            [
              [TokenType.TEXT, '\' " ` \\ \n \n \v \t \b \f'],
              [TokenType.EOF]
            ]);
      });

      test('should unescape null sequences', () {
        expect(
            tokenizeAndHumanizeParts(
                '\\0', TokenizeOptions(escapedString: true)),
            [
              [TokenType.EOF]
            ]);
        // \09 is not an octal number so the \0 is taken as EOF
        expect(
            tokenizeAndHumanizeParts(
                '\\09', TokenizeOptions(escapedString: true)),
            [
              [TokenType.EOF]
            ]);
      });

      test('should unescape octal sequences', () {
        // \19 is read as an octal `\1` followed by a normal char `9`
        // \1234 is read as an octal `\123` followed by a normal char `4`
        // \999 is not an octal number so its backslash just gets removed.
        expect(
            tokenizeAndHumanizeParts(
                '\\001 \\01 \\1 \\12 \\223 \\19 \\2234 \\999',
                TokenizeOptions(
                  escapedString: true,
                )),
            [
              [
                TokenType.TEXT,
                '\u{1} \u{1} \u{1} \n \u{93} \u{1}9 \u{93}4 999'
              ],
              [TokenType.EOF]
            ]);
      });

      test('should unescape hex sequences', () {
        expect(
            tokenizeAndHumanizeParts(
                '\\x12 \\x4F \\xDC', TokenizeOptions(escapedString: true)),
            [
              [TokenType.TEXT, '\u{12} O \u{DC}'],
              [TokenType.EOF],
            ]);
      });

      test('should report an error on an invalid hex sequence', () {
        expect(
            tokenizeAndHumanizeErrors(
                '\\xGG', TokenizeOptions(escapedString: true)),
            [
              ['Invalid hexadecimal escape sequence', '0:2'],
            ]);

        expect(
            tokenizeAndHumanizeErrors(
                'abc \\x xyz', TokenizeOptions(escapedString: true)),
            [
              ['Invalid hexadecimal escape sequence', '0:6'],
            ]);

        expect(
            tokenizeAndHumanizeErrors(
                'abc\\x', TokenizeOptions(escapedString: true)),
            [
              ['Unexpected character "EOF"', '0:5'],
            ]);
      });

      test('should unescape fixed length Unicode sequences', () {
        expect(
            tokenizeAndHumanizeParts(
                '\\u0123 \\uABCD', TokenizeOptions(escapedString: true)),
            [
              [TokenType.TEXT, '\u{123} \u{ABCD}'],
              [TokenType.EOF],
            ]);
      });

      test('should error on an invalid fixed length Unicode sequence', () {
        expect(
            tokenizeAndHumanizeErrors(
                '\\uGGGG', TokenizeOptions(escapedString: true)),
            [
              ['Invalid hexadecimal escape sequence', '0:2'],
            ]);
      });

      test('should unescape variable length Unicode sequences', () {
        expect(
            tokenizeAndHumanizeParts('\\u{01} \\u{ABC} \\u{1234} \\u{123AB}',
                TokenizeOptions(escapedString: true)),
            [
              [TokenType.TEXT, '\u{1} \u{ABC} \u{1234} \u{123AB}'],
              [TokenType.EOF]
            ]);
      });

      test('should error on an invalid variable length Unicode sequence', () {
        expect(
            tokenizeAndHumanizeErrors(
                '\\u{GG}', TokenizeOptions(escapedString: true)),
            [
              ['Invalid hexadecimal escape sequence', '0:3'],
            ]);
      });

      test('should unescape line continuations', () {
        expect(
            tokenizeAndHumanizeParts(
                'abc\\\ndef', TokenizeOptions(escapedString: true)),
            [
              [TokenType.TEXT, 'abcdef'],
              [TokenType.EOF],
            ]);
        expect(
            tokenizeAndHumanizeParts(
                '\\\nx\\\ny\\\n', TokenizeOptions(escapedString: true)),
            [
              [TokenType.TEXT, 'xy'],
              [TokenType.EOF],
            ]);
      });

      test('should remove backslash from "non-escape" sequences', () {
        expect(
            tokenizeAndHumanizeParts(
                'a g ~', TokenizeOptions(escapedString: true)),
            [
              [TokenType.TEXT, 'a g ~'],
              [TokenType.EOF],
            ]);
      });

      test('should unescape sequences in plain text', () {
        expect(
            tokenizeAndHumanizeParts('abc\ndef\\nghi\\tjkl\\`\\\'\\"mno',
                TokenizeOptions(escapedString: true)),
            [
              [TokenType.TEXT, 'abc\ndef\nghi\tjkl`\'"mno'],
              [TokenType.EOF]
            ]);
      });

      test('should unescape sequences in raw text', () {
        expect(
            tokenizeAndHumanizeParts(
                '<script>abc\ndef\\nghi\\tjkl\\`\\\'\\"mno</script>',
                TokenizeOptions(
                  escapedString: true,
                )),
            [
              [TokenType.TAG_OPEN_START, '', 'script'],
              [TokenType.TAG_OPEN_END],
              [TokenType.RAW_TEXT, 'abc\ndef\nghi\tjkl`\'"mno'],
              [TokenType.TAG_CLOSE, '', 'script'],
              [TokenType.EOF],
            ]);
      });

      test('should unescape sequences in escapable raw text', () {
        expect(
            tokenizeAndHumanizeParts(
                '<title>abc\ndef\\nghi\\tjkl\\`\\\'\\"mno</title>',
                TokenizeOptions(
                  escapedString: true,
                )),
            [
              [TokenType.TAG_OPEN_START, '', 'title'],
              [TokenType.TAG_OPEN_END],
              [TokenType.ESCAPABLE_RAW_TEXT, 'abc\ndef\nghi\tjkl`\'"mno'],
              [TokenType.TAG_CLOSE, '', 'title'],
              [TokenType.EOF],
            ]);
      });

      test('should parse over escape sequences in tag definitions', () {
        expect(
            tokenizeAndHumanizeParts('<t a=\\"b\\" \\n c=\\\'d\\\'>',
                TokenizeOptions(escapedString: true)),
            [
              [TokenType.TAG_OPEN_START, '', 't'],
              [TokenType.ATTR_NAME, '', 'a'],
              [TokenType.ATTR_QUOTE, '"'],
              [TokenType.ATTR_VALUE_TEXT, 'b'],
              [TokenType.ATTR_QUOTE, '"'],
              [TokenType.ATTR_NAME, '', 'c'],
              [TokenType.ATTR_QUOTE, '\''],
              [TokenType.ATTR_VALUE_TEXT, 'd'],
              [TokenType.ATTR_QUOTE, '\''],
              [TokenType.TAG_OPEN_END],
              [TokenType.EOF],
            ]);
      });

      test('should parse over escaped new line in tag definitions', () {
        final text = '<t\\n></t>';
        expect(
            tokenizeAndHumanizeParts(
                text, TokenizeOptions(escapedString: true)),
            [
              [TokenType.TAG_OPEN_START, '', 't'],
              [TokenType.TAG_OPEN_END],
              [TokenType.TAG_CLOSE, '', 't'],
              [TokenType.EOF],
            ]);
      });

      test('should parse over escaped characters in tag definitions', () {
        final text = '<t\u{13}></t>';
        expect(
            tokenizeAndHumanizeParts(
                text, TokenizeOptions(escapedString: true)),
            [
              [TokenType.TAG_OPEN_START, '', 't'],
              [TokenType.TAG_OPEN_END],
              [TokenType.TAG_CLOSE, '', 't'],
              [TokenType.EOF],
            ]);
      });

      test('should unescape characters in tag names', () {
        final text = '<t\\x64></t\\x64>';
        expect(
            tokenizeAndHumanizeParts(
                text, TokenizeOptions(escapedString: true)),
            [
              [TokenType.TAG_OPEN_START, '', 'td'],
              [TokenType.TAG_OPEN_END],
              [TokenType.TAG_CLOSE, '', 'td'],
              [TokenType.EOF],
            ]);
        expect(
            tokenizeAndHumanizeSourceSpans(
                text, TokenizeOptions(escapedString: true)),
            [
              [TokenType.TAG_OPEN_START, '<t\\x64'],
              [TokenType.TAG_OPEN_END, '>'],
              [TokenType.TAG_CLOSE, '</t\\x64>'],
              [TokenType.EOF, ''],
            ]);
      });

      test('should unescape characters in attributes', () {
        final text = '<t \\x64="\\x65"></t>';
        expect(
            tokenizeAndHumanizeParts(
                text, TokenizeOptions(escapedString: true)),
            [
              [TokenType.TAG_OPEN_START, '', 't'],
              [TokenType.ATTR_NAME, '', 'd'],
              [TokenType.ATTR_QUOTE, '"'],
              [TokenType.ATTR_VALUE_TEXT, 'e'],
              [TokenType.ATTR_QUOTE, '"'],
              [TokenType.TAG_OPEN_END],
              [TokenType.TAG_CLOSE, '', 't'],
              [TokenType.EOF],
            ]);
      });

      test('should parse over escaped new line in attribute values', () {
        final text = '<t a=b\\n></t>';
        expect(
            tokenizeAndHumanizeParts(
                text, TokenizeOptions(escapedString: true)),
            [
              [TokenType.TAG_OPEN_START, '', 't'],
              [TokenType.ATTR_NAME, '', 'a'],
              [TokenType.ATTR_VALUE_TEXT, 'b'],
              [TokenType.TAG_OPEN_END],
              [TokenType.TAG_CLOSE, '', 't'],
              [TokenType.EOF],
            ]);
      });

      test('should tokenize the correct span when there are escape sequences',
          () {
        final text =
            'selector: "app-root",\ntemplate: "line 1\\n\\"line 2\\"\\nline 3",\ninputs: []';
        final range = LexerRange(
          startPos: 33,
          startLine: 1,
          startCol: 10,
          endPos: 59,
        );
        expect(
            tokenizeAndHumanizeParts(
                text, TokenizeOptions(range: range, escapedString: true)),
            [
              [TokenType.TEXT, 'line 1\n"line 2"\nline 3'],
              [TokenType.EOF],
            ]);
        expect(
            tokenizeAndHumanizeSourceSpans(
                text, TokenizeOptions(range: range, escapedString: true)),
            [
              [TokenType.TEXT, 'line 1\\n\\"line 2\\"\\nline 3'],
              [TokenType.EOF, ''],
            ]);
      });

      test('should account for escape sequences when computing source spans ',
          () {
        final text = '<t>line 1</t>\n' + // <- unescaped line break
            '<t>line 2</t>\\n' + // <- escaped line break
            '<t>line 3\\\n' + // <- line continuation
            '</t>';
        expect(
            tokenizeAndHumanizeParts(
                text, TokenizeOptions(escapedString: true)),
            [
              [TokenType.TAG_OPEN_START, '', 't'],
              [TokenType.TAG_OPEN_END],
              [TokenType.TEXT, 'line 1'],
              [TokenType.TAG_CLOSE, '', 't'],
              [TokenType.TEXT, '\n'],

              [TokenType.TAG_OPEN_START, '', 't'],
              [TokenType.TAG_OPEN_END],
              [TokenType.TEXT, 'line 2'],
              [TokenType.TAG_CLOSE, '', 't'],
              [TokenType.TEXT, '\n'],

              [TokenType.TAG_OPEN_START, '', 't'],
              [TokenType.TAG_OPEN_END],
              [
                TokenType.TEXT,
                'line 3'
              ], // <- line continuation does not appear in token
              [TokenType.TAG_CLOSE, '', 't'],

              [TokenType.EOF],
            ]);
        expect(
            tokenizeAndHumanizeLineColumn(
                text, TokenizeOptions(escapedString: true)),
            [
              [TokenType.TAG_OPEN_START, '0:0'],
              [TokenType.TAG_OPEN_END, '0:2'],
              [TokenType.TEXT, '0:3'],
              [TokenType.TAG_CLOSE, '0:9'],
              [TokenType.TEXT, '0:13'], // <- real newline increments the row

              [TokenType.TAG_OPEN_START, '1:0'],
              [TokenType.TAG_OPEN_END, '1:2'],
              [TokenType.TEXT, '1:3'],
              [TokenType.TAG_CLOSE, '1:9'],
              [
                TokenType.TEXT,
                '1:13'
              ], // <- escaped newline does not increment the row

              [TokenType.TAG_OPEN_START, '1:15'],
              [TokenType.TAG_OPEN_END, '1:17'],
              [
                TokenType.TEXT,
                '1:18'
              ], // <- the line continuation increments the row
              [TokenType.TAG_CLOSE, '2:0'],

              [TokenType.EOF, '2:4'],
            ]);
        expect(
            tokenizeAndHumanizeSourceSpans(
                text, TokenizeOptions(escapedString: true)),
            [
              [TokenType.TAG_OPEN_START, '<t'],
              [TokenType.TAG_OPEN_END, '>'],
              [TokenType.TEXT, 'line 1'],
              [TokenType.TAG_CLOSE, '</t>'],
              [TokenType.TEXT, '\n'],
              [TokenType.TAG_OPEN_START, '<t'],
              [TokenType.TAG_OPEN_END, '>'],
              [TokenType.TEXT, 'line 2'],
              [TokenType.TAG_CLOSE, '</t>'],
              [TokenType.TEXT, '\\n'],
              [TokenType.TAG_OPEN_START, '<t'],
              [TokenType.TAG_OPEN_END, '>'],
              [TokenType.TEXT, 'line 3\\\n'],
              [TokenType.TAG_CLOSE, '</t>'],
              [TokenType.EOF, ''],
            ]);
      });
    });
  });

  group('@let declarations', () {
    test('should parse a @let declaration', () {
      expect(tokenizeAndHumanizeParts('@let foo = 123 + 456;'), [
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, '123 + 456'],
        [TokenType.LET_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse @let declarations with arbitrary number of spaces', () {
      final expected = [
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, '123 + 456'],
        [TokenType.LET_END],
        [TokenType.EOF],
      ];

      expect(
          tokenizeAndHumanizeParts(
              '@let               foo       =          123 + 456;'),
          expected);
      expect(tokenizeAndHumanizeParts('@let foo=123 + 456;'), expected);
      expect(tokenizeAndHumanizeParts('@let foo =123 + 456;'), expected);
      expect(tokenizeAndHumanizeParts('@let foo=   123 + 456;'), expected);
    });

    test('should parse a @let declaration with newlines before/after its name',
        () {
      final expected = [
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, '123'],
        [TokenType.LET_END],
        [TokenType.EOF],
      ];

      expect(tokenizeAndHumanizeParts('@let\nfoo = 123;'), expected);
      expect(tokenizeAndHumanizeParts('@let    \nfoo = 123;'), expected);
      expect(tokenizeAndHumanizeParts('@let    \n              foo = 123;'),
          expected);
      expect(tokenizeAndHumanizeParts('@let foo\n= 123;'), expected);
      expect(tokenizeAndHumanizeParts('@let foo\n       = 123;'), expected);
      expect(tokenizeAndHumanizeParts('@let foo   \n   = 123;'), expected);
      expect(
          tokenizeAndHumanizeParts('@let  \n   foo   \n   = 123;'), expected);
    });

    test('should parse a @let declaration with new lines in its value', () {
      expect(tokenizeAndHumanizeParts('@let foo = \n123 + \n 456 + \n789\n;'), [
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, '123 + \n 456 + \n789\n'],
        [TokenType.LET_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse a @let declaration inside of a block', () {
      expect(tokenizeAndHumanizeParts('@defer {@let foo = 123 + 456;}'), [
        [TokenType.BLOCK_OPEN_START, 'defer'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, '123 + 456'],
        [TokenType.LET_END],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test('should parse @let declaration using semicolon inside of a string',
        () {
      expect(tokenizeAndHumanizeParts('@let foo = \'a; b\';'), [
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, '\'a; b\''],
        [TokenType.LET_END],
        [TokenType.EOF],
      ]);

      expect(tokenizeAndHumanizeParts('@let foo = "\';\'";'), [
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, '"\';\'"'],
        [TokenType.LET_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse @let declaration using escaped quotes in a string', () {
      final markup = '@let foo = \'\\\';\\\'\' + "\\",";';

      expect(tokenizeAndHumanizeParts(markup), [
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, '\'\\\';\\\'\' + "\\","'],
        [TokenType.LET_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse @let declaration using function calls in its value', () {
      final markup = '@let foo = fn(a, b) + fn2(c, d, e);';

      expect(tokenizeAndHumanizeParts(markup), [
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, 'fn(a, b) + fn2(c, d, e)'],
        [TokenType.LET_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse @let declarations using array literals in their value',
        () {
      expect(tokenizeAndHumanizeParts('@let foo = [1, 2, 3];'), [
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, '[1, 2, 3]'],
        [TokenType.LET_END],
        [TokenType.EOF],
      ]);

      expect(tokenizeAndHumanizeParts('@let foo = [0, [foo[1]], 3];'), [
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, '[0, [foo[1]], 3]'],
        [TokenType.LET_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse @let declarations using object literals', () {
      expect(
          tokenizeAndHumanizeParts('@let foo = {a: 1, b: {c: something + 2}};'),
          [
            [TokenType.LET_START, 'foo'],
            [TokenType.LET_VALUE, '{a: 1, b: {c: something + 2}}'],
            [TokenType.LET_END],
            [TokenType.EOF],
          ]);
      expect(tokenizeAndHumanizeParts('@let foo = {};'), [
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, '{}'],
        [TokenType.LET_END],
        [TokenType.EOF],
      ]);
      expect(tokenizeAndHumanizeParts('@let foo = {foo: ";"};'), [
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, '{foo: ";"}'],
        [TokenType.LET_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse a @let declaration containing complex expression', () {
      final markup =
          '@let foo = fn({a: 1, b: [otherFn([{c: ";"}], 321, {d: [\',\']})]});';

      expect(tokenizeAndHumanizeParts(markup), [
        [TokenType.LET_START, 'foo'],
        [
          TokenType.LET_VALUE,
          'fn({a: 1, b: [otherFn([{c: ";"}], 321, {d: [\',\']})]})'
        ],
        [TokenType.LET_END],
        [TokenType.EOF],
      ]);
    });

    test('should handle @let declaration with invalid syntax in the value', () {
      expect(tokenizeAndHumanizeErrors('@let foo = ";'), [
        ['Unexpected character "EOF"', '0:13'],
      ]);

      expect(tokenizeAndHumanizeParts('@let foo = {a: 1,;'), [
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, '{a: 1,'],
        [TokenType.LET_END],
        [TokenType.EOF],
      ]);

      expect(tokenizeAndHumanizeParts('@let foo = [1, ;'), [
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, '[1, '],
        [TokenType.LET_END],
        [TokenType.EOF],
      ]);

      expect(tokenizeAndHumanizeParts('@let foo = fn(;'), [
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, 'fn('],
        [TokenType.LET_END],
        [TokenType.EOF],
      ]);
    });

    // This case is a bit odd since an `@let` without a value is invalid,
    // but it will be validated further down in the parsing pipeline.
    test('should parse a @let declaration without a value', () {
      expect(tokenizeAndHumanizeParts('@let foo =;'), [
        [TokenType.LET_START, 'foo'],
        [TokenType.LET_VALUE, ''],
        [TokenType.LET_END],
        [TokenType.EOF],
      ]);
    });

    test('should handle no space after @let', () {
      expect(tokenizeAndHumanizeParts('@letFoo = 123;'), [
        [TokenType.INCOMPLETE_LET, '@let'],
        [TokenType.TEXT, 'Foo = 123;'],
        [TokenType.EOF],
      ]);
    });

    test('should handle unsupported characters in the name of @let', () {
      expect(tokenizeAndHumanizeParts('@let foo\\bar = 123;'), [
        [TokenType.INCOMPLETE_LET, 'foo'],
        [TokenType.TEXT, '\\bar = 123;'],
        [TokenType.EOF],
      ]);
      expect(tokenizeAndHumanizeParts('@let #foo = 123;'), [
        [TokenType.INCOMPLETE_LET, ''],
        [TokenType.TEXT, '#foo = 123;'],
        [TokenType.EOF],
      ]);
      expect(tokenizeAndHumanizeParts('@let foo\nbar = 123;'), [
        [TokenType.INCOMPLETE_LET, 'foo'],
        [TokenType.TEXT, 'bar = 123;'],
        [TokenType.EOF],
      ]);
    });

    test('should handle digits in the name of an @let', () {
      expect(tokenizeAndHumanizeParts('@let a123 = foo;'), [
        [TokenType.LET_START, 'a123'],
        [TokenType.LET_VALUE, 'foo'],
        [TokenType.LET_END],
        [TokenType.EOF],
      ]);
      expect(tokenizeAndHumanizeParts('@let 123a = 123;'), [
        [TokenType.INCOMPLETE_LET, ''],
        [TokenType.TEXT, '123a = 123;'],
        [TokenType.EOF],
      ]);
    });

    test('should handle an @let declaration without an ending token', () {
      expect(tokenizeAndHumanizeParts('@let foo = 123 + 456'), [
        [TokenType.INCOMPLETE_LET, 'foo'],
        [TokenType.LET_VALUE, '123 + 456'],
        [TokenType.EOF],
      ]);
      expect(
          tokenizeAndHumanizeParts('@let foo = 123 + 456                  '), [
        [TokenType.INCOMPLETE_LET, 'foo'],
        [TokenType.LET_VALUE, '123 + 456                  '],
        [TokenType.EOF],
      ]);
      expect(tokenizeAndHumanizeParts('@let foo = 123, bar = 456'), [
        [TokenType.INCOMPLETE_LET, 'foo'],
        [TokenType.LET_VALUE, '123, bar = 456'],
        [TokenType.EOF],
      ]);
    });

    test('should not parse @let inside an interpolation', () {
      expect(tokenizeAndHumanizeParts('{{ @let foo = 123; }}'), [
        [TokenType.TEXT, ''],
        [TokenType.INTERPOLATION, '{{', ' @let foo = 123; ', '}}'],
        [TokenType.TEXT, ''],
        [TokenType.EOF],
      ]);
    });
  });

  group('attributes', () {
    test('should parse attributes without prefix', () {
      expect(tokenizeAndHumanizeParts('<t a>'), [
        [TokenType.TAG_OPEN_START, '', 't'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse attributes with interpolation', () {
      expect(
          tokenizeAndHumanizeParts('<t a="{{v}}" b="s{{m}}e" c="s{{m//c}}e">'),
          [
            [TokenType.TAG_OPEN_START, '', 't'],
            [TokenType.ATTR_NAME, '', 'a'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_VALUE_TEXT, ''],
            [TokenType.ATTR_VALUE_INTERPOLATION, '{{', 'v', '}}'],
            [TokenType.ATTR_VALUE_TEXT, ''],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_NAME, '', 'b'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_VALUE_TEXT, 's'],
            [TokenType.ATTR_VALUE_INTERPOLATION, '{{', 'm', '}}'],
            [TokenType.ATTR_VALUE_TEXT, 'e'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_NAME, '', 'c'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_VALUE_TEXT, 's'],
            [TokenType.ATTR_VALUE_INTERPOLATION, '{{', 'm//c', '}}'],
            [TokenType.ATTR_VALUE_TEXT, 'e'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.TAG_OPEN_END],
            [TokenType.EOF],
          ]);
    });

    test('should end interpolation on an unescaped matching quote', () {
      expect(tokenizeAndHumanizeParts('<t a="{{ a \\" \' b ">'), [
        [TokenType.TAG_OPEN_START, '', 't'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.ATTR_VALUE_TEXT, ''],
        [TokenType.ATTR_VALUE_INTERPOLATION, '{{', ' a \\" \' b '],
        [TokenType.ATTR_VALUE_TEXT, ''],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);

      expect(tokenizeAndHumanizeParts('<t a=\'{{ a " \\\' b \'>'), [
        [TokenType.TAG_OPEN_START, '', 't'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.ATTR_QUOTE, '\''],
        [TokenType.ATTR_VALUE_TEXT, ''],
        [TokenType.ATTR_VALUE_INTERPOLATION, '{{', ' a " \\\' b '],
        [TokenType.ATTR_VALUE_TEXT, ''],
        [TokenType.ATTR_QUOTE, '\''],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse attributes with prefix', () {
      expect(tokenizeAndHumanizeParts('<t ns1:a>'), [
        [TokenType.TAG_OPEN_START, '', 't'],
        [TokenType.ATTR_NAME, 'ns1', 'a'],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse attributes whose prefix is not valid', () {
      expect(tokenizeAndHumanizeParts('<t (ns1:a)>'), [
        [TokenType.TAG_OPEN_START, '', 't'],
        [TokenType.ATTR_NAME, '', '(ns1:a)'],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should not treat a leading colon as a namespace prefix separator',
        () {
      expect(tokenizeAndHumanizeParts('<t :a ::b :[c]>'), [
        [TokenType.TAG_OPEN_START, '', 't'],
        [TokenType.ATTR_NAME, '', ':a'],
        [TokenType.ATTR_NAME, '', '::b'],
        [TokenType.ATTR_NAME, '', ':[c]'],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse attributes with single quote value', () {
      expect(tokenizeAndHumanizeParts('<t a=\'b\'>'), [
        [TokenType.TAG_OPEN_START, '', 't'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.ATTR_QUOTE, '\''],
        [TokenType.ATTR_VALUE_TEXT, 'b'],
        [TokenType.ATTR_QUOTE, '\''],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse attributes with double quote value', () {
      expect(tokenizeAndHumanizeParts('<t a="b">'), [
        [TokenType.TAG_OPEN_START, '', 't'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.ATTR_VALUE_TEXT, 'b'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse attributes with unquoted value', () {
      expect(tokenizeAndHumanizeParts('<t a=b>'), [
        [TokenType.TAG_OPEN_START, '', 't'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.ATTR_VALUE_TEXT, 'b'],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse attributes with unquoted interpolation value', () {
      expect(tokenizeAndHumanizeParts('<a a={{link.text}}>'), [
        [TokenType.TAG_OPEN_START, '', 'a'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.ATTR_VALUE_TEXT, ''],
        [TokenType.ATTR_VALUE_INTERPOLATION, '{{', 'link.text', '}}'],
        [TokenType.ATTR_VALUE_TEXT, ''],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse bound inputs with expressions containing newlines', () {
      expect(
          tokenizeAndHumanizeParts(
              '<app-component\n        [attr]="[\n        {text: \'some text\',url:\'//www.google.com\'},\n        {text:\'other text\',url:\'//www.google.com\'}]">'),
          [
            [TokenType.TAG_OPEN_START, '', 'app-component'],
            [TokenType.ATTR_NAME, '', '[attr]'],
            [TokenType.ATTR_QUOTE, '"'],
            [
              TokenType.ATTR_VALUE_TEXT,
              '[\n' +
                  '        {text: \'some text\',url:\'//www.google.com\'},\n' +
                  '        {text:\'other text\',url:\'//www.google.com\'}]',
            ],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.TAG_OPEN_END],
            [TokenType.EOF],
          ]);
    });

    test('should parse attributes with empty quoted value', () {
      expect(tokenizeAndHumanizeParts('<t a="">'), [
        [TokenType.TAG_OPEN_START, '', 't'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.ATTR_VALUE_TEXT, ''],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should allow whitespace', () {
      expect(tokenizeAndHumanizeParts('<t a = b >'), [
        [TokenType.TAG_OPEN_START, '', 't'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.ATTR_VALUE_TEXT, 'b'],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse attributes with entities in values', () {
      expect(tokenizeAndHumanizeParts('<t a="&#65;&#x41;">'), [
        [TokenType.TAG_OPEN_START, '', 't'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.ATTR_VALUE_TEXT, ''],
        [TokenType.ENCODED_ENTITY, 'A', '&#65;'],
        [TokenType.ATTR_VALUE_TEXT, ''],
        [TokenType.ENCODED_ENTITY, 'A', '&#x41;'],
        [TokenType.ATTR_VALUE_TEXT, ''],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should not decode entities without trailing ";"', () {
      expect(tokenizeAndHumanizeParts('<t a="&amp" b="c&&d">'), [
        [TokenType.TAG_OPEN_START, '', 't'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.ATTR_VALUE_TEXT, '&amp'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.ATTR_NAME, '', 'b'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.ATTR_VALUE_TEXT, 'c&&d'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse attributes with "&" in values', () {
      expect(tokenizeAndHumanizeParts('<t a="b && c &">'), [
        [TokenType.TAG_OPEN_START, '', 't'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.ATTR_VALUE_TEXT, 'b && c &'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should parse values with CR and LF', () {
      expect(tokenizeAndHumanizeParts('<t a=\'t\ne\rs\r\nt\'>'), [
        [TokenType.TAG_OPEN_START, '', 't'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.ATTR_QUOTE, '\''],
        [TokenType.ATTR_VALUE_TEXT, 't\ne\ns\nt'],
        [TokenType.ATTR_QUOTE, '\''],
        [TokenType.TAG_OPEN_END],
        [TokenType.EOF],
      ]);
    });

    test('should store the locations', () {
      expect(tokenizeAndHumanizeSourceSpans('<t a=b>'), [
        [TokenType.TAG_OPEN_START, '<t'],
        [TokenType.ATTR_NAME, 'a'],
        [TokenType.ATTR_VALUE_TEXT, 'b'],
        [TokenType.TAG_OPEN_END, '>'],
        [TokenType.EOF, ''],
      ]);
    });

    test('should report missing closing single quote', () {
      expect(tokenizeAndHumanizeErrors('<t a=\'b>'), [
        ['Unexpected character "EOF"', '0:8'],
      ]);
    });

    test('should report missing closing double quote', () {
      expect(tokenizeAndHumanizeErrors('<t a="b>'), [
        ['Unexpected character "EOF"', '0:8'],
      ]);
    });

    test('should permit more characters in square-bracketed attributes', () {
      expect(
          tokenizeAndHumanizeParts('<foo [class.text-primary/80]="expr"/>'), [
        [TokenType.TAG_OPEN_START, '', 'foo'],
        [TokenType.ATTR_NAME, '', '[class.text-primary/80]'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.ATTR_VALUE_TEXT, 'expr'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.TAG_OPEN_END_VOID],
        [TokenType.EOF],
      ]);
      expect(
          tokenizeAndHumanizeParts(
              '<foo [class.data-active:text-green-300/80]="expr"/>'),
          [
            [TokenType.TAG_OPEN_START, '', 'foo'],
            [TokenType.ATTR_NAME, '', '[class.data-active:text-green-300/80]'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_VALUE_TEXT, 'expr'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.TAG_OPEN_END_VOID],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeParts(
              '<foo [class.data-[size=\'large\']:p-8] = "expr"/>'),
          [
            [TokenType.TAG_OPEN_START, '', 'foo'],
            [TokenType.ATTR_NAME, '', '[class.data-[size=\'large\']:p-8]'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_VALUE_TEXT, 'expr'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.TAG_OPEN_END_VOID],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeParts('<foo [class.data-[size=\'large\']:p-8]/>'),
          [
            [TokenType.TAG_OPEN_START, '', 'foo'],
            [TokenType.ATTR_NAME, '', '[class.data-[size=\'large\']:p-8]'],
            [TokenType.TAG_OPEN_END_VOID],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeParts(
              '<foo [class.data-[size=\'hello white space\']]="expr"/>'),
          [
            [TokenType.TAG_OPEN_START, '', 'foo'],
            [
              TokenType.ATTR_NAME,
              '',
              '[class.data-[size=\'hello white space\']]'
            ],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_VALUE_TEXT, 'expr'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.TAG_OPEN_END_VOID],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeParts(
            '<foo [class.text-primary/80]="expr" ' +
                '[class.data-active:text-green-300/80]="expr2" ' +
                '[class.data-[size=\'large\']:p-8] = "expr3" some-attr/>',
          ),
          [
            [TokenType.TAG_OPEN_START, '', 'foo'],
            [TokenType.ATTR_NAME, '', '[class.text-primary/80]'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_VALUE_TEXT, 'expr'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_NAME, '', '[class.data-active:text-green-300/80]'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_VALUE_TEXT, 'expr2'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_NAME, '', '[class.data-[size=\'large\']:p-8]'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_VALUE_TEXT, 'expr3'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_NAME, '', 'some-attr'],
            [TokenType.TAG_OPEN_END_VOID],
            [TokenType.EOF],
          ]);
    });

    test('should allow mismatched square brackets in attribute name', () {
      expect(tokenizeAndHumanizeParts('<foo [class.a]b]c]="expr"/>'), [
        [TokenType.TAG_OPEN_START, '', 'foo'],
        [TokenType.ATTR_NAME, '', '[class.a]b]c]'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.ATTR_VALUE_TEXT, 'expr'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.TAG_OPEN_END_VOID],
        [TokenType.EOF],
      ]);
      expect(tokenizeAndHumanizeParts('<foo [class.a[]][[]]b]][c]/>'), [
        [TokenType.TAG_OPEN_START, '', 'foo'],
        [TokenType.ATTR_NAME, '', '[class.a[]][[]]b]][c]'],
        [TokenType.TAG_OPEN_END_VOID],
        [TokenType.EOF],
      ]);
    });

    test('should stop permissive parsing of square brackets on new line', () {
      expect(
          tokenizeAndHumanizeParts('<foo [class.text-\nprimary/80]="expr"/>'), [
        [TokenType.INCOMPLETE_TAG_OPEN, '', 'foo'],
        [TokenType.ATTR_NAME, '', '[class.text-'],
        [TokenType.ATTR_NAME, '', 'primary'],
        [TokenType.TEXT, '80]="expr"/>'],
        [TokenType.EOF],
      ]);
    });
  });

  group('closing tags', () {
    test('should parse closing tags without prefix', () {
      expect(tokenizeAndHumanizeParts('</test>'), [
        [TokenType.TAG_CLOSE, '', 'test'],
        [TokenType.EOF],
      ]);
    });

    test('should parse closing tags with prefix', () {
      expect(tokenizeAndHumanizeParts('</ns1:test>'), [
        [TokenType.TAG_CLOSE, 'ns1', 'test'],
        [TokenType.EOF],
      ]);
    });

    test('should allow whitespace', () {
      expect(tokenizeAndHumanizeParts('</ test >'), [
        [TokenType.TAG_CLOSE, '', 'test'],
        [TokenType.EOF],
      ]);
    });

    test('should store the locations', () {
      expect(tokenizeAndHumanizeSourceSpans('</test>'), [
        [TokenType.TAG_CLOSE, '</test>'],
        [TokenType.EOF, ''],
      ]);
    });

    test('should report missing name after </', () {
      expect(tokenizeAndHumanizeErrors('</'), [
        ['Unexpected character "EOF"', '0:2']
      ]);
    });

    test('should report missing >', () {
      expect(tokenizeAndHumanizeErrors('</test'), [
        ['Unexpected character "EOF"', '0:6']
      ]);
    });
  });

  group('entities', () {
    test('should parse named entities', () {
      expect(tokenizeAndHumanizeParts('a&amp;b'), [
        [TokenType.TEXT, 'a'],
        [TokenType.ENCODED_ENTITY, '&', '&amp;'],
        [TokenType.TEXT, 'b'],
        [TokenType.EOF],
      ]);
    });

    test('should parse named entities containing digits', () {
      expect(tokenizeAndHumanizeParts('&sup1;'), [
        [TokenType.TEXT, ''],
        [TokenType.ENCODED_ENTITY, '\u{B9}', '&sup1;'],
        [TokenType.TEXT, ''],
        [TokenType.EOF],
      ]);
      expect(tokenizeAndHumanizeParts('&frac12;'), [
        [TokenType.TEXT, ''],
        [TokenType.ENCODED_ENTITY, '\u{BD}', '&frac12;'],
        [TokenType.TEXT, ''],
        [TokenType.EOF],
      ]);
      expect(tokenizeAndHumanizeParts('&blk34;'), [
        [TokenType.TEXT, ''],
        [TokenType.ENCODED_ENTITY, '\u{2593}', '&blk34;'],
        [TokenType.TEXT, ''],
        [TokenType.EOF],
      ]);
    });

    test('should parse hexadecimal entities', () {
      expect(tokenizeAndHumanizeParts('&#x41;&#X41;'), [
        [TokenType.TEXT, ''],
        [TokenType.ENCODED_ENTITY, 'A', '&#x41;'],
        [TokenType.TEXT, ''],
        [TokenType.ENCODED_ENTITY, 'A', '&#X41;'],
        [TokenType.TEXT, ''],
        [TokenType.EOF],
      ]);
    });

    test('should parse decimal entities', () {
      expect(tokenizeAndHumanizeParts('&#65;'), [
        [TokenType.TEXT, ''],
        [TokenType.ENCODED_ENTITY, 'A', '&#65;'],
        [TokenType.TEXT, ''],
        [TokenType.EOF],
      ]);
    });

    test('should parse entities with more than 4 hex digits', () {
      // Test 5 hex digit entity: &#x1F6C8; (🛈 - Circled Information Source)
      expect(tokenizeAndHumanizeParts('&#x1F6C8;'), [
        [TokenType.TEXT, ''],
        [TokenType.ENCODED_ENTITY, '\u{1F6C8}', '&#x1F6C8;'],
        [TokenType.TEXT, ''],
        [TokenType.EOF],
      ]);
    });

    test('should parse entities with more than 4 decimal digits', () {
      // Test decimal entity: &#128712; (🛈 - Circled Information Source)
      expect(tokenizeAndHumanizeParts('&#128712;'), [
        [TokenType.TEXT, ''],
        [TokenType.ENCODED_ENTITY, '\u{1F6C8}', '&#128712;'],
        [TokenType.TEXT, ''],
        [TokenType.EOF],
      ]);
    });

    test('should store the locations', () {
      expect(tokenizeAndHumanizeSourceSpans('a&amp;b'), [
        [TokenType.TEXT, 'a'],
        [TokenType.ENCODED_ENTITY, '&amp;'],
        [TokenType.TEXT, 'b'],
        [TokenType.EOF, ''],
      ]);
    });

    test('should report malformed/unknown entities', () {
      expect(tokenizeAndHumanizeErrors('&tbo;'), [
        [
          'Unknown entity "tbo" - use the "&#<decimal>;" or  "&#x<hex>;" syntax',
          '0:0'
        ],
      ]);
      expect(tokenizeAndHumanizeErrors('&#3sdf;'), [
        [
          'Unable to parse entity "&#3s" - decimal character reference entities must end with ";"',
          '0:4',
        ],
      ]);
      expect(tokenizeAndHumanizeErrors('&#xasdf;'), [
        [
          'Unable to parse entity "&#xas" - hexadecimal character reference entities must end with ";"',
          '0:5',
        ],
      ]);

      expect(tokenizeAndHumanizeErrors('&#xABC'), [
        ['Unexpected character "EOF"', '0:6']
      ]);
    });

    test('should not parse js object methods', () {
      expect(tokenizeAndHumanizeErrors('&valueOf;'), [
        [
          'Unknown entity "valueOf" - use the "&#<decimal>;" or  "&#x<hex>;" syntax',
          '0:0'
        ],
      ]);
    });
  });

  group('regular text', () {
    test('should parse text', () {
      expect(tokenizeAndHumanizeParts('a'), [
        [TokenType.TEXT, 'a'],
        [TokenType.EOF]
      ]);
    });

    test('should parse interpolation', () {
      expect(
          tokenizeAndHumanizeParts(
              '{{ a }}b{{ c // comment }}d{{ e "}} \' " f }}g{{ h // " i }}'),
          [
            [TokenType.TEXT, ''],
            [TokenType.INTERPOLATION, '{{', ' a ', '}}'],
            [TokenType.TEXT, 'b'],
            [TokenType.INTERPOLATION, '{{', ' c // comment ', '}}'],
            [TokenType.TEXT, 'd'],
            [TokenType.INTERPOLATION, '{{', ' e "}} \' " f ', '}}'],
            [TokenType.TEXT, 'g'],
            [TokenType.INTERPOLATION, '{{', ' h // " i ', '}}'],
            [TokenType.TEXT, ''],
            [TokenType.EOF],
          ]);

      expect(tokenizeAndHumanizeSourceSpans('{{ a }}b{{ c // comment }}'), [
        [TokenType.TEXT, ''],
        [TokenType.INTERPOLATION, '{{ a }}'],
        [TokenType.TEXT, 'b'],
        [TokenType.INTERPOLATION, '{{ c // comment }}'],
        [TokenType.TEXT, ''],
        [TokenType.EOF, ''],
      ]);
    });

    test('should handle CR & LF in text', () {
      expect(tokenizeAndHumanizeParts('t\ne\rs\r\nt'), [
        [TokenType.TEXT, 't\ne\ns\nt'],
        [TokenType.EOF],
      ]);

      expect(tokenizeAndHumanizeSourceSpans('t\ne\rs\r\nt'), [
        [TokenType.TEXT, 't\ne\rs\r\nt'],
        [TokenType.EOF, ''],
      ]);
    });

    test('should handle CR & LF in interpolation', () {
      expect(tokenizeAndHumanizeParts('{{t\ne\rs\r\nt}}'), [
        [TokenType.TEXT, ''],
        [TokenType.INTERPOLATION, '{{', 't\ne\ns\nt', '}}'],
        [TokenType.TEXT, ''],
        [TokenType.EOF],
      ]);

      expect(tokenizeAndHumanizeSourceSpans('{{t\ne\rs\r\nt}}'), [
        [TokenType.TEXT, ''],
        [TokenType.INTERPOLATION, '{{t\ne\rs\r\nt}}'],
        [TokenType.TEXT, ''],
        [TokenType.EOF, ''],
      ]);
    });

    test('should parse entities', () {
      expect(tokenizeAndHumanizeParts('a&amp;b'), [
        [TokenType.TEXT, 'a'],
        [TokenType.ENCODED_ENTITY, '&', '&amp;'],
        [TokenType.TEXT, 'b'],
        [TokenType.EOF],
      ]);

      expect(tokenizeAndHumanizeSourceSpans('a&amp;b'), [
        [TokenType.TEXT, 'a'],
        [TokenType.ENCODED_ENTITY, '&amp;'],
        [TokenType.TEXT, 'b'],
        [TokenType.EOF, ''],
      ]);
    });

    test('should parse text starting with "&"', () {
      expect(tokenizeAndHumanizeParts('a && b &'), [
        [TokenType.TEXT, 'a && b &'],
        [TokenType.EOF],
      ]);
    });

    test('should store the locations', () {
      expect(tokenizeAndHumanizeSourceSpans('a'), [
        [TokenType.TEXT, 'a'],
        [TokenType.EOF, ''],
      ]);
    });

    test('should allow "<" in text nodes', () {
      expect(tokenizeAndHumanizeParts('{{ a < b ? c : d }}'), [
        [TokenType.TEXT, ''],
        [TokenType.INTERPOLATION, '{{', ' a < b ? c : d ', '}}'],
        [TokenType.TEXT, ''],
        [TokenType.EOF],
      ]);

      expect(tokenizeAndHumanizeSourceSpans('<p>a<b</p>'), [
        [TokenType.TAG_OPEN_START, '<p'],
        [TokenType.TAG_OPEN_END, '>'],
        [TokenType.TEXT, 'a'],
        [TokenType.INCOMPLETE_TAG_OPEN, '<b'],
        [TokenType.TAG_CLOSE, '</p>'],
        [TokenType.EOF, ''],
      ]);

      expect(tokenizeAndHumanizeParts('< a>'), [
        [TokenType.TEXT, '< a>'],
        [TokenType.EOF]
      ]);
    });

    test('should break out of interpolation in text token on valid start tag',
        () {
      expect(tokenizeAndHumanizeParts('{{ a <b && c > d }}'), [
        [TokenType.TEXT, ''],
        [TokenType.INTERPOLATION, '{{', ' a '],
        [TokenType.TEXT, ''],
        [TokenType.TAG_OPEN_START, '', 'b'],
        [TokenType.ATTR_NAME, '', '&&'],
        [TokenType.ATTR_NAME, '', 'c'],
        [TokenType.TAG_OPEN_END],
        [TokenType.TEXT, ' d '],
        [TokenType.BLOCK_CLOSE],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test('should break out of interpolation in text token on valid comment',
        () {
      expect(tokenizeAndHumanizeParts('{{ a }<!---->}'), [
        [TokenType.TEXT, ''],
        [TokenType.INTERPOLATION, '{{', ' a }'],
        [TokenType.TEXT, ''],
        [TokenType.COMMENT_START],
        [TokenType.RAW_TEXT, ''],
        [TokenType.COMMENT_END],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test('should end interpolation on a valid closing tag', () {
      expect(tokenizeAndHumanizeParts('<p>{{ a </p>'), [
        [TokenType.TAG_OPEN_START, '', 'p'],
        [TokenType.TAG_OPEN_END],
        [TokenType.TEXT, ''],
        [TokenType.INTERPOLATION, '{{', ' a '],
        [TokenType.TEXT, ''],
        [TokenType.TAG_CLOSE, '', 'p'],
        [TokenType.EOF],
      ]);
    });

    test('should break out of interpolation in text token on valid CDATA', () {
      expect(tokenizeAndHumanizeParts('{{ a }<![CDATA[]]>}'), [
        [TokenType.TEXT, ''],
        [TokenType.INTERPOLATION, '{{', ' a }'],
        [TokenType.TEXT, ''],
        [TokenType.CDATA_START],
        [TokenType.RAW_TEXT, ''],
        [TokenType.CDATA_END],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test('should ignore invalid start tag in interpolation', () {
      // Note that if the `<=` is considered an "end of text" then the following `{` would
      // incorrectly be considered part of an ICU.
      expect(
          tokenizeAndHumanizeParts('<code>{{\'<={\'}}</code>',
              TokenizeOptions(tokenizeExpansionForms: true)),
          [
            [TokenType.TAG_OPEN_START, '', 'code'],
            [TokenType.TAG_OPEN_END],
            [TokenType.TEXT, ''],
            [TokenType.INTERPOLATION, '{{', '\'<={\'', '}}'],
            [TokenType.TEXT, ''],
            [TokenType.TAG_CLOSE, '', 'code'],
            [TokenType.EOF],
          ]);
    });

    test('should parse start tags quotes in place of an attribute name as text',
        () {
      expect(tokenizeAndHumanizeParts('<t ">'), [
        [TokenType.INCOMPLETE_TAG_OPEN, '', 't'],
        [TokenType.TEXT, '">'],
        [TokenType.EOF],
      ]);

      expect(tokenizeAndHumanizeParts('<t \'>'), [
        [TokenType.INCOMPLETE_TAG_OPEN, '', 't'],
        [TokenType.TEXT, '\'>'],
        [TokenType.EOF],
      ]);
    });

    test(
        'should parse start tags quotes in place of an attribute name (after a valid attribute)',
        () {
      expect(tokenizeAndHumanizeParts('<t a="b" ">'), [
        [TokenType.INCOMPLETE_TAG_OPEN, '', 't'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.ATTR_VALUE_TEXT, 'b'],
        [TokenType.ATTR_QUOTE, '"'],
        // TODO(ayazhafiz): the " symbol should be a synthetic attribute,
        // allowing us to complete the opening tag correctly.
        [TokenType.TEXT, '">'],
        [TokenType.EOF],
      ]);

      expect(tokenizeAndHumanizeParts('<t a=\'b\' \'>'), [
        [TokenType.INCOMPLETE_TAG_OPEN, '', 't'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.ATTR_QUOTE, '\''],
        [TokenType.ATTR_VALUE_TEXT, 'b'],
        [TokenType.ATTR_QUOTE, '\''],
        // TODO(ayazhafiz): the ' symbol should be a synthetic attribute,
        // allowing us to complete the opening tag correctly.
        [TokenType.TEXT, '\'>'],
        [TokenType.EOF],
      ]);
    });

    test('should be able to escape {', () {
      expect(tokenizeAndHumanizeParts('{{ "{" }}'), [
        [TokenType.TEXT, ''],
        [TokenType.INTERPOLATION, '{{', ' "{" ', '}}'],
        [TokenType.TEXT, ''],
        [TokenType.EOF],
      ]);
    });

    test('should be able to escape {{', () {
      expect(tokenizeAndHumanizeParts('{{ "{{" }}'), [
        [TokenType.TEXT, ''],
        [TokenType.INTERPOLATION, '{{', ' "{{" ', '}}'],
        [TokenType.TEXT, ''],
        [TokenType.EOF],
      ]);
    });

    test(
        'should capture everything up to the end of file in the interpolation expression part if there are mismatched quotes',
        () {
      expect(tokenizeAndHumanizeParts('{{ "{{a}}\' }}'), [
        [TokenType.TEXT, ''],
        [TokenType.INTERPOLATION, '{{', ' "{{a}}\' }}'],
        [TokenType.TEXT, ''],
        [TokenType.EOF],
      ]);
    });

    test('should treat expansion form as text when they are not parsed', () {
      expect(
          tokenizeAndHumanizeParts(
              '<span>{a, b, =4 {c}}</span>',
              TokenizeOptions(
                tokenizeExpansionForms: false,
                tokenizeBlocks: false,
              )),
          [
            [TokenType.TAG_OPEN_START, '', 'span'],
            [TokenType.TAG_OPEN_END],
            [TokenType.TEXT, '{a, b, =4 {c}}'],
            [TokenType.TAG_CLOSE, '', 'span'],
            [TokenType.EOF],
          ]);
    });
  });

  group('raw text', () {
    test('should parse text', () {
      expect(tokenizeAndHumanizeParts('<script>t\ne\rs\r\nt</script>'), [
        [TokenType.TAG_OPEN_START, '', 'script'],
        [TokenType.TAG_OPEN_END],
        [TokenType.RAW_TEXT, 't\ne\ns\nt'],
        [TokenType.TAG_CLOSE, '', 'script'],
        [TokenType.EOF],
      ]);
    });

    test('should not detect entities', () {
      expect(tokenizeAndHumanizeParts('<script>&amp;</SCRIPT>'), [
        [TokenType.TAG_OPEN_START, '', 'script'],
        [TokenType.TAG_OPEN_END],
        [TokenType.RAW_TEXT, '&amp;'],
        [TokenType.TAG_CLOSE, '', 'script'],
        [TokenType.EOF],
      ]);
    });

    test('should ignore other opening tags', () {
      expect(tokenizeAndHumanizeParts('<script>a<div></script>'), [
        [TokenType.TAG_OPEN_START, '', 'script'],
        [TokenType.TAG_OPEN_END],
        [TokenType.RAW_TEXT, 'a<div>'],
        [TokenType.TAG_CLOSE, '', 'script'],
        [TokenType.EOF],
      ]);
    });

    test('should ignore other closing tags', () {
      expect(tokenizeAndHumanizeParts('<script>a</test></script>'), [
        [TokenType.TAG_OPEN_START, '', 'script'],
        [TokenType.TAG_OPEN_END],
        [TokenType.RAW_TEXT, 'a</test>'],
        [TokenType.TAG_CLOSE, '', 'script'],
        [TokenType.EOF],
      ]);
    });

    test('should store the locations', () {
      expect(tokenizeAndHumanizeSourceSpans('<script>a</script>'), [
        [TokenType.TAG_OPEN_START, '<script'],
        [TokenType.TAG_OPEN_END, '>'],
        [TokenType.RAW_TEXT, 'a'],
        [TokenType.TAG_CLOSE, '</script>'],
        [TokenType.EOF, ''],
      ]);
    });
  });

  group('escapable raw text', () {
    test('should parse text', () {
      expect(tokenizeAndHumanizeParts('<title>t\ne\rs\r\nt</title>'), [
        [TokenType.TAG_OPEN_START, '', 'title'],
        [TokenType.TAG_OPEN_END],
        [TokenType.ESCAPABLE_RAW_TEXT, 't\ne\ns\nt'],
        [TokenType.TAG_CLOSE, '', 'title'],
        [TokenType.EOF],
      ]);
    });

    test('should detect entities', () {
      expect(tokenizeAndHumanizeParts('<title>&amp;</title>'), [
        [TokenType.TAG_OPEN_START, '', 'title'],
        [TokenType.TAG_OPEN_END],
        [TokenType.ESCAPABLE_RAW_TEXT, ''],
        [TokenType.ENCODED_ENTITY, '&', '&amp;'],
        [TokenType.ESCAPABLE_RAW_TEXT, ''],
        [TokenType.TAG_CLOSE, '', 'title'],
        [TokenType.EOF],
      ]);
    });

    test('should ignore other opening tags', () {
      expect(tokenizeAndHumanizeParts('<title>a<div></title>'), [
        [TokenType.TAG_OPEN_START, '', 'title'],
        [TokenType.TAG_OPEN_END],
        [TokenType.ESCAPABLE_RAW_TEXT, 'a<div>'],
        [TokenType.TAG_CLOSE, '', 'title'],
        [TokenType.EOF],
      ]);
    });

    test('should ignore other closing tags', () {
      expect(tokenizeAndHumanizeParts('<title>a</test></title>'), [
        [TokenType.TAG_OPEN_START, '', 'title'],
        [TokenType.TAG_OPEN_END],
        [TokenType.ESCAPABLE_RAW_TEXT, 'a</test>'],
        [TokenType.TAG_CLOSE, '', 'title'],
        [TokenType.EOF],
      ]);
    });

    test('should store the locations', () {
      expect(tokenizeAndHumanizeSourceSpans('<title>a</title>'), [
        [TokenType.TAG_OPEN_START, '<title'],
        [TokenType.TAG_OPEN_END, '>'],
        [TokenType.ESCAPABLE_RAW_TEXT, 'a'],
        [TokenType.TAG_CLOSE, '</title>'],
        [TokenType.EOF, ''],
      ]);
    });
  });

  group('parsable data', () {
    test('should parse an SVG <title> tag', () {
      expect(tokenizeAndHumanizeParts('<svg:title>test</svg:title>'), [
        [TokenType.TAG_OPEN_START, 'svg', 'title'],
        [TokenType.TAG_OPEN_END],
        [TokenType.TEXT, 'test'],
        [TokenType.TAG_CLOSE, 'svg', 'title'],
        [TokenType.EOF],
      ]);
    });

    test('should parse an SVG <title> tag with children', () {
      expect(tokenizeAndHumanizeParts('<svg:title><f>test</f></svg:title>'), [
        [TokenType.TAG_OPEN_START, 'svg', 'title'],
        [TokenType.TAG_OPEN_END],
        [TokenType.TAG_OPEN_START, '', 'f'],
        [TokenType.TAG_OPEN_END],
        [TokenType.TEXT, 'test'],
        [TokenType.TAG_CLOSE, '', 'f'],
        [TokenType.TAG_CLOSE, 'svg', 'title'],
        [TokenType.EOF],
      ]);
    });
  });

  group('expansion forms', () {
    test('should parse an expansion form', () {
      expect(
          tokenizeAndHumanizeParts(
              '{one.two, three, =4 {four} =5 {five} foo {bar} }',
              TokenizeOptions(
                tokenizeExpansionForms: true,
              )),
          [
            [TokenType.EXPANSION_FORM_START],
            [TokenType.RAW_TEXT, 'one.two'],
            [TokenType.RAW_TEXT, 'three'],
            [TokenType.EXPANSION_CASE_VALUE, '=4'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'four'],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_CASE_VALUE, '=5'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'five'],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_CASE_VALUE, 'foo'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'bar'],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_FORM_END],
            [TokenType.EOF],
          ]);
    });

    test('should parse an expansion form with text elements surrounding it',
        () {
      expect(
          tokenizeAndHumanizeParts(
              'before{one.two, three, =4 {four}}after',
              TokenizeOptions(
                tokenizeExpansionForms: true,
              )),
          [
            [TokenType.TEXT, 'before'],
            [TokenType.EXPANSION_FORM_START],
            [TokenType.RAW_TEXT, 'one.two'],
            [TokenType.RAW_TEXT, 'three'],
            [TokenType.EXPANSION_CASE_VALUE, '=4'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'four'],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_FORM_END],
            [TokenType.TEXT, 'after'],
            [TokenType.EOF],
          ]);
    });

    test('should parse an expansion form as a tag single child', () {
      expect(
          tokenizeAndHumanizeParts(
              '<div><span>{a, b, =4 {c}}</span></div>',
              TokenizeOptions(
                tokenizeExpansionForms: true,
              )),
          [
            [TokenType.TAG_OPEN_START, '', 'div'],
            [TokenType.TAG_OPEN_END],
            [TokenType.TAG_OPEN_START, '', 'span'],
            [TokenType.TAG_OPEN_END],
            [TokenType.EXPANSION_FORM_START],
            [TokenType.RAW_TEXT, 'a'],
            [TokenType.RAW_TEXT, 'b'],
            [TokenType.EXPANSION_CASE_VALUE, '=4'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'c'],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_FORM_END],
            [TokenType.TAG_CLOSE, '', 'span'],
            [TokenType.TAG_CLOSE, '', 'div'],
            [TokenType.EOF],
          ]);
    });

    test('should parse an expansion form with whitespace surrounding it', () {
      expect(
          tokenizeAndHumanizeParts(
              '<div><span> {a, b, =4 {c}} </span></div>',
              TokenizeOptions(
                tokenizeExpansionForms: true,
              )),
          [
            [TokenType.TAG_OPEN_START, '', 'div'],
            [TokenType.TAG_OPEN_END],
            [TokenType.TAG_OPEN_START, '', 'span'],
            [TokenType.TAG_OPEN_END],
            [TokenType.TEXT, ' '],
            [TokenType.EXPANSION_FORM_START],
            [TokenType.RAW_TEXT, 'a'],
            [TokenType.RAW_TEXT, 'b'],
            [TokenType.EXPANSION_CASE_VALUE, '=4'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'c'],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_FORM_END],
            [TokenType.TEXT, ' '],
            [TokenType.TAG_CLOSE, '', 'span'],
            [TokenType.TAG_CLOSE, '', 'div'],
            [TokenType.EOF],
          ]);
    });

    test('should parse an expansion forms with elements in it', () {
      expect(
          tokenizeAndHumanizeParts(
              '{one.two, three, =4 {four <b>a</b>}}',
              TokenizeOptions(
                tokenizeExpansionForms: true,
              )),
          [
            [TokenType.EXPANSION_FORM_START],
            [TokenType.RAW_TEXT, 'one.two'],
            [TokenType.RAW_TEXT, 'three'],
            [TokenType.EXPANSION_CASE_VALUE, '=4'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'four '],
            [TokenType.TAG_OPEN_START, '', 'b'],
            [TokenType.TAG_OPEN_END],
            [TokenType.TEXT, 'a'],
            [TokenType.TAG_CLOSE, '', 'b'],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_FORM_END],
            [TokenType.EOF],
          ]);
    });

    test('should parse an expansion forms containing an interpolation', () {
      expect(
          tokenizeAndHumanizeParts(
              '{one.two, three, =4 {four {{a}}}}',
              TokenizeOptions(
                tokenizeExpansionForms: true,
              )),
          [
            [TokenType.EXPANSION_FORM_START],
            [TokenType.RAW_TEXT, 'one.two'],
            [TokenType.RAW_TEXT, 'three'],
            [TokenType.EXPANSION_CASE_VALUE, '=4'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'four '],
            [TokenType.INTERPOLATION, '{{', 'a', '}}'],
            [TokenType.TEXT, ''],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_FORM_END],
            [TokenType.EOF],
          ]);
    });

    test('should parse nested expansion forms', () {
      expect(
          tokenizeAndHumanizeParts(
              '{one.two, three, =4 { {xx, yy, =x {one}} }}',
              TokenizeOptions(
                tokenizeExpansionForms: true,
              )),
          [
            [TokenType.EXPANSION_FORM_START],
            [TokenType.RAW_TEXT, 'one.two'],
            [TokenType.RAW_TEXT, 'three'],
            [TokenType.EXPANSION_CASE_VALUE, '=4'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.EXPANSION_FORM_START],
            [TokenType.RAW_TEXT, 'xx'],
            [TokenType.RAW_TEXT, 'yy'],
            [TokenType.EXPANSION_CASE_VALUE, '=x'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'one'],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_FORM_END],
            [TokenType.TEXT, ' '],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_FORM_END],
            [TokenType.EOF],
          ]);
    });

    group('[line ending normalization', () {
      group('{escapedString: true}', () {
        test(
            'should normalize line-endings in expansion forms if `i18nNormalizeLineEndingsInICUs` is true',
            () {
          final result = tokenizeWithoutErrors(
            '{\r\n' +
                '    messages.length,\r\n' +
                '    plural,\r\n' +
                '    =0 {You have \r\nno\r\n messages}\r\n' +
                '    =1 {One {{message}}}}\r\n',
            TokenizeOptions(
              tokenizeExpansionForms: true,
              escapedString: true,
              i18nNormalizeLineEndingsInICUs: true,
            ),
          );

          expect(humanizeParts(result.tokens), [
            [TokenType.EXPANSION_FORM_START],
            [TokenType.RAW_TEXT, '\n    messages.length'],
            [TokenType.RAW_TEXT, 'plural'],
            [TokenType.EXPANSION_CASE_VALUE, '=0'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'You have \nno\n messages'],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_CASE_VALUE, '=1'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'One '],
            [TokenType.INTERPOLATION, '{{', 'message', '}}'],
            [TokenType.TEXT, ''],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_FORM_END],
            [TokenType.TEXT, '\n'],
            [TokenType.EOF],
          ]);

          expect(result.nonNormalizedIcuExpressions, []);
        });

        test(
            'should not normalize line-endings in ICU expressions when `i18nNormalizeLineEndingsInICUs` is not defined',
            () {
          final result = tokenizeWithoutErrors(
            '{\r\n' +
                '    messages.length,\r\n' +
                '    plural,\r\n' +
                '    =0 {You have \r\nno\r\n messages}\r\n' +
                '    =1 {One {{message}}}}\r\n',
            TokenizeOptions(tokenizeExpansionForms: true, escapedString: true),
          );

          expect(humanizeParts(result.tokens), [
            [TokenType.EXPANSION_FORM_START],
            [TokenType.RAW_TEXT, '\r\n    messages.length'],
            [TokenType.RAW_TEXT, 'plural'],
            [TokenType.EXPANSION_CASE_VALUE, '=0'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'You have \nno\n messages'],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_CASE_VALUE, '=1'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'One '],
            [TokenType.INTERPOLATION, '{{', 'message', '}}'],
            [TokenType.TEXT, ''],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_FORM_END],
            [TokenType.TEXT, '\n'],
            [TokenType.EOF],
          ]);

          expect(result.nonNormalizedIcuExpressions.length, 1);
          expect(
            result.nonNormalizedIcuExpressions[0].sourceSpan.toString(),
            '\r\n    messages.length',
          );
        });

        test(
            'should not normalize line endings in nested expansion forms when `i18nNormalizeLineEndingsInICUs` is not defined',
            () {
          final result = tokenizeWithoutErrors(
            '{\r\n' +
                '  messages.length, plural,\r\n' +
                '  =0 { zero \r\n' +
                '       {\r\n' +
                '         p.gender, select,\r\n' +
                '         male {m}\r\n' +
                '       }\r\n' +
                '     }\r\n' +
                '}',
            TokenizeOptions(tokenizeExpansionForms: true, escapedString: true),
          );
          expect(humanizeParts(result.tokens), [
            [TokenType.EXPANSION_FORM_START],
            [TokenType.RAW_TEXT, '\r\n  messages.length'],
            [TokenType.RAW_TEXT, 'plural'],
            [TokenType.EXPANSION_CASE_VALUE, '=0'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'zero \n       '],
            [TokenType.EXPANSION_FORM_START],
            [TokenType.RAW_TEXT, '\r\n         p.gender'],
            [TokenType.RAW_TEXT, 'select'],
            [TokenType.EXPANSION_CASE_VALUE, 'male'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'm'],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_FORM_END],
            [TokenType.TEXT, '\n     '],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_FORM_END],
            [TokenType.EOF],
          ]);

          expect(result.nonNormalizedIcuExpressions.length, 2);
          expect(
            result.nonNormalizedIcuExpressions[0].sourceSpan.toString(),
            '\r\n  messages.length',
          );
          expect(
            result.nonNormalizedIcuExpressions[1].sourceSpan.toString(),
            '\r\n         p.gender',
          );
        });
      });

      group('{escapedString: false}', () {
        test(
            'should normalize line-endings in expansion forms if `i18nNormalizeLineEndingsInICUs` is true',
            () {
          final result = tokenizeWithoutErrors(
            '{\r\n' +
                '    messages.length,\r\n' +
                '    plural,\r\n' +
                '    =0 {You have \r\nno\r\n messages}\r\n' +
                '    =1 {One {{message}}}}\r\n',
            TokenizeOptions(
              tokenizeExpansionForms: true,
              escapedString: false,
              i18nNormalizeLineEndingsInICUs: true,
            ),
          );

          expect(humanizeParts(result.tokens), [
            [TokenType.EXPANSION_FORM_START],
            [TokenType.RAW_TEXT, '\n    messages.length'],
            [TokenType.RAW_TEXT, 'plural'],
            [TokenType.EXPANSION_CASE_VALUE, '=0'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'You have \nno\n messages'],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_CASE_VALUE, '=1'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'One '],
            [TokenType.INTERPOLATION, '{{', 'message', '}}'],
            [TokenType.TEXT, ''],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_FORM_END],
            [TokenType.TEXT, '\n'],
            [TokenType.EOF],
          ]);

          expect(result.nonNormalizedIcuExpressions, []);
        });

        test(
            'should not normalize line-endings in ICU expressions when `i18nNormalizeLineEndingsInICUs` is not defined (escapeString: false)',
            () {
          final result = tokenizeWithoutErrors(
            '{\r\n' +
                '    messages.length,\r\n' +
                '    plural,\r\n' +
                '    =0 {You have \r\nno\r\n messages}\r\n' +
                '    =1 {One {{message}}}}\r\n',
            TokenizeOptions(tokenizeExpansionForms: true, escapedString: false),
          );

          expect(humanizeParts(result.tokens), [
            [TokenType.EXPANSION_FORM_START],
            [TokenType.RAW_TEXT, '\r\n    messages.length'],
            [TokenType.RAW_TEXT, 'plural'],
            [TokenType.EXPANSION_CASE_VALUE, '=0'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'You have \nno\n messages'],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_CASE_VALUE, '=1'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'One '],
            [TokenType.INTERPOLATION, '{{', 'message', '}}'],
            [TokenType.TEXT, ''],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_FORM_END],
            [TokenType.TEXT, '\n'],
            [TokenType.EOF],
          ]);

          expect(result.nonNormalizedIcuExpressions.length, 1);
          expect(
            result.nonNormalizedIcuExpressions[0].sourceSpan.toString(),
            '\r\n    messages.length',
          );
        });

        test(
            'should not normalize line endings in nested expansion forms when `i18nNormalizeLineEndingsInICUs` is not defined',
            () {
          final result = tokenizeWithoutErrors(
            '{\r\n' +
                '  messages.length, plural,\r\n' +
                '  =0 { zero \r\n' +
                '       {\r\n' +
                '         p.gender, select,\r\n' +
                '         male {m}\r\n' +
                '       }\r\n' +
                '     }\r\n' +
                '}',
            TokenizeOptions(tokenizeExpansionForms: true),
          );

          expect(humanizeParts(result.tokens), [
            [TokenType.EXPANSION_FORM_START],
            [TokenType.RAW_TEXT, '\r\n  messages.length'],
            [TokenType.RAW_TEXT, 'plural'],
            [TokenType.EXPANSION_CASE_VALUE, '=0'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'zero \n       '],
            [TokenType.EXPANSION_FORM_START],
            [TokenType.RAW_TEXT, '\r\n         p.gender'],
            [TokenType.RAW_TEXT, 'select'],
            [TokenType.EXPANSION_CASE_VALUE, 'male'],
            [TokenType.EXPANSION_CASE_EXP_START],
            [TokenType.TEXT, 'm'],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_FORM_END],
            [TokenType.TEXT, '\n     '],
            [TokenType.EXPANSION_CASE_EXP_END],
            [TokenType.EXPANSION_FORM_END],
            [TokenType.EOF],
          ]);

          expect(result.nonNormalizedIcuExpressions.length, 2);
          expect(
            result.nonNormalizedIcuExpressions[0].sourceSpan.toString(),
            '\r\n  messages.length',
          );
          expect(
            result.nonNormalizedIcuExpressions[1].sourceSpan.toString(),
            '\r\n         p.gender',
          );
        });
      });
    });
  });

  group('errors', () {
    test('should report unescaped "{" on error', () {
      expect(
          tokenizeAndHumanizeErrors('<p>before { after</p>',
              TokenizeOptions(tokenizeExpansionForms: true)),
          [
            [
              'Unexpected character "EOF" (Do you have an unescaped "{" in your template? Use "{{ \'{\' }}") to escape it.)',
              '0:21',
            ],
          ]);
    });

    test(
        'should report unescaped "{" as an error, even after a prematurely terminated interpolation',
        () {
      expect(
          tokenizeAndHumanizeErrors(
              '<code>{{b}<!---->}</code><pre>import {a} from \'a\';</pre>',
              TokenizeOptions(
                tokenizeExpansionForms: true,
              )),
          [
            [
              'Unexpected character "EOF" (Do you have an unescaped "{" in your template? Use "{{ \'{\' }}") to escape it.)',
              '0:56',
            ],
          ]);
    });

    test('should include 2 lines of context in message', () {
      final src = '111\n222\n333\nE\n444\n555\n666\n';
      final file = ParseSourceFile(src, 'file://');
      final location = ParseLocation(file, 12, 123, 456);
      final span = ParseSourceSpan(location, location);
      final error = ParseError(span, '**ERROR**');
      expect(
        error.toString(),
        '**ERROR** ("\n222\n333\n[ERROR ->]E\n444\n555\n"): file://@123:456',
      );
    });
  });

  group('unicode characters', () {
    test('should support unicode characters', () {
      expect(tokenizeAndHumanizeSourceSpans('<p>\u{130}</p>'), [
        [TokenType.TAG_OPEN_START, '<p'],
        [TokenType.TAG_OPEN_END, '>'],
        [TokenType.TEXT, '\u{130}'],
        [TokenType.TAG_CLOSE, '</p>'],
        [TokenType.EOF, ''],
      ]);
    });
  });

  group('(processing escaped strings)', () {
    test('should unescape standard escape sequences', () {
      expect(
          tokenizeAndHumanizeParts(
              '\\\' \\\' \\\'', TokenizeOptions(escapedString: true)),
          [
            [TokenType.TEXT, '\' \' \''],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeParts(
              '\\" \\" \\"', TokenizeOptions(escapedString: true)),
          [
            [TokenType.TEXT, '" " "'],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeParts(
              '\\` \\` \\`', TokenizeOptions(escapedString: true)),
          [
            [TokenType.TEXT, '` ` `'],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeParts(
              '\\\\ \\\\ \\\\', TokenizeOptions(escapedString: true)),
          [
            [TokenType.TEXT, '\\ \\ \\'],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeParts(
              '\\n \\n \\n', TokenizeOptions(escapedString: true)),
          [
            [TokenType.TEXT, '\n \n \n'],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeParts(
              '\\r{{\\r}}\\r', TokenizeOptions(escapedString: true)),
          [
            // post processing converts `\r` to `\n`
            [TokenType.TEXT, '\n'],
            [TokenType.INTERPOLATION, '{{', '\n', '}}'],
            [TokenType.TEXT, '\n'],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeParts(
              '\\v \\v \\v', TokenizeOptions(escapedString: true)),
          [
            [TokenType.TEXT, '\v \v \v'],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeParts(
              '\\t \\t \\t', TokenizeOptions(escapedString: true)),
          [
            [TokenType.TEXT, '\t \t \t'],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeParts(
              '\\b \\b \\b', TokenizeOptions(escapedString: true)),
          [
            [TokenType.TEXT, '\b \b \b'],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeParts(
              '\\f \\f \\f', TokenizeOptions(escapedString: true)),
          [
            [TokenType.TEXT, '\f \f \f'],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeParts(
              '\\\' \\" \\` \\\\ \\n \\r \\v \\t \\b \\f',
              TokenizeOptions(
                escapedString: true,
              )),
          [
            [TokenType.TEXT, '\' " ` \\ \n \n \v \t \b \f'],
            [TokenType.EOF]
          ]);
    });

    test('should unescape null sequences', () {
      expect(
          tokenizeAndHumanizeParts('\\0', TokenizeOptions(escapedString: true)),
          [
            [TokenType.EOF]
          ]);
      // \09 is not an octal number so the \0 is taken as EOF
      expect(
          tokenizeAndHumanizeParts(
              '\\09', TokenizeOptions(escapedString: true)),
          [
            [TokenType.EOF]
          ]);
    });

    test('should unescape octal sequences', () {
      // \19 is read as an octal `\1` followed by a normal char `9`
      // \1234 is read as an octal `\123` followed by a normal char `4`
      // \999 is not an octal number so its backslash just gets removed.
      expect(
          tokenizeAndHumanizeParts(
              '\\001 \\01 \\1 \\12 \\223 \\19 \\2234 \\999',
              TokenizeOptions(
                escapedString: true,
              )),
          [
            [TokenType.TEXT, '\u{1} \u{1} \u{1} \n \u{93} \u{1}9 \u{93}4 999'],
            [TokenType.EOF]
          ]);
    });

    test('should unescape hex sequences', () {
      expect(
          tokenizeAndHumanizeParts(
              '\\x12 \\x4F \\xDC', TokenizeOptions(escapedString: true)),
          [
            [TokenType.TEXT, '\u{12} O \u{DC}'],
            [TokenType.EOF],
          ]);
    });

    test('should report an error on an invalid hex sequence', () {
      expect(
          tokenizeAndHumanizeErrors(
              '\\xGG', TokenizeOptions(escapedString: true)),
          [
            ['Invalid hexadecimal escape sequence', '0:2'],
          ]);

      expect(
          tokenizeAndHumanizeErrors(
              'abc \\x xyz', TokenizeOptions(escapedString: true)),
          [
            ['Invalid hexadecimal escape sequence', '0:6'],
          ]);

      expect(
          tokenizeAndHumanizeErrors(
              'abc\\x', TokenizeOptions(escapedString: true)),
          [
            ['Unexpected character "EOF"', '0:5'],
          ]);
    });

    test('should unescape fixed length Unicode sequences', () {
      expect(
          tokenizeAndHumanizeParts(
              '\\u0123 \\uABCD', TokenizeOptions(escapedString: true)),
          [
            [TokenType.TEXT, '\u{123} \u{ABCD}'],
            [TokenType.EOF],
          ]);
    });

    test('should error on an invalid fixed length Unicode sequence', () {
      expect(
          tokenizeAndHumanizeErrors(
              '\\uGGGG', TokenizeOptions(escapedString: true)),
          [
            ['Invalid hexadecimal escape sequence', '0:2'],
          ]);
    });

    test('should unescape variable length Unicode sequences', () {
      expect(
          tokenizeAndHumanizeParts('\\u{01} \\u{ABC} \\u{1234} \\u{123AB}',
              TokenizeOptions(escapedString: true)),
          [
            [TokenType.TEXT, '\u{1} \u{ABC} \u{1234} \u{123AB}'],
            [TokenType.EOF]
          ]);
    });

    test('should error on an invalid variable length Unicode sequence', () {
      expect(
          tokenizeAndHumanizeErrors(
              '\\u{GG}', TokenizeOptions(escapedString: true)),
          [
            ['Invalid hexadecimal escape sequence', '0:3'],
          ]);
    });

    test('should unescape line continuations', () {
      expect(
          tokenizeAndHumanizeParts(
              'abc\\\ndef', TokenizeOptions(escapedString: true)),
          [
            [TokenType.TEXT, 'abcdef'],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeParts(
              '\\\nx\\\ny\\\n', TokenizeOptions(escapedString: true)),
          [
            [TokenType.TEXT, 'xy'],
            [TokenType.EOF],
          ]);
    });

    test('should remove backslash from "non-escape" sequences', () {
      expect(
          tokenizeAndHumanizeParts(
              'a g ~', TokenizeOptions(escapedString: true)),
          [
            [TokenType.TEXT, 'a g ~'],
            [TokenType.EOF],
          ]);
    });

    test('should unescape sequences in plain text', () {
      expect(
          tokenizeAndHumanizeParts('abc\ndef\\nghi\\tjkl\\`\\\'\\"mno',
              TokenizeOptions(escapedString: true)),
          [
            [TokenType.TEXT, 'abc\ndef\nghi\tjkl`\'"mno'],
            [TokenType.EOF]
          ]);
    });

    test('should unescape sequences in raw text', () {
      expect(
          tokenizeAndHumanizeParts(
              '<script>abc\ndef\\nghi\\tjkl\\`\\\'\\"mno</script>',
              TokenizeOptions(
                escapedString: true,
              )),
          [
            [TokenType.TAG_OPEN_START, '', 'script'],
            [TokenType.TAG_OPEN_END],
            [TokenType.RAW_TEXT, 'abc\ndef\nghi\tjkl`\'"mno'],
            [TokenType.TAG_CLOSE, '', 'script'],
            [TokenType.EOF],
          ]);
    });

    test('should unescape sequences in escapable raw text', () {
      expect(
          tokenizeAndHumanizeParts(
              '<title>abc\ndef\\nghi\\tjkl\\`\\\'\\"mno</title>',
              TokenizeOptions(
                escapedString: true,
              )),
          [
            [TokenType.TAG_OPEN_START, '', 'title'],
            [TokenType.TAG_OPEN_END],
            [TokenType.ESCAPABLE_RAW_TEXT, 'abc\ndef\nghi\tjkl`\'"mno'],
            [TokenType.TAG_CLOSE, '', 'title'],
            [TokenType.EOF],
          ]);
    });

    test('should parse over escape sequences in tag definitions', () {
      expect(
          tokenizeAndHumanizeParts('<t a=\\"b\\" \\n c=\\\'d\\\'>',
              TokenizeOptions(escapedString: true)),
          [
            [TokenType.TAG_OPEN_START, '', 't'],
            [TokenType.ATTR_NAME, '', 'a'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_VALUE_TEXT, 'b'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_NAME, '', 'c'],
            [TokenType.ATTR_QUOTE, '\''],
            [TokenType.ATTR_VALUE_TEXT, 'd'],
            [TokenType.ATTR_QUOTE, '\''],
            [TokenType.TAG_OPEN_END],
            [TokenType.EOF],
          ]);
    });

    test('should parse over escaped new line in tag definitions', () {
      final text = '<t\\n></t>';
      expect(
          tokenizeAndHumanizeParts(text, TokenizeOptions(escapedString: true)),
          [
            [TokenType.TAG_OPEN_START, '', 't'],
            [TokenType.TAG_OPEN_END],
            [TokenType.TAG_CLOSE, '', 't'],
            [TokenType.EOF],
          ]);
    });

    test('should parse over escaped characters in tag definitions', () {
      final text = '<t\u{13}></t>';
      expect(
          tokenizeAndHumanizeParts(text, TokenizeOptions(escapedString: true)),
          [
            [TokenType.TAG_OPEN_START, '', 't'],
            [TokenType.TAG_OPEN_END],
            [TokenType.TAG_CLOSE, '', 't'],
            [TokenType.EOF],
          ]);
    });

    test('should unescape characters in tag names', () {
      final text = '<t\\x64></t\\x64>';
      expect(
          tokenizeAndHumanizeParts(text, TokenizeOptions(escapedString: true)),
          [
            [TokenType.TAG_OPEN_START, '', 'td'],
            [TokenType.TAG_OPEN_END],
            [TokenType.TAG_CLOSE, '', 'td'],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeSourceSpans(
              text, TokenizeOptions(escapedString: true)),
          [
            [TokenType.TAG_OPEN_START, '<t\\x64'],
            [TokenType.TAG_OPEN_END, '>'],
            [TokenType.TAG_CLOSE, '</t\\x64>'],
            [TokenType.EOF, ''],
          ]);
    });

    test('should unescape characters in attributes', () {
      final text = '<t \\x64="\\x65"></t>';
      expect(
          tokenizeAndHumanizeParts(text, TokenizeOptions(escapedString: true)),
          [
            [TokenType.TAG_OPEN_START, '', 't'],
            [TokenType.ATTR_NAME, '', 'd'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.ATTR_VALUE_TEXT, 'e'],
            [TokenType.ATTR_QUOTE, '"'],
            [TokenType.TAG_OPEN_END],
            [TokenType.TAG_CLOSE, '', 't'],
            [TokenType.EOF],
          ]);
    });

    test('should parse over escaped new line in attribute values', () {
      final text = '<t a=b\\n></t>';
      expect(
          tokenizeAndHumanizeParts(text, TokenizeOptions(escapedString: true)),
          [
            [TokenType.TAG_OPEN_START, '', 't'],
            [TokenType.ATTR_NAME, '', 'a'],
            [TokenType.ATTR_VALUE_TEXT, 'b'],
            [TokenType.TAG_OPEN_END],
            [TokenType.TAG_CLOSE, '', 't'],
            [TokenType.EOF],
          ]);
    });

    test('should tokenize the correct span when there are escape sequences',
        () {
      final text =
          'selector: "app-root",\ntemplate: "line 1\\n\\"line 2\\"\\nline 3",\ninputs: []';
      final range = LexerRange(
        startPos: 33,
        startLine: 1,
        startCol: 10,
        endPos: 59,
      );
      expect(
          tokenizeAndHumanizeParts(
              text, TokenizeOptions(range: range, escapedString: true)),
          [
            [TokenType.TEXT, 'line 1\n"line 2"\nline 3'],
            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeSourceSpans(
              text, TokenizeOptions(range: range, escapedString: true)),
          [
            [TokenType.TEXT, 'line 1\\n\\"line 2\\"\\nline 3'],
            [TokenType.EOF, ''],
          ]);
    });

    test('should account for escape sequences when computing source spans ',
        () {
      final text = '<t>line 1</t>\n' + // <- unescaped line break
          '<t>line 2</t>\\n' + // <- escaped line break
          '<t>line 3\\\n' + // <- line continuation
          '</t>';
      expect(
          tokenizeAndHumanizeParts(text, TokenizeOptions(escapedString: true)),
          [
            [TokenType.TAG_OPEN_START, '', 't'],
            [TokenType.TAG_OPEN_END],
            [TokenType.TEXT, 'line 1'],
            [TokenType.TAG_CLOSE, '', 't'],
            [TokenType.TEXT, '\n'],

            [TokenType.TAG_OPEN_START, '', 't'],
            [TokenType.TAG_OPEN_END],
            [TokenType.TEXT, 'line 2'],
            [TokenType.TAG_CLOSE, '', 't'],
            [TokenType.TEXT, '\n'],

            [TokenType.TAG_OPEN_START, '', 't'],
            [TokenType.TAG_OPEN_END],
            [
              TokenType.TEXT,
              'line 3'
            ], // <- line continuation does not appear in token
            [TokenType.TAG_CLOSE, '', 't'],

            [TokenType.EOF],
          ]);
      expect(
          tokenizeAndHumanizeLineColumn(
              text, TokenizeOptions(escapedString: true)),
          [
            [TokenType.TAG_OPEN_START, '0:0'],
            [TokenType.TAG_OPEN_END, '0:2'],
            [TokenType.TEXT, '0:3'],
            [TokenType.TAG_CLOSE, '0:9'],
            [TokenType.TEXT, '0:13'], // <- real newline increments the row

            [TokenType.TAG_OPEN_START, '1:0'],
            [TokenType.TAG_OPEN_END, '1:2'],
            [TokenType.TEXT, '1:3'],
            [TokenType.TAG_CLOSE, '1:9'],
            [
              TokenType.TEXT,
              '1:13'
            ], // <- escaped newline does not increment the row

            [TokenType.TAG_OPEN_START, '1:15'],
            [TokenType.TAG_OPEN_END, '1:17'],
            [
              TokenType.TEXT,
              '1:18'
            ], // <- the line continuation increments the row
            [TokenType.TAG_CLOSE, '2:0'],

            [TokenType.EOF, '2:4'],
          ]);
      expect(
          tokenizeAndHumanizeSourceSpans(
              text, TokenizeOptions(escapedString: true)),
          [
            [TokenType.TAG_OPEN_START, '<t'],
            [TokenType.TAG_OPEN_END, '>'],
            [TokenType.TEXT, 'line 1'],
            [TokenType.TAG_CLOSE, '</t>'],
            [TokenType.TEXT, '\n'],
            [TokenType.TAG_OPEN_START, '<t'],
            [TokenType.TAG_OPEN_END, '>'],
            [TokenType.TEXT, 'line 2'],
            [TokenType.TAG_CLOSE, '</t>'],
            [TokenType.TEXT, '\\n'],
            [TokenType.TAG_OPEN_START, '<t'],
            [TokenType.TAG_OPEN_END, '>'],
            [TokenType.TEXT, 'line 3\\\n'],
            [TokenType.TAG_CLOSE, '</t>'],
            [TokenType.EOF, ''],
          ]);
    });
  });

  group('blocks', () {
    test('should parse a block without parameters', () {
      final expected = [
        [TokenType.BLOCK_OPEN_START, 'if'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.TEXT, 'hello'],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ];

      expect(tokenizeAndHumanizeParts('@if {hello}'), expected);
      expect(tokenizeAndHumanizeParts('@if () {hello}'), expected);
      expect(tokenizeAndHumanizeParts('@if(){hello}'), expected);
    });

    test('should parse @default never;', () {
      expect(tokenizeAndHumanizeParts('@default never;'), [
        [TokenType.BLOCK_OPEN_START, 'default never'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);

      expect(tokenizeAndHumanizeParts('@default                  never;'), [
        [TokenType.BLOCK_OPEN_START, 'default never'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test('should parse @default never(expr);', () {
      expect(tokenizeAndHumanizeParts('@default never(expr);'), [
        [TokenType.BLOCK_OPEN_START, 'default never'],
        [TokenType.BLOCK_PARAMETER, 'expr'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test('should parse @default never ;', () {
      expect(tokenizeAndHumanizeParts('@default never ;'), [
        [TokenType.BLOCK_OPEN_START, 'default never'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test('should parse a block with parameters', () {
      expect(
          tokenizeAndHumanizeParts(
              '@for (item of items; track item.id) {hello}'),
          [
            [TokenType.BLOCK_OPEN_START, 'for'],
            [TokenType.BLOCK_PARAMETER, 'item of items'],
            [TokenType.BLOCK_PARAMETER, 'track item.id'],
            [TokenType.BLOCK_OPEN_END],
            [TokenType.TEXT, 'hello'],
            [TokenType.BLOCK_CLOSE],
            [TokenType.EOF],
          ]);
    });

    test('should parse a block with a trailing semicolon after the parameters',
        () {
      expect(tokenizeAndHumanizeParts('@for (item of items;) {hello}'), [
        [TokenType.BLOCK_OPEN_START, 'for'],
        [TokenType.BLOCK_PARAMETER, 'item of items'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.TEXT, 'hello'],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test('should parse a block with a space in its name', () {
      expect(tokenizeAndHumanizeParts('@else if {hello}'), [
        [TokenType.BLOCK_OPEN_START, 'else if'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.TEXT, 'hello'],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);

      expect(tokenizeAndHumanizeParts('@else if (foo !== 2) {hello}'), [
        [TokenType.BLOCK_OPEN_START, 'else if'],
        [TokenType.BLOCK_PARAMETER, 'foo !== 2'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.TEXT, 'hello'],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test('should normalize @else if block name with spaces', () {
      expect(tokenizeAndHumanizeParts('@else            if {hello}'), [
        [TokenType.BLOCK_OPEN_START, 'else if'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.TEXT, 'hello'],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test(
        'should parse a block with an arbitrary amount of spaces around the parentheses',
        () {
      final expected = [
        [TokenType.BLOCK_OPEN_START, 'for'],
        [TokenType.BLOCK_PARAMETER, 'a'],
        [TokenType.BLOCK_PARAMETER, 'b'],
        [TokenType.BLOCK_PARAMETER, 'c'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.TEXT, 'hello'],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ];

      expect(tokenizeAndHumanizeParts('@for(a; b; c){hello}'), expected);
      expect(tokenizeAndHumanizeParts('@for      (a; b; c)      {hello}'),
          expected);
      expect(tokenizeAndHumanizeParts('@for(a; b; c)      {hello}'), expected);
      expect(tokenizeAndHumanizeParts('@for      (a; b; c){hello}'), expected);
    });

    test('should parse a block with multiple trailing semicolons', () {
      expect(tokenizeAndHumanizeParts('@for (item of items;;;;;) {hello}'), [
        [TokenType.BLOCK_OPEN_START, 'for'],
        [TokenType.BLOCK_PARAMETER, 'item of items'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.TEXT, 'hello'],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test('should parse a block with trailing whitespace', () {
      expect(
          tokenizeAndHumanizeParts('@defer                        {hello}'), [
        [TokenType.BLOCK_OPEN_START, 'defer'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.TEXT, 'hello'],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test('should parse a block with no trailing semicolon', () {
      expect(tokenizeAndHumanizeParts('@for (item of items){hello}'), [
        [TokenType.BLOCK_OPEN_START, 'for'],
        [TokenType.BLOCK_PARAMETER, 'item of items'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.TEXT, 'hello'],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test(
        'should handle semicolons, braces and parentheses used in a block parameter',
        () {
      final input =
          '@for (a === ";"; b === \')\'; c === "("; d === \'}\'; e === "{") {hello}';
      expect(tokenizeAndHumanizeParts(input), [
        [TokenType.BLOCK_OPEN_START, 'for'],
        [TokenType.BLOCK_PARAMETER, 'a === ";"'],
        [TokenType.BLOCK_PARAMETER, 'b === \')\''],
        [TokenType.BLOCK_PARAMETER, 'c === "("'],
        [TokenType.BLOCK_PARAMETER, 'd === \'}\''],
        [TokenType.BLOCK_PARAMETER, 'e === "{"'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.TEXT, 'hello'],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test('should handle object literals and function calls in block parameters',
        () {
      expect(
          tokenizeAndHumanizeParts(
            '@defer (on a({a: 1, b: 2}, false, {c: 3}); when b({d: 4})) {hello}',
          ),
          [
            [TokenType.BLOCK_OPEN_START, 'defer'],
            [TokenType.BLOCK_PARAMETER, 'on a({a: 1, b: 2}, false, {c: 3})'],
            [TokenType.BLOCK_PARAMETER, 'when b({d: 4})'],
            [TokenType.BLOCK_OPEN_END],
            [TokenType.TEXT, 'hello'],
            [TokenType.BLOCK_CLOSE],
            [TokenType.EOF],
          ]);
    });

    test('should parse block with unclosed parameters', () {
      expect(tokenizeAndHumanizeParts('@if (a === b {hello}'), [
        [TokenType.INCOMPLETE_BLOCK_OPEN, 'if'],
        [TokenType.BLOCK_PARAMETER, 'a === b {hello}'],
        [TokenType.EOF],
      ]);
    });

    test('should parse block with stray parentheses in the parameter position',
        () {
      expect(tokenizeAndHumanizeParts('@if a === b) {hello}'), [
        [TokenType.INCOMPLETE_BLOCK_OPEN, 'if a'],
        [TokenType.TEXT, '=== b) {hello'],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test('should report invalid quotes in a parameter', () {
      expect(tokenizeAndHumanizeErrors('@if (a === ") {hello}'), [
        ['Unexpected character "EOF"', '0:21'],
      ]);

      expect(tokenizeAndHumanizeErrors('@if (a === "hi\') {hello}'), [
        ['Unexpected character "EOF"', '0:24'],
      ]);
    });

    test('should report unclosed object literal inside a parameter', () {
      expect(tokenizeAndHumanizeParts('@if ({invalid: true) hello}'), [
        [TokenType.INCOMPLETE_BLOCK_OPEN, 'if'],
        [TokenType.BLOCK_PARAMETER, '{invalid: true'],
        [TokenType.TEXT, 'hello'],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test(
        'should handle a semicolon used in a nested string inside a block parameter',
        () {
      expect(tokenizeAndHumanizeParts('@if (condition === "\';\'") {hello}'), [
        [TokenType.BLOCK_OPEN_START, 'if'],
        [TokenType.BLOCK_PARAMETER, 'condition === "\';\'"'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.TEXT, 'hello'],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test(
        'should handle a semicolon next to an escaped quote used in a block parameter',
        () {
      expect(tokenizeAndHumanizeParts('@if (condition === "\\";") {hello}'), [
        [TokenType.BLOCK_OPEN_START, 'if'],
        [TokenType.BLOCK_PARAMETER, 'condition === "\\";"'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.TEXT, 'hello'],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test('should parse mixed text and html content in a block', () {
      expect(tokenizeAndHumanizeParts('@if (a === 1) {foo <b>bar</b> baz}'), [
        [TokenType.BLOCK_OPEN_START, 'if'],
        [TokenType.BLOCK_PARAMETER, 'a === 1'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.TEXT, 'foo '],
        [TokenType.TAG_OPEN_START, '', 'b'],
        [TokenType.TAG_OPEN_END],
        [TokenType.TEXT, 'bar'],
        [TokenType.TAG_CLOSE, '', 'b'],
        [TokenType.TEXT, ' baz'],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test(
        'should parse HTML tags with attributes containing curly braces inside blocks',
        () {
      expect(
          tokenizeAndHumanizeParts('@if (a === 1) {<div a="}" b="{"></div>}'), [
        [TokenType.BLOCK_OPEN_START, 'if'],
        [TokenType.BLOCK_PARAMETER, 'a === 1'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.TAG_OPEN_START, '', 'div'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.ATTR_VALUE_TEXT, '}'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.ATTR_NAME, '', 'b'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.ATTR_VALUE_TEXT, '{'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.TAG_OPEN_END],
        [TokenType.TAG_CLOSE, '', 'div'],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test('should parse HTML tags with attribute containing block syntax', () {
      expect(tokenizeAndHumanizeParts('<div a="@if (foo) {}"></div>'), [
        [TokenType.TAG_OPEN_START, '', 'div'],
        [TokenType.ATTR_NAME, '', 'a'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.ATTR_VALUE_TEXT, '@if (foo) {}'],
        [TokenType.ATTR_QUOTE, '"'],
        [TokenType.TAG_OPEN_END],
        [TokenType.TAG_CLOSE, '', 'div'],
        [TokenType.EOF],
      ]);
    });

    test('should parse nested blocks', () {
      expect(
          tokenizeAndHumanizeParts(
            '@if (a) {' +
                'hello a' +
                '@if {' +
                'hello unnamed' +
                '@if (b) {' +
                'hello b' +
                '@if (c) {' +
                'hello c' +
                '}' +
                '}' +
                '}' +
                '}',
          ),
          [
            [TokenType.BLOCK_OPEN_START, 'if'],
            [TokenType.BLOCK_PARAMETER, 'a'],
            [TokenType.BLOCK_OPEN_END],
            [TokenType.TEXT, 'hello a'],
            [TokenType.BLOCK_OPEN_START, 'if'],
            [TokenType.BLOCK_OPEN_END],
            [TokenType.TEXT, 'hello unnamed'],
            [TokenType.BLOCK_OPEN_START, 'if'],
            [TokenType.BLOCK_PARAMETER, 'b'],
            [TokenType.BLOCK_OPEN_END],
            [TokenType.TEXT, 'hello b'],
            [TokenType.BLOCK_OPEN_START, 'if'],
            [TokenType.BLOCK_PARAMETER, 'c'],
            [TokenType.BLOCK_OPEN_END],
            [TokenType.TEXT, 'hello c'],
            [TokenType.BLOCK_CLOSE],
            [TokenType.BLOCK_CLOSE],
            [TokenType.BLOCK_CLOSE],
            [TokenType.BLOCK_CLOSE],
            [TokenType.EOF],
          ]);
    });

    test('should parse a block containing an expansion', () {
      final result = tokenizeAndHumanizeParts(
        '@defer {{one.two, three, =4 {four} =5 {five} foo {bar} }}',
        TokenizeOptions(tokenizeExpansionForms: true),
      );

      expect(result, [
        [TokenType.BLOCK_OPEN_START, 'defer'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.EXPANSION_FORM_START],
        [TokenType.RAW_TEXT, 'one.two'],
        [TokenType.RAW_TEXT, 'three'],
        [TokenType.EXPANSION_CASE_VALUE, '=4'],
        [TokenType.EXPANSION_CASE_EXP_START],
        [TokenType.TEXT, 'four'],
        [TokenType.EXPANSION_CASE_EXP_END],
        [TokenType.EXPANSION_CASE_VALUE, '=5'],
        [TokenType.EXPANSION_CASE_EXP_START],
        [TokenType.TEXT, 'five'],
        [TokenType.EXPANSION_CASE_EXP_END],
        [TokenType.EXPANSION_CASE_VALUE, 'foo'],
        [TokenType.EXPANSION_CASE_EXP_START],
        [TokenType.TEXT, 'bar'],
        [TokenType.EXPANSION_CASE_EXP_END],
        [TokenType.EXPANSION_FORM_END],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test('should parse a block containing an interpolation', () {
      expect(tokenizeAndHumanizeParts('@defer {{{message}}}'), [
        [TokenType.BLOCK_OPEN_START, 'defer'],
        [TokenType.BLOCK_OPEN_END],
        [TokenType.TEXT, ''],
        [TokenType.INTERPOLATION, '{{', 'message', '}}'],
        [TokenType.TEXT, ''],
        [TokenType.BLOCK_CLOSE],
        [TokenType.EOF],
      ]);
    });

    test(
        'should parse an incomplete block start without parameters with surrounding text',
        () {
      expect(tokenizeAndHumanizeParts('My email frodo@for.com'), [
        [TokenType.TEXT, 'My email frodo'],
        [TokenType.INCOMPLETE_BLOCK_OPEN, 'for'],
        [TokenType.TEXT, '.com'],
        [TokenType.EOF],
      ]);
    });

    test('should parse an incomplete block start at the end of the input', () {
      expect(tokenizeAndHumanizeParts('My favorite console is @switch'), [
        [TokenType.TEXT, 'My favorite console is '],
        [TokenType.INCOMPLETE_BLOCK_OPEN, 'switch'],
        [TokenType.EOF],
      ]);
    });

    test(
        'should parse an incomplete block start with parentheses but without params',
        () {
      expect(tokenizeAndHumanizeParts('Use the @for() block'), [
        [TokenType.TEXT, 'Use the '],
        [TokenType.INCOMPLETE_BLOCK_OPEN, 'for'],
        [TokenType.TEXT, 'block'],
        [TokenType.EOF],
      ]);
    });

    test('should parse an incomplete block start with parentheses and params',
        () {
      expect(
          tokenizeAndHumanizeParts(
              'This is the @if({alias: "foo"}) expression'),
          [
            [TokenType.TEXT, 'This is the '],
            [TokenType.INCOMPLETE_BLOCK_OPEN, 'if'],
            [TokenType.BLOCK_PARAMETER, '{alias: "foo"}'],
            [TokenType.TEXT, 'expression'],
            [TokenType.EOF],
          ]);
    });

    test('should parse @ as text', () {
      expect(tokenizeAndHumanizeParts('@'), [
        [TokenType.TEXT, '@'],
        [TokenType.EOF]
      ]);
    });

    test('should parse space followed by @ as text', () {
      expect(tokenizeAndHumanizeParts(' @'), [
        [TokenType.TEXT, ' @'],
        [TokenType.EOF]
      ]);
    });

    test('should parse @ followed by space as text', () {
      expect(tokenizeAndHumanizeParts('@ '), [
        [TokenType.TEXT, '@ '],
        [TokenType.EOF]
      ]);
    });

    test('should parse @ followed by newline and text as text', () {
      expect(tokenizeAndHumanizeParts('@\nfoo'), [
        [TokenType.TEXT, '@\nfoo'],
        [TokenType.EOF],
      ]);
    });

    test('should parse @ in the middle of text as text', () {
      expect(tokenizeAndHumanizeParts('foo bar @ baz clink'), [
        [TokenType.TEXT, 'foo bar @ baz clink'],
        [TokenType.EOF],
      ]);
    });

    test('should parse incomplete block with space, then name as text', () {
      expect(tokenizeAndHumanizeParts('@ if'), [
        [TokenType.TEXT, '@ if'],
        [TokenType.EOF]
      ]);
    });
  });
}

TokenizeResult tokenizeWithoutErrors(String input, [TokenizeOptions? options]) {
  final tokenizeResult = tokenize(input, 'someUrl', getHtmlTagDefinition,
      options ?? const TokenizeOptions());

  if (tokenizeResult.errors.isNotEmpty) {
    final errorString = tokenizeResult.errors.join('\n');
    throw StateError('Unexpected parse errors:\n$errorString');
  }

  return tokenizeResult;
}

List<List<Object?>> humanizeParts(List<Token> tokens) {
  return tokens.map((token) => <Object?>[token.type, ...token.parts]).toList();
}

List<List<Object?>> tokenizeAndHumanizeParts(String input,
    [TokenizeOptions? options]) {
  return humanizeParts(tokenizeWithoutErrors(input, options).tokens);
}

List<List<Object?>> tokenizeAndHumanizeSourceSpans(String input,
    [TokenizeOptions? options]) {
  return tokenizeWithoutErrors(input, options)
      .tokens
      .map((token) => <Object?>[token.type, token.sourceSpan.toString()])
      .toList();
}

String humanizeLineColumn(ParseLocation location) {
  return '${location.line}:${location.col}';
}

List<List<Object?>> tokenizeAndHumanizeLineColumn(String input,
    [TokenizeOptions? options]) {
  return tokenizeWithoutErrors(input, options)
      .tokens
      .map((token) =>
          <Object?>[token.type, humanizeLineColumn(token.sourceSpan.start)])
      .toList();
}

List<List<Object?>> tokenizeAndHumanizeFullStart(String input,
    [TokenizeOptions? options]) {
  return tokenizeWithoutErrors(input, options)
      .tokens
      .map((token) => <Object?>[
            token.type,
            humanizeLineColumn(token.sourceSpan.start),
            humanizeLineColumn(token.sourceSpan.fullStart),
          ])
      .toList();
}

List<List<Object?>> tokenizeAndHumanizeErrors(String input,
    [TokenizeOptions? options]) {
  return tokenize(input, 'someUrl', getHtmlTagDefinition,
          options ?? const TokenizeOptions())
      .errors
      .map((e) => <Object?>[e.msg, humanizeLineColumn(e.span.start)])
      .toList();
}
