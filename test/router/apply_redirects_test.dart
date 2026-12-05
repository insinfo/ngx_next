// Port of angular/packages/router/test/apply_redirects.spec.ts.
//
// Not ported:
// * 'should stop applying redirects over the limit in production mode':
//   `ngDevModeEnabled` is a compile-time constant in ngx_next and cannot be
//   toggled by a test.
// Adapted:
// * `TestBed.inject(Router).parseUrl(...)` is replaced by
//   `DefaultUrlSerializer().parse(...)` (same parser).
// * Loader spies are `RouterConfigLoader` subclasses.
import 'dart:async';

import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/router/router_library.dart';
import 'package:test/test.dart';

class ComponentA {}

class ComponentB {}

class ComponentC {}

ComponentView<Object?> _noTemplate(ComponentRef<Object?> ref) => throw UnimplementedError();

const cmpA = ComponentDef<Object?>(type: ComponentA, selector: 'cmp-a', factory: ComponentA.new, template: _noTemplate);
const cmpB = ComponentDef<Object?>(type: ComponentB, selector: 'cmp-b', factory: ComponentB.new, template: _noTemplate);
const cmpC = ComponentDef<Object?>(type: ComponentC, selector: 'cmp-c', factory: ComponentC.new, template: _noTemplate);

const serializer = DefaultUrlSerializer();

late EnvironmentInjector env;

UrlTree createUrlTree(String url) => const DefaultUrlSerializer().parse(url);

Future<({RouterStateSnapshot state, UrlTree tree})> recognize(Routes config, String url,
        {RouterConfigLoader? loader,
        ParamsInheritanceStrategy strategy = ParamsInheritanceStrategy.emptyOnly}) =>
    debugRecognize(env, loader ?? RouterConfigLoader(), null, config, createUrlTree(url), serializer, strategy);

Future<void> checkRedirect(Routes config, String url, void Function(UrlTree t, RouterStateSnapshot state) callback,
    {ParamsInheritanceStrategy strategy = ParamsInheritanceStrategy.always,
    void Function(Object e)? errorCallback}) async {
  try {
    final result = await recognize(config, url, strategy: strategy);
    callback(result.tree, result.state);
  } catch (e) {
    if (errorCallback != null) {
      errorCallback(e);
    } else {
      rethrow;
    }
  }
}

void expectTreeToBe(UrlTree actual, String expectedUrl) {
  final expected = createUrlTree(expectedUrl);
  final error = '"${serializer.serialize(actual)}" is not equal to "${serializer.serialize(expected)}"';
  compareSegments(actual.root, expected.root, error);
  expect(actual.queryParams, expected.queryParams, reason: error);
  expect(actual.fragment, expected.fragment, reason: error);
}

void compareSegments(UrlSegmentGroup? actual, UrlSegmentGroup expected, String error) {
  expect(actual, isNotNull, reason: error);
  expect(equalSegments(actual!.segments, expected.segments), isTrue, reason: error);
  expect(actual.children.length, expected.children.length, reason: error);
  for (final key in expected.children.keys) {
    compareSegments(actual.children[key], expected.children[key]!, error);
  }
}

Matcher throwsMessage(Pattern pattern) =>
    throwsA(predicate((Object? e) => e.toString().contains(pattern), 'error containing "$pattern"'));

/// A `RouterConfigLoader` whose `loadChildren` is replaced (Angular's
/// `Pick<RouterConfigLoader, 'loadChildren'>` spies).
class FakeLoader extends RouterConfigLoader {
  FakeLoader(this.load);

  final Future<LoadedRouterConfig> Function(Injector injector, Route route) load;
  final List<Route> calls = <Route>[];

  @override
  Future<LoadedRouterConfig> loadChildren(Injector parentInjector, Route route) {
    calls.add(route);
    return load(parentInjector, route);
  }
}

/// Named `loadChildren` callbacks (Angular's `jasmine.createSpy(name)`).
final Map<Object, String> spyNames = <Object, String>{};

LoadChildren spy(String name) {
  FutureOr<Routes> fn() => <Route>[];
  spyNames[fn] = name;
  return fn;
}

String spyName(Route route) => spyNames[route.loadChildren!]!;

void main() {
  // Angular's `TestBed.configureTestingModule({providers: [provideRouter([])]})`:
  // registers the root-provided router services (e.g. `UrlSerializer`).
  setUpAll(ensureRouterInjectables);

  setUp(() {
    env = EnvironmentInjector(const [], Injector.nullInjector, scopes: const {'root'});
  });

  test('should return the same url tree when no redirects', () async {
    await checkRedirect([
      Route(path: 'a', component: cmpA, children: [Route(path: 'b', component: cmpB)]),
    ], '/a/b', (t, s) => expectTreeToBe(t, '/a/b'));
  });

  test('should add new segments when needed', () async {
    await checkRedirect([
      Route(path: 'a/b', redirectTo: 'a/b/c'),
      Route(path: '**', component: cmpC),
    ], '/a/b', (t, s) => expectTreeToBe(t, '/a/b/c'));
  });

  test('should support redirecting with to an URL with query parameters', () async {
    final config = [
      Route(path: 'single_value', redirectTo: '/dst?k=v1'),
      Route(path: 'multiple_values', redirectTo: '/dst?k=v1&k=v2'),
      Route(path: '**', component: cmpA),
    ];
    await checkRedirect(config, 'single_value', (t, state) {
      expectTreeToBe(t, '/dst?k=v1');
      expect(state.root.queryParams, {'k': 'v1'});
    });
    await checkRedirect(config, 'multiple_values', (t, s) => expectTreeToBe(t, '/dst?k=v1&k=v2'));
  });

  test('should handle positional parameters', () async {
    await checkRedirect([
      Route(path: 'a/:aid/b/:bid', redirectTo: 'newa/:aid/newb/:bid'),
      Route(path: '**', component: cmpC),
    ], '/a/1/b/2', (t, s) => expectTreeToBe(t, '/newa/1/newb/2'));
  });

  test('should throw when cannot handle a positional parameter', () async {
    await expectLater(recognize([Route(path: 'a/:id', redirectTo: 'a/:other')], '/a/1'),
        throwsMessage("Cannot redirect to 'a/:other'. Cannot find ':other'."));
  });

  test('should pass matrix parameters', () async {
    await checkRedirect([
      Route(path: 'a/:id', redirectTo: 'd/a/:id/e'),
      Route(path: '**', component: cmpC),
    ], '/a;p1=1/1;p2=2', (t, s) => expectTreeToBe(t, '/d/a;p1=1/1;p2=2/e'));
  });

  test('should handle preserve secondary routes', () async {
    await checkRedirect([
      Route(path: 'a/:id', redirectTo: 'd/a/:id/e'),
      Route(path: 'c/d', component: cmpA, outlet: 'aux'),
      Route(path: '**', component: cmpC),
    ], '/a/1(aux:c/d)', (t, s) => expectTreeToBe(t, '/d/a/1/e(aux:c/d)'));
  });

  test('should redirect secondary routes', () async {
    await checkRedirect([
      Route(path: 'a/:id', component: cmpA),
      Route(path: 'c/d', redirectTo: 'f/c/d/e', outlet: 'aux'),
      Route(path: '**', component: cmpC, outlet: 'aux'),
    ], '/a/1(aux:c/d)', (t, s) => expectTreeToBe(t, '/a/1(aux:f/c/d/e)'));
  });

  test('should use the configuration of the route redirected to', () async {
    await checkRedirect([
      Route(path: 'a', component: cmpA, children: [Route(path: 'b', component: cmpB)]),
      Route(path: 'c', redirectTo: 'a'),
    ], 'c/b', (t, s) => expectTreeToBe(t, 'a/b'));
  });

  test('should support redirects with both main and aux', () async {
    await checkRedirect([
      Route(path: 'a', children: [
        Route(path: 'bb', component: cmpB),
        Route(path: 'b', redirectTo: 'bb'),
        Route(path: 'cc', component: cmpC, outlet: 'aux'),
        Route(path: 'b', redirectTo: 'cc', outlet: 'aux'),
      ]),
    ], 'a/(b//aux:b)', (t, s) => expectTreeToBe(t, 'a/(bb//aux:cc)'));
  });

  test('should support redirects with both main and aux (with a nested redirect)', () async {
    await checkRedirect([
      Route(path: 'a', children: [
        Route(path: 'bb', component: cmpB),
        Route(path: 'b', redirectTo: 'bb'),
        Route(path: 'cc', component: cmpC, outlet: 'aux', children: [
          Route(path: 'dd', component: cmpC),
          Route(path: 'd', redirectTo: 'dd'),
        ]),
        Route(path: 'b', redirectTo: 'cc/d', outlet: 'aux'),
      ]),
    ], 'a/(b//aux:b)', (t, s) => expectTreeToBe(t, 'a/(bb//aux:cc/dd)'));
  });

  test('should redirect wild cards', () async {
    await checkRedirect([
      Route(path: '404', component: cmpA),
      Route(path: '**', redirectTo: '/404'),
    ], '/a/1(aux:c/d)', (t, s) => expectTreeToBe(t, '/404'));
  });

  test('should throw an error on infinite absolute redirect', () async {
    await expectLater(recognize([Route(path: '**', redirectTo: '/404')], '/'), throwsMessage('infinite redirect'));
  });

  test('should support absolute redirects', () async {
    await checkRedirect([
      Route(path: 'a', component: cmpA, children: [Route(path: 'b/:id', redirectTo: '/absolute/:id?a=1&b=:b#f1')]),
      Route(path: '**', component: cmpC),
    ], '/a/b/1?b=2', (t, s) => expectTreeToBe(t, '/absolute/1?a=1&b=2#f1'));
  });

  test('should not create injector for Route if the route does not match', () async {
    final routes = [
      Route(path: '', pathMatch: PathMatch.full, providers: const []),
      Route(path: 'a', component: cmpA, children: [Route(path: 'b', component: cmpB)]),
    ];
    await checkRedirect(routes, '/a/b', (t, s) {
      expectTreeToBe(t, '/a/b');
      expect(getProvidersInjector(routes[0]), isNull);
    });
  });

  test('should create injectors for partial Route route matches', () async {
    final routes = [
      Route(path: 'a', component: cmpA, providers: const []),
      Route(path: 'doesNotMatch', providers: const []),
    ];
    await expectLater(recognize(routes, 'a/b/c'), throwsA(anything));
    // The 'a' segment matched, so we needed to create the injector for the `Route`
    expect(getProvidersInjector(routes[0]), isNotNull);
    // The second `Route` did not match at all so we should not create an injector for it
    expect(getProvidersInjector(routes[1]), isNull);
  });

  test('should support CanMatch providers on the route', () async {
    final routes = [
      Route(
        path: 'a',
        component: cmpA,
        canMatch: mapToCanMatch([CanMatchGuard]),
        providers: const [ClassProvider(CanMatchGuard, CanMatchGuard.new)],
      ),
      Route(path: 'a', component: cmpA, providers: const []),
    ];
    await recognize(routes, 'a');
    // The 'a' segment matched, so we needed to create the injector for the `Route`
    expect(getProvidersInjector(routes[0]), isNotNull);
    // The second `Route` did not match because the first did so we should not create an
    // injector for it
    expect(getProvidersInjector(routes[1]), isNull);
  });

  group('lazy loading', () {
    test('should load config on demand', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: 'b', component: cmpB)], env);
      final loader = FakeLoader((injector, p) {
        if (!identical(injector, env)) throw StateError('Invalid Injector');
        return Future.value(loadedConfig);
      });
      final config = [Route(path: 'a', component: cmpA, loadChildren: spy('children'))];
      final result = await recognize(config, 'a/b', loader: loader);
      expectTreeToBe(result.tree, '/a/b');
      expect(getLoadedRoutes(config[0]), same(loadedConfig.routes));
    });

    test('should handle the case when the loader errors', () async {
      final loader = FakeLoader((injector, p) => Future.error(StateError('Loading Error')));
      final config = [Route(path: 'a', component: cmpA, loadChildren: spy('children'))];
      await expectLater(recognize(config, 'a/b', loader: loader), throwsMessage('Loading Error'));
    });

    test('should load when all canLoad guards return true', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: 'b', component: cmpB)], env);
      final loader = FakeLoader((injector, p) => Future.value(loadedConfig));
      final config = [
        Route(
            path: 'a',
            component: cmpA,
            canLoad: [(r, s) => true, (r, s) => true],
            loadChildren: spy('children')),
      ];
      final result = await recognize(config, 'a/b', loader: loader);
      expectTreeToBe(result.tree, '/a/b');
    });

    test('should not load when any canLoad guards return false', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: 'b', component: cmpB)], env);
      final loader = FakeLoader((injector, p) => Future.value(loadedConfig));
      final config = [
        Route(
            path: 'a',
            component: cmpA,
            canLoad: [(r, s) => true, (r, s) => false],
            loadChildren: spy('children')),
      ];
      await expectLater(
          recognize(config, 'a/b', loader: loader),
          throwsA(predicate((Object? e) =>
              e.toString() ==
              'NavigationCancelingError: Cannot load children because the guard of the route '
                  '"path: \'a\'" returned false')));
    });

    test('should not load when any canLoad guards is rejected (promises)', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: 'b', component: cmpB)], env);
      final loader = FakeLoader((injector, p) => Future.value(loadedConfig));
      final config = [
        Route(
            path: 'a',
            component: cmpA,
            canLoad: [(r, s) => Future.value(true), (r, s) => Future<bool>.error('someError')],
            loadChildren: spy('children')),
      ];
      await expectLater(recognize(config, 'a/b', loader: loader), throwsA('someError'));
    });

    test('should work with objects implementing the CanLoad interface', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: 'b', component: cmpB)], env);
      final loader = FakeLoader((injector, p) => Future.value(loadedConfig));
      final localEnv = EnvironmentInjector(
          const [ClassProvider(CanLoadGuard, CanLoadGuard.new)], Injector.nullInjector,
          scopes: const {'root'});
      final config = [
        Route(path: 'a', component: cmpA, canLoad: mapToCanLoad([CanLoadGuard]), loadChildren: spy('children')),
      ];
      final result = await debugRecognize(localEnv, loader, null, config, createUrlTree('a/b'), serializer,
          ParamsInheritanceStrategy.emptyOnly);
      expectTreeToBe(result.tree, '/a/b');
    });

    test('should pass UrlSegments to functions implementing the canLoad guard interface', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: 'b', component: cmpB)], env);
      final loader = FakeLoader((injector, p) => Future.value(loadedConfig));
      List<UrlSegment>? passedUrlSegments;
      Object guard(Route route, List<UrlSegment> urlSegments) {
        passedUrlSegments = urlSegments;
        return true;
      }

      final config = [Route(path: 'a', component: cmpA, canLoad: [guard], loadChildren: spy('children'))];
      final result = await recognize(config, 'a/b', loader: loader);
      expectTreeToBe(result.tree, '/a/b');
      expect(passedUrlSegments!.length, 2);
      expect(passedUrlSegments![0].path, 'a');
      expect(passedUrlSegments![1].path, 'b');
    });

    test('should pass UrlSegments to objects implementing the canLoad guard interface', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: 'b', component: cmpB)], env);
      final loader = FakeLoader((injector, p) => Future.value(loadedConfig));
      final guard = RecordingCanLoadGuard();
      final localEnv = EnvironmentInjector(
          [ValueProvider(RecordingCanLoadGuard, guard)], Injector.nullInjector,
          scopes: const {'root'});
      final config = [
        Route(
            path: 'a',
            component: cmpA,
            canLoad: mapToCanLoad([RecordingCanLoadGuard]),
            loadChildren: spy('children')),
      ];
      final result = await debugRecognize(localEnv, loader, null, config, createUrlTree('a/b'), serializer,
          ParamsInheritanceStrategy.emptyOnly);
      expectTreeToBe(result.tree, '/a/b');
      final passedUrlSegments = guard.passedUrlSegments!;
      expect(passedUrlSegments.length, 2);
      expect(passedUrlSegments[0].path, 'a');
      expect(passedUrlSegments[1].path, 'b');
    });

    test('should work with absolute redirects', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: '', component: cmpB)], env);
      final loader = FakeLoader((injector, p) => Future.value(loadedConfig));
      final config = [
        Route(path: '', pathMatch: PathMatch.full, redirectTo: '/a'),
        Route(path: 'a', loadChildren: spy('children')),
      ];
      final result = await recognize(config, '', loader: loader);
      expectTreeToBe(result.tree, 'a');
      expect(getLoadedRoutes(config[1]), same(loadedConfig.routes));
    });

    test('should load the configuration only once', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: '', component: cmpB)], env);
      var called = false;
      final loader = FakeLoader((injector, p) {
        if (called) throw StateError('Should not be called twice');
        called = true;
        return Future.value(loadedConfig);
      });
      final config = [Route(path: 'a', loadChildren: spy('children'))];
      await recognize(config, 'a?k1', loader: loader);
      final result = await recognize(config, 'a?k2', loader: loader);
      expectTreeToBe(result.tree, 'a?k2');
      expect(getLoadedRoutes(config[0]), same(loadedConfig.routes));
    });

    test('should load the configuration of a wildcard route', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: '', component: cmpB)], env);
      final loader = FakeLoader((injector, p) => Future.value(loadedConfig));
      final config = [Route(path: '**', loadChildren: spy('children'))];
      await recognize(config, 'xyz', loader: loader);
      expect(getLoadedRoutes(config[0]), same(loadedConfig.routes));
    });

    test('should not load the configuration of a wildcard route if there is a match', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: '', component: cmpB)], env);
      final loader = FakeLoader((injector, p) => Future<void>.delayed(Duration.zero).then((v) => loadedConfig));
      final config = [
        Route(path: '', loadChildren: spy('matchChildren')),
        Route(path: '**', loadChildren: spy('children')),
      ];
      await recognize(config, '', loader: loader);
      expect(loader.calls.length, 1);
      expect(loader.calls.first, isNot(same(config[1])));
    });

    test('should load the configuration after a local redirect from a wildcard route', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: '', component: cmpB)], env);
      final loader = FakeLoader((injector, p) => Future.value(loadedConfig));
      final config = [
        Route(path: 'not-found', loadChildren: spy('children')),
        Route(path: '**', redirectTo: 'not-found'),
      ];
      await recognize(config, 'xyz', loader: loader);
      expect(getLoadedRoutes(config[0]), same(loadedConfig.routes));
    });

    test('should load the configuration after an absolute redirect from a wildcard route', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: '', component: cmpB)], env);
      final loader = FakeLoader((injector, p) => Future.value(loadedConfig));
      final config = [
        Route(path: 'not-found', loadChildren: spy('children')),
        Route(path: '**', redirectTo: '/not-found'),
      ];
      await recognize(config, 'xyz', loader: loader);
      expect(getLoadedRoutes(config[0]), same(loadedConfig.routes));
    });

    test('should load all matching configurations of empty path, including an auxiliary outlets', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: '', component: cmpA)], env);
      var loadCalls = 0;
      final loaded = <String>[];
      final loader = FakeLoader((injector, p) {
        loadCalls++;
        return Future<void>.delayed(Duration(milliseconds: 10 * loadCalls)).then((v) {
          loaded.add(spyName(p));
          return loadedConfig;
        });
      });
      final config = [
        Route(path: '', loadChildren: spy('root')),
        Route(path: '', loadChildren: spy('aux'), outlet: 'popup'),
      ];
      await recognize(config, '', loader: loader);
      expect(loadCalls, 2);
      expect(loaded..sort(), ['aux', 'root']);
    });

    test('should not try to load any matching configuration if previous load completed', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: 'a', component: cmpA)], env);
      var loadCalls = 0;
      final loaded = <String>[];
      final loader = FakeLoader((injector, p) {
        loadCalls++;
        return Future<void>.delayed(Duration(milliseconds: 10 * loadCalls)).then((v) {
          loaded.add(spyName(p));
          return loadedConfig;
        });
      });
      final config = [Route(path: '**', loadChildren: spy('children'))];
      await recognize(config, 'xyz/a', loader: loader);
      expect(loadCalls, 1);
      expect(loaded, ['children']);
      await recognize(config, 'xyz/b', loader: loader);
      expect(loadCalls, 1);
      await recognize(config, 'xyz/c', loader: loader);
      expect(loadCalls, 1);
    });

    test('loads only the first match when two Routes with the same outlet have the same path', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: '', component: cmpA)], env);
      var loadCalls = 0;
      final loaded = <String>[];
      final loader = FakeLoader((injector, p) {
        loadCalls++;
        loaded.add(spyName(p));
        return Future.value(loadedConfig);
      });
      final config = [
        Route(path: 'a', loadChildren: spy('first')),
        Route(path: 'a', loadChildren: spy('second')),
      ];
      await recognize(config, 'a', loader: loader);
      expect(loadCalls, 1);
      expect(loaded, ['first']);
    });

    test('should load the configuration of empty root path if the entry is an aux outlet', () async {
      final loadedConfig = LoadedRouterConfig([Route(path: '', component: cmpA)], env);
      final loaded = <String>[];
      const rootDelay = 10;
      const auxDelay = 1;
      final loader = FakeLoader((injector, p) {
        final delayMs = spyName(p) == 'aux' ? auxDelay : rootDelay;
        return Future<void>.delayed(Duration(milliseconds: delayMs)).then((v) {
          loaded.add(spyName(p));
          return loadedConfig;
        });
      });
      final config = [
        // Define aux route first so it matches before the primary outlet
        Route(path: 'modal', loadChildren: spy('aux'), outlet: 'popup'),
        Route(path: '', loadChildren: spy('root')),
      ];
      await recognize(config, '(popup:modal)', loader: loader);
      expect(loaded..sort(), ['aux', 'root']);
    });
  });

  group('empty paths', () {
    test('redirect from an empty path should work (local redirect)', () async {
      await checkRedirect([
        Route(path: 'a', component: cmpA, children: [Route(path: 'b', component: cmpB)]),
        Route(path: '', redirectTo: 'a'),
      ], 'b', (t, s) => expectTreeToBe(t, 'a/b'));
    });

    test('redirect from an empty path should work (absolute redirect)', () async {
      await checkRedirect([
        Route(path: 'a', component: cmpA, children: [Route(path: 'b', component: cmpB)]),
        Route(path: '', redirectTo: '/a/b'),
      ], '', (t, s) => expectTreeToBe(t, 'a/b'));
    });

    test('should redirect empty path route only when terminal', () async {
      final config = [
        Route(path: 'a', component: cmpA, children: [Route(path: 'b', component: cmpB)]),
        Route(path: '', redirectTo: 'a', pathMatch: PathMatch.full),
      ];
      await expectLater(recognize(config, 'b'), throwsMessage("Cannot match any routes. URL Segment: 'b'"));
    });

    test('redirect from an empty path should work (nested case)', () async {
      await checkRedirect([
        Route(path: 'a', component: cmpA, children: [
          Route(path: 'b', component: cmpB),
          Route(path: '', redirectTo: 'b'),
        ]),
        Route(path: '', redirectTo: 'a'),
      ], '', (t, s) => expectTreeToBe(t, 'a/b'));
    });

    test('redirect to an empty path should work', () async {
      await checkRedirect([
        Route(path: '', component: cmpA, children: [Route(path: 'b', component: cmpB)]),
        Route(path: 'a', redirectTo: ''),
      ], 'a/b', (t, s) => expectTreeToBe(t, 'b'));
    });

    group('aux split is in the middle', () {
      test('should create a new url segment (non-terminal)', () async {
        await checkRedirect([
          Route(path: 'a', children: [
            Route(path: 'b', component: cmpB),
            Route(path: 'c', component: cmpC, outlet: 'aux'),
            Route(path: '', redirectTo: 'c', outlet: 'aux'),
          ]),
        ], 'a/b', (t, s) => expectTreeToBe(t, 'a/(b//aux:c)'));
      });

      test('should create a new url segment (terminal)', () async {
        await checkRedirect([
          Route(path: 'a', children: [
            Route(path: 'b', component: cmpB),
            Route(path: 'c', component: cmpC, outlet: 'aux'),
            Route(path: '', pathMatch: PathMatch.full, redirectTo: 'c', outlet: 'aux'),
          ]),
        ], 'a/b', (t, s) => expectTreeToBe(t, 'a/b'));
      });
    });

    group('aux split after empty path parent', () {
      test('should work with non-empty auxiliary path', () async {
        await checkRedirect([
          Route(path: '', children: [
            Route(path: 'a', component: cmpA),
            Route(path: 'c', component: cmpC, outlet: 'aux'),
            Route(path: 'b', redirectTo: 'c', outlet: 'aux'),
          ]),
        ], '(aux:b)', (t, s) => expectTreeToBe(t, '(aux:c)'));
      });

      test('should work with empty auxiliary path', () async {
        await checkRedirect([
          Route(path: '', children: [
            Route(path: 'a', component: cmpA),
            Route(path: 'c', component: cmpC, outlet: 'aux'),
            Route(path: '', redirectTo: 'c', outlet: 'aux'),
          ]),
        ], '', (t, s) => expectTreeToBe(t, '(aux:c)'));
      });

      test('should work with empty auxiliary path and matching primary', () async {
        await checkRedirect([
          Route(path: '', children: [
            Route(path: 'a', component: cmpA),
            Route(path: 'c', component: cmpC, outlet: 'aux'),
            Route(path: '', redirectTo: 'c', outlet: 'aux'),
          ]),
        ], 'a', (t, s) => expect(serializer.serialize(t), '/a(aux:c)'));
      });

      test('should work with aux outlets adjacent to and children of empty path at once', () async {
        await checkRedirect([
          Route(path: '', component: cmpA, children: [Route(path: 'b', outlet: 'b', component: cmpB)]),
          Route(path: 'c', outlet: 'c', component: cmpC),
        ], '(b:b//c:c)', (t, s) => expect(serializer.serialize(t), '/(b:b//c:c)'));
      });

      test('should work with children outlets within two levels of empty parents', () async {
        await checkRedirect([
          Route(path: '', component: cmpA, children: [
            Route(path: '', component: cmpB, children: [
              Route(path: 'd', outlet: 'aux', redirectTo: 'c'),
              Route(path: 'c', outlet: 'aux', component: cmpC),
            ]),
          ]),
        ], '(aux:d)', (t, s) => expect(serializer.serialize(t), '/(aux:c)'));
      });

      test('does not persist a primary segment beyond the boundary of a named outlet match', () async {
        final config = [
          Route(
              path: '',
              component: cmpA,
              outlet: 'aux',
              children: [Route(path: 'b', component: cmpB, redirectTo: '/c')]),
          Route(path: 'c', component: cmpC),
        ];
        await expectLater(recognize(config, '/b'), throwsMessage("Cannot match any routes. URL Segment: 'b'"));
      });
    });

    group('split at the end (no right child)', () {
      test('should create a new child (non-terminal)', () async {
        await checkRedirect([
          Route(path: 'a', children: [
            Route(path: 'b', component: cmpB),
            Route(path: '', redirectTo: 'b'),
            Route(path: 'c', component: cmpC, outlet: 'aux'),
            Route(path: '', redirectTo: 'c', outlet: 'aux'),
          ]),
        ], 'a', (t, s) => expectTreeToBe(t, 'a/(b//aux:c)'));
      });

      test('should create a new child (terminal)', () async {
        await checkRedirect([
          Route(path: 'a', children: [
            Route(path: 'b', component: cmpB),
            Route(path: '', redirectTo: 'b'),
            Route(path: 'c', component: cmpC, outlet: 'aux'),
            Route(path: '', pathMatch: PathMatch.full, redirectTo: 'c', outlet: 'aux'),
          ]),
        ], 'a', (t, s) => expectTreeToBe(t, 'a/(b//aux:c)'));
      });

      test('should work only only primary outlet', () async {
        await checkRedirect([
          Route(path: 'a', children: [
            Route(path: 'b', component: cmpB),
            Route(path: '', redirectTo: 'b'),
            Route(path: 'c', component: cmpC, outlet: 'aux'),
          ]),
        ], 'a/(aux:c)', (t, s) => expectTreeToBe(t, 'a/(b//aux:c)'));
      });
    });

    group('split at the end (right child)', () {
      test('should create a new child (non-terminal)', () async {
        await checkRedirect([
          Route(path: 'a', children: [
            Route(path: 'b', component: cmpB, children: [Route(path: 'd', component: cmpB)]),
            Route(path: '', redirectTo: 'b'),
            Route(path: 'c', component: cmpC, outlet: 'aux', children: [Route(path: 'e', component: cmpC)]),
            Route(path: '', redirectTo: 'c', outlet: 'aux'),
          ]),
        ], 'a/(d//aux:e)', (t, s) => expectTreeToBe(t, 'a/(b/d//aux:c/e)'));
      });

      test('should not create a new child (terminal)', () async {
        final config = [
          Route(path: 'a', children: [
            Route(path: 'b', component: cmpB, children: [Route(path: 'd', component: cmpB)]),
            Route(path: '', redirectTo: 'b'),
            Route(path: 'c', component: cmpC, outlet: 'aux', children: [Route(path: 'e', component: cmpC)]),
            Route(path: '', pathMatch: PathMatch.full, redirectTo: 'c', outlet: 'aux'),
          ]),
        ];
        await expectLater(
            recognize(config, 'a/(d//aux:e)'), throwsMessage("Cannot match any routes. URL Segment: 'a'"));
      });
    });
  });

  group('empty URL leftovers', () {
    test('should not error when no children matching and no url is left', () async {
      await checkRedirect([
        Route(path: 'a', component: cmpA, children: [Route(path: 'b', component: cmpB)])
      ], '/a', (t, s) => expectTreeToBe(t, 'a'));
    });

    test('should not error when no children matching and no url is left (aux routes)', () async {
      await checkRedirect([
        Route(path: 'a', component: cmpA, children: [
          Route(path: 'b', component: cmpB),
          Route(path: '', redirectTo: 'c', outlet: 'aux'),
          Route(path: 'c', component: cmpC, outlet: 'aux'),
        ]),
      ], '/a', (t, s) => expectTreeToBe(t, 'a/(aux:c)'));
    });

    test('should error when no children matching and some url is left', () async {
      await expectLater(
          recognize([
            Route(path: 'a', component: cmpA, children: [Route(path: 'b', component: cmpB)])
          ], '/a/c'),
          throwsMessage("Cannot match any routes. URL Segment: 'a/c'"));
    });
  });

  group('custom path matchers', () {
    test('should use custom path matcher', () async {
      UrlMatchResult? matcher(List<UrlSegment> s, UrlSegmentGroup g, Route r) {
        if (s[0].path == 'a') {
          return UrlMatchResult(consumed: s.sublist(0, 2), posParams: {'id': s[1]});
        }
        return null;
      }

      await checkRedirect([
        Route(matcher: matcher, component: cmpA, children: [Route(path: 'b', component: cmpB)]),
      ], '/a/1/b', (t, s) => expectTreeToBe(t, 'a/1/b'));
    });
  });

  group('multiple matches with empty path named outlets', () {
    test('should work with redirects when other outlet comes before the one being activated', () async {
      final result = await recognize([
        Route(path: '', children: [
          Route(path: '', outlet: 'aux', redirectTo: 'b'),
          Route(path: 'b', component: cmpA, outlet: 'aux'),
          Route(path: '', redirectTo: 'b', pathMatch: PathMatch.full),
          Route(path: 'b', component: cmpB),
        ]),
      ], '');
      final tree = result.tree;
      expect(serializer.serialize(tree), '/b(aux:b)');
      expect(tree.root.children['primary'].toString(), 'b');
      expect(tree.root.children['aux'], isNotNull);
      expect(tree.root.children['aux'].toString(), 'b');
    });

    test('should prevent empty named outlets from appearing in leaves, resulting in odd tree url', () async {
      final result = await recognize([
        Route(path: '', children: [
          Route(path: '', component: cmpA, outlet: 'aux'),
          Route(path: '', redirectTo: 'b', pathMatch: PathMatch.full),
          Route(path: 'b', component: cmpB),
        ]),
      ], '');
      expect(serializer.serialize(result.tree), '/b');
    });

    test('should work when entry point is named outlet', () async {
      final result = await recognize([
        Route(path: '', component: cmpA),
        Route(path: 'modal', component: cmpB, outlet: 'popup'),
      ], '(popup:modal)');
      expect(serializer.serialize(result.tree), '/(popup:modal)');
    });
  });

  group('redirecting to named outlets', () {
    test('should work when using absolute redirects', () async {
      await checkRedirect([
        Route(path: 'a/:id', redirectTo: '/b/:id(aux:c/:id)'),
        Route(path: 'b/:id', component: cmpB),
        Route(path: 'c/:id', component: cmpC, outlet: 'aux'),
      ], 'a/1;p=99', (t, s) => expectTreeToBe(t, '/b/1;p=99(aux:c/1;p=99)'));
    });

    test('should work when using absolute redirects (wildcard)', () async {
      await checkRedirect([
        Route(path: 'b', component: cmpB),
        Route(path: 'c', component: cmpC, outlet: 'aux'),
        Route(path: '**', redirectTo: '/b(aux:c)'),
      ], 'a/1', (t, s) => expectTreeToBe(t, '/b(aux:c)'));
    });

    test('should throw when using non-absolute redirects', () async {
      await expectLater(recognize([Route(path: 'a', redirectTo: 'b(aux:c)')], 'a'),
          throwsMessage("Only absolute redirects can have named outlets. redirectTo: 'b(aux:c)'"));
    });
  });

  group('can use redirectTo as a function', () {
    test('with a simple function returning a string', () async {
      await checkRedirect([
        Route(path: 'a/b', redirectTo: (PartialMatchRouteSnapshot s) => 'other'),
        Route(path: '**', component: cmpC),
      ], '/a/b', (t, s) => expectTreeToBe(t, '/other'));
    });

    test('would cause an infinite loop if redirect route is sub route of the path containing the redirectTo',
        () async {
      var redirects = 0;
      Object? caught;
      await checkRedirect([
        Route(
            path: 'a/b',
            redirectTo: (PartialMatchRouteSnapshot s) {
              redirects++;
              if (redirects < 10) throw StateError('infinite');
              return UrlTree(UrlSegmentGroup([], {
                'primary': UrlSegmentGroup([UrlSegment('a', {}), UrlSegment('b', {}), UrlSegment('d', {})], {}),
              }));
            }),
        Route(path: '**', component: cmpC),
      ], '/a/b', (t, s) => fail('Should not reach'),
          strategy: ParamsInheritanceStrategy.emptyOnly, errorCallback: (e) => caught = e);
      expect(caught, isNotNull);
    });

    test('should limit absolute strings returned by a function', () async {
      const firstRedirectOverLimit = 32;
      var redirects = 0;
      Object? caught;
      await checkRedirect([
        Route(
            path: 'loop',
            redirectTo: (PartialMatchRouteSnapshot s) {
              redirects++;
              return redirects <= firstRedirectOverLimit ? '/loop' : '/done';
            }),
        Route(path: 'done', component: cmpC),
      ], '/loop', (t, s) => fail('expected recognition to reject'),
          strategy: ParamsInheritanceStrategy.emptyOnly, errorCallback: (e) => caught = e);
      expect(caught.toString(), contains('NG04016: Detected possible infinite redirect'));
      expect(redirects, firstRedirectOverLimit);
    });

    test('should limit UrlTrees returned by a function', () async {
      const firstRedirectOverLimit = 32;
      var redirects = 0;
      Object? caught;
      await checkRedirect([
        Route(
            path: 'loop',
            redirectTo: (PartialMatchRouteSnapshot s) {
              redirects++;
              return createUrlTree(redirects <= firstRedirectOverLimit ? '/loop' : '/done');
            }),
        Route(path: 'done', component: cmpC),
      ], '/loop', (t, s) => fail('expected recognition to reject'),
          strategy: ParamsInheritanceStrategy.emptyOnly, errorCallback: (e) => caught = e);
      expect(caught.toString(), contains('NG04016: Detected possible infinite redirect'));
      expect(redirects, firstRedirectOverLimit);
    });

    test('with a simple function returning a UrlTree', () async {
      await checkRedirect([
        Route(
            path: 'a/b',
            redirectTo: (PartialMatchRouteSnapshot s) => UrlTree(UrlSegmentGroup([], {
                  'primary':
                      UrlSegmentGroup([UrlSegment('c', {}), UrlSegment('d', {}), UrlSegment('e', {})], {}),
                }))),
        Route(path: '**', component: cmpC),
      ], '/a/b', (t, s) => expectTreeToBe(t, '/c/d/e'));
    });

    test('with a function using inject and returning a UrlTree', () async {
      await checkRedirect([
        Route(
            path: 'a/b',
            redirectTo: (PartialMatchRouteSnapshot s) =>
                Future.value(inject<UrlSerializer>(UrlSerializer).parse('/c/d/e'))),
        Route(path: '**', component: cmpC),
      ], '/a/b', (t, s) => expectTreeToBe(t, '/c/d/e'));
    });

    test('can access query params and redirect using them', () async {
      await checkRedirect([
        Route(
            path: 'a/b',
            redirectTo: (PartialMatchRouteSnapshot s) {
              final tree = serializer.parse('other');
              tree.queryParams = s.queryParams;
              return Future.value(tree);
            }),
        Route(path: '**', component: cmpC),
      ], '/a/b?hl=en&q=hello', (t, s) => expectTreeToBe(t, 'other?hl=en&q=hello'));
    });

    test('can access queryParamMap and paramMap and redirect using them', () async {
      await checkRedirect([
        Route(
            path: 'a/b',
            redirectTo: (PartialMatchRouteSnapshot s) {
              final tree = serializer.parse('other;id=${s.paramMap.get('id')}');
              tree.queryParams = {'hl': s.queryParamMap.get('hl')};
              return Future.value(tree);
            }),
        Route(path: '**', component: cmpC),
      ], '/a/b;id=123?hl=en&q=hello', (t, s) => expectTreeToBe(t, 'other;id=123?hl=en'));
    });

    test('with a function using inject and returning a UrlTree with params', () async {
      await checkRedirect([
        Route(path: 'a/b', redirectTo: (PartialMatchRouteSnapshot s) => serializer.parse('/c;a1=1,a2=2/d/e?qp=123')),
        Route(path: '**', component: cmpC),
      ], '/a/b', (t, s) => expectTreeToBe(t, '/c;a1=1,a2=2/d/e?qp=123'));
    });

    test('receives positional params from the current route', () async {
      await checkRedirect([
        Route(
            path: ':id1/:id2',
            redirectTo: (PartialMatchRouteSnapshot s) =>
                serializer.parse('/redirect?id1=${s.params['id1']}&id2=${s.params['id2']}')),
        Route(path: '**', component: cmpC),
      ], '/a/b', (t, s) => expectTreeToBe(t, 'redirect?id1=a&id2=b'));
    });

    test('receives params from the parent route', () async {
      await checkRedirect([
        Route(path: ':id1/:id2', children: [
          Route(
              path: 'c',
              redirectTo: (PartialMatchRouteSnapshot s) =>
                  serializer.parse('/redirect?id1=${s.params['id1']}&id2=${s.params['id2']}')),
        ]),
        Route(path: '**', component: cmpC),
      ], '/a/b/c', (t, s) => expectTreeToBe(t, 'redirect?id1=a&id2=b'));
    });

    test('receives data from the parent componentless route', () async {
      await checkRedirect([
        Route(path: 'a/b', data: {
          'data1': 'hello',
          'data2': 'world'
        }, children: [
          Route(
              path: 'c',
              redirectTo: (PartialMatchRouteSnapshot s) =>
                  '/redirect?id1=${s.data['data1']}&id2=${s.data['data2']}'),
        ]),
        Route(path: '**', component: cmpC),
      ], '/a/b/c', (t, s) => expectTreeToBe(t, 'redirect?id1=hello&id2=world'));
    });

    test('receives data from the parent route with component by default (paramsInheritanceStrategy is always)',
        () async {
      await checkRedirect([
        Route(path: 'a/b', data: {
          'data1': 'hello',
          'data2': 'world'
        }, component: cmpA, children: [
          Route(
              path: 'c',
              redirectTo: (PartialMatchRouteSnapshot s) {
                expect(s.data['data1'], 'hello');
                expect(s.data['data2'], 'world');
                return '/redirect';
              }),
        ]),
        Route(path: '**', component: cmpC),
      ], '/a/b/c', (t, s) => expectTreeToBe(t, 'redirect'));
    });

    test('has access to inherited data from all ancestor routes with paramsInheritanceStrategy always', () async {
      await checkRedirect([
        Route(path: 'a', data: {
          'data1': 'hello'
        }, component: cmpA, children: [
          Route(path: 'b', data: {
            'data2': 'world'
          }, component: cmpB, children: [
            Route(
                path: 'c',
                redirectTo: (PartialMatchRouteSnapshot s) {
                  expect(s.data['data1'], 'hello');
                  expect(s.data['data2'], 'world');
                  return '/redirect';
                }),
          ]),
        ]),
        Route(path: '**', component: cmpC),
      ], '/a/b/c', (t, s) => expectTreeToBe(t, 'redirect'), strategy: ParamsInheritanceStrategy.always);
    });

    test('has access to path params', () async {
      await checkRedirect([
        Route(path: 'a', children: [
          Route(
              path: 'b',
              redirectTo: (PartialMatchRouteSnapshot s) =>
                  '/redirect?k1=${s.params['k1']}&k2=${s.params['k2']}&k3=${s.params['k3']}&k4=${s.params['k4']}'),
        ]),
        Route(path: '**', component: cmpC),
      ], '/a;k1=v1;k2=v2/b;k3=v3;k4=v4', (t, s) => expectTreeToBe(t, 'redirect?k1=v1&k2=v2&k3=v3&k4=v4'));
    });

    test('works when the returned redirect observable does not complete', () async {
      await checkRedirect([
        Route(path: 'a', children: [
          Route(
              path: 'b',
              redirectTo: (PartialMatchRouteSnapshot s) =>
                  Future<String>.delayed(const Duration(milliseconds: 100), () => '/redirected')),
        ]),
        Route(path: '**', component: cmpC),
      ], '/a;k1=v1;k2=v2/b;k3=v3;k4=v4', (t, s) => expectTreeToBe(t, 'redirected'));
    });

    test('a redirect function returning a Stream uses its first value', () async {
      await checkRedirect([
        Route(
            path: 'a',
            redirectTo: (PartialMatchRouteSnapshot s) => Stream<String>.fromIterable(['/first', '/second'])),
        Route(path: '**', component: cmpC),
      ], '/a', (t, s) => expectTreeToBe(t, 'first'));
    });
  });

  // internal failure b/165719418
  test('does not fail with large configs', () async {
    final config = <Route>[
      for (var i = 0; i < 400; i++) Route(path: 'no_match', component: cmpB),
      Route(path: 'match', component: cmpA),
    ];
    final result = await recognize(config, 'match');
    expectTreeToBe(result.tree, 'match');
  });
}

class CanMatchGuard implements CanMatch {
  @override
  Object canMatch(Route route, List<UrlSegment> segments, PartialMatchRouteSnapshot currentSnapshot) => true;
}

class CanLoadGuard implements CanLoad {
  @override
  Object canLoad(Route route, List<UrlSegment> segments) => Future.value(true);
}

class RecordingCanLoadGuard implements CanLoad {
  List<UrlSegment>? passedUrlSegments;

  @override
  Object canLoad(Route route, List<UrlSegment> segments) {
    passedUrlSegments = segments;
    return true;
  }
}
