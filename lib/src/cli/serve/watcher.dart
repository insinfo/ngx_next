// Recursive file watcher with debouncing for `ngx serve`.
import 'dart:async';
import 'dart:io';

import '../paths.dart';
import '../watch_tree.dart';

/// Watches [dirs] and [dependencyDirs] recursively and emits batches of changed
/// absolute paths (normalized, see [normalizePath]) after [debounce] of quiet.
/// Hidden files and directories and editor temporaries are ignored, and so are
/// the generated `*.ngx.dart` files of [dirs], which the dev server writes.
class SourceWatcher {
  SourceWatcher(this.dirs, {this.dependencyDirs = const [], this.files = const {}, this.debounce = const Duration(milliseconds: 40)});

  final List<String> dirs;

  /// The `lib/` directories of other packages, whose generated files are
  /// written by their own `ngx build` or `ngx watch`.
  final List<String> dependencyDirs;

  /// Files outside of [dirs] (normalized paths).
  final Set<String> files;
  final Duration debounce;
  final StreamController<Set<String>> _changes = StreamController<Set<String>>.broadcast();
  final List<StreamSubscription<FileSystemEvent>> _subs = [];
  final Set<String> _pending = {};
  Timer? _timer;

  Stream<Set<String>> get changes => _changes.stream;

  void start() {
    for (final (d, generated) in [for (final d in dirs) (d, false), for (final d in dependencyDirs) (d, true)]) {
      final dir = Directory(d);
      if (!dir.existsSync()) continue;
      final root = normalizePath(dir.absolute.path);
      _subs.add(watchTree(root, skip: _isHidden).listen(
          (e) => _onEvent(e, root, generated: generated),
          onError: (Object e) => stderr.writeln('ngx serve: watcher error on $d: $e')));
    }
    _watchFiles();
  }

  /// Watches the directories of [files] that are not watched already.
  void _watchFiles() {
    final rest = files.where((f) => !dirs.any((d) => isWithinPath(f, normalizePath(Directory(d).absolute.path))));
    for (final dir in {for (final f in rest) File(f).parent.path}) {
      if (!Directory(dir).existsSync()) continue;
      _subs.add(Directory(dir).watch().listen(
          (e) => _add(pathsOf(e).map(normalizePath).where(files.contains)),
          onError: (Object e) => stderr.writeln('ngx serve: watcher error on $dir: $e')));
    }
  }

  /// Whether a change to [path] (relative to a watched directory; `/`
  /// separators, or also `\` on Windows) is relevant to the dev server;
  /// [generated]: those to the `*.ngx.dart` files too.
  static bool isRelevant(String path, {bool? windows, bool generated = false}) {
    final segments = path.split((windows ?? Platform.isWindows) ? RegExp(r'[\\/]') : RegExp('/'));
    final name = segments.last;
    if (name.isEmpty || name.startsWith('.')) return false;
    if (!generated && name.endsWith('.ngx.dart')) return false;
    if (name.endsWith('~') || name.endsWith('.swp') || name.endsWith('.swx') || name.endsWith('.tmp')) return false;
    if (name == '4913') return false; // Vim's write probe.
    // Hidden directories (.dart_tool, .git).
    for (var i = 0; i < segments.length - 1; i++) {
      if (segments[i].startsWith('.') && segments[i] != '.' && segments[i] != '..') return false;
    }
    return true;
  }

  static bool _isHidden(String path) => toPosixPath(path).split('/').last.startsWith('.');

  void _onEvent(FileSystemEvent event, String root, {required bool generated}) {
    if (event.isDirectory) return;
    // Event paths are the watched path joined with the OS spelling of the
    // file name (backslashes on Windows): normalize to one spelling.
    _add(pathsOf(event)
        .map(normalizePath)
        .where((path) => isRelevant(relativePathWithin(path, root) ?? path, generated: generated)));
  }

  void _add(Iterable<String> changed) {
    final paths = changed.toSet();
    if (paths.isEmpty) return;
    _pending.addAll(paths);
    _timer?.cancel();
    _timer = Timer(debounce, _flush);
  }

  void _flush() {
    if (_pending.isEmpty) return;
    final batch = Set<String>.of(_pending);
    _pending.clear();
    _changes.add(batch);
  }

  Future<void> close() async {
    _timer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _changes.close();
  }
}
