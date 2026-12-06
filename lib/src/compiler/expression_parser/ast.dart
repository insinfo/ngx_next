// Ported from angular/packages/compiler/src/expression_parser/ast.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * TS `number` offsets are `int`. Numeric literal values (`LiteralPrimitive.value`) are `num`:
//   an `int` when the literal is integral and written without `.`/exponent, a `double` otherwise
//   (see `Lexer`).
// * JS `undefined` (e.g. the `undefined` keyword literal) is represented by the [undefined]
//   sentinel; JS `null` is Dart `null`.
// * Optional visitor methods of the TS `AstVisitor` interface (`visitUnary`, `visitThisReceiver`,
//   `visitASTWithSource`, `visitEmptyExpr`, `visit`) are concrete methods on the abstract class
//   [AstVisitor] whose default implementations reproduce the TS fallback behaviour.
// ignore_for_file: constant_identifier_names

import '../core.dart' show SecurityContext;
import '../parse_util.dart' show ParseError, ParseSourceSpan;

/// Sentinel type for the JavaScript `undefined` value.
class Undefined {
  const Undefined._();

  @override
  String toString() => 'undefined';
}

/// The JavaScript `undefined` value, as produced by the `undefined` keyword in expressions.
const Undefined undefined = Undefined._();

/// Formats a number the way JavaScript's `Number.prototype.toString` does for the values the
/// expression lexer can produce (e.g. `1.0` is printed as `1`).
String jsNumberToString(num value) {
  if (value is double &&
      value.isFinite &&
      value == value.truncateToDouble() &&
      value.abs() < 1e21) {
    // `-0` is printed as `0` by JS.
    return value.toInt().toString();
  }
  return value.toString();
}

class ParseSpan {
  ParseSpan(this.start, this.end);

  int start;
  int end;

  AbsoluteSourceSpan toAbsolute(int absoluteOffset) {
    return AbsoluteSourceSpan(absoluteOffset + start, absoluteOffset + end);
  }
}

abstract class AST {
  AST(this.span, this.sourceSpan);

  ParseSpan span;

  /// Absolute location of the expression AST in a source code file.
  AbsoluteSourceSpan sourceSpan;

  dynamic visit(AstVisitor visitor, [dynamic context]);

  @override
  String toString() {
    return 'AST';
  }
}

abstract class ASTWithName extends AST {
  ASTWithName(super.span, super.sourceSpan, this.nameSpan);

  AbsoluteSourceSpan nameSpan;
}

class EmptyExpr extends AST {
  EmptyExpr(super.span, super.sourceSpan);

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitEmptyExpr(this, context);
  }
}

class ImplicitReceiver extends AST {
  ImplicitReceiver(super.span, super.sourceSpan);

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitImplicitReceiver(this, context);
  }
}

class ThisReceiver extends AST {
  ThisReceiver(super.span, super.sourceSpan);

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitThisReceiver(this, context);
  }
}

/// Multiple expressions separated by a semicolon.
class Chain extends AST {
  Chain(super.span, super.sourceSpan, this.expressions);

  List<AST> expressions;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitChain(this, context);
  }
}

class Conditional extends AST {
  Conditional(
    super.span,
    super.sourceSpan,
    this.condition,
    this.trueExp,
    this.falseExp,
  );

  AST condition;
  AST trueExp;
  AST falseExp;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitConditional(this, context);
  }
}

class PropertyRead extends ASTWithName {
  PropertyRead(
    super.span,
    super.sourceSpan,
    super.nameSpan,
    this.receiver,
    this.name,
  );

  AST receiver;
  String name;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitPropertyRead(this, context);
  }
}

class SafePropertyRead extends ASTWithName {
  SafePropertyRead(
    super.span,
    super.sourceSpan,
    super.nameSpan,
    this.receiver,
    this.name,
  );

  AST receiver;
  String name;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitSafePropertyRead(this, context);
  }
}

class KeyedRead extends AST {
  KeyedRead(super.span, super.sourceSpan, this.receiver, this.key);

  AST receiver;
  AST key;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitKeyedRead(this, context);
  }
}

class SafeKeyedRead extends AST {
  SafeKeyedRead(super.span, super.sourceSpan, this.receiver, this.key);

  AST receiver;
  AST key;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitSafeKeyedRead(this, context);
  }
}

class BindingPipe extends ASTWithName {
  BindingPipe(
    ParseSpan span,
    AbsoluteSourceSpan sourceSpan,
    this.exp,
    this.name,
    this.args,
    AbsoluteSourceSpan nameSpan,
  ) : super(span, sourceSpan, nameSpan);

  AST exp;
  String name;
  List<AST> args;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitPipe(this, context);
  }
}

class LiteralPrimitive extends AST {
  LiteralPrimitive(super.span, super.sourceSpan, this.value);

  /// One of: `String`, `num`, `bool`, `null` or [undefined].
  Object? value;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitLiteralPrimitive(this, context);
  }
}

class LiteralArray extends AST {
  LiteralArray(super.span, super.sourceSpan, this.expressions);

  List<AST> expressions;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitLiteralArray(this, context);
  }
}

class SpreadElement extends AST {
  SpreadElement(super.span, super.sourceSpan, this.expression);

  final AST expression;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitSpreadElement(this, context);
  }
}

/// TS: `type LiteralMapKey = LiteralMapPropertyKey | LiteralMapSpreadKey`.
sealed class LiteralMapKey {
  LiteralMapKey(this.span, this.sourceSpan);

  /// Either `'property'` or `'spread'`, mirroring the TS discriminant.
  String get kind;

  ParseSpan span;
  AbsoluteSourceSpan sourceSpan;
}

class LiteralMapPropertyKey extends LiteralMapKey {
  LiteralMapPropertyKey({
    required this.key,
    required this.quoted,
    required ParseSpan span,
    required AbsoluteSourceSpan sourceSpan,
    this.isShorthandInitialized,
  }) : super(span, sourceSpan);

  @override
  String get kind => 'property';

  String key;
  bool quoted;
  bool? isShorthandInitialized;
}

class LiteralMapSpreadKey extends LiteralMapKey {
  LiteralMapSpreadKey({
    required ParseSpan span,
    required AbsoluteSourceSpan sourceSpan,
  }) : super(span, sourceSpan);

  @override
  String get kind => 'spread';
}

class LiteralMap extends AST {
  LiteralMap(super.span, super.sourceSpan, this.keys, this.values);

  List<LiteralMapKey> keys;
  List<AST> values;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitLiteralMap(this, context);
  }
}

class Interpolation extends AST {
  Interpolation(super.span, super.sourceSpan, this.strings, this.expressions);

  List<String> strings;
  List<AST> expressions;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitInterpolation(this, context);
  }
}

/// TS: `type AssignmentOperation =
///   '=' | '+=' | '-=' | '*=' | '/=' | '%=' | '**=' | '&&=' | '||=' | '??='`.
///
/// Binary operations are represented as plain strings in the Dart port:
/// assignment operations, logical (`&&`, `||`, `??`), equality (`==`, `!=`, `===`, `!==`),
/// relational (`<`, `>`, `<=`, `>=`, `in`, `instanceof`), additive (`+`, `-`),
/// multiplicative (`*`, `%`, `/`) and exponentiation (`**`).
typedef AssignmentOperation = String;

class Binary extends AST {
  Binary(
    super.span,
    super.sourceSpan,
    this.operation,
    this.left,
    this.right,
  );

  /// Used by [Unary], which (like in TS) does not populate the binary fields.
  Binary._withoutOperands(super.span, super.sourceSpan);

  late String operation;
  late AST left;
  late AST right;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitBinary(this, context);
  }

  static bool isAssignmentOperation(String op) {
    return op == '=' ||
        op == '+=' ||
        op == '-=' ||
        op == '*=' ||
        op == '/=' ||
        op == '%=' ||
        op == '**=' ||
        op == '&&=' ||
        op == '||=' ||
        op == '??=';
  }
}

/// For backwards compatibility reasons, `Unary` inherits from `Binary` and mimics the binary AST
/// node that was originally used. This inheritance relation can be deleted in some future major,
/// after consumers have been given a chance to fully support Unary.
///
/// Dart port: the inherited `left`, `right` and `operation` fields (typed `never` in TS) are left
/// uninitialized, so reading them throws a `LateInitializationError`.
class Unary extends Binary {
  /// During the deprecation period this constructor is private, to avoid consumers from creating
  /// a `Unary` with the fallback properties for `Binary`.
  Unary._(
    super.span,
    super.sourceSpan,
    this.operator,
    this.expr, [
    this.isPrefix = true,
  ]) : super._withoutOperands();

  /// One of `'+'`, `'-'`, `'++'`, `'--'`.
  String operator;
  AST expr;
  bool isPrefix;

  static bool isUpdateOperation(String op) {
    return op == '++' || op == '--';
  }

  /// Creates a unary minus expression (e.g. `-x`).
  static Unary createMinus(
      ParseSpan span, AbsoluteSourceSpan sourceSpan, AST expr) {
    return Unary._(span, sourceSpan, '-', expr);
  }

  /// Creates a unary plus expression (e.g. `+x`).
  static Unary createPlus(
      ParseSpan span, AbsoluteSourceSpan sourceSpan, AST expr) {
    return Unary._(span, sourceSpan, '+', expr);
  }

  /// Creates a prefix expression (e.g. `++x` or `--y`).
  static Unary createPrefixUpdate(
    ParseSpan span,
    AbsoluteSourceSpan sourceSpan,
    String operator,
    AST expr,
  ) {
    return Unary._(span, sourceSpan, operator, expr, true);
  }

  /// Creates a postfix expression (e.g. `x++` or `y--`).
  static Unary createPostfixUpdate(
    ParseSpan span,
    AbsoluteSourceSpan sourceSpan,
    String operator,
    AST expr,
  ) {
    return Unary._(span, sourceSpan, operator, expr, false);
  }

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    // TS: falls back to `visitBinary` when `visitUnary` is not implemented. In Dart the
    // fallback lives in the default implementation of `AstVisitor.visitUnary`.
    return visitor.visitUnary(this, context);
  }
}

class PrefixNot extends AST {
  PrefixNot(super.span, super.sourceSpan, this.expression);

  AST expression;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitPrefixNot(this, context);
  }
}

class TypeofExpression extends AST {
  TypeofExpression(super.span, super.sourceSpan, this.expression);

  AST expression;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitTypeofExpression(this, context);
  }
}

class VoidExpression extends AST {
  VoidExpression(super.span, super.sourceSpan, this.expression);

  AST expression;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitVoidExpression(this, context);
  }
}

class NonNullAssert extends AST {
  NonNullAssert(super.span, super.sourceSpan, this.expression);

  AST expression;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitNonNullAssert(this, context);
  }
}

class Call extends AST {
  Call(
    super.span,
    super.sourceSpan,
    this.receiver,
    this.args,
    this.argumentSpan, {
    this.namedArgs = const {},
  });

  AST receiver;
  List<AST> args;
  AbsoluteSourceSpan argumentSpan;

  /// Named arguments (ngx_next extension for AngularDart templates, see
  /// `Parser.namedArguments`).
  Map<String, AST> namedArgs;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitCall(this, context);
  }
}

class SafeCall extends AST {
  SafeCall(
    super.span,
    super.sourceSpan,
    this.receiver,
    this.args,
    this.argumentSpan, {
    this.namedArgs = const {},
  });

  AST receiver;
  List<AST> args;
  AbsoluteSourceSpan argumentSpan;

  /// Named arguments (ngx_next extension for AngularDart templates, see
  /// `Parser.namedArguments`).
  Map<String, AST> namedArgs;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitSafeCall(this, context);
  }
}

class TaggedTemplateLiteral extends AST {
  TaggedTemplateLiteral(super.span, super.sourceSpan, this.tag, this.template);

  AST tag;
  TemplateLiteral template;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitTaggedTemplateLiteral(this, context);
  }
}

class TemplateLiteral extends AST {
  TemplateLiteral(
      super.span, super.sourceSpan, this.elements, this.expressions);

  List<TemplateLiteralElement> elements;
  List<AST> expressions;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitTemplateLiteral(this, context);
  }
}

class TemplateLiteralElement extends AST {
  TemplateLiteralElement(super.span, super.sourceSpan, this.text);

  String text;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitTemplateLiteralElement(this, context);
  }
}

class ParenthesizedExpression extends AST {
  ParenthesizedExpression(super.span, super.sourceSpan, this.expression);

  AST expression;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitParenthesizedExpression(this, context);
  }
}

/// Unwraps any parentheses and non-null assertions around the target of a write operation.
AST unwrapWriteTarget(AST ast) {
  var current = ast;
  while (true) {
    if (current is ParenthesizedExpression) {
      current = current.expression;
    } else if (current is NonNullAssert) {
      current = current.expression;
    } else {
      return current;
    }
  }
}

class ArrowFunctionIdentifierParameter {
  ArrowFunctionIdentifierParameter(this.name, this.span, this.sourceSpan);

  String name;
  ParseSpan span;
  AbsoluteSourceSpan sourceSpan;
}

// TODO(crisbeto): also rest parameters?
typedef ArrowFunctionParameter = ArrowFunctionIdentifierParameter;

class ArrowFunction extends AST {
  ArrowFunction(super.span, super.sourceSpan, this.parameters, this.body);

  List<ArrowFunctionParameter> parameters;
  AST body;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitArrowFunction(this, context);
  }
}

class RegularExpressionLiteral extends AST {
  RegularExpressionLiteral(super.span, super.sourceSpan, this.body, this.flags);

  final String body;
  final String? flags;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    return visitor.visitRegularExpressionLiteral(this, context);
  }
}

/// Records the absolute position of a text span in a source file, where `start` and `end` are the
/// starting and ending byte offsets, respectively, of the text span in a source file.
class AbsoluteSourceSpan {
  const AbsoluteSourceSpan(this.start, this.end);

  final int start;
  final int end;
}

class ASTWithSource<T extends AST> extends AST {
  ASTWithSource(
    this.ast,
    this.source,
    this.location,
    int absoluteOffset,
    this.errors,
  ) : super(
          ParseSpan(0, source == null ? 0 : source.length),
          AbsoluteSourceSpan(
            absoluteOffset,
            source == null ? absoluteOffset : absoluteOffset + source.length,
          ),
        );

  T ast;
  String? source;
  String location;
  List<ParseError> errors;

  @override
  dynamic visit(AstVisitor visitor, [dynamic context]) {
    // TS: falls back to `this.ast.visit(visitor, context)` when `visitASTWithSource` is not
    // implemented. In Dart the fallback is the default `AstVisitor.visitASTWithSource`.
    return visitor.visitASTWithSource(this, context);
  }

  @override
  String toString() {
    return '$source in $location';
  }
}

/// TemplateBinding refers to a particular key-value pair in a microsyntax
/// expression. A few examples are:
///
///   |---------------------|--------------|---------|--------------|
///   |     expression      |     key      |  value  | binding type |
///   |---------------------|--------------|---------|--------------|
///   | 1. let item         |    item      |  null   |   variable   |
///   | 2. of items         |   ngForOf    |  items  |  expression  |
///   | 3. let x = y        |      x       |    y    |   variable   |
///   | 4. index as i       |      i       |  index  |   variable   |
///   | 5. trackBy: func    | ngForTrackBy |   func  |  expression  |
///   | 6. *ngIf="cond"     |     ngIf     |   cond  |  expression  |
///   |---------------------|--------------|---------|--------------|
///
/// (6) is a notable exception because it is a binding from the template key in
/// the LHS of a HTML attribute to the expression in the RHS. All other bindings
/// in the example above are derived solely from the RHS.
///
/// TS: `type TemplateBinding = VariableBinding | ExpressionBinding`.
sealed class TemplateBinding {
  AbsoluteSourceSpan get sourceSpan;
  TemplateBindingIdentifier get key;
}

class VariableBinding implements TemplateBinding {
  /// [sourceSpan] entire span of the binding.
  /// [key] name of the LHS along with its span.
  /// [value] optional value for the RHS along with its span.
  VariableBinding(this.sourceSpan, this.key, this.value);

  @override
  final AbsoluteSourceSpan sourceSpan;
  @override
  final TemplateBindingIdentifier key;
  final TemplateBindingIdentifier? value;
}

class ExpressionBinding implements TemplateBinding {
  /// [sourceSpan] entire span of the binding.
  /// [key] binding name, like ngForOf, ngForTrackBy, ngIf, along with its
  /// span. Note that the length of the span may not be the same as
  /// `key.source.length`. For example,
  /// 1. key.source = ngFor, key.span is for "ngFor"
  /// 2. key.source = ngForOf, key.span is for "of"
  /// 3. key.source = ngForTrackBy, key.span is for "trackBy"
  /// [value] optional expression for the RHS.
  ExpressionBinding(this.sourceSpan, this.key, this.value);

  @override
  final AbsoluteSourceSpan sourceSpan;
  @override
  final TemplateBindingIdentifier key;
  final ASTWithSource? value;
}

class TemplateBindingIdentifier {
  TemplateBindingIdentifier({required this.source, required this.span});

  String source;
  AbsoluteSourceSpan span;
}

/// Visitor over expression ASTs.
///
/// In TS this is an interface with some optional methods. In Dart those optional methods have
/// default implementations reproducing the TS behaviour when the method is absent, so visitors
/// should `extend` this class (or `implement` it and provide every method).
abstract class AstVisitor {
  /// The `visitUnary` method is declared as optional for backwards compatibility. In an upcoming
  /// major release, this method will be made required.
  ///
  /// Dart port: defaults to [visitBinary], matching TS `Unary.visit` when `visitUnary` is absent.
  dynamic visitUnary(Unary ast, dynamic context) => visitBinary(ast, context);
  dynamic visitBinary(Binary ast, dynamic context);
  dynamic visitChain(Chain ast, dynamic context);
  dynamic visitConditional(Conditional ast, dynamic context);

  /// The `visitThisReceiver` method is declared as optional for backwards compatibility.
  /// In an upcoming major release, this method will be made required.
  dynamic visitThisReceiver(ThisReceiver ast, dynamic context) => null;
  dynamic visitImplicitReceiver(ImplicitReceiver ast, dynamic context);
  dynamic visitInterpolation(Interpolation ast, dynamic context);
  dynamic visitKeyedRead(KeyedRead ast, dynamic context);
  dynamic visitLiteralArray(LiteralArray ast, dynamic context);
  dynamic visitLiteralMap(LiteralMap ast, dynamic context);
  dynamic visitLiteralPrimitive(LiteralPrimitive ast, dynamic context);
  dynamic visitPipe(BindingPipe ast, dynamic context);
  dynamic visitPrefixNot(PrefixNot ast, dynamic context);
  dynamic visitTypeofExpression(TypeofExpression ast, dynamic context);
  dynamic visitVoidExpression(VoidExpression ast, dynamic context);
  dynamic visitNonNullAssert(NonNullAssert ast, dynamic context);
  dynamic visitPropertyRead(PropertyRead ast, dynamic context);
  dynamic visitSafePropertyRead(SafePropertyRead ast, dynamic context);
  dynamic visitSafeKeyedRead(SafeKeyedRead ast, dynamic context);
  dynamic visitCall(Call ast, dynamic context);
  dynamic visitSafeCall(SafeCall ast, dynamic context);
  dynamic visitTemplateLiteral(TemplateLiteral ast, dynamic context);
  dynamic visitTemplateLiteralElement(
      TemplateLiteralElement ast, dynamic context);
  dynamic visitTaggedTemplateLiteral(
      TaggedTemplateLiteral ast, dynamic context);
  dynamic visitParenthesizedExpression(
      ParenthesizedExpression ast, dynamic context);
  dynamic visitArrowFunction(ArrowFunction ast, dynamic context);
  dynamic visitRegularExpressionLiteral(
      RegularExpressionLiteral ast, dynamic context);
  dynamic visitSpreadElement(SpreadElement ast, dynamic context);

  /// Optional in TS; defaults to visiting the wrapped AST.
  dynamic visitASTWithSource(ASTWithSource ast, dynamic context) =>
      ast.ast.visit(this, context);

  /// Optional in TS; defaults to doing nothing.
  dynamic visitEmptyExpr(EmptyExpr ast, dynamic context) => null;

  /// This function is optionally defined to allow classes that implement this
  /// interface to selectively decide if the specified `ast` should be visited.
  /// [ast] node to visit
  /// [context] context that gets passed to the node and all its children
  dynamic visit(AST ast, [dynamic context]) => ast.visit(this, context);
}

class RecursiveAstVisitor extends AstVisitor {
  @override
  dynamic visit(AST ast, [dynamic context]) {
    // The default implementation just visits every node.
    // Classes that extend RecursiveAstVisitor should override this function
    // to selectively visit the specified node.
    ast.visit(this, context);
  }

  @override
  dynamic visitUnary(Unary ast, dynamic context) {
    visit(ast.expr, context);
  }

  @override
  dynamic visitBinary(Binary ast, dynamic context) {
    visit(ast.left, context);
    visit(ast.right, context);
  }

  @override
  dynamic visitChain(Chain ast, dynamic context) {
    visitAll(ast.expressions, context);
  }

  @override
  dynamic visitConditional(Conditional ast, dynamic context) {
    visit(ast.condition, context);
    visit(ast.trueExp, context);
    visit(ast.falseExp, context);
  }

  @override
  dynamic visitPipe(BindingPipe ast, dynamic context) {
    visit(ast.exp, context);
    visitAll(ast.args, context);
  }

  @override
  dynamic visitImplicitReceiver(ImplicitReceiver ast, dynamic context) {}

  @override
  dynamic visitThisReceiver(ThisReceiver ast, dynamic context) {}

  @override
  dynamic visitInterpolation(Interpolation ast, dynamic context) {
    visitAll(ast.expressions, context);
  }

  @override
  dynamic visitKeyedRead(KeyedRead ast, dynamic context) {
    visit(ast.receiver, context);
    visit(ast.key, context);
  }

  @override
  dynamic visitLiteralArray(LiteralArray ast, dynamic context) {
    visitAll(ast.expressions, context);
  }

  @override
  dynamic visitLiteralMap(LiteralMap ast, dynamic context) {
    visitAll(ast.values, context);
  }

  @override
  dynamic visitLiteralPrimitive(LiteralPrimitive ast, dynamic context) {}

  @override
  dynamic visitPrefixNot(PrefixNot ast, dynamic context) {
    visit(ast.expression, context);
  }

  @override
  dynamic visitTypeofExpression(TypeofExpression ast, dynamic context) {
    visit(ast.expression, context);
  }

  @override
  dynamic visitVoidExpression(VoidExpression ast, dynamic context) {
    visit(ast.expression, context);
  }

  @override
  dynamic visitNonNullAssert(NonNullAssert ast, dynamic context) {
    visit(ast.expression, context);
  }

  @override
  dynamic visitPropertyRead(PropertyRead ast, dynamic context) {
    visit(ast.receiver, context);
  }

  @override
  dynamic visitSafePropertyRead(SafePropertyRead ast, dynamic context) {
    visit(ast.receiver, context);
  }

  @override
  dynamic visitSafeKeyedRead(SafeKeyedRead ast, dynamic context) {
    visit(ast.receiver, context);
    visit(ast.key, context);
  }

  @override
  dynamic visitCall(Call ast, dynamic context) {
    visit(ast.receiver, context);
    visitAll(ast.args, context);
    visitAll(ast.namedArgs.values.toList(), context);
  }

  @override
  dynamic visitSafeCall(SafeCall ast, dynamic context) {
    visit(ast.receiver, context);
    visitAll(ast.args, context);
    visitAll(ast.namedArgs.values.toList(), context);
  }

  @override
  dynamic visitTemplateLiteral(TemplateLiteral ast, dynamic context) {
    // Iterate in the declaration order. Note that there will
    // always be one expression less than the number of elements.
    for (var i = 0; i < ast.elements.length; i++) {
      visit(ast.elements[i], context);

      final expression = i < ast.expressions.length ? ast.expressions[i] : null;
      if (expression != null) {
        visit(expression, context);
      }
    }
  }

  @override
  dynamic visitTemplateLiteralElement(
      TemplateLiteralElement ast, dynamic context) {}

  @override
  dynamic visitTaggedTemplateLiteral(
      TaggedTemplateLiteral ast, dynamic context) {
    visit(ast.tag, context);
    visit(ast.template, context);
  }

  @override
  dynamic visitParenthesizedExpression(
      ParenthesizedExpression ast, dynamic context) {
    visit(ast.expression, context);
  }

  @override
  dynamic visitArrowFunction(ArrowFunction ast, dynamic context) {
    visit(ast.body, context);
  }

  @override
  dynamic visitRegularExpressionLiteral(
      RegularExpressionLiteral ast, dynamic context) {}

  @override
  dynamic visitSpreadElement(SpreadElement ast, dynamic context) {
    visit(ast.expression, context);
  }

  @override
  dynamic visitEmptyExpr(EmptyExpr ast, dynamic context) {}

  // This is not part of the AstVisitor interface, just a helper method
  dynamic visitAll(List<AST> asts, dynamic context) {
    for (final ast in asts) {
      visit(ast, context);
    }
  }
}

// Bindings

class ParsedProperty {
  ParsedProperty(
    this.name,
    this.expression,
    this.type,
    this.sourceSpan,
    this.keySpan,
    this.valueSpan,
  )   : isLiteral = type == ParsedPropertyType.LITERAL_ATTR,
        isLegacyAnimation = type == ParsedPropertyType.LEGACY_ANIMATION,
        isAnimation = type == ParsedPropertyType.ANIMATION;

  final bool isLiteral;
  final bool isLegacyAnimation;
  final bool isAnimation;

  String name;
  ASTWithSource expression;
  ParsedPropertyType type;
  ParseSourceSpan sourceSpan;
  final ParseSourceSpan keySpan;
  ParseSourceSpan? valueSpan;
}

enum ParsedPropertyType {
  DEFAULT,
  LITERAL_ATTR,
  LEGACY_ANIMATION,
  TWO_WAY,
  ANIMATION,
}

enum ParsedEventType {
  // DOM or Directive event
  Regular,
  // Legacy animation specific event
  LegacyAnimation,
  // Event side of a two-way binding (e.g. `[(property)]="expression"`).
  TwoWay,
  // Animation specific event
  Animation,
}

class ParsedEvent {
  // Regular events have a target
  // Legacy Animation events have a phase
  //
  // TS declares an overload for `ParsedEventType.TwoWay`, whose handler must be an
  // `ASTWithSource<NonNullAssert | PropertyRead | KeyedRead>`; Dart has no overloads.
  ParsedEvent(
    this.name,
    this.targetOrPhase,
    this.type,
    this.handler,
    this.sourceSpan,
    this.handlerSpan,
    this.keySpan,
  );

  String name;
  String? targetOrPhase;
  ParsedEventType type;
  ASTWithSource handler;
  ParseSourceSpan sourceSpan;
  ParseSourceSpan handlerSpan;
  final ParseSourceSpan keySpan;
}

/// ParsedVariable represents a variable declaration in a microsyntax expression.
class ParsedVariable {
  ParsedVariable(
    this.name,
    this.value,
    this.sourceSpan,
    this.keySpan, [
    this.valueSpan,
  ]);

  final String name;
  final String value;
  final ParseSourceSpan sourceSpan;
  final ParseSourceSpan keySpan;
  final ParseSourceSpan? valueSpan;
}

enum BindingType {
  // A regular binding to a property (e.g. `[property]="expression"`).
  Property,
  // A binding to an element attribute (e.g. `[attr.name]="expression"`).
  Attribute,
  // A binding to a CSS class (e.g. `[class.name]="condition"`).
  Class,
  // A binding to a style rule (e.g. `[style.rule]="expression"`).
  Style,
  // A binding to a legacy animation reference (e.g. `[animate.key]="expression"`).
  LegacyAnimation,
  // Property side of a two-way binding (e.g. `[(property)]="expression"`).
  TwoWay,
  // A binding to an animation CSS class or function (e.g. `[animate.leave]="expression"`).
  Animation,
}

class BoundElementProperty {
  BoundElementProperty(
    this.name,
    this.type,
    this.securityContext,
    this.value,
    this.unit,
    this.sourceSpan,
    this.keySpan,
    this.valueSpan,
  );

  String name;
  BindingType type;
  SecurityContext securityContext;
  ASTWithSource value;
  String? unit;
  ParseSourceSpan sourceSpan;
  final ParseSourceSpan? keySpan;
  ParseSourceSpan? valueSpan;
}
