// Source map support for the esbuild CSS port: VLQ encoding, input source
// map parsing and lookup (esbuild `internal/sourcemap` and
// `js_parser/sourcemap_parser.go`), and the printer's chunk builder.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.
//
// Lines and columns are 0-based; columns count UTF-16 code units, like
// Mozilla's "source-map" library and esbuild.

import 'dart:convert';
import 'dart:typed_data';

const String _base64 =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

final Int8List _base64Values = () {
  final values = Int8List(128)..fillRange(0, 128, -1);
  for (var i = 0; i < _base64.length; i++) {
    values[_base64.codeUnitAt(i)] = i;
  }
  return values;
}();

void encodeVLQ(StringBuffer out, int value) {
  var vlq = value < 0 ? ((-value) << 1) | 1 : value << 1;

  // Handle the common case.
  if ((vlq >> 5) == 0) {
    out.writeCharCode(_base64.codeUnitAt(vlq & 31));
    return;
  }

  while (true) {
    var digit = vlq & 31;
    vlq >>= 5;

    // If there are still more digits in this value, set the continuation bit.
    if (vlq != 0) digit |= 32;
    out.writeCharCode(_base64.codeUnitAt(digit));
    if (vlq == 0) break;
  }
}

/// Decodes the value at [at] of [text]: the value and the offset after it.
(int, int) decodeVLQ(String text, int at) {
  var shift = 0;
  var result = 0;
  while (true) {
    final digit = _base64Values[text.codeUnitAt(at++)];
    result |= (digit & 31) << shift;
    shift += 5;
    if ((digit & 32) == 0) break;
  }
  final value = result >> 1;
  return ((result & 1) != 0 ? -value : value, at);
}

/// Joins the mappings of the files of a bundle (esbuild
/// `generateSourceMapForChunk` and `AppendSourceMapChunk`): each chunk has
/// the mappings of one file as if it were the only one, so only its first
/// mapping and its first name are rewritten, to follow the previous chunk.
final class MappingsJoiner {
  final StringBuffer _out = StringBuffer();
  final List<String> names = [];

  /// The position of the output, and the line [_out] is at.
  int _line = 0;
  int _column = 0;
  int _mappedLine = 0;

  /// The last values of [_out].
  int _generatedColumn = 0;
  int _sourceIndex = 0;
  int _originalLine = 0;
  int _originalColumn = 0;
  int _originalName = 0;

  /// The column the last chunk ended at.
  int _endColumn = 0;
  bool _lineHasMapping = false;
  bool _lastIsNull = true;

  String get mappings => _out.toString();

  /// Advances the position past [text].
  void advance(String text) {
    final starts = lineStarts(text);
    if (starts.length > 1) {
      _line += starts.length - 1;
      _column = text.length - starts.last;
    } else {
      _column += text.length;
    }
  }

  /// Adds the mappings of [chunk], printed at the current position, whose
  /// first source is number [sourcesIndex].
  void add(ChunkBuilder chunk, String mappings, int sourcesIndex) {
    _lastIsNull = false;
    for (; _mappedLine < _line; _mappedLine++) {
      _out.write(';');
      _generatedColumn = 0;
      _lineHasMapping = false;
    }
    var startColumn = _column;
    var i = 0;
    while (mappings.codeUnitAt(i) == 0x3B) {
      i++;
    }
    if (i > 0) {
      _out.write(mappings.substring(0, i));
      _generatedColumn = 0;
      _lineHasMapping = false;
      startColumn = 0;
    }

    int value;
    if (_lineHasMapping) _out.write(',');
    (value, i) = decodeVLQ(mappings, i);
    encodeVLQ(_out, startColumn + value - _generatedColumn);
    (value, i) = decodeVLQ(mappings, i);
    encodeVLQ(_out, sourcesIndex + value - _sourceIndex);
    (value, i) = decodeVLQ(mappings, i);
    encodeVLQ(_out, value - _originalLine);
    (value, i) = decodeVLQ(mappings, i);
    encodeVLQ(_out, value - _originalColumn);

    final end = chunk._prevState;
    final name = chunk._firstNameOffset;
    if (name >= 0) {
      _out.write(mappings.substring(i, name));
      (value, i) = decodeVLQ(mappings, name);
      encodeVLQ(_out, value + names.length - _originalName);
      _originalName = end.originalName + names.length;
    }
    _out.write(mappings.substring(i));
    names.addAll(chunk.names);

    final oneLine = end.generatedLine == 0;
    _mappedLine += end.generatedLine;
    _generatedColumn = end.generatedColumn + (oneLine ? startColumn : 0);
    _endColumn = chunk._generatedColumn + (oneLine ? startColumn : 0);
    _lineHasMapping = !mappings.endsWith(';');
    _sourceIndex = end.sourceIndex + sourcesIndex;
    _originalLine = end.originalLine;
    _originalColumn = end.originalColumn;
  }

  /// Ends the mappings of the last chunk: what follows it has no source.
  void addNullMapping() {
    if (_lastIsNull) return;
    _lastIsNull = true;
    if (_lineHasMapping) _out.write(',');
    encodeVLQ(_out, _endColumn - _generatedColumn);
    _generatedColumn = _endColumn;
    _lineHasMapping = true;
  }
}

/// One decoded mapping (esbuild `sourcemap.Mapping`).
final class Mapping {
  const Mapping(this.generatedLine, this.generatedColumn, this.sourceIndex,
      this.originalLine, this.originalColumn, this.originalName);

  final int generatedLine;
  final int generatedColumn;
  final int sourceIndex;
  final int originalLine;
  final int originalColumn;

  /// Index into [InputSourceMap.names], or -1.
  final int originalName;
}

/// A parsed source map (esbuild `sourcemap.SourceMap`).
final class InputSourceMap {
  InputSourceMap(this.sources, this.sourcesContent, this.mappings, this.names);

  final List<String> sources;

  /// Parallel to [sources]; null entries have no content.
  final List<String?> sourcesContent;
  final List<Mapping> mappings;
  final List<String> names;

  /// esbuild `SourceMap.Find`: the mapping for a generated position, using
  /// the same "closest mapping on the line" rule as Mozilla's library.
  Mapping? find(int line, int column) {
    var count = mappings.length;
    var index = 0;
    while (count > 0) {
      final step = count ~/ 2;
      final i = index + step;
      final mapping = mappings[i];
      if (mapping.generatedLine < line ||
          (mapping.generatedLine == line &&
              mapping.generatedColumn <= column)) {
        index = i + 1;
        count -= step + 1;
      } else {
        count = step;
      }
    }

    // Handle search failure.
    if (index > 0) {
      final mapping = mappings[index - 1];
      if (mapping.generatedLine == line) return mapping;
    }
    return null;
  }

  /// Parses a version 3 source map (no index maps with "sections"); null when
  /// it is invalid or empty, like esbuild.
  static InputSourceMap? parse(String json) {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, Object?>) return null;
    return fromJson(decoded);
  }

  static InputSourceMap? fromJson(Map<String, Object?> map) {
    final rawSources = map['sources'];
    final rawMappings = map['mappings'];
    if (rawSources is! List<Object?> || rawMappings is! String) return null;
    final rawContent = map['sourcesContent'];
    final rawNames = map['names'];
    final sourceRoot = map['sourceRoot'];

    var prefix = '';
    if (sourceRoot is String && sourceRoot.isNotEmpty) {
      final slash = sourceRoot.lastIndexOf('/');
      prefix =
          slash != -1 ? sourceRoot.substring(0, slash + 1) : '$sourceRoot/';
    }
    final sources = [
      for (final s in rawSources) s is String ? '$prefix$s' : '',
    ];
    final sourcesContent = <String?>[
      for (var i = 0; i < sources.length; i++)
        rawContent is List<Object?> &&
                i < rawContent.length &&
                rawContent[i] is String
            ? rawContent[i] as String
            : null,
    ];
    final names = [
      if (rawNames is List<Object?>)
        for (final n in rawNames) n is String ? n : '',
    ];

    final mappings = _decodeMappings(rawMappings, sources.length, names.length);
    if (mappings == null || sources.isEmpty || mappings.isEmpty) return null;
    return InputSourceMap(sources, sourcesContent, mappings, names);
  }

  static List<Mapping>? _decodeMappings(
      String raw, int sourcesLen, int namesLen) {
    final mappings = <Mapping>[];
    final n = raw.length;
    var generatedLine = 0;
    var generatedColumn = 0;
    var sourceIndex = 0;
    var originalLine = 0;
    var originalColumn = 0;
    var originalName = 0;
    var needSort = false;
    var current = 0;

    // Decodes one VLQ at `current`; null on error.
    int? vlq() {
      var shift = 0;
      var result = 0;
      while (true) {
        if (current >= n) return null;
        final c = raw.codeUnitAt(current);
        final digit = c < 128 ? _base64Values[c] : -1;
        if (digit < 0) return null;
        current++;
        result |= (digit & 31) << shift;
        shift += 5;
        if ((digit & 32) == 0) break;
      }
      final negate = (result & 1) != 0;
      result >>= 1;
      return negate ? -result : result;
    }

    while (current < n) {
      // Handle a line break.
      if (raw.codeUnitAt(current) == 0x3B /* ; */) {
        generatedLine++;
        generatedColumn = 0;
        current++;
        continue;
      }

      final columnDelta = vlq();
      if (columnDelta == null) return null;
      if (columnDelta < 0) needSort = true;
      generatedColumn += columnDelta;
      if (generatedColumn < 0) return null;

      // Mappings with just one field carry no original location: ignore them.
      if (current == n) break;
      final c = raw.codeUnitAt(current);
      if (c == 0x2C /* , */) {
        current++;
        continue;
      }
      if (c == 0x3B) continue;

      final sourceDelta = vlq();
      if (sourceDelta == null) return null;
      sourceIndex += sourceDelta;
      if (sourceIndex < 0 || sourceIndex >= sourcesLen) return null;

      final lineDelta = vlq();
      if (lineDelta == null) return null;
      originalLine += lineDelta;
      if (originalLine < 0) return null;

      final colDelta = vlq();
      if (colDelta == null) return null;
      originalColumn += colDelta;
      if (originalColumn < 0) return null;

      var optionalName = -1;
      if (current < n) {
        final c = raw.codeUnitAt(current);
        if (c != 0x2C && c != 0x3B) {
          final nameDelta = vlq();
          if (nameDelta == null) return null;
          originalName += nameDelta;
          if (originalName < 0 || originalName >= namesLen) return null;
          optionalName = originalName;
        }
      }

      if (current < n) {
        final c = raw.codeUnitAt(current);
        if (c == 0x2C) {
          current++;
        } else if (c != 0x3B) {
          return null;
        }
      }

      mappings.add(Mapping(generatedLine, generatedColumn, sourceIndex,
          originalLine, originalColumn, optionalName));
    }

    if (needSort) {
      // Lines can't be out of order by construction, but columns can. Use a
      // stable sort like esbuild.
      final indexed = [for (var i = 0; i < mappings.length; i++) i];
      indexed.sort((a, b) {
        final ma = mappings[a];
        final mb = mappings[b];
        if (ma.generatedLine != mb.generatedLine) {
          return ma.generatedLine - mb.generatedLine;
        }
        if (ma.generatedColumn != mb.generatedColumn) {
          return ma.generatedColumn - mb.generatedColumn;
        }
        return a - b;
      });
      return [for (final i in indexed) mappings[i]];
    }
    return mappings;
  }
}

/// Line start offsets of a source (UTF-16), with esbuild's newline rules:
/// "\r", "\n", "\r\n", U+2028 and U+2029.
Int32List lineStarts(String contents) {
  final starts = <int>[0];
  final n = contents.length;
  for (var i = 0; i < n; i++) {
    final c = contents.codeUnitAt(i);
    if (c == 0x0A || c == 0x2028 || c == 0x2029) {
      starts.add(i + 1);
    } else if (c == 0x0D) {
      if (i + 1 < n && contents.codeUnitAt(i + 1) == 0x0A) continue;
      starts.add(i + 1);
    }
  }
  return Int32List.fromList(starts);
}

/// Mapping state (esbuild `SourceMapState`).
final class _State {
  int generatedLine = 0;
  int generatedColumn = 0;
  int sourceIndex = 0;
  int originalLine = 0;
  int originalColumn = 0;
  int originalName = 0;
}

/// esbuild `sourcemap.ChunkBuilder`, specialized to one input stylesheet.
final class ChunkBuilder {
  ChunkBuilder(this._lineStarts, this._inputSourceMap)
      : _coverLinesWithoutMappings = _inputSourceMap == null;

  final Int32List _lineStarts;
  final InputSourceMap? _inputSourceMap;
  final StringBuffer _mappings = StringBuffer();
  int _lastByte = 0;

  /// The offset of the first name in the mappings, or -1.
  int _firstNameOffset = -1;
  final List<String> names = [];
  final Map<String, int> _namesMap = {};
  String _prevOriginalName = '';
  final _State _prevState = _State();
  int _generatedColumn = 0;
  int _prevGeneratedLen = -1;
  int _prevOriginalLoc = -1;
  bool _hasPrevState = false;
  bool _lineStartsWithMapping = false;
  final bool _coverLinesWithoutMappings;

  /// Output text not yet scanned for line breaks.
  final List<String> _pending = [];
  int _outputLength = 0;

  /// Records printed text (called by the printer for every write).
  void output(String text) {
    _pending.add(text);
    _outputLength += text.length;
  }

  void addSourceMapping(int originalLoc, String originalName) {
    // Avoid generating duplicate mappings.
    if (originalLoc == _prevOriginalLoc &&
        (_prevGeneratedLen == _outputLength ||
            _prevOriginalName == originalName)) {
      return;
    }

    _prevOriginalLoc = originalLoc;
    _prevGeneratedLen = _outputLength;
    _prevOriginalName = originalName;

    // Binary search to find the line.
    final starts = _lineStarts;
    var count = starts.length;
    var originalLine = 0;
    while (count > 0) {
      final step = count ~/ 2;
      final i = originalLine + step;
      if (starts[i] <= originalLoc) {
        originalLine = i + 1;
        count = count - step - 1;
      } else {
        count = step;
      }
    }
    originalLine--;
    final originalColumn = originalLoc - starts[originalLine];

    _updateGeneratedLineAndColumn();

    // If this line doesn't start with a mapping and we're about to add one
    // that's not at the start, insert a mapping first so the line starts
    // with one.
    if (_coverLinesWithoutMappings &&
        !_lineStartsWithMapping &&
        _generatedColumn > 0 &&
        _hasPrevState) {
      _appendMappingWithoutRemapping(
          _prevState.generatedLine,
          0,
          _prevState.sourceIndex,
          _prevState.originalLine,
          _prevState.originalColumn,
          -1);
    }

    _appendMapping(originalName, _prevState.generatedLine, _generatedColumn,
        originalLine, originalColumn);

    // This line now has a mapping on it, so don't insert another one.
    _lineStartsWithMapping = true;
  }

  /// Finishes the chunk: the VLQ "mappings" string.
  String generate() {
    _updateGeneratedLineAndColumn();
    return _mappings.toString();
  }

  void _updateGeneratedLineAndColumn() {
    if (_pending.isEmpty) return;
    for (var p = 0; p < _pending.length; p++) {
      final text = _pending[p];
      final n = text.length;
      for (var i = 0; i < n; i++) {
        final c = text.codeUnitAt(i);
        if (c == 0x0D || c == 0x0A || c == 0x2028 || c == 0x2029) {
          // Handle Windows-specific "\r\n" newlines.
          if (c == 0x0D) {
            if (i + 1 < n) {
              if (text.codeUnitAt(i + 1) == 0x0A) continue;
            } else if (p + 1 < _pending.length &&
                _pending[p + 1].isNotEmpty &&
                _pending[p + 1].codeUnitAt(0) == 0x0A) {
              continue;
            }
          }

          // If we're about to move to the next line and the previous line
          // didn't have any mappings, add a mapping at its start.
          if (_coverLinesWithoutMappings &&
              !_lineStartsWithMapping &&
              _hasPrevState) {
            _appendMappingWithoutRemapping(
                _prevState.generatedLine,
                0,
                _prevState.sourceIndex,
                _prevState.originalLine,
                _prevState.originalColumn,
                -1);
          }

          _prevState.generatedLine++;
          _prevState.generatedColumn = 0;
          _generatedColumn = 0;
          _mappings.write(';');
          _lastByte = 0x3B;

          // This new line doesn't have a mapping yet.
          _lineStartsWithMapping = false;
        } else {
          // Columns count UTF-16 code units.
          _generatedColumn++;
        }
      }
    }
    _pending.clear();
  }

  void _appendMapping(String originalName, int generatedLine,
      int generatedColumn, int originalLine, int originalColumn) {
    var sourceIndex = 0;

    // If the input file had a source map, map all the way back to the
    // original.
    final input = _inputSourceMap;
    if (input != null) {
      final mapping = input.find(originalLine, originalColumn);

      // Some locations won't have a mapping.
      if (mapping == null) return;

      sourceIndex = mapping.sourceIndex;
      originalLine = mapping.originalLine;
      originalColumn = mapping.originalColumn;

      // Map all the way back to the original name if present.
      if (mapping.originalName >= 0) {
        originalName = input.names[mapping.originalName];
      }
    }

    // Optionally reference the original name.
    var nameIndex = -1;
    if (originalName != '') {
      nameIndex = _namesMap.putIfAbsent(originalName, () {
        names.add(originalName);
        return names.length - 1;
      });
    }

    _appendMappingWithoutRemapping(generatedLine, generatedColumn, sourceIndex,
        originalLine, originalColumn, nameIndex);
  }

  void _appendMappingWithoutRemapping(int generatedLine, int generatedColumn,
      int sourceIndex, int originalLine, int originalColumn, int nameIndex) {
    // Put commas in between mappings.
    if (_lastByte != 0 && _lastByte != 0x3B) _mappings.write(',');

    final prev = _prevState;
    encodeVLQ(_mappings, generatedColumn - prev.generatedColumn);
    encodeVLQ(_mappings, sourceIndex - prev.sourceIndex);
    encodeVLQ(_mappings, originalLine - prev.originalLine);
    encodeVLQ(_mappings, originalColumn - prev.originalColumn);
    if (nameIndex >= 0) {
      if (_firstNameOffset < 0) _firstNameOffset = _mappings.length;
      encodeVLQ(_mappings, nameIndex - prev.originalName);
      prev.originalName = nameIndex;
    }
    _lastByte = 0x41; // Any non-separator character.

    prev.generatedLine = generatedLine;
    prev.generatedColumn = generatedColumn;
    prev.sourceIndex = sourceIndex;
    prev.originalLine = originalLine;
    prev.originalColumn = originalColumn;
    _hasPrevState = true;
  }
}
