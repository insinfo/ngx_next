// Traversal of the template and expression trees, for the checks of the
// compiler and the language service.
import '../expression_parser/ast.dart' as e;
import 'r3_ast.dart' as t;

/// An event binding without a value (`(event)`) parses to a synthetic
/// `'ERROR'` literal handler, unsuitable for analysis.
bool isBoundEventWithSyntheticHandler(t.BoundEvent event) {
  var handler = event.handler;
  if (handler is e.ASTWithSource) handler = handler.ast;
  return handler is e.LiteralPrimitive && handler.value == 'ERROR';
}

/// Pre-order walk of all template nodes (including block bodies and the
/// nodes of `@defer` sub-blocks).
void walkTemplate(List<t.Node> nodes, void Function(t.Node node) visit) {
  for (final n in nodes) {
    visit(n);
    walkTemplate(childNodesOf(n), visit);
  }
}

/// Direct child nodes of [n] (attributes excluded).
List<t.Node> childNodesOf(t.Node n) => switch (n) {
      t.Element(:final children) => children,
      t.Template(:final children) => children,
      t.Content(:final children) => children,
      t.IfBlock(:final branches) => branches,
      t.IfBlockBranch(:final children) => children,
      t.SwitchBlock(:final groups) => groups,
      t.SwitchBlockCaseGroup(:final children) => children,
      t.ForLoopBlock(:final children, :final empty) => [...children, if (empty != null) empty],
      t.ForLoopBlockEmpty(:final children) => children,
      t.DeferredBlock(:final children, :final placeholder, :final loading, :final error) => [
          ...children,
          if (placeholder != null) placeholder,
          if (loading != null) loading,
          if (error != null) error,
        ],
      t.DeferredBlockPlaceholder(:final children) => children,
      t.DeferredBlockLoading(:final children) => children,
      t.DeferredBlockError(:final children) => children,
      t.ContentBlock(:final children) => children,
      t.BoundaryBlock(:final children, :final errorBlocks) => [...children, ...errorBlocks],
      t.BoundaryErrorBlock(:final children) => children,
      _ => const [],
    };

/// Attribute-like nodes of an element or template (attributes, bindings,
/// events, references, variables, template attributes).
List<t.Node> attributeNodesOf(t.Node n) => switch (n) {
      t.Element() => [...n.attributes, ...n.inputs, ...n.outputs, ...n.references],
      t.Template() => [
          ...n.templateAttrs,
          ...n.attributes,
          ...n.inputs,
          ...n.outputs,
          ...n.references,
          ...n.variables,
        ],
      t.Content() => n.attributes,
      _ => const [],
    };

/// Deferred triggers of a `@defer` block (main, prefetch and hydrate).
List<t.DeferredTrigger> deferredTriggersOf(t.DeferredBlock block) => [
      ...block.triggers.values,
      ...block.prefetchTriggers.values,
      ...block.hydrateTriggers.values,
    ];

/// Expressions owned directly by [n] (not by its children), including
/// those of its attribute nodes.
List<e.AST> expressionsOf(t.Node n) {
  final out = <e.AST>[];
  switch (n) {
    case t.BoundText():
      out.add(n.value);
    case t.BoundAttribute():
      out.add(n.value);
    case t.BoundEvent():
      if (!isBoundEventWithSyntheticHandler(n)) out.add(n.handler);
    case t.LetDeclaration():
      out.add(n.value);
    case t.IfBlockBranch():
      if (n.expression case final x?) out.add(x);
    case t.ForLoopBlock():
      out.add(n.expression);
      if (n.trackBy case final x?) out.add(x);
    case t.SwitchBlock():
      out.add(n.expression);
    case t.SwitchBlockCaseGroup():
      for (final c in n.cases) {
        if (c.expression case final x?) out.add(x);
      }
    case t.DeferredBlock():
      for (final trigger in deferredTriggersOf(n)) {
        if (trigger is t.BoundDeferredTrigger) out.add(trigger.value);
      }
    case t.BoundaryErrorBlock():
      if (n.expression case final x?) out.add(x);
    default:
      break;
  }
  for (final a in attributeNodesOf(n)) {
    out.addAll(expressionsOf(a));
  }
  return out;
}

/// Pre-order walk of every sub-expression of [root] (sources unwrapped).
void walkExpression(e.AST root, void Function(e.AST ast) visit) {
  _ExpressionWalker(visit).visit(root);
}

class _ExpressionWalker extends e.RecursiveAstVisitor {
  _ExpressionWalker(this.onNode);
  final void Function(e.AST ast) onNode;

  @override
  dynamic visit(e.AST ast, [dynamic context]) {
    var node = ast;
    if (node is e.ASTWithSource) node = node.ast;
    onNode(node);
    node.visit(this, context);
  }
}

/// Every expression of the template [nodes] (each root expression once).
List<e.AST> allExpressions(List<t.Node> nodes) {
  final out = <e.AST>[];
  walkTemplate(nodes, (n) => out.addAll(expressionsOf(n)));
  return out;
}
