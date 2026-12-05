// Ported from angular/packages/compiler/test/expression_parser/ast_spec.ts

import 'package:ngx_next/src/compiler/expression_parser/expression_parser.dart';
import 'package:test/test.dart';

import 'utils/span.dart';

void main() {
  group('RecursiveAstVisitor', () {
    test('should visit every node', () {
      final parser = Parser(Lexer());
      final ast =
          parser.parseBinding('x.y()', getFakeSpan(), 0 /* absoluteOffset */);
      final visitor = _Visitor();
      final path = <AST>[];
      visitor.visit(ast.ast, path);
      // If the visitor method of RecursiveAstVisitor is implemented correctly,
      // then we should have collected the full path from root to leaf.
      expect(path.length, 4);
      final [call, yRead, xRead, implicitReceiver] = path;
      expect(call, isA<Call>());
      expect(yRead, isA<PropertyRead>());
      expect(xRead, isA<PropertyRead>());
      expect(implicitReceiver, isA<ImplicitReceiver>());
      expect((xRead as PropertyRead).name, 'x');
      expect((yRead as PropertyRead).name, 'y');
      expect((call as Call).args, isEmpty);
    });

    test('should fall back to visitBinary for Unary nodes', () {
      final ast = Parser(Lexer()).parseAction('-a', getFakeSpan(), 0).ast;
      expect(ast, isA<Unary>());
      expect(ast, isA<Binary>());
      final visitor = _BinaryOnlyVisitor();
      expect(ast.visit(visitor), 'binary');
    });
  });
}

class _Visitor extends RecursiveAstVisitor {
  @override
  dynamic visit(AST ast, [dynamic context]) {
    (context as List<AST>).add(ast);
    ast.visit(this, context);
  }
}

/// A visitor that does not override `visitUnary`, like a TS visitor that omits the optional
/// `visitUnary` method; the default `AstVisitor.visitUnary` must delegate to `visitBinary`.
class _BinaryOnlyVisitor extends AstVisitor {
  @override
  dynamic visitBinary(Binary ast, dynamic context) => 'binary';

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
