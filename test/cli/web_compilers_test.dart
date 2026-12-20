// Integration tests of the real web compilers on a tiny app (they drive the
// Dart SDK running the tests). The DDC SDK module is cached in
// .dart_tool/ngx/test_ddc_sdk so only the first run pays for it.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/serve/dart2js_compiler.dart';
import 'package:ngx_next/src/cli/serve/ddc_compiler.dart';
import 'package:ngx_next/src/cli/serve/web_compiler.dart';
import 'package:test/test.dart';

/// A package `app` with web/main.dart -> lib/greet.dart, resolving
/// package:web from this package's package config.
Directory createApp() {
  final dir = Directory(Directory.systemTemp.createTempSync('ngx_compile_test').resolveSymbolicLinksSync());
  final ownConfig = File('.dart_tool/package_config.json').absolute;
  final json = jsonDecode(ownConfig.readAsStringSync()) as Map<String, Object?>;
  final web = Map<String, Object?>.of(
      (json['packages'] as List).cast<Map<String, Object?>>().firstWhere((p) => p['name'] == 'web'));
  web['rootUri'] = ownConfig.uri.resolve(web['rootUri'] as String).toString();
  void write(String path, String content) {
    File('${dir.path}/$path')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(content);
  }

  write('.dart_tool/package_config.json', jsonEncode({
    'configVersion': 2,
    'packages': [
      web,
      {'name': 'app', 'rootUri': '../', 'packageUri': 'lib/', 'languageVersion': '3.6'},
    ],
  }));
  write('pubspec.yaml', "name: app\nenvironment:\n  sdk: '>=3.6.2 <4.0.0'\n");
  write('web/main.dart', '''
import 'package:web/web.dart' as web;
import 'package:app/greet.dart';

void main() {
  web.document.body!.append(web.HTMLDivElement()..text = greet('dev'));
}
''');
  write('lib/greet.dart', "String greet(String n) => 'Hello, \$n!';\n");
  return dir;
}

Future<String> text(CompiledAsset? a) async {
  expect(a, isNotNull);
  return a!.bytes != null ? utf8.decode(a.bytes!) : a.file!.readAsString();
}

/// The sources of the source map [asset] and their text.
Future<Map<String, String?>> sources(CompiledAsset? asset) async {
  final map = jsonDecode(await text(asset)) as Map<String, Object?>;
  return Map.fromIterables((map['sources']! as List).cast(), (map['sourcesContent']! as List).cast());
}

void main() {
  final sdk = DartSdk.detect();
  late Directory dir;
  late String root;
  setUp(() {
    dir = createApp();
    root = dir.path;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  void edit(String rel, String content) => File('$root/$rel').writeAsStringSync(content);

  test('ddc: resident frontend_server, per-library modules, incremental recompiles', () async {
    final c = DdcCompiler(
      root: root,
      entry: '$root/web/main.dart',
      webDir: '$root/web',
      outDir: '$root/.dart_tool/ngx/serve',
      sdk: sdk,
      packagesFile: '$root/.dart_tool/package_config.json',
      sdkCacheDir: File('.dart_tool/ngx/test_ddc_sdk').absolute.path,
    );
    addTearDown(c.dispose);
    final start = await c.start();
    expect(start.success, isTrue, reason: '${start.diagnostics}');
    expect(c.moduleCount, greaterThan(50));
    expect(c.entryUrlPath, '/main.dart.js');
    final boot = await text(await c.asset('/main.dart.js'));
    expect(boot, contains('"web/main.dart"'));
    expect(boot, contains('getModuleLibraries'));
    expect(await c.asset('/__ngx/ddc/require.js'), isNotNull);
    expect((await c.asset('/__ngx/ddc/dart_sdk.js'))!.file!.lengthSync(), greaterThan(1000000));
    expect(await c.asset('/__ngx/ddc/stack_trace_mapper.js'), isNotNull);
    final sdkMap = jsonDecode(await text(await c.asset('/__ngx/ddc/dart_sdk.js.map'))) as Map<String, Object?>;
    final sdkSource = (sdkMap['sources'] as List).cast<String>().firstWhere((s) => s.endsWith('/lib/core/errors.dart'));
    expect(sdkSource, '/__ngx/ddc/dart-sdk/lib/core/errors.dart');
    expect(await text(await c.asset(sdkSource)), contains('class StateError'));
    expect(await c.asset('/__ngx/ddc/dart-sdk/../../x.dart'), isNull);
    expect(await text(await c.asset('/__ngx/ddc/web/main.dart.js')), contains('define('));
    expect(await text(await c.asset('/__ngx/ddc/packages/app/greet.dart.lib.js')), contains('Hello, '));
    expect(await text(await c.asset('/__ngx/ddc/packages/app/greet.dart.lib.js.map')), contains('"sources"'));
    expect(await text(await c.asset('/__ngx/ddc/packages/app/greet.dart')), contains('String greet'));
    expect(await c.asset('/__ngx/ddc/packages/app/../../../etc/passwd.dart'), isNull);
    final etag1 = (await c.asset('/__ngx/ddc/packages/app/greet.dart.js'))!.etag;

    edit('lib/greet.dart', "String greet(String n) => 'Hi, \$n!';\n");
    final r1 = await c.recompile({'$root/lib/greet.dart'});
    expect(r1.success, isTrue);
    expect(r1.detail, matches(RegExp(r'^[1-3] modules? recompiled$')));
    final greet = await c.asset('/__ngx/ddc/packages/app/greet.dart.js');
    expect(await text(greet), contains('Hi, '));
    expect(greet!.etag, isNot(etag1));

    edit('lib/greet.dart', "String greet(String n) => 'x' + ;\n");
    final r2 = await c.recompile({'$root/lib/greet.dart'});
    expect(r2.success, isFalse);
    final d = r2.diagnostics.firstWhere((d) => d.isError);
    expect(d.location, 'lib/greet.dart:1:33');
    expect(await text(await c.asset('/__ngx/ddc/packages/app/greet.dart.js')), contains('Hi, '),
        reason: 'the last good modules stay served');

    // The fix also needs a file that does not exist yet.
    edit('lib/greet.dart', "import 'extra.dart';\nString greet(String n) => '\${extra()} \$n!';\n");
    final r3 = await c.recompile({'$root/lib/greet.dart'});
    expect(r3.success, isFalse);
    edit('lib/extra.dart', "String extra() => 'Extra';\n");
    final r4 = await c.recompile({'$root/lib/extra.dart'});
    expect(r4.success, isTrue, reason: '${r4.diagnostics}');
    expect(await text(await c.asset('/__ngx/ddc/packages/app/extra.dart.js')), contains('Extra'));

    final times = [start, r1, r2, r3, r4].map((r) => '${r.elapsed.inMilliseconds} ms').join(', ');
    printOnFailure('ddc timings: $times');
    print('ddc: initial ${start.elapsed.inMilliseconds} ms; recompiles $times');
  });

  test('ddc: which modules changed, and those of the libraries ngx generates', () async {
    const views = "import 'greet.dart';\nString view() => greet('view');\n";
    edit('web/main.dart', "import 'package:app/greet.ngx.dart';\nvoid main() => print(view());\n");
    edit('lib/greet.ngx.dart', views);
    final c = DdcCompiler(
      root: root,
      entry: '$root/web/main.dart',
      webDir: '$root/web',
      outDir: '$root/.dart_tool/ngx/serve',
      sdk: sdk,
      packagesFile: '$root/.dart_tool/package_config.json',
      sdkCacheDir: File('.dart_tool/ngx/test_ddc_sdk').absolute.path,
    );
    addTearDown(c.dispose);
    final start = await c.start();
    expect(start.success, isTrue, reason: '${start.diagnostics}');
    expect(start.changedModules, isNull);

    edit('lib/greet.ngx.dart', views.replaceFirst("'view'", "'other'"));
    final generated = await c.recompile({'$root/lib/greet.ngx.dart'});
    expect(generated.changedModules, ['/__ngx/ddc/packages/app/greet.ngx.dart.lib.js']);
    expect(generated.changedViews, generated.changedModules);

    // The module that imports it is compiled too, to the same code.
    edit('lib/greet.dart', "String greet(String n) => 'Bye, \$n!';\n");
    final other = await c.recompile({'$root/lib/greet.dart'});
    expect(other.changedModules, ['/__ngx/ddc/packages/app/greet.dart.lib.js']);
    expect(other.changedViews, isEmpty);

    // Both libraries in one module: the views cannot be replaced alone.
    edit('lib/greet.dart', "import 'greet.ngx.dart' as g;\nString greet(String n) => n == '' ? g.view() : n;\n");
    final cycle = await c.recompile({'$root/lib/greet.dart'});
    expect(cycle.success, isTrue, reason: '${cycle.diagnostics}');
    edit('lib/greet.ngx.dart', views);
    final inCycle = await c.recompile({'$root/lib/greet.ngx.dart'});
    expect(inCycle.success, isTrue, reason: '${inCycle.diagnostics}');
    expect(inCycle.changedViews, isNull);
  });

  test('ddc: errors in the initial compile are recoverable', () async {
    edit('lib/greet.dart', "String greet(String n) => 'x' + ;\n");
    final c = DdcCompiler(
      root: root,
      entry: '$root/web/main.dart',
      webDir: '$root/web',
      outDir: '$root/.dart_tool/ngx/serve',
      sdk: sdk,
      packagesFile: '$root/.dart_tool/package_config.json',
      sdkCacheDir: File('.dart_tool/ngx/test_ddc_sdk').absolute.path,
    );
    addTearDown(c.dispose);
    final start = await c.start();
    expect(start.success, isFalse);
    expect(start.diagnostics.first.location, 'lib/greet.dart:1:33');
    edit('lib/greet.dart', "String greet(String n) => 'Fixed \$n';\n");
    final r = await c.recompile({'$root/lib/greet.dart'});
    expect(r.success, isTrue, reason: '${r.diagnostics}');
    expect(c.moduleCount, greaterThan(50));
    expect(await text(await c.asset('/__ngx/ddc/packages/app/greet.dart.js')), contains('Fixed '));
  });

  // `@defer` code splitting: the generated libraries import the libraries
  // the blocks load `deferred as`.
  group('deferred imports', () {
    const deferredMain = '''
import 'package:web/web.dart' as web;
import 'package:app/greet.dart' deferred as g;

Future<void> main() async {
  await g.loadLibrary();
  web.document.body!.append(web.HTMLDivElement()..text = g.greet('dev'));
}
''';

    test('ddc: the deferred library compiles to its own module', () async {
      edit('web/main.dart', deferredMain);
      final c = DdcCompiler(
        root: root,
        entry: '$root/web/main.dart',
        webDir: '$root/web',
        outDir: '$root/.dart_tool/ngx/serve',
        sdk: sdk,
        packagesFile: '$root/.dart_tool/package_config.json',
        sdkCacheDir: File('.dart_tool/ngx/test_ddc_sdk').absolute.path,
      );
      addTearDown(c.dispose);
      final start = await c.start();
      expect(start.success, isTrue, reason: '${start.diagnostics}');
      expect(await text(await c.asset('/__ngx/ddc/web/main.dart.js')), contains('loadLibrary'));
      expect(await text(await c.asset('/__ngx/ddc/packages/app/greet.dart.lib.js')), contains('Hello, '));
    });

    test('dart2js: the part file is served next to the entry', () async {
      edit('web/main.dart', deferredMain);
      final c = Dart2JsCompiler(
        root: root,
        entry: '$root/web/main.dart',
        webDir: '$root/web',
        outDir: '$root/.dart_tool/ngx/serve',
        sdk: sdk,
        packagesFile: '$root/.dart_tool/package_config.json',
      );
      addTearDown(c.dispose);
      final start = await c.start();
      expect(start.success, isTrue, reason: '${start.diagnostics}');
      expect(await text(await c.asset('/main.dart.js')), isNot(contains('Hello, ')));
      expect(await text(await c.asset('/main.dart.js_1.part.js')), contains('Hello, '));
    });
  });

  test('dart2js: persistent --batch process', () async {
    final c = Dart2JsCompiler(
      root: root,
      entry: '$root/web/main.dart',
      webDir: '$root/web',
      outDir: '$root/.dart_tool/ngx/serve',
      sdk: sdk,
      packagesFile: '$root/.dart_tool/package_config.json',
    );
    addTearDown(c.dispose);
    final start = await c.start();
    expect(start.success, isTrue, reason: '${start.diagnostics}');
    expect(await text(await c.asset('/main.dart.js')), contains('Hello, '));
    // The map holds the sources, which the browser cannot read.
    final js = await sources(await c.asset('/main.dart.js.map'));
    expect(js['org-dartlang-app:///web/main.dart'], contains('void main()'));
    expect(js['org-dartlang-sdk:///lib/_internal/js_runtime/lib/js_helper.dart'], contains('library'));
    expect(js.keys.where((name) => !name.contains(':')), isEmpty);

    edit('lib/greet.dart', "String greet(String n) => 'x' + ;\n");
    final bad = await c.recompile({'$root/lib/greet.dart'});
    expect(bad.success, isFalse);
    expect(bad.diagnostics.firstWhere((d) => d.isError).location, 'lib/greet.dart:1:33');

    edit('lib/greet.dart', "String greet(String n) => 'Batch \$n';\n");
    final good = await c.recompile({'$root/lib/greet.dart'});
    expect(good.success, isTrue);
    expect(await text(await c.asset('/main.dart.js')), contains('Batch '));
    print('dart2js -O1 batch: initial ${start.elapsed.inMilliseconds} ms; '
        'recompiles ${bad.elapsed.inMilliseconds} ms (error), ${good.elapsed.inMilliseconds} ms');
  });

  test('dart2wasm: dart compile wasm', () async {
    final c = Dart2WasmCompiler(
      root: root,
      entry: '$root/web/main.dart',
      webDir: '$root/web',
      outDir: '$root/.dart_tool/ngx/serve',
      sdk: sdk,
      packagesFile: '$root/.dart_tool/package_config.json',
    );
    final start = await c.start();
    expect(start.success, isTrue, reason: '${start.diagnostics}');
    // `dart compile wasm` writes a source map since Dart 3.6.
    final wasm = await sources(await c.asset('/__ngx/wasm/main.wasm.map'));
    expect(wasm['org-dartlang-app:///web/main.dart'], contains('void main()'));
    expect(wasm['package:app/greet.dart'], contains('Hello, '));
    expect((await c.asset('/__ngx/wasm/main.wasm'))!.contentType, 'application/wasm');
    expect(await text(await c.asset('/__ngx/wasm/main.mjs')), contains('compileStreaming'));
    expect(await text(await c.asset('/main.dart.js')), contains('invokeMain'));
    edit('lib/greet.dart', "String greet(String n) => 'x' + ;\n");
    final bad = await c.recompile({'$root/lib/greet.dart'});
    expect(bad.success, isFalse);
    expect(bad.diagnostics.firstWhere((d) => d.isError).location, 'lib/greet.dart:1:33');
    print('dart2wasm -O0: initial ${start.elapsed.inMilliseconds} ms');
  });
}
