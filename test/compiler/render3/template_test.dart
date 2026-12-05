// Ported from angular/packages/compiler/test/render3/view/parse_template_options_spec.ts and
// angular/packages/compiler/test/render3/style_parser_spec.ts, plus `parseTemplate` option
// coverage specific to ngx_next.

import 'package:ngx_next/src/compiler/ml_parser/lexer.dart' show LexerRange;
import 'package:ngx_next/src/compiler/parse_util.dart';
import 'package:ngx_next/src/compiler/render3/r3_ast.dart' as t;
import 'package:ngx_next/src/compiler/render3/style_parser.dart';
import 'package:ngx_next/src/compiler/render3/template.dart';
import 'package:test/test.dart';

import 'util.dart';

void main() {
  group('collectCommentNodes', () {
    test('should include an array of HTML comment nodes on the returned R3 AST', () {
      const html = '''
      <!-- eslint-disable-next-line -->
      <div *ngFor="let item of items">
        {{item.name}}
      </div>

      <div>
        <p>
          <!-- some nested comment -->
          <span>Text</span>
        </p>
        <div
        // some comment in the middle of an element
        /*some other comment*/
        /* some other comment with trailing space */
        ></div>
      </div>
    ''';

      expect(parseTemplate(html, '').commentNodes, isNull);
      expect(
          parseTemplate(html, '', const ParseTemplateOptions(collectCommentNodes: false))
              .commentNodes,
          isNull);

      final enabled =
          parseTemplate(html, '', const ParseTemplateOptions(collectCommentNodes: true));
      final comments = enabled.commentNodes!;
      expect(comments.length, 5);
      expect(comments, everyElement(isA<t.Comment>()));
      expect(comments.map((c) => c.sourceSpan), everyElement(isA<ParseSourceSpan>()));
      expect(comments.map((c) => c.value).toList(), [
        'eslint-disable-next-line',
        'some nested comment',
        ' some comment in the middle of an element',
        'some other comment',
        ' some other comment with trailing space ',
      ]);
      expect(comments.map((c) => c.sourceSpan.toString()).toList(), [
        '<!-- eslint-disable-next-line -->',
        '<!-- some nested comment -->',
        '// some comment in the middle of an element',
        '/*some other comment*/',
        '/* some other comment with trailing space */',
      ]);
    });
  });

  group('parseTemplate', () {
    test('should return null errors for a valid template', () {
      final parsed = parseTemplate('<div>{{a}}</div>', 'tpl.html');
      expect(parsed.errors, isNull);
      expect(parsed.nodes.length, 1);
    });

    test('should return HTML errors without converting to R3 by default', () {
      final parsed = parseTemplate('<div></span>', 'tpl.html');
      expect(parsed.errors, isNotEmpty);
      expect(parsed.nodes, isEmpty);
    });

    test('should attempt the R3 conversion when alwaysAttemptHtmlToR3AstConversion is set', () {
      final parsed = parseTemplate('<div></span>', 'tpl.html',
          const ParseTemplateOptions(alwaysAttemptHtmlToR3AstConversion: true));
      expect(parsed.errors, isNotEmpty);
      expect(parsed.nodes, isNotEmpty);
    });

    test('should report binding errors', () {
      final parsed = parseTemplate('<div [x]="a b"></div>', 'tpl.html');
      expect(parsed.errors!.single.msg, contains('Unexpected token'));
    });

    test('should collect ng-content selectors, styles and style urls', () {
      final parsed = parseTemplate(
          '<style>a{}</style><link rel="stylesheet" href="b.css">'
          '<ng-content select="x"></ng-content><ng-content></ng-content>',
          'tpl.html');
      expect(parsed.styles, ['a{}']);
      expect(parsed.styleUrls, ['b.css']);
      expect(parsed.ngContentSelectors, ['x', '*']);
    });

    test('should remove whitespace by default', () {
      final parsed = parseTemplate('<div>  </div>\n  <span></span>', '');
      expect(humanize(parsed.nodes), [
        ['Element', 'div'],
        ['Element', 'span'],
      ]);
    });

    test('should preserve whitespace when requested', () {
      final parsed = parseTemplate(
          '<div>  </div>\n<span></span>', '', const ParseTemplateOptions(preserveWhitespaces: true));
      expect(parsed.preserveWhitespaces, isTrue);
      expect(humanize(parsed.nodes), [
        ['Element', 'div'],
        ['Text', '  '],
        ['Text', '\n'],
        ['Element', 'span'],
      ]);
    });

    test('should treat blocks as text when block syntax is disabled', () {
      // Note: `{`/`}` would start an ICU expansion form, so the block is left without a body.
      final parsed = parseTemplate('@if (a) <b></b>', '',
          const ParseTemplateOptions(enableBlockSyntax: false, enableLetSyntax: false));
      expect(parsed.errors, isNull);
      expect(humanize(parsed.nodes), [
        ['Text', '@if (a) '],
        ['Element', 'b'],
      ]);
    });

    test('should treat @let as text when block and let syntax are disabled', () {
      // Disabling only `@let` while blocks stay enabled makes the HTML lexer loop forever (same
      // behavior as upstream `_isTextEnd`), so both are disabled here like Angular does.
      final parsed = parseTemplate('@let a = 1;', '',
          const ParseTemplateOptions(enableBlockSyntax: false, enableLetSyntax: false));
      expect(humanize(parsed.nodes), [
        ['Text', '@let a = 1;']
      ]);
    });

    test('should parse a sub-range of the input', () {
      const source = 'xxx<b>{{v}}</b>yyy';
      final parsed = parseTemplate(
          source,
          '',
          const ParseTemplateOptions(
              range: LexerRange(startPos: 3, startLine: 0, startCol: 3, endPos: 15)));
      expect(humanize(parsed.nodes), [
        ['Element', 'b'],
        ['BoundText', '{{ v }}'],
      ]);
      expect(parsed.nodes[0].sourceSpan.start.offset, 3);
    });

    test('should use the templateUrl in source spans', () {
      final parsed = parseTemplate('<div></div>', 'my/tpl.html');
      expect(parsed.nodes[0].sourceSpan.start.file.url, 'my/tpl.html');
    });

    test('should skip leading trivia when computing spans', () {
      final parsed = parseTemplate('<div>\n  {{a}}</div>', '',
          const ParseTemplateOptions(preserveWhitespaces: true));
      final text = (parsed.nodes[0] as t.Element).children[0] as t.BoundText;
      expect(text.sourceSpan.toString(), '{{a}}');
      expect(text.sourceSpan.fullStart.offset, 5);
      expect(text.sourceSpan.start.offset, 8);
    });
  });

  group('style parsing', () {
    test('should parse empty or blank strings', () {
      expect(parseStyle(''), isEmpty);
      expect(parseStyle('    '), isEmpty);
    });

    test('should parse a string into a key/value map', () {
      expect(parseStyle('width:100px;height:200px;opacity:0'),
          ['width', '100px', 'height', '200px', 'opacity', '0']);
    });

    test('should allow empty values', () {
      expect(parseStyle('width:;height:   ;'), ['width', '', 'height', '']);
    });

    test('should trim values and properties', () {
      expect(parseStyle('width :333px ; height:666px    ; opacity: 0.5;'),
          ['width', '333px', 'height', '666px', 'opacity', '0.5']);
    });

    test('should not mess up with quoted strings that contain [:;] values', () {
      expect(parseStyle('content: "foo; man: guy"; width: 100px'),
          ['content', '"foo; man: guy"', 'width', '100px']);
    });

    test('should not mess up with quoted strings that contain inner quote values', () {
      const quoteStr = '"one \'two\' three "four" five"';
      expect(parseStyle('content: $quoteStr; width: 123px'),
          ['content', quoteStr, 'width', '123px']);
    });

    test('should respect parenthesis that are placed within a style', () {
      expect(parseStyle('background-image: url("foo.jpg")'),
          ['background-image', 'url("foo.jpg")']);
    });

    test('should respect multi-level parenthesis that contain special [:;] characters', () {
      expect(parseStyle('color: rgba(calc(50 * 4), var(--cool), :5;); height: 100px;'),
          ['color', 'rgba(calc(50 * 4), var(--cool), :5;)', 'height', '100px']);
    });

    test('should hyphenate style properties from camel case', () {
      expect(parseStyle('borderWidth: 200px'), ['border-width', '200px']);
    });

    group('should not remove quotes', () {
      test('from string data types', () {
        expect(parseStyle('content: "foo"'), ['content', '"foo"']);
      });

      test('that changes the value context from invalid to valid', () {
        expect(parseStyle('width: "1px"'), ['width', '"1px"']);
      });
    });

    group('camelCasing => hyphenation', () {
      test('should convert a camel-cased value to a hyphenated value', () {
        expect(hyphenate('fooBar'), 'foo-bar');
        expect(hyphenate('fooBarMan'), 'foo-bar-man');
        expect(hyphenate('-fooBar-man'), '-foo-bar-man');
      });

      test('should make everything lowercase', () {
        expect(hyphenate('-WebkitAnimation'), '-webkit-animation');
      });
    });
  });
}
