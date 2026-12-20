// Template-located Dart diagnostics.
//
// `ngx build` writes, for each generated library, the template spans of its
// code (`compiler/ngx/source_spans.dart`) to
// `.dart_tool/ngx/template_maps/<path of the .ngx.dart file>.map`, a file no
// Dart tool reads, so the generated code the compilers and the analyzer
// process is not any larger. [TemplateDiagnosticMapper] uses them to report
// the diagnostics the Dart type checker (the analyzer, the front end of DDC,
// dart2js or dart2wasm) finds in generated code at the template expression,
// binding or listener they come from, as Angular maps the diagnostics of its
// type-check blocks to the template.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../compiler/ngx/fingerprint.dart';
import '../compiler/ngx/source_spans.dart';
import 'paths.dart';
import 'serve/diagnostics.dart';

/// Directory of the template maps, under the package root.
const String templateMapsDir = '.dart_tool/ngx/template_maps';

/// The template map of the generated library [generatedPath] of the package
/// at [root], or null when it is outside of the package.
String? templateMapPathFor(String root, String generatedPath) {
  final rel = relativePathWithin(generatedPath, root);
  if (rel == null || rel.isEmpty) return null;
  return joinPath(root, '$templateMapsDir/${toPosixPath(rel)}.map');
}

/// Writes the template map of the generated library [generatedPath] (whose
/// content has the fingerprint [generated]) of the package at [root], unless the file
/// already has this content. Template paths are stored relative to [root]
/// when they are inside of it. Returns whether the file was written.
bool writeTemplateMap(String root, String generatedPath, Fingerprint generated, GeneratedSourceMap map) {
  final path = templateMapPathFor(root, generatedPath);
  if (path == null) return false;
  final bytes = map.encode(
    fingerprint: generated.toString(),
    relativize: (p) {
      final rel = relativePathWithin(p, root);
      return toPosixPath(rel == null || rel.isEmpty ? p : rel);
    },
  );
  final file = File(path);
  try {
    if (file.existsSync() && file.lengthSync() == bytes.length && _equal(file.readAsBytesSync(), bytes)) return false;
  } on FileSystemException {
    // Rewritten below.
  }
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes);
  return true;
}

bool _equal(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Deletes the template map of [generatedPath], if any.
void deleteTemplateMap(String root, String generatedPath) {
  final path = templateMapPathFor(root, generatedPath);
  if (path == null) return;
  final f = File(path);
  if (f.existsSync()) f.deleteSync();
}

/// Whether the template map of [generatedPath] exists.
bool hasTemplateMap(String root, String generatedPath) {
  final path = templateMapPathFor(root, generatedPath);
  return path != null && File(path).existsSync();
}

/// Maps the [Diagnostic]s of the Dart tools located in generated libraries
/// to the templates they come from, with the template maps of `ngx build`.
class TemplateDiagnosticMapper {
  TemplateDiagnosticMapper(String root, {this.resolvePackageUri}) : root = normalizePath(root);

  /// Absolute package root.
  final String root;

  /// Resolves a `package:` URI to a file path (diagnostics of the
  /// compilers may name libraries by package URI).
  final String? Function(Uri uri)? resolvePackageUri;

  /// Per generated file: the stats of the file and of its map when read,
  /// and the map (null when it has none or the map is stale).
  final Map<String, (String, GeneratedSourceMap?)> _maps = {};

  /// Source files read for code frames, per path (cleared by [map]).
  final Map<String, List<String>?> _lines = {};

  /// The absolute path of the file a diagnostic names (relative to the root,
  /// absolute, or a `file:`, `package:` or `org-dartlang-app:` URI).
  String? resolveFile(String file) {
    if (file.contains(':') && !isAbsolutePath(file)) {
      final Uri uri;
      try {
        uri = Uri.parse(file);
      } on FormatException {
        return null;
      }
      switch (uri.scheme) {
        case 'file':
          return normalizePath(uri.toFilePath());
        case 'package':
          final p = resolvePackageUri?.call(uri);
          return p == null ? null : normalizePath(p);
        case 'org-dartlang-app':
          return normalizePath(joinPath(root, uri.path.startsWith('/') ? uri.path.substring(1) : uri.path));
        default:
          return null;
      }
    }
    return normalizePath(isAbsolutePath(file) ? file : joinPath(root, file));
  }

  /// The map of the generated library [path] when it describes the file as
  /// it is on disk; null otherwise.
  GeneratedSourceMap? mapOf(String path) {
    final mapPath = templateMapPathFor(root, path);
    if (mapPath == null) return null;
    final generated = File(path).statSync();
    final mapStat = File(mapPath).statSync();
    if (generated.type != FileSystemEntityType.file || mapStat.type != FileSystemEntityType.file) return null;
    final key = '${generated.modified.microsecondsSinceEpoch} ${generated.size} '
        '${mapStat.modified.microsecondsSinceEpoch} ${mapStat.size}';
    final cached = _maps[path];
    if (cached != null && cached.$1 == key) return cached.$2;
    GeneratedSourceMap? map;
    try {
      map = GeneratedSourceMap.decode(File(mapPath).readAsBytesSync());
      if (map != null && map.fingerprint != Fingerprint.ofBytes(File(path).readAsBytesSync()).toString()) map = null;
    } on FileSystemException {
      map = null;
    }
    _maps[path] = (key, map);
    return map;
  }

  /// [d] located at its template when it is in generated code that a span
  /// of a template covers; [d] itself otherwise. The message is kept; the
  /// generated location becomes part of the context, with a code frame of
  /// the template.
  Diagnostic map(Diagnostic d) {
    final file = d.file;
    final line = d.line;
    final column = d.column;
    if (file == null || line == null || !file.endsWith('.ngx.dart')) return d;
    final path = resolveFile(file);
    if (path == null) return d;
    final map = mapOf(path);
    final location = map?.lookup(line, column ?? 1);
    if (location == null) return d;
    final generated = '${_display(path)}:$line${column == null ? '' : ':$column'}';
    final extra = _contextEntries(d.context);
    final firstContext = extra.indexWhere((l) => l.contains('Context: '));
    final context = <String>[
      ..._frame(location),
      // The correction (`Try ...`).
      ...firstContext < 0 ? extra : extra.sublist(0, firstContext),
      if (map!.componentAt(line, column ?? 1) case final c?)
        'Error occurs in the template of component ${_name(c) ?? 'at'} ${_display(_abs(c.path))}:${c.line}:${c.column}.',
      'Reported by ${d.source} in the generated code at $generated.',
      if (firstContext >= 0) ...extra.sublist(firstContext),
    ];
    return Diagnostic(
      source: d.source,
      severity: d.severity,
      message: d.message,
      file: _display(_abs(location.path)),
      line: location.line,
      column: location.column,
      code: d.code,
      context: context.join('\n'),
      endLine: location.endLine,
      endColumn: location.endColumn,
      generated: generated,
    );
  }

  /// [diagnostics] mapped (see [map]); the mapped ones that repeat an error
  /// of the template compiler ([templateErrors]) are dropped: those of the same
  /// line, as a template that does not parse may still generate invalid code,
  /// and those of the same position for an unknown member (NGX2339), which
  /// says nothing of the other errors of the line.
  List<Diagnostic> mapAll(Iterable<Diagnostic> diagnostics, {Iterable<Diagnostic> templateErrors = const []}) {
    _lines.clear();
    final errors = {
      for (final e in templateErrors)
        if (e.isError && e.file != null && e.line != null)
          '${_display(resolveFile(e.file!) ?? e.file!)}:${e.line}${e.code == 'NGX2339' ? ':${e.column}' : ''}',
    };
    final out = <Diagnostic>[];
    for (final d in diagnostics) {
      final m = map(d);
      final line = '${m.file}:${m.line}';
      if (!identical(m, d) && (errors.contains(line) || errors.contains('$line:${m.column}'))) continue;
      out.add(m);
    }
    return out;
  }

  String _abs(String path) => isAbsolutePath(path) ? path : joinPath(root, path);

  /// Root-relative (POSIX) when inside of the root.
  String _display(String path) {
    final rel = relativePathWithin(path, root);
    return rel == null || rel.isEmpty ? path : toPosixPath(rel);
  }

  List<String>? _linesOf(String path) => _lines.putIfAbsent(path, () {
        try {
          return File(path).readAsLinesSync();
        } on FileSystemException {
          return null;
        } on FormatException {
          return null;
        }
      });

  /// The template line of [l] with carets under the span (to the end of
  /// the line when it spans several).
  List<String> _frame(TemplateLocation l) {
    final lines = _linesOf(_abs(l.path));
    if (lines == null || l.line > lines.length) return const [];
    final text = lines[l.line - 1];
    final start = (l.column - 1).clamp(0, text.length);
    var end = l.endLine == l.line ? l.endColumn - 1 : text.length;
    if (end <= start) end = start + 1;
    return [text, '${' ' * start}${'^' * (end - start)}'];
  }

  /// The class name at the component location [c].
  String? _name(TemplateLocation c) {
    final lines = _linesOf(_abs(c.path));
    if (lines == null || c.line > lines.length || c.endLine != c.line) return null;
    final text = lines[c.line - 1];
    if (c.endColumn - 1 > text.length || c.column < 1) return null;
    return text.substring(c.column - 1, c.endColumn - 1);
  }

  /// The context of a compiler diagnostic without its excerpt of the
  /// generated code (the line before the first caret line, and the carets):
  /// the correction (`Try ...`) and the `Context:` entries, which point at
  /// user code (e.g. the declaration of a called method), are kept.
  static List<String> _contextEntries(String context) {
    if (context.isEmpty) return const [];
    final lines = context.split('\n');
    final caret = lines.indexWhere((l) => RegExp(r'^\s*\^+\s*$').hasMatch(l));
    if (caret > 0) lines.removeRange(caret - 1, caret + 1);
    return lines;
  }
}

/// The file where `ngx serve` and `ngx check` record the Dart diagnostics
/// they reported at templates, for the language server (which has no Dart
/// type checker of its own) to show them in the template editor.
const String typeDiagnosticsFile = '.dart_tool/ngx/type_diagnostics.json';

/// A template-located Dart diagnostic recorded in [typeDiagnosticsFile]:
/// [fingerprint] is the one of the file's content it was reported for (it
/// only applies while the file is unchanged).
typedef RecordedTypeDiagnostic = ({
  String file,
  String fingerprint,
  Diagnostic diagnostic,
});

/// Records the template-located diagnostics of [diagnostics] (those mapped
/// by [TemplateDiagnosticMapper]) in [typeDiagnosticsFile] of [root],
/// replacing the previous ones (an empty list clears them).
void writeTypeDiagnostics(String root, Iterable<Diagnostic> diagnostics) {
  final fingerprints = <String, String?>{};
  final entries = <Map<String, Object?>>[];
  for (final d in diagnostics) {
    final file = d.file;
    if (d.generated == null || file == null) continue;
    final abs = isAbsolutePath(file) ? file : joinPath(root, file);
    final fingerprint = fingerprints.putIfAbsent(abs, () {
      try {
        return Fingerprint.ofBytes(File(abs).readAsBytesSync()).toString();
      } on FileSystemException {
        return null;
      }
    });
    if (fingerprint == null) continue;
    entries.add({...d.toJson(), 'file': toPosixPath(file), 'fingerprint': fingerprint});
  }
  final f = File(joinPath(root, typeDiagnosticsFile));
  final json = jsonEncode({'version': 1, 'diagnostics': entries});
  try {
    if (f.existsSync() && f.readAsStringSync() == json) return;
    f.parent.createSync(recursive: true);
    // Atomic: the language server may read it at any time.
    final tmp = File('${f.path}.$pid.tmp')..writeAsStringSync(json);
    tmp.renameSync(f.path);
  } on FileSystemException {
    // Best effort: only the editor integration depends on it.
  }
}

/// Reads [typeDiagnosticsFile] of [root] (empty when missing or invalid).
List<RecordedTypeDiagnostic> readTypeDiagnostics(String root) {
  final f = File(joinPath(root, typeDiagnosticsFile));
  try {
    if (!f.existsSync()) return const [];
    final json = jsonDecode(f.readAsStringSync());
    if (json is! Map<String, Object?> || json['version'] != 1) return const [];
    return [
      for (final e in (json['diagnostics'] as List).cast<Map<String, Object?>>())
        (
          file: e['file'] as String,
          fingerprint: e['fingerprint'] as String,
          diagnostic: Diagnostic.fromJson(e),
        ),
    ];
  } on FileSystemException {
    return const [];
  } on FormatException {
    return const [];
  } on TypeError {
    return const [];
  }
}
