// Recursive file watcher with debouncing for `ngx serve`.
import 'dart:async';
import 'dart:io';

/// Watches [dirs] recursively and emits batches of changed absolute paths
/// after [debounce] of quiet. Generated `*.ngx.dart` files, hidden files and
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
      final prefix = d.endsWith(Platform.pathSeparator) ? d : '$d${Platform.pathSeparator}';
      _subs.add(dir.watch(recursive: true).listen((e) => _onEvent(e.path, prefix, e.isDirectory),
          onError: (Object e) => stderr.writeln('ngx serve: watcher error on $d: $e')));
    }
  }

  /// Whether a change to [path] (relative to a watched directory) is
  /// relevant to the dev server.
  static bool isRelevant(String path) {
    final name = path.substring(path.lastIndexOf(Platform.pathSeparator) + 1);
    if (name.isEmpty || name.startsWith('.')) return false;
    if (name.endsWith('.ngx.dart')) return false;
    if (name.endsWith('~') || name.endsWith('.swp') || name.endsWith('.swx') || name.endsWith('.tmp')) return false;
    if (name == '4913') return false; // Vim's write probe.
    final sep = Platform.pathSeparator;
    if (path.startsWith('.') || path.contains('$sep.')) return false; // Hidden dirs (.dart_tool, .git).
    return true;
  }

  void _onEvent(String path, String dirPrefix, bool isDirectory) {
    if (isDirectory) return;
    if (!isRelevant(path.startsWith(dirPrefix) ? path.substring(dirPrefix.length) : path)) return;
    _pending.add(path);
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
