// The output of dart2js for the application output of `ngx build`: the
// script of the entry point and its part files (`@defer`), under the names of
// the Angular CLI (`main-<hash>.js`, `chunk-<hash>.js`), with their source
// maps made publishable.
//
// dart2js names the part files after the output (`main.js_1.part.js`) and the
// script loads them by those names (its `deferredPartUris`, resolved against
// the URL of the script itself). The parts are renamed as the CLI names lazy
// chunks (`chunk-[hash]`, whatever `outputHashing`), the names in the script
// are replaced, and then the script is named (`[name]-[hash]` with
// `outputHashing` `all` or `bundles`, else `[name]`). The hashes are
// esbuild's, of the contents without their `sourceMappingURL` comment.
//
// The source maps of dart2js name the sources by their place on this machine;
// published, they name them by their path in the package (`web/main.dart`,
// `lib/app.dart`), by `packages/<name>/<path>` for the other packages, and by
// the `org-dartlang-sdk:///` URI dart2js gives the SDK, with their contents
// unless `sourceMap.sourcesContent` is false. The sources of the SDK and of
// the packages not developed with the application are in its
// `x_google_ignoreList`, as the CLI lists those of `node_modules`. Each script
// with a map gets an ECMA-426 Debug ID, as the CLI 22 gives them
// (inject-debug-ids.ts, utils/debug-id.ts).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../compiler/styles/style_resources.dart' show assetHash;
import '../../service_worker/sha1.dart' show sha1Binary;
import '../../third_party/path/path.dart' as p;
import '../serve/web_compiler.dart' show PackageConfig;

/// A file of the output.
class OutputFile {
  OutputFile(this.path, this.bytes);
  OutputFile.text(this.path, String text) : bytes = Uint8List.fromList(utf8.encode(text));

  /// The path in the browser output, with `/` separators.
  final String path;
  Uint8List bytes;

  String get text => utf8.decode(bytes);
}

/// The scripts of an application compiled by dart2js.
class Dart2JsBundle {
  Dart2JsBundle(this.main, this.chunks, this.files, this.inputs, {this.modules = const []});

  /// The ES modules the entry script imports (the support module of
  /// dart2wasm): initial files that the page can preload.
  final List<String> modules;

  /// The path of the entry script in the output.
  final String main;

  /// The paths of the part files in the output.
  final List<String> chunks;

  /// The scripts and their maps.
  final List<OutputFile> files;

  /// The files dart2js read (its `.deps` file), absolute.
  final List<String> inputs;
}

final RegExp _sourceMappingUrl = RegExp(r'\n//# sourceMappingURL=[^\r\n]*\s*$');
/// The part URIs in the script: `deferredPartUris:["main.js_1.part.js"]`
/// (minified) or `deferredPartUris: ["main.js_1.part.js", ...]`.
final RegExp _partUris = RegExp(r'deferredPartUris:(\s*)\[([^\]]*)\]');

/// Reads the output of dart2js in [compiledDir] (compiled with
/// `-o <compiledDir>/<compiledName>`) as the scripts of the bundle [name]
/// (`main`).
Dart2JsBundle finalizeDart2JsOutput({
  required String compiledDir,
  required String compiledName,
  required String name,
  required bool hashBundles,
  required bool sourceMap,
  required bool sourceMapHidden,
  required bool sourcesContent,
  required String root,
  required String sdkRoot,
  required PackageConfig packages,
}) {
  final files = <OutputFile>[];
  final mainFile = File(p.join(compiledDir, compiledName));
  var main = mainFile.readAsStringSync();

  // The parts, renamed.
  final renamed = <String, String>{};
  final partPattern = RegExp('^${RegExp.escape(compiledName)}_(\\d+)\\.part\\.js\$');
  final parts = [
    for (final e in Directory(compiledDir).listSync())
      if (e is File && partPattern.hasMatch(p.basename(e.path))) e,
  ]..sort((a, b) => _partIndex(a, partPattern).compareTo(_partIndex(b, partPattern)));
  final chunks = <String>[];
  for (final part in parts) {
    final (code, _) = _withoutSourceMappingUrl(part.readAsStringSync());
    final outName = 'chunk-${assetHash(_utf8(code))}.js';
    renamed[p.basename(part.path)] = outName;
    chunks.add(outName);
    files.addAll(_script(outName, code, File('${part.path}.map'),
        sourceMap: sourceMap,
        hidden: sourceMapHidden,
        sourcesContent: sourcesContent,
        root: root,
        sdkRoot: sdkRoot,
        packages: packages));
  }
  if (renamed.isNotEmpty) {
    final match = _partUris.firstMatch(main);
    if (match == null) {
      throw StateError('dart2js wrote part files, but ${mainFile.path} has no deferredPartUris.');
    }
    final uris = (jsonDecode('[${match[2]}]') as List).cast<String>();
    final replaced = [
      for (final uri in uris)
        renamed[uri] ?? (throw StateError('${mainFile.path} loads the part "$uri", which dart2js did not write.')),
    ];
    final separator = match[1]!.isEmpty ? ',' : ', ';
    main = main.replaceRange(
        match.start, match.end, 'deferredPartUris:${match[1]}[${replaced.map(jsonEncode).join(separator)}]');
  }

  final (code, _) = _withoutSourceMappingUrl(main);
  final outName = hashBundles ? '$name-${assetHash(_utf8(code))}.js' : '$name.js';
  files.insertAll(
      0,
      _script(outName, code, File('${mainFile.path}.map'),
          sourceMap: sourceMap,
          hidden: sourceMapHidden,
          sourcesContent: sourcesContent,
          root: root,
          sdkRoot: sdkRoot,
          packages: packages));

  final deps = File('${mainFile.path}.deps');
  final inputs = deps.existsSync()
      ? [
          for (final line in deps.readAsLinesSync())
            if (Uri.tryParse(line.trim()) case final uri? when uri.isScheme('file')) p.normalize(uri.toFilePath()),
        ]
      : const <String>[];
  return Dart2JsBundle(outName, chunks, files, inputs);
}

int _partIndex(File f, RegExp pattern) => int.parse(pattern.firstMatch(p.basename(f.path))![1]!);

Uint8List _utf8(String s) => Uint8List.fromList(utf8.encode(s));

/// [code] without its trailing `sourceMappingURL` comment, and whether it
/// had one.
(String, bool) _withoutSourceMappingUrl(String code) {
  final m = _sourceMappingUrl.firstMatch(code);
  return m == null ? (code, false) : ('${code.substring(0, m.start)}\n', true);
}

/// The script [name] with [code] and its map (from [map], the map dart2js
/// wrote), when [sourceMap].
List<OutputFile> _script(String name, String code, File map,
    {required bool sourceMap,
    required bool hidden,
    required bool sourcesContent,
    required String root,
    required String sdkRoot,
    required PackageConfig packages}) {
  if (!sourceMap || !map.existsSync()) return [OutputFile.text(name, code)];
  final json = jsonDecode(map.readAsStringSync()) as Map<String, Object?>;
  final publishable =
      publishableSourceMap(json, file: name, mapDir: map.parent.path, root: root, sdkRoot: sdkRoot, packages: packages, sourcesContent: sourcesContent);
  final mapText = jsonEncode(publishable);
  final id = generateDebugId(_utf8(mapText));
  var js = injectDebugIdIntoJs(code, id);
  if (!hidden) js = '$js//# sourceMappingURL=$name.map\n';
  return [OutputFile.text(name, js), OutputFile.text('$name.map', injectDebugIdIntoSourceMap(mapText, id))];
}

const String _sdkScheme = 'org-dartlang-sdk';

/// The source map [map] of dart2js (in [mapDir]) for the file [file] of the
/// output, with publishable source names, the contents of the sources (with
/// [sourcesContent]) and the `x_google_ignoreList` of the sources of the SDK
/// and of the packages not developed with the application.
Map<String, Object?> publishableSourceMap(Map<String, Object?> map,
    {required String file,
    required String mapDir,
    required String root,
    required String sdkRoot,
    required PackageConfig packages,
    required bool sourcesContent}) {
  final base = Directory(mapDir).absolute.uri;
  final names = <String?>[];
  final contents = <String?>[];
  final ignore = <int>[];
  final sources = (map['sources'] as List? ?? const []).cast<String?>();
  for (var i = 0; i < sources.length; i++) {
    final source = sources[i];
    final uri = source == null ? null : Uri.tryParse(source);
    String? name = source;
    String? path;
    var vendor = false;
    if (uri != null && uri.isScheme(_sdkScheme)) {
      final rel = uri.pathSegments.join('/');
      path = p.join(sdkRoot, rel);
      vendor = true;
    } else if (uri != null) {
      final resolved = base.resolveUri(uri);
      if (resolved.isScheme('file')) {
        path = p.normalize(resolved.toFilePath());
        if (p.isWithin(root, path)) {
          name = p.split(p.relative(path, from: root)).join('/');
        } else if (packages.packageUriFor(path) case final package?) {
          final packageName = package.pathSegments.first;
          name = 'packages/${package.pathSegments.join('/')}';
          vendor = !packages.localPackages.contains(packageName);
        } else {
          name = p.basename(path);
          vendor = true;
        }
      }
    }
    names.add(name);
    if (sourcesContent) contents.add(path == null ? null : _read(path));
    if (vendor) ignore.add(i);
  }
  return {
    for (final MapEntry(:key, :value) in map.entries)
      if (key != 'sourcesContent' && key != 'x_google_ignoreList') key: value,
    'file': file,
    'sources': names,
    if (sourcesContent) 'sourcesContent': contents,
    if (ignore.isNotEmpty) 'x_google_ignoreList': ignore,
  };
}

String? _read(String path) {
  try {
    return File(path).readAsStringSync();
  } on FileSystemException {
    return null;
  }
}

// Port of angular-cli/packages/angular/build/src/utils/debug-id.ts.

/// Fixed RFC 4122 namespace UUID used to derive deterministic UUIDv5 build/Debug IDs.
const String _angularBuildNamespace = '6f9619ff8b86d011b42d00cf4fc964ff';

/// A deterministic UUIDv5 (RFC 4122 §4.3) Debug ID from the bytes [name].
String generateDebugId(List<int> name) {
  final input = <int>[
    for (var i = 0; i < _angularBuildNamespace.length; i += 2)
      int.parse(_angularBuildNamespace.substring(i, i + 2), radix: 16),
    ...name,
  ];
  final hex = sha1Binary(input);
  final sha = [for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)];
  // Set version (5) in the high nibble of byte 6.
  sha[6] = (sha[6] & 0x0f) | 0x50;
  // Set RFC 4122 variant bits (10xx) in byte 8.
  sha[8] = (sha[8] & 0x3f) | 0x80;
  final h = sha.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
}

final RegExp _debugIdComment = RegExp(r'(\n\/\/# debugId=[^\r\n]*)(\n\/\/# sourceMappingURL=[^\r\n]*)?(\s*)$');
final RegExp _sourceMappingUrlComment = RegExp(r'\n\/\/# sourceMappingURL=[^\r\n]*\s*$');

/// Inserts (or replaces) a `//# debugId=<id>` comment in the JavaScript
/// [text], above its `sourceMappingURL` comment if any.
String injectDebugIdIntoJs(String text, String id) {
  final comment = '//# debugId=$id';
  if (_debugIdComment.hasMatch(text)) {
    return text.replaceFirstMapped(_debugIdComment, (m) => '\n$comment${m[2] ?? ''}${m[3] ?? ''}');
  }
  if (_sourceMappingUrlComment.hasMatch(text)) {
    return text.replaceFirstMapped(_sourceMappingUrlComment, (m) => '\n$comment${m[0]}');
  }
  return text.endsWith('\n') ? '$text$comment\n' : '$text\n$comment\n';
}

/// The source map [json] with the top-level `debugId` [id].
String injectDebugIdIntoSourceMap(String json, String id) {
  final Map<String, Object?> parsed;
  try {
    parsed = jsonDecode(json) as Map<String, Object?>;
  } on FormatException {
    return json;
  }
  if (parsed['debugId'] == id) return json;
  parsed['debugId'] = id;
  final indent = RegExp(r'^[^{]*{\r?\n([ \t]+)').firstMatch(json)?[1];
  return indent == null ? jsonEncode(parsed) : JsonEncoder.withIndent(indent).convert(parsed);
}
