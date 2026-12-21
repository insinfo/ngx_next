// `ngx build` with "browser", end to end: localize, service worker,
// auto-CSP, and dart2wasm.
@TestOn('vm')
@Timeout(Duration(minutes: 6))
library;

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

  Future<ProcessResult> ngx(List<String> args) =>
      Process.run(Platform.resolvedExecutable, [_ngx, 'build', '--root', root, ...args], workingDirectory: root);

  setUp(() {
    temp = Directory.systemTemp.createTempSync('ngx_application_features');
    root = p.join(temp.resolveSymbolicLinksSync(), 'my_app');
    write('pubspec.yaml', 'name: my_app\nenvironment:\n  sdk: ^3.6.0\n');
    write('web/main.dart', '''
void main() {
  print('locale=\${const String.fromEnvironment('ngx.locale')}');
}
''');
    write('web/index.html', '<!DOCTYPE html>\n<html lang="en">\n<head>\n  <title>My app</title>\n</head>\n'
        '<body>\n  <app-root></app-root>\n</body>\n</html>\n');
    write('web/favicon.ico', 'icon');
    // The packages of this checkout, with ngx_next itself.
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
  });

  tearDown(() => temp.deleteSync(recursive: true));

  test('localize, serviceWorker and security.autoCsp', () async {
    write('ngx.json', jsonEncode({
      'browser': 'web/main.dart',
      'i18n': {
        'sourceLocale': 'en-US',
        'locales': {
          'fr': {'translation': [], 'baseHref': '/fr-FR/'}
        },
      },
      'localize': true,
      'serviceWorker': true,
      'security': {'autoCsp': true},
    }));
    write('ngsw-config.json', jsonEncode({
      'index': '/index.html',
      'assetGroups': [
        {
          'name': 'app',
          'installMode': 'prefetch',
          'resources': {
            'files': ['/favicon.ico', '/index.html', '/*.js']
          }
        }
      ],
    }));
    final r = await ngx([]);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    for (final (locale, dir, baseHref) in [('en-US', 'en-US', '/en-US/'), ('fr', 'fr', '/fr-FR/')]) {
      final browser = 'dist/my_app/browser/$dir';
      final html = read('$browser/index.html');
      expect(html, contains('<html lang="$locale" dir="ltr">'));
      expect(html, contains('<base href="$baseHref">'));
      // The auto-CSP loads the script, and its hash is in the policy.
      expect(html, contains('<meta http-equiv="Content-Security-Policy" content="script-src \'strict-dynamic\' \'sha256-'));
      expect(html, isNot(contains('<script src=')));
      expect(html, matches(RegExp(r"const scripts = \[\['main-[A-Z2-7]{8}\.js', \x22\x22, false, true, null, null\]\];")));
      final main = Directory(p.joinAll([root, ...browser.split('/')]))
          .listSync()
          .map((e) => p.basename(e.path))
          .singleWhere((n) => RegExp(r'^main-[A-Z2-7]{8}\.js$').hasMatch(n));
      expect(read('$browser/$main'), contains('locale=$locale'));
      // The service worker of each locale.
      final ngsw = jsonDecode(read('$browser/ngsw.json')) as Map<String, Object?>;
      expect(ngsw['index'], '${baseHref}index.html');
      expect(((ngsw['assetGroups'] as List).single as Map)['urls'],
          ['${baseHref}favicon.ico', '${baseHref}index.html', '$baseHref$main']);
      for (final worker in ['ngsw-worker.js', 'safety-worker.js', 'worker-basic.min.js']) {
        expect(File(p.joinAll([root, ...browser.split('/'), worker])).existsSync(), isTrue, reason: worker);
      }
      expect(read('$browser/favicon.ico'), 'icon');
    }
    expect(read('dist/my_app/3rdpartylicenses.txt'), contains('Package: ngx_next\n'));
    // The worker is compiled once.
    final cached = Directory(p.join(root, '.dart_tool', 'ngx', 'ngsw')).listSync();
    expect(cached, hasLength(1));
  });

  test('prerender: the routes of the router, index.csr.html, prerendered-routes.json', () async {
    write('lib/app.dart', '''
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
  Route(path: 'user/:id', component: pageNgDef),
];
''');
    write('lib/main.server.dart', '''
import 'package:ngx_next/router.dart';
import 'package:ngx_next/server.dart';

import 'app.dart';

final serverApplication = ServerApplication(pageNgDef, providers: [provideRouter(routes)]);
''');
    write('lib/bad.server.dart', '// No serverApplication.\n');
    write('web/styles.css', 'app-root { color: red }\np { color: blue }\n');
    write('web/index.html', '<!DOCTYPE html>\n<html lang="en">\n<head>\n  <base href="/">\n  <title>My app</title>\n'
        '  <link rel="stylesheet" href="styles.css">\n</head>\n<body>\n  <app-root></app-root>\n</body>\n</html>\n');
    write('ngx.json', jsonEncode({'browser': 'web/main.dart', 'server': 'lib/main.server.dart', 'prerender': true}));
    final r = await ngx([]);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(r.stdout, contains('Prerendered 2 static routes.'));
    final browser = 'dist/my_app/browser';
    // The client page, for the routes that are not prerendered.
    expect(read('$browser/index.csr.html'), contains('<body ngcm="">'));
    // `/` and `/about`, rendered by the server application, with their critical CSS.
    for (final page in ['$browser/index.html', '$browser/about/index.html']) {
      final html = read(page);
      expect(html, contains('<app-root ng-server-context="ssr">page</app-root>'), reason: page);
      expect(html, contains('<style>app-root{color:red}</style>'), reason: page);
      expect(html, matches(RegExp(r'<script src="main-[A-Z2-7]{8}\.js" defer>')), reason: page);
      // Without event replay, the server removes the contract of index.server.html.
      expect(html, isNot(contains('ng-event-dispatch-contract')), reason: page);
    }
    // Without outputMode, redirects and parameterized routes are not prerendered.
    expect(File(p.joinAll([root, ...browser.split('/'), 'old', 'index.html'])).existsSync(), isFalse);
    expect(Directory(p.joinAll([root, ...browser.split('/'), 'user'])).existsSync(), isFalse);
    expect(jsonDecode(read('dist/my_app/prerendered-routes.json')), {
      'routes': {'/': {}, '/about': {}}
    });

    // A server library without `serverApplication`.
    write('ngx.json', jsonEncode({'browser': 'web/main.dart', 'server': 'lib/bad.server.dart', 'prerender': true}));
    final bad = await ngx([]);
    expect(bad.exitCode, 1);
    expect(bad.stderr, contains('must have a top-level `serverApplication`'));
  });

  test('dart2wasm', () async {
    write('ngx.json', jsonEncode({'browser': 'web/main.dart', 'compiler': 'dart2wasm'}));
    final r = await ngx(['--subresource-integrity']);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    final browser = Directory(p.join(root, 'dist', 'my_app', 'browser'));
    final names = browser.listSync().map((e) => p.basename(e.path)).toList()..sort();
    final loader = names.singleWhere((n) => RegExp(r'^main-[A-Z2-7]{8}\.js$').hasMatch(n));
    final mjs = names.singleWhere((n) => RegExp(r'^main-[A-Z2-7]{8}\.mjs$').hasMatch(n));
    final wasm = names.singleWhere((n) => RegExp(r'^main-[A-Z2-7]{8}\.wasm$').hasMatch(n));
    expect(names, unorderedEquals(['favicon.ico', 'index.html', loader, mjs, wasm]));
    final html = read('dist/my_app/browser/index.html');
    // The support module is preloaded with its integrity; the loader is the script of the page.
    expect(html, contains('<link rel="modulepreload" href="$mjs" integrity="sha384-'));
    expect(html, contains('<script src="$loader" defer crossorigin="anonymous" integrity="sha384-'));
    final js = read('dist/my_app/browser/$loader');
    expect(js, contains('import(new URL("$mjs",b).href)'));
    expect(js, contains('fetch(new URL("$wasm",b),{"integrity":"sha384-'));
    expect(r.stdout, contains(wasm));
    final bytes = File(p.join(browser.path, wasm)).readAsBytesSync();
    expect(bytes.sublist(0, 4), [0, 0x61, 0x73, 0x6d]);
    expect(latin1.decode(bytes, allowInvalid: true), isNot(contains('sourceMappingURL')));
  });
}
