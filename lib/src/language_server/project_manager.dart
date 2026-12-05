// Maps files to projects. A project is one Dart package (the directory of the
// nearest pubspec.yaml, or of a .dart_tool/package_config.json when there is
// no pubspec) that uses ngx_next; it owns one NgxLanguageService.
//
// This is the Dart counterpart of the Angular server's ProjectManager, where
// a project is a tsconfig: projects are created lazily for the first file
// that needs one, a workspace may hold any number of them (multi-root), and a
// project is recreated when its configuration (pubspec.yaml or the package
// config written by `dart pub get`) changes.
import 'dart:io';

import '../language_service/api.dart';
import 'logger.dart';
import 'uri.dart';

/// Creates the language service of a package.
typedef LanguageServiceFactory = NgxLanguageService Function(String packageRoot);

class Project {
  Project(this.root, this.service);

  /// The package root directory.
  final String root;
  final NgxLanguageService service;

  /// Paths opened in [service] by the client.
  final Set<String> openPaths = {};

  /// Whether `fileChangedOnDisk` is meaningful for [path] in this project.
  bool contains(String path) => isWithin(root, path);
}

class ProjectManager {
  ProjectManager({required this.factory, required this.logger, this.onLoadingStart, this.onLoadingFinish});

  final LanguageServiceFactory factory;
  final ServerLogger logger;

  /// Notified around project creation (the client shows a progress indicator).
  final void Function(String root)? onLoadingStart;
  final void Function(String root)? onLoadingFinish;

  /// Called after a project was created, e.g. to start a file watcher.
  void Function(Project project)? onProjectCreated;

  /// Called after a project was disposed.
  void Function(Project project)? onProjectDisposed;

  final _projects = <String, Project>{};
  final _rootByDir = <String, String?>{};
  final _usesNgx = <String, bool>{};
  final _workspaceFolders = <String>[];
  final _failedRoots = <String>{};

  Iterable<Project> get projects => _projects.values;

  List<String> get workspaceFolders => List.unmodifiable(_workspaceFolders);

  void addWorkspaceFolder(String path) {
    if (!_workspaceFolders.contains(path)) _workspaceFolders.add(path);
  }

  /// Forgets a workspace folder and disposes the projects inside it that no
  /// longer have open files.
  void removeWorkspaceFolder(String path) {
    _workspaceFolders.remove(path);
    for (final project in _projects.values.toList()) {
      if (isWithin(path, project.root) && project.openPaths.isEmpty) dispose(project.root);
    }
  }

  /// The project that owns [path], creating it if needed. Null when the file
  /// is not in a package that uses ngx_next.
  Project? projectFor(String path, {bool create = true}) {
    final root = packageRootFor(path);
    if (root == null) return null;
    final existing = _projects[root];
    if (existing != null || !create) return existing;
    if (!_packageUsesNgx(root) || _failedRoots.contains(root)) return null;
    return _create(root);
  }

  /// Project with the given root, if loaded.
  Project? projectAt(String root) => _projects[root];

  Project? _create(String root) {
    logger.info('Creating ngx language service for $root');
    onLoadingStart?.call(root);
    final sw = Stopwatch()..start();
    try {
      final project = Project(root, factory(root));
      _projects[root] = project;
      logger.info('Project $root loaded in ${sw.elapsedMilliseconds}ms');
      onProjectCreated?.call(project);
      return project;
    } catch (e, st) {
      // Do not retry on every request; a configuration change clears this.
      _failedRoots.add(root);
      logger.error('Failed to create the language service for $root: $e\n$st');
      return null;
    } finally {
      onLoadingFinish?.call(root);
    }
  }

  /// Drops the project at [root]. Its files must be re-opened in a new one.
  void dispose(String root) {
    final project = _projects.remove(root);
    if (project == null) return;
    logger.info('Disposing project $root');
    // TODO(ngx): call a dispose hook once NgxLanguageService exposes one.
    onProjectDisposed?.call(project);
  }

  /// Forgets cached package roots and ngx usage, e.g. after a pubspec.yaml
  /// was created or deleted.
  void invalidateConfiguration() {
    _rootByDir.clear();
    _usesNgx.clear();
    _failedRoots.clear();
  }

  /// The package root that contains [path]: the closest ancestor directory
  /// with a pubspec.yaml, else the closest with .dart_tool/package_config.json.
  /// Null for files in the pub cache or under `.dart_tool`, which belong to no
  /// project of their own.
  String? packageRootFor(String path) {
    if (_isInPubCache(path)) return null;
    final dir = dirname(path);
    if (_rootByDir.containsKey(dir)) return _rootByDir[dir];
    final visited = <String>[];
    String? root;
    String? packageConfigRoot;
    var current = dir;
    while (true) {
      final cached = _rootByDir[current];
      if (cached != null || _rootByDir.containsKey(current)) {
        root = cached;
        break;
      }
      visited.add(current);
      if (basename(current) == '.dart_tool') {
        root = null;
        break;
      }
      if (File(joinPath(current, 'pubspec.yaml')).existsSync()) {
        root = current;
        break;
      }
      if (packageConfigRoot == null &&
          File(joinPath(joinPath(current, '.dart_tool'), 'package_config.json')).existsSync()) {
        packageConfigRoot = current;
      }
      final parent = dirname(current);
      if (parent == current) break;
      current = parent;
    }
    root ??= packageConfigRoot;
    for (final d in visited) {
      _rootByDir[d] = root;
    }
    return root;
  }

  bool _packageUsesNgx(String root) => _usesNgx.putIfAbsent(root, () {
        final result = packageUsesNgx(root);
        if (!result) logger.info('$root does not depend on ngx_next; ngx language features are off for it.');
        return result;
      });

  static bool _isInPubCache(String path) {
    final sep = pathSeparator;
    final pubCache = Platform.environment['PUB_CACHE'];
    if (pubCache != null && pubCache.isNotEmpty && isWithin(pubCache, path)) return true;
    return path.contains('$sep.pub-cache$sep') || path.contains('${sep}Pub${sep}Cache$sep');
  }
}

/// Whether the package at [root] is ngx_next itself or depends on it.
bool packageUsesNgx(String root) {
  final pubspec = File(joinPath(root, 'pubspec.yaml'));
  if (pubspec.existsSync()) {
    try {
      final text = pubspec.readAsStringSync();
      if (RegExp(r'^name:\s*ngx_next\s*$', multiLine: true).hasMatch(text)) return true;
      // A key `ngx_next:` indented under dependencies / dev_dependencies /
      // dependency_overrides.
      if (RegExp(r'^[ \t]+ngx_next[ \t]*:', multiLine: true).hasMatch(text)) return true;
    } on FileSystemException {
      // Fall through to the package config.
    }
  }
  final config = File(joinPath(joinPath(root, '.dart_tool'), 'package_config.json'));
  if (config.existsSync()) {
    try {
      return RegExp(r'"name"\s*:\s*"ngx_next"').hasMatch(config.readAsStringSync());
    } on FileSystemException {
      return false;
    }
  }
  return false;
}
