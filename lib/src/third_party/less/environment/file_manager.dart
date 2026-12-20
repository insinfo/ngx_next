// Port of less.js `lib/less/environment/abstract-file-manager.js` and
// `lib/less-node/file-manager.js`. Apache License 2.0, see LICENSE.
//
// Only the synchronous loading is here. Files are read with [LessFiles], and
// what upstream takes from the environment of Node.js (the working directory
// and `require.resolve`) is asked to it too.
//
// TODO(less): `url-file-manager.js`, for the imports of `http:` URLs, which are
// loaded when compiling (the Angular CLI cannot do it either).

import 'dart:typed_data';

import '../less_error.dart';

/// The access of the compiler to files. Paths that are not absolute are of the
/// working directory.
abstract interface class LessFiles {
  /// The text of a file, or null when it does not exist.
  String? readText(String path);

  Uint8List? readBytes(String path);

  /// The name that a file has in errors, source maps and the list of imports.
  String canonicalize(String path);

  /// The file of a module of npm, as `require.resolve(specifier)`.
  String? requireResolve(String specifier);

  /// The file of an import that was not found in the ways of Less, if there are
  /// others.
  String? resolveImport(String path, String currentDirectory);
}

typedef LoadedFile = ({String filename, String contents});
typedef LoadedBytes = ({String filename, Uint8List contents});

class FileManager {
  FileManager(this.files, {this.paths = const []});

  final LessFiles files;

  /// The directories to look for the files in, after that of the importer.
  final List<String> paths;

  /// The directory of a file, with the slash at its end.
  static String getPath(String filename) {
    final query = filename.lastIndexOf('?');
    if (query > 0) filename = filename.substring(0, query);
    var slash = filename.lastIndexOf('/');
    if (slash < 0) slash = filename.lastIndexOf(r'\');
    return slash < 0 ? '' : filename.substring(0, slash + 1);
  }

  static final RegExp _hasExtension = RegExp(r'(\.[a-z]*$)|([?;].*)$');

  static String tryAppendExtension(String path, String extension) =>
      _hasExtension.hasMatch(path) ? path : path + extension;

  static final RegExp _absolute = RegExp(r'^(?:[a-z-]+:|\/|\\|#)', caseSensitive: false);

  static bool isPathAbsolute(String path) => _absolute.hasMatch(path);

  /// diff between two paths to create a relative path
  static String pathDiff(String url, String baseUrl) {
    final parts = _extractUrlParts(url), baseParts = _extractUrlParts(baseUrl);
    if (parts.hostPart != baseParts.hostPart) return '';
    final directories = parts.directories, baseDirectories = baseParts.directories;
    var i = 0;
    while (i < directories.length && i < baseDirectories.length && directories[i] == baseDirectories[i]) {
      i++;
    }
    final out = StringBuffer();
    for (var j = i; j < baseDirectories.length - 1; j++) {
      out.write('../');
    }
    for (var j = i; j < directories.length - 1; j++) {
      out.write('${directories[j]}/');
    }
    return out.toString();
  }

  // 1 = protocol://hostname/ OR /
  // 2 = / if path relative to host base
  // 3 = directories
  // 4 = filename
  // 5 = parameters
  static final RegExp _urlParts = RegExp(
      r'^((?:[a-z-]+:)?\/{2}(?:[^/?#]*\/)|([/\\]))?((?:[^/\\?#]*[/\\])*)([^/\\?#]*)([#?].*)?$',
      caseSensitive: false);

  static ({String? hostPart, List<String> directories, String rawPath, String filename}) _extractUrlParts(String url) {
    final match = _urlParts.firstMatch(url);
    if (match == null) throw LessError(message: "Could not parse sheet href - '$url'");
    final rawDirectories = match[3]!.isEmpty ? const <String>[] : match[3]!.replaceAll(r'\', '/').split('/');
    final directories = <String>[];
    // collapse '..' and skip '.'
    for (final directory in rawDirectories) {
      if (directory == '..') {
        if (directories.isNotEmpty) directories.removeLast();
      } else if (directory != '.') {
        directories.add(directory);
      }
    }
    return (
      hostPart: match[1],
      directories: directories,
      rawPath: '${match[1] ?? ''}${rawDirectories.join('/')}',
      filename: match[4]!,
    );
  }

  /// `path.join(directory, path)` of Node.js, which normalizes.
  static String joinPaths(String directory, String path) {
    final text = path.isEmpty ? directory : '$directory/$path';
    final isAbsolute = text.startsWith('/');
    final segments = <String>[];
    for (final segment in text.split('/')) {
      if (segment.isEmpty || segment == '.') continue;
      if (segment != '..') {
        segments.add(segment);
      } else if (segments.isNotEmpty && segments.last != '..') {
        segments.removeLast();
      } else if (!isAbsolute) {
        segments.add(segment);
      }
    }
    final joined =
        '${isAbsolute ? '/' : ''}${segments.join('/')}${text.endsWith('/') && segments.isNotEmpty ? '/' : ''}';
    return joined.isEmpty ? '.' : joined;
  }

  /// Loads the file of an import.
  LoadedFile loadFile(String filename, String currentDirectory, {String? extension}) {
    try {
      return _load(filename, currentDirectory, files.readText, extension: extension);
    } on LessError {
      final resolved = files.resolveImport(filename, currentDirectory);
      final contents = resolved == null ? null : files.readText(resolved);
      if (contents == null) rethrow;
      return (filename: resolved!, contents: contents);
    }
  }

  /// Loads a file for a function.
  LoadedBytes loadBytes(String filename, String currentDirectory) => _load(filename, currentDirectory, files.readBytes);

  ({String filename, T contents}) _load<T extends Object>(
      String filename, String currentDirectory, T? Function(String path) read,
      {String? extension}) {
    final isExplicit = filename.startsWith('.') || filename.startsWith('/');
    final isAbsolute = isPathAbsolute(filename);
    final tried = <String>[];
    final paths = [isAbsolute ? '' : currentDirectory, ...this.paths];
    if (!isAbsolute && !paths.contains('.')) paths.add('.');

    final parts = _extractUrlParts(filename);
    for (final path in paths) {
      var fullFilename = parts.rawPath + parts.filename;
      var isNodeModule = false;
      if (path.startsWith('#')) {
        // Handling paths starting with '#'
        fullFilename = path.substring(1) + fullFilename;
      } else if (path.isNotEmpty) {
        fullFilename = joinPaths(path, fullFilename);
      }

      /// Looks for a module, if this can be one.
      bool resolveModule(String name) {
        final resolved = files.requireResolve(name);
        if (resolved == null) {
          tried.add('npm://$name');
          return false;
        }
        fullFilename = resolved;
        return isNodeModule = true;
      }

      final canBeModule = !isExplicit && path == '.';
      if (!canBeModule || !resolveModule(fullFilename)) {
        final withExtension = extension == null ? fullFilename : tryAppendExtension(fullFilename, extension);
        if (withExtension == fullFilename || !canBeModule || !resolveModule(withExtension)) {
          fullFilename = withExtension;
        }
      }

      final contents = read(fullFilename);
      if (contents != null) return (filename: files.canonicalize(fullFilename), contents: contents);
      tried.add(isNodeModule ? 'npm://$fullFilename' : fullFilename);
    }
    throw LessError(type: 'File', message: "'$filename' wasn't found. Tried - ${tried.join(',')}");
  }
}
