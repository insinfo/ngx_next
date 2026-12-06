// Server-side rendering of routed applications: `renderApplication` waits
// for the initial navigation (guards, resolvers, lazy loading) and the
// routing result (redirects) is observable before serialization.
@TestOn('vm')
library;

import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/platform/server/render.dart';
import 'package:ngx_next/src/router/router_library.dart';
import 'package:test/test.dart';

import 'helpers.dart';

const shell = '<html><head><title>Shell</title></head><body><app-root></app-root></body></html>';

final appRoot = cmp('app-root', ['[', const OutletPart(), ']']);

final routes = <Route>[
  Route(path: '', component: cmp('home-cmp', ['home'])),
  Route(path: 'old', redirectTo: '/new'),
  Route(path: 'new', title: 'New page', component: cmp('new-cmp', ['new'])),
  Route(
      path: 'slow',
      resolve: {'v': (r, s) => later('resolved', 20)},
      component: cmp('slow-cmp', [Txt((c) => 'slow ${c.route!.snapshot.data['v']}')])),
  Route(
      path: 'guarded',
      canActivate: [(r, s) => later(inject<Router>(Router).parseUrl('/new'), 10)],
      component: cmp('guarded-cmp', ['guarded'])),
  Route(
      path: 'lazy',
      loadChildren: () async {
        await delay(5);
        return [
          Route(
              path: ':id',
              loadComponent: () async {
                await delay(5);
                return cmp('lazy-cmp', [Txt((c) => 'lazy ${c.route!.snapshot.params['id']}')]);
              }),
        ];
      }),
  Route(path: '**', component: cmp('not-found', ['404'])),
];

Future<(String, ServerRoutingResult?)> render(String url,
    {List<RouterFeature> features = const [], List<String>? allowedHosts}) async {
  ServerRoutingResult? result;
  final html = await renderApplication(appRoot,
      document: shell,
      url: url,
      allowedHosts: allowedHosts,
      providers: [
        provideRouter(routes, [...features, withServerRoutingResult((r) => result = r)]),
      ]);
  return (html, result);
}

String bodyOf(String html) {
  final start = html.indexOf('<app-root');
  final end = html.indexOf('</app-root>');
  return html.substring(start, end + '</app-root>'.length).replaceAll('<!---->', '');
}

void main() {
  setUp(TCmp.log.clear);

  test('renders the routed component of the requested url', () async {
    final (html, result) = await render('/');
    expect(bodyOf(html), contains('<home-cmp>home</home-cmp>'));
    expect(result!.isRedirect, isFalse);
    expect(result.requestedUrl, '/');
    expect(result.finalUrl, '/');
  });

  test('awaits asynchronous resolvers', () async {
    final (html, _) = await render('/slow');
    expect(bodyOf(html), contains('<slow-cmp>slow resolved</slow-cmp>'));
  });

  test('awaits lazy loaded children and components', () async {
    final (html, _) = await render('/lazy/7');
    expect(bodyOf(html), contains('<lazy-cmp>lazy 7</lazy-cmp>'));
  });

  test('redirectTo is reported as a redirect and renders the target', () async {
    final (html, result) = await render('/old');
    expect(bodyOf(html), contains('<new-cmp>new</new-cmp>'));
    expect(result!.isRedirect, isTrue);
    expect(result.requestedUrl, '/old');
    expect(result.finalUrl, '/new');
    expect(html, contains('<title>New page</title>'));
  });

  test('guard redirects are reported as redirects', () async {
    final (html, result) = await render('/guarded?x=1');
    expect(bodyOf(html), contains('<new-cmp>new</new-cmp>'));
    expect(result!.isRedirect, isTrue);
    expect(result.requestedUrl, '/guarded?x=1');
    expect(result.finalUrl, '/new');
  });

  test('unknown urls render the wildcard route', () async {
    final (html, result) = await render('/does/not/exist');
    expect(bodyOf(html), contains('<not-found>404</not-found>'));
    expect(result!.isRedirect, isFalse);
  });

  test('query params and fragments are kept in the final url', () async {
    final (_, result) = await render('/new?a=1#top');
    expect(result!.finalUrl, '/new?a=1#top');
    expect(result.isRedirect, isFalse);
  });

  test('withEnabledBlockingInitialNavigation renders the routed component', () async {
    final (html, result) = await render('/old', features: [withEnabledBlockingInitialNavigation()]);
    expect(bodyOf(html), contains('<new-cmp>new</new-cmp>'));
    expect(result!.finalUrl, '/new');
  });

  test('absolute request urls (as SSR servers pass them) render the routed component', () async {
    // The router commits the navigation with a path: it must stay in the
    // request's origin. Found by the e2e router app.
    final (html, result) =
        await render('http://127.0.0.1:4200/old?x=1', allowedHosts: ['127.0.0.1']).timeout(const Duration(seconds: 5));
    expect(bodyOf(html), contains('<new-cmp>new</new-cmp>'));
    expect(result!.finalUrl, '/new');
  });

  test('a failing initial navigation does not hang the render', () async {
    final html = await renderApplication(appRoot,
        document: shell,
        url: '/boom',
        providers: [
          provideRouter([
            Route(path: 'boom', canActivate: [(r, s) => throw StateError('guard failed')], component: cmp('boom-cmp', ['boom'])),
          ]),
        ]).timeout(const Duration(seconds: 5));
    expect(bodyOf(html), isNot(contains('boom-cmp')));
  });
}
