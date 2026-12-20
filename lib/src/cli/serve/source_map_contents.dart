// The source maps of dart2js and dart2wasm name the sources by their place on
// this machine (a relative path, or a `file:` URI) and those of the SDK by
// `org-dartlang-sdk:` URIs: a browser can read none of them. The dev server
// sends the sources inside of the map.
import 'dart:convert';
import 'dart:io';

import '../paths.dart';
import 'ddc_compiler.dart' show appScheme;
import 'mime.dart';
import 'web_compiler.dart';

const String _sdkScheme = 'org-dartlang-sdk';

/// The source map [file] with the text of its sources (`sourcesContent`),
/// named by their `package:` URI, or by their path in the application at
/// [root]; null if it does not exist.
CompiledAsset? sourceMapWithContents(File file, {required String root, required String sdkRoot, PackageConfig? packages}) {
  final stat = file.statSync();
  if (stat.type != FileSystemEntityType.file) return null;
  final map = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
  final base = file.absolute.parent.uri;
  final names = <String?>[];
  final contents = <String?>[];
  for (final source in (map['sources']! as List).cast<String?>()) {
    final (name, path) = _sourceOf(source, base, root, sdkRoot, packages);
    names.add(name);
    contents.add(path == null ? null : _read(path));
  }
  map['sources'] = names;
  map['sourcesContent'] = contents;
  return CompiledAsset.text(jsonEncode(map), contentType: contentTypeFor(file.path), etag: fileEtag(stat));
}

/// The name of [source] for the browser, and its file.
(String? name, String? path) _sourceOf(
    String? source, Uri base, String root, String sdkRoot, PackageConfig? packages) {
  final uri = source == null ? null : Uri.tryParse(source);
  if (uri == null) return (source, null);
  if (uri.isScheme(_sdkScheme)) {
    final path = uri.pathSegments.join('/');
    return (source, isSafeRelativePath(path) ? joinPath(sdkRoot, path) : null);
  }
  final resolved = base.resolveUri(uri);
  if (!resolved.isScheme('file')) return (source, null);
  final path = normalizePath(resolved.toFilePath());
  if (packages?.packageUriFor(path) case final name?) return ('$name', path);
  final inApp = relativePathWithin(path, root);
  return (inApp == null ? source : '$appScheme:///$inApp', path);
}

String? _read(String path) {
  try {
    return File(path).readAsStringSync();
  } on FileSystemException {
    return null;
  }
}
