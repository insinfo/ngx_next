// `ngx build` with "outputMode": "server", end to end: the server executable
// (from "ssr.entry"), with the manifests of the build, serves the prerendered
// pages, renders the server routes, answers the client routes with
// index.csr.html, redirects, renders the fallback of the prerendered routes
// with parameters, checks the hosts, and serves the browser output; an error
// nobody handles during a rendering is logged and the server goes on
// (Angular's attachNodeGlobalErrorHandlers).
@TestOn('vm')
@Timeout(Duration(minutes: 8))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/third_party/path/path.dart' as p;
import 'package:test/test.dart';

final String _repo = Directory.current.path;
final String _ngx = p.join(_repo, 'bin', 'ngx.dart');

void main() {
  late Directory temp;
  late String root;

  void write(String rel, String text) => File(p.joinAll([root, ...rel.split('/')]))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  String read(String rel) => File(p.joinAll([root, ...rel.split('/')])).readAsStringSync();
  bool exists(String rel) => File(p.joinAll([root, ...rel.split('/')])).existsSync();

  Future<ProcessResult> ngx(List<String> args) =>
      Process.run(Platform.resolvedExecutable, [_ngx, 'build', '--root', root, ...args], workingDirectory: root);

  setUp(() {
    temp = Directory.systemTemp.createTempSync('ngx_server_output');
    root = p.join(temp.resolveSymbolicLinksSync(), 'my_app');
    write('pubspec.yaml', 'name: my_app\nenvironment:\n  sdk: ^3.6.0\n');
    write('web/main.dart', 'void main() {}\n');
    write('web/styles.css', 'app-root { color: red }\np { color: blue }\n');
    write('web/index.html', '<!DOCTYPE html>\n<html lang="en">\n<head>\n  <base href="/">\n  <title>My app</title>\n'
        '  <link rel="stylesheet" href="styles.css">\n</head>\n<body>\n  <app-root></app-root>\n</body>\n</html>\n');
    final config = jsonDecode(File(p.join(_repo, '.dart_tool', 'package_config.json')).readAsStringSync()) as Map<String, Object?>;
    final base = Directory(p.join(_repo, '.dart_tool')).uri;
    write('.dart_tool/package_config.json', jsonEncode({
      'configVersion': 2,
      'packages': [
        {'name': 'my_app', 'rootUri': '../', 'packageUri': 'lib/'},
        for (final package in (config['packages'] as List).cast<Map<String, Object?>>())
          {...package, 'rootUri': base.resolve(package['rootUri'] as String).toString()},
      ],
    }));
    write('lib/app.dart', '''
import 'dart:async';

import 'package:ngx_next/core.dart' show inject;
import 'package:ngx_next/http.dart';
import 'package:ngx_next/router.dart';
import 'package:ngx_next/src/core/view/view.dart';

class Page {}

/// Requests JSON from a page (HTML), without an error callback.
Object requestJsonFromPage(ActivatedRouteSnapshot route, RouterStateSnapshot state) {
  inject<HttpClient>(HttpClient).get<Object?>('/csr').listen((_) {});
  return true;
}

/// Fails in a timer nobody handles.
Object failInTimer(ActivatedRouteSnapshot route, RouterStateSnapshot state) {
  Timer.run(() => throw StateError('thrown in a timer'));
  return true;
}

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
  Route(path: 'ssr', component: pageNgDef),
  Route(path: 'csr', component: pageNgDef),
  Route(path: 'old', redirectTo: 'about'),
  Route(path: 'user/:id', component: pageNgDef),
  Route(path: 'api-html', component: pageNgDef, canActivate: [requestJsonFromPage]),
  Route(path: 'failing', component: pageNgDef, canActivate: [failInTimer]),
];
''');
    write('lib/main.server.dart', '''
import 'package:ngx_next/http.dart';
import 'package:ngx_next/router.dart';
import 'package:ngx_next/server.dart';

import 'app.dart';

final serverApplication = ServerApplication(pageNgDef, providers: [
  provideRouter(routes),
  provideHttpClient(),
  provideServerRendering(features: [withRoutes(serverRoutes)]),
]);

final serverRoutes = [
  ServerRoute(path: 'ssr', renderMode: RenderMode.server, headers: {'X-Rendered': 'server'}),
  ServerRoute(path: 'csr', renderMode: RenderMode.client),
  ServerRoute(path: 'user/:id', renderMode: RenderMode.prerender, getPrerenderParams: () async => [{'id': '1'}]),
  ServerRoute(path: 'api-html', renderMode: RenderMode.server),
  ServerRoute(path: 'failing', renderMode: RenderMode.server),
  ServerRoute(path: '**', renderMode: RenderMode.prerender),
];
''');
    // The server of the application (Angular's server.ts).
    write('bin/server.dart', '''
import 'dart:async';
import 'dart:io';

import 'package:ngx_next/ssr_io.dart';

Future<void> main() async {
  final browserDistFolder = File(Platform.resolvedExecutable).parent.parent.uri.resolve('browser').toFilePath();
  final staticFiles = StaticFiles(browserDistFolder, maxAge: const Duration(days: 365), index: null, redirect: false);
  final engine = AngularIoAppEngine();
  final port = int.parse(Platform.environment['PORT'] ?? '4000');
  final server = HttpServer.listenOn(await AngularServerSocket.bind(InternetAddress.loopbackIPv4, port));
  // The prerendering of the build starts the server too.
  File('server-started.txt').writeAsStringSync('\${server.port}');
  print('Node Express server listening on http://localhost:\${server.port}');
  await for (final request in server) {
    unawaited(() async {
      try {
        if (await staticFiles.handle(request)) return;
        final response = await engine.handle(request);
        if (response != null) return await writeResponseToHttpResponse(response, request.response);
        request.response.statusCode = HttpStatus.notFound;
      } catch (error, stackTrace) {
        stderr.writeln('\$error\\n\$stackTrace');
        request.response.statusCode = HttpStatus.internalServerError;
        request.response.write('Internal Server Error');
      }
      await request.response.close();
    }());
  }
}
''');
  });

  tearDown(() => _deleteTemp(temp));

  test('the server executable serves the application', () async {
    write('ngx.json', jsonEncode({
      'browser': 'web/main.dart',
      'server': 'lib/main.server.dart',
      'outputMode': 'server',
      'ssr': {'entry': 'bin/server.dart'},
      'security': {'allowedHosts': ['127.0.0.1']},
      'optimization': {'styles': {'inlineCritical': true}},
    }));
    final r = await ngx([]);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(r.stdout, contains('Server bundles'));
    expect(r.stdout, contains('Prerendered 3 static routes.'));
    // The server of ssr.entry ran during the prerendering (the CLI's launchServer).
    expect(exists('server-started.txt'), isTrue);
    const browser = 'dist/my_app/browser';
    const serverDir = 'dist/my_app/server';
    final exe = Platform.isWindows ? 'server.exe' : 'server';
    expect(exists('$serverDir/$exe'), isTrue);
    expect(read('$serverDir/index.server.html'), contains('<app-root></app-root>'));
    expect(read('$browser/index.csr.html'), contains('<body ngcm="">'));
    for (final page in ['index.html', 'about/index.html', 'user/1/index.html']) {
      expect(read('$browser/$page'), contains('<app-root ng-server-context="ssg">page</app-root>'), reason: page);
    }
    // Redirects are not prerendered with a server: it answers them.
    expect(exists('$browser/old/index.html'), isFalse);
    expect(jsonDecode(read('dist/my_app/prerendered-routes.json')), {
      'routes': {'/': {}, '/about': {}, '/user/1': {}}
    });

    // The server, on a free port.
    final process = await Process.start(p.joinAll([root, ...serverDir.split('/'), exe]), [],
        environment: {'PORT': '0'}, workingDirectory: temp.path);
    addTearDown(() => _stop(process));
    final stderrText = StringBuffer();
    // The executable writes UTF-8, whatever the code page of the console.
    process.stderr.transform(utf8.decoder).listen(stderrText.write);
    final lines = process.stdout.transform(utf8.decoder).transform(const LineSplitter()).asBroadcastStream();
    final listening = await lines.firstWhere((l) => l.contains('listening on')).timeout(const Duration(seconds: 30),
        onTimeout: () => fail('The server did not start: $stderrText'));
    final port = int.parse(RegExp(r':(\d+)$').firstMatch(listening)![1]!);

    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    Future<(HttpClientResponse, String)> get(String path, {Map<String, String> headers = const {}}) async {
      final request = await client.get('127.0.0.1', port, path);
      request.followRedirects = false;
      headers.forEach(request.headers.set);
      final response = await request.close();
      return (response, await response.transform(utf8.decoder).join());
    }

    // A prerendered page, served with its ETag.
    final (home, homeHtml) = await get('/');
    expect(home.statusCode, 200);
    expect(homeHtml, contains('ng-server-context="ssg"'));
    expect(home.headers.value('etag'), isNotNull);
    final (notModified, _) = await get('/', headers: {'if-none-match': home.headers.value('etag')!});
    expect(notModified.statusCode, 304);
    final (user1, user1Html) = await get('/user/1');
    expect(user1.statusCode, 200);
    expect(user1Html, contains('ng-server-context="ssg"'));
    // The fallback of a prerendered route with parameters: rendered.
    final (user2, user2Html) = await get('/user/2');
    expect(user2.statusCode, 200);
    expect(user2Html, contains('<app-root ng-server-context="ssr">page</app-root>'));
    // A server route: rendered, with its headers and its critical CSS.
    final (ssr, ssrHtml) = await get('/ssr');
    expect(ssr.statusCode, 200);
    expect(ssr.headers.value('x-rendered'), 'server');
    expect(ssr.headers.value('content-type'), 'text/html;charset=UTF-8');
    expect(ssrHtml, contains('<app-root ng-server-context="ssr">page</app-root>'));
    expect(ssrHtml, contains('<style>app-root{color:red}</style>'));
    // A client route: index.csr.html.
    final (csr, csrHtml) = await get('/csr');
    expect(csr.statusCode, 200);
    expect(csrHtml, contains('<body ngcm="">'));
    // A redirect.
    final (old, _) = await get('/old');
    expect(old.statusCode, 302);
    expect(old.headers.value('location'), '/about');
    // The browser output.
    final script = RegExp(r'src="(main-[A-Z2-7]{8}\.js)"').firstMatch(read('$browser/index.csr.html'))![1]!;
    final (js, _) = await get('/$script');
    expect(js.statusCode, 200);
    expect(js.headers.value('cache-control'), 'public, max-age=31536000');
    // A host that is not allowed.
    final (evil, evilText) = await get('/about', headers: {'host': 'evil.com'});
    expect(evil.statusCode, 400);
    expect(evilText, contains('Header "host" with value "evil.com" is not allowed.'));
    // Errors nobody handles while pages are rendered: the HTTP request of the
    // page gets HTML where it expects JSON, a timer throws. The pages are
    // rendered, the errors logged, and the server goes on.
    final (apiHtml, apiHtmlText) = await get('/api-html');
    expect(apiHtml.statusCode, 200);
    expect(apiHtmlText, contains('<app-root ng-server-context="ssr">page</app-root>'));
    final (failing, failingText) = await get('/failing');
    expect(failing.statusCode, 200);
    expect(failingText, contains('<app-root ng-server-context="ssr">page</app-root>'));
    final (again, _) = await get('/ssr');
    expect(again.statusCode, 200);
    // The timer may fire after the response.
    for (var i = 0; i < 50 && !'$stderrText'.contains('thrown in a timer'); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final logged = stderrText.toString();
    expect(logged, contains('uncaughtException HttpErrorResponse: Http failure during parsing for http://127.0.0.1:$port/csr'));
    expect(logged, contains('uncaughtException Bad state: thrown in a timer'));
  });

  /// The application of the localized tests: a page with a translated
  /// message and a date, rendered on the server (`/ssr`) or prerendered.
  void writeLocalizedApp() {
    write('lib/app.dart', '''
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';

@Component(selector: 'app-root', template: '<router-outlet />', imports: [RouterOutlet])
class App {}

@Component(
  selector: 'app-page',
  imports: [DatePipe],
  template: '<h1 i18n="@@hello">Hello</h1><p>{{ day | date: "EEEE" }}</p>',
)
class Page {
  final DateTime day = DateTime.utc(2026, 12, 23, 12);
}
''');
    write('lib/main.server.dart', '''
import 'package:ngx_next/router.dart';
import 'package:ngx_next/server.dart';

import 'app.ngx.dart';

final routes = [
  Route(path: '', component: PageNgDef),
  Route(path: 'ssr', component: PageNgDef),
];

final serverApplication = ServerApplication(AppNgDef, providers: [
  provideRouter(routes),
  provideServerRendering(features: [withRoutes(serverRoutes)]),
]);

final serverRoutes = [
  ServerRoute(path: 'ssr', renderMode: RenderMode.server),
  ServerRoute(path: '**', renderMode: RenderMode.prerender),
];
''');
    write('fr.json', jsonEncode({'locale': 'fr', 'translations': {'hello': 'Bonjour'}}));
    write('de.json', jsonEncode({'locale': 'de', 'translations': {'hello': 'Hallo'}}));
  }

  test('the server output of a localized application: one executable, an isolate per locale', () async {
    writeLocalizedApp();
    write('ngx.json', jsonEncode({
      'browser': 'web/main.dart',
      'server': 'lib/main.server.dart',
      'outputMode': 'server',
      'ssr': {'entry': 'bin/server.dart'},
      'security': {'allowedHosts': ['127.0.0.1']},
      'i18n': {
        'sourceLocale': 'en-US',
        'locales': {
          'fr': 'fr.json',
          'de': {'translation': 'de.json', 'subPath': 'deutsch'},
        },
      },
      'localize': ['fr', 'de'],
    }));
    final r = await ngx([]);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(r.stdout, contains('Prerendered 2 static routes.'));
    const serverDir = 'dist/my_app/server';
    final exe = Platform.isWindows ? 'server.exe' : 'server';
    expect(exists('$serverDir/$exe'), isTrue);
    // The page of the server and the prerendered pages of each locale.
    for (final (dir, text, day) in [('fr', 'Bonjour', 'mercredi'), ('deutsch', 'Hallo', 'Mittwoch')]) {
      expect(read('$serverDir/$dir/index.server.html'), contains('<base href="/$dir/">'));
      final page = read('dist/my_app/browser/$dir/index.html');
      expect(page, contains('ng-server-context="ssg"'));
      expect(page, contains(text));
      expect(page, contains(day));
    }
    expect(exists('$serverDir/index.server.html'), isFalse);

    final process = await Process.start(p.joinAll([root, ...serverDir.split('/'), exe]), [],
        environment: {'PORT': '0'}, workingDirectory: temp.path);
    addTearDown(() => _stop(process));
    final stderrText = StringBuffer();
    // The executable writes UTF-8, whatever the code page of the console.
    process.stderr.transform(utf8.decoder).listen(stderrText.write);
    final lines = process.stdout.transform(utf8.decoder).transform(const LineSplitter()).asBroadcastStream();
    final listening = await lines.firstWhere((l) => l.contains('listening on')).timeout(const Duration(seconds: 30),
        onTimeout: () => fail('The server did not start: $stderrText'));
    final port = int.parse(RegExp(r':(\d+)$').firstMatch(listening)![1]!);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    Future<(HttpClientResponse, String)> get(String path, {Map<String, String> headers = const {}}) async {
      final request = await client.get('127.0.0.1', port, path);
      request.followRedirects = false;
      headers.forEach(request.headers.set);
      final response = await request.close();
      return (response, await response.transform(utf8.decoder).join());
    }

    // The server routes, rendered by the application of each locale (its
    // translations, its locale data, its base href), each in its isolate.
    for (final (dir, lang, text, day) in [
      ('fr', 'fr', 'Bonjour', 'mercredi'),
      ('deutsch', 'de', 'Hallo', 'Mittwoch'),
      ('fr', 'fr', 'Bonjour', 'mercredi'),
    ]) {
      final (response, html) = await get('/$dir/ssr');
      expect(response.statusCode, 200, reason: '$dir: $html $stderrText');
      expect(html, contains('<html lang="$lang"'));
      expect(html, contains('<base href="/$dir/">'));
      expect(html, contains('<app-root ng-server-context="ssr">'));
      expect(html, contains('<h1>$text</h1>'));
      expect(html, contains('<p>$day</p>'));
    }
    // The prerendered pages.
    final (fr, frHtml) = await get('/fr/');
    expect(fr.statusCode, 200);
    expect(frHtml, contains('ng-server-context="ssg"'));
    expect(frHtml, contains('Bonjour'));
    // `/`: redirected to the locale of Accept-Language.
    final (root_, _) = await get('/', headers: {'accept-language': 'de-DE,de;q=0.9,fr;q=0.5'});
    expect(root_.statusCode, 302);
    expect(root_.headers.value('location'), '/deutsch');
    expect(root_.headers.value('vary'), 'X-Forwarded-Prefix, Accept-Language');
    final (rootFr, _) = await get('/', headers: {'accept-language': 'fr'});
    expect(rootFr.headers.value('location'), '/fr');
  });

  test('the server output of an application localized in one locale: no isolate', () async {
    writeLocalizedApp();
    write('ngx.json', jsonEncode({
      'browser': 'web/main.dart',
      'server': 'lib/main.server.dart',
      'outputMode': 'server',
      'ssr': {'entry': 'bin/server.dart'},
      'security': {'allowedHosts': ['127.0.0.1']},
      'i18n': {
        'sourceLocale': 'en-US',
        'locales': {
          'de': {'translation': 'de.json', 'subPath': 'deutsch'},
        },
      },
      'localize': ['de'],
    }));
    final r = await ngx([]);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    final engineManifest = read('.dart_tool/ngx/server/angular_app_engine_manifest.dart');
    expect(engineManifest, isNot(contains('spawnLocaleServerApp')));
    expect(engineManifest, contains("supportedLocales: <String, String>{'de': 'deutsch'}"));
    const serverDir = 'dist/my_app/server';
    final exe = Platform.isWindows ? 'server.exe' : 'server';
    final process = await Process.start(p.joinAll([root, ...serverDir.split('/'), exe]), [],
        environment: {'PORT': '0'}, workingDirectory: temp.path);
    addTearDown(() => _stop(process));
    final lines = process.stdout.transform(utf8.decoder).transform(const LineSplitter()).asBroadcastStream();
    final listening = await lines.firstWhere((l) => l.contains('listening on')).timeout(const Duration(seconds: 30));
    final port = int.parse(RegExp(r':(\d+)$').firstMatch(listening)![1]!);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final response = await (await client.get('127.0.0.1', port, '/deutsch/ssr')).close();
    final html = await response.transform(utf8.decoder).join();
    expect(response.statusCode, 200);
    expect(html, contains('<html lang="de"'));
    expect(html, contains('<h1>Hallo</h1>'));
    expect(html, contains('<p>Mittwoch</p>'));
  });

  test('the options of the server output', () async {
    write('ngx.json', jsonEncode({'browser': 'web/main.dart', 'server': 'lib/main.server.dart', 'outputMode': 'server'}));
    final r = await ngx([]);
    expect(r.exitCode, isNot(0));
    expect(r.stderr, contains('The "ssr.entry" option is required when "outputMode" is set to "server".'));
  });
}

/// Kills the server and waits for it to exit: on Windows a running process
/// keeps its working directory (the temporary project) from being deleted.
Future<void> _stop(Process process) async {
  process.kill();
  await process.exitCode.timeout(const Duration(seconds: 10), onTimeout: () {
    process.kill(ProcessSignal.sigkill);
    return -1;
  });
}

/// Deletes [dir], retrying for a while on Windows, where the handles of an
/// exited process are released a moment after it exits.
Future<void> _deleteTemp(Directory dir) async {
  for (var attempt = 0;; attempt++) {
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      return;
    } on FileSystemException {
      if (!Platform.isWindows || attempt >= 20) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }
}
