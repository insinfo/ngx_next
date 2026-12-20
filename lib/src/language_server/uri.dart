// `file:` URI <-> file system path conversion and small path helpers
// (dart:io only; no package:path).
//
// The functions take an optional `windows` flag (default: the host platform)
// so that the Windows rules can be tested on any OS.
import 'dart:io';

/// The file system path of a `file:` [uri], or null for other schemes or
/// malformed URIs.
String? uriToPath(String uri, {bool? windows}) {
  final win = windows ?? Platform.isWindows;
  final Uri parsed;
  try {
    parsed = Uri.parse(uri);
  } on FormatException {
    return null;
  }
  if (parsed.scheme != 'file') return null;
  try {
    var path = parsed.toFilePath(windows: win);
    // VS Code lowercases drive letters (`file:///c%3A/...`); keep one spelling.
    if (win && path.length >= 2 && path[1] == ':') {
      path = path[0].toUpperCase() + path.substring(1);
    }
    return path;
  } on UnsupportedError {
    return null;
  }
}

/// A `file:` URI for an absolute [path].
String pathToUri(String path, {bool? windows}) => Uri.file(path, windows: windows ?? Platform.isWindows).toString();

String get pathSeparator => Platform.pathSeparator;

String _separator(bool? windows) => (windows ?? Platform.isWindows) ? r'\' : '/';

/// Parent directory of [path] (the path itself for a file system root).
String dirname(String path, {bool? windows}) {
  final sep = _separator(windows);
  var end = path.length;
  while (end > 1 && path[end - 1] == sep) {
    end--;
  }
  final i = path.lastIndexOf(sep, end - 1);
  if (i < 0) return path;
  if (i == 0) return sep;
  // `C:\` stays a root on Windows.
  if (sep == r'\' && i == 2 && path[1] == ':') return path.substring(0, 3);
  return path.substring(0, i);
}

/// Last segment of [path].
String basename(String path) {
  final i = path.lastIndexOf(pathSeparator);
  return i < 0 ? path : path.substring(i + 1);
}

String joinPath(String dir, String name) => dir.endsWith(pathSeparator) ? '$dir$name' : '$dir$pathSeparator$name';

/// Whether [path] is [dir] or lies below it.
bool isWithin(String dir, String path, {bool? windows}) {
  final sep = _separator(windows);
  if (path == dir) return true;
  final prefix = dir.endsWith(sep) ? dir : '$dir$sep';
  return path.startsWith(prefix);
}
