// Offset bookkeeping: LSP positions <-> file offsets, and inline template
// offsets <-> Dart source offsets.
//
// Angular parses inline templates straight from the TypeScript source with
// `escapedString: true` and a lexer `range`, which keeps spans absolute but
// is only exact for templates without escapes. Here the string literal is
// decoded exactly like the Dart scanner does (escapes, raw strings, triple
// quotes, the dropped first line break, adjacent literals) while recording
// the source offset of every decoded code unit, so any template span maps
// back precisely.
library;

import 'api.dart';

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

/// Maps offsets of a decoded inline template to offsets of the Dart source.
class TemplateSourceMap {
  TemplateSourceMap._(this._offsets, this.contentStart, this.contentEnd, this._pieceBreaks);

  /// Identity mapping (external templates).
  TemplateSourceMap.identity(int length)
      : _offsets = null,
        _pieceBreaks = const {},
        contentStart = 0,
        contentEnd = length;

  /// Source offset of every decoded code unit, plus one trailing entry for
  /// the end of the template. Null for the identity mapping.
  final List<int>? _offsets;

  /// Decoded index of the first code unit of every adjacent literal after
  /// the first → content end of the previous literal.
  final Map<int, int> _pieceBreaks;

  /// Source offset of the first template character and the end of the last
  /// literal's content (before its closing quotes).
  final int contentStart;
  final int contentEnd;

  bool get isIdentity => _offsets == null;

  int get templateLength => _offsets == null ? contentEnd : _offsets.length - 1;

  /// File offset of template offset [t].
  int toFile(int t) {
    final o = _offsets;
    if (o == null) return t;
    if (t <= 0) return o.isEmpty ? contentStart : o[0];
    if (t >= o.length - 1) return o[o.length - 1];
    return o[t];
  }

  /// End file offset of a template range ending at [t] (exclusive end): the
  /// source end of the code unit before [t], so that a range never swallows
  /// the following escape sequence or literal boundary.
  int toFileEnd(int t) {
    final o = _offsets;
    if (o == null) return t;
    if (t <= 0) return toFile(0);
    final brk = _pieceBreaks[t];
    if (brk != null) return brk;
    if (t >= o.length - 1) return o[o.length - 1];
    return o[t];
  }

  /// Template offset of file offset [f], or null when [f] is outside the
  /// template's literal content. Offsets inside an escape sequence map to
  /// the decoded character.
  int? toTemplate(int f) {
    final o = _offsets;
    if (o == null) return (f < 0 || f > contentEnd) ? null : f;
    if (o.isEmpty) return null;
    if (f < o[0] || f > o[o.length - 1]) return null;
    var lo = 0;
    var hi = o.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (o[mid] <= f) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// Whether template range [start, end) maps to a contiguous source range
  /// whose text equals the template text (no escapes or literal breaks
  /// inside). Text edits are only safe on such ranges.
  bool isVerbatim(int start, int end) {
    final o = _offsets;
    if (o == null || end <= start) return true;
    for (var i = start; i + 1 < end && i + 1 < o.length; i++) {
      if (o[i + 1] != o[i] + 1) return false;
    }
    return toFileEnd(end) - toFile(start) == end - start;
  }
}

/// Result of decoding the string literal of an inline template.
class DecodedLiteral {
  DecodedLiteral(this.value, this.map, {required this.isRaw, required this.quote});

  final String value;
  final TemplateSourceMap map;

  /// Whether every piece was a raw string.
  final bool isRaw;

  /// The quote style of the first piece (`'''`, `"""`, `'`, `"`).
  final String quote;
}

/// Decodes the (possibly adjacent) Dart string literal(s) of [source]
/// starting at [start] and ending before [end], mirroring the dependency-free
/// Dart scanner (`dart_scanner/parser.dart` `_decodeStrings`).
DecodedLiteral decodeDartStringLiteral(String source, int start, int end) {
  final buf = StringBuffer();
  final offsets = <int>[];
  var allRaw = true;
  String? firstQuote;
  var i = start;
  var contentStart = -1;
  var contentEnd = start;
  final pieceBreaks = <int, int>{};
  while (i < end) {
    // Skip whitespace and comments between adjacent literals.
    final c = source.codeUnitAt(i);
    if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
      i++;
      continue;
    }
    if (c == 0x2F && i + 1 < end && source.codeUnitAt(i + 1) == 0x2F) {
      while (i < end && source.codeUnitAt(i) != 0x0A) {
        i++;
      }
      continue;
    }
    if (c == 0x2F && i + 1 < end && source.codeUnitAt(i + 1) == 0x2A) {
      final close = source.indexOf('*/', i + 2);
      i = close < 0 ? end : close + 2;
      continue;
    }
    var p = i;
    final raw = c == 0x72 || c == 0x52;
    if (raw) p++;
    if (p >= end) break;
    final q = source.codeUnitAt(p);
    if (q != 0x27 && q != 0x22) break;
    final triple = p + 2 < end && source.codeUnitAt(p + 1) == q && source.codeUnitAt(p + 2) == q;
    final ql = triple ? 3 : 1;
    firstQuote ??= String.fromCharCode(q) * ql;
    var cs = p + ql;
    // Find the closing quotes.
    var ce = cs;
    var x = cs;
    var closed = false;
    while (x < end) {
      final ch = source.codeUnitAt(x);
      if (!raw && ch == 0x5C) {
        x += 2;
        continue;
      }
      if (ch == q) {
        if (!triple) {
          ce = x;
          closed = true;
          break;
        }
        if (x + 2 < end && source.codeUnitAt(x + 1) == q && source.codeUnitAt(x + 2) == q) {
          ce = x;
          closed = true;
          break;
        }
      }
      if (!triple && (ch == 0x0A || ch == 0x0D)) {
        ce = x;
        break;
      }
      x++;
    }
    if (!closed && x >= end) ce = end;
    if (triple) {
      // Whitespace then a line break right after the opening quotes is not
      // part of the value.
      var y = cs;
      while (y < ce) {
        final ch = source.codeUnitAt(y);
        if (ch == 0x20 || ch == 0x09) {
          y++;
        } else {
          break;
        }
      }
      if (y < ce && source.codeUnitAt(y) == 0x0D) {
        y++;
        if (y < ce && source.codeUnitAt(y) == 0x0A) y++;
        cs = y;
      } else if (y < ce && source.codeUnitAt(y) == 0x0A) {
        cs = y + 1;
      }
    }
    if (contentStart < 0) {
      contentStart = cs;
    } else {
      pieceBreaks[offsets.length] = contentEnd;
    }
    if (!raw) allRaw = false;
    if (raw) {
      for (var k = cs; k < ce; k++) {
        buf.writeCharCode(source.codeUnitAt(k));
        offsets.add(k);
      }
    } else {
      var k = cs;
      while (k < ce) {
        final ch = source.codeUnitAt(k);
        if (ch == 0x5C) {
          k = _decodeEscape(source, k, ce, buf, offsets);
        } else {
          buf.writeCharCode(ch);
          offsets.add(k);
          k++;
        }
      }
    }
    contentEnd = ce;
    i = closed ? ce + ql : ce;
  }
  if (contentStart < 0) contentStart = start;
  offsets.add(contentEnd);
  return DecodedLiteral(
    buf.toString(),
    TemplateSourceMap._(offsets, contentStart, contentEnd, pieceBreaks),
    isRaw: allRaw,
    quote: firstQuote ?? "'",
  );
}

int _decodeEscape(String src, int x, int ce, StringBuffer buf, List<int> offsets) {
  void emit(int code) {
    if (code > 0x10FFFF || code < 0) code = 0xFFFD;
    final before = buf.length;
    buf.writeCharCode(code);
    for (var k = before; k < buf.length; k++) {
      offsets.add(x);
    }
  }

  if (x + 1 >= ce) {
    emit(0x5C);
    return ce;
  }
  final c = src.codeUnitAt(x + 1);
  int? code;
  var next = x + 2;
  switch (c) {
    case 0x6E:
      code = 0x0A;
    case 0x72:
      code = 0x0D;
    case 0x74:
      code = 0x09;
    case 0x62:
      code = 0x08;
    case 0x66:
      code = 0x0C;
    case 0x76:
      code = 0x0B;
    case 0x78:
      if (x + 4 <= ce) {
        code = int.tryParse(src.substring(x + 2, x + 4), radix: 16);
        if (code != null) next = x + 4;
      }
      code ??= 0x78;
    case 0x75:
      if (x + 2 < ce && src.codeUnitAt(x + 2) == 0x7B) {
        final close = src.indexOf('}', x + 3);
        if (close > 0 && close < ce) {
          code = int.tryParse(src.substring(x + 3, close), radix: 16);
          if (code != null) next = close + 1;
        }
      } else if (x + 6 <= ce) {
        code = int.tryParse(src.substring(x + 2, x + 6), radix: 16);
        if (code != null) next = x + 6;
      }
      code ??= 0x75;
    case 0x0D:
      code = 0x0D;
      if (x + 2 < ce && src.codeUnitAt(x + 2) == 0x0A) {
        emit(0x0D);
        code = 0x0A;
        next = x + 3;
      }
    default:
      code = c;
  }
  emit(code);
  return next;
}

/// Escapes [text] so that it decodes to itself inside a Dart string literal
/// delimited by [quote] (raw literals cannot escape, so only text without
/// the quote is accepted there; callers check [canInsertVerbatim] first).
String escapeForDartLiteral(String text, {required String quote, required bool isRaw}) {
  if (isRaw) return text;
  final b = StringBuffer();
  final q = quote.codeUnitAt(0);
  final triple = quote.length == 3;
  for (var i = 0; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (c == 0x5C || c == 0x24) {
      b.write(r'\');
      b.writeCharCode(c);
    } else if (c == q && (!triple || (i + 2 < text.length && text.codeUnitAt(i + 1) == q))) {
      b.write(r'\');
      b.writeCharCode(c);
    } else if (!triple && c == 0x0A) {
      b.write(r'\n');
    } else if (!triple && c == 0x0D) {
      b.write(r'\r');
    } else {
      b.writeCharCode(c);
    }
  }
  return b.toString();
}

/// Whether [text] can be inserted into a raw literal delimited by [quote]
/// without changing its meaning.
bool canInsertVerbatim(String text, {required String quote}) =>
    !text.contains(quote) && (quote.length == 3 || !(text.contains('\n') || text.contains('\r')));
