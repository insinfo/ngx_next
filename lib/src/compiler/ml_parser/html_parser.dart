// Ported from angular/packages/compiler/src/ml_parser/html_parser.ts

import 'html_tags.dart';
import 'lexer.dart';
import 'parser.dart';

class HtmlParser extends Parser {
  HtmlParser() : super(getHtmlTagDefinition);

  @override
  ParseTreeResult parse(String source, String url, [TokenizeOptions? options]) {
    return super.parse(source, url, options);
  }
}
