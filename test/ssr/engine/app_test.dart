// Port of angular-cli/packages/angular/ssr/test/app_spec.ts (22.3.0): the
// server application of a locale (AngularServerApp).
//
// Jasmine spies on `PlatformRef.destroy` and `removeEventListener` become
// checks of `PlatformRef.destroyed` (the platform is captured from the
// route `page-slow`) and of `AbortSignal.listenerCount`.
library;

import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/common/location/location_strategy.dart' show APP_BASE_HREF;
import 'package:ngx_next/src/router/router_library.dart' hide AbortController, AbortError, AbortSignal;
import 'package:ngx_next/src/ssr/app.dart';
import 'package:ngx_next/src/ssr/engine_support.dart';
import 'package:ngx_next/src/ssr/fetch.dart';
import 'package:ngx_next/src/ssr/route_config.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';
import 'testing_utils.dart';

Object _queryParamAdderGuard(ActivatedRouteSnapshot route, RouterStateSnapshot state) {
  final urlTree = inject<Router>(Router).parseUrl(state.url);
  if (urlTree.queryParamMap.has('filter')) return true;
  urlTree.queryParams = {'filter': 'test'};
  return urlTree;
}

Matcher _abortedRequest(String url) => isA<AbortError>()
    .having((e) => e.name, 'name', 'AbortError')
    .having((e) => e.message, 'message', contains('Request for: $url was aborted'));

const _hash = 'f799132d0a09e0fef93c68a12e443527700eb59e6f67fcb7854c3a60ff082fde';

late AngularServerApp app;

void setupManifest() {
  setAngularAppTestingManifest(
    [
      Route(path: 'home', component: HomeComponentNgDef),
      Route(path: 'home-csr', component: HomeComponentNgDef),
      Route(path: 'home-ssg', component: HomeComponentNgDef),
      Route(path: 'home-ssg-non-ascii/دليل', component: HomeComponentNgDef),
      Route(path: 'page-with-headers', component: HomeComponentNgDef),
      Route(path: 'page-with-status', component: HomeComponentNgDef),
      Route(path: 'page-destroy-app', component: HomeComponentNgDef, data: {'destroyApp': true}),
      Route(path: 'page-slow', component: HomeComponentNgDef, data: {'slow': true}),
      Route(path: 'redirect', redirectTo: 'home'),
      Route(path: 'redirect-via-navigate', component: RedirectComponentNgDef),
      Route(path: 'redirect-via-guard', canActivate: [_queryParamAdderGuard], component: HomeComponentNgDef),
      Route(path: 'redirect/relative', redirectTo: 'home'),
      Route(path: 'redirect/:param/relative', redirectTo: 'home'),
      Route(path: 'redirect/absolute', redirectTo: '/home'),
      Route(path: 'redirect-with-query', redirectTo: 'home?param=value'),
      Route(path: 'redirect-nested/:param', children: [Route(path: 'old', redirectTo: 'new')]),
      Route(path: 'redirect-param/:a/:b', redirectTo: '/home/:b/:a'),
      Route(path: 'redirect-param-relative/:id', redirectTo: 'target/:id'),
      Route(path: 'redirect-query-placeholder', redirectTo: '/home?q=:term&id=:missing&static=value'),
      Route(path: 'redirect-query-trailing-slash', redirectTo: '/home?next=/a/'),
      Route(path: 'redirect-fragment-trailing-slash', redirectTo: '/home#section/'),
      Route(path: 'redirect-to-function', redirectTo: (PartialMatchRouteSnapshot _) => 'home', pathMatch: PathMatch.full),
    ],
    [
      ServerRoute(path: 'home-csr', renderMode: RenderMode.client),
      ServerRoute(path: 'home-ssg', renderMode: RenderMode.prerender, headers: {'X-Some-Header': 'value'}),
      ServerRoute(path: 'home-ssg-non-ascii/دليل', renderMode: RenderMode.prerender),
      ServerRoute(path: 'page-with-status', renderMode: RenderMode.server, status: 201),
      ServerRoute(
          path: 'page-with-headers',
          renderMode: RenderMode.server,
          headers: {'Cache-Control': 'no-cache', 'X-Some-Header': 'value'}),
      ServerRoute(path: '**', renderMode: RenderMode.server),
    ],
    additionalServerAssets: {
      'home-ssg/index.html': ServerAsset(
        text: () async => '''<html>
              <head>
                <title>SSG home page</title>
                <base href="/" />
              </head>
              <body>
                <app-root>Home SSG works</app-root>
              </body>
            </html>
          ''',
        size: 28,
        hash: _hash,
      ),
      'home-ssg-non-ascii/دليل/index.html': ServerAsset(
        text: () async => '''<html>
              <head>
                <title>SSG non-ascii page</title>
                <base href="/" />
              </head>
              <body>
                <app-root>Home SSG non-ascii works</app-root>
              </body>
            </html>
          ''',
        size: 38,
        hash: 'a1b2c3d4e5f6',
      ),
    },
    extraProviders: [
      FactoryProvider(APP_BASE_HREF, () => inject<Request?>(REQUEST, optional: true)?.headers.get('X-Forwarded-Prefix')),
    ],
  );
  app = AngularServerApp();
}

/// Lets the macrotasks scheduled by the render (the platform destruction)
/// run.
Future<void> _macrotask() => Future<void>.delayed(Duration.zero);

void main() {
  setUpAll(setupManifest);

  group('handle', () {
    test('should return null for well-known non-angular URLs', () async {
      final response = await app.handle(Request('http://localhost/.well-known/appspecific/com.chrome.devtools.json'));
      expect(response, isNull);
    });

    group('CSR and SSG pages', () {
      test('should correctly render the content for the requested page', () async {
        final response = await app.handle(Request('http://localhost/home'));
        expect(await response?.text(), contains('Home works'));
      });

      test("should correctly render the content when the URL ends with 'index.html'", () async {
        final response = await app.handle(Request('http://localhost/home/index.html'));
        expect(await response?.text(), contains('Home works'));
      });

      Future<void> expectRedirect(String url, String location, [int status = 302]) async {
        final response = await app.handle(Request(url));
        expect(response?.headers.get('location'), location);
        expect(response?.status, status);
      }

      test('should correctly handle top level redirects', () async {
        await expectRedirect('http://localhost/redirect', '/home');
      });

      test('should correctly handle relative redirects on multi-segment routes', () async {
        await expectRedirect('http://localhost/redirect/relative', '/home');
      });

      test('should correctly handle relative redirects on multi-segment routes with parameter', () async {
        await expectRedirect('http://localhost/redirect/param/relative', '/home');
      });

      test('should correctly handle relative redirects of parameterized parent routes', () async {
        await expectRedirect('http://localhost/redirect-nested/x/old', '/redirect-nested/x/new');
      });

      test('should correctly handle absolute redirects on multi-segment routes', () async {
        await expectRedirect('http://localhost/redirect/absolute', '/home');
      });

      test('should preserve query parameters on relative redirects', () async {
        await expectRedirect('http://localhost/redirect?filter=test', '/home?filter=test');
      });

      test('should ignore query parameters of relative redirect targets', () async {
        await expectRedirect('http://localhost/redirect-with-query?filter=test', '/home?filter=test');
      });

      test('should not preserve query parameters on absolute redirects', () async {
        await expectRedirect('http://localhost/redirect/absolute?filter=test', '/home');
      });

      test('should resolve route parameters in absolute redirect targets', () async {
        await expectRedirect('http://localhost/redirect-param/x/y', '/home/y/x');
      });

      test('should resolve route parameters in relative redirect targets', () async {
        await expectRedirect('http://localhost/redirect-param-relative/7?filter=test', '/target/7?filter=test');
      });

      test('should resolve query parameters in absolute redirect targets', () async {
        await expectRedirect('http://localhost/redirect-query-placeholder?term=cats&term=dogs',
            '/home?q=cats&q=dogs&id=undefined&static=value');
      });

      test('should preserve trailing slashes in query parameters and fragments of redirect targets', () async {
        await expectRedirect('http://localhost/redirect-query-trailing-slash', '/home?next=/a/');
        await expectRedirect('http://localhost/redirect-fragment-trailing-slash', '/home#section/');
      });

      test('should handle request abortion gracefully', () async {
        final controller = AbortController();
        final request = Request('http://localhost/home', signal: controller.signal);
        // The abortion of the request, in the next microtask.
        scheduleMicrotask(controller.abort);
        await expectLater(app.handle(request), throwsA(_abortedRequest('http://localhost/home')));
      });

      test('should destroy the platform and stop rendering when an in-flight request is aborted', () async {
        final taskReady = Completer<void>();
        var appDestroyed = false;
        PlatformRef? platform;
        slowRouteHook = () {
          platform = inject<PlatformRef>(PlatformRef);
          final removeTask = inject<PendingTasks>(PendingTasks).add();
          inject<DestroyRef>(DestroyRef).onDestroy(() {
            appDestroyed = true;
            removeTask();
          });
          taskReady.complete();
        };
        try {
          final controller = AbortController();
          final request = Request('http://localhost/page-slow', signal: controller.signal);
          final handleFuture = app.handle(request);
          // The component is instantiated and holds a pending task.
          await taskReady.future;
          expect(appDestroyed, isFalse);
          // The abort while `whenStable()` is pending.
          controller.abort();
          await expectLater(handleFuture, throwsA(_abortedRequest('http://localhost/page-slow')));
          // The platform is destroyed in a macrotask.
          await _macrotask();
          expect(platform!.destroyed, isTrue);
          expect(appDestroyed, isTrue);
        } finally {
          slowRouteHook = null;
        }
      });

      test('should not bootstrap the platform if the request signal is already aborted', () async {
        // The router is warmed up: route extraction does not bootstrap here.
        final warmupResponse = await app.handle(Request('http://localhost/home'));
        await warmupResponse?.text();
        await _macrotask();

        var bootstrapped = false;
        slowRouteHook = () => bootstrapped = true;
        try {
          final controller = AbortController()..abort();
          final request = Request('http://localhost/page-slow', signal: controller.signal);
          await expectLater(app.handle(request), throwsA(isA<AbortError>()));
          await _macrotask();
          expect(bootstrapped, isFalse);
        } finally {
          slowRouteHook = null;
        }
      });

      test('should clean up the abort event listener on request.signal after rendering completes', () async {
        final controller = AbortController();
        final request = Request('http://localhost/home', signal: controller.signal);
        final response = await app.handle(request);
        expect(await response?.text(), contains('Home works'));
        await _macrotask();
        expect(request.signal.listenerCount, 0);
      });

      test(
          'should reject reading response body if request is aborted after handle() resolves but before rendering '
          'completes', () async {
        final controller = AbortController();
        final response = await app.handle(Request('http://localhost/home', signal: controller.signal));
        expect(response, isNotNull);
        controller.abort();
        await expectLater(response!.text(), throwsA(_abortedRequest('http://localhost/home')));
        await _macrotask();
      });

      test('should return configured headers for pages with specific header settings', () async {
        final response = await app.handle(Request('http://localhost/page-with-headers'));
        expect(response?.headers.toMap(), {
          'cache-control': 'no-cache',
          'x-some-header': 'value',
          'content-type': 'text/html;charset=UTF-8',
        });
      });

      test('should return only default headers for pages without specific header configurations', () async {
        final response = await app.handle(Request('http://localhost/home'));
        expect(response?.headers.toMap(), {'content-type': 'text/html;charset=UTF-8'});
      });

      test('should return the configured status for pages with specific status settings', () async {
        final response = await app.handle(Request('http://localhost/page-with-status'));
        expect(response?.status, 201);
      });

      test('should not throw an error when app destroys itself', () async {
        final response = await app.handle(Request('http://localhost/page-destroy-app'));
        // Nothing to render: the application destroyed itself.
        expect(response, isNull);
      });

      test('should return static `index.csr.html` for routes with CSR rendering mode', () async {
        final response = await app.handle(Request('http://localhost/home-csr'));
        final content = await response?.text();
        expect(content, contains('<title>CSR page</title>'));
        expect(content, isNot(contains('ng-server-context')));
      });

      test('should include `ng-server-context="ssr"` for SSR rendering mode', () async {
        final response = await app.handle(Request('http://localhost/home'));
        expect(await response?.text(), contains('ng-server-context="ssr"'));
      });
    });

    group('SSG pages', () {
      tearDown(setupManifest);

      test('should correctly serve the content for the requested prerendered page', () async {
        final response = await app.handle(Request('http://localhost/home-ssg'));
        expect(await response?.text(), contains('Home SSG works'));
      });

      test('should return null if the requested prerendered page is accessed with a non-GET and non-HEAD method',
          () async {
        final responseHead = await app.handle(Request('http://localhost/home-ssg', method: 'HEAD'));
        expect(await responseHead?.text(), contains('Home SSG works'));
        final responsePost = await app.handle(Request('http://localhost/home-ssg', method: 'POST'));
        expect(responsePost, isNull);
      });

      test(
          "should correctly serve the content for the requested prerendered page when the URL ends with "
          "'index.html'", () async {
        final response = await app.handle(Request('http://localhost/home-ssg/index.html'));
        expect(await response?.text(), contains('Home SSG works'));
      });

      test('should correctly serve prerendered page with non-ASCII path', () async {
        final response = await app.handle(Request('http://localhost/home-ssg-non-ascii/%D8%AF%D9%84%D9%8A%D9%84'));
        expect(await response?.text(), contains('Home SSG non-ascii works'));
      });

      test("should correctly serve prerendered page with non-ASCII path when the URL ends with 'index.html'",
          () async {
        final response =
            await app.handle(Request('http://localhost/home-ssg-non-ascii/%D8%AF%D9%84%D9%8A%D9%84/index.html'));
        expect(await response?.text(), contains('Home SSG non-ascii works'));
      });

      test('should correctly serve prerendered page when requested with decoded non-ASCII characters', () async {
        final response = await app.handle(Request('http://localhost/home-ssg-non-ascii/دليل'));
        expect(await response?.text(), contains('Home SSG non-ascii works'));
      });

      test('should correctly serve prerendered page with non-ASCII path when baseHref is configured', () async {
        setAngularAppTestingManifest(
          [Route(path: 'home-ssg-non-ascii/دليل', component: HomeComponentNgDef)],
          [ServerRoute(path: 'home-ssg-non-ascii/دليل', renderMode: RenderMode.prerender)],
          baseHref: '/ar/',
          additionalServerAssets: {
            'home-ssg-non-ascii/دليل/index.html': ServerAsset(
                text: () async => '<html><body>SSG with baseHref works</body></html>', size: 47, hash: '123456'),
          },
        );
        final customApp = AngularServerApp();
        final response =
            await customApp.handle(Request('http://localhost/ar/home-ssg-non-ascii/%D8%AF%D9%84%D9%8A%D9%84'));
        expect(await response?.text(), contains('SSG with baseHref works'));
      });

      test('should correctly serve prerendered page when baseHref contains non-ASCII characters', () async {
        setAngularAppTestingManifest(
          [Route(path: 'page', component: HomeComponentNgDef)],
          [ServerRoute(path: 'page', renderMode: RenderMode.prerender)],
          baseHref: '/دليل/',
          additionalServerAssets: {
            'page/index.html': ServerAsset(
                text: () async => '<html><body>SSG with non-ASCII baseHref works</body></html>',
                size: 57,
                hash: 'abcdef'),
          },
        );
        final customApp = AngularServerApp();
        final response = await customApp.handle(Request('http://localhost/%D8%AF%D9%84%D9%8A%D9%84/page'));
        expect(await response?.text(), contains('SSG with non-ASCII baseHref works'));
      });

      test('should return configured headers for pages with specific header settings', () async {
        final response = await app.handle(Request('http://localhost/home-ssg'));
        expect(response?.headers.toMap(), {
          'etag': '"$_hash"',
          'content-length': '28',
          'x-some-header': 'value',
          'content-type': 'text/html;charset=UTF-8',
        });
      });

      test('should return 304 Not Modified when ETag matches', () async {
        const url = 'http://localhost/home-ssg';
        final initialResponse = await app.handle(Request(url));
        final etag = initialResponse?.headers.get('etag');
        expect(etag, isNotNull);
        final conditionalResponse = await app.handle(Request(url, headers: Headers({'If-None-Match': etag!})));
        expect(conditionalResponse?.status, 304);
        expect(await conditionalResponse?.text(), '');
      });

      test('should return null for a non-prerendered page', () async {
        final response = await app.handle(Request('http://localhost/unknown'));
        expect(response, isNull);
      });
    });

    group('SSR pages', () {
      test('returns a 302 status and redirects to the correct location when `redirectTo` is a function', () async {
        final response = await app.handle(Request('http://localhost/redirect-to-function'));
        expect(response?.headers.get('location'), '/home');
        expect(response?.status, 302);
      });

      test('returns a 302 status and redirects to the correct location when `router.navigate` is used', () async {
        final response = await app.handle(Request('http://localhost/redirect-via-navigate'));
        expect(response?.headers.get('location'), '/redirect-via-navigate?filter=test');
        expect(response?.status, 308);
        expect(response?.headers.get('X-Redirect-Header'), 'custom-value');
      });

      test('returns a 302 status and redirects to the correct location when `urlTree` is updated in a guard',
          () async {
        final response = await app.handle(Request('http://localhost/redirect-via-guard'));
        expect(response?.headers.get('location'), '/redirect-via-guard?filter=test');
        expect(response?.status, 302);
      });

      test('should work with complex and encoded URLs', () async {
        const urls = [
          'http://localhost/home?email=xyz%40xyz.com',
          'http://localhost/home?empty',
          'http://localhost/home?scope=email+profile',
          'http://localhost/home?bbb=1&aaa=2&bbb=3',
        ];
        for (final url in urls) {
          final response = await app.handle(Request(url));
          expect(response?.status, 200, reason: 'url: $url');
          expect(await response?.text(), contains('Home works'), reason: 'url: $url');
        }
      });

      test('should work with decoded characters', () async {
        final response = await app.handle(Request('http://localhost/home?email=xyz@xyz.com'));
        expect(response?.status, 200);
        expect(await response?.text(), contains('Home works'));
      });

      test('should destroy the platform when the response stream is cancelled', () async {
        PlatformRef? platform;
        slowRouteHook = () => platform = inject<PlatformRef>(PlatformRef);
        try {
          final response = await app.handle(Request('http://localhost/page-slow'));
          final body = response?.body;
          expect(body, isA<Stream<List<int>>>());
          await body!.listen(null).cancel();
          // The destruction is asynchronous.
          await _macrotask();
          expect(platform!.destroyed, isTrue);
        } finally {
          slowRouteHook = null;
        }
      });

      group('APP_BASE_HREF / X-Forwarded-Prefix', () {
        Headers headers() => Headers({'X-Forwarded-Prefix': '/base/'});

        test('should return a rendered page for known paths', () async {
          final response = await app.handle(Request('https://example.com/home', headers: headers()));
          expect(await response?.text(), contains('Home works'));
        });

        test('returns a 302 status and redirects to the correct location when `redirectTo` is a function', () async {
          final response = await app.handle(Request('http://localhost/redirect-to-function', headers: headers()));
          expect(response?.headers.get('location'), '/base/home');
          expect(response?.status, 302);
        });

        test('returns a 302 status and redirects to the correct location when `redirectTo` is a string', () async {
          final response = await app.handle(Request('http://localhost/redirect', headers: headers()));
          expect(response?.headers.get('location'), '/base/home');
          expect(response?.status, 302);
        });

        test('returns a 302 status and keeps the query string for relative redirects', () async {
          final response = await app.handle(Request('http://localhost/redirect?filter=test', headers: headers()));
          expect(response?.headers.get('location'), '/base/home?filter=test');
          expect(response?.status, 302);
        });

        test('should only use the first value of the "X-Forwarded-Prefix" header in redirects', () async {
          final response = await app.handle(
              Request('http://localhost/redirect', headers: Headers({'X-Forwarded-Prefix': '/base, /"<other>'})));
          expect(response?.headers.get('location'), '/base/home');
          expect(response?.status, 302);
        });
      });

      group('Critical CSS inlining', () {
        tearDown(setupManifest);

        final indexWithStylesheet = {
          'index.server.html': ServerAsset(
            size: 100,
            hash: '123',
            text: () async =>
                '<html><head><link rel="stylesheet" href="styles.css"></head><body><app-root></app-root></body></html>',
          ),
        };

        test('should inline critical CSS when inlineCriticalCss is provided', () async {
          setAngularAppTestingManifest(
            [Route(path: 'home', component: HomeComponentNgDef)],
            [ServerRoute(path: 'home', renderMode: RenderMode.server)],
            additionalServerAssets: indexWithStylesheet,
            inlineCriticalCss: {'styles.css': 'app-home{color:blue}'},
          );
          final customApp = AngularServerApp();
          final response = await customApp.handle(Request('http://localhost/home'));
          final html = await response?.text();
          expect(html, contains('<style>app-home{color:blue}</style>'));
          expect(html, contains('data-beasties-media="all"'));
          expect(html, contains("document.querySelectorAll('link[data-beasties-media]')"));
        });

        test('should apply CSP nonce to inlined style and script tags when nonce is configured', () async {
          setAngularAppTestingManifest(
            [Route(path: 'home', component: HomeComponentNgDef)],
            [ServerRoute(path: 'home', renderMode: RenderMode.server)],
            additionalServerAssets: indexWithStylesheet,
            inlineCriticalCss: {'styles.css': 'app-home{color:blue}'},
            nonce: '{% nonce %}',
          );
          final customApp = AngularServerApp();
          final response = await customApp.handle(Request('http://localhost/home'));
          final html = await response?.text();
          expect(html, contains('<style nonce="{% nonce %}">app-home{color:blue}</style>'));
          expect(html, contains('<script nonce="{% nonce %}">document.querySelectorAll'));
        });
      });
    });
  });
}
