// Port of less.js `lib/less/import-manager.js`. Apache License 2.0, see LICENSE.

import 'dart:collection';

import 'contexts.dart';
import 'environment/file_manager.dart';
import 'less_error.dart';
import 'parser/parser.dart';
import 'tree/import.dart';
import 'tree/node.dart';
import 'tree/ruleset.dart';

/// The result of an import.
class ImportedFile {
  const ImportedFile({this.error, this.root, this.fullPath, this.isRoot = false});
  final LessError? error;

  /// The [Ruleset] of the file, or its text in an `inline` import.
  final Object? root;

  /// Null when the file was not found.
  final String? fullPath;

  /// Whether the file is the entry of the compilation.
  final bool isRoot;
}

/// Loads and parses the files of imports.
///
/// Upstream loads them asynchronously, in the order in which they are
/// requested. Here [push] adds them to a queue, and each [loadNext] loads one.
class ImportManager {
  ImportManager(this._context, this._rootFilename);

  final ParseContext _context;
  final String _rootFilename;

  /// The contents of all the files, by name.
  final Map<String, String> contents = {};

  /// How many characters at the beginning of each file to ignore.
  final Map<String, int> contentsIgnoredChars = {};

  /// Holds the imported parse trees.
  final Map<String, ({Object? root, bool multiple})> _files = {};

  /// The first error of an import.
  LessError? error;
  final Queue<void Function()> _queue = Queue();

  /// The files that were imported, without the entry.
  List<String> get imports => [
        for (final file in _files.keys)
          if (file != _rootFilename) file
      ];

  /// Loads the next file, if there is one.
  bool loadNext() {
    if (_queue.isEmpty) return false;
    _queue.removeFirst()();
    return true;
  }

  /// Add an import to be imported
  void push(String path, FileInfo currentFileInfo, ImportOptions options, void Function(ImportedFile imported) callback,
      {required bool tryAppendExtension}) {
    _queue.add(() {
      String? fullPath;
      Object? root;
      LessError? error;
      try {
        final loaded = (_context.fileManager ?? (throw LessError(message: 'Could not find a file-manager for $path')))
            .loadFile(path, currentFileInfo.currentDirectory, extension: tryAppendExtension ? '.less' : null);
        fullPath = loaded.filename;
        root = _parse(loaded, currentFileInfo, options);
      } on LessError catch (e) {
        error = e;
      }

      if (options.optional && error != null) {
        callback(ImportedFile(root: Ruleset(null, [])));
        _context.logger?.info(
            'The file ${fullPath ?? path} was skipped because it was not found and the import was marked optional.');
        return;
      }
      // Inline imports aren't cached here.
      // If we start to cache them, please make sure they won't conflict with non-inline imports of the
      // same name as they used to do before this comment and the condition below have been added.
      if (fullPath != null && !options.inline) {
        _files[fullPath] ??= (root: root, multiple: options.multiple);
      }
      this.error ??= error;
      callback(ImportedFile(error: error, root: root, fullPath: fullPath, isRoot: fullPath == _rootFilename));
    });
  }

  Object? _parse(LoadedFile loaded, FileInfo currentFileInfo, ImportOptions options) {
    final (:filename, :contents) = loaded;

    // Pass on an updated rootpath if path of imported file is relative and file
    // is in a (sub|sup) directory
    //
    // Examples:
    // - If path of imported file is 'module/nav/nav.less' and rootpath is 'less/',
    //   then rootpath should become 'less/module/nav/'
    // - If path of imported file is '../mixins.less' and rootpath is 'less/',
    //   then rootpath should become 'less/../'
    final currentDirectory = FileManager.getPath(filename);
    var rootpath = currentFileInfo.rootpath;
    if (_context.rewriteUrls != 0) {
      rootpath = _context.rootpath + FileManager.pathDiff(currentDirectory, currentFileInfo.entryPath);
    }

    this.contents[filename] = contents;
    if (options.inline) return contents;

    // import (multiple) parse trees apparently get altered and can't be cached.
    final cached = _files[filename];
    if (cached != null && !cached.multiple && !options.multiple) return cached.root;

    final info = FileInfo(
      filename: filename,
      rootpath: rootpath,
      currentDirectory: currentDirectory,
      rootFilename: currentFileInfo.rootFilename,
      entryPath: currentFileInfo.entryPath,
      rewriteUrls: _context.rewriteUrls,
      reference: currentFileInfo.reference || options.reference,
    );
    return Parser(ParseContext.imported(_context), this, info).parse(contents);
  }
}
