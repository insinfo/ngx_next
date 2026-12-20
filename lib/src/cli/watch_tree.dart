// Recursive file watching on every platform.
//
// `Directory.watch(recursive: true)` is recursive on macOS and Windows only:
// Linux's inotify watches one directory, and Dart ignores the flag there. A
// tree is then watched one directory at a time.
import 'dart:async';
import 'dart:io';

import 'paths.dart';

/// Watches [dir] and everything under it, starting when the stream is listened
/// to (it has a single subscription).
///
/// The files of a directory that appears (created, or moved in) are reported
/// as created, some of them possibly twice: the platforms report the directory
/// only, or also the files written after the watch of it started.
///
/// Directories for which [skip] (given a normalized absolute path) returns true
/// are not entered. This only saves watches: where the platform watches
/// recursively, their events are still reported. Links to directories are not
/// followed.
///
/// [perDirectory] tells whether the tree is watched one directory at a time;
/// by default, when the platform requires it.
Stream<FileSystemEvent> watchTree(String dir, {bool Function(String path)? skip, bool? perDirectory}) =>
    _TreeWatcher(normalizePath(Directory(dir).absolute.path), skip ?? (_) => false, perDirectory ?? Platform.isLinux)
        .events;

/// The paths [event] is about: a move has two of them.
List<String> pathsOf(FileSystemEvent event) => [
      event.path,
      if (event is FileSystemMoveEvent)
        if (event.destination case final destination?) destination,
    ];

class _TreeWatcher {
  _TreeWatcher(this.root, this.skip, this.perDirectory);

  final String root;
  final bool Function(String path) skip;
  final bool perDirectory;

  late final StreamController<FileSystemEvent> _events =
      StreamController<FileSystemEvent>(onListen: () => _watch(root, isNew: false), onCancel: _close);
  Stream<FileSystemEvent> get events => _events.stream;

  /// The watch of each directory; only that of [root] when the platform watches
  /// recursively.
  final Map<String, StreamSubscription<FileSystemEvent>> _watches = {};

  void _watch(String dir, {required bool isNew}) {
    if (_events.isClosed || _watches.containsKey(dir)) return;
    try {
      _watches[dir] = Directory(dir).watch(recursive: !perDirectory).listen(_onEvent,
          onError: _events.addError, onDone: () => _watches.remove(dir));
    } on FileSystemException catch (e, st) {
      // Deleted in the meantime, or out of watches (inotify has a limit).
      if (Directory(dir).existsSync()) _events.addError(e, st);
      return;
    }
    // Once watched: what is created from here on is reported or listed.
    if (perDirectory || isNew) _enter(dir, isNew: isNew);
  }

  /// Watches the directories in [dir], and reports the files when it [isNew].
  void _enter(String dir, {required bool isNew}) {
    final List<FileSystemEntity> children;
    try {
      children = Directory(dir).listSync(followLinks: false);
    } on FileSystemException {
      return; // Deleted in the meantime.
    }
    for (final child in children) {
      final path = normalizePath(child.path);
      if (child is Directory) {
        _onDirectory(path, isNew: isNew);
      } else if (isNew) {
        _events.add(FileSystemCreateEvent(child.path, false));
      }
    }
  }

  void _onDirectory(String path, {required bool isNew}) {
    if (skip(path)) return;
    if (perDirectory) {
      _watch(path, isNew: isNew);
    } else if (isNew) {
      _enter(path, isNew: true);
    }
  }

  void _onEvent(FileSystemEvent event) {
    if (_events.isClosed) return;
    _events.add(event);
    switch (event) {
      case FileSystemCreateEvent(isDirectory: true):
        _onDirectory(normalizePath(event.path), isNew: true);
      case FileSystemMoveEvent(isDirectory: true, :final destination):
        _unwatch(normalizePath(event.path));
        if (destination != null) _onDirectory(normalizePath(destination), isNew: true);
      // Dart does not tell whether it was a directory.
      case FileSystemDeleteEvent():
        _unwatch(normalizePath(event.path));
      default:
        break;
    }
  }

  /// Forgets [dir], which is gone: a moved directory keeps its inotify watch,
  /// that would go on reporting the old path.
  void _unwatch(String dir) {
    if (!perDirectory || dir == root || !_watches.containsKey(dir)) return;
    for (final path in [..._watches.keys]) {
      if (isWithinPath(path, dir)) unawaited(_watches.remove(path)!.cancel());
    }
  }

  Future<void> _close() async {
    final watches = [..._watches.values];
    _watches.clear();
    await Future.wait([for (final w in watches) w.cancel()]);
  }
}
