// Ported from angular/packages/compiler/test/shadow_css/utils.ts

import 'package:ngx_next/src/compiler/shadow_css.dart';
import 'package:test/test.dart';

String shim(String css, String contentAttr, [String hostAttr = '']) {
  final shadowCss = ShadowCss();
  return shadowCss.shimCssText(css, contentAttr, hostAttr);
}

final RegExp _leadingNewLineRe = RegExp(r'^\n\s+');
final RegExp _trailingNewLineRe = RegExp(r'\n\s+$');
final RegExp _whitespaceRe = RegExp(r'\s+');
final RegExp _colonSpaceRe = RegExp(r':\s');

String extractCssContent(String css) {
  return css
      .replaceFirst(_leadingNewLineRe, '')
      .replaceFirst(_trailingNewLineRe, '')
      .replaceAll(_whitespaceRe, ' ')
      .replaceAll(_colonSpaceRe, ':')
      .replaceAll(' }', '}');
}

/// Expect the actual css value to be equal to the expected css,
/// for this comparison extra spacing and newlines are ignored so
/// that only the core css content is being compared.
Matcher equalsCss(String expected) => _EqualsCss(expected);

class _EqualsCss extends Matcher {
  _EqualsCss(this._expected);

  final String _expected;

  @override
  bool matches(Object? item, Map<Object?, Object?> matchState) =>
      item is String && extractCssContent(item) == extractCssContent(_expected);

  @override
  Description describe(Description description) =>
      description.add("CSS equal to '${extractCssContent(_expected)}'");

  @override
  Description describeMismatch(
    Object? item,
    Description mismatchDescription,
    Map<Object?, Object?> matchState,
    bool verbose,
  ) {
    if (item is! String) return mismatchDescription.add('is not a String');
    return mismatchDescription
        .add("Expected '${extractCssContent(item)}' to equal "
            "'${extractCssContent(_expected)}'");
  }
}
