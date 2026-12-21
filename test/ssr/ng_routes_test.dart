// Port of angular-cli/packages/angular/ssr/test/routes/ng-routes_spec.ts
// (22.3.0): the extraction of the routes of an application, with a dummy
// component (the extraction renders nothing).
library;

import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/platform/server/render.dart' show provideServerRendering;
import 'package:ngx_next/src/router/router_library.dart';
import 'package:ngx_next/src/ssr/ng_routes.dart';
import 'package:ngx_next/src/ssr/route_config.dart';
import 'package:ngx_next/src/ssr/server_application.dart';
import 'package:test/test.dart';

class DummyComponent {}

final class _DummyView extends ComponentView<DummyComponent> {
  _DummyView(super.ref);

  @override
  void createView() {
    renderer.appendChild(hostElement, renderer.createText('dummy works'));
  }
}

const dummy = ComponentDef<DummyComponent>(
    type: DummyComponent, selector: 'app-dummy-comp', factory: DummyComponent.new, template: _DummyView.new);

class RootComponent {
  RootComponent() {
    throw StateError('RootComponent should not be bootstrapped.');
  }
}

final class _RootView extends ComponentView<RootComponent> {
  _RootView(super.ref);
  @override
  void createView() {}
}

const root = ComponentDef<RootComponent>(
    type: RootComponent, selector: 'app-root', factory: RootComponent.new, template: _RootView.new);

const server = RenderMode.server;
const client = RenderMode.client;
const prerender = RenderMode.prerender;

Map<String, Object?> r(String route, RenderMode mode, {String? redirectTo, bool? relativeRedirect, int? status}) => {
      if (redirectTo != null) 'redirectTo': redirectTo,
      if (relativeRedirect != null) 'relativeRedirect': relativeRedirect,
      'route': route,
      if (status != null) 'status': status,
      'renderMode': mode.index,
    };

Future<List<Map<String, String>>> Function() params(List<Map<String, String>> values) => () async => values;

UrlMatchResult? _noMatch(List<UrlSegment> segments, UrlSegmentGroup group, Route route) => null;

Future<({List<Map<String, Object?>> tree, List<String> errors})> extract(List<Route> routes, List<ServerRoute> serverRoutes,
    {String baseHref = '/',
    bool invokeGetPrerenderParams = false,
    bool includePrerenderFallbackRoutes = true,
    List<Object>? providers}) async {
  final application = ServerApplication(dummy, providers: [
    ...?providers,
    if (providers == null) provideRouter(routes),
    provideServerRendering(features: [withRoutes(serverRoutes)]),
  ]);
  final result = await extractRoutesAndCreateRouteTree(application,
      document: '<html><head><title>SSR page</title><base href="$baseHref" /></head>'
          '<body><app-root></app-root></body></html>',
      url: Uri.parse('http://localhost'),
      invokeGetPrerenderParams: invokeGetPrerenderParams,
      includePrerenderFallbackRoutes: includePrerenderFallbackRoutes);
  return (tree: result.routeTree.toObject(), errors: result.errors);
}

ServerRoute sr(String path, RenderMode mode,
        {int? status, PrerenderFallback? fallback, Future<List<Map<String, String>>> Function()? getPrerenderParams}) =>
    ServerRoute(path: path, renderMode: mode, status: status, fallback: fallback, getPrerenderParams: getPrerenderParams);

void main() {
  test('should extract routes and create a route tree', () async {
    final x = await extract([
      Route(path: '', component: dummy),
      Route(path: 'home', component: dummy),
      Route(path: 'redirect', redirectTo: 'home'),
      Route(path: 'user/:id', component: dummy),
    ], [
      sr('home', client),
      sr('redirect', server, status: 301),
      sr('**', server),
    ]);
    expect(x.errors, isEmpty);
    expect(x.tree, [
      r('/', server),
      r('/home', client),
      r('/redirect', server, status: 301, redirectTo: '/home', relativeRedirect: true),
      r('/user/*', server),
    ]);
  });

  group('route configuration validation', () {
    test('should error when a redirect uses an invalid status code', () async {
      final x = await extract(
          [Route(path: '', redirectTo: (PartialMatchRouteSnapshot _) => 'home', pathMatch: PathMatch.full)],
          [sr('', server, status: 404)]);
      expect(x.errors.first, contains("The '404' status code is not a valid redirect response code."));
    });

    test("should error when a route starts with a '/'", () async {
      final x = await extract([Route(path: 'home', component: dummy)], [sr('/invalid', client)]);
      expect(x.errors.first, contains("Invalid '/invalid' route configuration: the path cannot start with a slash."));
    });

    test("should error when 'getPrerenderParams' is used with a '*' route", () async {
      final x = await extract([Route(path: 'invalid/:id', component: dummy)],
          [sr('invalid/*', prerender, getPrerenderParams: params([]))]);
      expect(x.errors.first,
          contains("Invalid 'invalid/*' route configuration: 'getPrerenderParams' cannot be used with a '*' route."));
    });

    test("should not error when a catch-all route didn't match any Angular route", () async {
      final x = await extract([Route(path: 'home', component: dummy)], [sr('home', server), sr('**', server)],
          includePrerenderFallbackRoutes: false);
      expect(x.errors, isEmpty);
    });

    test('should error when a route is not defined in the server routing configuration', () async {
      final x = await extract([Route(path: 'home', component: dummy)], [sr('home', server), sr('invalid', server)],
          includePrerenderFallbackRoutes: false);
      expect(x.errors, hasLength(1));
      expect(x.errors.first,
          contains("The 'invalid' server route does not match any routes defined in the Angular routing configuration"));
    });

    test('should error when a server route is not defined in the Angular routing configuration', () async {
      final x = await extract([Route(path: 'home', component: dummy), Route(path: 'invalid', component: dummy)],
          [sr('home', server)],
          includePrerenderFallbackRoutes: false);
      expect(x.errors, hasLength(1));
      expect(x.errors.first,
          contains("The 'invalid' route does not match any route defined in the server routing configuration"));
    });

    test('should error when a route with a matcher when render mode is Prerender.', () async {
      final x = await extract([Route(matcher: _noMatch, component: dummy)], [sr('**', prerender)]);
      expect(
          x.errors.first,
          contains("The route '**' is set for prerendering but has a defined matcher. "
              "Routes with matchers cannot use prerendering. Please specify a different 'renderMode'."));
    });
  });

  group('when `invokeGetPrerenderParams` is true', () {
    final roles = params([
      {'id': 'joe', 'role': 'admin'},
      {'id': 'jane', 'role': 'writer'},
    ]);

    test('should resolve parameterized routes for SSG and add a fallback route if fallback is Server', () async {
      final x = await extract([Route(path: 'user/:id/role/:role', component: dummy)],
          [sr('user/:id/role/:role', prerender, fallback: PrerenderFallback.server, getPrerenderParams: roles)],
          invokeGetPrerenderParams: true);
      expect(x.errors, isEmpty);
      expect(x.tree, [r('/user/joe/role/admin', prerender), r('/user/jane/role/writer', prerender), r('/user/*/role/*', server)]);
    });

    for (final (fallback, expectedFallback) in [
      (PrerenderFallback.client, [r('/user/*/role/*', client)]),
      (PrerenderFallback.none, <Map<String, Object?>>[]),
    ]) {
      test('should resolve parameterized routes for SSG with the fallback $fallback', () async {
        final x = await extract([Route(path: 'home', component: dummy), Route(path: 'user/:id/role/:role', component: dummy)],
            [sr('user/:id/role/:role', prerender, fallback: fallback, getPrerenderParams: roles), sr('**', server)],
            invokeGetPrerenderParams: true);
        expect(x.errors, isEmpty);
        expect(x.tree, [
          r('/home', server),
          r('/user/joe/role/admin', prerender),
          r('/user/jane/role/writer', prerender),
          ...expectedFallback,
        ]);
      });
    }

    test('should resolve catch all routes for SSG and add a fallback route if fallback is Server', () async {
      final x = await extract([Route(path: 'home', component: dummy), Route(path: 'user/:name/**', component: dummy)], [
        sr('user/:name/**', prerender,
            fallback: PrerenderFallback.server,
            getPrerenderParams: params([
              {'name': 'joe', '**': 'role/admin'},
              {'name': 'jane', '**': 'role/writer'},
            ])),
        sr('**', server),
      ], invokeGetPrerenderParams: true);
      expect(x.errors, isEmpty);
      expect(x.tree, [
        r('/home', server),
        r('/user/joe/role/admin', prerender),
        r('/user/jane/role/writer', prerender),
        r('/user/*/**', server),
      ]);
    });

    test('should extract nested redirects that are not explicitly defined.', () async {
      final x = await extract([
        Route(path: '', pathMatch: PathMatch.full, redirectTo: 'some'),
        Route(path: ':param', children: [
          Route(path: '', pathMatch: PathMatch.full, redirectTo: 'thing'),
          Route(path: 'thing', component: dummy),
        ]),
      ], [
        sr(':param', prerender, getPrerenderParams: params([
          {'param': 'some'}
        ])),
        sr('**', prerender),
      ], invokeGetPrerenderParams: true);
      expect(x.errors, isEmpty);
      expect(x.tree, [
        r('/', prerender, redirectTo: '/some', relativeRedirect: true),
        r('/some', prerender, redirectTo: '/some/thing', relativeRedirect: true),
        r('/some/thing', prerender),
        r('/*', server, redirectTo: '/*/thing', relativeRedirect: true),
        r('/*/thing', server),
      ]);
    });

    test('should resolve multi-segment relative redirects of prerendered routes', () async {
      final x = await extract([
        Route(path: ':param', children: [
          Route(path: 'old/page', redirectTo: 'new/page'),
          Route(path: 'new/page', component: dummy),
        ]),
      ], [
        sr(':param/old/page', prerender, getPrerenderParams: params([
          {'param': 'some'}
        ])),
        sr('**', server),
      ], invokeGetPrerenderParams: true);
      expect(x.errors, isEmpty);
      expect(x.tree, [
        r('/*', server),
        r('/*/old/page', server, redirectTo: '/*/new/page', relativeRedirect: true),
        r('/*/new/page', server),
        r('/some/old/page', prerender, redirectTo: '/some/new/page', relativeRedirect: true),
      ]);
    });

    test('should resolve relative redirects of prerendered catch-all routes', () async {
      final x = await extract([Route(path: 'docs/**', redirectTo: 'new'), Route(path: 'new', component: dummy)], [
        sr('docs/**', prerender, getPrerenderParams: params([
          {'**': 'a/b'}
        ])),
        sr('**', server),
      ], invokeGetPrerenderParams: true);
      expect(x.errors, isEmpty);
      expect(x.tree, [
        r('/docs/a/b', prerender, redirectTo: '/new', relativeRedirect: true),
        r('/docs/**', server, redirectTo: '/new', relativeRedirect: true),
        r('/new', server),
      ]);
    });

    test('should resolve route parameters of redirect targets of prerendered routes', () async {
      final x = await extract([Route(path: 'user/:id', redirectTo: '/profile/:id'), Route(path: 'profile/:id', component: dummy)], [
        sr('user/:id', prerender, getPrerenderParams: params([
          {'id': '7'}
        ])),
        sr('**', server),
      ], invokeGetPrerenderParams: true);
      expect(x.errors, isEmpty);
      expect(x.tree, [
        r('/user/7', prerender, redirectTo: '/profile/7'),
        r('/user/*', server, redirectTo: '/profile/*1'),
        r('/profile/*', server),
      ]);
    });

    test('should error when a parameter value is not a valid path segment', () async {
      const invalid = [
        ('users/:id', 'a/b'),
        ('users/:id', 'a%2Fb'),
        ('users/:id', r'\..\evil.test'),
        ('users/:id', '%5Cevil.test'),
        ('users/:id', '%255Cevil.test'),
        ('users/:id', '50%-off'),
        ('users/:id', '.'),
        ('users/:id', '..'),
        ('users/:id', '..?'),
        ('users/:id', 'a#b'),
        ('users/:id', 'a;b'),
        ('users/:id', '*'),
        ('users/:id', ':id'),
        ('users/:id', ''),
        ('docs/**', '//evil.test'),
        ('docs/**', 'a/\t/b'),
      ];
      for (final (path, value) in invalid) {
        final name = path.endsWith('**') ? '**' : 'id';
        final x = await extract([Route(path: path, component: dummy)], [
          sr(path, prerender, getPrerenderParams: params([
            {name: value}
          ])),
        ], invokeGetPrerenderParams: true);
        expect(x.errors, [
          contains("The 'getPrerenderParams' function defined for the '$path' route returned an invalid value '$value' "
              "for parameter '$name'.")
        ], reason: value);
        expect(x.tree, isEmpty, reason: value);
      }
    });

    test('should not error when a parameter value contains characters allowed in a path segment', () async {
      final x = await extract([Route(path: 'user/:id', component: dummy), Route(path: 'docs/**', component: dummy)], [
        sr('user/:id', prerender,
            fallback: PrerenderFallback.none,
            getPrerenderParams: params([
              {'id': "customer's-choice"},
              {'id': 'café'},
              {'id': 'a b'},
              {'id': 'a%20c'},
              {'id': 'a:b'},
            ])),
        sr('docs/**', prerender,
            fallback: PrerenderFallback.none,
            getPrerenderParams: params([
              {'**': ''},
              {'**': 'a/b'},
            ])),
      ], invokeGetPrerenderParams: true);
      expect(x.errors, isEmpty);
      expect(x.tree, [
        r("/user/customer's-choice", prerender),
        r('/user/café', prerender),
        r('/user/a b', prerender),
        r('/user/a c', prerender),
        r('/user/a:b', prerender),
        r('/docs', prerender),
        r('/docs/a/b', prerender),
      ]);
    });
  });

  test('should extract routes with a route level matcher', () async {
    final x = await extract([
      Route(path: '', component: dummy),
      Route(path: 'product', component: dummy, children: [
        Route(path: '', component: dummy),
        Route(matcher: _noMatch, component: dummy),
        Route(path: 'list', component: dummy),
      ]),
    ], [
      sr('**', client),
      sr('product', client),
      sr('product/*', client),
      sr('product/**/overview/details', server),
      sr('product/**/overview', server),
      sr('product/**/overview/about', server),
    ]);
    expect(x.errors, isEmpty);
    expect(x.tree, [
      r('/', client),
      r('/product', client),
      r('/product/**/overview', server),
      r('/product/**/overview/details', server),
      r('/product/**/overview/about', server),
      r('/product/list', client),
    ]);
  });

  test('should extract routes with a route level matcher captured by "**"', () async {
    final x = await extract([
      Route(path: '', component: dummy),
      Route(path: 'list', component: dummy),
      Route(path: 'product', component: dummy, children: [Route(matcher: _noMatch, component: dummy)]),
    ], [
      sr('list', client),
      sr('', client),
      sr('**', server),
    ]);
    expect(x.errors, isEmpty);
    expect(x.tree, [r('/', client), r('/list', client), r('/product', server), r('/**', server)]);
  });

  test('should extract nested redirects that are not explicitly defined.', () async {
    final x = await extract([
      Route(path: '', pathMatch: PathMatch.full, redirectTo: 'some'),
      Route(path: ':param', children: [
        Route(path: '', pathMatch: PathMatch.full, redirectTo: 'thing'),
        Route(path: 'thing', component: dummy),
      ]),
    ], [
      sr('**', server)
    ]);
    expect(x.errors, isEmpty);
    expect(x.tree, [
      r('/', server, redirectTo: '/some', relativeRedirect: true),
      r('/*', server, redirectTo: '/*/thing', relativeRedirect: true),
      r('/*/thing', server),
    ]);
  });

  test('should extract nested redirects with multiple path parameters', () async {
    final x = await extract([
      Route(path: ':param1/:param2', children: [
        Route(path: '', pathMatch: PathMatch.full, redirectTo: 'thing'),
        Route(path: 'thing', component: dummy),
      ]),
    ], [
      sr('**', server)
    ]);
    expect(x.errors, isEmpty);
    expect(x.tree, [r('/*/*', server, redirectTo: '/*/*/thing', relativeRedirect: true), r('/*/*/thing', server)]);
  });

  test('should reference route parameters of redirect targets by their position', () async {
    final x = await extract([
      Route(path: ':lang', children: [
        Route(path: 'user/:id', redirectTo: 'profile/:id'),
        Route(path: 'profile/:id', component: dummy),
      ]),
      Route(path: 'search/:term', redirectTo: '/find/:term'),
    ], [
      sr('**', server)
    ]);
    expect(x.errors, isEmpty);
    expect(x.tree, [
      r('/*', server),
      r('/*/user/*', server, redirectTo: '/*/profile/*2', relativeRedirect: true),
      r('/*/profile/*', server),
      r('/search/*', server, redirectTo: '/find/*1'),
    ]);
  });

  test('should error when a redirect target uses a parameter not defined by the route', () async {
    final x = await extract([
      Route(path: ':lang', children: [Route(path: 'user/:id', redirectTo: 'profile/:lang')]),
    ], [
      sr('**', server)
    ]);
    expect(x.errors, hasLength(1));
    expect(x.errors.first, contains("Cannot redirect to 'profile/:lang'. Cannot find ':lang'."));
  });

  test('should resolve multi-segment relative redirects against the parent route', () async {
    final x = await extract([
      Route(path: ':param', children: [
        Route(path: 'old/page', redirectTo: 'new/page'),
        Route(path: 'new/page', component: dummy),
      ]),
    ], [
      sr('**', server)
    ]);
    expect(x.errors, isEmpty);
    expect(x.tree, [
      r('/*', server),
      r('/*/old/page', server, redirectTo: '/*/new/page', relativeRedirect: true),
      r('/*/new/page', server),
    ]);
  });

  test('absolute redirects, the query and fragment of relative ones, trailing slashes of absolute ones', () async {
    final absolute = await extract([
      Route(path: 'server', redirectTo: '/home'),
      Route(path: 'prerender', redirectTo: '/home'),
      Route(path: 'home', component: dummy),
    ], [
      sr('prerender', prerender),
      sr('**', server),
    ]);
    expect(absolute.errors, isEmpty);
    expect(absolute.tree, [
      r('/server', server, redirectTo: '/home'),
      r('/prerender', prerender, redirectTo: '/home'),
      r('/home', server),
    ]);
    final relative = await extract([
      Route(path: 'server', redirectTo: 'home?param=value#fragment'),
      Route(path: 'prerender', redirectTo: 'home?param=value#fragment'),
      Route(path: 'home', component: dummy),
    ], [
      sr('prerender', prerender),
      sr('**', server),
    ]);
    expect(relative.tree, [
      r('/server', server, redirectTo: '/home', relativeRedirect: true),
      r('/prerender', prerender, redirectTo: '/home', relativeRedirect: true),
      r('/home', server),
    ]);
    final slashes = await extract([
      Route(path: 'query-slash', redirectTo: '/login?next=/a/'),
      Route(path: 'fragment-slash', redirectTo: '/login#section/'),
      Route(path: 'path-and-query-slash', redirectTo: '/login/?next=/a/'),
      Route(path: 'login', component: dummy),
    ], [
      sr('**', server)
    ]);
    expect(slashes.tree, [
      r('/query-slash', server, redirectTo: '/login?next=/a/'),
      r('/fragment-slash', server, redirectTo: '/login#section/'),
      r('/path-and-query-slash', server, redirectTo: '/login?next=/a/'),
      r('/login', server),
    ]);
  });

  group('getPrerenderParams and the fallback routes', () {
    final routes = [Route(path: 'home', component: dummy), Route(path: 'user/:id/role/:role', component: dummy)];
    List<ServerRoute> serverRoutes({PrerenderFallback? fallback}) => [
          sr('user/:id/role/:role', prerender,
              fallback: fallback,
              getPrerenderParams: params([
                {'id': 'joe', 'role': 'admin'},
                {'id': 'jane', 'role': 'writer'},
              ])),
          sr('**', server),
        ];

    test('should not resolve parameterized routes for SSG when `invokeGetPrerenderParams` is false', () async {
      final x = await extract(routes, serverRoutes());
      expect(x.errors, isEmpty);
      expect(x.tree, [r('/home', server), r('/user/*/role/*', server)]);
    });

    test('should not include fallback routes for SSG when `includePrerenderFallbackRoutes` is false', () async {
      final x = await extract(routes, serverRoutes(fallback: PrerenderFallback.client),
          invokeGetPrerenderParams: true, includePrerenderFallbackRoutes: false);
      expect(x.errors, isEmpty);
      expect(x.tree, [r('/home', server), r('/user/joe/role/admin', prerender), r('/user/jane/role/writer', prerender)]);
    });

    test('should include fallback routes for SSG when `includePrerenderFallbackRoutes` is true', () async {
      final x = await extract(routes, serverRoutes(fallback: PrerenderFallback.client), invokeGetPrerenderParams: true);
      expect(x.tree, [
        r('/home', server),
        r('/user/joe/role/admin', prerender),
        r('/user/jane/role/writer', prerender),
        r('/user/*/role/*', client),
      ]);
    });
  });

  test('should use wildcard configuration when no Angular routes are defined', () async {
    final x = await extract([], [sr('**', server, status: 201)], includePrerenderFallbackRoutes: false);
    expect(x.errors, isEmpty);
    expect(x.tree, [r('/', server, status: 201)]);
  });

  test('handles a baseHref starting with a "./" path, or with a protocol', () async {
    for (final baseHref in ['./example', 'http://foo.com/example/']) {
      final x = await extract([Route(path: 'home', component: dummy)], [sr('**', server)],
          baseHref: baseHref, invokeGetPrerenderParams: true);
      expect(x.errors, isEmpty);
      expect(x.tree, [r('/example/home', server)], reason: baseHref);
    }
  });

  test('should not bootstrap the root component', () async {
    final routes = [Route(path: '', component: dummy), Route(path: 'home', component: dummy)];
    final application = ServerApplication(root, providers: [
      provideRouter(routes, [withEnabledBlockingInitialNavigation()]),
      provideServerRendering(features: [withRoutes([sr('**', server)])]),
    ]);
    final result = await extractRoutesAndCreateRouteTree(application,
        document: '<html><head><base href="/"></head><body><app-root></app-root></body></html>',
        url: Uri.parse('http://localhost'));
    expect(result.errors, isEmpty);
    expect(result.routeTree.toObject(), hasLength(2));
  });

  test('should give precedence to the first matching route over subsequent ones', () async {
    final x = await extract([
      Route(path: '', children: [Route(path: 'home', component: dummy), Route(path: '**', component: dummy)]),
      Route(path: 'home', redirectTo: 'never'),
      Route(path: '**', redirectTo: 'never'),
    ], [
      sr('**', server)
    ]);
    expect(x.errors, isEmpty);
    expect(x.tree, [r('/', server), r('/home', server), r('/**', server)]);
  });

  test("should create and run route level injector when 'loadChildren' is used", () async {
    const childRoutes = InjectionToken<List<Route>>('Child Routes');
    final x = await extract([
      Route(
        path: '',
        component: dummy,
        providers: [
          ValueProvider(childRoutes, [Route(path: 'home', component: dummy)])
        ],
        loadChildren: () => inject<List<Route>>(childRoutes),
      ),
    ], [
      sr('**', server)
    ]);
    expect(x.errors, isEmpty);
    expect(x.tree, [r('/', server), r('/home', server)]);
  });

  test('should provide `IS_DISCOVERING_ROUTES` as `true` during route discovery', () async {
    bool? isDiscoveringRoutes;
    await extract([
      Route(
          path: 'lazy',
          loadChildren: () {
            isDiscoveringRoutes = inject<bool>(IS_DISCOVERING_ROUTES);
            return <Route>[];
          }),
    ], [
      sr('**', server)
    ]);
    expect(isDiscoveringRoutes, isTrue);
  });

  test('withAppShell: the application shell route is prerendered', () async {
    final application = ServerApplication(dummy, providers: [
      provideRouter([Route(path: 'home', component: dummy)]),
      provideServerRendering(features: [withRoutes([sr('**', server)]), withAppShell(dummy)]),
    ]);
    final result = await extractRoutesAndCreateRouteTree(application,
        document: '<html><head><base href="/"></head><body><app-root></app-root></body></html>',
        url: Uri.parse('http://localhost'));
    expect(result.errors, isEmpty);
    expect(result.appShellRoute, 'ng-app-shell');
    expect(result.routeTree.toObject(), [r('/home', server), r('/ng-app-shell', prerender)]);
    expect(() => provideServerRendering(features: [withAppShell(dummy)]), throwsStateError);
  });
}
