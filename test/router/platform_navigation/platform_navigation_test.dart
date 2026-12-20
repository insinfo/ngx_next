// Port of angular/packages/router/test/with_platform_navigation.spec.ts (the
// part on FakeNavigation; browser_navigation_test.dart has the one on the
// browser's Navigation API).
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';
import 'package:ngx_next/router_testing.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

Future<void> timeout([int ms = 0]) => Future<void>.delayed(Duration(milliseconds: ms));

/// A guard that allows the navigation after [ms].
CanActivateFn slowGuard(int ms) => (route, state) => timeout(ms).then((_) => true);

class TrailingSlashNormalizingUrlSerializer extends DefaultUrlSerializer {
  static String _strip(String url) => url != '/' && url.endsWith('/') ? url.substring(0, url.length - 1) : url;

  @override
  UrlTree parse(String url) => super.parse(_strip(url));

  @override
  String serialize(UrlTree tree) => _strip(super.serialize(tree));
}

class QueryParamSortingUrlSerializer extends DefaultUrlSerializer {
  static UrlTree _sort(UrlTree tree) => UrlTree(tree.root,
      {for (final name in tree.queryParams.keys.toList()..sort()) name: tree.queryParams[name]}, tree.fragment);

  @override
  UrlTree parse(String url) => _sort(super.parse(url));

  @override
  String serialize(UrlTree tree) => super.serialize(_sort(tree));
}

void main() {
  // The browser platform waits for the next render to finish a navigation;
  // the server one has no render hooks.
  for (final platformId in const ['server', 'browser']) {
    group('$platformId platform:', () => _specs(platformId));
  }
}

void _specs(String platformId) {
  late Router router;
  late PlatformNavigation navigation;

  setUp(() => TestBed.initTestEnvironment(ServerTestPlatform(platformId: platformId)));
  tearDown(() {
    TestBed.resetTestingModule();
    TestBed.resetTestEnvironment();
  });

  void configure(List<RouterFeature> features, {List<Object> providers = const []}) {
    TestBed.configureTestingModule(providers: [
      ...providers,
      provideRouter([], [withExperimentalPlatformNavigation(), ...features]),
    ]);
  }

  Future<void> start([List<RouterFeature> features = const [], List<Object> providers = const []]) async {
    configure(features, providers: providers);
    router = TestBed.inject<Router>(Router)..initialNavigation();
    navigation = TestBed.inject<PlatformNavigation>(PlatformNavigation);
    await navigation.transition?.finished;
  }

  test('TestBed provides the fake navigation by default', () {
    configure(const []);
    expect(TestBed.inject<PlatformNavigation>(PlatformNavigation), isA<FakeNavigation>());
    expect(TestBed.inject<PlatformLocation>(PlatformLocation), isA<FakeNavigationPlatformLocation>());
  });

  group('location and navigation are in sync:', () {
    late Location location;
    setUp(() {
      configure(const []);
      location = TestBed.inject<Location>(Location);
      navigation = TestBed.inject<PlatformNavigation>(PlatformNavigation);
    });

    test('state changes via location', () {
      location.go('/a', '', {'someState': 'someValue'});
      expect(navigation.currentEntry!.getState(), {'someState': 'someValue'});
    });

    test('state changes via navigation', () {
      navigation.navigate('/b', state: {'otherState': 'otherValue'});
      expect(location.getState(), {'otherState': 'otherValue'});
      expect(location.path(), '/b');
    });

    test('onUrlChange tracks changes of the navigation API', () {
      final urls = <String>[];
      final remove = location.onUrlChange((url, _) => urls.add(url));
      navigation.navigate('/c');
      remove();
      navigation.navigate('/d');
      expect(urls, ['/c']);
    });

    test('onUrlChange is not synchronous if the commit is delayed', () async {
      var changed = false;
      location.onUrlChange((_, __) => changed = true);
      navigation.onNavigate((e) => e.intercept(NavigationInterceptOptions(precommitHandler: (_) => timeout())));
      location.go('/c');
      expect(changed, isFalse);
      await timeout(5);
      expect(changed, isTrue);
    });
  });

  group('NavigateEvent and transition:', () {
    setUp(start);

    test('a navigation started outside of the router is unfinished while waiting for guards', () async {
      final guard = Completer<bool>();
      router.resetConfig([
        Route(path: '**', canActivate: [(ActivatedRouteSnapshot _, RouterStateSnapshot __) => guard.future], children: []),
      ]);
      navigation.navigate('/somepath');
      await timeout(5);
      expect(navigation.transition, isNotNull);
      expect(navigation.currentEntry!.url, isNot(endsWith('/somepath')));
      guard.complete(true);
      await timeout(10);
      expect(navigation.transition, isNull);
      expect(navigation.currentEntry!.url, endsWith('/somepath'));
      expect(router.url, '/somepath');
    });

    test('aborts the router transition if the navigation is aborted', () async {
      router.resetConfig([
        Route(path: 'blocked', children: [], canActivate: [slowGuard(100)]),
        Route(path: '**', children: []),
      ]);
      final precommit = Completer<void>();
      navigation.onNavigate((e) => e.intercept(NavigationInterceptOptions(precommitHandler: (_) => precommit.future)),
          once: true);
      navigation.navigate('/blocked').ignore();
      await timeout();
      expect(navigation.transition, isNotNull);
      expect(router.currentNavigation(), isNotNull);

      precommit.completeError(Exception('aborted'));
      await timeout(10);
      expect(router.currentNavigation(), isNull);
      await timeout();
      expect(navigation.transition, isNull);
    });

    test('retains the original traversal event', () async {
      router.resetConfig([Route(path: '**', children: [])]);
      await router.navigateByUrl('/first');
      await timeout();
      final events = <NavigateEvent>[];
      navigation.onNavigate(events.add);
      await navigation.back().finished;
      expect(events.single.navigationType, NavigationType.traverse);
      expect(router.url, '/');
    });

    test('retains a single event across redirects', () async {
      final events = <NavigateEvent>[];
      navigation.onNavigate(events.add);
      router.resetConfig([
        Route(path: 'first', canActivate: [
          (ActivatedRouteSnapshot _, RouterStateSnapshot __) => inject<Router>(Router).parseUrl('/redirected'),
        ], children: []),
        Route(path: '**', children: []),
      ]);
      final eventsAtStart = <int>[];
      final result = router.navigateByUrl('/first');
      router.events.listen((e) {
        if (e is NavigationStart) eventsAtStart.add(events.length);
      });
      await result;
      expect(eventsAtStart, [1]);
      expect(events, hasLength(1));
      expect(router.url, '/redirected');
      expect(navigation.currentEntry!.url, endsWith('/redirected'));
      expect(navigation.entries(), hasLength(2));
    });

    test('a redirect of a traversal replaces the entry', () async {
      final routes = [
        Route(path: 'second', children: []),
        Route(path: 'redirected', children: []),
        Route(path: '**', children: []),
      ];
      router.resetConfig([Route(path: 'first', children: []), ...routes]);
      await router.navigateByUrl('/first');
      await timeout();
      await router.navigateByUrl('/second');
      await timeout();
      expect(navigation.entries(), hasLength(3));
      expect(navigation.currentEntry!.url, endsWith('/second'));

      router.resetConfig([
        Route(path: 'first', canActivate: [
          (ActivatedRouteSnapshot _, RouterStateSnapshot __) => inject<Router>(Router).parseUrl('/redirected'),
        ], children: []),
        ...routes,
      ]);
      navigation.back().ignore();
      await timeout();
      await navigation.transition?.finished;
      expect(router.url, '/redirected');
      expect(navigation.currentEntry!.url, endsWith('/redirected'));
      expect(navigation.currentEntry!.index, 1);
      expect(navigation.entries(), hasLength(3));
    });

    // Not in Angular's spec.
    test('a rejected navigation leaves the history as it was', () async {
      router.resetConfig([
        Route(path: 'no', canActivate: [(ActivatedRouteSnapshot _, RouterStateSnapshot __) => false], children: []),
        Route(path: '**', children: []),
      ]);
      await router.navigateByUrl('/yes');
      await timeout();
      expect(await router.navigateByUrl('/no'), isFalse);
      await timeout();
      expect(router.url, '/yes');
      expect(navigation.currentEntry!.url, endsWith('/yes'));
      expect(navigation.entries(), hasLength(2));
      expect(navigation.transition, isNull);
    });

    // Not in Angular's spec.
    test('stores the router state and the state of the extras', () async {
      router.resetConfig([Route(path: '**', children: [])]);
      await router.navigateByUrl('/a', const NavigationBehaviorOptions(state: {'mine': 1}));
      await timeout();
      expect(navigation.currentEntry!.getState(), {'mine': 1, 'navigationId': 2});
    });
  });

  test('eager URL update: unfinished while waiting for guards', () async {
    await start([withRouterConfig(const RouterConfigOptions(urlUpdateStrategy: UrlUpdateStrategy.eager))]);
    final guard = Completer<bool>();
    router.resetConfig([
      Route(path: '**', canActivate: [(ActivatedRouteSnapshot _, RouterStateSnapshot __) => guard.future], children: []),
    ]);
    final result = router.navigateByUrl('/somepath');
    await timeout(5);
    final finished = navigation.transition!.finished;
    expect(navigation.currentEntry!.url, endsWith('/somepath'));
    guard.complete(true);
    expect(await result, isTrue);
    await finished;
    expect(navigation.transition, isNull);
  });

  group('without precommit handlers:', () {
    for (final (name, serializer, url) in [
      ('a trailing slash', TrailingSlashNormalizingUrlSerializer.new, '/foo/'),
      ('the order of the query', QueryParamSortingUrlSerializer.new, '/foo?b=2&a=1'),
    ]) {
      test('a traversal to a URL that differs in $name does not navigate again', () async {
        configure(const [], providers: [FactoryProvider(UrlSerializer, () => serializer())]);
        TestBed.overrideProvider(PRECOMMIT_HANDLER_SUPPORTED, useValue: false);
        navigation = TestBed.inject<PlatformNavigation>(PlatformNavigation);
        navigation.navigate(url);
        navigation.navigate('/bar');
        router = TestBed.inject<Router>(Router)
          ..resetConfig([Route(path: 'foo', children: []), Route(path: 'bar', children: [])])
          ..initialNavigation();
        await navigation.transition?.finished;
        await timeout();
        final types = <NavigationType>[];
        navigation.onNavigate((e) => types.add(e.navigationType));
        await navigation.back().finished;
        await timeout();
        expect(types, [NavigationType.traverse]);
        expect(router.url, startsWith('/foo'));
      });
    }

    // Not in Angular's spec.
    test('a failed navigation restores the URL', () async {
      TestBed.overrideProvider(PRECOMMIT_HANDLER_SUPPORTED, useValue: false);
      await start();
      router.resetConfig([
        Route(path: 'no', canActivate: [(ActivatedRouteSnapshot _, RouterStateSnapshot __) => false], children: []),
        Route(path: '**', children: []),
      ]);
      await router.navigateByUrl('/yes');
      await timeout();
      // Started outside of the router: the URL changes before the guards run.
      navigation.navigate('/no').ignore();
      expect(navigation.currentEntry!.url, endsWith('/no'));
      await timeout(5);
      expect(router.url, '/yes');
      expect(navigation.currentEntry!.url, endsWith('/yes'));
    });
  });

  test('does not intercept navigations outside the app root', () async {
    await start(const [], const [
      ValueProvider(MOCK_PLATFORM_LOCATION_CONFIG,
          MockPlatformLocationConfig(startUrl: 'http://localhost/my-app/', appBaseHref: '/my-app/')),
    ]);
    router.resetConfig([Route(path: '**', children: [])]);
    navigation.navigate('http://localhost/my-app/foo');
    await timeout();
    expect(router.url, '/foo');
    var starts = 0;
    router.events.listen((e) {
      if (e is NavigationStart) starts++;
    });
    navigation.navigate('http://localhost/other-app/foo');
    navigation.navigate('http://localhost/my-app-2/foo');
    await timeout();
    expect(starts, 0);
    expect(navigation.transition, isNull);
  });

  test('throws an error that mentions SpyLocation and the location mocks', () {
    TestBed.configureTestingModule(providers: [
      provideRouter([], [withExperimentalPlatformNavigation()]),
      ...provideLocationMocks(),
    ]);
    expect(
        () => TestBed.inject<Location>(Location),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', matches(RegExp('SpyLocation.*provideLocationMocks')))));
  });
}
