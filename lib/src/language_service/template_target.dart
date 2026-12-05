// Port of angular/packages/language-service/src/template_target.ts and the
// span helpers of src/utils/index.ts.
//
// Finds the template or expression node at a position (in template offsets)
// together with its contextual disambiguation (tag name vs. body, attribute
// key vs. value, two-way binding pair, call argument list).
library;

import '../compiler/expression_parser/ast.dart' as e;
import '../compiler/parse_util.dart';
import '../compiler/render3/r3_ast.dart' as t;

// ---------------------------------------------------------------------------
// utils/index.ts
// ---------------------------------------------------------------------------

/// Inclusive containment, so that `¦start` and `end¦` both match.
bool isWithin(int position, Object span) {
  int start, end;
  if (span is ParseSourceSpan) {
    start = span.start.offset;
    end = span.end.offset;
  } else if (span is e.AbsoluteSourceSpan) {
    start = span.start;
    end = span.end;
  } else if (span is ({int start, int end})) {
    start = span.start;
    end = span.end;
  } else {
    return false;
  }
  return start <= position && position <= end;
}

/// Key span of nodes that have key/value spans (attributes, bindings,
/// events, references, variables).
ParseSourceSpan? keySpanOf(Object node) => switch (node) {
      t.TextAttribute(:final keySpan) => keySpan,
      t.BoundAttribute(:final keySpan) => keySpan,
      t.BoundEvent(:final keySpan) => keySpan,
      t.Reference(:final keySpan) => keySpan,
      t.Variable(:final keySpan) => keySpan,
      _ => null,
    };

ParseSourceSpan? valueSpanOf(Object node) => switch (node) {
      t.TextAttribute(:final valueSpan) => valueSpan,
      t.BoundAttribute(:final valueSpan) => valueSpan,
      t.BoundEvent(:final handlerSpan) => handlerSpan,
      t.Reference(:final valueSpan) => valueSpan,
      t.Variable(:final valueSpan) => valueSpan,
      _ => null,
    };

bool isTemplateNodeWithKeyAndValue(Object node) =>
    node is t.TextAttribute || node is t.BoundAttribute || node is t.BoundEvent || node is t.Reference || node is t.Variable;

bool isWithinKeyValue(int position, Object node) {
  final key = keySpanOf(node);
  final value = valueSpanOf(node);
  return (key != null && isWithin(position, key)) || (value != null && isWithin(position, value));
}

/// The span to report for a node: the key of attributes, the name of
/// property reads and pipes, else the source span (Angular's
/// `getTextSpanOfNode`).
({int start, int end}) textSpanOfNode(Object node) {
  if (isTemplateNodeWithKeyAndValue(node)) {
    final k = keySpanOf(node);
    if (k != null) return (start: k.start.offset, end: k.end.offset);
  }
  if (node is e.BindingPipe) return (start: node.nameSpan.start, end: node.nameSpan.end);
  if (node is e.PropertyRead) return (start: node.nameSpan.start, end: node.nameSpan.end);
  if (node is e.SafePropertyRead) return (start: node.nameSpan.start, end: node.nameSpan.end);
  if (node is e.AST) return (start: node.sourceSpan.start, end: node.sourceSpan.end);
  if (node is t.Node) return (start: node.sourceSpan.start.offset, end: node.sourceSpan.end.offset);
  throw ArgumentError.value(node);
}

/// An event binding without a value (`(event)`) parses to a synthetic
/// `'ERROR'` literal handler, unsuitable for analysis.
bool isBoundEventWithSyntheticHandler(t.BoundEvent event) {
  var handler = event.handler;
  if (handler is e.ASTWithSource) handler = handler.ast;
  return handler is e.LiteralPrimitive && handler.value == 'ERROR';
}

bool isDollarEvent(Object n) => n is e.PropertyRead && n.name == r'$event' && n.receiver is e.ImplicitReceiver;

e.AST unwrapSource(e.AST ast) => ast is e.ASTWithSource ? ast.ast : ast;

// ---------------------------------------------------------------------------
// template_target.ts
// ---------------------------------------------------------------------------

enum TargetNodeKind {
  rawExpression,
  callExpressionInArgContext,
  rawTemplateNode,
  elementInTagContext,
  elementInBodyContext,
  attributeInKeyContext,
  attributeInValueContext,
  twoWayBindingContext,
}

/// The node(s) targeted at a position with their context.
class TargetContext {
  TargetContext(this.kind, this.node, {this.parents = const [], this.nodes = const []});

  final TargetNodeKind kind;

  /// The targeted node (`t.Node` or `e.AST`). For two-way bindings, the
  /// bound attribute (also `nodes[0]`).
  final Object node;

  /// Expression ancestors (outermost first) for [TargetNodeKind.rawExpression].
  final List<e.AST> parents;

  /// For two-way bindings: `[BoundAttribute, BoundEvent]`.
  final List<Object> nodes;
}

class TemplateTarget {
  TemplateTarget(this.position, this.context, this.template, this.parent);

  final int position;
  final TargetContext context;

  /// The `t.Template` containing the node, or null in the root template.
  final t.Template? template;

  /// The immediate parent of the targeted node.
  final Object? parent;
}

final Object _outsideKeyValueMarker = Object();

/// Returns the template or expression node most accurately representing the
/// node at [position] (Angular's `getTargetAtPosition`).
TemplateTarget? getTargetAtPosition(List<t.Node> template, int position) {
  final path = _TemplateTargetVisitor.pathAt(template, position);
  if (path.isEmpty) return null;
  final candidate = path.last;

  t.Template? context;
  for (var i = path.length - 2; i >= 0; i--) {
    final node = path[i];
    if (node is t.Template) {
      context = node;
      break;
    }
  }

  TargetContext nodeInContext;
  if ((candidate is e.Call && isWithin(position, candidate.argumentSpan)) ||
      (candidate is e.SafeCall && isWithin(position, candidate.argumentSpan))) {
    nodeInContext = TargetContext(TargetNodeKind.callExpressionInArgContext, candidate);
  } else if (candidate is e.AST) {
    final parents = [for (final v in path) if (v is e.AST) v]..removeLast();
    nodeInContext = TargetContext(TargetNodeKind.rawExpression, candidate, parents: parents);
  } else if (candidate is t.Element) {
    nodeInContext = TargetContext(
        _isWithinTagBody(position, candidate) ? TargetNodeKind.elementInBodyContext : TargetNodeKind.elementInTagContext,
        candidate);
  } else if ((candidate is t.BoundAttribute || candidate is t.BoundEvent || candidate is t.TextAttribute) &&
      keySpanOf(candidate) != null) {
    final previous = path.length >= 2 ? path[path.length - 2] : null;
    if (candidate is t.BoundEvent && previous is t.BoundAttribute && candidate.name == '${previous.name}Change') {
      nodeInContext =
          TargetContext(TargetNodeKind.twoWayBindingContext, previous, nodes: [previous, candidate]);
    } else if (isWithin(position, keySpanOf(candidate)!)) {
      nodeInContext = TargetContext(TargetNodeKind.attributeInKeyContext, candidate);
    } else {
      nodeInContext = TargetContext(TargetNodeKind.attributeInValueContext, candidate);
    }
  } else {
    nodeInContext = TargetContext(TargetNodeKind.rawTemplateNode, candidate);
  }

  Object? parent;
  if (nodeInContext.kind == TargetNodeKind.twoWayBindingContext && path.length >= 3) {
    parent = path[path.length - 3];
  } else if (path.length >= 2) {
    parent = path[path.length - 2];
  }
  return TemplateTarget(position, nodeInContext, context, parent);
}

class _TemplateTargetVisitor implements t.Visitor<void>, t.VisitorWithVisit {
  _TemplateTargetVisitor(this.position);

  final int position;
  final List<Object> path = [];

  static List<Object> pathAt(List<t.Node> template, int position) {
    final visitor = _TemplateTargetVisitor(position);
    visitor.visitAll(template);
    final path = visitor.path;
    final strictPath = [for (final v in path) if (!identical(v, _outsideKeyValueMarker)) v];
    final candidate = strictPath.isEmpty ? null : strictPath.last;
    final matchedSourceSpanButNotKv = path.any((v) => identical(v, _outsideKeyValueMarker));
    if (matchedSourceSpanButNotKv && (candidate is t.Template || candidate is t.Element)) {
      // Within an element's attribute source span but outside its key and
      // value spans: no result rather than a wrong element.
      return const [];
    }
    return strictPath;
  }

  @override
  Object? visit(t.Node? node) {
    if (node == null || !_isWithinNode(position, node)) return null;
    final last = path.isEmpty ? null : path.last;
    final lastKey = last == null ? null : keySpanOf(last);
    final nodeKey = keySpanOf(node);
    final withinKeySpanOfLastNode = lastKey != null && isWithin(position, lastKey);
    final withinKeySpanOfCurrentNode = nodeKey != null && isWithin(position, nodeKey);
    if (withinKeySpanOfLastNode && !withinKeySpanOfCurrentNode) return null;
    if (last is t.UnknownBlock && isWithin(position, last.nameSpan)) return null;

    if (isTemplateNodeWithKeyAndValue(node) && !isWithinKeyValue(position, node)) {
      path.add(_outsideKeyValueMarker);
    } else {
      path.add(node);
      node.visit(this);
    }
    return null;
  }

  void visitAll(List<t.Node> nodes) {
    for (final n in nodes) {
      visit(n);
    }
  }

  @override
  void visitElement(t.Element element) => _visitDirectiveHost(element);

  @override
  void visitTemplate(t.Template template) => _visitDirectiveHost(template);

  void _visitDirectiveHost(t.Node node) {
    final isTemplate = node is t.Template;
    final attributes = node is t.Element ? node.attributes : (node as t.Template).attributes;
    final inputs = node is t.Element ? node.inputs : (node as t.Template).inputs;
    final outputs = node is t.Element ? node.outputs : (node as t.Template).outputs;
    final references = node is t.Element ? node.references : (node as t.Template).references;
    final children = node is t.Element ? node.children : (node as t.Template).children;
    visitAll(attributes);
    visitAll(inputs);
    if (!identical(path.last, node) && path.last is! t.BoundAttribute) return;
    visitAll(outputs);
    if (isTemplate) visitAll(node.templateAttrs);
    visitAll(references);
    if (isTemplate) visitAll(node.variables);
    if (!identical(path.last, node)) return;
    visitAll(children);
  }

  @override
  void visitContent(t.Content content) {
    visitAll(content.attributes);
    visitAll(content.children);
  }

  @override
  void visitContentBlock(t.ContentBlock block) => visitAll(block.children);

  @override
  void visitVariable(t.Variable variable) {}

  @override
  void visitReference(t.Reference reference) {}

  @override
  void visitTextAttribute(t.TextAttribute attribute) {}

  @override
  void visitBoundAttribute(t.BoundAttribute attribute) {
    if (attribute.valueSpan != null) _visitBinding(attribute.value);
  }

  @override
  void visitBoundEvent(t.BoundEvent event) {
    if (!isBoundEventWithSyntheticHandler(event)) _visitBinding(event.handler);
  }

  @override
  void visitText(t.Text text) {}

  @override
  void visitBoundText(t.BoundText text) => _visitBinding(text.value);

  @override
  void visitIcu(t.Icu icu) {
    for (final v in icu.vars.values) {
      visit(v);
    }
    for (final p in icu.placeholders.values) {
      visit(p);
    }
  }

  @override
  void visitDeferredBlock(t.DeferredBlock deferred) => deferred.visitAll(this);

  @override
  void visitDeferredBlockPlaceholder(t.DeferredBlockPlaceholder block) => visitAll(block.children);

  @override
  void visitDeferredBlockError(t.DeferredBlockError block) => visitAll(block.children);

  @override
  void visitDeferredBlockLoading(t.DeferredBlockLoading block) => visitAll(block.children);

  @override
  void visitDeferredTrigger(t.DeferredTrigger trigger) {
    if (trigger is t.BoundDeferredTrigger) {
      _visitBinding(trigger.value);
    } else if (trigger is t.ViewportDeferredTrigger && trigger.options != null) {
      _visitBinding(trigger.options!);
    }
  }

  @override
  void visitSwitchBlock(t.SwitchBlock block) {
    _visitBinding(block.expression);
    visitAll(block.groups);
    visitAll(block.unknownBlocks);
    visit(block.exhaustiveCheck);
  }

  @override
  void visitSwitchBlockCase(t.SwitchBlockCase block) {
    final expr = block.expression;
    if (expr != null) _visitBinding(expr);
  }

  @override
  void visitSwitchBlockCaseGroup(t.SwitchBlockCaseGroup block) {
    visitAll(block.cases);
    visitAll(block.children);
  }

  @override
  void visitSwitchExhaustiveCheck(t.SwitchExhaustiveCheck block) {
    final expr = block.expression;
    if (expr != null) _visitBinding(expr);
  }

  @override
  void visitForLoopBlock(t.ForLoopBlock block) {
    visit(block.item);
    visitAll(block.contextVariables);
    _visitBinding(block.expression);
    final track = block.trackBy;
    if (track != null) _visitBinding(track);
    visitAll(block.children);
    visit(block.empty);
  }

  @override
  void visitForLoopBlockEmpty(t.ForLoopBlockEmpty block) => visitAll(block.children);

  @override
  void visitIfBlock(t.IfBlock block) => visitAll(block.branches);

  @override
  void visitIfBlockBranch(t.IfBlockBranch block) {
    final expr = block.expression;
    if (expr != null) _visitBinding(expr);
    visit(block.expressionAlias);
    visitAll(block.children);
  }

  @override
  void visitBoundaryBlock(t.BoundaryBlock block) {
    visitAll(block.children);
    visitAll(block.errorBlocks);
  }

  @override
  void visitBoundaryErrorBlock(t.BoundaryErrorBlock block) {
    visitAll(block.contextVariables);
    final expr = block.expression;
    if (expr != null) _visitBinding(expr);
    visitAll(block.children);
  }

  @override
  void visitUnknownBlock(t.UnknownBlock block) {}

  @override
  void visitLetDeclaration(t.LetDeclaration decl) => _visitBinding(decl.value);

  void _visitBinding(e.AST expression) => _ExpressionVisitor(position).visit(expression, path);
}

class _ExpressionVisitor extends e.RecursiveAstVisitor {
  _ExpressionVisitor(this.position);
  final int position;

  @override
  dynamic visit(e.AST ast, [dynamic context]) {
    var node = ast;
    if (node is e.ASTWithSource) node = node.ast;
    if (isWithin(position, node.sourceSpan) && node is! e.ImplicitReceiver && node is! e.ThisReceiver) {
      (context as List<Object>).add(node);
      node.visit(this, context);
    }
  }
}

({int start, int end}) _spanIncludingEndTag(t.Node ast) {
  var start = ast.sourceSpan.start.offset;
  var end = ast.sourceSpan.end.offset;
  if (ast is t.Element || ast is t.Template) {
    final endSpan = ast is t.Element ? ast.endSourceSpan : (ast as t.Template).endSourceSpan;
    final children = ast is t.Element ? ast.children : (ast as t.Template).children;
    if (endSpan != null) {
      end = endSpan.end.offset;
    } else if (children.isNotEmpty) {
      end = _spanIncludingEndTag(children.last).end;
    }
  }
  return (start: start, end: end);
}

bool _isWithinNode(int position, t.Node node) {
  if (node is t.HostElement) {
    return node.bindings.any((b) => isWithin(position, b.sourceSpan)) ||
        node.listeners.any((l) => isWithin(position, l.sourceSpan));
  }
  return isWithin(position, _spanIncludingEndTag(node));
}

bool _isWithinTagBody(int position, t.Element node) {
  final tagEndPos = node.sourceSpan.start.offset + 1 + node.name.length;
  return position > tagEndPos;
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

/// Whether [n] introduces a template scope (the binder's `ScopedNode`s).
bool isScopedNode(t.Node n) =>
    n is t.Template ||
    n is t.IfBlockBranch ||
    n is t.ForLoopBlock ||
    n is t.ForLoopBlockEmpty ||
    n is t.SwitchBlockCaseGroup ||
    n is t.DeferredBlock ||
    n is t.DeferredBlockPlaceholder ||
    n is t.DeferredBlockLoading ||
    n is t.DeferredBlockError ||
    n is t.ContentBlock ||
    n is t.BoundaryBlock ||
    n is t.BoundaryErrorBlock ||
    n is t.Content;

/// The innermost scoped node containing [position] (null for the root
/// scope).
t.Node? scopeNodeAt(List<t.Node> nodes, int position) {
  t.Node? found;
  void visit(List<t.Node> list) {
    for (final n in list) {
      final span = _spanIncludingEndTag(n);
      if (position < span.start || position > span.end) continue;
      if (isScopedNode(n)) found = n;
      visit(childNodesOf(n));
      return;
    }
  }

  visit(nodes);
  return found;
}

/// Span of [n] including the end tag of elements whose end tag is implied.
({int start, int end}) nodeSpanIncludingEndTag(t.Node n) => _spanIncludingEndTag(n);

/// Calls [onChild] for each direct sub-expression of [ast].
void walkExpressionChildren(e.AST ast, void Function(e.AST child) onChild) {
  final node = ast is e.ASTWithSource ? ast.ast : ast;
  node.visit(_ChildCollector(onChild));
}

class _ChildCollector extends e.RecursiveAstVisitor {
  _ChildCollector(this.onChild);
  final void Function(e.AST child) onChild;

  @override
  dynamic visit(e.AST ast, [dynamic context]) {
    onChild(ast is e.ASTWithSource ? ast.ast : ast);
  }
}
