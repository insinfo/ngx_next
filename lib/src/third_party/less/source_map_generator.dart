// The part of `SourceMapGenerator` of the `source-map` package (0.6), which
// less.js uses, that it needs. Written for this port: the mappings are added in
// order.

import 'dart:convert';

/// A position of the output, and that of the source it comes from. The numbers
/// are 0-based.
typedef SourceMapping = ({
  int generatedLine,
  int generatedColumn,
  int source,
  int originalLine,
  int originalColumn,
});

class SourceMapGenerator {
  SourceMapGenerator({this.file});

  final String? file;
  final Map<String, int> _sources = {};
  final Map<String, String> _contents = {};
  final List<SourceMapping> mappings = [];

  /// The names of the files, in the order in which they were mapped.
  List<String> get sources => _sources.keys.toList();

  /// The texts of [sources]; null when there are none.
  List<String?>? get sourcesContent =>
      _contents.isEmpty ? null : [for (final source in _sources.keys) _contents[source]];

  void setSourceContent(String source, String content) => _contents[source] = content;

  void addMapping(String source, int generatedLine, int generatedColumn, int originalLine, int originalColumn) {
    final SourceMapping mapping = (
      generatedLine: generatedLine,
      generatedColumn: generatedColumn,
      source: _sources.putIfAbsent(source, () => _sources.length),
      originalLine: originalLine,
      originalColumn: originalColumn,
    );
    if (mappings.isEmpty || mappings.last != mapping) mappings.add(mapping);
  }

  String toJson() => jsonEncode({
        'version': 3,
        'sources': sources,
        'names': const <String>[],
        'mappings': _encodeMappings(),
        if (file != null) 'file': file,
        if (sourcesContent != null) 'sourcesContent': sourcesContent,
      });

  String _encodeMappings() {
    final out = StringBuffer();
    var line = 0;
    var column = 0;
    var source = 0;
    var originalLine = 0;
    var originalColumn = 0;
    var isFirst = true;
    for (final mapping in mappings) {
      while (line < mapping.generatedLine) {
        out.write(';');
        line++;
        column = 0;
        isFirst = true;
      }
      if (!isFirst) out.write(',');
      isFirst = false;
      _encode(out, mapping.generatedColumn - column);
      _encode(out, mapping.source - source);
      _encode(out, mapping.originalLine - originalLine);
      _encode(out, mapping.originalColumn - originalColumn);
      column = mapping.generatedColumn;
      source = mapping.source;
      originalLine = mapping.originalLine;
      originalColumn = mapping.originalColumn;
    }
    return out.toString();
  }

  static const String _digits = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

  /// Base 64 VLQ.
  static void _encode(StringBuffer out, int value) {
    var rest = value < 0 ? (-value << 1) | 1 : value << 1;
    do {
      final digit = rest & 31;
      rest >>= 5;
      out.writeCharCode(_digits.codeUnitAt(rest > 0 ? digit | 32 : digit));
    } while (rest > 0);
  }
}
