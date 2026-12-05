// Port of angular/packages/language-service/src/inlay_hints.ts with its
// default configuration:
//  * variable types: `@for` items and aliased context variables, `@if`
//    aliases, `@let` declarations, `#refs` (`: Type` after the name);
//  * event types after the event name of non-two-way event bindings;
//  * input types after the key of property / two-way bindings to directive
//    inputs;
//  * pipe result types after the pipe (or its last argument);
//  * parameter names before call and pipe arguments (`name:`), skipped when
//    the argument text equals the parameter name.
library;

import '../compiler/expression_parser/ast.dart' as e;
import '../compiler/render3/r3_ast.dart' as t;
import 'symbols.dart';
import 'template_analysis.dart';
import 'template_target.dart';
import 'types.dart';

/// Hints in template offsets within [start, end).
List<({int offset, String label})> getTemplateInlayHints(ComponentAnalysis a, int start, int end) {
  final out = <({int offset, String label})>[];
  final types = a.types;
  bool inSpan(int p) => p >= start && p < end;
  void typeHint(int offset, DType type) {
    // `dynamic` carries no information (and is what every untyped
    // `let-x` is in ngx), so it is not shown.
    if (type.isDynamic) return;
    out.add((offset: offset, label: ': ${type.display}'));
  }

  walkTemplate(a.nodes, (n) {
    if (n is t.ForLoopBlock) {
      final item = n.item;
      if (inSpan(item.keySpan.start.offset)) typeHint(item.keySpan.end.offset, types.entityType(item));
      for (final v in n.contextVariables) {
        if (v.keySpan.start.offset == v.keySpan.end.offset || v.name == v.value) continue;
        if (inSpan(v.keySpan.start.offset)) typeHint(v.keySpan.end.offset, types.entityType(v));
      }
    }
    if (n is t.IfBlockBranch) {
      final alias = n.expressionAlias;
      if (alias != null && inSpan(alias.keySpan.start.offset)) typeHint(alias.keySpan.end.offset, types.entityType(alias));
    }
    if (n is t.LetDeclaration && inSpan(n.nameSpan.start.offset)) {
      typeHint(n.nameSpan.end.offset, types.entityType(n));
    }
    for (final attr in attributeNodesOf(n)) {
      if (attr is t.Reference && inSpan(attr.keySpan.start.offset)) {
        typeHint(attr.keySpan.end.offset, types.entityType(attr));
      } else if (attr is t.Variable && n is t.Template && inSpan(attr.keySpan.start.offset)) {
        typeHint(attr.keySpan.end.offset, types.entityType(attr));
      } else if (attr is t.BoundEvent && attr.type != e.ParsedEventType.TwoWay && inSpan(attr.keySpan.start.offset)) {
        if (!isBoundEventWithSyntheticHandler(attr)) typeHint(attr.keySpan.end.offset, types.eventType(attr));
      } else if (attr is t.BoundAttribute &&
          (attr.type == e.BindingType.Property || attr.type == e.BindingType.TwoWay) &&
          inSpan(attr.keySpan.start.offset)) {
        final symbol = types.symbolOf(attr, host: n);
        if (symbol is InputBindingSymbol && symbol.targets.isNotEmpty) {
          typeHint(attr.keySpan.end.offset, symbol.targets.first.type);
        }
        // TODO(ngx): DOM property types (Angular's `nativeProperties` hints)
        // need a typed DOM schema.
      }
    }
  });

  for (final root in allExpressions(a.nodes)) {
    walkExpression(root, (ast) {
      if (ast is e.BindingPipe && inSpan(ast.nameSpan.start)) {
        final pipe = types.pipeNamed(ast.name);
        final transform = pipe == null ? null : types.pipeTransform(pipe)?.valueType;
        if (transform is FunctionType) {
          for (var i = 0; i < ast.args.length; i++) {
            if (i + 1 >= transform.parameters.length) break;
            _paramHint(a, out, ast.args[i], transform.parameters[i + 1].name, inSpan);
          }
        }
        final position = ast.args.isNotEmpty ? ast.args.last.sourceSpan.end : ast.nameSpan.end;
        typeHint(position, types.pipeResultType(ast));
      }
      if (ast is e.Call || ast is e.SafeCall) {
        final receiver = ast is e.Call ? ast.receiver : (ast as e.SafeCall).receiver;
        final args = ast is e.Call ? ast.args : (ast as e.SafeCall).args;
        final fn = types.calleeType(receiver, args);
        if (fn == null) return;
        final positional = [for (final p in fn.parameters) if (!p.isNamed) p];
        for (var i = 0; i < args.length && i < positional.length; i++) {
          _paramHint(a, out, args[i], positional[i].name, inSpan);
        }
      }
    });
  }
  out.sort((x, y) => x.offset.compareTo(y.offset));
  return out;
}

void _paramHint(ComponentAnalysis a, List<({int offset, String label})> out, e.AST arg, String name,
    bool Function(int) inSpan) {
  final s = arg.sourceSpan;
  if (!inSpan(s.start) || name.isEmpty) return;
  final text = a.templateText.substring(s.start, s.end).trim();
  if (text == name) return;
  out.add((offset: s.start, label: '$name:'));
}
