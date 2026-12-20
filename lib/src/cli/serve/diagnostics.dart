// Compiler diagnostics shown by `ngx serve` in the terminal and in the
// browser error overlay.
//
// Parses the three output formats the dev server sees:
//  - CFE (frontend_server, DDC, dart2wasm, the VM):
//      lib/a.dart:1:33: Error: Expected an identifier, but got ';'.
//  - dart2js (location and message on separate lines):
//      lib/a.dart:1:33:
//      Error: Expected an identifier, but got ';'.
//  - ngx (NgxDiagnostic.toString()):
//      /abs/lib/a.dart:3:5: error NG8001: 'foo' is not a known element
import 'dart:io';

import '../paths.dart';

enum Severity { error, warning, info }

class Diagnostic {
  Diagnostic({
    required this.source,
    required this.severity,
    required this.message,
    this.file,
    this.line,
    this.column,
    this.code,
    this.context = '',
    this.endLine,
    this.endColumn,
    this.generated,
  });

  /// Tool that reported it: `ngx`, `ddc`, `dart2js`, `dart2wasm`,
  /// `dartforge`, `ssr`.
  final String source;
  final Severity severity;
  final String message;

  /// Path as printed by the tool (relative to the package root when possible).
  final String? file;
  final int? line;
  final int? column;
  final String? code;

  /// Extra lines (correction hint, code excerpt with caret).
  final String context;

  /// End of the reported range (exclusive), when known.
  final int? endLine;
  final int? endColumn;

  /// For a diagnostic of a Dart tool in generated code reported at the
  /// template (see `template_maps.dart`): where the tool reported it
  /// (`lib/a.ngx.dart:12:5`).
  final String? generated;

  bool get isError => severity == Severity.error;

  String get location {
    if (file == null) return '';
    if (line == null) return file!;
    return column == null ? '$file:$line' : '$file:$line:$column';
  }

  Map<String, Object?> toJson() => {
        'source': source,
        'severity': severity.name,
        'message': message,
        'file': file,
        'line': line,
        'column': column,
        'code': code,
        'context': context,
        'location': location,
        if (endLine != null) 'endLine': endLine,
        if (endColumn != null) 'endColumn': endColumn,
        if (generated != null) 'generated': generated,
      };

  static Diagnostic fromJson(Map<String, Object?> json) => Diagnostic(
        source: json['source'] as String,
        severity: Severity.values.byName(json['severity'] as String),
        message: json['message'] as String,
        file: json['file'] as String?,
        line: json['line'] as int?,
        column: json['column'] as int?,
        code: json['code'] as String?,
        context: (json['context'] as String?) ?? '',
        endLine: json['endLine'] as int?,
        endColumn: json['endColumn'] as int?,
        generated: json['generated'] as String?,
      );

  /// Terminal format: `file:line:col: error: message`.
  String format({bool withContext = true}) {
    final b = StringBuffer();
    if (file != null) b.write('$location: ');
    b.write(severity.name);
    if (code != null) b.write(' $code');
    b.write(': $message');
    if (withContext && context.isNotEmpty) {
      b
        ..write('\n')
        ..write(context);
    }
    return b.toString();
  }

  @override
  String toString() => format(withContext: false);
}

/// Makes paths under [root] relative (with `/` separators) so they are
/// short and stable. [path] may be a file path with either separator on
/// Windows, or a `file:` URI. Paths outside [root] are returned as file
/// paths (URIs converted), otherwise unchanged.
String relativizePath(String path, String root, {bool? windows}) {
  final win = windows ?? Platform.isWindows;
  var p = path;
  if (p.startsWith('file:')) {
    try {
      p = Uri.parse(p).toFilePath(windows: win);
    } on FormatException {
      return path;
    } on UnsupportedError {
      return path;
    }
  }
  final rel = relativePathWithin(p, root, windows: win);
  if (rel != null && rel.isNotEmpty) return rel;
  // Relative paths printed by a tool: one spelling on every platform.
  return rootLength(p, windows: win) == 0 ? toPosixPath(p, windows: win) : p;
}

final RegExp _cfeHeader = RegExp(r'^(.+?):(\d+):(\d+): (Error|Warning|Info|Context|Hint): (.*)$');
final RegExp _dart2jsLocation = RegExp(r'^(.+?):(\d+):(\d+):$');
final RegExp _bareSeverity = RegExp(r'^(Error|Warning|Info|Context|Hint): (.*)$');
final RegExp _ngxLine = RegExp(r'^(.+?):(\d+):(\d+): (error|warning|info)(?: ([A-Za-z0-9_-]+))?: (.*)$');

Severity? _severity(String s) => switch (s.toLowerCase()) {
      'error' => Severity.error,
      'warning' => Severity.warning,
      'info' || 'hint' => Severity.info,
      _ => null,
    };

/// Parses CFE / dart2js formatted compiler output. Lines that do not belong
/// to a diagnostic (progress output, `Compiled ...`) are ignored, except
/// that a bare `Error: ...` without a location becomes a location-less
/// diagnostic. `Context:` entries are attached to the preceding diagnostic.
List<Diagnostic> parseCfeDiagnostics(String output, {required String source, String? root}) {
  final result = <Diagnostic>[];
  final lines = output.split('\n');
  String? file;
  int? line;
  int? column;
  Severity? severity;
  String? message;
  final context = <String>[];
  var isContext = false;

  void flush() {
    if (message == null) return;
    if (isContext) {
      if (result.isNotEmpty) {
        final prev = result.removeLast();
        final loc = file == null ? '' : '$file:$line:$column: ';
        final extra = ['${loc}Context: $message', ...context].join('\n');
        result.add(Diagnostic(
          source: prev.source,
          severity: prev.severity,
          message: prev.message,
          file: prev.file,
          line: prev.line,
          column: prev.column,
          code: prev.code,
          context: prev.context.isEmpty ? extra : '${prev.context}\n$extra',
        ));
      }
    } else if (severity != null) {
      // dart2js ends with a generic summary line; it adds nothing.
      if (!(file == null && message == 'Compilation failed.')) {
        result.add(Diagnostic(
          source: source,
          severity: severity!,
          message: message!,
          file: file == null || root == null ? file : relativizePath(file!, root),
          line: line,
          column: column,
          context: _trimContext(context),
        ));
      }
    }
    file = null;
    line = null;
    column = null;
    severity = null;
    message = null;
    context.clear();
    isContext = false;
  }

  for (var i = 0; i < lines.length; i++) {
    final raw = lines[i];
    final text = raw.endsWith('\r') ? raw.substring(0, raw.length - 1) : raw;
    var m = _cfeHeader.firstMatch(text);
    if (m != null) {
      flush();
      file = m[1];
      line = int.parse(m[2]!);
      column = int.parse(m[3]!);
      isContext = m[4] == 'Context';
      severity = _severity(m[4]!);
      message = m[5];
      continue;
    }
    m = _dart2jsLocation.firstMatch(text);
    if (m != null && i + 1 < lines.length) {
      final next = _bareSeverity.firstMatch(lines[i + 1].trimRight());
      if (next != null) {
        flush();
        file = m[1];
        line = int.parse(m[2]!);
        column = int.parse(m[3]!);
        isContext = next[1] == 'Context';
        severity = _severity(next[1]!);
        message = next[2];
        i++;
        continue;
      }
    }
    m = _bareSeverity.firstMatch(text);
    if (m != null) {
      flush();
      isContext = m[1] == 'Context';
      severity = _severity(m[1]!);
      message = m[2];
      continue;
    }
    if (message != null) {
      if (text.startsWith('Compiled ') || text.startsWith('Info: Compiled')) {
        flush();
      } else {
        context.add(text);
      }
    }
  }
  flush();
  return result;
}

String _trimContext(List<String> lines) {
  var end = lines.length;
  while (end > 0 && lines[end - 1].trim().isEmpty) {
    end--;
  }
  return lines.sublist(0, end).join('\n');
}

/// Parses one `ngx build` diagnostic line (`NgxDiagnostic.toString()`).
Diagnostic? parseNgxDiagnosticLine(String text, {String? root}) {
  final m = _ngxLine.firstMatch(text.trimRight());
  if (m == null) return null;
  return Diagnostic(
    source: 'ngx',
    severity: _severity(m[4]!)!,
    message: m[6]!,
    file: root == null ? m[1] : relativizePath(m[1]!, root),
    line: int.parse(m[2]!),
    column: int.parse(m[3]!),
    code: m[5],
  );
}

/// Parses everything `ngx build` printed: diagnostic lines, plus any other
/// non-empty line attached as context to the previous diagnostic (or
/// reported on its own, e.g. a crash message).
List<Diagnostic> parseNgxOutput(String output, {String? root}) {
  final result = <Diagnostic>[];
  for (final line in output.split('\n')) {
    if (line.trim().isEmpty) continue;
    final d = parseNgxDiagnosticLine(line, root: root);
    if (d != null) {
      result.add(d);
    } else if (result.isNotEmpty) {
      final prev = result.removeLast();
      result.add(Diagnostic(
        source: prev.source,
        severity: prev.severity,
        message: prev.message,
        file: prev.file,
        line: prev.line,
        column: prev.column,
        code: prev.code,
        context: prev.context.isEmpty ? line : '${prev.context}\n$line',
      ));
    } else {
      result.add(Diagnostic(source: 'ngx', severity: Severity.error, message: line));
    }
  }
  return result;
}

/// Parses `dart analyze --format=machine` output:
/// `SEVERITY|TYPE|CODE|FILE|LINE|COLUMN|LENGTH|MESSAGE` per line (`|` and
/// `\` in fields escaped with `\`). Severities `ERROR`, `WARNING` and `INFO`
/// (lints and hints); other lines are ignored. The code is the lower-case
/// analyzer code (`argument_type_not_assignable`), as `dart analyze` prints
/// it.
List<Diagnostic> parseAnalyzerMachineOutput(String output, {String? root}) {
  final result = <Diagnostic>[];
  for (final raw in output.split('\n')) {
    final line = raw.endsWith('\r') ? raw.substring(0, raw.length - 1) : raw;
    final fields = <String>[];
    final b = StringBuffer();
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == r'\' && i + 1 < line.length) {
        b.write(line[++i]);
      } else if (c == '|') {
        fields.add(b.toString());
        b.clear();
      } else {
        b.write(c);
      }
    }
    fields.add(b.toString());
    if (fields.length < 8) continue;
    final severity = switch (fields[0]) {
      'ERROR' => Severity.error,
      'WARNING' => Severity.warning,
      'INFO' => Severity.info,
      _ => null,
    };
    final l = int.tryParse(fields[4]);
    final col = int.tryParse(fields[5]);
    if (severity == null || l == null || col == null) continue;
    result.add(Diagnostic(
      source: 'analyzer',
      severity: severity,
      message: fields.sublist(7).join('|').trim(),
      file: root == null ? fields[3] : relativizePath(fields[3], root),
      line: l,
      column: col,
      code: fields[2].toLowerCase(),
    ));
  }
  return result;
}
