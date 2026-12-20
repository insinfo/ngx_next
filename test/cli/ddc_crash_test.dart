// `ngx serve`'s DDC compiler when frontend_server crashes, with a fake
// frontend_server (fake_frontend_server.dart) run by a fake Dart SDK whose
// `dartaotruntime` is a shell script.
@TestOn('mac-os || linux')
@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/serve/ddc_compiler.dart';
import 'package:ngx_next/src/cli/serve/frontend_server.dart';
import 'package:ngx_next/src/cli/serve/web_compiler.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late String root;
  late String outDir;
  late DartSdk sdk;

  setUp(() {
    tmp = Directory(Directory.systemTemp.createTempSync('ngx_ddc_crash').resolveSymbolicLinksSync());
    root = '${tmp.path}/app';
    outDir = '$root/.dart_tool/ngx/serve';
    Directory('$root/web').createSync(recursive: true);
    Directory('$root/lib').createSync(recursive: true);
    Directory(outDir).createSync(recursive: true);
    File('$root/web/main.dart').writeAsStringSync('void main() {}\n');
    File('$root/.dart_tool/package_config.json').writeAsStringSync(jsonEncode({'configVersion': 2, 'packages': []}));
    // The fake SDK: `dartaotruntime <snapshot> args...` runs the fake server.
    final sdkDir = '${tmp.path}/sdk';
    Directory('$sdkDir/lib/_internal').createSync(recursive: true);
    Directory('$sdkDir/bin/snapshots').createSync(recursive: true);
    File('$sdkDir/version').writeAsStringSync('fake');
    final fake = File('test/cli/fake_frontend_server.dart').absolute.path;
    File('$sdkDir/bin/dartaotruntime')
      ..writeAsStringSync('#!/bin/sh\nshift\nexec "${Platform.resolvedExecutable}" "$fake" "\$@"\n');
    Process.runSync('chmod', ['+x', '$sdkDir/bin/dartaotruntime']);
    sdk = DartSdk(sdkDir);
    // The DDC SDK module, already "compiled".
    final cache = Directory('$outDir/ddc_sdk/${DdcSdkCache(sdk, '$outDir/ddc_sdk').key}')..createSync(recursive: true);
    File('${cache.path}/dart_sdk.js').writeAsStringSync('// sdk');
    File('${cache.path}/dart_sdk.js.map').writeAsStringSync('{}');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void mode(String m, {String? code, String? location}) {
    File('$outDir/fake_mode').writeAsStringSync(m);
    if (code != null) File('$outDir/code').writeAsStringSync(code);
    if (location != null) File('$outDir/location').writeAsStringSync(location);
  }

  List<String> log() => File('$outDir/fake_log').readAsLinesSync();

  test('the SDK module is shared by the projects of the user', () {
    final shared = sharedSdkCacheDir(environment: {'NGX_CACHE_DIR': '${tmp.path}/cache'});
    expect(shared, '${tmp.path}/cache/ddc_sdk');
    expect(Directory(shared!).listSync(), isEmpty);
    // Each project keeps its own when the directory cannot be written.
    File('${tmp.path}/file').writeAsStringSync('');
    expect(sharedSdkCacheDir(environment: {'NGX_CACHE_DIR': '${tmp.path}/file'}), isNull);
    expect(sharedSdkCacheDir(environment: {}), isNull);
  });

  DdcCompiler compiler() {
    final c = DdcCompiler(
      root: root,
      entry: '$root/web/main.dart',
      webDir: '$root/web',
      outDir: outDir,
      sdk: sdk,
      packagesFile: '$root/.dart_tool/package_config.json',
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<String?> served(DdcCompiler c) async {
    final a = await c.asset('/__ngx/ddc/web/main.dart.lib.js');
    return a == null ? null : utf8.decode(a.bytes!);
  }

  test('the client answers a crash with the output so far and the stderr', () async {
    mode('crash', location: 'lib/a.ngx.dart:3:7');
    final fs = await FrontendServerClient.start(
      aotRuntime: sdk.aotRuntime,
      snapshot: sdk.snapshot('frontend_server_aot.dart.snapshot'),
      args: ['--output-dill=$outDir/ddc/app.dill'],
      workingDirectory: root,
    );
    final r = await fs.compile('org-dartlang-app:///web/main.dart');
    expect(r.crashed, isTrue);
    expect(r.exited, isTrue);
    expect(r.exitCode, 255);
    expect(r.output, contains('lib/a.ngx.dart:3:7: Error: Too many positional arguments'));
    expect(r.stderr, contains('Unsupported invalid type'));
    expect(fs.hasExited, isTrue);
    // Later requests do not hang (nor throw).
    final again = await fs.recompile('org-dartlang-app:///web/main.dart', ['file:///x.dart']);
    expect(again.exited, isTrue);
    await fs.accept();
    await fs.reject();
    await fs.quit();
  });

  test('a crash is a build error; the last good build is served; the next change restarts', () async {
    final c = compiler();
    mode('ok', code: 'good 1');
    expect((await c.start()).success, isTrue);
    expect(await served(c), 'good 1');

    mode('crash', location: 'lib/a.ngx.dart:3:7');
    final crashed = await c.recompile({'$root/lib/a.ngx.dart'});
    expect(crashed.success, isFalse);
    expect(crashed.diagnostics.map((d) => d.location), ['lib/a.ngx.dart:3:7', 'lib/a.dart']);
    expect(crashed.diagnostics.first.message, 'Too many positional arguments: 0 allowed, but 1 found.');
    final crash = crashed.diagnostics.last;
    expect(crash.isError, isTrue);
    expect(
        crash.message,
        startsWith('The DDC compiler (frontend_server) crashed (exit code 255) while compiling the code generated '
            'from the templates of lib/a.dart (lib/a.ngx.dart): Unsupported operation: Unsupported invalid type'));
    expect(crash.context, contains('ProgramCompiler._typeCompilationError'));
    expect(await served(c), 'good 1');

    // The next change compiles from scratch with a new compiler.
    mode('ok', code: 'good 2');
    final fixed = await c.recompile({'$root/lib/a.ngx.dart'});
    expect(fixed.success, isTrue, reason: '${fixed.diagnostics}');
    expect(await served(c), 'good 2');
    expect(log().where((l) => l == 'compile'), hasLength(2));
  });

  test('errors after a restart keep the last good build until a build succeeds', () async {
    final c = compiler();
    mode('ok', code: 'good 1');
    await c.start();
    mode('crash');
    expect((await c.recompile({'$root/lib/a.dart'})).success, isFalse);

    // Restarted: the compile from scratch has errors. Served: the good build.
    mode('error', location: 'lib/a.dart:2:3');
    final failed = await c.recompile({'$root/lib/a.dart'});
    expect(failed.success, isFalse);
    expect(failed.diagnostics.single.location, 'lib/a.dart:2:3');
    expect(await served(c), 'good 1');

    // Still from scratch (the compiler with errors was discarded).
    mode('ok', code: 'good 2');
    expect((await c.recompile({'$root/lib/a.dart'})).success, isTrue);
    expect(await served(c), 'good 2');
    // compile, accept, recompile (crash); compile (errors), quit; compile.
    expect(log().take(6), ['compile', 'accept', 'recompile', 'compile', 'quit', 'compile']);
  });

  test('without a good build, errors of the initial compile are accepted', () async {
    final c = compiler();
    mode('error');
    expect((await c.start()).success, isFalse);
    mode('ok', code: 'good');
    final r = await c.recompile({'$root/lib/a.dart'});
    expect(r.success, isTrue);
    expect(log(), contains('recompile'));
  });
}
