// Edits that bring a directive, component or pipe into a standalone
// component's template scope: an entry in the component's `imports:` list
// and, when needed, a Dart `import` directive in the component's library.
//
// Shared by out-of-scope completions (auto-import) and the "missing import"
// code fix; corresponds to Angular's `TemplateTypeChecker.
// getPotentialImportsFor` + `updateImportsForAngularTrait` in
// language-service/src/utils/ts_utils.ts.
library;

import '../compiler/dart_scanner/dart_scanner.dart';
import '../compiler/ngx/metadata.dart';
import '../compiler/ngx/program.dart';
import 'api.dart';
import 'project.dart';
import 'template_analysis.dart';

/// How a class can be referred to from a library.
class ImportPlan {
  ImportPlan(this.reference, this.dartImportUri);

  /// The expression to put into `imports:` (`Foo` or `p.Foo`).
  final String reference;

  /// The URI of a Dart import to add, or null when already visible.
  final String? dartImportUri;
}

/// How [target] can be referred to from [from] (null when the name is
/// shadowed by another declaration and cannot be imported cleanly).
ImportPlan? planImport(LsProject project, LibraryNode from, ClassMeta target) {
  final program = project.program;
  bool same(Declaration? d) => d != null && d.library.uri == target.library.uri && d.name == target.name;
  Declaration? visible;
  try {
    visible = program.resolve(from, target.name);
  } on ProgramError {
    // Ambiguous: imported from two libraries.
    return null;
  }
  if (same(visible)) return ImportPlan(target.name, null);
  if (visible != null) {
    // TODO(ngx): import the class with a prefix when its name is already
    // taken in the component's library.
    return null;
  }
  // A prefixed import may already provide it.
  for (final d in from.info.directives) {
    if (d.kind != DartDirectiveKind.import || d.prefix == null) continue;
    try {
      if (same(program.resolve(from, target.name, prefix: d.prefix))) return ImportPlan('${d.prefix}.${target.name}', null);
    } on ProgramError {
      continue;
    }
  }
  return ImportPlan(target.name, importUriFor(project, from, target.library));
}

/// The URI to import [target] from [from]. Like Angular's reference
/// emitter (relative module specifiers within the program, module names for
/// dependencies): a relative path when both libraries live in the same
/// package's `lib/` (or outside any `lib/`), else the `package:` URI
/// (`dart:` for SDK libraries).
String importUriFor(LsProject project, LibraryNode from, LibraryNode target) {
  if (target.uri.scheme == 'dart') return target.uri.toString();
  final targetUri = target.uri.scheme == 'package' ? target.uri : project.packages.canonicalize(Uri.file(target.path));
  final fromUri = from.uri.scheme == 'package' ? from.uri : project.packages.canonicalize(Uri.file(from.path));
  if (targetUri.scheme == 'package') {
    final samePackage = fromUri.scheme == 'package' && fromUri.pathSegments.first == targetUri.pathSegments.first;
    if (!samePackage) return targetUri.toString();
  }
  final fromDir = Uri.file(from.path).resolve('.');
  return _relative(fromDir, Uri.file(target.path));
}

String _relative(Uri fromDir, Uri to) {
  final a = fromDir.pathSegments.where((s) => s.isNotEmpty).toList();
  final b = to.pathSegments.toList();
  var i = 0;
  while (i < a.length && i < b.length - 1 && a[i] == b[i]) {
    i++;
  }
  final up = List.filled(a.length - i, '..');
  return [...up, ...b.sublist(i)].join('/');
}

/// Text edits importing [target] into [a]'s component (null when the
/// component's `imports:` cannot be edited, e.g. it refers to a constant).
List<LsTextEdit>? importEdits(ComponentAnalysis a, ClassMeta target) {
  final project = a.project;
  final lib = a.library;
  final plan = planImport(project, lib, target);
  if (plan == null) return null;
  final path = normalizePath(lib.path);
  final lines = project.lineIndex(path);
  final src = lib.source;
  final edits = <LsTextEdit>[];

  // 1. `imports:` entry.
  final ann = a.annotation;
  final args = ann?.arguments;
  if (args == null) return null;
  final importsArg = args.named['imports'];
  if (importsArg is ListLiteral) {
    if (importsArg.elements.any((e) => identifierOfExpr(e)?.$2 == target.name)) return null;
    if (importsArg.elements.isEmpty) {
      final open = src.indexOf('[', importsArg.offset);
      if (open < 0) return null;
      edits.add(LsTextEdit(path, lines.rangeOf(open + 1, open + 1), plan.reference));
    } else {
      final last = importsArg.elements.last.end;
      edits.add(LsTextEdit(path, lines.rangeOf(last, last), ', ${plan.reference}'));
    }
  } else if (importsArg != null) {
    // TODO(ngx): add to a shared const list referenced from `imports:`.
    return null;
  } else {
    final all = [...args.positional, ...args.named.values];
    if (all.isEmpty) {
      final open = src.indexOf('(', ann!.offset);
      if (open < 0) return null;
      edits.add(LsTextEdit(path, lines.rangeOf(open + 1, open + 1), 'imports: [${plan.reference}]'));
    } else {
      var lastEnd = all.first.end;
      for (final e in all) {
        if (e.end > lastEnd) lastEnd = e.end;
      }
      var i = lastEnd;
      while (i < src.length && (src.codeUnitAt(i) == 0x20 || src.codeUnitAt(i) == 0x09)) {
        i++;
      }
      final indent = _indentOfLine(src, lastEnd);
      if (i < src.length && src.codeUnitAt(i) == 0x2C) {
        edits.add(LsTextEdit(path, lines.rangeOf(i + 1, i + 1), '\n${indent}imports: [${plan.reference}],'));
      } else {
        edits.add(LsTextEdit(path, lines.rangeOf(lastEnd, lastEnd), ',\n${indent}imports: [${plan.reference}],'));
      }
    }
  }

  // 2. Dart import.
  final uri = plan.dartImportUri;
  if (uri != null) {
    final directives = lib.info.directives
        .where((d) => d.kind == DartDirectiveKind.import || d.kind == DartDirectiveKind.export || d.kind == DartDirectiveKind.library)
        .toList();
    if (directives.isEmpty) {
      edits.add(LsTextEdit(path, lines.rangeOf(0, 0), "import '$uri';\n\n"));
    } else {
      var end = directives.first.end;
      for (final d in directives) {
        if (d.end > end) end = d.end;
      }
      final onlyLibrary = directives.every((d) => d.kind == DartDirectiveKind.library);
      edits.add(LsTextEdit(path, lines.rangeOf(end, end), onlyLibrary ? "\n\nimport '$uri';" : "\nimport '$uri';"));
    }
  }
  return edits;
}

String _indentOfLine(String src, int offset) {
  var start = offset;
  while (start > 0 && src.codeUnitAt(start - 1) != 0x0A) {
    start--;
  }
  var i = start;
  while (i < src.length && (src.codeUnitAt(i) == 0x20 || src.codeUnitAt(i) == 0x09)) {
    i++;
  }
  return src.substring(start, i);
}
