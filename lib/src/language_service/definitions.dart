// Port of angular/packages/language-service/src/definitions.ts.
//
// Definitions of template symbols point into the Dart sources of the
// component, directives and pipes (or to the declaring template node for
// template locals); type definitions point at the class of the symbol's
// type. In `.dart` files, the `templateUrl`/`styleUrls` strings of a
// component jump to the resource files.
library;

import '../compiler/dart_scanner/dart_scanner.dart';
import '../compiler/expression_parser/ast.dart' as e;
import '../compiler/ngx/metadata.dart';
import '../compiler/ngx/program.dart';
import '../compiler/render3/r3_ast.dart' as t;
import '../compiler/render3/t2_api.dart' as t2;
import 'api.dart';
import 'ls_utils.dart';
import 'project.dart';
import 'symbols.dart';
import 'template_analysis.dart';
import 'template_target.dart';
import 'types.dart';

/// Location of [offset, end) in the source of [lib].
LsLocation dartLocation(LsProject project, LibraryNode lib, int offset, int end) {
  final path = normalizePath(lib.path);
  return LsLocation(path, project.lineIndex(path).rangeOf(offset, end));
}

LsLocation classDefinition(LsProject project, ClassElement c) {
  final loc = classLocation(project.types, c);
  return dartLocation(project, loc.library, loc.offset, loc.end);
}

LsLocation memberDefinition(LsProject project, MemberElement m) {
  final loc = memberLocation(project.types, m);
  return dartLocation(project, loc.library, loc.offset, loc.end);
}

LsLocation directiveDefinition(LsProject project, ClassMeta meta) {
  final ts = project.types;
  return classDefinition(project, ts.classElement(meta.library, meta.classInfo));
}

/// Go-to-definition at template offset [position].
List<LsLocation> getTemplateDefinitions(ComponentAnalysis a, int position) {
  final target = getTargetAtPosition(a.nodes, position);
  if (target == null) return const [];
  final ctx = target.context;
  final nodes = ctx.kind == TargetNodeKind.twoWayBindingContext ? ctx.nodes : [ctx.node];
  final out = <LsLocation>[];
  for (final node in nodes) {
    out.addAll(_definitionsOfNode(a, node, target, typeDefinition: false));
  }
  return _unique(out);
}

/// Go-to-type-definition at template offset [position].
List<LsLocation> getTemplateTypeDefinitions(ComponentAnalysis a, int position) {
  final target = getTargetAtPosition(a.nodes, position);
  if (target == null) return const [];
  final ctx = target.context;
  final nodes = ctx.kind == TargetNodeKind.twoWayBindingContext ? ctx.nodes : [ctx.node];
  final out = <LsLocation>[];
  for (final node in nodes) {
    out.addAll(_definitionsOfNode(a, node, target, typeDefinition: true));
  }
  return _unique(out);
}

List<LsLocation> _unique(List<LsLocation> list) {
  final seen = <LsLocation>{};
  return [for (final l in list) if (seen.add(l)) l];
}

List<LsLocation> _definitionsOfNode(ComponentAnalysis a, Object node, TemplateTarget target,
    {required bool typeDefinition}) {
  final project = a.project;
  final parent = target.parent;
  final host = parent is t.Element || parent is t.Template ? parent as t.Node : null;
  // `$any(x)` has no definition.
  if (node is e.PropertyRead && node.name == r'$any' && parent is e.Call) return const [];
  final symbol = a.types.symbolOf(node, host: host);
  if (symbol == null) return const [];
  if (typeDefinition) return _typeDefinitions(a, symbol);
  switch (symbol) {
    case ReferenceSymbol():
      if (symbol.usage != null) {
        final k = symbol.reference.keySpan;
        return [a.location(k.start.offset, k.end.offset)];
      }
      // At the declaration: the referenced directive (or nothing for DOM).
      final target = symbol.target;
      if (target is t2.DirectiveReferenceTarget) {
        final d = target.directive;
        if (d is ScopeDirective) return [directiveDefinition(project, d.meta)];
      }
      final type = symbol.type;
      if (type is InterfaceType && target is! t.Element && target is! t.Template) {
        return [classDefinition(project, type.element)];
      }
      return const [];
    case VariableSymbol():
      final v = symbol.variable;
      if (symbol.usage == null) {
        // At the declaration: the property of the template context it reads.
        final member = a.types.templateVariableMember(v);
        if (member != null) return [memberDefinition(project, member)];
        if (isWithin(target.position, v.keySpan)) return const [];
      }
      return [a.location(v.keySpan.start.offset, v.keySpan.end.offset)];
    case LetSymbol():
      final n = symbol.declaration.nameSpan;
      return [a.location(n.start.offset, n.end.offset)];
    case ElementSymbol():
      final matches = directiveMatchesForElementTag(symbol.element, symbol.directives, (d) => d.selector);
      return [for (final d in matches) directiveDefinition(project, d.meta)];
    case TemplateNodeSymbol():
      final matches = directiveMatchesForElementTag(symbol.template, symbol.directives, (d) => d.selector);
      return [for (final d in matches) directiveDefinition(project, d.meta)];
    case DirectiveSymbol():
      return [directiveDefinition(project, symbol.directive.meta)];
    case DomBindingSymbol():
      final n = symbol.binding;
      final name = switch (n) {
        t.TextAttribute(:final name) => name,
        t.BoundAttribute(:final name) => name,
        _ => null,
      };
      if (name == null) return const [];
      final matches = directiveMatchesForAttribute(name, symbol.host, a.types.directivesOfHost(symbol.host), (d) => d.selector);
      return [for (final d in matches) directiveDefinition(project, d.meta)];
    case InputBindingSymbol():
      return [
        for (final b in symbol.targets)
          if (b.member case final m?) memberDefinition(project, m),
      ];
    case OutputBindingSymbol():
      return [
        for (final b in symbol.targets)
          if (b.member case final m?) memberDefinition(project, m),
      ];
    case PipeSymbol():
      final transform = symbol.transform;
      if (transform != null) return [memberDefinition(project, transform)];
      final pipe = symbol.pipe;
      return pipe == null ? const [] : [directiveDefinition(project, pipe.meta)];
    case MemberSymbol():
      return [memberDefinition(project, symbol.member)];
    case ExpressionSymbol():
      return const [];
  }
}

List<LsLocation> _typeDefinitions(ComponentAnalysis a, TemplateSymbol symbol) {
  final project = a.project;
  DType? type;
  switch (symbol) {
    case ReferenceSymbol():
      type = symbol.type;
    case VariableSymbol():
      type = symbol.type;
    case LetSymbol():
      type = symbol.type;
    case MemberSymbol():
      type = symbol.type;
    case ExpressionSymbol():
      type = symbol.type;
    case PipeSymbol():
      type = symbol.type;
    case InputBindingSymbol():
      return [
        for (final b in symbol.targets)
          if (_typeClass(b.type) case final c?) classDefinition(project, c),
      ];
    case OutputBindingSymbol():
      return [
        for (final b in symbol.targets)
          if (_typeClass(b.type) case final c?) classDefinition(project, c),
      ];
    case ElementSymbol():
      final matches = directiveMatchesForElementTag(symbol.element, symbol.directives, (d) => d.selector);
      if (matches.isNotEmpty) return [for (final d in matches) directiveDefinition(project, d.meta)];
      type = a.types.elementHandleType;
    case TemplateNodeSymbol():
      type = a.types.templateRefType;
    case DirectiveSymbol():
      return [directiveDefinition(project, symbol.directive.meta)];
    case DomBindingSymbol():
      return const [];
  }
  final c = _typeClass(type);
  return c == null ? const [] : [classDefinition(project, c)];
}

ClassElement? _typeClass(DType type) {
  if (type is InterfaceType) return type.element;
  return null;
}

/// Definitions for positions in a `.dart` file outside templates: the
/// `templateUrl` / `styleUrls` / `styleUrl` strings of components (Angular's
/// `getDefinitionForExpressionAtPosition` on resource URLs).
List<LsLocation> getDartResourceDefinitions(LsProject project, String path, int offset) {
  for (final c in project.componentsInDartFile(path)) {
    final ann = componentAnnotation(c);
    final args = ann?.arguments;
    if (args == null) continue;
    final candidates = <StringLiteral>[];
    for (final key in const ['templateUrl', 'styleUrl']) {
      final v = args.named[key];
      if (v is StringLiteral) candidates.add(v);
    }
    final styleUrls = args.named['styleUrls'];
    if (styleUrls is ListLiteral) {
      for (final el in styleUrls.elements) {
        if (el is StringLiteral) candidates.add(el);
      }
    }
    for (final lit in candidates) {
      if (offset < lit.offset || offset > lit.end) continue;
      final target = project.resourcePath(c, lit.value);
      if (target == null || project.readText(target) == null) return const [];
      return [LsLocation(target, const LsRange(LsPosition(0, 0), LsPosition(0, 0)))];
    }
  }
  return const [];
}
