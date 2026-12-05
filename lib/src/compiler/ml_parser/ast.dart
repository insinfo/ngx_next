// Ported from angular/packages/compiler/src/ml_parser/ast.ts

import '../parse_util.dart';
import 'tokens.dart';

/// Base of all HTML AST nodes.
///
/// In TypeScript `Node` is a union type
/// (`Attribute | Comment | Element | Expansion | ExpansionCase | Text | Block |
/// BlockParameter | StartTagComment`) over classes implementing `BaseNode`.
/// In Dart it is an abstract base class; [LetDeclaration] also extends it (the
/// TS parser adds it to parents via structural typing).
///
/// [sourceSpan] is mutable: the parser updates the span of elements/blocks
/// when their closing tag is found (TS mutates `sourceSpan.end` in place; Dart
/// `ParseSourceSpan` is immutable so a new span is assigned instead).
abstract class Node {
  Node(this.sourceSpan);

  ParseSourceSpan sourceSpan;

  Object? visit(Visitor visitor, Object? context);
}

/// Nodes that can contain other nodes ([Element] and [Block]).
///
/// (In TS this is the parser-local type alias `NodeContainer = Element | Block`.)
abstract interface class NodeContainer implements Node {
  String get name;
  List<Node> get children;
  ParseSourceSpan? get endSourceSpan;
  set endSourceSpan(ParseSourceSpan? value);
}

abstract class NodeWithI18n extends Node {
  NodeWithI18n(super.sourceSpan, [this.i18n]);

  // TODO(i18n): this is `I18nMeta` (from ../i18n/i18n_ast) in TS. i18n is out
  // of scope for now, so it is kept as an opaque object.
  Object? i18n;
}

class Text extends NodeWithI18n {
  Text(this.value, ParseSourceSpan sourceSpan, this.tokens, [Object? i18n])
      : super(sourceSpan, i18n);

  String value;
  List<InterpolatedTextToken> tokens;

  @override
  Object? visit(Visitor visitor, Object? context) =>
      visitor.visitText(this, context);
}

class Expansion extends NodeWithI18n {
  Expansion(this.switchValue, this.type, this.cases, ParseSourceSpan sourceSpan,
      this.switchValueSourceSpan,
      [Object? i18n])
      : super(sourceSpan, i18n);

  String switchValue;
  String type;
  List<ExpansionCase> cases;
  ParseSourceSpan switchValueSourceSpan;

  @override
  Object? visit(Visitor visitor, Object? context) =>
      visitor.visitExpansion(this, context);
}

class ExpansionCase extends Node {
  ExpansionCase(this.value, this.expression, ParseSourceSpan sourceSpan,
      this.valueSourceSpan, this.expSourceSpan)
      : super(sourceSpan);

  String value;
  List<Node> expression;
  ParseSourceSpan valueSourceSpan;
  ParseSourceSpan expSourceSpan;

  @override
  Object? visit(Visitor visitor, Object? context) =>
      visitor.visitExpansionCase(this, context);
}

class Attribute extends NodeWithI18n {
  Attribute(
    this.name,
    this.value,
    ParseSourceSpan sourceSpan,
    this.keySpan,
    this.valueSpan,
    this.valueTokens,
    Object? i18n,
  ) : super(sourceSpan, i18n);

  String name;
  String value;
  final ParseSourceSpan? keySpan;
  ParseSourceSpan? valueSpan;
  List<InterpolatedAttributeToken>? valueTokens;

  @override
  Object? visit(Visitor visitor, Object? context) =>
      visitor.visitAttribute(this, context);
}

class StartTagComment extends Node {
  StartTagComment(this.value, this.type, ParseSourceSpan sourceSpan)
      : super(sourceSpan);

  String value;

  /// Either `'single'` (`// ...`) or `'multi'` (`/* ... */`).
  String type;

  @override
  Object? visit(Visitor visitor, Object? context) =>
      visitor.visitStartTagComment(this, context);
}

class Element extends NodeWithI18n implements NodeContainer {
  Element(
    this.name,
    this.attrs,
    this.children,
    this.isSelfClosing,
    ParseSourceSpan sourceSpan,
    this.startSourceSpan,
    this.endSourceSpan,
    this.isVoid, [
    Object? i18n,
    List<StartTagComment>? comments,
  ])  : comments = comments ?? <StartTagComment>[],
        super(sourceSpan, i18n);

  @override
  String name;
  List<Attribute> attrs;
  @override
  List<Node> children;
  final bool isSelfClosing;
  ParseSourceSpan startSourceSpan;
  @override
  ParseSourceSpan? endSourceSpan;
  final bool isVoid;
  List<StartTagComment> comments;

  @override
  Object? visit(Visitor visitor, Object? context) =>
      visitor.visitElement(this, context);
}

class Comment extends Node {
  Comment(this.value, ParseSourceSpan sourceSpan) : super(sourceSpan);

  String? value;

  @override
  Object? visit(Visitor visitor, Object? context) =>
      visitor.visitComment(this, context);
}

class Block extends NodeWithI18n implements NodeContainer {
  Block(
    this.name,
    this.parameters,
    this.children,
    ParseSourceSpan sourceSpan,
    this.nameSpan,
    this.startSourceSpan, [
    this.endSourceSpan,
    Object? i18n,
  ]) : super(sourceSpan, i18n);

  @override
  String name;
  List<BlockParameter> parameters;
  @override
  List<Node> children;
  ParseSourceSpan nameSpan;
  ParseSourceSpan startSourceSpan;
  @override
  ParseSourceSpan? endSourceSpan;

  @override
  Object? visit(Visitor visitor, Object? context) =>
      visitor.visitBlock(this, context);
}

class BlockParameter extends Node {
  BlockParameter(this.expression, ParseSourceSpan sourceSpan)
      : super(sourceSpan);

  String expression;

  @override
  Object? visit(Visitor visitor, Object? context) =>
      visitor.visitBlockParameter(this, context);
}

class LetDeclaration extends Node {
  LetDeclaration(this.name, this.value, ParseSourceSpan sourceSpan,
      this.nameSpan, this.valueSpan)
      : super(sourceSpan);

  String name;
  String value;
  final ParseSourceSpan nameSpan;
  ParseSourceSpan valueSpan;

  @override
  Object? visit(Visitor visitor, Object? context) =>
      visitor.visitLetDeclaration(this, context);
}

/// HTML AST visitor.
///
/// TS declares `visit` and `visitStartTagComment` as optional members; in Dart
/// they have default implementations here (`visit` returns `null`, which
/// [visitAll] treats as "not handled"; `visitStartTagComment` returns `null`,
/// like TS does when the method is missing). Subclasses should `extend`
/// [Visitor] to inherit these defaults.
abstract class Visitor {
  // Returning a truthy value from `visit()` will prevent `visitAll()` from the call to the typed
  // method and result returned will become the result included in `visitAll()`s result array.
  Object? visit(Node node, Object? context) => null;

  Object? visitElement(Element element, Object? context);
  Object? visitAttribute(Attribute attribute, Object? context);
  Object? visitText(Text text, Object? context);
  Object? visitComment(Comment comment, Object? context);
  Object? visitExpansion(Expansion expansion, Object? context);
  Object? visitExpansionCase(ExpansionCase expansionCase, Object? context);
  Object? visitBlock(Block block, Object? context);
  Object? visitBlockParameter(BlockParameter parameter, Object? context);
  Object? visitLetDeclaration(LetDeclaration decl, Object? context);
  Object? visitStartTagComment(StartTagComment comment, Object? context) =>
      null;
}

/// JS truthiness for visitor results: `null` and `false` are falsy.
bool _truthy(Object? value) => value != null && value != false;

List<Object?> visitAll(Visitor visitor, List<Node> nodes, [Object? context]) {
  final result = <Object?>[];

  Object? visit(Node ast) {
    final r = visitor.visit(ast, context);
    return _truthy(r) ? r : ast.visit(visitor, context);
  }

  for (final ast in nodes) {
    final astResult = visit(ast);
    if (_truthy(astResult)) {
      result.add(astResult);
    }
  }
  return result;
}

class RecursiveVisitor extends Visitor {
  RecursiveVisitor();

  @override
  Object? visitElement(Element ast, Object? context) {
    _visitChildren(context, (visit) {
      visit(ast.attrs);
      visit(ast.comments);
      visit(ast.children);
    });
    return null;
  }

  @override
  Object? visitAttribute(Attribute ast, Object? context) => null;
  @override
  Object? visitStartTagComment(StartTagComment ast, Object? context) => null;
  @override
  Object? visitText(Text ast, Object? context) => null;
  @override
  Object? visitComment(Comment ast, Object? context) => null;

  @override
  Object? visitExpansion(Expansion ast, Object? context) {
    return _visitChildren(context, (visit) {
      visit(ast.cases);
    });
  }

  @override
  Object? visitExpansionCase(ExpansionCase ast, Object? context) => null;

  @override
  Object? visitBlock(Block block, Object? context) {
    _visitChildren(context, (visit) {
      visit(block.parameters);
      visit(block.children);
    });
    return null;
  }

  @override
  Object? visitBlockParameter(BlockParameter ast, Object? context) => null;

  @override
  Object? visitLetDeclaration(LetDeclaration decl, Object? context) => null;

  List<Object?> _visitChildren(
    Object? context,
    void Function(void Function(List<Node>? children) visit) cb,
  ) {
    final results = <List<Object?>>[];
    final t = this;
    void visit(List<Node>? children) {
      if (children != null) results.add(visitAll(t, children, context));
    }

    cb(visit);
    return [for (final r in results) ...r];
  }
}
