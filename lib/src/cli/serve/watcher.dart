// Recursive file watcher with debouncing for `ngx serve`.
import 'dart:async';
import 'dart:io';

import '../paths.dart';

/// Watches [dirs] recursively and emits batches of changed absolute paths
/// (normalized, see [normalizePath]) after [debounce] of quiet. Generated `*.ngx.dart` files, hidden files and
/// directories, and editor temporaries are ignored.
class SourceWatcher {
  SourceWatcher(this.dirs, {this.debounce = const Duration(milliseconds: 40)});

  final List<String> dirs;
  final Duration debounce;
  final StreamController<Set<String>> _changes = StreamController<Set<String>>.broadcast();
  final List<StreamSubscription<FileSystemEvent>> _subs = [];
  final Set<String> _pending = {};
  Timer? _timer;

  Stream<Set<String>> get changes => _changes.stream;

  void start() {
    for (final d in dirs) {
      final dir = Directory(d);
      if (!dir.existsSync()) continue;
      final root = normalizePath(dir.absolute.path);
      _subs.add(dir.watch(recursive: true).listen((e) => _onEvent(e.path, root, e.isDirectory),
          onError: (Object e) => stderr.writeln('ngx serve: watcher error on $d: $e')));
    }
  }

  /// Whether a change to [path] (relative to a watched directory; `/`
  /// separators, or also `\` on Windows) is relevant to the dev server.
  static bool isRelevant(String path, {bool? windows}) {
    final segments = path.split((windows ?? Platform.isWindows) ? RegExp(r'[\\/]') : RegExp('/'));
    final name = segments.last;
    if (name.isEmpty || name.startsWith('.')) return false;
    if (name.endsWith('.ngx.dart')) return false;
    if (name.endsWith('~') || name.endsWith('.swp') || name.endsWith('.swx') || name.endsWith('.tmp')) return false;
    if (name == '4913') return false; // Vim's write probe.
    // Hidden directories (.dart_tool, .git).
    for (var i = 0; i < segments.length - 1; i++) {
      if (segments[i].startsWith('.') && segments[i] != '.' && segments[i] != '..') return false;
    }
    return true;
  }

  void _onEvent(String path, String root, bool isDirectory) {
    if (isDirectory) return;
    // Event paths are the watched path joined with the OS spelling of the
    // file name (backslashes on Windows): normalize to one spelling.
    final p = normalizePath(path);
    if (!isRelevant(relativePathWithin(p, root) ?? p)) return;
    _pending.add(p);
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
