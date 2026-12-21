// The service worker manifest, the output of dart2wasm and the base href of
// the locales of the application output.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ngx_next/src/cli/application/application_builder.dart';
import 'package:ngx_next/src/cli/application/assets.dart';
import 'package:ngx_next/src/cli/application/augment_index_html.dart' show sriIntegrityOfBytes;
import 'package:ngx_next/src/cli/application/dart2js_output.dart';
import 'package:ngx_next/src/cli/application/dart2wasm_output.dart';
import 'package:ngx_next/src/cli/application/options.dart';
import 'package:ngx_next/src/cli/application/service_worker.dart';
import 'package:ngx_next/src/cli/localize.dart';
import 'package:ngx_next/src/cli/serve/web_compiler.dart' show PackageConfig;
import 'package:ngx_next/src/compiler/styles/style_resources.dart' show assetHash;
import 'package:ngx_next/src/service_worker/sha1.dart';
import 'package:ngx_next/src/third_party/path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('ngx_application_outputs'));
  tearDown(() => temp.deleteSync(recursive: true));

  test('getLocaleBaseHref and joinUrlParts, as in the CLI', () {
    expect(getLocaleBaseHref(null, const LocaleOutput('fr')), '/fr/');
    expect(getLocaleBaseHref('/app/', const LocaleOutput('fr')), '/app/fr/');
    expect(getLocaleBaseHref('app/', const LocaleOutput('fr')), 'app/fr/');
    expect(getLocaleBaseHref('/', const LocaleOutput('es-419', subPath: 'es')), '/es/');
    expect(getLocaleBaseHref('/app', const LocaleOutput('pt', baseHref: '/portugues/')), '/app/portugues/');
    expect(getLocaleBaseHref('/app/', const LocaleOutput('en', subPath: '')), '/app/');
    expect(getLocaleBaseHref(null, const LocaleOutput('en', subPath: '', baseHref: '')), isNull);
    expect(getLocaleBaseHref('https://cdn.example.com/', const LocaleOutput('fr')), 'https://cdn.example.com/fr/');
    expect(joinUrlParts(['', '/a/', 'b']), '/a/b');
  });

  group('service worker', () {
    test('ngsw.json of the output files and the assets', () async {
      final config = File(p.join(temp.path, 'ngsw-config.json'))
        ..writeAsStringSync(jsonEncode({
          'index': '/ignored.html',
          'assetGroups': [
            {
              'name': 'app',
              'installMode': 'prefetch',
              'resources': {
                'files': ['/favicon.ico', '/index.html', '/*.css', '/*.js']
              }
            }
          ]
        }));
      final favicon = File(p.join(temp.path, 'favicon.ico'))..writeAsStringSync('icon');
      final manifest = jsonDecode(await generateServiceWorkerManifest(
        root: temp.path,
        configPath: config.path,
        baseHref: '/app/',
        indexHtml: 'index.html',
        files: [OutputFile.text('index.html', '<html></html>'), OutputFile.text('main-ABC.js', 'main();')],
        assets: [AssetFile(favicon.path, 'favicon.ico')],
      )) as Map<String, Object?>;
      expect(manifest['index'], '/app/index.html');
      final group = (manifest['assetGroups'] as List).single as Map<String, Object?>;
      expect(group['urls'], ['/app/favicon.ico', '/app/index.html', '/app/main-ABC.js']);
      expect(manifest['hashTable'], {
        '/app/favicon.ico': sha1Binary(utf8.encode('icon')),
        '/app/index.html': sha1Binary(utf8.encode('<html></html>')),
        '/app/main-ABC.js': sha1Binary(utf8.encode('main();')),
      });
    });

    test('a missing configuration is the error of the CLI', () {
      expect(
          generateServiceWorkerManifest(
              root: temp.path, configPath: p.join(temp.path, 'ngsw-config.json'), baseHref: '/', files: [], assets: []),
          throwsA(isA<StateError>()
              .having((e) => e.message, 'message', 'Service worker configuration file "ngsw-config.json" could not be found.')));
    });
  });

  group('dart2wasm', () {
    Uint8List module(List<List<int>> sections) => Uint8List.fromList([0, 0x61, 0x73, 0x6d, 1, 0, 0, 0, for (final s in sections) ...s]);
    // A type section (id 1) and the sourceMappingURL custom section of dart2wasm.
    final type = [1, 1, 0];
    final sourceMap = [0, 31, 16, ...utf8.encode('sourceMappingURL'), 13, ...utf8.encode('main.wasm.map')];

    test('custom sections are removed and appended', () {
      final wasm = module([type, sourceMap]);
      expect(removeWasmCustomSection(wasm, 'sourceMappingURL'), module([type]));
      expect(appendWasmCustomSection(module([type]), 'sourceMappingURL', [13, ...utf8.encode('main.wasm.map')]), wasm);
      expect(() => removeWasmCustomSection(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]), 'x'), throwsFormatException);
    });

    test('the loader, the module and the support module, hashed, with integrity', () {
      final root = p.join(temp.path, 'app');
      final compiled = p.join(root, '.dart_tool', 'ngx', 'application', 'dart2wasm');
      Directory(compiled).createSync(recursive: true);
      Directory(p.join(root, 'web')).createSync();
      File(p.join(root, 'web', 'main.dart')).writeAsStringSync('void main() {}\n');
      File(p.join(root, '.dart_tool', 'package_config.json')).writeAsStringSync(jsonEncode({
        'configVersion': 2,
        'packages': [
          {'name': 'app', 'rootUri': '../', 'packageUri': 'lib/'}
        ],
      }));
      File(p.join(compiled, 'main.wasm')).writeAsBytesSync(module([type, sourceMap]));
      File(p.join(compiled, 'main.mjs')).writeAsStringSync('export async function compileStreaming(s) {}\n');
      File(p.join(compiled, 'main.wasm.map')).writeAsStringSync(jsonEncode({
        'version': 3,
        'sources': ['../../../../web/main.dart', 'org-dartlang-sdk:///lib/core/core.dart'],
        'names': [],
        'mappings': 'AAAA',
      }));
      Dart2JsBundle finalize({bool sourceMap = false, bool hidden = false}) => finalizeDart2WasmOutput(
          compiledDir: compiled,
          name: 'main',
          hashBundles: true,
          sourceMap: sourceMap,
          sourceMapHidden: hidden,
          sourcesContent: true,
          sri: true,
          crossOrigin: CrossOrigin.useCredentials,
          root: root,
          sdkRoot: p.join(temp.path, 'sdk'),
          packages: PackageConfig.load(File(p.join(root, '.dart_tool', 'package_config.json'))));

      final bundle = finalize();
      final files = {for (final f in bundle.files) f.path: f};
      final bare = module([type]);
      final wasmName = 'main-${assetHash(bare)}.wasm';
      final mjsName = 'main-${assetHash(utf8.encode('export async function compileStreaming(s) {}\n'))}.mjs';
      expect(files[wasmName]!.bytes, bare);
      expect(bundle.modules, [mjsName]);
      expect(bundle.chunks, isEmpty);
      expect(bundle.main, matches(RegExp(r'^main-[A-Z2-7]{8}\.js$')));
      expect(
          files[bundle.main]!.text,
          '(function(){var b=document.currentScript.src;import(new URL("$mjsName",b).href)'
          '.then(function(m){return m.compileStreaming(fetch(new URL("$wasmName",b),'
          '{"integrity":"${sriIntegrityOfBytes(bare)}","credentials":"include"}))})'
          '.then(function(a){return a.instantiate({})}).then(function(i){i.invokeMain()})})();\n');
      expect(bundle.inputs, [p.join(temp.path, 'sdk', 'lib', 'core', 'core.dart'), p.join(root, 'web', 'main.dart')]..sort());

      final mapped = finalize(sourceMap: true);
      final mappedFiles = {for (final f in mapped.files) f.path: f};
      expect(mappedFiles[wasmName]!.bytes, appendWasmCustomSection(bare, 'sourceMappingURL', [utf8.encode('$wasmName.map').length, ...utf8.encode('$wasmName.map')]));
      final map = jsonDecode(mappedFiles['$wasmName.map']!.text) as Map<String, Object?>;
      expect(map['sources'], ['web/main.dart', 'org-dartlang-sdk:///lib/core/core.dart']);
      expect(map['debugId'], isA<String>());
      expect({for (final f in finalize(sourceMap: true, hidden: true).files) f.path: f}[wasmName]!.bytes, bare);
    });
  });
}
