// Port of less.js `lib/less/source-map-output.js` and
// `lib/less/source-map-builder.js`. Apache License 2.0, see LICENSE.

import 'dart:convert';

import 'contexts.dart';
import 'import_manager.dart';
import 'source_map_generator.dart';
import 'tree/node.dart';

/// The options of source maps of less.js, with the same names without the
/// prefix `sourceMap`.
class SourceMapOptions {
  const SourceMapOptions({
    this.url,
    this.filename,
    this.outputFilename,
    this.basepath,
    this.rootpath,
    this.outputSourceFiles = false,
    this.isFileInline = false,
    this.disableAnnotation = false,
  });

  /// What the comment at the end of the CSS refers to; by default, [filename].
  final String? url;

  /// The name of the map; by default, that of the output with `.map`.
  final String? filename;

  /// The name of the CSS; by default, that of the input with `.css`.
  final String? outputFilename;

  /// What to remove from the beginning of the names of the files; by default,
  /// the directory of the input.
  final String? basepath;

  /// What to put there instead.
  final String? rootpath;

  /// Whether the map has the texts of the files.
  final bool outputSourceFiles;

  /// Whether the map is in the comment at the end of the CSS.
  final bool isFileInline;

  /// Whether that comment is not written.
  final bool disableAnnotation;
}

/// Writes [root] as CSS, with the comment for its map.
({String css, SourceMapGenerator? map}) genCSSWithSourceMap(
    Node root, Context context, ImportManager imports, SourceMapOptions options,
    {String? inputFilename}) {
  var basepath = options.basepath;
  var outputFilename = _nonEmpty(options.outputFilename);
  var mapFilename = _nonEmpty(options.filename);
  if (inputFilename != null) {
    // Default basepath to the input file's directory if not set
    final slash = inputFilename.lastIndexOf(_separator);
    basepath ??= slash >= 0 ? inputFilename.substring(0, slash) : '.';
    final basename = inputFilename.substring(slash + 1).replaceFirst(_extension, '');
    mapFilename ??= '${outputFilename ?? '$basename.css'}.map';
    outputFilename ??= '$basename.css';
  } else if (outputFilename != null) {
    mapFilename ??= '$outputFilename.map';
  }
  outputFilename ??= 'output.css';

  final output = _SourceMapOutput(imports, SourceMapGenerator(file: _slashes(outputFilename)),
      basepath == null ? '' : _slashes(basepath), _rootpath(options.rootpath),
      outputSourceFiles: options.outputSourceFiles);
  root.genCSS(context, output);

  final css = output._css.toString();
  final map = output.isEmpty ? null : output._generator;
  if (map == null || options.disableAnnotation) return (css: css, map: map);
  String? url;
  if (options.isFileInline) {
    url = 'data:application/json;base64,${base64.encode(utf8.encode(map.toJson()))}';
  } else {
    url = _nonEmpty(options.url) ?? (mapFilename == null ? null : _slashes(mapFilename));
    if (url != null && basepath != null) url = output._removeBasepath(url);
  }
  return (css: url == null || url.isEmpty ? css : '$css/*# sourceMappingURL=$url */', map: map);
}

final RegExp _separator = RegExp(r'[/\\]');
final RegExp _extension = RegExp(r'\.[^/.]+$');

String? _nonEmpty(String? text) => text == null || text.isEmpty ? null : text;

String _slashes(String path) => path.replaceAll(r'\', '/');

String _rootpath(String? path) {
  if (path == null || path.isEmpty) return '';
  final rootpath = _slashes(path);
  return rootpath.endsWith('/') ? rootpath : '$rootpath/';
}

/// Where the lines of a file start, and its name in the map.
class _Source {
  _Source(this.name, String text, this.ignored) : _length = text.length {
    for (var i = text.indexOf('\n', ignored); i != -1; i = text.indexOf('\n', i + 1)) {
      _lines.add(i + 1);
    }
  }

  final String name;

  /// How many characters were added at the beginning.
  final int ignored;
  final int _length;
  late final List<int> _lines = [ignored];

  ({int line, int column}) locate(int? index) {
    // As upstream, without an offset it is the end of the file.
    var offset = index ?? (ignored > 0 ? ignored : _length);
    offset = offset < ignored ? ignored : (offset > _length ? _length : offset);
    var low = 0;
    var high = _lines.length;
    while (low + 1 < high) {
      final middle = (low + high) >> 1;
      if (_lines[middle] <= offset) {
        low = middle;
      } else {
        high = middle;
      }
    }
    return (line: low, column: offset - _lines[low]);
  }
}

class _SourceMapOutput implements CssOutput {
  _SourceMapOutput(this._imports, this._generator, this._basepath, this._rootpath, {required bool outputSourceFiles}) {
    if (!outputSourceFiles) return;
    _imports.contents.forEach((filename, text) {
      final ignored = _imports.contentsIgnoredChars[filename] ?? 0;
      _generator.setSourceContent(_normalizeFilename(filename), ignored > 0 ? text.substring(ignored) : text);
    });
  }

  final ImportManager _imports;
  final SourceMapGenerator _generator;
  final String _basepath;
  final String _rootpath;
  final StringBuffer _css = StringBuffer();
  final Map<String, _Source?> _sources = {};
  int _line = 0;
  int _column = 0;

  String _removeBasepath(String path) {
    if (_basepath.isEmpty || !path.startsWith(_basepath)) return path;
    final rest = path.substring(_basepath.length);
    return rest.startsWith('/') || rest.startsWith(r'\') ? rest.substring(1) : rest;
  }

  String _normalizeFilename(String filename) => _rootpath + _removeBasepath(_slashes(filename));

  _Source? _source(String filename) => _sources.putIfAbsent(filename, () {
        final text = _imports.contents[filename];
        return text == null
            ? null
            : _Source(_normalizeFilename(filename), text, _imports.contentsIgnoredChars[filename] ?? 0);
      });

  @override
  bool get isEmpty => _css.isEmpty;

  @override
  void add(String? chunk, [FileInfo? fileInfo, int? index, bool mapLines = false]) {
    // ignore adding empty strings
    if (chunk == null || chunk.isEmpty) return;

    final filename = fileInfo?.filename;
    final source = filename == null || filename.isEmpty ? null : _source(filename);
    if (source != null) {
      final (:line, :column) = source.locate(index);
      _generator.addMapping(source.name, _line, _column, line, column);
      if (mapLines) {
        var i = 0;
        for (var end = chunk.indexOf('\n'); end != -1; end = chunk.indexOf('\n', end + 1)) {
          i++;
          _generator.addMapping(source.name, _line + i, 0, line + i, 0);
        }
      }
    }

    _css.write(chunk);
    var lineStart = 0;
    for (var end = chunk.indexOf('\n'); end != -1; end = chunk.indexOf('\n', lineStart)) {
      _line++;
      _column = 0;
      lineStart = end + 1;
    }
    _column += chunk.length - lineStart;
  }
}
