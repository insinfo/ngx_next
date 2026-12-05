import 'dart:io';

import 'package:ngx_next/src/cli/serve/client_script.dart';
import 'package:ngx_next/src/cli/serve/dev_server.dart';
import 'package:ngx_next/src/cli/serve/ssr_process.dart';
import 'package:ngx_next/src/cli/serve/web_compiler.dart';
import 'package:test/test.dart';

import 'serve_test_utils.dart';

/// A dependency-free SSR server: reports its pid and the request.
///
/// The pid is the program's own. It equals [SsrProcess.pid] only where the
/// executable runs the program in-process: on Windows `dart file.dart`
/// starts the VM as a separate process, so tests compare the reported pids
/// with each other, not with [SsrProcess.pid].
const String serverSource = r'''
import 'dart:io';

Future<void> main() async {
  final server = await HttpServer.bind(Platform.environment['HOST']!, int.parse(Platform.environment['PORT']!));
  await for (final r in server) {
    if (r.method == 'POST') {
      final body = await r.fold<List<int>>([], (a, b) => a..addAll(b));
      r.response.headers.contentType = ContentType.text;
      r.response.write('posted ${body.length} bytes');
    } else {
      r.response.headers.contentType = ContentType.html;
      r.response.write('<!DOCTYPE html><html><head><title>ssr</title></head>'
          '<body>pid=$pid path=${r.uri.path} query=${r.uri.query} dev=${Platform.environment['NGX_DEV']}</body></html>');
    }
    await r.response.close();
  }
}
''';

void main() {
  late Directory dir;
  late String root;

  setUp(() {
    dir = createTempProject();
    root = dir.path;
    File('$root/bin/server.dart')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(serverSource);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  SsrProcess newSsr({String entry = 'bin/server.dart', String? dart}) => SsrProcess(
        entry: '$root/$entry',
        root: root,
        dartExecutable: dart ?? Platform.resolvedExecutable,
        onOutput: (line, {required isError}) {},
      );

  /// The pid the SSR program reports in [body].
  int reportedPid(String body) => int.parse(RegExp(r'pid=(\d+) ').firstMatch(body)![1]!);

  /// Completes when nothing listens on [url] any more.
  Future<void> expectClosed(Uri url) async {
    final end = DateTime.now().add(const Duration(seconds: 10));
    while (true) {
      try {
        final s = await Socket.connect(url.host, url.port, timeout: const Duration(seconds: 1));
        s.destroy();
      } on SocketException {
        return;
      }
      if (DateTime.now().isAfter(end)) fail('$url still accepts connections: the old SSR program is alive');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  final executables = {
    'dart': Platform.resolvedExecutable,
    // `dartvm` on newer SDKs (what `ngx serve` uses), else `dart` again.
    'DartSdk.vm': DartSdk.detect().vm,
  };
  for (final e in executables.entries) {
    test('starts the child, restarts it with a new process, and stops it (${e.key})', () async {
      final ssr = newSsr(dart: e.value);
      addTearDown(ssr.stop);
      final url = await ssr.start();
      final exit1 = ssr.exitCode!;
      final r1 = await httpGet(url.replace(path: '/x'));
      expect(r1.body, contains('path=/x'));
      expect(r1.body, contains('dev=true'));
      final program1 = reportedPid(r1.body);
      if (!Platform.isWindows || e.value != Platform.resolvedExecutable) {
        // Only Windows' `dart` launcher runs the program in another process.
        expect(program1, ssr.pid);
      }

      final pid1 = ssr.pid!;
      final url2 = await ssr.restart();
      expect(ssr.pid, isNot(pid1));
      await exit1.timeout(const Duration(seconds: 5)); // The old process is gone...
      // ... and so is the program it ran (on Windows, a child VM process).
      if (url2.port != url.port) await expectClosed(url);
      final r2 = await httpGet(url2.replace(path: '/'));
      expect(reportedPid(r2.body), isNot(program1));

      final exit2 = ssr.exitCode!;
      await ssr.stop();
      await exit2.timeout(const Duration(seconds: 5));
      expect(ssr.isRunning, isFalse);
      await expectClosed(url2);
    });
  }

  test('a server that fails to compile reports file:line', () async {
    File('$root/bin/broken.dart').writeAsStringSync('void main() {\n  int x = ;\n}\n');
    final ssr = newSsr(entry: 'bin/broken.dart');
    addTearDown(ssr.stop);
    final error = await ssr.start().then<SsrStartException?>((_) => null, onError: (Object e) => e as SsrStartException);
    expect(error, isNotNull);
    final d = error!.diagnostics.firstWhere((d) => d.isError);
    expect(d.file, endsWith('bin/broken.dart'));
    expect(d.line, 2);
  });

  group('DevServer with SSR', () {
    late FakeBuildStep build;
    late SsrProcess ssr;
    late DevServer server;
    late Uri url;

    setUp(() async {
      build = FakeBuildStep();
      ssr = newSsr();
      server = DevServer(
        config: ServeConfig(root: root, webDir: '$root/web', entry: '$root/web/main.dart', host: '127.0.0.1', port: 0),
        buildStep: build,
        compiler: FakeCompiler(),
        ssr: ssr,
        logger: const ServeLogger(quiet: true),
        watch: false,
      );
      url = await server.start();
    });
    tearDown(() => server.close());

    test('proxies page requests and injects the dev client', () async {
      final r = await httpGet(url.replace(path: '/products/7', query: 'q=1'), headers: htmlAccept);
      expect(r.status, 200);
      expect(r.body, contains('path=/products/7 query=q=1'));
      expect(r.body, contains('$devClientPath?b='));
      final root = await httpGet(url, headers: htmlAccept);
      expect(root.body, contains('path=/ '), reason: '/ is rendered by the server, not web/index.html');
    });

    test('assets are still served from web/, other methods are proxied', () async {
      expect((await httpGet(url.replace(path: '/styles.css'))).body, 'body { color: red; }\n');
      expect((await httpGet(url.replace(path: '/main.dart.js'))).body, contains('generation'));
      final client = HttpClient();
      addTearDown(client.close);
      final req = await client.postUrl(url.replace(path: '/api/save'));
      req.write('hello');
      final res = await req.close();
      expect(await res.transform(const SystemEncoding().decoder).join(), 'posted 5 bytes');
    });

    test('restarts the SSR child after a successful rebuild', () async {
      await ssr.ready;
      final pid1 = ssr.pid!;
      final exit1 = ssr.exitCode!;
      final program1 = reportedPid((await httpGet(url.replace(path: '/before'), headers: htmlAccept)).body);
      await server.onChanges({'$root/lib/a.dart'});
      await exit1.timeout(const Duration(seconds: 5));
      await eventually(() => ssr.pid != null && ssr.pid != pid1);
      final r = await httpGet(url.replace(path: '/after'), headers: htmlAccept);
      expect(r.body, contains('path=/after'));
      expect(reportedPid(r.body), isNot(program1));
    });

    test('falls back to the client-rendered shell with an error when SSR is down', () async {
      File('$root/bin/server.dart').writeAsStringSync('void main() {\n  syntax error here\n}\n');
      await server.onChanges({'$root/bin/server.dart'});
      await expectLater(ssr.ready, throwsA(isA<SsrStartException>()));
      final r = await httpGet(url.replace(path: '/route'), headers: htmlAccept);
      expect(r.status, 200);
      expect(r.body, contains('<app-root></app-root>'));
      await eventually(() => server.diagnostics.any((d) => d.source == 'ssr' && d.isError));
      expect(server.diagnostics.firstWhere((d) => d.source == 'ssr').location, contains('bin/server.dart:2'));

      // Fixing the server restarts it and clears the error.
      File('$root/bin/server.dart').writeAsStringSync(serverSource);
      await server.onChanges({'$root/bin/server.dart'});
      await ssr.ready;
      await eventually(() => server.diagnostics.isEmpty);
      expect((await httpGet(url.replace(path: '/ok'), headers: htmlAccept)).body, contains('path=/ok'));
    });
  });
}
