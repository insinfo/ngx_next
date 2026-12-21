// The prerendering of the application output (lib/src/ssr/prerender.dart,
// port of the CLI's prerender.ts and utils.ts).
library;

import 'package:ngx_next/src/core/di/injector.dart' show inject;
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/platform/server/render.dart' show provideServerRendering;
import 'package:ngx_next/src/router/router_library.dart';
import 'package:ngx_next/src/ssr/prerender.dart';
import 'package:ngx_next/src/ssr/route_config.dart';
import 'package:ngx_next/src/ssr/server_application.dart';
import 'package:test/test.dart';

class Page {}

final class _PageView extends ComponentView<Page> {
  _PageView(super.ref);

  @override
  void createView() {
    renderer.appendChild(hostElement, renderer.createText('page'));
  }
}

const page = ComponentDef<Page>(type: Page, selector: 'app-root', factory: Page.new, template: _PageView.new);

class Broken {
  Broken() {
    throw StateError('boom');
  }
}

const broken = ComponentDef<Broken>(type: Broken, selector: 'app-root', factory: Broken.new, template: _BrokenView.new);

final class _BrokenView extends ComponentView<Broken> {
  _BrokenView(super.ref);
  @override
  void createView() {}
}

Object _loginGuard(ActivatedRouteSnapshot route, RouterStateSnapshot state) =>
    inject<Router>(Router).parseUrl('/login?returnUrl=%2Fadmin');

const document = '<!DOCTYPE html><html><head><base href="/"></head><body><app-root></app-root></body></html>';

final routes = [
  Route(path: '', component: page),
  Route(path: 'login', component: page),
  Route(path: 'admin', component: page, canActivate: [_loginGuard]),
  Route(path: 'old', redirectTo: 'login'),
  Route(path: 'user/:id', component: page),
  Route(path: '**', component: page),
];

void main() {
  test('getRouteOutPath and getRouteWithoutBaseHref, as in the CLI', () {
    expect(getRouteOutPath('/', '/', 'directory'), 'index.html');
    expect(getRouteOutPath('/foo', '/', 'directory'), 'foo/index.html');
    expect(getRouteOutPath('/foo/bar', '/', 'file'), 'foo/bar.html');
    expect(getRouteOutPath('/', '/', 'file'), 'index.html');
    expect(getRouteOutPath('/app/foo', '/app/', 'directory'), 'foo/index.html');
    expect(getRouteOutPath('/app', '/app/', 'directory'), 'index.html');
    expect(getRouteWithoutBaseHref('/other/foo', '/app/'), '/other/foo');
  });

  test('generateRedirectStaticPage escapes the URL', () {
    final html = generateRedirectStaticPage('/login?a=1&b="2"');
    expect(html, contains('<meta http-equiv="refresh" content="0; url=/login?a=1&amp;b=&quot;2&quot;">'));
    expect(html, contains('<pre>Redirecting to <a href="/login?a=1&amp;b=&quot;2&quot;">'));
    expect(html, startsWith('<!DOCTYPE html>\n<html>'));
  });

  test('prerender (no outputMode): the routes without parameters, not the redirects', () async {
    final result = await prerenderPages(
        ServerApplication(page, providers: [provideRouter(routes)]), PrerenderRequest(document: document));
    expect(result.errors, isEmpty);
    expect(result.output.keys, unorderedEquals(['index.html', 'login/index.html', 'admin/index.html']));
    expect(result.output['index.html']!.content, contains('<app-root ng-server-context="ssg">page</app-root>'));
    // The guard redirected the request: a redirect page, as the CLI's server app answers with a Location.
    expect(result.output['admin/index.html']!.content, contains('url=/login?returnUrl=%2Fadmin'));
    expect(result.prerenderedRoutes.keys, unorderedEquals(['/', '/login', '/admin']));
  });

  test('outputMode static: server routes, redirect pages, headers, format', () async {
    final application = ServerApplication(page, providers: [
      provideRouter(routes),
      provideServerRendering(features: [
        withRoutes([
          const ServerRoute(path: '', renderMode: RenderMode.client),
          const ServerRoute(path: 'login', renderMode: RenderMode.prerender, headers: {'X-Page': 'login'}),
          const ServerRoute(path: 'user/:id', renderMode: RenderMode.prerender, getPrerenderParams: _users),
          const ServerRoute(path: '**', renderMode: RenderMode.prerender),
        ]),
      ]),
    ]);
    final result =
        await prerenderPages(application, PrerenderRequest(document: document, outputMode: 'static', format: 'file'));
    expect(result.errors, isEmpty);
    expect(result.output.keys,
        unorderedEquals(['login.html', 'admin.html', 'old.html', 'user/1.html', 'user/2.html']));
    expect(result.output['old.html']!.content, contains('url=/login"'));
    expect(result.prerenderedRoutes['/login'], {
      'headers': {'X-Page': 'login'}
    });
    expect(result.prerenderedRoutes.keys, isNot(contains('/')));
  });

  test('outputMode static: RenderMode.server is an error', () async {
    final application = ServerApplication(page, providers: [
      provideRouter([Route(path: 'a', component: page)]),
      provideServerRendering(features: [
        withRoutes([const ServerRoute(path: '**', renderMode: RenderMode.server)])
      ]),
    ]);
    final result = await prerenderPages(application, PrerenderRequest(document: document, outputMode: 'static'));
    expect(result.errors,
        ["Route '/a' is configured with server render mode, but the build 'outputMode' is set to 'static'."]);
    expect(result.output, isEmpty);
  });

  test('routesFile without discoverRoutes, under a base href; the application shell', () async {
    final application = ServerApplication(page, providers: [
      provideRouter([...routes, Route(path: 'shell', component: page)])
    ]);
    final result = await prerenderPages(
        application,
        PrerenderRequest(
            document: document.replaceFirst('<base href="/">', '<base href="/app/">'),
            baseHref: '/app/',
            routes: ['login', ' user/7 ', ''],
            appShellRoute: 'shell',
            discoverRoutes: false));
    expect(result.errors, isEmpty);
    expect(result.output.keys, unorderedEquals(['shell/index.html', 'login/index.html', 'user/7/index.html', 'index.html']));
    expect(result.output['shell/index.html']!.appShellRoute, isTrue);
    expect(result.output['login/index.html']!.appShellRoute, isFalse);
  });

  test('a render error is reported for its route', () async {
    final application = ServerApplication(broken, providers: [
      provideRouter([Route(path: 'boom', component: page)])
    ]);
    final result = await prerenderPages(application, PrerenderRequest(document: document));
    expect(result.errors.single, startsWith("An error occurred while prerendering route '/boom'."));
  });
}

Future<List<Map<String, String>>> _users() async => [
      {'id': '1'},
      {'id': '2'},
    ];
