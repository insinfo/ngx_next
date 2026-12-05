// Open text documents, kept in sync with the client (full and incremental
// `textDocument/didChange`).
//
// Positions are LSP positions in UTF-16 code units, which is exactly how Dart
// indexes strings, so a position maps to a string offset with only a line
// table: no transcoding. Line terminators are `\n`, `\r\n` and `\r` (LSP).
import 'dart:collection';

import 'json_rpc.dart';
import 'uri.dart';

/// One open document.
class TextDocument {
  TextDocument(this.uri, this.languageId, this.version, String text) : _text = text;

  final String uri;
  final String languageId;
  int version;
  String _text;
  List<int>? _lineStarts;

  /// File system path of [uri], or null for non-`file:` documents.
  late final String? path = uriToPath(uri);

  String get text => _text;

  List<int> get _lines => _lineStarts ??= computeLineStarts(_text);

  int get lineCount => _lines.length;

  /// Offset of the start of [line] (clamped to the document).
  int lineStart(int line) {
    final lines = _lines;
    if (line < 0) return 0;
    if (line >= lines.length) return _text.length;
    return lines[line];
  }

  /// Offset of the end of [line], excluding its terminator.
  int lineEnd(int line) {
    final lines = _lines;
    if (line < 0) return 0;
    if (line >= lines.length) return _text.length;
    var end = line + 1 < lines.length ? lines[line + 1] : _text.length;
    if (end > lines[line] && _text.codeUnitAt(end - 1) == 0x0A) end--;
    if (end > lines[line] && _text.codeUnitAt(end - 1) == 0x0D) end--;
    return end;
  }

  /// Converts a (line, UTF-16 character) position to an offset. Positions
  /// past the end of a line resolve to the end of that line, positions past
  /// the last line to the end of the document (LSP semantics).
  int offsetAt(int line, int character) {
    if (line < 0) return 0;
    if (line >= _lines.length) return _text.length;
    final start = lineStart(line);
    final end = lineEnd(line);
    if (character <= 0) return start;
    final offset = start + character;
    return offset > end ? end : offset;
  }

  /// Converts an offset to a (line, character) pair.
  ({int line, int character}) positionAt(int offset) {
    if (offset < 0) offset = 0;
    if (offset > _text.length) offset = _text.length;
    final lines = _lines;
    var lo = 0;
    var hi = lines.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (lines[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return (line: lo, character: offset - lines[lo]);
  }

  /// Clamps a position into the document (same rules as [offsetAt]).
  ({int line, int character}) normalize(int line, int character) => positionAt(offsetAt(line, character));

  /// Applies `TextDocumentContentChangeEvent`s in order.
  void applyChanges(List<Object?> changes, int newVersion) {
    for (final change in changes) {
      if (change is! Map<String, Object?>) throw ResponseError(ErrorCodes.invalidParams, 'Invalid content change');
      final text = change['text'];
      if (text is! String) throw ResponseError(ErrorCodes.invalidParams, 'Content change without text');
      final range = change['range'];
      if (range == null) {
        _text = text;
      } else {
        final r = _rangeOffsets(range);
        _text = _text.replaceRange(r.$1, r.$2, text);
      }
      _lineStarts = null;
    }
    version = newVersion;
  }

  (int, int) _rangeOffsets(Object? range) {
    if (range is! Map<String, Object?>) throw ResponseError(ErrorCodes.invalidParams, 'Invalid range');
    final start = _offsetOf(range['start']);
    final end = _offsetOf(range['end']);
    return start <= end ? (start, end) : (end, start);
  }

  int _offsetOf(Object? position) {
    if (position is! Map<String, Object?>) throw ResponseError(ErrorCodes.invalidParams, 'Invalid position');
    final line = position['line'];
    final character = position['character'];
    if (line is! int || character is! int) throw ResponseError(ErrorCodes.invalidParams, 'Invalid position');
    return offsetAt(line, character);
  }
}

/// Offsets at which each line of [text] starts.
List<int> computeLineStarts(String text) {
  final starts = <int>[0];
  final n = text.length;
  for (var i = 0; i < n; i++) {
    final c = text.codeUnitAt(i);
    if (c == 0x0D) {
      if (i + 1 < n && text.codeUnitAt(i + 1) == 0x0A) i++;
      starts.add(i + 1);
    } else if (c == 0x0A) {
      starts.add(i + 1);
    }
  }
  return starts;
}

/// The open documents, by URI, with a most-recently-used order.
class DocumentStore {
  // LinkedHashMap keeps insertion order; touching a document re-inserts it so
  // that iteration in reverse yields the most recently used first.
  final _byUri = LinkedHashMap<String, TextDocument>();
  final _uriByPath = <String, String>{};

  TextDocument? operator [](String uri) => _byUri[uri];

  TextDocument? byPath(String path) {
    final uri = _uriByPath[path];
    return uri == null ? null : _byUri[uri];
  }

  bool get isEmpty => _byUri.isEmpty;

  Iterable<TextDocument> get all => _byUri.values;

  /// Open documents, most recently used first.
  List<TextDocument> get mostRecentlyUsed => _byUri.values.toList().reversed.toList();

  void open(TextDocument document) {
    _byUri.remove(document.uri);
    _byUri[document.uri] = document;
    final path = document.path;
    if (path != null) _uriByPath[path] = document.uri;
  }

  TextDocument? close(String uri) {
    final document = _byUri.remove(uri);
    final path = document?.path;
    if (path != null && _uriByPath[path] == uri) _uriByPath.remove(path);
    return document;
  }

  /// Marks [uri] as most recently used.
  void touch(String uri) {
    final document = _byUri.remove(uri);
    if (document != null) _byUri[uri] = document;
  }

  /// The URI to report for [path]: the client's own spelling when the file is
  /// open (so URIs round-trip byte for byte), else a canonical `file:` URI.
  String uriForPath(String path) => _uriByPath[path] ?? pathToUri(path);
}
