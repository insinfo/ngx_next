// Ported from angular/packages/compiler/src/combined_visitor.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * Lives under render3/ because it depends on the R3 AST.
// * `visit` accepts either an expression `AST` or an R3 `t.Node` (TS: `AST | t.Node`). It also
//   implements [t.VisitorWithVisit], so `t.r3VisitAll` dispatches through it, like in TS.

import '../expression_parser/ast.dart' show AST, ASTWithSource, RecursiveAstVisitor;
import 'r3_ast.dart' as t;

/// Visitor that traverses all template and expression AST nodes in a template.
/// Useful for cases where every single node needs to be visited.
class CombinedRecursiveAstVisitor extends RecursiveAstVisitor
    implements t.RecursiveVisitor, t.VisitorWithVisit {
  @override
  dynamic visit(Object node, [dynamic context]) {
    if (node is ASTWithSource) {
      visit(node.ast);
    } else if (node is AST) {
      node.visit(this);
    } else {
      (node as t.Node).visit<void>(this);
    }
  }

  @override
  void visitElement(t.Element element) {
    visitAllTemplateNodes(element.attributes);
    visitAllTemplateNodes(element.inputs);
    visitAllTemplateNodes(element.outputs);
    visitAllTemplateNodes(element.references);
    visitAllTemplateNodes(element.children);
  }

  @override
  void visitTemplate(t.Template template) {
    visitAllTemplateNodes(template.attributes);
    visitAllTemplateNodes(template.inputs);
    visitAllTemplateNodes(template.outputs);
    visitAllTemplateNodes(template.templateAttrs);
    visitAllTemplateNodes(template.variables);
    visitAllTemplateNodes(template.references);
    visitAllTemplateNodes(template.children);
  }

  @override
  void visitContent(t.Content content) {
    visitAllTemplateNodes(content.children);
  }

  @override
  void visitContentBlock(t.ContentBlock block) {
    visitAllTemplateNodes(block.children);
  }

  @override
  void visitBoundAttribute(t.BoundAttribute attribute) {
    visit(attribute.value);
  }

  @override
  void visitBoundEvent(t.BoundEvent attribute) {
    visit(attribute.handler);
  }

  @override
  void visitBoundText(t.BoundText text) {
    visit(text.value);
  }

  @override
  void visitIcu(t.Icu icu) {
    for (final key in icu.vars.keys) {
      visit(icu.vars[key]!);
    }
    for (final key in icu.placeholders.keys) {
      visit(icu.placeholders[key]!);
    }
  }

  @override
  void visitDeferredBlock(t.DeferredBlock deferred) {
    deferred.visitAll(this);
  }

  @override
  void visitDeferredTrigger(t.DeferredTrigger trigger) {
    if (trigger is t.BoundDeferredTrigger) {
      visit(trigger.value);
    } else if (trigger is t.ViewportDeferredTrigger && trigger.options != null) {
      visit(trigger.options!);
    }
  }

  @override
  void visitDeferredBlockPlaceholder(t.DeferredBlockPlaceholder block) {
    visitAllTemplateNodes(block.children);
  }

  @override
  void visitDeferredBlockError(t.DeferredBlockError block) {
    visitAllTemplateNodes(block.children);
  }

  @override
  void visitDeferredBlockLoading(t.DeferredBlockLoading block) {
    visitAllTemplateNodes(block.children);
  }

  @override
  void visitSwitchBlock(t.SwitchBlock block) {
    visit(block.expression);
    visitAllTemplateNodes(block.groups);
    block.exhaustiveCheck?.visit<void>(this);
  }

  @override
  void visitSwitchBlockCase(t.SwitchBlockCase block) {
    if (block.expression != null) visit(block.expression!);
  }

  @override
  void visitSwitchBlockCaseGroup(t.SwitchBlockCaseGroup block) {
    visitAllTemplateNodes(block.cases);
    visitAllTemplateNodes(block.children);
  }

  @override
  void visitSwitchExhaustiveCheck(t.SwitchExhaustiveCheck block) {}

  @override
  void visitForLoopBlock(t.ForLoopBlock block) {
    block.item.visit<void>(this);
    visitAllTemplateNodes(block.contextVariables);
    visit(block.expression);
    visitAllTemplateNodes(block.children);
    block.empty?.visit<void>(this);
  }

  @override
  void visitForLoopBlockEmpty(t.ForLoopBlockEmpty block) {
    visitAllTemplateNodes(block.children);
  }

  @override
  void visitIfBlock(t.IfBlock block) {
    visitAllTemplateNodes(block.branches);
  }

  @override
  void visitIfBlockBranch(t.IfBlockBranch block) {
    if (block.expression != null) visit(block.expression!);
    block.expressionAlias?.visit<void>(this);
    visitAllTemplateNodes(block.children);
  }

  @override
  void visitBoundaryBlock(t.BoundaryBlock block) {
    visitAllTemplateNodes(block.children);
    visitAllTemplateNodes(block.errorBlocks);
  }

  @override
  void visitBoundaryErrorBlock(t.BoundaryErrorBlock block) {
    visitAllTemplateNodes(block.contextVariables);
    if (block.expression != null) visit(block.expression!);
    visitAllTemplateNodes(block.children);
  }

  @override
  void visitLetDeclaration(t.LetDeclaration decl) {
    visit(decl.value);
  }

  @override
  void visitVariable(t.Variable variable) {}
  @override
  void visitReference(t.Reference reference) {}
  @override
  void visitTextAttribute(t.TextAttribute attribute) {}
  @override
  void visitText(t.Text text) {}
  @override
  void visitUnknownBlock(t.UnknownBlock block) {}

  void visitAllTemplateNodes(List<t.Node> nodes) {
    for (final node in nodes) {
      visit(node);
    }
  }
}
