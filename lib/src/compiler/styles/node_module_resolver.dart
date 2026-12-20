// Resolution of `node_modules` packages for the `@use` / `@forward` /
// `@import` specifiers of Sass and Less, as the Angular CLI resolves them:
// with esbuild's resolver (`build.resolve(url, {kind: 'import-rule',
// resolveDir})`) under the stylesheet bundle options of
// angular-cli/packages/angular/build/src/tools/esbuild/stylesheets/bundle-options.ts
// (`platform: 'browser'`, `conditions: ['style', 'sass', 'less', ...]`,
// `mainFields: ['style', 'sass']`, `resolveExtensions: []`,
// `preserveSymlinks: false`).
//
// Port of esbuild 0.28.2's internal/resolver (resolver.go, package_json.go),
// for the imports of CSS: specifiers are tried as relative paths first, then
// as packages in the `node_modules` directories of every ancestor directory,
// honoring the fields of package.json: `exports` (conditions, subpath
// patterns, references of a package to itself) or, without it, the
// `style`/`sass` main fields; `imports` (`#name` specifiers); and the map of
// `browser`. No file extension is added (Sass partial / extension / index
// resolution happens afterwards, in the rebasing importer). What a Dart
// project does not have is left out: the `paths` of tsconfig.json and the
// manifests of Yarn Plug'n'Play.
//
// Files are probed and read through [StylesheetFiles] (so builds record
// every probe, found or missing): a directory is never stat'ed, it is
// recognized by its package.json, which resolves the same files. Symbolic
// links are resolved (esbuild's `preserveSymlinks: false`) with
// [NodeModuleResolver.realPath]; the result then depends on the link,
// recorded with [StylesheetFiles.readDependency].
import 'dart:convert';
import 'dart:io' show File, FileSystemException, Platform;

import '../../third_party/path/path.dart' as p;
import 'rebasing_importer.dart' show StylesheetFiles;

/// What a specifier resolves to.
///
/// [disabled] is whether the `browser` map of a package.json says that the
/// package does without it in browsers (`"./x.css": false`): as an `@import`
/// it is empty.
typedef ResolvedModule = ({String path, bool disabled});

class NodeModuleResolver {
  /// [production] selects the condition the CLI adds: `production` with the
  /// `optimization` option, else `development`.
  NodeModuleResolver({
    bool production = false,
    this.mainFields = const ['style', 'sass'],
    String Function(String path)? realPath,
  })  : conditions = {'default', 'browser', 'style', 'sass', 'less', production ? 'production' : 'development'},
        realPath = realPath ?? _resolveSymbolicLinks;

  /// Active `exports` conditions (esbuild: `default`, the platform
  /// condition and the configured ones).
  final Set<String> conditions;

  /// package.json fields naming the entry of a package without `exports`.
  final List<String> mainFields;

  /// The path of the file [path] with symbolic links resolved (default:
  /// from the file system).
  final String Function(String path) realPath;

  /// Decoded package.json files, by path, with the text they were decoded
  /// from (reused while it is unchanged).
  final Map<String, (String, Map<String, Object?>?)> _packageJson = {};

  /// The files of the resolution being run.
  late StylesheetFiles _files;

  /// Resolves [specifier] from [resolveDir], reading through [files]: an
  /// absolute, symlink-resolved file path, or null when it cannot be resolved.
  ResolvedModule? resolve(String specifier, String resolveDir, StylesheetFiles files) {
    if (specifier.isEmpty) return null;
    _files = files;
    final result = _resolve(specifier, p.normalize(p.absolute(resolveDir)));
    if (result == null) return null;
    final real = realPath(result.path);
    // The resolution follows the link: it changes when the link does (its
    // target's contents, read through the link).
    if (real != result.path) _files.readDependency(result.path);
    return (path: real, disabled: result.disabled);
  }

  /// Whether the `browser` map of a package.json has another file for the one
  /// at the absolute [path].
  bool isRemapped(String path, StylesheetFiles files) {
    _files = files;
    return _checkBrowserMap(p.dirname(path), path, isPackage: false) != null;
  }

  /// `resolveWithoutSymlinks`.
  ResolvedModule? _resolve(String specifier, String sourceDir) {
    if (p.isAbsolute(specifier) || specifier.startsWith('/')) return _loadAsFileOrDirectory(p.normalize(specifier));

    // esbuild checks both relative and package paths for imports from CSS,
    // relative paths first (to match Webpack).
    final path = p.normalize(p.join(sourceDir, specifier));
    final remapped = _checkBrowserMap(p.dirname(path), path, isPackage: false);
    if (remapped != null) {
      if (remapped.path == null) return (path: path, disabled: true);
      final result = _resolveWithoutRemapping(remapped.path!, remapped.scope);
      if (result != null) return result;
    }
    // A path that can only be a directory.
    final relative = RegExp(r'(?:^|[/\\])\.{0,2}$').hasMatch(specifier) ? _loadAsDirectory(path) : _loadAsFileOrDirectory(path);
    if (relative != null) return relative;
    if (!_isPackagePath(specifier)) return null;

    final package = _checkBrowserMap(sourceDir, specifier, isPackage: true);
    if (package == null) return _resolveWithoutRemapping(specifier, sourceDir);
    if (package.path != null) return _resolveWithoutRemapping(package.path!, package.scope);
    // It does not have to exist.
    return (path: _loadNodeModules(specifier, sourceDir)?.path ?? path, disabled: true);
  }

  ResolvedModule? _resolveWithoutRemapping(String specifier, String dir) => _isPackagePath(specifier)
      ? _loadNodeModules(specifier, dir)
      : _loadAsFileOrDirectory(p.normalize(p.join(dir, specifier)));

  /// Whether [path] is a package path (not relative or absolute), as
  /// esbuild's `IsPackagePath`.
  static bool _isPackagePath(String path) =>
      !p.isAbsolute(path) &&
      !path.startsWith('/') &&
      !path.startsWith('./') &&
      !path.startsWith('../') &&
      path != '.' &&
      path != '..' &&
      !(Platform.isWindows && (path.startsWith(r'.\') || path.startsWith(r'..\')));

  static String _resolveSymbolicLinks(String path) {
    try {
      return File(path).resolveSymbolicLinksSync();
    } on FileSystemException {
      return path;
    }
  }

  ResolvedModule? _loadAsFile(String path) => _files.read(path) != null ? (path: path, disabled: false) : null;

  /// The decoded package.json of [dir], or null.
  Map<String, Object?>? _packageJsonOf(String dir) {
    final path = p.join(dir, 'package.json');
    final text = _files.readDependency(path);
    if (text == null) return null;
    final cached = _packageJson[path];
    if (cached != null && cached.$1 == text) return cached.$2;
    Map<String, Object?>? json;
    try {
      final decoded = jsonDecode(text);
      json = decoded is Map<String, Object?> ? decoded : const {};
    } on FormatException {
      // An invalid package.json is ignored, as a missing one.
    }
    _packageJson[path] = (text, json);
    return json;
  }

  /// [dir] and the directories above it.
  static Iterable<String> _ancestors(String dir) sync* {
    while (true) {
      yield dir;
      final parent = p.dirname(dir);
      if (parent == dir) return;
      dir = parent;
    }
  }

  /// What the `browser` map of the closest package.json with one, from [dir],
  /// has instead of [input], an absolute path or the path of a package
  /// ([isPackage]): a null path if it is disabled. Null if it has nothing.
  ({String scope, String? path})? _checkBrowserMap(String dir, String input, {required bool isPackage}) {
    String? scope;
    Map<String, Object?> map = const {};
    for (final ancestor in _ancestors(dir)) {
      if (_packageJsonOf(ancestor)?['browser'] case final Map<String, Object?> browser) {
        scope = ancestor;
        map = browser;
        break;
      }
    }
    if (scope == null) return null;
    final String path;
    if (isPackage) {
      path = input;
    } else {
      path = p.split(p.relative(input, from: scope)).join('/');
      // No bundler supports remapping ".".
      if (path == '.') return null;
    }

    // Strings are replacements, and `false` disables; others are ignored.
    bool has(String key) => map[key] is String || map[key] == false;
    String? find(String path) {
      if (has(path)) return path;
      // If that failed, try assuming this is a directory and looking for an "index" file.
      var index = p.posix.normalize(p.posix.join(path, 'index'));
      if (_isPackagePath(index) && !_isPackagePath(path)) index = './$index';
      return has(index) ? index : null;
    }

    var key = find(path);
    if (key == null && _isPackagePath(path)) {
      if (!isPackage) {
        key = find('./$path');
      } else if (!_ancestors(dir).takeWhile((d) => d != scope).any((d) => p.basename(d) == 'node_modules')) {
        // Browserify allows a browser map entry of "./pkg" to override a
        // package path of "require('pkg')", within the same package.
        final from = p.equals(dir, scope) ? '' : '${p.split(p.relative(dir, from: scope)).join('/')}/';
        key = find('./$from$path');
      }
    }
    if (key == null) return null;
    final value = map[key];
    return (scope: scope, path: value is String ? value : null);
  }

  /// esbuild's `loadAsFileOrDirectory` without resolve extensions.
  ResolvedModule? _loadAsFileOrDirectory(String path) => _loadAsFile(path) ?? _loadAsDirectory(path);

  /// The directory [path], through its package.json main fields or the
  /// `index` its `browser` map replaces (there is no index file without
  /// resolve extensions).
  ResolvedModule? _loadAsDirectory(String path) {
    final json = _packageJsonOf(path);
    for (final field in mainFields) {
      final value = json?[field];
      if (value is! String || value.isEmpty) continue;
      var target = p.normalize(p.join(path, value));
      if (_checkBrowserMap(path, target, isPackage: false) case final remapped?) {
        if (remapped.path == null) return (path: target, disabled: true);
        target = p.normalize(p.join(path, remapped.path!));
      }
      // Is this a file, or a directory with an index?
      if (_loadAsFile(target) ?? _loadIndex(target) case final found?) return found;
    }
    return _loadIndex(path);
  }

  /// `loadAsIndexWithBrowserRemapping`.
  ResolvedModule? _loadIndex(String path) {
    final index = p.join(path, 'index');
    final remapped = _checkBrowserMap(path, index, isPackage: false);
    if (remapped == null) return null;
    if (remapped.path == null) return (path: index, disabled: true);
    return _loadAsFile(p.normalize(p.join(path, remapped.path!)));
  }

  ResolvedModule? _loadNodeModules(String specifier, String dir, {bool forbidImports = false}) {
    final (name, subpath, valid) = _parsePackageName(specifier);

    // The package that has the import.
    for (final packageDir in _ancestors(dir)) {
      final json = _packageJsonOf(packageDir);
      if (json == null) continue;
      if (specifier.startsWith('#') && !forbidImports && json['imports'] != null) {
        return _loadPackageImports(specifier, packageDir, json['imports']!);
      }
      // Self-references.
      final packageName = json['name'];
      if (json['exports'] case final exports? when (packageName is String ? packageName : '') == name) {
        return _loadExport(packageDir, exports, subpath);
      }
      break;
    }

    for (final ancestor in _ancestors(dir)) {
      if (p.basename(ancestor) == 'node_modules') continue;
      final nodeModules = p.join(ancestor, 'node_modules');
      final path = p.normalize(p.join(nodeModules, specifier));
      if (valid) {
        final packageDir = p.normalize(p.join(nodeModules, name));
        final json = _packageJsonOf(packageDir);
        // Packages with `exports` only expose what it maps.
        if (json?['exports'] case final exports?) return _loadExport(packageDir, exports, subpath);
        if (json == null) {
          // Not a package, unless it has no package.json.
        } else if (_checkBrowserMap(packageDir, path, isPackage: false) case final remapped?) {
          if (remapped.path == null) return (path: path, disabled: true);
          final result = _resolveWithoutRemapping(remapped.path!, remapped.scope);
          if (result != null) return result;
        }
      }
      if (_loadAsFileOrDirectory(path) case final found?) return found;
    }
    return null;
  }

  /// `esmParsePackageName`: the name, the subpath (`.` or `./x`) and whether
  /// they are valid.
  static (String, String, bool) _parsePackageName(String specifier) {
    var slash = specifier.indexOf('/');
    if (specifier.startsWith('@')) {
      if (slash < 0) return ('', '', false);
      slash = specifier.indexOf('/', slash + 1);
    }
    final name = slash < 0 ? specifier : specifier.substring(0, slash);
    if (name.isEmpty || name.startsWith('.') || name.contains(r'\') || name.contains('%')) return (name, '', false);
    return (name, '.${specifier.substring(name.length)}', true);
  }

  ResolvedModule? _loadPackageImports(String specifier, String packageDir, Object imports) {
    // Invalid package configuration, or module specifier.
    if (imports is! Map<String, Object?> || !_isValidMap(imports) || specifier == '#') return null;
    final target = _resolveMap(specifier, imports, isImports: true);
    if (target.status == _Status.package) return _loadNodeModules(target.path, packageDir, forbidImports: true);
    return _loadTarget(packageDir, target);
  }

  /// Node's `PACKAGE_EXPORTS_RESOLVE` for [subpath] (`.` or `./x`).
  ResolvedModule? _loadExport(String packageDir, Object exports, String subpath) {
    final keysStartWithDot = exports is Map<String, Object?> && exports.isNotEmpty && exports.keys.first.startsWith('.');
    if (exports is Map<String, Object?> && !_isValidMap(exports)) return null;
    if (subpath == '.') {
      final main = keysStartWithDot ? exports['.'] : exports;
      return main == null ? null : _loadTarget(packageDir, _resolveTarget(main, '', isPattern: false));
    }
    return keysStartWithDot ? _loadTarget(packageDir, _resolveMap(subpath, exports)) : null;
  }

  /// The file [target] names.
  ResolvedModule? _loadTarget(String packageDir, _Target target) {
    if (target.status != _Status.exact && target.status != _Status.inexact) return null;
    final String path;
    try {
      path = Uri.decodeComponent(target.path);
    } on ArgumentError {
      return null;
    }
    // Escaped separators are invalid.
    if (RegExp('%(?:2f|5c)', caseSensitive: false).hasMatch(target.path)) return null;
    if (path.endsWith('/') || path.endsWith(r'\')) return null;
    final file = p.normalize(p.joinAll([packageDir, ...path.split('/')]));
    return target.status == _Status.exact ? _loadAsFile(file) : _loadAsFileOrDirectory(file);
  }

  /// Keys that start with "." and others cannot be together.
  static bool _isValidMap(Map<String, Object?> map) =>
      map.isEmpty || map.keys.every((key) => key.startsWith('.') == map.keys.first.startsWith('.'));

  /// Node's `PACKAGE_IMPORTS_EXPORTS_RESOLVE`.
  _Target _resolveMap(String key, Map<String, Object?> map, {bool isImports = false}) {
    if (!key.endsWith('/') && !key.contains('*') && map.containsKey(key)) {
      return _resolveTarget(map[key], '', isPattern: false, isImports: isImports);
    }
    // Folders (`"./sub/": "./dist/"`) and patterns, the most specific first.
    final expansions = [
      for (final (i, key) in map.keys.indexed)
        if (key.endsWith('/') || key.contains('*')) (i, key),
    ]..sort((a, b) {
        final byPattern = _compareKeys(a.$2, b.$2);
        return byPattern != 0 ? byPattern : a.$1 - b.$1;
      });
    for (final (_, expansion) in expansions) {
      final star = expansion.indexOf('*');
      if (star < 0) {
        if (key.startsWith(expansion)) {
          final target = _resolveTarget(map[expansion], key.substring(expansion.length),
              isPattern: false, isImports: isImports);
          return target.status == _Status.exact ? _Target(_Status.inexact, target.path) : target;
        }
        continue;
      }
      final trailer = expansion.substring(star + 1);
      if (key.startsWith(expansion.substring(0, star)) &&
          (trailer.isEmpty || (key.endsWith(trailer) && key.length >= expansion.length))) {
        return _resolveTarget(map[expansion], key.substring(star, key.length - trailer.length),
            isPattern: true, isImports: isImports);
      }
    }
    return const _Target(_Status.nothing);
  }

  /// Node's `PATTERN_KEY_COMPARE`, as a sort comparator (descending
  /// specificity).
  static int _compareKeys(String a, String b) {
    final starA = a.indexOf('*');
    final starB = b.indexOf('*');
    final baseA = starA < 0 ? a.length : starA;
    final baseB = starB < 0 ? b.length : starB;
    if (baseA != baseB) return baseB - baseA;
    if (starA < 0 || starB < 0) return starA < 0 ? (starB < 0 ? 0 : 1) : -1;
    return b.length - a.length;
  }

  /// Whether a segment after the first one is not allowed.
  static bool _hasInvalidSegment(String path) =>
      path.split(RegExp(r'[/\\]')).skip(1).any((s) => s == '.' || s == '..' || s == 'node_modules');

  /// Node's `PACKAGE_TARGET_RESOLVE`.
  _Target _resolveTarget(Object? target, String subpath, {required bool isPattern, bool isImports = false}) {
    switch (target) {
      case final String target:
        if (!isPattern && subpath.isNotEmpty && !target.endsWith('/')) return const _Target(_Status.invalidSpecifier);
        if (!target.startsWith('./')) {
          if (!isImports || target.startsWith('../') || target.startsWith('/')) return const _Target(_Status.invalidTarget);
          return _Target(_Status.package, isPattern ? target.replaceAll('*', subpath) : '$target$subpath');
        }
        if (_hasInvalidSegment(target)) return const _Target(_Status.invalidTarget);
        if (_hasInvalidSegment(subpath)) return const _Target(_Status.invalidSpecifier);
        final path = p.posix.normalize(target);
        return _Target(_Status.exact, isPattern ? path.replaceAll('*', subpath) : p.posix.normalize('$path/$subpath'));
      case final Map<String, Object?> target:
        if (!_isValidMap(target)) return const _Target(_Status.invalidTarget);
        for (final MapEntry(:key, :value) in target.entries) {
          if (!conditions.contains(key)) continue;
          final result = _resolveTarget(value, subpath, isPattern: isPattern, isImports: isImports);
          if (result.status != _Status.undefined) return result;
        }
        return const _Target(_Status.undefined);
      case final List<Object?> targets:
        if (targets.isEmpty) return const _Target(_Status.nothing);
        var last = _Status.undefined;
        for (final target in targets) {
          final result = _resolveTarget(target, subpath, isPattern: isPattern, isImports: isImports);
          switch (result.status) {
            case _Status.invalidTarget || _Status.nothing:
              last = result.status;
            case _Status.undefined:
              break;
            case _Status.exact || _Status.inexact || _Status.package || _Status.invalidSpecifier:
              return result;
          }
        }
        return _Target(last);
      case null:
        return const _Target(_Status.nothing);
      default:
        return const _Target(_Status.invalidTarget);
    }
  }
}

/// esbuild's `pjStatus`.
enum _Status {
  /// No condition matches: the next one is tried.
  undefined,

  /// There is nothing, or the target is null.
  nothing,
  exact,

  /// In a folder mapping: it can be a directory.
  inexact,

  /// The target of an import is another package.
  package,
  invalidSpecifier,
  invalidTarget,
}

final class _Target {
  const _Target(this.status, [this.path = '']);

  final _Status status;

  /// Relative to the package, or the specifier of [_Status.package].
  final String path;
}
