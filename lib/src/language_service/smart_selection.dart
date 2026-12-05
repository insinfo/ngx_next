// Port of angular/packages/language-service/src/smart_selection.ts: the
// nested spans (template nodes, their content, expressions) containing a
// position, innermost first.
library;

import '../compiler/expression_parser/ast.dart' as e;
import '../compiler/render3/r3_ast.dart' as t;
import 'api.dart';
import 'template_analysis.dart';
import 'template_target.dart';

List<LsRange> getSelectionRanges(ComponentAnalysis a, int position) {
  final spans = <(int, int)>[];
  void add(int start, int end) {
    if (start <= position && position <= end && end > start) spans.add((start, end));
  }

  void visitExpression(e.AST ast) {
    final node = ast is e.ASTWithSource ? ast.ast : ast;
    if (node is e.ImplicitReceiver) return;
    final s = node.sourceSpan;
    if (!(s.start <= position && position <= s.end)) return;
    add(s.start, s.end);
    walkExpressionChildren(node, visitExpression);
  }

  void visit(t.Node node) {
    final span = node.sourceSpan;
    if (position < span.start.offset || position > span.end.offset) {
      // Elements whose end tag lies beyond the start tag span still need
      // their children visited.
      final full = nodeSpanIncludingEndTag(node);
      if (position < full.start || position > full.end) return;
    }
    add(span.start.offset, span.end.offset);
    if (node case final t.BlockNode block when node is! t.IfBlock) {
      var endSpan = block.endSourceSpan;
      var useMain = false;
      if (node is t.ForLoopBlock || node is t.DeferredBlock || node is t.BoundaryBlock) {
        final main = switch (node) {
          t.ForLoopBlock(:final mainBlockSpan) => mainBlockSpan,
          t.DeferredBlock(:final mainBlockSpan) => mainBlockSpan,
          t.BoundaryBlock(:final mainBlockSpan) => mainBlockSpan,
          _ => block.sourceSpan,
        };
        add(main.start.offset, main.end.offset);
        endSpan = main;
        useMain = true;
      }
      if (endSpan != null) {
        final contentEnd = useMain ? endSpan.end.offset - 1 : endSpan.start.offset;
        add(block.startSourceSpan.end.offset, contentEnd);
      }
    } else if (node is t.Element || node is t.Template) {
      final start = node is t.Element ? node.startSourceSpan : (node as t.Template).startSourceSpan;
      final end = node is t.Element ? node.endSourceSpan : (node as t.Template).endSourceSpan;
      if (end != null && !identical(end, start)) add(start.end.offset, end.start.offset);
    }
    for (final ast in expressionsOf(node)) {
      if (attributeNodesOf(node).isEmpty || !_ownedByAttribute(node, ast)) visitExpression(ast);
    }
    for (final attr in attributeNodesOf(node)) {
      visit(attr);
    }
    for (final child in childNodesOf(node)) {
      visit(child);
    }
  }

  for (final n in a.nodes) {
    visit(n);
  }
  spans.sort((x, y) => (x.$2 - x.$1).compareTo(y.$2 - y.$1));
  final out = <LsRange>[];
  (int, int)? prev;
  for (final s in spans) {
    if (prev != null) {
      final same = s == prev;
      final contains = s.$1 <= prev.$1 && s.$2 >= prev.$2;
      if (same || !contains) continue;
    }
    out.add(a.range(s.$1, s.$2));
    prev = s;
  }
  return out;
}

bool _ownedByAttribute(t.Node node, e.AST ast) {
  for (final attr in attributeNodesOf(node)) {
    if (expressionsOf(attr).any((x) => identical(x, ast))) return true;
  }
  return false;
}
