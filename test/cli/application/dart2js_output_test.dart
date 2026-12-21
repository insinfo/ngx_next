// The output of dart2js in the application output, and the Debug IDs (port of
// angular-cli/packages/angular/build/src/utils/debug-id_spec.ts).
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/application/dart2js_output.dart';
import 'package:ngx_next/src/cli/serve/web_compiler.dart' show PackageConfig;
import 'package:ngx_next/src/compiler/styles/style_resources.dart' show assetHash;
import 'package:ngx_next/src/third_party/path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('debug-id', () {
    final uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
    const id = '11111111-2222-5333-9444-555555555555';

    test('generateDebugId produces the UUIDv5 of the CLI', () {
      // sha1(namespace || name) with the version and variant bits, as Node computes it.
      expect(generateDebugId(utf8.encode('hello')), 'f579750c-e5ed-5228-b5c6-40e3ac9bdbe7');
      expect(generateDebugId(const []), '1dbf2424-98aa-5333-bd59-28d4021b7b29');
      expect(generateDebugId(utf8.encode('one')), matches(uuid));
      expect(generateDebugId(utf8.encode('one')), isNot(generateDebugId(utf8.encode('two'))));
    });

    test('injectDebugIdIntoJs', () {
      expect(injectDebugIdIntoJs('console.log(1);\n//# sourceMappingURL=foo.js.map\n', id),
          'console.log(1);\n//# debugId=$id\n//# sourceMappingURL=foo.js.map\n');
      expect(injectDebugIdIntoJs('console.log(1);\n', id), 'console.log(1);\n//# debugId=$id\n');
      expect(injectDebugIdIntoJs('console.log(1);', id), 'console.log(1);\n//# debugId=$id\n');
      final replaced = injectDebugIdIntoJs(
          'console.log(1);\n//# debugId=00000000-0000-5000-8000-000000000000\n//# sourceMappingURL=foo.js.map\n', id);
      expect(replaced, 'console.log(1);\n//# debugId=$id\n//# sourceMappingURL=foo.js.map\n');
      expect(injectDebugIdIntoJs(replaced, id), replaced);
      expect(
          injectDebugIdIntoJs(
              'const t = `\n//# debugId=00000000-0000-5000-8000-000000000000\n`;\n//# sourceMappingURL=foo.js.map\n', id),
          'const t = `\n//# debugId=00000000-0000-5000-8000-000000000000\n`;\n//# debugId=$id\n//# sourceMappingURL=foo.js.map\n');
    });

    test('injectDebugIdIntoSourceMap', () {
      final added = jsonDecode(injectDebugIdIntoSourceMap('{"version":3,"sources":["a.ts"],"mappings":""}', id)) as Map;
      expect(added['debugId'], id);
      expect(added['version'], 3);
      expect((jsonDecode(injectDebugIdIntoSourceMap('{"version":3,"debugId":"old","mappings":""}', id)) as Map)['debugId'],
          id);
      const same = '{\n  "version": 3,\n  "debugId": "$id",\n  "mappings": ""\n}';
      expect(injectDebugIdIntoSourceMap(same, id), same);
      expect(injectDebugIdIntoSourceMap('{\n\t"version": 3,\n\t"mappings": ""\n}', id),
          '{\n\t"version": 3,\n\t"mappings": "",\n\t"debugId": "$id"\n}');
      expect(injectDebugIdIntoSourceMap('{ this is not json', id), '{ this is not json');
    });
  });

  group('finalizeDart2JsOutput', () {
    late Directory temp;
    late String compiled;
    late String root;
    late PackageConfig packages;

    void write(String name, String text) => File(p.join(compiled, name)).writeAsStringSync(text);

    setUp(() {
      temp = Directory.systemTemp.createTempSync('ngx_dart2js_output');
      root = p.join(temp.path, 'app');
      compiled = p.join(root, '.dart_tool', 'ngx', 'application', 'dart2js');
      Directory(compiled).createSync(recursive: true);
      Directory(p.join(root, 'web')).createSync(recursive: true);
      File(p.join(root, 'web', 'main.dart')).writeAsStringSync('void main() {}\n');
      Directory(p.join(temp.path, 'dep', 'lib')).createSync(recursive: true);
      File(p.join(temp.path, 'dep', 'lib', 'dep.dart')).writeAsStringSync('// dep\n');
      File(p.join(root, '.dart_tool', 'package_config.json')).writeAsStringSync(jsonEncode({
        'configVersion': 2,
        'packages': [
          {'name': 'app', 'rootUri': '../', 'packageUri': 'lib/'},
          {'name': 'dep', 'rootUri': Directory(p.join(temp.path, 'dep')).uri.toString(), 'packageUri': 'lib/'},
        ],
      }));
      packages = PackageConfig.load(File(p.join(root, '.dart_tool', 'package_config.json')));
      write('main.js', 
          'init({deferredPartUris:["main.js_1.part.js","main.js_2.part.js"],deferredPartHashes:["a","b"]});\n'
          '//# sourceMappingURL=main.js.map\n');
      write('main.js_1.part.js', 'part1();\n//# sourceMappingURL=main.js_1.part.js.map\n');
      write('main.js_2.part.js', 'part2();\n//# sourceMappingURL=main.js_2.part.js.map\n');
      String map(String file) => jsonEncode({
            'version': 3,
            'file': file,
            'sourceRoot': '',
            'sources': [
              '../../../../web/main.dart',
              File(p.join(temp.path, 'dep', 'lib', 'dep.dart')).uri.toString(),
              'org-dartlang-sdk:///lib/core/core.dart',
            ],
            'names': [],
            'mappings': 'AAAA',
          });
      write('main.js.map', map('main.js'));
      write('main.js_1.part.js.map', map('main.js_1.part.js'));
      write('main.js_2.part.js.map', map('main.js_2.part.js'));
      write('main.js.deps',
          '${File(p.join(root, 'web', 'main.dart')).uri}\n${File(p.join(temp.path, 'dep', 'lib', 'dep.dart')).uri}\n');
    });

    tearDown(() => temp.deleteSync(recursive: true));

    Dart2JsBundle finalize({bool hash = true, bool sourceMap = true, bool hidden = false, bool contents = true}) =>
        finalizeDart2JsOutput(
            compiledDir: compiled,
            compiledName: 'main.js',
            name: 'main',
            hashBundles: hash,
            sourceMap: sourceMap,
            sourceMapHidden: hidden,
            sourcesContent: contents,
            root: root,
            sdkRoot: p.join(temp.path, 'sdk'),
            packages: packages);

    test('names the parts chunk-<hash>.js and the script main-<hash>.js', () {
      final bundle = finalize(sourceMap: false);
      final part1 = 'chunk-${assetHash(utf8.encode('part1();\n'))}.js';
      final part2 = 'chunk-${assetHash(utf8.encode('part2();\n'))}.js';
      expect(bundle.chunks, [part1, part2]);
      final main = 'init({deferredPartUris:["$part1","$part2"],deferredPartHashes:["a","b"]});\n';
      expect(bundle.main, 'main-${assetHash(utf8.encode(main))}.js');
      expect({for (final f in bundle.files) f.path: f.text}, {bundle.main: main, part1: 'part1();\n', part2: 'part2();\n'});
      expect(bundle.inputs, [p.join(root, 'web', 'main.dart'), p.join(temp.path, 'dep', 'lib', 'dep.dart')]);
    });

    test('without outputHashing, main.js (chunks keep their hash, as in the CLI)', () {
      final bundle = finalize(hash: false, sourceMap: false);
      expect(bundle.main, 'main.js');
      expect(bundle.chunks.every((c) => RegExp(r'^chunk-[A-Z2-7]{8}\.js$').hasMatch(c)), isTrue);
    });

    test('publishable maps: names, contents, ignore list, debug ids', () {
      final bundle = finalize();
      final files = {for (final f in bundle.files) f.path: f.text};
      final js = files[bundle.main]!;
      final map = jsonDecode(files['${bundle.main}.map']!) as Map<String, Object?>;
      expect(map['file'], bundle.main);
      expect(map['sources'], ['web/main.dart', 'packages/dep/dep.dart', 'org-dartlang-sdk:///lib/core/core.dart']);
      expect(map['sourcesContent'], ['void main() {}\n', '// dep\n', null]);
      // dep is not developed with the application (absolute rootUri, no pubCache): not local.
      expect(map['x_google_ignoreList'], [1, 2]);
      final id = map['debugId'] as String;
      expect(js, endsWith('\n//# debugId=$id\n//# sourceMappingURL=${bundle.main}.map\n'));
      // The hash does not depend on the comments.
      expect(bundle.main, finalize(sourceMap: false).main);
    });

    test('hidden maps have no comment; sourcesContent false drops the contents', () {
      final bundle = finalize(hidden: true, contents: false);
      final files = {for (final f in bundle.files) f.path: f.text};
      expect(files[bundle.main], isNot(contains('sourceMappingURL')));
      expect(files[bundle.main], contains('//# debugId='));
      expect((jsonDecode(files['${bundle.main}.map']!) as Map).containsKey('sourcesContent'), isFalse);
    });

    test('the unminified script (-O0, -O1)', () {
      write('main.js', 
          'init({\n  deferredPartUris: ["main.js_1.part.js", "main.js_2.part.js"],\n});\n//# sourceMappingURL=main.js.map\n');
      final bundle = finalize(sourceMap: false);
      final main = {for (final f in bundle.files) f.path: f.text}[bundle.main]!;
      expect(main, 'init({\n  deferredPartUris: ["${bundle.chunks[0]}", "${bundle.chunks[1]}"],\n});\n');
    });

    test('fails when the script does not list a part dart2js wrote', () {
      write('main.js', 'init({});\n');
      expect(() => finalize(), throwsStateError);
    });
  });
}
