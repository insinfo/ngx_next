// Extracts the expectations of esbuild's `internal/css_parser/css_parser_test.go`
// (every `expectPrinted`, `expectPrintedMangle`, `expectPrintedMinify` and
// `expectPrintedMangleMinify` call with two string literal arguments in the
// test functions below, without duplicates) into
// test/third_party/esbuild_css/fixtures/css_parser_test_cases.json. The
// `Lower*` and `Local` expectations (lowering, prefixing, CSS modules: not
// ported) are left out.
//
//   dart run tool/esbuild_css/extract_parser_tests.dart <esbuild checkout> [out.json]
import 'dart:convert';
import 'dart:io';

const tests = [
  'TestSingleLineComment', 'TestEscapes', 'TestString', 'TestURL', 'TestHexColor', 'TestColorFunctions', //
  'TestColorNames', 'TestColorRGBA', 'TestColorHSLA', 'TestLowerColor', 'TestBackground', 'TestDeclaration',
  'TestSelector', 'TestNestedSelector', 'TestCustomPropertyContainingBraces', 'TestBadQualifiedRules', 'TestAtRule',
  'TestAtCharset', 'TestAtImport', 'TestLowerAtImportMediaRange', 'TestLegalComment', 'TestAtKeyframes',
  'TestAnimationName', 'TestAtRuleValidation', 'TestAtLayer', 'TestEmptyRule', 'TestMarginAndPaddingAndInset',
  'TestBorderRadius', 'TestBoxShadow', 'TestMangleTime', 'TestCalc', 'TestMinifyCalc', 'TestMangleCalc',
  'TestTransform', 'TestMangleDeadSelectors', 'TestMangleDuplicateSelectors', 'TestMangleDuplicateSelectorRules',
  'TestAtMedia', 'TestMangleAtMedia', 'TestAtScope', 'TestFontWeight', 'TestFontFamily', 'TestFont',
  'TestPropertyTypoWarning', 'TestParseErrorRecovery', 'TestComposes',
];

void main(List<String> args) {
  final src = File('${args[0]}/internal/css_parser/css_parser_test.go').readAsStringSync();
  final out = args.length > 1 ? args[1] : 'test/third_party/esbuild_css/fixtures/css_parser_test_cases.json';
  final cases = <Map<String, String>>[];
  final seen = <String>{};
  for (final test in tests) {
    final m = RegExp('func $test\\(t \\*testing\\.T\\) \\{\\n(.*?)\\n\\}\\n', dotAll: true).firstMatch(src);
    if (m == null) continue;
    final body = m[1]!;
    for (final call in RegExp(r'\b(expectPrinted\w*)\(t, ').allMatches(body)) {
      final p = _Parser(body, call.end);
      // Calls with non-literal arguments (helpers, variables) are skipped.
      final input = p.tryExpression();
      if (input == null) continue;
      p.comma();
      final expected = p.tryExpression();
      if (expected == null) continue;
      final kind = call[1]!;
      if (kind.contains('Lower') || kind.contains('Local')) continue;
      final c = {'test': test, 'kind': kind, 'input': input, 'expected': expected};
      if (seen.add(jsonEncode(c))) cases.add(c);
    }
  }
  File(out).writeAsStringSync('${const JsonEncoder.withIndent(' ').convert(cases)}\n');
  stdout.writeln('${cases.length} cases');
}

/// Go string literal expressions (`"..."`, `` `...` ``, joined with `+`).
class _Parser {
  _Parser(this.s, this.i);
  final String s;
  int i;

  void _skip() {
    while (true) {
      while (' \t\n\r'.contains(s[i])) {
        i++;
      }
      if (s.startsWith('//', i)) {
        i = s.indexOf('\n', i);
        continue;
      }
      return;
    }
  }

  void comma() {
    _skip();
    if (s[i] == ',') i++;
  }

  String? tryExpression() {
    try {
      return expression();
    } on Object {
      return null;
    }
  }

  String? expression() {
    _skip();
    var value = _literal();
    if (value == null) return null;
    while (true) {
      final save = i;
      _skip();
      if (s[i] != '+') {
        i = save;
        return value;
      }
      i++;
      _skip();
      final next = _literal();
      if (next == null) return null;
      value = '$value$next';
    }
  }

  String? _literal() {
    if (s[i] == '`') {
      final end = s.indexOf('`', i + 1);
      final v = s.substring(i + 1, end);
      i = end + 1;
      return v;
    }
    if (s[i] != '"') return null;
    i++;
    final out = StringBuffer();
    while (s[i] != '"') {
      final c = s[i];
      if (c != r'\') {
        out.write(c);
        i++;
        continue;
      }
      final n = s[i + 1];
      switch (n) {
        case 'n' || 't' || 'r' || 'f':
          out.write(const {'n': '\n', 't': '\t', 'r': '\r', 'f': '\f'}[n]);
          i += 2;
        case r'\' || '"' || "'":
          out.write(n);
          i += 2;
        case 'x':
          out.writeCharCode(int.parse(s.substring(i + 2, i + 4), radix: 16));
          i += 4;
        case 'u':
          out.writeCharCode(int.parse(s.substring(i + 2, i + 6), radix: 16));
          i += 6;
        case 'U':
          out.writeCharCode(int.parse(s.substring(i + 2, i + 10), radix: 16));
          i += 10;
        default:
          if ('01234567'.contains(n)) {
            out.writeCharCode(int.parse(s.substring(i + 1, i + 4), radix: 8));
            i += 4;
          } else {
            throw FormatException('escape \\$n');
          }
      }
    }
    i++;
    return out.toString();
  }
}
