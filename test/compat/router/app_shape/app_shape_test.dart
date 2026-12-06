// The route structures of the AngularDart applications on the ported
// router: nested outlets, a guard, redirects, a deferred route, query
// parameters, fragments, reuse, the hash strategy and server rendering.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/compat/ngrouter/testing.dart';
import 'package:ngx_next/server.dart' show renderApplication;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import '../fake_platform_location.dart';
import '../ng_test_bed.dart';
import 'app.dart';
import 'app.ngx.dart' as ng;

void main() {
  registerTestBedHooks(setUp, tearDown);

  setUp(ProcessoPage.instances.clear);

  group('path strategy', () {
    late NgTestFixture<AppComponent> fixture;
    late AuthService auth;
    late AuthGuard guard;
    late MockLocationStrategy locationStrategy;
    late Router router;

    Future<void> create({bool authenticated = false, String initialUrl = ''}) async {
      fixture = await NgTestBed<AppComponent>(ng.AppComponentNgDef)
          .addProviders([...appProviders, ...routerProvidersTest]).create(beforeComponentCreated: (injector) {
        auth = injector.get<AuthService>(AuthService)..isAuthenticated = authenticated;
        guard = injector.get<AuthGuard>(AuthGuard);
        locationStrategy = injector.get<MockLocationStrategy>(MockLocationStrategy)..internalPath = initialUrl;
        router = injector.get<Router>(Router);
      });
    }

    Future<NavigationResult> navigate(String path, [NavigationParams? params]) async {
      final result = await router.navigate(path, params);
      await fixture.update();
      return result;
    }

    Object element(String selector) => querySelector(fixture.rootElement, selector)!;

    test('the catch-all redirect opens the login page', () async {
      await create();
      expect(fixture.text, contains('Login page'));
      expect(locationStrategy.path(), '/login');
      expect(router.current!.path, '/login');
    });

    test('the guard sends private routes to the login page, keeping the destination', () async {
      await create();
      final result = await navigate(
          RoutePaths.processo.toUrl(parameters: {'id': '7'}),
          NavigationParams(queryParameters: {'aba': 'anexos'}, fragment: 'topo'));
      expect(result, NavigationResult.blockedByGuard);
      // The redirect scheduled by the guard.
      await fixture.update();
      expect(auth.destination, '/restrito/processo/7?aba=anexos#topo');
      expect(locationStrategy.path(), '/login');
      expect(locationStrategy.urlChanges.last, 'replace: /login');
      expect(fixture.text, contains('Login page'));
      expect(fixture.text, isNot(contains('Shell')));

      // After the login, the application goes to the destination.
      auth.isAuthenticated = true;
      await router.navigateByUrl(auth.destination!);
      await fixture.update();
      expect(locationStrategy.path(), '/restrito/processo/7?aba=anexos#topo');
      expect(fixture.text, contains('Processo 7'));
    });

    test('nested outlets render the private shell and its page', () async {
      await create(authenticated: true);
      // The initial navigation (redirected home).
      expect(guard.activated.map((c) => c.runtimeType), [ShellPage, HomePage]);
      guard.activated.clear();
      final result = await navigate(
          RoutePaths.processo.toUrl(parameters: {'id': '7'}),
          NavigationParams(queryParameters: {'aba': 'anexos'}, fragment: 'topo'));
      expect(result, NavigationResult.success);
      expect(textContentOf(element('.shell')), contains('Processo 7'));
      expect(locationStrategy.path(), '/restrito/processo/7?aba=anexos#topo');

      final state = router.current!;
      expect(state.path, '/restrito/processo/7');
      expect(state.parameters, {'id': '7'});
      expect(state.queryParameters, {'aba': 'anexos'});
      expect(state.fragment, 'topo');
      expect(state.routes, [Routes.restrito, Routes.processo]);
      expect(state.routePath.toUrl(parameters: {'id': '7'}), '/restrito/processo/7');
      expect(guard.activated.map((c) => c.runtimeType), [ShellPage, ProcessoPage]);

      final page = ProcessoPage.instances.single;
      expect(page.id, '7');
      expect(page.queryParameters, {'aba': 'anexos'});
      expect(page.fragment, 'topo');
    });

    test('a reusable page is reused with the new parameters', () async {
      await create(authenticated: true);
      await navigate(RoutePaths.processo.toUrl(parameters: {'id': '1'}));
      await navigate(RoutePaths.processo.toUrl(parameters: {'id': '2'}));
      expect(ProcessoPage.instances, hasLength(1));
      final page = ProcessoPage.instances.single;
      expect(page.id, '2');
      expect(page.deactivations, 1);
      expect(fixture.text, contains('Processo 2'));

      // A reusable page left for another one is kept, and reused on return.
      await navigate(RoutePaths.home.toUrl());
      expect(textContentOf(element('.shell')), contains('Home page'));
      expect(textContentOf(element('.shell')), isNot(contains('Processo')));
      await navigate(RoutePaths.processo.toUrl(parameters: {'id': '3'}));
      expect(ProcessoPage.instances, hasLength(1));
      expect(fixture.text, contains('Processo 3'));
    });

    test('a redirect route navigates to its target', () async {
      await create(authenticated: true);
      final result = await navigate(RoutePaths.antigo.toUrl());
      expect(result, NavigationResult.success);
      expect(locationStrategy.path(), '/restrito/home');
      expect(fixture.text, contains('Home page'));
    });

    test('the default child route renders under its parent', () async {
      await create(authenticated: true);
      await navigate(RoutePaths.restrito.toUrl());
      expect(textContentOf(element('.shell')), contains('Home page'));
      expect(router.current!.routes, [Routes.restrito, Routes.home]);
    });

    test('a deferred route loads its component', () async {
      await create(authenticated: true);
      final result = await navigate(RoutePaths.lazy.toUrl());
      expect(result, NavigationResult.success);
      expect(textContentOf(element('.shell')), contains('Lazy page'));
      expect(router.current!.routes, [Routes.restrito, Routes.lazyPage]);
    });

    test('the initial URL is routed', () async {
      await create(authenticated: true, initialUrl: '/restrito/processo/5?aba=x#y');
      expect(fixture.text, contains('Processo 5'));
      expect(ProcessoPage.instances.single.queryParameters, {'aba': 'x'});
      // The fragment of the path strategy is the browser's `location.hash`,
      // which MockLocationStrategy does not set (as in AngularDart).
    });

    test('router links navigate and are marked active', () async {
      await create(authenticated: true);
      final homeLink = element('#home-link');
      final processoLink = element('#processo-link');
      expect(attributeOf(homeLink, 'href'), '/restrito/home');
      expect(attributeOf(processoLink, 'href'), '/restrito/processo/42?aba=anexos');
      // Redirected home by the initial navigation.
      expect(classesOf(homeLink), {'active'});
      expect(classesOf(processoLink), isEmpty);

      await fixture.update((_) => dispatchEvent(processoLink, 'click'));
      expect(locationStrategy.path(), '/restrito/processo/42?aba=anexos');
      expect(fixture.text, contains('Processo 42'));
      expect(classesOf(homeLink), isEmpty);
      expect(classesOf(processoLink), {'active', 'current'});

      await fixture.update((_) => dispatchEvent(homeLink, 'click'));
      expect(locationStrategy.path(), '/restrito/home');
      expect(classesOf(homeLink), {'active'});
      expect(classesOf(processoLink), isEmpty);

      // A modified click is left to the browser (new tab). In a browser the
      // default action of a click dispatched on an anchor is a real
      // navigation, which would unload the test page: a listener added after
      // RouterLink's records whether RouterLink prevented it, then prevents
      // it itself.
      bool? preventedByRouterLink;
      final unlisten = fixture.fixture.componentRef.injector
          .get<Renderer>(Renderer)
          .listen(homeLink, 'click', (event) {
        preventedByRouterLink = event.defaultPrevented;
        event.preventDefault();
      });
      dispatchEvent(homeLink, 'click', ctrlKey: true);
      unlisten();
      await fixture.update();
      expect(preventedByRouterLink, isFalse);
      expect(locationStrategy.path(), '/restrito/home');
    });

    test('navigateByUrl parses the URL and replaces the state', () async {
      await create(authenticated: true);
      final result = await router.navigateByUrl('/restrito/processo/9?aba=b#c', replace: true);
      await fixture.update();
      expect(result, NavigationResult.success);
      expect(locationStrategy.urlChanges.last, 'replace: /restrito/processo/9?aba=b#c');
      expect(ProcessoPage.instances.single.queryParameters, {'aba': 'b'});
      expect(ProcessoPage.instances.single.fragment, 'c');
    });

    test('navigation streams report the navigations', () async {
      await create(authenticated: true);
      final app = fixture.assertOnlyInstance;
      await navigate(RoutePaths.home.toUrl());
      await navigate(RoutePaths.processo.toUrl(parameters: {'id': '1'}));
      // The initial navigation, the redirect of the guard, then ours.
      expect(app.navigationStarts, ['', '/restrito/home', '/restrito/home', '/restrito/processo/1']);
      // A navigation to the current URL activates nothing.
      expect(app.activations.map((s) => s.path), ['/restrito/home', '/restrito/processo/1']);
    });

    test('a navigation to the current URL does nothing, unless reloading', () async {
      await create(authenticated: true);
      await navigate(RoutePaths.home.toUrl());
      final changes = locationStrategy.urlChanges.length;
      expect(await navigate(RoutePaths.home.toUrl()), NavigationResult.success);
      expect(locationStrategy.urlChanges, hasLength(changes));
      expect(await navigate(RoutePaths.home.toUrl(), NavigationParams(reload: true)), NavigationResult.success);
    });

    test('the back button routes the previous URL', () async {
      await create(authenticated: true);
      await navigate(RoutePaths.home.toUrl());
      await navigate(RoutePaths.processo.toUrl(parameters: {'id': '1'}));
      await fixture.update((_) => locationStrategy.back());
      expect(locationStrategy.path(), '/restrito/home');
      expect(fixture.text, contains('Home page'));
      expect(router.current!.fromPopState, isTrue);
    });
  });

  group('hash strategy', () {
    late FakePlatformLocation platformLocation;

    setUp(() => platformLocation = FakePlatformLocation()..pathname = '/app/');

    Future<NgTestFixture<AppComponent>> create() => NgTestBed<AppComponent>(ng.AppComponentNgDef).addProviders([
          ...appProviders,
          ...routerProvidersHash,
          FactoryProvider(PlatformLocation, () => platformLocation),
        ]).create(beforeComponentCreated: (injector) {
          injector.get<AuthService>(AuthService).isAuthenticated = true;
        });

    test('URLs live in the fragment', () async {
      final fixture = await create();
      final router = fixture.fixture.debugElement.injector.get<Router>(Router);
      // The initial (empty) route redirects to the login page, which the
      // guard sends home.
      expect(platformLocation.replaceStateCalls.map((c) => c.url), contains('#/restrito/home'));
      expect(attributeOf(querySelector(fixture.rootElement, '#home-link')!, 'href'), '#/restrito/home');

      final result = await router.navigate(
          RoutePaths.processo.toUrl(parameters: {'id': '3'}), NavigationParams(queryParameters: {'aba': 'x'}));
      await fixture.update();
      expect(result, NavigationResult.success);
      expect(platformLocation.pushStateCalls.last.url, '#/restrito/processo/3?aba=x');
      expect(fixture.text, contains('Processo 3'));
    });

    test('hash changes are routed', () async {
      final fixture = await create();
      await fixture.update((_) {
        platformLocation.hash = '#/restrito/processo/8';
        // Browsers fire `popstate` when the fragment changes.
        for (final listener in platformLocation.popStateListeners) {
          listener(const LocationChangeEvent('popstate', null));
        }
      });
      expect(fixture.text, contains('Processo 8'));
    });
  });

  // Server rendering: renderApplication runs on the server platform (the
  // Dart VM), as in production.
  group('server rendering', testOn: 'vm', () {
    const document = '<!doctype html><html><head><base href="/"></head><body><app></app></body></html>';

    Future<String> render(String url, {bool authenticated = true}) => renderApplication(
          ng.AppComponentNgDef,
          document: document,
          url: url,
          providers: [
            ...appProviders,
            ...routerProviders,
            provideAppInitializer(() => inject<AuthService>(AuthService).isAuthenticated = authenticated),
          ],
        );

    test('renders the nested routes of the requested URL', () async {
      final html = await render('/restrito/processo/9?aba=a#f');
      expect(html,
          contains('<div class="shell">Shell <router-outlet></router-outlet><processo-page>Processo 9</processo-page>'));
      expect(html, contains('<a id="home-link" routerlinkactive="active" href="/restrito/home">'));
    });

    test('renders the active links', () async {
      final html = await render('/restrito/processo/42?aba=anexos');
      expect(html, contains('Processo 42'));
      expect(html, contains('<a id="processo-link" href="/restrito/processo/42?aba=anexos" class="active current">'));
    });

    test('renders the redirects of the guard', () async {
      final html = await render('/restrito/home', authenticated: false);
      expect(html, contains('Login page'));
      expect(html, isNot(contains('Shell')));
    });

    test('renders deferred routes', () async {
      final html = await render('/restrito/lazy');
      expect(html, contains('Lazy page'));
    });
  });
}
