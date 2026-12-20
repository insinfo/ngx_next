// Port of less.js `lib/less/less-error.js`. Apache License 2.0, see LICENSE.

import 'utils.dart';

/// An error of a compilation.
///
/// Upstream throws plain objects (`{type, message, index, filename}`), gives
/// them a location on their way up, and wraps them in a `LessError` at the end.
/// Both are this class: [LessError.wrap] is upstream's constructor.
class LessError implements Exception {
  LessError({this.type, required this.message, this.index, this.filename, this.hasLocation = false});

  /// [e] with its location in the file it names (or in [currentFilename]),
  /// whose text is in [contents].
  LessError.wrap(LessError e, Map<String, String>? contents, [String? currentFilename])
      : message = e.message,
        type = e.type ?? 'Syntax' {
    final filename = _nonEmpty(e.filename) ?? currentFilename;
    if (contents == null || filename == null) return;
    final input = contents[filename] ?? '';
    final location = getLocation(e.index, input);
    this.filename = filename;
    index = e.index;
    hasLocation = true;
    column = location.column;
    final at = location.line;
    if (at == null) return;
    line = at + 1;
    final lines = input.split('\n');
    String? text(int i) => i >= 0 && i < lines.length ? lines[i] : null;
    extract = [text(at - 1), text(at), text(at + 1)];
  }

  static String? _nonEmpty(String? s) => s == null || s.isEmpty ? null : s;

  String? type;
  final String message;

  /// The file the error is in, and its offset there.
  String? filename;
  int? index;

  /// Whether the location is final: [line] and [column] are set, or (as
  /// upstream, for the errors of functions) known to be missing.
  bool hasLocation = false;

  /// 1-based; null when unknown.
  int? line;

  /// 0-based.
  int? column;

  /// The lines before, at and after [line].
  List<String?> extract = const [];

  @override
  String toString() {
    final isWarning = (type ?? '').toLowerCase().contains('warning');
    final out = StringBuffer(isWarning ? '$type: $message' : '${type}Error: $message');
    if (filename != null) out.write(' in $filename');
    if (line != null) out.write(' on line $line, column ${column! + 1}:');
    out.write('\n');
    // Without a file upstream has an undefined line (not a null one).
    if (line == null && hasLocation) return out.toString();
    final lines = <String>[];
    if (extract.isNotEmpty) {
      if (!isWarning && extract[0] != null) lines.add('${line! - 1} ${extract[0]}');
      if (extract[1] != null) lines.add('$line ${extract[1]}');
      if (!isWarning && extract[2] != null) lines.add('${line! + 1} ${extract[2]}');
    }
    out
      ..write(lines.join('\n'))
      ..write('\n');
    return out.toString();
  }
}
