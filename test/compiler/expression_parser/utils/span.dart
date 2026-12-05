// Ported from angular/packages/compiler/test/expression_parser/utils/span.ts

import 'package:ngx_next/src/compiler/parse_util.dart';

/// Gets a fake `ParseSourceSpan` for testing purposes.
ParseSourceSpan getFakeSpan([String fileName = 'test.html']) {
  final file = ParseSourceFile('', fileName);
  final location = ParseLocation(file, 0, 0, 0);
  return ParseSourceSpan(location, location);
}
