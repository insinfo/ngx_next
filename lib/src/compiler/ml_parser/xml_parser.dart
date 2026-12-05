// Ported from angular/packages/compiler/src/ml_parser/xml_parser.ts

import 'lexer.dart';
import 'parser.dart';
import 'xml_tags.dart';

class XmlParser extends Parser {
  XmlParser() : super(getXmlTagDefinition);

  @override
  ParseTreeResult parse(String source, String url, [TokenizeOptions? options]) {
    // Blocks and let declarations aren't supported in an XML context.
    return super.parse(
        source,
        url,
        (options ?? const TokenizeOptions())
            .copyWith(tokenizeBlocks: false, tokenizeLet: false));
  }
}
