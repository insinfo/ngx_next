part of 'router_library.dart';

// Port of angular/packages/router/src/router_config.ts,
// url_handling_strategy.ts, page_title_strategy.ts and
// router_config_loader.ts.

/// How to handle a canceled navigation (Angular's
/// `canceledNavigationResolution`).
enum CanceledNavigationResolution {
  /// Replace the browser URL with the current router URL (default).
  replace,

  /// Restore the browser history position by computing the page offset
  /// (`historyGo`).
  computed,
}

/// When the router updates the browser URL (Angular's `urlUpdateStrategy`).
enum UrlUpdateStrategy {
  /// After a successful navigation (default).
  deferred,

  /// At the beginning of the navigation.
  eager,
}

/// The initial navigation mode (Angular's `InitialNavigation`).
enum InitialNavigation {
  /// No initial navigation; the app must call `Router.initialNavigation`.
  disabled,

  /// The initial navigation starts before the root component is created and
  /// bootstrap is blocked until it completes (required for SSR).
  enabledBlocking,

  /// The initial navigation starts after the root component is created
  /// (default).
  enabledNonBlocking,
}

/// Anchor scrolling mode (Angular's `anchorScrolling`).
enum AnchorScrolling { disabled, enabled }

/// Scroll position restoration mode (Angular's `scrollPositionRestoration`).
enum ScrollPositionRestoration { disabled, enabled, top }

/// Which inputs a routed component's unmatched inputs get (Angular's
/// `ComponentInputBindingOptions.unmatchedInputBehavior`).
enum UnmatchedInputBehavior { alwaysUndefined, undefinedIfStale }

/// Options of `withComponentInputBinding` (Angular's
/// `ComponentInputBindingOptions`).
class ComponentInputBindingOptions {
  const ComponentInputBindingOptions({this.queryParams = true, this.unmatchedInputBehavior});

  /// Whether query parameters are bound to inputs (default true).
  final bool queryParams;

  final UnmatchedInputBehavior? unmatchedInputBehavior;
}

/// Router configuration options (Angular's `RouterConfigOptions`).
class RouterConfigOptions {
  const RouterConfigOptions({
    this.canceledNavigationResolution,
    this.onSameUrlNavigation,
    this.paramsInheritanceStrategy,
    this.urlUpdateStrategy,
    this.defaultQueryParamsHandling,
    this.resolveNavigationPromiseOnError = false,
  });

  final CanceledNavigationResolution? canceledNavigationResolution;
  final OnSameUrlNavigation? onSameUrlNavigation;
  final ParamsInheritanceStrategy? paramsInheritanceStrategy;
  final UrlUpdateStrategy? urlUpdateStrategy;

  /// Default query params handling of `createUrlTree`/links.
  final QueryParamsHandling? defaultQueryParamsHandling;

  /// When true, the navigation Future resolves to false instead of failing
  /// with the error.
  final bool resolveNavigationPromiseOnError;
}

/// In-memory scrolling options (Angular's `InMemoryScrollingOptions`).
class InMemoryScrollingOptions {
  const InMemoryScrollingOptions({this.anchorScrolling, this.scrollPositionRestoration});

  final AnchorScrolling? anchorScrolling;
  final ScrollPositionRestoration? scrollPositionRestoration;
}

/// All router options (Angular's `ExtraOptions`, value of
/// [ROUTER_CONFIGURATION]).
class ExtraOptions extends RouterConfigOptions implements InMemoryScrollingOptions {
  const ExtraOptions({
    super.canceledNavigationResolution,
    super.onSameUrlNavigation,
    super.paramsInheritanceStrategy,
    super.urlUpdateStrategy,
    super.defaultQueryParamsHandling,
    super.resolveNavigationPromiseOnError,
    this.anchorScrolling,
    this.scrollPositionRestoration,
    this.enableTracing = false,
    this.useHash = false,
    this.initialNavigation,
    this.bindToComponentInputs,
    this.enableViewTransitions = false,
    this.errorHandler,
    this.preloadingStrategy,
    this.scrollOffset,
  });

  @override
  final AnchorScrolling? anchorScrolling;
  @override
  final ScrollPositionRestoration? scrollPositionRestoration;
  final bool enableTracing;
  final bool useHash;
  final InitialNavigation? initialNavigation;

  /// `bool` or [ComponentInputBindingOptions].
  final Object? bindToComponentInputs;
  final bool enableViewTransitions;
  final Object? Function(Object error)? errorHandler;

  /// A [PreloadingStrategy] token.
  final Object? preloadingStrategy;

  /// `[x, y]` or `List<num> Function()`.
  final Object? scrollOffset;
}

RouterConfigOptions _defaultRouterConfiguration() => const RouterConfigOptions();

/// The router options (Angular's `ROUTER_CONFIGURATION`).
const InjectionToken<RouterConfigOptions> ROUTER_CONFIGURATION =
    InjectionToken<RouterConfigOptions>('router config', factory: _defaultRouterConfiguration);

// ----- url_handling_strategy.ts -----

/// Provides a way to migrate AngularJS applications to Angular (Angular's
/// `UrlHandlingStrategy`).
abstract class UrlHandlingStrategy {
  /// Whether the router should process the URL.
  bool shouldProcessUrl(UrlTree url);

  /// Extracts the part of the URL that should be handled by the router.
  UrlTree extract(UrlTree url);

  /// Merges the URL fragment with the rest of the URL.
  UrlTree merge(UrlTree newUrlPart, UrlTree rawUrl);
}

/// Processes all URLs.
class DefaultUrlHandlingStrategy implements UrlHandlingStrategy {
  const DefaultUrlHandlingStrategy();

  @override
  bool shouldProcessUrl(UrlTree url) => true;

  @override
  UrlTree extract(UrlTree url) => url;

  @override
  UrlTree merge(UrlTree newUrlPart, UrlTree wholeUrl) => newUrlPart;
}

// ----- page_title_strategy.ts -----

/// Sets the page title after a successful navigation (Angular's
/// `TitleStrategy`).
abstract class TitleStrategy {
  /// Performs the application title update.
  void updateTitle(RouterStateSnapshot snapshot);

  /// The title of the deepest primary route.
  String? buildTitle(RouterStateSnapshot snapshot) {
    String? pageTitle;
    ActivatedRouteSnapshot? route = snapshot.root;
    while (route != null) {
      pageTitle = getResolvedTitleForRoute(route) ?? pageTitle;
      ActivatedRouteSnapshot? next;
      for (final child in route.children) {
        if (child.outlet == PRIMARY_OUTLET) {
          next = child;
          break;
        }
      }
      route = next;
    }
    return pageTitle;
  }

  /// The resolved title of [snapshot] (`data[RouteTitleKey]`).
  String? getResolvedTitleForRoute(ActivatedRouteSnapshot snapshot) => snapshot.data[RouteTitleKey] as String?;
}

/// The default [TitleStrategy]: sets the document title with [Title].
class DefaultTitleStrategy extends TitleStrategy {
  DefaultTitleStrategy(this.title);

  factory DefaultTitleStrategy.fromInjector() {
    final title = inject<Title?>(Title, optional: true);
    if (title != null) return DefaultTitleStrategy(title);
    final dom = inject<DomAdapter?>(DomAdapter, optional: true);
    return DefaultTitleStrategy(dom == null ? null : Title(dom));
  }

  /// Null when no document is available (plain injector tests).
  final Title? title;

  @override
  void updateTitle(RouterStateSnapshot snapshot) {
    final t = buildTitle(snapshot);
    if (t != null) title?.setTitle(t);
  }
}

// ----- router_config_loader.ts -----

/// The routes of the application (multi provider; Angular's `ROUTES`).
const InjectionToken<List<Object?>> ROUTES = InjectionToken<List<Object?>>('ROUTES');

/// Loads lazy components and children, sharing in-flight loads (Angular's
/// `RouterConfigLoader`).
class RouterConfigLoader {
  RouterConfigLoader();

  final Expando<Future<ComponentDef<Object?>>> _componentLoaders = Expando();
  final Expando<Future<LoadedRouterConfig>> _childrenLoaders = Expando();

  void Function(Route r)? onLoadStartListener;
  void Function(Route r)? onLoadEndListener;

  Future<ComponentDef<Object?>> loadComponent(EnvironmentInjector injector, Route route) {
    final existing = _componentLoaders[route];
    if (existing != null) return existing;
    final loadedComponent = route._loadedComponent;
    if (loadedComponent != null) return Future.value(loadedComponent);
    onLoadStartListener?.call(route);
    final loader = () async {
      try {
        final component = await runInInjectionContext(injector, () => route.loadComponent!());
        onLoadEndListener?.call(route);
        route._loadedComponent = component;
        return component;
      } finally {
        _componentLoaders[route] = null;
      }
    }();
    _componentLoaders[route] = loader;
    return loader;
  }

  Future<LoadedRouterConfig> loadChildren(Injector parentInjector, Route route) {
    final existing = _childrenLoaders[route];
    if (existing != null) return existing;
    final loadedRoutes = route._loadedRoutes;
    if (loadedRoutes != null) return Future.value(LoadedRouterConfig(loadedRoutes, route._loadedInjector));
    onLoadStartListener?.call(route);
    final loader = () async {
      try {
        final result = await _loadChildren(route, parentInjector, onLoadEndListener);
        route._loadedRoutes = result.routes;
        route._loadedInjector = result.injector;
        return result;
      } finally {
        _childrenLoaders[route] = null;
      }
    }();
    _childrenLoaders[route] = loader;
    return loader;
  }
}

/// Loads the children of [route] in [parentInjector] (Angular's
/// `ɵloadChildren`), for the extraction of the routes of @angular/ssr.
Future<LoadedRouterConfig> loadRouteChildren(Route route, Injector parentInjector) =>
    _loadChildren(route, parentInjector, null);

Future<LoadedRouterConfig> _loadChildren(
    Route route, Injector parentInjector, void Function(Route r)? onLoadEndListener) async {
  final rawRoutes = await runInInjectionContext(parentInjector, () => route.loadChildren!());
  onLoadEndListener?.call(route);
  // When loading a standalone set of routes there is no NgModule injector
  // (Dart has no NgModules): routes providers create their own injectors.
  final routes = rawRoutes.map(standardizeConfig).toList();
  if (ngDevModeEnabled) validateConfig(routes, route.path ?? '');
  return LoadedRouterConfig(routes, null);
}
