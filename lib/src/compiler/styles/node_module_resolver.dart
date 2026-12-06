// Resolution of `node_modules` packages for Sass `@use` / `@forward` /
// `@import` specifiers, as the Angular CLI resolves them: with esbuild's
// resolver (`build.resolve(url, {kind: 'import-rule', resolveDir})`) under
// the stylesheet bundle options of
// angular-cli/packages/angular/build/src/tools/esbuild/stylesheets/bundle-options.ts
// (`platform: 'browser'`, `conditions: ['style', 'sass', ...]`,
// `mainFields: ['style', 'sass']`, `resolveExtensions: []`,
// `preserveSymlinks: false`).
//
// Only the parts of esbuild's resolver that apply to stylesheet imports are
// implemented: CSS specifiers are tried as relative paths first, then as
// packages in the `node_modules` directories of every ancestor directory,
// honoring the package.json `exports` field (conditions, subpath patterns)
// or, without `exports`, the `style`/`sass` main fields. No file extension
// is added (Sass partial / extension / index resolution happens afterwards,
// in the rebasing importer).
//
// TODO(styles): esbuild also applies the package.json `browser` field
// remapping, `imports` (`#name` specifiers) and package self-references; and
// the Angular CLI adds the `production` or `development` condition depending
// on the `optimization` option, which ngx's build model (one generated output
// for development and production) has no equivalent for.
import 'dart:convert';
import 'dart:io';

import '../../third_party/path/path.dart' as p;

class NodeModuleResolver {
  NodeModuleResolver({
    this.conditions = const {'default', 'browser', 'style', 'sass'},
    this.mainFields = const ['style', 'sass'],
  });

  /// Active `exports` conditions (esbuild: `default`, the platform
  /// condition and the configured ones).
  final Set<String> conditions;

  /// package.json fields naming the entry of a package without `exports`.
  final List<String> mainFields;

  final Map<String, Object?> _packageJson = {};
  final Map<String, FileSystemEntityType> _types = {};

  /// Forgets cached file system state (between builds).
  void clear() {
    _packageJson.clear();
    _types.clear();
  }

  /// Resolves [specifier] from [resolveDir], returning an absolute,
  /// symlink-resolved file path or null when it cannot be resolved.
  String? resolve(String specifier, String resolveDir) {
    if (specifier.isEmpty) return null;
    final isPackagePath = _isPackagePath(specifier);
    // esbuild checks both relative and package paths for imports from CSS,
    // relative paths first (to match Webpack).
    final relative = _loadAsFileOrDirectory(p.normalize(p.join(resolveDir, specifier)));
    if (relative != null) return _realPath(relative);
    if (!isPackagePath) return null;
    final result = _loadNodeModules(specifier, resolveDir);
    return result == null ? null : _realPath(result);
  }

  /// Whether [path] is a package path (not relative or absolute), as
  /// esbuild's `IsPackagePath`.
  static bool _isPackagePath(String path) =>
      !p.isAbsolute(path) &&
      !path.startsWith('./') &&
      !path.startsWith('../') &&
      path != '.' &&
      path != '..' &&
      !(Platform.isWindows && (path.startsWith(r'.\') || path.startsWith(r'..\')));

  FileSystemEntityType _type(String path) =>
      _types[path] ??= FileSystemEntity.typeSync(path, followLinks: true);

  String _realPath(String path) {
    try {
      return File(path).resolveSymbolicLinksSync();
    } on FileSystemException {
      return path;
    }
  }

  /// The decoded package.json of [dir], or null.
  Map<String, Object?>? _packageJsonOf(String dir) {
    final path = p.join(dir, 'package.json');
    if (_packageJson.containsKey(path)) return _packageJson[path] as Map<String, Object?>?;
    Map<String, Object?>? json;
    if (_type(path) == FileSystemEntityType.file) {
      try {
        final decoded = jsonDecode(File(path).readAsStringSync());
        if (decoded is Map<String, Object?>) json = decoded;
      } on FormatException {
        // An invalid package.json is ignored, as a missing one.
      } on FileSystemException {
        // Same.
      }
    }
    _packageJson[path] = json;
    return json;
  }

  String? _loadAsFileOrDirectory(String path) {
    final type = _type(path);
    if (type == FileSystemEntityType.file) return path;
    if (type != FileSystemEntityType.directory) return null;
    // Main fields of the directory's package.json.
    final json = _packageJsonOf(path);
    if (json != null) {
      for (final field in mainFields) {
        final value = json[field];
        if (value is! String || value.isEmpty) continue;
        final target = p.normalize(p.join(path, value));
        if (_type(target) == FileSystemEntityType.file) return target;
        // A main field may name a directory with an index (with no resolve
        // extensions, only a file named `index`).
        if (_type(target) == FileSystemEntityType.directory) {
          final index = p.join(target, 'index');
          if (_type(index) == FileSystemEntityType.file) return index;
        }
      }
    }
    final index = p.join(path, 'index');
    if (_type(index) == FileSystemEntityType.file) return index;
    return null;
  }

  String? _loadNodeModules(String specifier, String resolveDir) {
    final parts = specifier.split('/');
    final scoped = parts.length >= 2 && parts.first.startsWith('@');
    final name = scoped ? '${parts[0]}/${parts[1]}' : parts[0];
    final subpath = parts.skip(scoped ? 2 : 1).join('/');
    var dir = p.normalize(p.absolute(resolveDir));
    while (true) {
      if (p.basename(dir) != 'node_modules') {
        final modules = p.join(dir, 'node_modules');
        if (_type(modules) == FileSystemEntityType.directory) {
          final packageDir = p.join(modules, name);
          if (_type(packageDir) == FileSystemEntityType.directory) {
            final json = _packageJsonOf(packageDir);
            final exports = json?['exports'];
            if (json != null && json.containsKey('exports') && exports != null) {
              // Packages with `exports` only expose what it maps.
              final target = _resolveExports(packageDir, exports, subpath.isEmpty ? '.' : './$subpath');
              if (target == null) return null;
              return _type(target) == FileSystemEntityType.file ? target : null;
            }
            final found = _loadAsFileOrDirectory(subpath.isEmpty ? packageDir : p.join(packageDir, subpath));
            if (found != null) return found;
          }
        }
      }
      final parent = p.dirname(dir);
      if (parent == dir) return null;
      dir = parent;
    }
  }

  /// Node's `PACKAGE_EXPORTS_RESOLVE` for [subpath] (`.` or `./x`).
  String? _resolveExports(String packageDir, Object exports, String subpath) {
    Object? mainExport;
    if (exports is String || exports is List) {
      mainExport = exports;
    } else if (exports is Map<String, Object?>) {
      final keys = exports.keys;
      final dotted = keys.where((k) => k.startsWith('.')).length;
      if (dotted == 0) {
        mainExport = exports;
      } else if (dotted != keys.length) {
        return null; // Invalid package configuration.
      }
    } else {
      return null;
    }
    final Map<String, Object?> map = mainExport != null ? {'.': mainExport} : exports as Map<String, Object?>;
    if (subpath == '.') {
      final target = map['.'];
      return target == null ? null : _resolveTarget(packageDir, target, null);
    }
    // Exact match (keys without a pattern).
    if (map.containsKey(subpath) && !subpath.contains('*')) {
      final target = map[subpath];
      return target == null ? null : _resolveTarget(packageDir, target, null);
    }
    // Subpath patterns, most specific first (Node's PATTERN_KEY_COMPARE).
    final patternKeys = [
      for (final k in map.keys)
        if (k.indexOf('*') != -1 && k.indexOf('*') == k.lastIndexOf('*')) k,
    ]..sort(_patternKeyCompare);
    for (final key in patternKeys) {
      final star = key.indexOf('*');
      final base = key.substring(0, star);
      final trailer = key.substring(star + 1);
      if (subpath.startsWith(base) && subpath != base) {
        if (trailer.isEmpty || (subpath.endsWith(trailer) && subpath.length >= key.length)) {
          final match = subpath.substring(base.length, subpath.length - trailer.length);
          final target = map[key];
          return target == null ? null : _resolveTarget(packageDir, target, match);
        }
      }
    }
    // Legacy folder mappings (`"./sub/": "./dist/"`), still honored by esbuild.
    String? folder;
    for (final k in map.keys) {
      if (k.endsWith('/') && subpath.startsWith(k) && (folder == null || k.length > folder.length)) folder = k;
    }
    if (folder != null) {
      final target = map[folder];
      if (target is String && target.endsWith('/')) {
        return _resolveTarget(packageDir, '$target${subpath.substring(folder.length)}', null);
      }
    }
    return null;
  }

  /// Node's `PATTERN_KEY_COMPARE`, as a sort comparator (descending
  /// specificity).
  static int _patternKeyCompare(String a, String b) {
    final aStar = a.indexOf('*');
    final bStar = b.indexOf('*');
    final baseA = aStar == -1 ? a.length : aStar + 1;
    final baseB = bStar == -1 ? b.length : bStar + 1;
    if (baseA > baseB) return -1;
    if (baseB > baseA) return 1;
    if (aStar == -1) return 1;
    if (bStar == -1) return -1;
    if (a.length > b.length) return -1;
    if (b.length > a.length) return 1;
    return 0;
  }

  /// Node's `PACKAGE_TARGET_RESOLVE`.
  String? _resolveTarget(String packageDir, Object? target, String? patternMatch) {
    if (target is String) {
      if (!target.startsWith('./')) return null;
      final resolved = patternMatch == null ? target : target.replaceAll('*', patternMatch);
      final segments = resolved.substring(2).split(RegExp(r'[/\\]'));
      if (segments.any((s) => s == '..' || s == '.' || s == 'node_modules')) return null;
      return p.normalize(p.join(packageDir, resolved));
    }
    if (target is List) {
      for (final t in target) {
        final r = _resolveTarget(packageDir, t, patternMatch);
        if (r != null) return r;
      }
      return null;
    }
    if (target is Map<String, Object?>) {
      for (final e in target.entries) {
        if (e.key == 'default' || conditions.contains(e.key)) {
          final r = _resolveTarget(packageDir, e.value, patternMatch);
          if (r != null) return r;
        }
      }
      return null;
    }
    return null;
  }
}
