// Ported from angular/packages/compiler/test/expression_parser/utils/validator.ts

import 'package:ngx_next/src/compiler/expression_parser/ast.dart';

import 'unparser.dart';

class _ASTValidator extends RecursiveAstVisitor {
  ParseSpan? parentSpan;

  @override
  dynamic visit(AST ast, [dynamic context]) {
    parentSpan = null;
    ast.visit(this);
  }

  void validate(AST ast, void Function() cb) {
    if (!_inSpan(ast.span, parentSpan)) {
      final parentSpan = this.parentSpan;
      if (parentSpan != null) {
        throw StateError(
          'Invalid AST span [expected (${ast.span.start}, ${ast.span.end}) to be in '
          '(${parentSpan.start},  ${parentSpan.end}) for ${unparse(ast)}',
        );
      } else {
        throw StateError('Invalid root AST span for ${unparse(ast)}');
      }
    }
    final oldParent = parentSpan;
    parentSpan = ast.span;
    cb();
    parentSpan = oldParent;
  }

  @override
  dynamic visitUnary(Unary ast, dynamic context) {
    validate(ast, () => super.visitUnary(ast, context));
  }

  @override
  dynamic visitBinary(Binary ast, dynamic context) {
    validate(ast, () => super.visitBinary(ast, context));
  }

  @override
  dynamic visitChain(Chain ast, dynamic context) {
    validate(ast, () => super.visitChain(ast, context));
  }

  @override
  dynamic visitConditional(Conditional ast, dynamic context) {
    validate(ast, () => super.visitConditional(ast, context));
  }

  @override
  dynamic visitImplicitReceiver(ImplicitReceiver ast, dynamic context) {
    validate(ast, () => super.visitImplicitReceiver(ast, context));
  }

  @override
  dynamic visitInterpolation(Interpolation ast, dynamic context) {
    validate(ast, () => super.visitInterpolation(ast, context));
  }

  @override
  dynamic visitKeyedRead(KeyedRead ast, dynamic context) {
    validate(ast, () => super.visitKeyedRead(ast, context));
  }

  @override
  dynamic visitLiteralArray(LiteralArray ast, dynamic context) {
    validate(ast, () => super.visitLiteralArray(ast, context));
  }

  @override
  dynamic visitLiteralMap(LiteralMap ast, dynamic context) {
    validate(ast, () => super.visitLiteralMap(ast, context));
  }

  @override
  dynamic visitLiteralPrimitive(LiteralPrimitive ast, dynamic context) {
    validate(ast, () => super.visitLiteralPrimitive(ast, context));
  }

  @override
  dynamic visitPipe(BindingPipe ast, dynamic context) {
    validate(ast, () => super.visitPipe(ast, context));
  }

  @override
  dynamic visitPrefixNot(PrefixNot ast, dynamic context) {
    validate(ast, () => super.visitPrefixNot(ast, context));
  }

  @override
  dynamic visitTypeofExpression(TypeofExpression ast, dynamic context) {
    validate(ast, () => super.visitTypeofExpression(ast, context));
  }

  @override
  dynamic visitVoidExpression(VoidExpression ast, dynamic context) {
    validate(ast, () => super.visitVoidExpression(ast, context));
  }

  @override
  dynamic visitPropertyRead(PropertyRead ast, dynamic context) {
    validate(ast, () => super.visitPropertyRead(ast, context));
  }

  @override
  dynamic visitSafePropertyRead(SafePropertyRead ast, dynamic context) {
    validate(ast, () => super.visitSafePropertyRead(ast, context));
  }

  @override
  dynamic visitSafeKeyedRead(SafeKeyedRead ast, dynamic context) {
    validate(ast, () => super.visitSafeKeyedRead(ast, context));
  }

  @override
  dynamic visitCall(Call ast, dynamic context) {
    validate(ast, () => super.visitCall(ast, context));
  }

  @override
  dynamic visitSafeCall(SafeCall ast, dynamic context) {
    validate(ast, () => super.visitSafeCall(ast, context));
  }

  @override
  dynamic visitTemplateLiteral(TemplateLiteral ast, dynamic context) {
    validate(ast, () => super.visitTemplateLiteral(ast, context));
  }

  @override
  dynamic visitTemplateLiteralElement(
      TemplateLiteralElement ast, dynamic context) {
    validate(ast, () => super.visitTemplateLiteralElement(ast, context));
  }

  @override
  dynamic visitTaggedTemplateLiteral(
      TaggedTemplateLiteral ast, dynamic context) {
    validate(ast, () => super.visitTaggedTemplateLiteral(ast, context));
  }

  @override
  dynamic visitParenthesizedExpression(
      ParenthesizedExpression ast, dynamic context) {
    validate(ast, () => super.visitParenthesizedExpression(ast, context));
  }

  @override
  dynamic visitRegularExpressionLiteral(
      RegularExpressionLiteral ast, dynamic context) {
    validate(ast, () => super.visitRegularExpressionLiteral(ast, context));
  }

  @override
  dynamic visitSpreadElement(SpreadElement ast, dynamic context) {
    validate(ast, () => super.visitSpreadElement(ast, context));
  }

  @override
  dynamic visitArrowFunction(ArrowFunction ast, dynamic context) {
    validate(ast, () => super.visitArrowFunction(ast, context));
  }
}

bool _inSpan(ParseSpan span, ParseSpan? parentSpan) {
  return parentSpan == null ||
      (span.start >= parentSpan.start && span.end <= parentSpan.end);
}

final _sharedValidator = _ASTValidator();

T validate<T extends AST>(T ast) {
  _sharedValidator.visit(ast);
  return ast;
}
