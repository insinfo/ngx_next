// AngularDart dialect of the expression parser (`Parser(namedArguments:
// true)`): Dart named arguments and trailing commas in calls.
import 'package:ngx_next/src/compiler/expression_parser/ast.dart';
import 'package:ngx_next/src/compiler/expression_parser/lexer.dart';
import 'package:ngx_next/src/compiler/expression_parser/parser.dart';
import 'package:test/test.dart';

import 'utils/span.dart';

void main() {
  ASTWithSource binding(String input, {bool named = true}) =>
      Parser(Lexer(), namedArguments: named).parseBinding(input, getFakeSpan(), 0);

  test('parses named arguments after positional ones', () {
    final ast = binding("f(a, sep: '-', n: 1 + 2)");
    expect(ast.errors, isEmpty);
    final call = ast.ast as Call;
    expect(call.args, hasLength(1));
    expect(call.namedArgs.keys, ['sep', 'n']);
    expect((call.namedArgs['sep'] as LiteralPrimitive).value, '-');
    expect(call.namedArgs['n'], isA<Binary>());
  });

  test('parses a trailing comma', () {
    final ast = binding('f(a, b, )');
    expect(ast.errors, isEmpty);
    expect((ast.ast as Call).args, hasLength(2));
  });

  test('parses named arguments of safe calls', () {
    final ast = binding('f?.(x: 1)');
    expect(ast.errors, isEmpty);
    expect((ast.ast as SafeCall).namedArgs.keys, ['x']);
  });

  test('reports named arguments outside the AngularDart dialect', () {
    expect(binding('f(x: 1)', named: false).errors, isNotEmpty);
  });
}
