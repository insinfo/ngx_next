// An application shaped like the AngularDart applications that use the
// router: route paths with parents, a public area and a guarded private
// shell with a nested outlet, a guard (`RouterHook`) redirecting through
// `scheduleMicrotask(() => router.navigate(...))`, redirects, a deferred
// route, query parameters, fragments and reusable pages.
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/src/compat/core/component_factory.dart';

import 'app.ngx.dart' as ng;
import 'lazy_page.dart' deferred as lazy;

class RoutePaths {
  static final login = RoutePath(path: 'login');
  static final restrito = RoutePath(path: 'restrito');
  static final home = RoutePath(path: 'home', parent: restrito, useAsDefault: true);
  static final processo = RoutePath(path: 'processo/:id', parent: restrito);
  static final lazy = RoutePath(path: 'lazy', parent: restrito);
  static final antigo = RoutePath(path: 'antigo');
}

class Routes {
  static final login = RouteDefinition(
    routePath: RoutePaths.login,
    component: const ComponentFactory<LoginPage>(ng.LoginPageNgDef),
  );
  static final restrito = RouteDefinition(
    routePath: RoutePaths.restrito,
    component: const ComponentFactory<ShellPage>(ng.ShellPageNgDef),
  );
  static final antigo = RouteDefinition.redirect(
    routePath: RoutePaths.antigo,
    redirectTo: RoutePaths.home.toUrl(),
  );
  static final all = <RouteDefinition>[
    login,
    restrito,
    antigo,
    RouteDefinition.redirect(path: '.*', redirectTo: RoutePaths.login.toUrl()),
  ];

  static final home = RouteDefinition(
    routePath: RoutePaths.home,
    component: const ComponentFactory<HomePage>(ng.HomePageNgDef),
  );
  static final processo = RouteDefinition(
    routePath: RoutePaths.processo,
    component: const ComponentFactory<ProcessoPage>(ng.ProcessoPageNgDef),
  );
  static final lazyPage = RouteDefinition.defer(
    routePath: RoutePaths.lazy,
    loader: () async {
      await lazy.loadLibrary();
      return lazy.lazyPageFactory;
    },
  );
  static final allPrivate = <RouteDefinition>[home, processo, lazyPage];
}

class AuthService {
  bool isAuthenticated = false;

  /// Where to go after the login.
  String? destination;
}

/// The guard of the applications: public pages pass, private ones redirect
/// to the login page while unauthenticated.
class AuthGuard extends RouterHook {
  AuthGuard(this._auth, this._injector);

  final AuthService _auth;
  final Injector _injector;

  Router? _router;
  Router get router => _router ??= _injector.get<Router>(Router);

  final activated = <Object>[];

  @override
  Future<bool> canActivate(Object component, RouterState? oldState, RouterState newState) async {
    if (component is LoginPage) {
      if (_auth.isAuthenticated) {
        final destination = _auth.destination ?? RoutePaths.home.toUrl();
        scheduleMicrotask(() => router.navigate(destination, NavigationParams(replace: true)));
        return false;
      }
      return true;
    }
    if (!_auth.isAuthenticated) {
      _auth.destination = newState.toUrl();
      scheduleMicrotask(() => router.navigate(RoutePaths.login.toUrl(), NavigationParams(replace: true)));
      return false;
    }
    activated.add(component);
    return true;
  }
}

AuthGuard createAuthGuard() => AuthGuard(inject<AuthService>(AuthService), inject<Injector>(Injector));

/// The providers of the application, minus the router's.
const appProviders = <Provider>[
  ClassProvider(AuthService, AuthService.new),
  ClassProvider(AuthGuard, createAuthGuard),
  ExistingProvider(RouterHook, AuthGuard),
];

@Component(
  selector: 'app',
  template: '''
    <nav>
      <a id="home-link" [routerLink]="homeUrl" routerLinkActive="active">Home</a>
      <a id="processo-link" [routerLink]="processoUrl" [routerLinkActive]="['active', 'current']">Processo</a>
    </nav>
    <main><router-outlet [routes]="routes"></router-outlet></main>
  ''',
  changeDetection: ChangeDetectionStrategy.eager,
  imports: [RouterLink, RouterLinkActive, RouterOutlet],
)
class AppComponent implements OnDestroy {
  AppComponent(this.router) {
    _subscriptions.add(router.onRouteActivated.listen(activations.add));
    _subscriptions.add(router.onNavigationStart.listen(navigationStarts.add));
  }

  final Router router;
  final routes = Routes.all;
  final homeUrl = RoutePaths.home.toUrl();
  final processoUrl = RoutePaths.processo.toUrl(parameters: {'id': '42'}, queryParameters: {'aba': 'anexos'});

  final activations = <RouterState>[];
  final navigationStarts = <String>[];
  final _subscriptions = <StreamSubscription<Object>>[];

  @override
  void ngOnDestroy() {
    for (final s in _subscriptions) {
      s.cancel();
    }
  }
}

@Component(selector: 'login-page', changeDetection: ChangeDetectionStrategy.eager, template: 'Login page')
class LoginPage implements OnActivate {
  RouterState? state;

  @override
  void onActivate(RouterState? previous, RouterState current) => state = current;
}

@Component(
  selector: 'shell-page',
  template: '<div class="shell">Shell <router-outlet [routes]="routes"></router-outlet></div>',
  changeDetection: ChangeDetectionStrategy.eager,
  imports: [RouterOutlet],
)
class ShellPage implements CanReuse {
  final routes = Routes.allPrivate;

  /// The shell stays while navigating between its pages.
  @override
  Future<bool> canReuse(RouterState current, RouterState next) async => true;
}

@Component(selector: 'home-page', changeDetection: ChangeDetectionStrategy.eager, template: 'Home page')
class HomePage {}

@Component(selector: 'processo-page', changeDetection: ChangeDetectionStrategy.eager, template: 'Processo {{id}}')
class ProcessoPage implements OnActivate, CanReuse, OnDeactivate {
  static final instances = <ProcessoPage>[];

  ProcessoPage() {
    instances.add(this);
  }

  String? id;
  Map<String, String> queryParameters = const {};
  String fragment = '';
  var deactivations = 0;

  @override
  void onActivate(RouterState? previous, RouterState current) {
    id = current.parameters['id'];
    queryParameters = current.queryParameters;
    fragment = current.fragment;
  }

  @override
  void onDeactivate(RouterState current, RouterState next) => deactivations++;

  @override
  Future<bool> canReuse(RouterState current, RouterState next) async => true;
}
