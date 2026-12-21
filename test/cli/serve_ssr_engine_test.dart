// `ngx serve` with the server engine (as `ng serve` renders an application
// with a `server`): the `ssr.entry` of ngx.json runs with the manifests of
// the engine, or the engine alone serves the pages; the prerendered routes
// are rendered on request, and the pages get the client of the development
// server.
@TestOn('vm')
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/serve/processes.dart';
import 'package:test/test.dart';

import '../compiler/e2e/fixture_support.dart';
import 'serve_test_utils.dart';

const _app = '''
import 'package:ngx_next/router.dart';
import 'package:ngx_next/src/core/view/view.dart';

class Page {}

final class _PageView extends ComponentView<Page> {
  _PageView(super.ref);

  @override
  void createView() {
    renderer.appendChild(hostElement, renderer.createText('page'));
  }
}

const pageNgDef = ComponentDef<Page>(type: Page, selector: 'app-root', factory: Page.new, template: _PageView.new);

final routes = [
  Route(path: '', component: pageNgDef),
  Route(path: 'about', component: pageNgDef),
  Route(path: 'old', redirectTo: 'about'),
];
''';

const _server = '''
import 'package:ngx_next/router.dart';
import 'package:ngx_next/server.dart';

import 'app.dart';

final serverApplication = ServerApplication(pageNgDef, providers: [
  provideRouter(routes),
  provideServerRendering(features: [withRoutes(serverRoutes)]),
]);

final serverRoutes = [
  ServerRoute(path: 'about', renderMode: RenderMode.prerender),
  ServerRoute(path: '**', renderMode: RenderMode.server, headers: {'X-Rendered': 'server'}),
];
''';

const _entry = r'''
import 'dart:async';
import 'dart:io';

import 'package:ngx_next/ssr_io.dart';

Future<void> main() async {
  final engine = AngularIoAppEngine();
  final server = HttpServer.listenOn(
      await AngularServerSocket.bind(Platform.environment['HOST'] ?? '127.0.0.1', int.parse(Platform.environment['PORT']!)));
  print('entry listening on ${server.port}');
  await for (final request in server) {
    unawaited(() async {
      final response = await engine.handle(request);
      if (response != null) return writeResponseToHttpResponse(response, request.response);
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    }());
  }
}
''';

void main() {
  late Directory root;

  setUp(() {
    root = setUpPackage({
      'pubspec.yaml': 'name: fixture\nenvironment:\n  sdk: ^3.6.0\n',
      'web/main.dart': 'void main() {}\n',
      'web/index.html': '<!DOCTYPE html>\n<html><head><title>t</title><script defer src="main.dart.js"></script></head>'
          '<body><app-root></app-root></body></html>\n',
      'lib/app.dart': _app,
      'lib/main.server.dart': _server,
      'bin/server.dart': _entry,
    });
  });
  tearDown(() => deleteUsedDirectory(root));

  Future<(Uri, StringBuffer)> serve(List<String> args) async {
    final process = await Process.start(Platform.resolvedExecutable, [
      'run', 'bin/ngx.dart', 'serve', '--root', root.path, '--port', '0', '--host', '127.0.0.1', ...args, //
    ]);
    addTearDown(() => stopProcess(process));
    final output = StringBuffer();
    process.stderr.transform(utf8.decoder).listen(output.write);
    process.stdout.transform(utf8.decoder).listen(output.write);
    final running = RegExp(r'running at (http://\S+)');
    await eventually(() => running.hasMatch('$output'), timeout: const Duration(seconds: 90));
    return (Uri.parse(running.firstMatch('$output')![1]!), output);
  }

  Future<Response> page(Uri url, String path, StringBuffer output) async {
    // The first requests wait for the server to start.
    final end = DateTime.now().add(const Duration(seconds: 60));
    while (true) {
      final r = await httpGet(url.resolve(path), headers: htmlAccept);
      if (r.body.contains('page') || r.status == 302 || DateTime.now().isAfter(end)) return r;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  test('the ssr.entry of ngx.json, with the manifests of the engine', () async {
    File('${root.path}/ngx.json').writeAsStringSync(jsonEncode({
      'browser': 'web/main.dart',
      'server': 'lib/main.server.dart',
      'outputMode': 'server',
      'ssr': {'entry': 'bin/server.dart'},
    }));
    final (url, output) = await serve([]);
    expect('$output', contains('(SSR: bin/server.dart)'));
    final home = await page(url, '/', output);
    expect(home.status, 200, reason: '$output');
    expect(home.body, contains('<app-root ng-server-context="ssr">page</app-root>'), reason: '$output');
    expect(home.headers.value('x-rendered'), 'server');
    // The client of the development server (live reload).
    expect(home.body, contains('/__ngx/'));
    // A prerendered route: rendered on request in development.
    final about = await page(url, '/about', output);
    expect(about.body, contains('<app-root ng-server-context="ssg">page</app-root>'), reason: '$output');
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final request = await client.getUrl(url.resolve('/old'));
    request.followRedirects = false;
    request.headers.set('accept', 'text/html');
    final redirect = await request.close();
    await redirect.drain<void>();
    expect(redirect.statusCode, 302);
    expect(redirect.headers.value('location'), '/about');
    // The engine trusts the host the development server forwards: no warning.
    expect('$output', isNot(contains('"trustProxyHeaders" was not set up')));
  });

  test('the engine alone, with server and prerender', () async {
    File('${root.path}/ngx.json').writeAsStringSync(jsonEncode({
      'browser': 'web/main.dart',
      'server': 'lib/main.server.dart',
      'prerender': true,
    }));
    final (url, output) = await serve([]);
    expect('$output', contains('(SSR: the server engine)'));
    final home = await page(url, '/', output);
    expect(home.body, contains('<app-root ng-server-context="ssr">page</app-root>'), reason: '$output');
  });

  test('--no-ssr', () async {
    File('${root.path}/ngx.json').writeAsStringSync(jsonEncode({
      'browser': 'web/main.dart',
      'server': 'lib/main.server.dart',
      'outputMode': 'server',
      'ssr': {'entry': 'bin/server.dart'},
    }));
    final (url, output) = await serve(['--no-ssr']);
    expect('$output', isNot(contains('(SSR:')));
    final home = await httpGet(url, headers: htmlAccept);
    expect(home.body, contains('<app-root></app-root>'));
  });
}
