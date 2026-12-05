import 'dart:io';

import 'package:ngx_next/src/cli/serve/client_script.dart';
import 'package:ngx_next/src/cli/serve/dev_server.dart';
import 'package:ngx_next/src/cli/serve/ssr_process.dart';
import 'package:test/test.dart';

import 'serve_test_utils.dart';

/// A dependency-free SSR server: reports its pid and the request.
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

  SsrProcess newSsr({String entry = 'bin/server.dart'}) => SsrProcess(
        entry: '$root/$entry',
        root: root,
        dartExecutable: Platform.resolvedExecutable,
        onOutput: (line, {required isError}) {},
      );

  test('starts the child, restarts it with a new process, and stops it', () async {
    final ssr = newSsr();
    addTearDown(ssr.stop);
    final url = await ssr.start();
    final pid1 = ssr.pid!;
    final exit1 = ssr.exitCode!;
    final r1 = await httpGet(url.replace(path: '/x'));
    expect(r1.body, contains('pid=$pid1 path=/x'));
    expect(r1.body, contains('dev=true'));

    final url2 = await ssr.restart();
    final pid2 = ssr.pid!;
    expect(pid2, isNot(pid1));
    await exit1.timeout(const Duration(seconds: 5)); // The old process is gone.
    expect((await httpGet(url2.replace(path: '/'))).body, contains('pid=$pid2'));

    final exit2 = ssr.exitCode!;
    await ssr.stop();
    await exit2.timeout(const Duration(seconds: 5));
    expect(ssr.isRunning, isFalse);
  });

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
      expect(r.body, contains('pid=${ssr.pid} path=/products/7 query=q=1'));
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
      await server.onChanges({'$root/lib/a.dart'});
      await exit1.timeout(const Duration(seconds: 5));
      await eventually(() => ssr.pid != null && ssr.pid != pid1);
      final r = await httpGet(url.replace(path: '/after'), headers: htmlAccept);
      expect(r.body, contains('pid=${ssr.pid} path=/after'));
      expect(ssr.pid, isNot(pid1));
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
