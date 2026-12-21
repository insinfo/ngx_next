// Port of angular-cli/packages/angular/build/src/utils/server-rendering/manifest_spec.ts
// (22.3.0): the manifests of the server output, generated as Dart libraries.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/application/server_output.dart';
import 'package:ngx_next/src/common/http/sha256.dart' show generateHash;
import 'package:ngx_next/src/third_party/path/path.dart' as p;
import 'package:test/test.dart';

String generateManifest(Map<String, String> htmlFiles,
        {String baseHref = '/', Map<String, String> cssFiles = const {}, bool inlineCriticalCss = false}) =>
    generateAngularServerAppManifest(
        htmlFiles: htmlFiles,
        cssFiles: cssFiles,
        inlineCriticalCss: inlineCriticalCss,
        routes: null,
        locale: null,
        baseHref: baseHref,
        serverLibrary: 'package:my_app/main.server.dart');

void main() {
  test('should include the critical CSS stylesheets when inlineCriticalCss is true', () {
    final manifest = generateManifest({'index.server.html': '<html><body><app-root></app-root></body></html>'},
        cssFiles: {'styles.css': 'h1 { color: blue; }'}, inlineCriticalCss: true);
    expect(manifest, contains('criticalCssStylesheets: <String, String>{'));
    expect(manifest, contains("'styles.css': 'h1 { color: blue; }'"));
    expect(manifest, isNot(contains('nonce:')));
  });

  test('should not include the critical CSS stylesheets when inlineCriticalCss is false', () {
    final manifest = generateManifest({'index.server.html': '<html><body><app-root></app-root></body></html>'},
        cssFiles: {'styles.css': 'h1 { color: blue; }'});
    expect(manifest, isNot(contains('criticalCssStylesheets:')));
  });

  test('should extract template nonce from index HTML when present', () {
    final manifest = generateManifest(
        {'index.server.html': '<html><body><app-root ngCspNonce="{% nonce %}"></app-root></body></html>'},
        cssFiles: {'styles.css': 'h1 { color: blue; }'},
        inlineCriticalCss: true);
    expect(manifest, contains("nonce: '{% nonce %}'"));
  });

  test('should not include css files in the assets', () {
    final manifest = generateManifest({'index.server.html': '<html><body></body></html>', 'styles.css': 'h1 {}'},
        cssFiles: {'styles.css': 'h1 { color: blue; }'}, inlineCriticalCss: true);
    expect(manifest, isNot(contains("'styles.css': ServerAsset")));
  });

  test('the deploy URL is the href of the stylesheets of the critical CSS', () {
    final manifest = generateAngularServerAppManifest(
        htmlFiles: const {},
        cssFiles: const {'styles.css': 'h1 {}'},
        inlineCriticalCss: true,
        routes: null,
        locale: 'fr',
        baseHref: '/',
        serverLibrary: 'package:my_app/main.server.dart',
        publicPath: 'https://cdn.example.com/app/');
    expect(manifest, contains("'https://cdn.example.com/app/styles.css'"));
    expect(manifest, contains("locale: 'fr'"));
  });

  test('dartStringLiteral and dartLiteral', () {
    expect(dartStringLiteral(r"it's $x \ ok"), r"'it\'s \$x \\ ok'");
    expect(dartStringLiteral('a\nb\r\tc\u0001'), r"'a\nb\r\tc\x01'");
    expect(dartStringLiteral('دليل'), "'دليل'");
    expect(dartLiteral({'route': '/a', 'renderMode': 2, 'headers': {'X': 'y'}, 'preload': ['a.js'], 'redirectTo': null}),
        "<String, Object?>{'route': '/a', 'renderMode': 2, 'headers': <String, String>{'X': 'y'}, "
        "'preload': <String>['a.js'], 'redirectTo': null}");
    // Decoded JSON (the route tree of the prerendering) is untyped.
    expect(dartLiteral(jsonDecode('{"headers": {"X": "y"}, "preload": ["a.js"]}')),
        "<String, Object?>{'headers': <String, Object?>{'X': 'y'}, 'preload': <Object?>['a.js']}");
  });

  test('the generated manifests compile and hold the pages, with paths and base hrefs that need escaping', () async {
    final repo = Directory.current.path;
    final dir = Directory.systemTemp.createTempSync('ngx_manifest');
    addTearDown(() => dir.deleteSync(recursive: true));
    final pages = {
      "catalog/customer's-choice/index.html": '<main>Featured</main>',
      r'price/$100/index.html': "<main>\$100 \\ 'quoted' \r\n line</main>",
      'blog/دليل/index.html': '<main>دليل</main>',
      'index.server.html': '<html><body><app-root></app-root></body></html>',
    };
    File(p.join(dir.path, 'server_app.dart')).writeAsStringSync('''
import 'package:ngx_next/src/ssr/server_application.dart';
final ServerApplication serverApplication = throw UnimplementedError();
''');
    File(p.join(dir.path, serverAppManifestFileName)).writeAsStringSync(generateAngularServerAppManifest(
        htmlFiles: pages,
        inlineCriticalCss: false,
        routes: [
          {'route': '/', 'renderMode': 2},
          {'route': "/o'k", 'renderMode': 1, 'headers': {'X-A': r'$b'}},
        ],
        locale: null,
        baseHref: "/o'brien/",
        serverLibrary: 'server_app.dart'));
    File(p.join(dir.path, serverAppEngineManifestFileName)).writeAsStringSync(
        generateAngularServerAppEngineManifest(allowedHosts: ['example.com'], baseHref: "/o'brien/", sourceLocale: 'en-US'));
    File(p.join(dir.path, 'check.dart')).writeAsStringSync('''
import 'dart:convert';
import 'dart:io';
import 'angular_app_manifest.dart';
import 'angular_app_engine_manifest.dart';

Future<void> main() async {
  final m = angularAppManifest;
  final e = angularAppEngineManifest;
  // UTF-8 bytes, whatever the code page of the console.
  stdout.add(utf8.encode(jsonEncode({
    'baseHref': m.baseHref,
    'routes': m.routes,
    'assets': {for (final a in m.assets.entries) a.key: {'size': a.value.size, 'hash': a.value.hash, 'text': await a.value.text()}},
    'basePath': e.basePath,
    'allowedHosts': e.allowedHosts,
    'supportedLocales': e.supportedLocales,
    'entryPoints': e.entryPoints.keys.toList(),
  })));
}
''');
    final r = await Process.run(
        Platform.resolvedExecutable, ['--packages=${p.join(repo, '.dart_tool', 'package_config.json')}', p.join(dir.path, 'check.dart')],
        stdoutEncoding: utf8);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    final json = jsonDecode(r.stdout as String) as Map<String, Object?>;
    expect(json['baseHref'], "/o'brien/");
    expect(json['basePath'], "/o'brien");
    expect(json['allowedHosts'], ['example.com']);
    expect(json['supportedLocales'], {'en-US': ''});
    expect(json['entryPoints'], ['']);
    expect(json['routes'], [
      {'route': '/', 'renderMode': 2},
      {'route': "/o'k", 'renderMode': 1, 'headers': {'X-A': r'$b'}},
    ]);
    final assets = json['assets']! as Map<String, Object?>;
    expect(assets.keys, pages.keys);
    for (final MapEntry(:key, :value) in pages.entries) {
      expect(assets[key], {'size': utf8.encode(value).length, 'hash': generateHash(value), 'text': value}, reason: key);
    }
  });
}
