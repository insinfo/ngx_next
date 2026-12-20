// Diagnostics: the ngx compiler's diagnostics (NgxDiagnostic, NG codes)
// remapped precisely into editor ranges.
//
// Corresponds to `LanguageService.getSemanticDiagnostics` in
// angular/packages/language-service/src/language_service.ts.
library;

import 'dart:convert';

import '../cli/paths.dart' show relativePathWithin, toPosixPath;
import '../cli/serve/diagnostics.dart' show Severity;
import '../compiler/ngx/fingerprint.dart';
import '../compiler/ngx/compiler.dart';
import '../compiler/ngx/extended_diagnostics.dart' as extended;
import '../compiler/ngx/metadata.dart';
import '../compiler/ngx/program.dart';
import '../compiler/render3/r3_ast.dart' as t;
import 'api.dart';
import 'project.dart';
import 'source_map.dart';
import 'template_analysis.dart';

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
    final lines = project.lineIndex(p);
    for (final d in compilerDiagnostics(project, lib)) {
      if (d.filePath != null && normalizePath(d.filePath!) != p) continue;
      out.add(LsDiagnostic(
        _rangeOfCompilerDiagnostic(d, lines),
        d.isError ? LsSeverity.error : LsSeverity.warning,
        d.code ?? 'NGX',
        d.message,
      ));
    }
    out.addAll(recordedTypeDiagnostics(project, p));
  } else if (isStylesheetPath(p)) {
    // Stylesheets (the errors and warnings of Sass and Less, located in the file).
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

/// The compiler reports diagnostics of an inline template at their offsets
/// in the Dart file (through escapes and adjacent literals, see
/// `_TemplateInfo.sourceRange` in the view generator).
LsRange _rangeOfCompilerDiagnostic(NgxDiagnostic d, LineIndex lines) =>
    lines.rangeOf(d.offset, d.end < d.offset ? d.offset : d.end);

/// The libraries whose compilation reads the stylesheet [path] (directly,
/// or as a partial / module loaded by Sass or Less).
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

/// Required inputs of directives on [host] that are not bound, per
/// directive.
List<(ScopeDirective, List<InputMeta>)> missingRequiredInputs(ComponentAnalysis a, t.Node host) {
  final bound = extended.boundInputNames(host);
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
  final value = a.annotation?.arguments?.named['imports'];
  return value == null ? null : extended.importsLabelOffset(a.library.source, value.offset);
}
