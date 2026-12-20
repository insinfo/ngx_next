// The ngx template language service: entry point wiring the editor API
// (api.dart) to the feature modules.
//
// Port of angular/packages/language-service/src/language_service.ts. Where
// Angular dispatches between the TypeScript language service and template
// features (`isTypeScriptFile`, `getTypeCheckInfoAtPosition`), ngx
// dispatches between template positions (inline literals in `.dart` files
// and `templateUrl` `.html` files) and Dart positions (component metadata).
library;

import '../cli/paths.dart' show isWithinPath;
import 'api.dart';
import 'code_fixes.dart' as fixes;
import 'completions.dart';
import 'definitions.dart';
import 'diagnostics.dart' as diagnostics;
import 'document_symbols.dart';
import 'inlay_hints.dart';
import 'linked_editing.dart' as linked_editing;
import 'outlining.dart';
import 'project.dart';
import 'quick_info.dart' as quick_info;
import 'references.dart';
import 'references.dart' as references show possibleUsages;
import 'semantic_tokens.dart';
import 'signature_help.dart';
import 'smart_selection.dart' as smart_selection;
import 'template_analysis.dart';

class NgxLanguageServiceImpl implements NgxLanguageService {
  NgxLanguageServiceImpl(String packageRoot, {String? dartSdk})
      : project = LsProject.locate(packageRoot, dartSdk: dartSdk);

  /// The project state (exposed for tooling and tests).
  final LsProject project;

  // ----- documents -----------------------------------------------------------

  @override
  void openFile(String path, String text) => project.setOverlay(path, text);

  @override
  void updateFile(String path, String text) => project.setOverlay(path, text);

  @override
  void closeFile(String path) => project.removeOverlay(path);

  @override
  void fileChangedOnDisk(String path) => project.changedOnDisk(path);

  @override
  bool isAngularFile(String filePath) {
    final path = project.canon(filePath);
    final p = normalizePath(path);
    if (p.endsWith('.dart')) {
      final lib = project.libraryForPath(p);
      if (lib == null) return false;
      final meta = project.metaOf(lib);
      return meta.directives.isNotEmpty || meta.pipes.isNotEmpty;
    }
    if (p.endsWith('.html')) return project.componentsForTemplateFile(p).isNotEmpty;
    if (diagnostics.isStylesheetPath(p)) return diagnostics.librariesReadingStylesheet(project, p).isNotEmpty;
    return false;
  }

  // ----- position mapping -----------------------------------------------------

  /// The template at [pos] of [path] and the template offset.
  (ComponentAnalysis, int)? _templateAt(String path, LsPosition pos) {
    final p = normalizePath(path);
    final offset = project.lineIndex(p).offsetOf(pos);
    final a = project.templateAt(p, offset);
    if (a == null) return null;
    final templateOffset = a.map.toTemplate(offset);
    if (templateOffset == null) return null;
    return (a, templateOffset);
  }

  int _fileOffset(String path, LsPosition pos) => project.lineIndex(normalizePath(path)).offsetOf(pos);

  // ----- features ----------------------------------------------------------------

  @override
  List<LsDiagnostic> getDiagnostics(String filePath) => diagnostics.getDiagnostics(project, project.canon(filePath));

  @override
  List<LsCompletionItem> getCompletions(String filePath, LsPosition pos) {
    final path = project.canon(filePath);
    final at = _templateAt(path, pos);
    if (at == null) return const [];
    return getTemplateCompletions(at.$1, at.$2);
  }

  @override
  LsHover? getQuickInfo(String filePath, LsPosition pos) {
    final path = project.canon(filePath);
    final at = _templateAt(path, pos);
    if (at == null) return null;
    return quick_info.getQuickInfo(at.$1, at.$2);
  }

  @override
  List<LsLocation> getDefinition(String filePath, LsPosition pos) {
    final path = project.canon(filePath);
    final at = _templateAt(path, pos);
    if (at != null) return getTemplateDefinitions(at.$1, at.$2);
    final p = normalizePath(path);
    if (!p.endsWith('.dart')) return const [];
    return getDartResourceDefinitions(project, p, _fileOffset(p, pos));
  }

  @override
  List<LsLocation> getTypeDefinition(String filePath, LsPosition pos) {
    final path = project.canon(filePath);
    final at = _templateAt(path, pos);
    if (at == null) return const [];
    return getTemplateTypeDefinitions(at.$1, at.$2);
  }

  /// The references target at [pos] with its range and source text.
  (RefTarget, LsRange, String)? _refTarget(String path, LsPosition pos) {
    final at = _templateAt(path, pos);
    if (at != null) {
      final (a, offset) = at;
      final found = templateTargetAt(a, offset);
      if (found == null) return null;
      final (target, start, end) = found;
      return (target, a.range(start, end), a.templateText.substring(start, end));
    }
    final p = normalizePath(path);
    if (!p.endsWith('.dart')) return null;
    final found = dartTargetAt(project, p, _fileOffset(p, pos));
    if (found == null) return null;
    final (target, lib, start, end) = found;
    return (target, project.lineIndex(p).rangeOf(start, end), lib.source.substring(start, end));
  }

  @override
  List<LsLocation> getReferences(String filePath, LsPosition pos) {
    final path = project.canon(filePath);
    final t = _refTarget(path, pos);
    if (t == null) return const [];
    return referencesOf(project, t.$1);
  }

  @override
  ({LsRange range, String placeholder})? prepareRename(String filePath, LsPosition pos) {
    final path = project.canon(filePath);
    final t = _refTarget(path, pos);
    if (t == null) return null;
    final (target, range, text) = t;
    // Members declared outside the project (SDK, other packages) cannot be
    // renamed.
    // Nor can those overriding one (`ngOnInit`, `toString`).
    if (target is MemberTarget && !target.familyIn(project).declaring.every((c) => _isProjectFile(c.library.path))) {
      return null;
    }
    if (target is PipeTarget && !_isProjectFile(target.pipe.library.path)) return null;
    return (range: range, placeholder: text);
  }

  bool _isProjectFile(String path) => isWithinPath(project.canon(path), project.root);

  @override
  List<LsTextEdit> rename(String filePath, LsPosition pos, String newName) {
    final path = project.canon(filePath);
    if (prepareRename(path, pos) == null) return const [];
    final t = _refTarget(path, pos)!;
    return renameEdits(project, t.$1, t.$3, newName) ?? const [];
  }

  @override
  List<LsLocation> possibleUsages(String filePath, LsPosition pos) {
    final t = _refTarget(project.canon(filePath), pos);
    return t == null ? const [] : references.possibleUsages(project, t.$1);
  }

  @override
  List<LsCodeAction> getCodeActions(String filePath, LsRange range, List<String> diagnosticCodes) =>
      fixes.getCodeActions(project, project.canon(filePath), range, diagnosticCodes);

  @override
  List<LsRange> getFoldingRanges(String filePath) => [
        for (final a in project.templatesInFile(project.canon(filePath))) ...getOutliningSpans(a),
      ];

  @override
  ({List<int> data, List<String> tokenTypes, List<String> tokenModifiers}) getSemanticTokens(String filePath) {
    final path = project.canon(filePath);
    final tokens = [for (final a in project.templatesInFile(path)) ...fileTokens(a)];
    return (data: encodeSemanticTokens(tokens), tokenTypes: semanticTokenTypes, tokenModifiers: semanticTokenModifiers);
  }

  @override
  List<LsRange> getLinkedEditingRanges(String filePath, LsPosition pos) {
    final path = project.canon(filePath);
    final at = _templateAt(path, pos);
    if (at == null) return const [];
    return linked_editing.getLinkedEditingRanges(at.$1, at.$2);
  }

  @override
  List<({LsPosition position, String label})> getInlayHints(String filePath, LsRange range) {
    final path = project.canon(filePath);
    final p = normalizePath(path);
    final lines = project.lineIndex(p);
    final fs = lines.offsetOf(range.start);
    final fe = lines.offsetOf(range.end);
    final out = <({LsPosition position, String label})>[];
    for (final a in project.templatesInFile(p)) {
      final map = a.map;
      if (fe < map.contentStart || fs > map.contentEnd) continue;
      final ts = fs <= map.contentStart ? 0 : (map.toTemplate(fs) ?? 0);
      final te = fe >= map.contentEnd ? map.templateLength + 1 : (map.toTemplate(fe) ?? map.templateLength + 1);
      for (final h in getTemplateInlayHints(a, ts, te)) {
        out.add((position: a.range(h.offset, h.offset).start, label: h.label));
      }
    }
    return out;
  }

  @override
  List<({String name, String kind, LsRange range, List<Object> children})> getDocumentSymbols(String filePath) {
    final path = project.canon(filePath);
    final p = normalizePath(path);
    final templates = project.templatesInFile(p);
    if (!p.endsWith('.dart')) {
      return templates.isEmpty ? const [] : getTemplateDocumentSymbols(templates.first);
    }
    return [
      for (final a in templates)
        (
          name: '${a.meta.name} template',
          kind: 'class',
          range: a.range(0, a.templateText.length),
          children: getTemplateDocumentSymbols(a),
        ),
    ];
  }

  @override
  ({String label, List<String> parameters, int activeParameter})? getSignatureHelp(String filePath, LsPosition pos) {
    final path = project.canon(filePath);
    final at = _templateAt(path, pos);
    if (at == null) return null;
    return getTemplateSignatureHelp(at.$1, at.$2);
  }

  @override
  List<LsRange> getSelectionRanges(String filePath, LsPosition pos) {
    final path = project.canon(filePath);
    final at = _templateAt(path, pos);
    if (at == null) return const [];
    final (a, offset) = at;
    final ranges = smart_selection.getSelectionRanges(a, offset);
    final whole = a.range(0, a.templateText.length);
    if (ranges.isEmpty || ranges.last != whole) ranges.add(whole);
    return ranges;
  }

  @override
  List<LsLocation> getComponentLocationsForTemplate(String templatePath) => [
        for (final c in project.componentsForTemplateFile(project.canon(templatePath)))
          dartLocation(project, project.types.declarationSource(c.library, c.classInfo), c.classInfo.nameOffset,
              c.classInfo.nameOffset + c.name.length),
      ];

  @override
  LsLocation? getTemplateLocationForComponent(String filePath, LsPosition pos) {
    final path = project.canon(filePath);
    final p = normalizePath(path);
    final offset = _fileOffset(p, pos);
    for (final c in project.componentsInDartFile(p)) {
      final info = c.classInfo;
      if (offset < info.offset || offset > info.end) {
        // The annotation precedes the class declaration.
        final ann = componentAnnotation(c);
        if (ann == null || offset < ann.offset || offset > ann.end) continue;
      }
      final a = project.analysisOf(c);
      if (a == null) return null;
      if (a.isInline) {
        final lit = a.templateLiteral!;
        return LsLocation(p, project.lineIndex(p).rangeOf(lit.offset, lit.end));
      }
      return LsLocation(a.templatePath, const LsRange(LsPosition(0, 0), LsPosition(0, 0)));
    }
    return null;
  }
}
