// Diagnostics: the ngx compiler's diagnostics (NgxDiagnostic, NG codes)
// remapped precisely into editor ranges, plus the template checks Angular
// performs in its type-checker / extended diagnostics that the ngx compiler
// does not run (yet):
//
//  * NG8008  missing required inputs (Angular oob `missingRequiredInputs`);
//  * NG8101  invalid banana-in-box `([x])` (extended diagnostic);
//  * NG8113  unused standalone imports (validation rule);
//  * NGX2339 reads of members that do not exist on the component (in
//    Angular reported by TypeScript as TS2339 on the type-check block).
//
// Corresponds to `LanguageService.getSemanticDiagnostics` in
// angular/packages/language-service/src/language_service.ts.
library;

import 'dart:convert';

import '../cli/paths.dart' show relativePathWithin, toPosixPath;
import '../cli/serve/diagnostics.dart' show Severity;
import '../compiler/expression_parser/ast.dart' as e;
import '../compiler/ngx/fingerprint.dart';
import '../compiler/ngx/compiler.dart';
import '../compiler/ngx/metadata.dart';
import '../compiler/ngx/program.dart';
import '../compiler/render3/r3_ast.dart' as t;
import 'api.dart';
import 'project.dart';
import 'source_map.dart';
import 'template_analysis.dart';
import 'template_target.dart';
import 'types.dart';

const String codeMissingRequiredInputs = 'NG8008';
const String codeInvalidBananaInBox = 'NG8101';
const String codeUnusedStandaloneImports = 'NG8113';
const String codeMissingMember = 'NGX2339';
const String codeUnknownElement = 'NG8001';
const String codeUnknownProperty = 'NG8002';
const String codeMissingPipe = 'NG8004';

/// Diagnostics of the compiler for [lib] (memoized until the next change).
List<NgxDiagnostic> compilerDiagnostics(LsProject project, LibraryNode lib) =>
    project.cached(('compile', lib.path), () {
      final result = CompileResult();
      final resources = project.program.resourceReads = <String>{};
      try {
        project.compiler.compileLibrary(lib, result);
        project.resourcesByLibrary[lib.path] = {for (final r in resources) normalizePath(r)};
      } on Object catch (error) {
        // The compiler must never take the editor down; surface the failure.
        result.diagnostics.add(
            NgxDiagnostic(lib, 0, 0, 'ngx compiler failed on this library: $error', isError: true, code: 'NGX0000'));
      } finally {
        project.program.resourceReads = null;
      }
      return result.diagnostics;
    });

/// All diagnostics of [path] (`.dart` or template `.html`).
List<LsDiagnostic> getDiagnostics(LsProject project, String path) {
  final p = normalizePath(path);
  final out = <LsDiagnostic>[];
  if (p.endsWith('.dart')) {
    final lib = project.libraryForPath(p);
    if (lib == null || lib.isPart) return out;
    final analyses = project.templatesInFile(p);
    final lines = project.lineIndex(p);
    for (final d in compilerDiagnostics(project, lib)) {
      if (d.filePath != null && normalizePath(d.filePath!) != p) continue;
      out.add(LsDiagnostic(
        _rangeOfCompilerDiagnostic(d, analyses, lines),
        d.isError ? LsSeverity.error : LsSeverity.warning,
        d.code ?? 'NGX',
        d.message,
      ));
    }
    for (final a in analyses) {
      out.addAll(templateChecks(a));
    }
    for (final c in project.componentsInDartFile(p)) {
      final a = project.analysisOf(c);
      if (a != null) out.addAll(unusedImportChecks(a));
    }
    out.addAll(recordedTypeDiagnostics(project, p));
  } else if (isStylesheetPath(p)) {
    // Stylesheets (Sass errors and warnings, located in the file).
    final lines = project.lineIndex(p);
    for (final lib in librariesReadingStylesheet(project, p)) {
      for (final d in compilerDiagnostics(project, lib)) {
        final fp = d.filePath;
        if (fp == null || normalizePath(fp) != p) continue;
        out.add(LsDiagnostic(
          lines.rangeOf(d.offset, d.end < d.offset ? d.offset : d.end),
          d.isError ? LsSeverity.error : LsSeverity.warning,
          d.code ?? 'NGX',
          d.message,
        ));
      }
    }
  } else {
    final seenLibs = <String>{};
    for (final a in project.templatesInFile(p)) {
      if (seenLibs.add(a.library.path)) {
        for (final d in compilerDiagnostics(project, a.library)) {
          final fp = d.filePath;
          if (fp == null || normalizePath(fp) != p) continue;
          final len = a.templateText.length;
          out.add(LsDiagnostic(
            a.range(d.offset.clamp(0, len), d.end.clamp(0, len)),
            d.isError ? LsSeverity.error : LsSeverity.warning,
            d.code ?? 'NGX',
            d.message,
          ));
        }
      }
      out.addAll(templateChecks(a));
    }
    out.addAll(recordedTypeDiagnostics(project, p));
  }
  return _dedupe(out);
}

/// The type errors of the templates in [path] found by the Dart type
/// checker through `ngx serve` or `ngx check` (the language service has no
/// Dart type checker: they map the analyzer's or the compilers' diagnostics
/// in generated code to the templates, see `cli/template_maps.dart`), while
/// the file is as it was when they were reported. Their code is the
/// analyzer's (`argument_type_not_assignable`), or `dart` for the compilers.
List<LsDiagnostic> recordedTypeDiagnostics(LsProject project, String path) {
  final recorded = project.recordedTypeDiagnostics;
  if (recorded.isEmpty) return const [];
  final rel = toPosixPath(relativePathWithin(path, project.root) ?? path);
  final mine = [for (final r in recorded) if (r.file == rel) r];
  if (mine.isEmpty) return const [];
  final text = project.lineIndex(path).text;
  final fingerprint = Fingerprint.ofBytes(utf8.encode(text)).toString();
  return [
    for (final r in mine)
      if (r.fingerprint == fingerprint && r.diagnostic.line != null)
        LsDiagnostic(
          LsRange(
            LsPosition(r.diagnostic.line! - 1, (r.diagnostic.column ?? 1) - 1),
            LsPosition((r.diagnostic.endLine ?? r.diagnostic.line!) - 1,
                (r.diagnostic.endColumn ?? (r.diagnostic.column ?? 1) + 1) - 1),
          ),
          switch (r.diagnostic.severity) {
            Severity.error => LsSeverity.error,
            Severity.warning => LsSeverity.warning,
            Severity.info => LsSeverity.information,
          },
          r.diagnostic.code ?? 'dart',
          r.diagnostic.message,
        ),
  ];
}

List<LsDiagnostic> _dedupe(List<LsDiagnostic> list) {
  final seen = <LsDiagnostic>{};
  return [
    for (final d in list)
      if (seen.add(d)) d
  ];
}

LsRange _rangeOfCompilerDiagnostic(NgxDiagnostic d, List<ComponentAnalysis> analyses, LineIndex lines) {
  for (final a in analyses) {
    final base = a.compilerBaseOffset;
    final lit = a.templateLiteral;
    if (base == null || lit == null) continue;
    if (d.offset < base || d.offset > lit.end) continue;
    final len = a.templateText.length;
    final start = (d.offset - base).clamp(0, len);
    final end = (d.end - base).clamp(start, len);
    return a.range(start, end);
  }
  return lines.rangeOf(d.offset, d.end < d.offset ? d.offset : d.end);
}

/// The libraries whose compilation reads the stylesheet [path] (directly,
/// or as a partial / module loaded by Sass).
List<LibraryNode> librariesReadingStylesheet(LsProject project, String path) {
  final out = <LibraryNode>[];
  for (final lib in project.librariesWithStyles()) {
    // Compiling (memoized) records what the library reads.
    compilerDiagnostics(project, lib);
    if (project.resourcesByLibrary[lib.path]?.contains(path) ?? false) out.add(lib);
  }
  return out;
}

/// Whether [path] is a stylesheet whose diagnostics the language service
/// reports.
bool isStylesheetPath(String path) =>
    path.endsWith('.scss') || path.endsWith('.sass') || path.endsWith('.css') || path.endsWith('.less');

/// The LS-side template checks of [a].
List<LsDiagnostic> templateChecks(ComponentAnalysis a) => a.project.cached(
    ('templateChecks', a),
    () => [
          ..._missingRequiredInputs(a),
          ..._invalidBananaInBox(a),
          ..._missingMembers(a),
        ]);

// TODO(ngx): move NG8008, NG8101 and the missing-member check into the
// compiler's template type checking so that `ngx build` reports them too;
// the language service would then only remap them.

/// Template offsets of an element's / template's tag name (Angular's
/// `getTagNameSpan`).
({int start, int end}) tagNameSpan(t.Node node) {
  if (node is t.Element) {
    final s = node.startSourceSpan.start.offset + 1;
    return (start: s, end: s + node.name.length);
  }
  if (node is t.Template && node.tagName != null) {
    final s = node.startSourceSpan.start.offset + 1;
    return (start: s, end: s + node.tagName!.length);
  }
  final span = node is t.Template ? node.startSourceSpan : node.sourceSpan;
  return (start: span.start.offset, end: span.end.offset);
}

/// Names bound on [host] (static attributes, property and two-way
/// bindings, template attributes).
Set<String> boundInputNames(t.Node host) {
  final names = <String>{};
  void add(t.Node n) {
    if (n is t.TextAttribute) names.add(n.name);
    if (n is t.BoundAttribute && (n.type == e.BindingType.Property || n.type == e.BindingType.TwoWay)) {
      names.add(n.name);
    }
  }

  if (host is t.Element) {
    host.attributes.forEach(add);
    host.inputs.forEach(add);
  } else if (host is t.Template) {
    host.attributes.forEach(add);
    host.inputs.forEach(add);
    host.templateAttrs.forEach(add);
  }
  return names;
}

/// Required inputs of directives on [host] that are not bound, per
/// directive.
List<(ScopeDirective, List<InputMeta>)> missingRequiredInputs(ComponentAnalysis a, t.Node host) {
  final bound = boundInputNames(host);
  final out = <(ScopeDirective, List<InputMeta>)>[];
  for (final d in a.directivesOf(host)) {
    final missing = [
      for (final i in d.meta.inputs)
        if (i.required && !bound.contains(i.bindingPropertyName)) i,
    ];
    if (missing.isNotEmpty) out.add((d, missing));
  }
  return out;
}

Iterable<LsDiagnostic> _missingRequiredInputs(ComponentAnalysis a) sync* {
  final hosts = <t.Node>[];
  walkTemplate(a.nodes, (n) {
    if (n is t.Element || n is t.Template) hosts.add(n);
  });
  for (final host in hosts) {
    for (final (d, missing) in missingRequiredInputs(a, host)) {
      final names = missing.map((i) => "'${i.bindingPropertyName}'").join(', ');
      final span = tagNameSpan(host);
      yield LsDiagnostic(
        a.range(span.start, span.end),
        LsSeverity.error,
        codeMissingRequiredInputs,
        'Required input${missing.length == 1 ? '' : 's'} $names from '
        '${d.isComponent ? 'component' : 'directive'} ${d.name} must be specified.',
      );
    }
  }
}

Iterable<LsDiagnostic> _invalidBananaInBox(ComponentAnalysis a) sync* {
  final events = <t.BoundEvent>[];
  walkTemplate(a.nodes, (n) {
    for (final attr in attributeNodesOf(n)) {
      if (attr is t.BoundEvent) events.add(attr);
    }
  });
  for (final ev in events) {
    final name = ev.name;
    if (!name.startsWith('[') || !name.endsWith(']')) continue;
    final boundSyntax = a.templateText.substring(ev.sourceSpan.start.offset, ev.sourceSpan.end.offset);
    final expected = boundSyntax.replaceFirst('($name)', '[(${name.substring(1, name.length - 1)})]');
    yield LsDiagnostic(
      a.spanRange(ev.sourceSpan),
      LsSeverity.warning,
      codeInvalidBananaInBox,
      "In the two-way binding syntax the parentheses should be inside the brackets, ex. '$expected'. "
      'Find more at https://angular.dev/guide/templates/two-way-binding',
    );
  }
}

/// Whether every supertype of [t] could be resolved (otherwise a missing
/// member may well be inherited from an unresolved class).
bool hierarchyFullyResolved(TypeSystem ts, InterfaceType t) {
  for (final s in ts.allSupertypes(t)) {
    final info = s.element.info;
    final ctx = TypeContext(s.element.library, ts.environment(s));
    for (final name in [if (info.superclass case final sc?) sc, ...info.mixins, ...info.interfaces]) {
      if (ts.resolveTypeString(name, ctx) is! InterfaceType) return false;
    }
  }
  return true;
}

Iterable<LsDiagnostic> _missingMembers(ComponentAnalysis a) sync* {
  final types = a.types;
  final ts = types.ts;
  if (!hierarchyFullyResolved(ts, types.componentType)) return;
  final reported = <e.AST>{};
  for (final root in allExpressions(a.nodes)) {
    final reads = <e.PropertyRead>[];
    walkExpression(root, (ast) {
      if (ast is e.PropertyRead && ast.receiver is e.ImplicitReceiver) reads.add(ast);
    });
    for (final read in reads) {
      if (!reported.add(read)) continue;
      if (a.bound.getExpressionTarget(read) != null) continue;
      final name = read.name;
      if (name == r'$any' || name.isEmpty) continue;
      if (name == r'$event' && types.eventAt(read.sourceSpan.start) != null) continue;
      if (types.componentMember(name) != null) continue;
      // TODO(ngx): extension members on the component class and deeper
      // property reads (`a.b`) are not checked: resolving extensions needs
      // the full import scope of the generated library.
      yield LsDiagnostic(
        a.range(read.nameSpan.start, read.nameSpan.end),
        LsSeverity.error,
        codeMissingMember,
        "Property '$name' does not exist on type '${a.meta.name}'.",
      );
    }
  }
}

/// NG8113: `imports:` entries contributing nothing used by the template.
List<LsDiagnostic> unusedImportChecks(ComponentAnalysis a) => a.project.cached(('unusedImports', a), () {
      final unused = unusedImports(a);
      if (unused.isEmpty) return const <LsDiagnostic>[];
      final lines = a.project.lineIndex(a.library.path);
      if (unused.length == a.scope.imports.length) {
        final label = importsLabelOffset(a);
        if (label != null) {
          return [
            LsDiagnostic(
              lines.rangeOf(label, label + 'imports'.length),
              LsSeverity.warning,
              codeUnusedStandaloneImports,
              'All imports are unused',
            ),
          ];
        }
      }
      return [
        for (final i in unused)
          LsDiagnostic(
            lines.rangeOf(i.expr.offset, i.expr.end),
            LsSeverity.warning,
            codeUnusedStandaloneImports,
            '${i.name} is not used within the template of ${a.meta.name}',
          ),
      ];
    });

/// Entries of the component's `imports:` written directly in the list
/// whose directives and pipes are all unused by the template. Entries
/// referring to shared const lists are never reported (Angular's
/// `isPotentialSharedReference`).
List<ScopeImport> unusedImports(ComponentAnalysis a) {
  final used = <String>{for (final d in a.bound.getUsedDirectives()) d.ref.key};
  final usedPipes = a.bound.getUsedPipes().toSet();
  final out = <ScopeImport>[];
  for (final i in a.scope.imports) {
    if (i.declaration == null || i.declaration!.kind != DeclarationKind.classLike) continue;
    if (i.directives.isEmpty && i.pipes.isEmpty) continue;
    final isUsed = i.directives.any((d) => used.contains(d.ref.key)) || i.pipes.any((p) => usedPipes.contains(p.name));
    if (!isUsed) out.add(i);
  }
  return out;
}

/// Source offset of the `imports` label of the component annotation.
int? importsLabelOffset(ComponentAnalysis a) {
  final ann = a.annotation;
  final value = ann?.arguments?.named['imports'];
  if (value == null) return null;
  final src = a.library.source;
  var i = value.offset - 1;
  bool ws(int i) =>
      i >= 0 &&
      (src.codeUnitAt(i) == 0x20 ||
          src.codeUnitAt(i) == 0x09 ||
          src.codeUnitAt(i) == 0x0A ||
          src.codeUnitAt(i) == 0x0D);
  while (ws(i)) {
    i--;
  }
  if (i < 0 || src.codeUnitAt(i) != 0x3A) return null; // ':'
  i--;
  while (ws(i)) {
    i--;
  }
  final end = i + 1;
  if (end < 7 || src.substring(end - 7, end) != 'imports') return null;
  return end - 7;
}
