// Minimal path manipulation for the localize tools (ngx may not depend on package:path).
//
// Replaces the `PathManipulation` / `AbsoluteFsPath` file-system abstraction that
// `@angular/localize/tools` gets from `@angular/compiler-cli`. Paths are normalized to forward
// slashes; Windows drive letters are compared case-insensitively.

/// Normalizes [path]: forward slashes, no `.` segments, `..` resolved, no trailing slash.
String normalizePath(String path) {
  final p = path.replaceAll(r'\', '/');
  final isAbsolute = p.startsWith('/');
  final segments = <String>[];
  for (final segment in p.split('/')) {
    if (segment.isEmpty || segment == '.') continue;
    if (segment == '..') {
      if (segments.isNotEmpty && segments.last != '..') {
        segments.removeLast();
      } else if (!isAbsolute) {
        segments.add('..');
      }
      continue;
    }
    segments.add(segment);
  }
  final joined = segments.join('/');
  if (isAbsolute) return '/$joined';
  return joined.isEmpty ? '.' : joined;
}

bool _isAbsolute(String path) =>
    path.startsWith('/') ||
    path.startsWith(r'\') ||
    RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path);

/// Resolves [paths] from left to right into an absolute path (like Node's `path.resolve`), using
/// [cwd] (default `/`) as the starting point.
String resolvePath(List<String> paths, {String cwd = '/'}) {
  var result = cwd;
  for (final p in paths) {
    if (p.isEmpty) continue;
    result = _isAbsolute(p) ? p : '$result/$p';
  }
  return normalizePath(result);
}

/// The directory part of [path] (`/a/b/c.txt` -> `/a/b`).
String dirname(String path) {
  final p = normalizePath(path);
  final index = p.lastIndexOf('/');
  if (index < 0) return '.';
  if (index == 0) return '/';
  return p.substring(0, index);
}

/// The last segment of [path].
String basename(String path) {
  final p = normalizePath(path);
  final index = p.lastIndexOf('/');
  return index < 0 ? p : p.substring(index + 1);
}

/// The extension of [path] including the leading dot, or `''` (Node's `path.extname`).
String extname(String path) {
  final base = basename(path);
  final index = base.lastIndexOf('.');
  if (index <= 0) return '';
  return base.substring(index);
}

/// The relative path from [from] to [to] (Node's `path.relative`).
String relativePath(String from, String to) {
  final fromSegments = _segments(normalizePath(from));
  final toSegments = _segments(normalizePath(to));
  var i = 0;
  while (i < fromSegments.length &&
      i < toSegments.length &&
      _sameSegment(fromSegments[i], toSegments[i], i)) {
    i++;
  }
  return [
    for (var j = i; j < fromSegments.length; j++) '..',
    ...toSegments.sublist(i),
  ].join('/');
}

List<String> _segments(String path) =>
    path.split('/').where((s) => s.isNotEmpty && s != '.').toList();

bool _sameSegment(String a, String b, int index) =>
    index == 0 && a.length == 2 && a.endsWith(':')
        ? a.toLowerCase() == b.toLowerCase()
        : a == b;
