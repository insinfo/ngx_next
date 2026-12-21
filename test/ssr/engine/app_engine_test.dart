// Port of angular-cli/packages/angular/ssr/test/app-engine_spec.ts
// (22.3.0): the engine of the server applications (AngularAppEngine): the
// locales, the redirect by `Accept-Language`, and the validation of the
// hosts.
library;

import 'package:ngx_next/src/common/util/console.dart';
import 'package:ngx_next/src/core/view/view.dart' show ComponentDef;
import 'package:ngx_next/src/router/router_library.dart' hide AbortController, AbortError, AbortSignal;
import 'package:ngx_next/src/ssr/app_engine.dart';
import 'package:ngx_next/src/ssr/engine_support.dart';
import 'package:ngx_next/src/ssr/fetch.dart';
import 'package:ngx_next/src/ssr/route_config.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';
import 'testing_utils.dart';

const _pages = <String, (ComponentDef<Object?>, ComponentDef<Object?>, ComponentDef<Object?>)>{
  'it': (HomeItComponentNgDef, SsrItComponentNgDef, SsgItComponentNgDef),
  'en': (HomeEnComponentNgDef, SsrEnComponentNgDef, SsgEnComponentNgDef),
};

Future<EntryPointExports> Function() createEntryPoint(String locale) => () async {
      final (home, ssr, ssg) = _pages[locale]!;
      final upper = locale.toUpperCase();
      setAngularAppTestingManifest(
        [
          Route(path: 'ssg', component: ssg),
          Route(path: 'ssg-non-ascii/دليل', component: ssg),
          Route(path: 'ssr', component: ssr),
          Route(path: '', component: home),
        ],
        [
          ServerRoute(path: 'ssg', renderMode: RenderMode.prerender),
          ServerRoute(path: 'ssg-non-ascii/دليل', renderMode: RenderMode.prerender),
          ServerRoute(path: '**', renderMode: RenderMode.server),
        ],
        baseHref: '/$locale',
        additionalServerAssets: {
          'ssg/index.html': ServerAsset(
            size: 25,
            hash: 'f799132d0a09e0fef93c68a12e443527700eb59e6f67fcb7854c3a60ff082fde',
            text: () async => '''<html>
            <head>
              <title>SSG page</title>
              <base href="/$locale" />
            </head>
            <body>
              SSG works $upper
            </body>
          </html>
        ''',
          ),
          'ssg-non-ascii/دليل/index.html': ServerAsset(
            size: 35,
            hash: 'a1b2c3d4e5f6',
            text: () async => '''<html>
            <head>
              <title>SSG non-ascii page</title>
              <base href="/$locale" />
            </head>
            <body>
              SSG non-ascii works $upper
            </body>
          </html>
        ''',
          ),
        },
        locale: locale,
      );
      return angularServerAppEntryPoint();
    };

Future<EntryPointExports> Function() createSingleEntryPoint(ComponentDef<Object?> home) => () async {
      setAngularAppTestingManifest(
        [Route(path: 'home', component: home)],
        [ServerRoute(path: '**', renderMode: RenderMode.server)],
      );
      return angularServerAppEntryPoint();
    };

void main() {
  late AngularAppEngine appEngine;
  final defaultSink = consoleSink;
  final errors = <String>[];

  Future<Response?> handle(String url, [Map<String, String>? headers]) =>
      appEngine.handle(Request(url, headers: headers == null ? null : Headers(headers)));

  group('Localized app', () {
    setUpAll(() {
      setAngularAppEngineManifest(AngularAppEngineManifest(
        allowedHosts: ['example.com'],
        // Two locales at least, for the code path of several locales.
        entryPoints: {'it': createEntryPoint('it'), 'en': createEntryPoint('en')},
        supportedLocales: {'it': 'it', 'en': 'en'},
        basePath: '/',
      ));
      appEngine = AngularAppEngine(const AngularAppEngineOptions(trustProxyHeaders: true));
    });

    group('handle', () {
      test('should return null for requests to unknown pages', () async {
        expect(await handle('https://example.com/unknown/page'), isNull);
      });

      test('should return null for requests with unknown locales', () async {
        expect(await handle('https://example.com/es/ssr'), isNull);
      });

      test('should return a rendered page with correct locale', () async {
        final response = await handle('https://example.com/it/ssr');
        expect(await response?.text(), contains('SSR works IT'));
      });

      test('should correctly render the content when the URL ends with "index.html" with correct locale', () async {
        final response = await handle('https://example.com/it/ssr/index.html');
        expect(await response?.text(), contains('SSR works IT'));
        expect(response?.headers.get('Content-Language'), 'it');
      });

      test('should return a serve prerendered page with correct locale', () async {
        final response = await handle('https://example.com/it/ssg');
        expect(await response?.text(), contains('SSG works IT'));
        expect(response?.headers.get('Content-Language'), 'it');
      });

      test('should correctly serve the prerendered content when the URL ends with "index.html" with correct locale',
          () async {
        final response = await handle('https://example.com/it/ssg/index.html');
        expect(await response?.text(), contains('SSG works IT'));
      });

      test('should return a served prerendered page for non-ASCII routes with correct locale', () async {
        final response = await handle('https://example.com/it/ssg-non-ascii/%D8%AF%D9%84%D9%8A%D9%84');
        expect(await response?.text(), contains('SSG non-ascii works IT'));
        expect(response?.headers.get('Content-Language'), 'it');
      });

      test('should return null for requests to unknown pages in a locale', () async {
        expect(await handle('https://example.com/it/unknown/page'), isNull);
      });

      test('should redirect to the highest priority locale when the URL is "/"', () async {
        final response =
            await handle('https://example.com', {'Accept-Language': 'fr-CH, fr;q=0.9, it;q=0.8, en;q=0.7, *;q=0.5'});
        expect(response?.status, 302);
        expect(response?.headers.get('Location'), '/it');
        expect(response?.headers.get('Vary'), 'X-Forwarded-Prefix, Accept-Language');
      });

      test('should include forwarded prefix in locale redirect location when present', () async {
        final response = await handle('https://example.com', {'Accept-Language': 'it', 'X-Forwarded-Prefix': '/app'});
        expect(response?.status, 302);
        expect(response?.headers.get('Location'), '/app/it');
        expect(response?.headers.get('Vary'), 'X-Forwarded-Prefix, Accept-Language');
      });

      test('should only use the first value of the forwarded prefix in locale redirect location', () async {
        final response =
            await handle('https://example.com', {'Accept-Language': 'it', 'X-Forwarded-Prefix': '/app, /"<other>'});
        expect(response?.status, 302);
        expect(response?.headers.get('Location'), '/app/it');
      });

      test('should completely ignore proxy headers if not allowed', () async {
        final strictEngine = AngularAppEngine(const AngularAppEngineOptions(trustProxyHeaders: false));
        final warnings = <String>[];
        consoleSink = (level, message) => warnings.add(message);
        try {
          final response = await strictEngine.handle(
              Request('https://example.com', headers: Headers({'Accept-Language': 'it', 'X-Forwarded-Prefix': '/app'})));
          // The prefix is ignored.
          expect(response?.status, 302);
          expect(response?.headers.get('Location'), '/it');
        } finally {
          consoleSink = defaultSink;
        }
      });

      test('should return null for requests to file-like resources in a locale', () async {
        expect(await handle('https://example.com/it/logo.png'), isNull);
      });
    });
  });

  group('Localized app with single locale', () {
    setUpAll(() {
      setAngularAppEngineManifest(AngularAppEngineManifest(
        allowedHosts: ['example.com'],
        entryPoints: {'it': createEntryPoint('it')},
        supportedLocales: {'it': 'it'},
        basePath: '/',
      ));
      appEngine = AngularAppEngine();
    });

    group('handle', () {
      test('should return null for requests to unknown pages', () async {
        expect(await handle('https://example.com/unknown/page'), isNull);
      });

      test('should return a rendered page with correct locale', () async {
        final response = await handle('https://example.com/it/ssr');
        expect(await response?.text(), contains('SSR works IT'));
      });

      test('should correctly render the content when the URL ends with "index.html" with correct locale', () async {
        final response = await handle('https://example.com/it/ssr/index.html');
        expect(await response?.text(), contains('SSR works IT'));
        expect(response?.headers.get('Content-Language'), 'it');
      });

      test('should return a serve prerendered page with correct locale', () async {
        final response = await handle('https://example.com/it/ssg');
        expect(await response?.text(), contains('SSG works IT'));
        expect(response?.headers.get('Content-Language'), 'it');
      });

      test('should correctly serve the prerendered content when the URL ends with "index.html" with correct locale',
          () async {
        final response = await handle('https://example.com/it/ssg/index.html');
        expect(await response?.text(), contains('SSG works IT'));
      });

      test('should return null for requests to unknown pages in a locale', () async {
        expect(await handle('https://example.com/it/unknown/page'), isNull);
      });

      test('should return null for requests to file-like resources in a locale', () async {
        expect(await handle('https://example.com/it/logo.png'), isNull);
      });
    });
  });

  group('Non-localized app', () {
    setUpAll(() {
      setAngularAppEngineManifest(AngularAppEngineManifest(
        allowedHosts: ['example.com'],
        entryPoints: {'': createSingleEntryPoint(HomeComponentNgDef)},
        basePath: '/',
        supportedLocales: {'en-US': ''},
      ));
      appEngine = AngularAppEngine();
    });

    test('should return null for requests to file-like resources', () async {
      expect(await handle('https://example.com/logo.png'), isNull);
    });

    test('should return null for requests to unknown pages', () async {
      expect(await handle('https://example.com/unknown/page'), isNull);
    });

    test('should return a rendered page for known paths', () async {
      final response = await handle('https://example.com/home');
      expect(await response?.text(), contains('Home works'));
    });

    test('should correctly render the content when the URL ends with "index.html"', () async {
      final response = await handle('https://example.com/home/index.html');
      expect(await response?.text(), contains('Home works'));
    });
  });

  group('Invalid host headers', () {
    setUpAll(() {
      setAngularAppEngineManifest(AngularAppEngineManifest(
        allowedHosts: ['example.com'],
        entryPoints: {'': createSingleEntryPoint(TestHomeComponentNgDef)},
        basePath: '/',
        supportedLocales: {'en-US': ''},
      ));
      appEngine = AngularAppEngine(const AngularAppEngineOptions(trustProxyHeaders: true));
    });

    setUp(() {
      errors.clear();
      consoleSink = (level, message) {
        if (level == 'error') errors.add(message);
      };
    });
    tearDown(() => consoleSink = defaultSink);

    Future<void> expectBadRequest(Response? response, String message) async {
      expect(response, isNotNull);
      expect(response!.status, 400);
      expect(await response.text(), contains(message));
      expect(errors, contains(contains(message)));
    }

    test('should return 400 when disallowed host', () async {
      await expectBadRequest(await handle('https://evil.com'), 'URL with hostname "evil.com" is not allowed.');
    });

    test('should return 400 when disallowed host header', () async {
      await expectBadRequest(await handle('https://example.com/home', {'host': 'evil.com'}),
          'Header "host" with value "evil.com" is not allowed.');
    });

    test('should return 400 when disallowed x-forwarded-host header', () async {
      await expectBadRequest(await handle('https://example.com/home', {'x-forwarded-host': 'evil.com'}),
          'Header "x-forwarded-host" with value "evil.com" is not allowed.');
    });

    test('should return 400 when host with path separator', () async {
      await expectBadRequest(await handle('https://example.com/home', {'host': 'example.com/evil'}),
          'Header "host" with value "example.com/evil" contains characters that are not allowed.');
    });
  });

  group('Disable host check', () {
    setUpAll(() {
      setAngularAppEngineManifest(AngularAppEngineManifest(
        allowedHosts: ['example.com'],
        entryPoints: {'': createSingleEntryPoint(TestHomeComponentNgDef)},
        basePath: '/',
        supportedLocales: {'en-US': ''},
      ));
      appEngine = AngularAppEngine();
      AngularAppEngine.disableAllowedHostsCheck = true;
    });
    tearDownAll(() => AngularAppEngine.disableAllowedHostsCheck = false);

    setUp(() {
      errors.clear();
      consoleSink = (level, message) {
        if (level == 'error') errors.add(message);
      };
    });
    tearDown(() => consoleSink = defaultSink);

    test('should allow requests to disallowed hosts', () async {
      final response = await handle('https://evil.com/home');
      expect(response?.status, 200);
      expect(await response?.text(), contains('Home works'));
      expect(errors, isEmpty);
    });

    test('should allow requests with disallowed host header', () async {
      final response = await handle('https://example.com/home', {'host': 'evil.com'});
      expect(response?.status, 200);
      expect(await response?.text(), contains('Home works'));
      expect(errors, isEmpty);
    });
  });
}
