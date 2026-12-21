// The assets of the application output: port of `resolveAssets` and
// `normalizeAssetIgnorePatterns`
// (angular-cli/packages/angular/build/src/utils/resolve-assets.ts,
// @angular/build 22.3.0), with the glob matching of tinyglobby (picomatch:
// `**` segments, `*`, `?`, `[...]` classes and `{a,b}` alternatives, with
// `dot: true`).
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Without an `assets` option, the assets of a Dart application are the files
// of `web/` that are not sources (Dart, Sass and Less files), nor written by
// the output itself ([resolveDefaultAssets]): `web/` is what `public/` is to
// an Angular CLI project.
//
// TODO(application): picomatch's extglobs (`@(a|b)`, `!(a)`, `+(a)`) and POSIX
// classes (`[[:alpha:]]`) are not supported.
import 'dart:io';

import '../../third_party/path/path.dart' as p;
import 'options.dart';

const Set<String> _defaultIgnoreFiles = {'.gitkeep', '.DS_Store', 'Thumbs.db'};

/// A file to copy to the output.
class AssetFile {
  const AssetFile(this.source, this.destination);

  /// Absolute.
  final String source;

  /// Relative to the browser output, with `/` separators.
  final String destination;

  @override
  String toString() => '$source -> $destination';
}

List<String> _normalizeIgnorePattern(String pattern) {
  if (pattern.isEmpty) return const [];
  final posix = p.posix.normalize(pattern);
  final normalized = posix.length > 1 && posix.endsWith('/') ? posix.substring(0, posix.length - 1) : posix;
  if (!normalized.endsWith('*')) return ['$normalized/**'];
  if (normalized == '**' || normalized.endsWith('/**')) return [normalized];
  return [normalized, '$normalized/**'];
}

/// `normalizeAssetIgnorePatterns`.
List<String> normalizeAssetIgnorePatterns(List<String> ignore) => [
      for (final file in _defaultIgnoreFiles) '**/$file',
      for (final pattern in ignore) ..._normalizeIgnorePattern(pattern),
    ];

/// `resolveAssets`: the files of [patterns].
List<AssetFile> resolveAssets(List<AssetPattern> patterns, String root) {
  final files = <AssetFile>[];
  for (final entry in patterns) {
    final cwd = entry.inputPath(root);
    if (!(p.equals(root, cwd) || p.isWithin(root, cwd))) {
      throw FormatException('The ${entry.input} asset path must be within the workspace root.');
    }
    if (entry.glob.isEmpty || entry.glob.endsWith('/')) continue;
    if (entry.ignore.isEmpty && !isDynamicPattern(entry.glob)) {
      final src = p.normalize(p.join(cwd, entry.glob));
      if (!p.isWithin(cwd, src) || _defaultIgnoreFiles.contains(p.basename(src))) continue;
      final type = FileSystemEntity.typeSync(src, followLinks: entry.followSymlinks);
      if (type == FileSystemEntityType.file) {
        files.add(AssetFile(src, _join(entry.output, p.split(p.relative(src, from: cwd)).join('/'))));
      }
      continue;
    }
    final matcher = Glob(entry.glob);
    final ignore = [for (final g in normalizeAssetIgnorePatterns(entry.ignore)) Glob(g)];
    for (final rel in _walk(cwd, followLinks: entry.followSymlinks, skipDirectory: (d) => ignore.any((g) => g.matches(d)))) {
      if (!matcher.matches(rel) || ignore.any((g) => g.matches(rel))) continue;
      final destination = _join(entry.output, rel);
      if (destination == '..' || destination.startsWith('../')) {
        throw const FormatException('An asset cannot be written to a location outside of the output path.');
      }
      files.add(AssetFile(_onDisk(cwd, rel), destination));
    }
  }
  return files;
}

/// The assets of a Dart application without an `assets` option: the files of
/// [webDir] other than Dart, Sass and Less sources and those [excluded]
/// (absolute paths: the index HTML file, the stylesheets and the media files
/// the output writes itself).
List<AssetFile> resolveDefaultAssets(String webDir, Set<String> excluded) {
  if (!Directory(webDir).existsSync()) return const [];
  final ignore = [for (final g in normalizeAssetIgnorePatterns(const [])) Glob(g)];
  return [
    for (final rel in _walk(webDir, followLinks: false, skipDirectory: (d) => ignore.any((g) => g.matches(d))))
      if (!ignore.any((g) => g.matches(rel)) &&
          !RegExp(r'\.(dart|scss|sass|less)$').hasMatch(rel) &&
          !excluded.contains(_onDisk(webDir, rel)))
        AssetFile(_onDisk(webDir, rel), rel),
  ];
}

/// The file [rel] (with `/` separators) of [dir].
String _onDisk(String dir, String rel) => p.normalize(p.joinAll([dir, ...rel.split('/')]));

String _join(String output, String rel) => output.isEmpty ? rel : p.posix.normalize('$output/$rel');

/// The files of [dir] (recursively), relative with `/` separators, sorted.
List<String> _walk(String dir, {required bool followLinks, required bool Function(String rel) skipDirectory}) {
  final out = <String>[];
  void visit(Directory d, String prefix) {
    final List<FileSystemEntity> entries;
    try {
      entries = d.listSync(followLinks: followLinks)..sort((a, b) => a.path.compareTo(b.path));
    } on FileSystemException {
      return;
    }
    for (final e in entries) {
      final rel = '$prefix${p.basename(e.path)}';
      final type = FileSystemEntity.typeSync(e.path, followLinks: followLinks);
      if (type == FileSystemEntityType.directory) {
        if (!skipDirectory(rel)) visit(Directory(e.path), '$rel/');
      } else if (type == FileSystemEntityType.file) {
        out.add(rel);
      }
    }
  }

  visit(Directory(dir), '');
  return out;
}

/// Whether [pattern] has glob syntax (tinyglobby's `isDynamicPattern`).
bool isDynamicPattern(String pattern) => RegExp(r'[*?\[\]{}()!]').hasMatch(pattern.replaceAll(RegExp(r'\\.'), ''));

/// A glob of relative paths with `/` separators, matched as picomatch does
/// with `dot: true`.
class Glob {
  Glob(this.pattern) : _regexps = [for (final alt in _expandBraces(pattern)) RegExp('^${_toRegex(alt)}\$')];

  final String pattern;
  final List<RegExp> _regexps;

  bool matches(String path) => _regexps.any((r) => r.hasMatch(path));

  static String _toRegex(String glob) {
    final segments = glob.split('/');
    final out = StringBuffer();
    for (var i = 0; i < segments.length; i++) {
      final segment = segments[i];
      final last = i == segments.length - 1;
      if (segment == '**') {
        if (!last) {
          // Zero or more whole segments, each with its `/`.
          out.write('(?:[^/]+/)*');
        } else if (i == 0) {
          out.write('.*');
        } else {
          // `a/**` matches `a` and everything in it.
          final s = out.toString();
          out
            ..clear()
            ..write(s.substring(0, s.length - 1))
            ..write('(?:/.*)?');
        }
        continue;
      }
      out.write(_segment(segment));
      if (!last) out.write('/');
    }
    return out.toString();
  }

  static String _segment(String s) {
    final out = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final c = s[i];
      switch (c) {
        case r'\':
          if (i + 1 < s.length) out.write(RegExp.escape(s[++i]));
        case '*':
          while (i + 1 < s.length && s[i + 1] == '*') {
            i++;
          }
          out.write('[^/]*');
        case '?':
          out.write('[^/]');
        case '[':
          final close = s.indexOf(']', i + 2);
          if (close < 0) {
            out.write(r'\[');
          } else {
            var body = s.substring(i + 1, close);
            final negated = body.startsWith('!') || body.startsWith('^');
            if (negated) body = body.substring(1);
            out.write('[${negated ? '^/' : ''}${body.replaceAll(r'\', r'\\').replaceAll('[', r'\[')}]');
            i = close;
          }
        default:
          out.write(RegExp.escape(c));
      }
    }
    return out.toString();
  }

  /// The patterns of the `{a,b}` alternatives of [glob] (nested too), and of
  /// the `{1..3}` ranges.
  static List<String> _expandBraces(String glob) {
    var depth = 0;
    var start = -1;
    for (var i = 0; i < glob.length; i++) {
      final c = glob[i];
      if (c == r'\') {
        i++;
        continue;
      }
      if (c == '{') {
        if (depth++ == 0) start = i;
      } else if (c == '}' && depth > 0 && --depth == 0) {
        final body = glob.substring(start + 1, i);
        final options = _splitAlternatives(body);
        final range = RegExp(r'^(-?\d+)\.\.(-?\d+)$').firstMatch(body);
        final List<String> values;
        if (range != null) {
          final a = int.parse(range[1]!), b = int.parse(range[2]!);
          values = [for (var n = a; a <= b ? n <= b : n >= b; n += a <= b ? 1 : -1) '$n'];
        } else if (options.length < 2) {
          continue;
        } else {
          values = options;
        }
        final prefix = glob.substring(0, start);
        final suffix = glob.substring(i + 1);
        return [for (final v in values) ..._expandBraces('$prefix$v$suffix')];
      }
    }
    return [glob];
  }

  static List<String> _splitAlternatives(String body) {
    final parts = <String>[];
    var depth = 0;
    var from = 0;
    for (var i = 0; i < body.length; i++) {
      final c = body[i];
      if (c == r'\') {
        i++;
      } else if (c == '{') {
        depth++;
      } else if (c == '}') {
        depth--;
      } else if (c == ',' && depth == 0) {
        parts.add(body.substring(from, i));
        from = i + 1;
      }
    }
    parts.add(body.substring(from));
    return parts;
  }
}
