// The files of a Less compilation, as the Angular CLI gives them to the `less`
// package in
// angular-cli/packages/angular/build/src/tools/esbuild/stylesheets/less-language.ts
// (@angular/build 22.3.0): an import is looked for by the file manager of Less
// (relative to the importer, in the include paths, in `node_modules` and in the
// working directory), and then as esbuild resolves the imports of CSS
// (see node_module_resolver.dart), plus Dart `package:` URLs.
//
// Every file that is looked for is recorded in [LessCompilationFiles.inputs],
// found or missing: creating a missing one can change the result.
import 'dart:io' show Platform;
import 'dart:typed_data';

import '../../third_party/less/less.dart' show LessFiles;
import '../../third_party/path/path.dart' as p;
import 'node_module_resolver.dart';
import 'rebasing_importer.dart' show StylesheetFiles;

class LessCompilationFiles implements LessFiles, StylesheetFiles {
  LessCompilationFiles({
    required this.workspaceRoot,
    required NodeModuleResolver nodeModules,
    required String? Function(String path) readFile,
    required Uint8List? Function(String path) readAsset,
    required Uri? Function(Uri packageUrl)? packageResolver,
  })  : _nodeModules = nodeModules,
        _readFile = readFile,
        _readAsset = readAsset,
        _packageResolver = packageResolver;

  /// What paths that are not absolute are relative to.
  final String workspaceRoot;
  final NodeModuleResolver _nodeModules;
  final String? Function(String path) _readFile;
  final Uint8List? Function(String path) _readAsset;
  final Uri? Function(Uri packageUrl)? _packageResolver;

  /// The absolute paths of the files that were looked for.
  final Set<String> inputs = {};

  /// The name of the file [path] in a compilation, which has `/` separators.
  static String lessName(String path) => Platform.isWindows ? path.replaceAll(r'\', '/') : path;

  /// The path of the file [name] of a compilation.
  String pathOf(String name) => p.normalize(p.join(workspaceRoot, name));

  // A URL: not the drive of a Windows path.
  static final RegExp _url = RegExp('^[a-zA-Z][a-zA-Z0-9+.-]+:');

  @override
  String? read(String path) {
    inputs.add(path);
    return _readFile(path);
  }

  @override
  String? readDependency(String path) => read(path);

  @override
  String? readText(String path) => _url.hasMatch(path) ? null : read(pathOf(path));

  @override
  Uint8List? readBytes(String path) {
    if (_url.hasMatch(path)) return null;
    final file = pathOf(path);
    inputs.add(file);
    return _readAsset(file);
  }

  @override
  String canonicalize(String path) => lessName(pathOf(path));

  @override
  String? requireResolve(String specifier) {
    if (_url.hasMatch(specifier)) return null;
    final found = _nodeModules.resolve(specifier, workspaceRoot, this)?.path;
    return found == null ? null : lessName(found);
  }

  @override
  String? resolveImport(String path, String currentDirectory) {
    if (path.startsWith('package:')) {
      for (final url in [path, '$path.less']) {
        final uri = Uri.tryParse(url);
        final file = uri == null ? null : _packageResolver?.call(uri);
        if (file == null || file.scheme != 'file') continue;
        final found = p.normalize(p.fromUri(file));
        if (read(found) != null) return lessName(found);
      }
      return null;
    }
    if (_url.hasMatch(path)) return null;
    // As in the CLI, also one that a `browser` map disables.
    final found = _nodeModules.resolve(path, pathOf(currentDirectory), this)?.path;
    return found == null ? null : lessName(found);
  }
}
