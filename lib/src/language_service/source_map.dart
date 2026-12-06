// Offset bookkeeping: LSP positions <-> file offsets. The inline template
// offsets <-> Dart source offsets mapping (`decodeDartStringLiteral`) lives
// in the compiler (`dart_scanner/literal_offsets.dart`), which also maps the
// template spans of generated code; it is re-exported here.
library;

import 'api.dart';

export '../compiler/dart_scanner/literal_offsets.dart';

/// Line starts of a text, for offset <-> (line, UTF-16 column) conversion.
class LineIndex {
  LineIndex(this.text) : _starts = _computeStarts(text);

  final String text;
  final List<int> _starts;

  static List<int> _computeStarts(String text) {
    final starts = <int>[0];
    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x0A) {
        starts.add(i + 1);
      } else if (c == 0x0D) {
        if (i + 1 < text.length && text.codeUnitAt(i + 1) == 0x0A) i++;
        starts.add(i + 1);
      }
    }
    return starts;
  }

  int get lineCount => _starts.length;

  int lineStart(int line) => _starts[line.clamp(0, _starts.length - 1)];

  /// The (line, column) of [offset] (clamped to the text).
  LsPosition positionOf(int offset) {
    if (offset < 0) offset = 0;
    if (offset > text.length) offset = text.length;
    var lo = 0;
    var hi = _starts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_starts[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return LsPosition(lo, offset - _starts[lo]);
  }

  /// The offset of [pos] (clamped to its line and to the text).
  int offsetOf(LsPosition pos) {
    if (pos.line < 0) return 0;
    if (pos.line >= _starts.length) return text.length;
    final start = _starts[pos.line];
    final next = pos.line + 1 < _starts.length ? _starts[pos.line + 1] : text.length + 1;
    var lineEnd = next - 1;
    // Exclude the line terminator.
    if (pos.line + 1 < _starts.length) {
      lineEnd = next;
      while (lineEnd > start && (text.codeUnitAt(lineEnd - 1) == 0x0A || text.codeUnitAt(lineEnd - 1) == 0x0D)) {
        lineEnd--;
      }
    } else {
      lineEnd = text.length;
    }
    final o = start + pos.character;
    return o > lineEnd ? lineEnd : (o < start ? start : o);
  }

  LsRange rangeOf(int start, int end) => LsRange(positionOf(start), positionOf(end));
}

