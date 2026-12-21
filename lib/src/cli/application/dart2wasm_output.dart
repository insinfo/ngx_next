// The output of dart2wasm for the application output of `ngx build`
// (`"compiler": "dart2wasm"`, an extension of ngx): the module
// (`main-<hash>.wasm`), its JavaScript support (`main-<hash>.mjs`, which
// `dart compile wasm` writes as `main.mjs`) and the script that loads them
// (`main-<hash>.js`), which `index.html` loads as it would the script of
// dart2js.
//
// The loader is a classic script (so that the `<script defer src>` of a page
// of `ngx serve` loads it too): it imports the support module relative to its
// own URL, compiles the module as it streams in (with its integrity, with
// `subresourceIntegrity`) and runs `main`. The browser needs WasmGC.
//
// dart2wasm names the source map in a `sourceMappingURL` custom section of
// the module: it is rewritten with the published name, or removed. The map is
// always written by the compilation, as its sources are those of the
// licenses (dart2wasm writes no `.deps` file).
//
// TODO(application): dart2wasm with a dart2js fallback for the browsers without
// WasmGC (Flutter's `--wasm` does both), and deferred loading (Dart 3.6 keeps
// the deferred libraries in the main module).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../compiler/styles/style_resources.dart' show assetHash;
import '../../third_party/path/path.dart' as p;
import '../serve/web_compiler.dart' show PackageConfig;
import 'augment_index_html.dart' show sriIntegrityOfBytes;
import 'dart2js_output.dart';
import 'options.dart' show CrossOrigin;

const String _sourceMappingUrlSection = 'sourceMappingURL';

/// Reads the output of `dart compile wasm -o <compiledDir>/main.wasm` as the
/// files of the bundle [name] (`main`).
Dart2JsBundle finalizeDart2WasmOutput({
  required String compiledDir,
  required String name,
  required bool hashBundles,
  required bool sourceMap,
  required bool sourceMapHidden,
  required bool sourcesContent,
  required bool sri,
  required CrossOrigin crossOrigin,
  required String root,
  required String sdkRoot,
  required PackageConfig packages,
}) {
  final files = <OutputFile>[];
  String named(String extension, List<int> contents) =>
      hashBundles ? '$name-${assetHash(Uint8List.fromList(contents))}$extension' : '$name$extension';

  final wasm = removeWasmCustomSection(File(p.join(compiledDir, 'main.wasm')).readAsBytesSync(), _sourceMappingUrlSection);
  final wasmName = named('.wasm', wasm);
  final mapFile = File(p.join(compiledDir, 'main.wasm.map'));
  final map = mapFile.existsSync() ? jsonDecode(mapFile.readAsStringSync()) as Map<String, Object?> : null;
  if (sourceMap && map != null) {
    final publishable = publishableSourceMap(map,
        file: wasmName, mapDir: compiledDir, root: root, sdkRoot: sdkRoot, packages: packages, sourcesContent: sourcesContent);
    final text = jsonEncode(publishable);
    final id = generateDebugId(utf8.encode(text));
    files
      ..add(OutputFile(wasmName,
          sourceMapHidden ? wasm : appendWasmCustomSection(wasm, _sourceMappingUrlSection, _vector(utf8.encode('$wasmName.map')))))
      ..add(OutputFile.text('$wasmName.map', injectDebugIdIntoSourceMap(text, id)));
  } else {
    files.add(OutputFile(wasmName, wasm));
  }

  final mjs = File(p.join(compiledDir, 'main.mjs')).readAsBytesSync();
  final mjsName = named('.mjs', mjs);
  files.add(OutputFile(mjsName, mjs));

  final fetchOptions = <String, String>{
    if (sri) 'integrity': sriIntegrityOfBytes(wasm),
    if (crossOrigin == CrossOrigin.useCredentials) 'credentials': 'include',
  };
  final loader = dart2wasmLoaderScript(mjsName, wasmName, fetchOptions);
  final loaderName = named('.js', utf8.encode(loader));
  files.insert(0, OutputFile.text(loaderName, loader));

  // The sources of the module, for the licenses.
  final inputs = <String>[];
  final base = Directory(compiledDir).absolute.uri;
  for (final source in (map?['sources'] as List? ?? const []).cast<String?>()) {
    final uri = source == null ? null : Uri.tryParse(source);
    if (uri == null) continue;
    if (uri.isScheme('org-dartlang-sdk')) {
      inputs.add(p.joinAll([sdkRoot, ...uri.pathSegments]));
    } else if (base.resolveUri(uri) case final resolved when resolved.isScheme('file')) {
      inputs.add(p.normalize(resolved.toFilePath()));
    }
  }
  return Dart2JsBundle(loaderName, const [], files, inputs, modules: [mjsName]);
}

/// The script that loads the support module [mjs] and the module [wasm]
/// (both relative to the script), and runs `main`.
String dart2wasmLoaderScript(String mjs, String wasm, Map<String, String> fetchOptions) {
  final options = fetchOptions.isEmpty ? '' : ',${jsonEncode(fetchOptions)}';
  return '(function(){var b=document.currentScript.src;'
      'import(new URL(${jsonEncode(mjs)},b).href)'
      '.then(function(m){return m.compileStreaming(fetch(new URL(${jsonEncode(wasm)},b)$options))})'
      '.then(function(a){return a.instantiate({})})'
      '.then(function(i){i.invokeMain()})})();\n';
}

/// The bytes of a WebAssembly `vec(byte)`.
List<int> _vector(List<int> bytes) => [..._leb128(bytes.length), ...bytes];

List<int> _leb128(int value) {
  final out = <int>[];
  do {
    var byte = value & 0x7f;
    value >>= 7;
    if (value != 0) byte |= 0x80;
    out.add(byte);
  } while (value != 0);
  return out;
}

/// The sections of the module [wasm]: (id, start of the section, end of it,
/// start of its payload).
Iterable<(int, int, int, int)> _sections(Uint8List wasm) sync* {
  if (wasm.length < 8 || wasm[0] != 0 || wasm[1] != 0x61 || wasm[2] != 0x73 || wasm[3] != 0x6d) {
    throw const FormatException('Not a WebAssembly module.');
  }
  var i = 8;
  while (i < wasm.length) {
    final start = i;
    final id = wasm[i++];
    var size = 0;
    var shift = 0;
    while (true) {
      final byte = wasm[i++];
      size |= (byte & 0x7f) << shift;
      if (byte & 0x80 == 0) break;
      shift += 7;
    }
    yield (id, start, i + size, i);
    i += size;
  }
}

/// The name of the custom section whose payload starts at [payload].
String _customName(Uint8List wasm, int payload) {
  var length = 0;
  var shift = 0;
  var i = payload;
  while (true) {
    final byte = wasm[i++];
    length |= (byte & 0x7f) << shift;
    if (byte & 0x80 == 0) break;
    shift += 7;
  }
  return utf8.decode(wasm.sublist(i, i + length), allowMalformed: true);
}

/// [wasm] without its custom sections named [name].
Uint8List removeWasmCustomSection(Uint8List wasm, String name) {
  final out = BytesBuilder(copy: false)..add(Uint8List.sublistView(wasm, 0, 8));
  for (final (id, start, end, payload) in _sections(wasm)) {
    if (id == 0 && _customName(wasm, payload) == name) continue;
    out.add(Uint8List.sublistView(wasm, start, end));
  }
  return out.takeBytes();
}

/// [wasm] with a custom section [name] with [data] at its end.
Uint8List appendWasmCustomSection(Uint8List wasm, String name, List<int> data) {
  final payload = [..._vector(utf8.encode(name)), ...data];
  return Uint8List.fromList([...wasm, 0, ..._leb128(payload.length), ...payload]);
}
