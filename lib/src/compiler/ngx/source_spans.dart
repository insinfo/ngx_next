// Template source spans of generated code.
//
// ngx_next leaves the type checking of template expressions to the Dart
// type checker (the analyzer, or the front end of the Dart compilers), which
// reports the errors in the generated `.ngx.dart` code. Angular's
// type-check blocks carry span comments (`/*12,20*/`) that map TypeScript
// diagnostics back to the template; here the generator records, for every
// emitted template expression, sub-expression, binding, listener and input
// assignment, the template source span it comes from, and the build writes
// them to a sidecar file that is never read by the Dart tools
// ([GeneratedSourceMap], `.dart_tool/ngx/template_maps/`), so the generated
// code the compilers process is not made any larger.
//
// While a library is generated, recorded code is wrapped in markers (control
// characters that generated code never contains: every string literal the
// generator writes escapes them, see `dartString`); [SourceSpanRecorder.strip]
// removes them from the finished library and records where each span ended
// up. Markers survive any assembly of the code strings, so only the places
// that produce template code have to annotate it.
library;

import 'dart:convert';
import 'dart:typed_data';

/// A location in a template (inline: the Dart file of the component; an
/// external template: its file) that generated code maps back to.
class SourceSpanTarget {
  SourceSpanTarget(this.path, this.start, this.end, this.text);

  /// Absolute path of the file.
  final String path;

  /// Offsets of the span in [text] (the content of [path]).
  final int start;
  final int end;
  final String text;
}

/// The template location of a span of generated code.
class TemplateLocation {
  const TemplateLocation(this.path, this.line, this.column, this.endLine, this.endColumn);

  /// Path of the template's file (as stored by the map: absolute, or
  /// relative to the package root once decoded with a root, see
  /// [GeneratedSourceMap.decode]).
  final String path;

  /// 1-based line and column (UTF-16 code units) of the start of the span,
  /// and of its (exclusive) end.
  final int line;
  final int column;
  final int endLine;
  final int endColumn;

  @override
  String toString() => '$path:$line:$column';
}

// Markers: `\x01<id>\x02` opens span <id>, `\x03<id>\x04` closes it.
const int _open = 0x01;
const int _openEnd = 0x02;
const int _closeEnd = 0x04;

final RegExp _marker = RegExp(r'[\x01\x03][0-9]+[\x02\x04]');

/// Records the template spans of the code generated for one library (see
/// the library comment).
class SourceSpanRecorder {
  final List<SourceSpanTarget> _targets = [];

  /// Forgets the spans of the previous library.
  void reset() => _targets.clear();

  /// Whether nothing was recorded since [reset].
  bool get isEmpty => _targets.isEmpty;

  /// The marker opening a span of [target]; the span ends at [close] with
  /// the same id.
  ({String marker, int id}) open(SourceSpanTarget target) {
    final id = _targets.length;
    _targets.add(target);
    return (marker: '\x01$id\x02', id: id);
  }

  /// The marker closing the span [id] (see [open]).
  String close(int id) => '\x03$id\x04';

  /// [code] wrapped in the markers of a span of [target] (unchanged when
  /// empty).
  String wrap(String code, SourceSpanTarget target) {
    if (code.isEmpty) return code;
    final o = open(target);
    return '${o.marker}$code${close(o.id)}';
  }

  /// Removes the markers from [text] and returns the code and the map of
  /// the spans in it. A marker that does not match the recorded spans (a
  /// control character of the source copied verbatim, e.g. in an import
  /// URI) is kept as text.
  ({String code, GeneratedSourceMap map}) strip(String text) {
    // The spans in the order they open: by start, an enclosing span before
    // the spans it contains (the order of the map). Offsets in the code
    // without markers.
    final starts = <int>[];
    final ends = <int>[];
    final ids = <int>[];
    // Indexes (in [starts]) of the spans still open.
    final stack = <int>[];
    // Ranges of the valid markers in [text], to remove.
    final markers = <int>[];
    var removed = 0;
    var invalid = false;
    // The regular expression engine finds the markers much faster than a
    // loop over the code units.
    for (final m in _marker.allMatches(text)) {
      final i = m.start;
      final j = m.end - 1;
      final c = text.codeUnitAt(i);
      var id = 0;
      for (var k = i + 1; k < j; k++) {
        id = id * 10 + (text.codeUnitAt(k) - 0x30);
      }
      final valid = text.codeUnitAt(j) == (c == _open ? _openEnd : _closeEnd) &&
          id < _targets.length &&
          (c == _open || (stack.isNotEmpty && ids[stack.last] == id));
      if (!valid) {
        invalid = true;
        continue;
      }
      if (c == _open) {
        stack.add(starts.length);
        starts.add(i - removed);
        ends.add(-1);
        ids.add(id);
      } else {
        ends[stack.removeLast()] = i - removed;
      }
      markers
        ..add(i)
        ..add(j + 1);
      removed += j + 1 - i;
    }
    if (markers.isEmpty) return (code: text, map: GeneratedSourceMap._fromSpans(text, const [], const [], const [], _targets));
    final String code;
    if (!invalid) {
      code = text.replaceAll(_marker, '');
    } else {
      // Keep the markers that are not ours.
      final out = StringBuffer();
      var copied = 0;
      for (var k = 0; k < markers.length; k += 2) {
        out.write(text.substring(copied, markers[k]));
        copied = markers[k + 1];
      }
      out.write(text.substring(copied));
      code = out.toString();
    }
    return (code: code, map: GeneratedSourceMap._fromSpans(code, starts, ends, ids, _targets));
  }
}

/// Converts offsets of a text to 1-based lines and columns.
class _Lines {
  _Lines(String text) {
    if (!text.contains('\r')) {
      // `indexOf` scans natively.
      for (var i = text.indexOf('\n'); i >= 0; i = text.indexOf('\n', i + 1)) {
        _starts.add(i + 1);
      }
      return;
    }
    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x0A) {
        _starts.add(i + 1);
      } else if (c == 0x0D) {
        if (i + 1 < text.length && text.codeUnitAt(i + 1) == 0x0A) i++;
        _starts.add(i + 1);
      }
    }
  }

  final List<int> _starts = [0];

  (int, int) of(int offset) {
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
    return (lo + 1, offset - _starts[lo] + 1);
  }
}

/// Where the template spans of a generated library ended up: per span, its
/// range in the generated code and its template location.
///
/// In memory, nine integers per span, ordered by generated start: the
/// generated range (1-based lines and columns, end exclusive), the index of
/// the template file in [sources] and the template range. Lines and columns
/// are stored rather than offsets, so a diagnostic (`file:line:column`) maps
/// without reading the generated file or the template.
///
/// Serialized ([encode]) as bytes: `NGXM`, the format version (2), the
/// fingerprint of the generated code, the template files, the number of
/// spans, then per span its nine integers as LEB128 numbers, delta-encoded
/// against the previous span (the generated start line, and column on the
/// same line; the template start line and column) or against the span's
/// own start (end lines). Signed deltas are zigzag-encoded; strings are
/// UTF-8 with their length. A map is about a third of the size of the same
/// integers as JSON, and is faster to write and read.
class GeneratedSourceMap {
  GeneratedSourceMap(this.sources, this.spans, {this.fingerprint});

  /// The map of [code] from the spans opened at [starts] (ordered, an
  /// enclosing span first), ending at [ends] (-1: never closed), recorded
  /// for [targets] by [ids].
  factory GeneratedSourceMap._fromSpans(
      String code, List<int> starts, List<int> ends, List<int> ids, List<SourceSpanTarget> targets) {
    final sources = <String>[];
    final sourceIndex = <String, int>{};
    final generated = _Lines(code);
    final templates = <String, _Lines>{};
    final data = <int>[];
    // Lines of the starts (in order): a cursor over the line starts.
    var line = 0;
    final lineStarts = generated._starts;
    // Indexes (in [starts]) of the spans kept with the previous range.
    final sameRange = <int>[];
    for (var i = 0; i < starts.length; i++) {
      final start = starts[i], end = ends[i];
      if (end <= start) continue;
      final t = targets[ids[i]];
      // Nested spans with the same range and target add nothing (spans with
      // the same range open one after the other).
      if (sameRange.isNotEmpty && (starts[sameRange.first] != start || ends[sameRange.first] != end)) sameRange.clear();
      if (sameRange.any((k) {
        final o = targets[ids[k]];
        return o.start == t.start && o.end == t.end && o.path == t.path;
      })) {
        continue;
      }
      sameRange.add(i);
      while (line + 1 < lineStarts.length && lineStarts[line + 1] <= start) {
        line++;
      }
      final lines = templates[t.path] ??= _Lines(t.text);
      final (gel, gec) = generated.of(end);
      final (sl, sc) = lines.of(t.start);
      final (sel, sec) = lines.of(t.end < t.start ? t.start : t.end);
      var source = sourceIndex[t.path];
      if (source == null) {
        source = sourceIndex[t.path] = sources.length;
        sources.add(t.path);
      }
      data
        ..add(line + 1)
        ..add(start - lineStarts[line] + 1)
        ..add(gel)
        ..add(gec)
        ..add(source)
        ..add(sl)
        ..add(sc)
        ..add(sel)
        ..add(sec);
    }
    return GeneratedSourceMap(sources, data);
  }

  /// Template files, indexed by the spans.
  final List<String> sources;

  /// Nine integers per span (see the class comment).
  final List<int> spans;

  /// Fingerprint of the generated code the map describes (set by the build
  /// when it writes the map; a map whose fingerprint does not match the
  /// generated file is stale).
  final String? fingerprint;

  static const int _stride = 9;

  int get length => spans.length ~/ _stride;

  bool get isEmpty => spans.isEmpty;

  /// The template location of the innermost span containing the generated
  /// position [line]:[column] (1-based), or null when no span contains it.
  TemplateLocation? lookup(int line, int column) {
    int? best;
    for (var k = 0; k < spans.length; k += _stride) {
      final sl = spans[k], sc = spans[k + 1];
      // Ordered by start: no later span contains the position.
      if (sl > line || (sl == line && sc > column)) break;
      final el = spans[k + 2], ec = spans[k + 3];
      if (el < line || (el == line && ec <= column)) continue;
      // Starts after (or with) the best so far, so it is nested in it.
      best = k;
    }
    if (best == null) return null;
    final s = spans;
    return TemplateLocation(sources[s[best + 4]], s[best + 5], s[best + 6], s[best + 7], s[best + 8]);
  }

  /// The template location of the outermost span containing the generated
  /// position [line]:[column]: the component whose template the code
  /// belongs to (its class name), or null.
  TemplateLocation? componentAt(int line, int column) {
    for (var k = 0; k < spans.length; k += _stride) {
      final sl = spans[k], sc = spans[k + 1];
      if (sl > line || (sl == line && sc > column)) break;
      final el = spans[k + 2], ec = spans[k + 3];
      if (el < line || (el == line && ec <= column)) continue;
      final s = spans;
      return TemplateLocation(sources[s[k + 4]], s[k + 5], s[k + 6], s[k + 7], s[k + 8]);
    }
    return null;
  }

  /// The template locations of the spans, in order (for tests and tools).
  Iterable<({int line, int column, int endLine, int endColumn, TemplateLocation template})> get entries sync* {
    for (var k = 0; k < spans.length; k += _stride) {
      yield (
        line: spans[k],
        column: spans[k + 1],
        endLine: spans[k + 2],
        endColumn: spans[k + 3],
        template: TemplateLocation(sources[spans[k + 4]], spans[k + 5], spans[k + 6], spans[k + 7], spans[k + 8]),
      );
    }
  }

  /// The binary form (see the class comment); [relativize] turns the
  /// absolute template paths into what is stored.
  Uint8List encode({required String fingerprint, String Function(String path)? relativize}) {
    final w = _Writer()..bytes(_magic);
    w.string(fingerprint);
    w.uint(sources.length);
    for (final s in sources) {
      w.string(relativize == null ? s : relativize(s));
    }
    w.uint(length);
    var line = 1, column = 1, sourceLine = 1, sourceColumn = 1;
    for (var k = 0; k < spans.length; k += _stride) {
      final gl = spans[k], gc = spans[k + 1], gel = spans[k + 2], gec = spans[k + 3];
      final src = spans[k + 4], sl = spans[k + 5], sc = spans[k + 6], sel = spans[k + 7], sec = spans[k + 8];
      w
        ..sint(gl - line)
        ..sint(gl == line ? gc - column : gc)
        ..sint(gel - gl)
        ..uint(gec)
        ..uint(src)
        ..sint(sl - sourceLine)
        ..sint(sc - sourceColumn)
        ..sint(sel - sl)
        ..uint(sec);
      line = gl;
      column = gc;
      sourceLine = sl;
      sourceColumn = sc;
    }
    return w.takeBytes();
  }

  /// Reads the binary form; null when it is not a map of this version (or
  /// is truncated).
  static GeneratedSourceMap? decode(Uint8List bytes) {
    final r = _Reader(bytes);
    for (final b in _magic) {
      if (r.byte() != b) return null;
    }
    final fingerprint = r.string();
    final sourceCount = r.uint();
    if (fingerprint == null || sourceCount == null) return null;
    final sources = <String>[];
    for (var i = 0; i < sourceCount; i++) {
      final s = r.string();
      if (s == null) return null;
      sources.add(s);
    }
    final count = r.uint();
    if (count == null || count > bytes.length) return null;
    final spans = List<int>.filled(count * _stride, 0);
    var line = 1, column = 1, sourceLine = 1, sourceColumn = 1;
    for (var k = 0; k < spans.length; k += _stride) {
      final dl = r.sint(), c = r.sint(), del = r.sint(), gec = r.uint(), src = r.uint();
      final dsl = r.sint(), dsc = r.sint(), dsel = r.sint(), sec = r.uint();
      if (sec == null || dl == null || c == null || del == null || gec == null || src == null) return null;
      if (dsl == null || dsc == null || dsel == null || src >= sources.length) return null;
      final gl = line + dl;
      final gc = dl == 0 ? column + c : c;
      final sl = sourceLine + dsl;
      final sc = sourceColumn + dsc;
      spans
        ..[k] = gl
        ..[k + 1] = gc
        ..[k + 2] = gl + del
        ..[k + 3] = gec
        ..[k + 4] = src
        ..[k + 5] = sl
        ..[k + 6] = sc
        ..[k + 7] = sl + dsel
        ..[k + 8] = sec;
      line = gl;
      column = gc;
      sourceLine = sl;
      sourceColumn = sc;
    }
    if (!r.atEnd) return null;
    return GeneratedSourceMap(sources, spans, fingerprint: fingerprint);
  }

  /// `NGXM` and the format version.
  static const List<int> _magic = [0x4E, 0x47, 0x58, 0x4D, 2];
}

/// Writes LEB128 integers (signed ones zigzag-encoded) and UTF-8 strings.
class _Writer {
  Uint8List _buffer = Uint8List(1024);
  int _length = 0;

  void _byte(int b) {
    if (_length == _buffer.length) {
      _buffer = Uint8List(_buffer.length * 2)..setRange(0, _length, _buffer);
    }
    _buffer[_length++] = b;
  }

  void bytes(List<int> bytes) => bytes.forEach(_byte);

  void uint(int v) {
    while (v >= 0x80) {
      _byte((v & 0x7F) | 0x80);
      v >>= 7;
    }
    _byte(v);
  }

  void sint(int v) => uint(v >= 0 ? v << 1 : ((-v) << 1) - 1);

  void string(String s) {
    final b = utf8.encode(s);
    uint(b.length);
    bytes(b);
  }

  Uint8List takeBytes() => Uint8List.sublistView(_buffer, 0, _length);
}

/// Reads what [_Writer] writes; null past the end.
class _Reader {
  _Reader(this._bytes);

  final Uint8List _bytes;
  int _i = 0;

  bool get atEnd => _i == _bytes.length;

  int? byte() => _i < _bytes.length ? _bytes[_i++] : null;

  int? uint() {
    var v = 0;
    var shift = 0;
    while (_i < _bytes.length && shift < 63) {
      final b = _bytes[_i++];
      v |= (b & 0x7F) << shift;
      if (b < 0x80) return v;
      shift += 7;
    }
    return null;
  }

  int? sint() {
    final v = uint();
    if (v == null) return null;
    return v.isEven ? v >> 1 : -((v + 1) >> 1);
  }

  String? string() {
    final n = uint();
    if (n == null || n > _bytes.length - _i) return null;
    try {
      return utf8.decode(Uint8List.sublistView(_bytes, _i, _i += n));
    } on FormatException {
      return null;
    }
  }
}
