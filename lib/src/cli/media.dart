// The files of `web/media/`: those referenced by the `url()`s of the
// stylesheets (see ../compiler/styles/style_resources.dart), copied there by
// the build under names with the hash of their contents.
//
// The directory may have files of the application too, so the names ngx wrote
// are kept in a manifest; a file that is no longer referenced is removed only
// if it is listed and still has the contents its name says.
import 'dart:io';

import '../compiler/styles/style_resources.dart';
import 'build.dart' show BuildStats;
import 'paths.dart';

/// The names of the files of `web/media/` written by ngx, one per line,
/// relative to the package root.
const String mediaManifest = '.dart_tool/ngx/media.txt';

/// Copies the files [media] (their source by name) to `web/media/` of the
/// package at [root], unless they are there, and removes the ones of earlier
/// builds that are no longer used.
void writeMedia(String root, Map<String, String> media, BuildStats stats) {
  final known = _readManifest(root);
  if (known.isEmpty && media.isEmpty) return;
  final dir = joinPath(root, 'web/$mediaDirectory');
  media.forEach((name, source) {
    final target = File(joinPath(dir, name));
    final from = File(source);
    final st = target.statSync();
    if (st.type == FileSystemEntityType.file && st.size == from.statSync().size) return;
    final bytes = from.readAsBytesSync();
    // Changed since the stylesheet was compiled: the next build has it under
    // its new name.
    if (assetHash(bytes) != hashOfMediaFileName(name)) return;
    target.parent.createSync(recursive: true);
    target.writeAsBytesSync(bytes);
    stats.writtenFiles++;
  });
  for (final name in known) {
    if (media.containsKey(name)) continue;
    if (_delete(dir, name)) {
      stats.deletedFiles++;
      stats.deletedPaths.add(joinPath(dir, name));
    }
  }
  if (media.length != known.length || !known.containsAll(media.keys)) {
    final manifest = File(joinPath(root, mediaManifest));
    if (media.isEmpty) {
      manifest.deleteSync();
    } else {
      manifest.parent.createSync(recursive: true);
      manifest.writeAsStringSync([for (final n in media.keys.toList()..sort()) '$n\n'].join());
    }
  }
}

/// Removes the files written by [writeMedia] (`ngx clean`); returns how many.
int cleanMedia(String root) {
  final known = _readManifest(root);
  var n = 0;
  for (final name in known) {
    if (_delete(joinPath(root, 'web/$mediaDirectory'), name)) n++;
  }
  final manifest = File(joinPath(root, mediaManifest));
  if (manifest.existsSync()) manifest.deleteSync();
  return n;
}

/// Whether [path] is a file of the media directory of [webDir] that ngx may
/// have written: a source file it depends on is watched instead.
bool isMediaOutput(String path, String webDir) =>
    isWithinPath(path, joinPath(webDir, mediaDirectory)) && hashOfMediaFileName(path) != null;

Set<String> _readManifest(String root) {
  try {
    return {
      for (final name in File(joinPath(root, mediaManifest)).readAsLinesSync())
        if (isSafeRelativePath(name) && hashOfMediaFileName(name) != null) name,
    };
  } on FileSystemException {
    return const {};
  }
}

/// Deletes the file [name] of [dir] (and [dir], once empty), unless it is
/// not the one ngx wrote.
bool _delete(String dir, String name) {
  final file = File(joinPath(dir, name));
  if (!file.existsSync() || assetHash(file.readAsBytesSync()) != hashOfMediaFileName(name)) return false;
  file.deleteSync();
  if (Directory(dir).listSync().isEmpty) Directory(dir).deleteSync();
  return true;
}
