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

const int _open = 0x01;
const int _openEnd = 0x02;
const int _close = 0x03;
const int _closeEnd = 0x04;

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
    final out = StringBuffer();
    // Generated offsets of the open spans: id -> start.
    final stack = <(int id, int start)>[];
    final spans = <(int start, int end, int id)>[];
    var i = 0;
    var copied = 0;
    final n = text.length;
    while (i < n) {
      final c = text.codeUnitAt(i);
      if (c != _open && c != _close) {
        i++;
        continue;
      }
      // Parse `\x01<id>\x02` or `\x03<id>\x04`.
      var j = i + 1;
      var id = 0;
      while (j < n) {
        final d = text.codeUnitAt(j);
        if (d < 0x30 || d > 0x39) break;
        id = id * 10 + (d - 0x30);
        j++;
      }
      final terminator = c == _open ? _openEnd : _closeEnd;
      final valid = j > i + 1 &&
          j < n &&
          text.codeUnitAt(j) == terminator &&
          id < _targets.length &&
          (c == _open || (stack.isNotEmpty && stack.last.$1 == id));
      if (!valid) {
        i++;
        continue;
      }
      out.write(text.substring(copied, i));
      if (c == _open) {
        stack.add((id, out.length));
      } else {
        final (_, start) = stack.removeLast();
        if (out.length > start) spans.add((start, out.length, id));
      }
      i = j + 1;
      copied = i;
    }
    if (copied == 0) return (code: text, map: GeneratedSourceMap._fromSpans(text, const [], _targets));
    out.write(text.substring(copied));
    final code = out.toString();
    return (code: code, map: GeneratedSourceMap._fromSpans(code, spans, _targets));
  }
}

/// Converts offsets of a text to 1-based lines and columns.
class _Lines {
  _Lines(String text) {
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
/// Serialized ([encode]) as JSON:
///
///     {"version": 1, "fingerprint": <of the generated code>,
///      "sources": [<template files>],
///      "spans": [line, column, endLine, endColumn,
///                source, line, column, endLine, endColumn, ...]}
///
/// Nine integers per span, ordered by generated start: the generated range
/// (1-based lines and columns, end exclusive), the index of the template
/// file in `sources` and the template range. Lines and columns are stored
/// rather than offsets, so a diagnostic (`file:line:column`) maps without
/// reading the generated file or the template.
class GeneratedSourceMap {
  GeneratedSourceMap(this.sources, this.spans, {this.fingerprint});

  factory GeneratedSourceMap._fromSpans(
      String code, List<(int, int, int)> spans, List<SourceSpanTarget> targets) {
    final sources = <String>[];
    final sourceIndex = <String, int>{};
    final generated = _Lines(code);
    final templates = <String, _Lines>{};
    final sorted = [...spans]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : b.$2 - a.$2);
    final data = <int>[];
    // Nested spans with the same range and target add nothing.
    final seen = <(int, int, String, int, int)>{};
    for (final (start, end, id) in sorted) {
      final t = targets[id];
      if (!seen.add((start, end, t.path, t.start, t.end))) continue;
      final lines = templates[t.path] ??= _Lines(t.text);
      final (gl, gc) = generated.of(start);
      final (gel, gec) = generated.of(end);
      final (sl, sc) = lines.of(t.start);
      final (sel, sec) = lines.of(t.end < t.start ? t.start : t.end);
      final source = sourceIndex.putIfAbsent(t.path, () {
        sources.add(t.path);
        return sources.length - 1;
      });
      data.addAll([gl, gc, gel, gec, source, sl, sc, sel, sec]);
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

  /// The JSON form (see the class comment); [relativize] turns the
  /// absolute template paths into what is stored.
  String encode({required String fingerprint, String Function(String path)? relativize}) => jsonEncode({
        'version': 1,
        'fingerprint': fingerprint,
        'sources': [for (final s in sources) relativize == null ? s : relativize(s)],
        'spans': spans,
      });

  /// Reads the JSON form; null when it is not a map of this version.
  static GeneratedSourceMap? decode(String json) {
    try {
      final m = jsonDecode(json);
      if (m is! Map<String, Object?> || m['version'] != 1) return null;
      final spans = (m['spans'] as List).cast<int>();
      if (spans.length % _stride != 0) return null;
      return GeneratedSourceMap((m['sources'] as List).cast<String>(), spans, fingerprint: m['fingerprint'] as String?);
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }
}
