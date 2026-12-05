// Ported from angular/packages/compiler/test/i18n/i18n_ast_spec.ts

import 'package:ngx_next/src/compiler/i18n/i18n_parser.dart';
import 'package:ngx_next/src/compiler/ml_parser/ast.dart';
import 'package:ngx_next/src/compiler/ml_parser/html_parser.dart';
import 'package:ngx_next/src/compiler/ml_parser/lexer.dart';
import 'package:test/test.dart';

void main() {
  group('Message', () {
    final messageFactory = createI18nMessageFactory(
      /* retainEmptyTokens */ false,
      /* preserveExpressionWhitespace */ true,
    );
    group('messageText()', () {
      test('should serialize simple text', () {
        final message = messageFactory(parseHtml('abc\ndef'), '', '', '');
        expect(message.messageString, 'abc\ndef');
      });

      test('should serialize text with interpolations', () {
        final message = messageFactory(parseHtml('abc {{ 123 }}{{ 456 }} def'), '', '', '');
        expect(message.messageString, r'abc {$INTERPOLATION}{$INTERPOLATION_1} def');
      });

      test('should serialize HTML elements', () {
        final message =
            messageFactory(parseHtml('abc <span>foo</span><span>bar</span> def'), '', '', '');
        expect(
          message.messageString,
          r'abc {$START_TAG_SPAN}foo{$CLOSE_TAG_SPAN}{$START_TAG_SPAN}bar{$CLOSE_TAG_SPAN} def',
        );
      });

      test('should serialize ICU placeholders', () {
        final message = messageFactory(
          parseHtml('abc {value, select, case1 {value1} case2 {value2} case3 {value3}} def'),
          '',
          '',
          '',
        );
        expect(message.messageString, r'abc {$ICU} def');
      });

      test('should serialize ICU expressions', () {
        final message = messageFactory(
          parseHtml('{value, select, case1 {value1} case2 {value2} case3 {value3}}'),
          '',
          '',
          '',
        );
        expect(
          message.messageString,
          '{VAR_SELECT, select, case1 {value1} case2 {value2} case3 {value3}}',
        );
      });

      test('should serialize nested ICU expressions', () {
        final message = messageFactory(
          parseHtml('''{gender, select,
            male {male of age: {age, select, 10 {ten} 20 {twenty} 30 {thirty} other {other}}}
            female {female}
            other {other}
          }'''),
          '',
          '',
          '',
        );
        expect(
          message.messageString,
          '{VAR_SELECT_1, select, male {male of age: {VAR_SELECT, select, 10 {ten} 20 {twenty} 30 {thirty} other {other}}} female {female} other {other}}',
        );
      });

      test('should serialize blocks', () {
        final message = messageFactory(
          parseHtml('abc @if (foo) {foo} @else if (bar) {bar} @else {baz} def'),
          '',
          '',
          '',
        );

        expect(
          message.messageString,
          r'abc {$START_BLOCK_IF}foo{$CLOSE_BLOCK_IF} {$START_BLOCK_ELSE_IF}bar{$CLOSE_BLOCK_ELSE_IF} {$START_BLOCK_ELSE}baz{$CLOSE_BLOCK_ELSE} def',
        );
      });

      // ngx addition: JS `Object.keys` lists array-index keys first (ascending).
      test('should order numeric ICU cases like JS Object.keys', () {
        final message = messageFactory(
          parseHtml('{age, select, 20 {twenty} other {other} 10 {ten}}'),
          '',
          '',
          '',
        );
        expect(
          message.messageString,
          '{VAR_SELECT, select, 10 {ten} 20 {twenty} other {other}}',
        );
      });
    });
  });
}

List<Node> parseHtml(String html) {
  final htmlParser = HtmlParser();
  final parseResult =
      htmlParser.parse(html, 'i18n_ast spec', const TokenizeOptions(tokenizeExpansionForms: true));
  if (parseResult.errors.isNotEmpty) {
    throw StateError('unexpected parse errors: ${parseResult.errors.join('\n')}');
  }
  return parseResult.rootNodes;
}
