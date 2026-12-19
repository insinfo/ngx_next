part of 'router_library.dart';

// Port of angular/packages/router/src/models.ts,
// utils/functional_guards.ts and the route helpers of utils/config.ts.

/// How to handle a navigation request to the current URL
/// (Angular's `OnSameUrlNavigation`).
enum OnSameUrlNavigation {
  /// Navigate again (re-run guards/resolvers as configured by
  /// [Route.runGuardsAndResolvers]).
  reload,

  /// Skip the navigation (the default).
  ignore,
}

/// How a route path is matched (Angular's `pathMatch`).
enum PathMatch {
  /// Match if the URL *starts with* the route path (default).
  prefix,

  /// Match against the entire URL.
  full,
}

/// How to handle query parameters in a router link (Angular's
/// `QueryParamsHandling`; `''` maps to `null`).
enum QueryParamsHandling {
  /// Merge new parameters with current parameters (new values win).
  merge,

  /// Preserve current parameters.
  preserve,

  /// Replace current parameters with new parameters (default).
  replace,
}

/// Creates the resources of a route (see [Route.resources]).
typedef RouteResourcesFn = FutureOr<ResourceResult> Function(ResourceContext context);

/// The result of a guard: `bool`, [UrlTree] or [RedirectCommand]
/// (Angular's `GuardResult`).
typedef GuardResult = Object;

/// A value that may be synchronous, a [Future] or a [Stream] (first value
/// used), Angular's `MaybeAsync<T>`. Documentation-only alias.
typedef MaybeAsync<T> = Object?;

/// Represents the configuration of the router (Angular's `Routes`).
typedef Routes = List<Route>;

/// Static and resolved data of a route (Angular's `Data`). Keys are
/// usually strings; [RouteTitleKey] stores the resolved title.
typedef Data = Map<Object, Object?>;

/// The resolvers of a route, by data key (Angular's `ResolveData`). Use
/// [mapToResolve] for class-based resolvers.
typedef ResolveData = Map<Object, ResolveFn<Object?>>;

/// Can be returned by a guard or resolver to redirect the navigation,
/// with options (Angular's `RedirectCommand`).
class RedirectCommand {
  const RedirectCommand(this.redirectTo, [this.navigationBehaviorOptions]);

  final UrlTree redirectTo;
  final NavigationBehaviorOptions? navigationBehaviorOptions;

  @override
  String toString() => 'RedirectCommand($redirectTo)';
}

/// The result of a [UrlMatcher] (Angular's `UrlMatchResult`).
class UrlMatchResult {
  const UrlMatchResult({required this.consumed, this.posParams});

  final List<UrlSegment> consumed;
  final Map<String, UrlSegment>? posParams;
}

/// A function for matching a route against URLs (Angular's `UrlMatcher`).
typedef UrlMatcher = UrlMatchResult? Function(List<UrlSegment> segments, UrlSegmentGroup group, Route route);

/// Loads the children of a route (Angular's `LoadChildrenCallback`).
/// Typically `() => lib.loadLibrary().then((_) => lib.routes)` with a
/// deferred import.
typedef LoadChildren = FutureOr<Routes> Function();

/// Loads the component of a route (Angular's `loadComponent`).
typedef LoadComponent = FutureOr<ComponentDef<Object?>> Function();

/// A function returning the redirect target of a route: a `String` (parsed
/// like `redirectTo` strings) or a [UrlTree] (absolute), possibly through a
/// Future/Stream. Runs in the injection context of the route.
typedef RedirectFunction = Object Function(PartialMatchRouteSnapshot redirectData);

/// `canActivate` guard (Angular's `CanActivateFn`). Returns a
/// `MaybeAsync<GuardResult>`.
typedef CanActivateFn = Object Function(ActivatedRouteSnapshot route, RouterStateSnapshot state);

/// `canActivateChild` guard (Angular's `CanActivateChildFn`).
typedef CanActivateChildFn = Object Function(ActivatedRouteSnapshot childRoute, RouterStateSnapshot state);

/// `canDeactivate` guard (Angular's `CanDeactivateFn<T>`).
///
/// [Route.canDeactivate] holds `CanDeactivateFn<Never>` so guards declared
/// for any component type can be listed; the router calls them with the
/// component instance.
typedef CanDeactivateFn<T> = Object Function(
    T component, ActivatedRouteSnapshot currentRoute, RouterStateSnapshot currentState, RouterStateSnapshot nextState);

/// `canMatch` guard (Angular's `CanMatchFn`).
typedef CanMatchFn = Object Function(
    Route route, List<UrlSegment> segments, PartialMatchRouteSnapshot currentSnapshot);

/// `canLoad` guard (deprecated in Angular in favour of `canMatch`).
typedef CanLoadFn = Object Function(Route route, List<UrlSegment> segments);

/// Data resolver (Angular's `ResolveFn<T>`). Returns a `MaybeAsync<T>` or a
/// [RedirectCommand].
typedef ResolveFn<T> = Object? Function(ActivatedRouteSnapshot route, RouterStateSnapshot state);

/// Class-based `canActivate` guard; use with [mapToCanActivate].
abstract interface class CanActivate {
  Object canActivate(ActivatedRouteSnapshot route, RouterStateSnapshot state);
}

/// Class-based `canActivateChild` guard; use with [mapToCanActivateChild].
abstract interface class CanActivateChild {
  Object canActivateChild(ActivatedRouteSnapshot childRoute, RouterStateSnapshot state);
}

/// Class-based `canDeactivate` guard; use with [mapToCanDeactivate].
abstract interface class CanDeactivate<T> {
  Object canDeactivate(
      T component, ActivatedRouteSnapshot currentRoute, RouterStateSnapshot currentState, RouterStateSnapshot nextState);
}

/// Class-based `canMatch` guard; use with [mapToCanMatch].
abstract interface class CanMatch {
  Object canMatch(Route route, List<UrlSegment> segments, PartialMatchRouteSnapshot currentSnapshot);
}

/// Class-based `canLoad` guard; use with [mapToCanLoad].
abstract interface class CanLoad {
  Object canLoad(Route route, List<UrlSegment> segments);
}

/// Class-based resolver; use with [mapToResolve].
abstract interface class Resolve<T> {
  Object? resolve(ActivatedRouteSnapshot route, RouterStateSnapshot state);
}

/// The parts of an [ActivatedRouteSnapshot] known before a route is fully
/// matched (Angular's `PartialMatchRouteSnapshot`), passed to `canMatch`
/// guards and redirect functions.
abstract interface class PartialMatchRouteSnapshot {
  Route? get routeConfig;
  List<UrlSegment> get url;
  Params get params;
  Params get queryParams;
  String? get fragment;
  Data get data;
  String get outlet;
  String? get title;
  ParamMap get paramMap;
  ParamMap get queryParamMap;
}

/// A policy for when to run guards and resolvers on a route (Angular's
/// `RunGuardsAndResolvers`).
final class RunGuardsAndResolvers {
  const RunGuardsAndResolvers._(this._name) : predicate = null;

  /// Custom predicate: guards and resolvers run when it returns true.
  const RunGuardsAndResolvers.custom(bool Function(ActivatedRouteSnapshot from, ActivatedRouteSnapshot to) this.predicate)
      : _name = 'custom';

  final String _name;
  final bool Function(ActivatedRouteSnapshot from, ActivatedRouteSnapshot to)? predicate;

  /// Run only when path or matrix parameters change (the default).
  static const RunGuardsAndResolvers paramsChange = RunGuardsAndResolvers._('paramsChange');

  /// Run when path, matrix or query parameters change.
  static const RunGuardsAndResolvers paramsOrQueryParamsChange =
      RunGuardsAndResolvers._('paramsOrQueryParamsChange');

  /// Run when path parameters change (ignores matrix parameter changes).
  static const RunGuardsAndResolvers pathParamsChange = RunGuardsAndResolvers._('pathParamsChange');

  /// Run when path or query parameters change (ignores matrix changes).
  static const RunGuardsAndResolvers pathParamsOrQueryParamsChange =
      RunGuardsAndResolvers._('pathParamsOrQueryParamsChange');

  /// Run on every navigation.
  static const RunGuardsAndResolvers always = RunGuardsAndResolvers._('always');

  @override
  String toString() => _name;
}

const Object _noTitle = _NoValue('title');

class _NoValue {
  const _NoValue(this.name);
  final String name;
  @override
  String toString() => '<no $name>';
}

/// A configuration object that defines a single route (Angular's `Route`).
///
/// Function-valued properties use the typed function signatures above;
/// class-based guards/resolvers go through [mapToCanActivate],
/// [mapToCanActivateChild], [mapToCanDeactivate], [mapToCanMatch],
/// [mapToCanLoad] and [mapToResolve] (Angular's own recommended form).
class Route {
  Route({
    Object? title = _noTitle,
    this.path,
    this.pathMatch,
    this.matcher,
    this.component,
    this.errorComponent,
    this.loadComponent,
    this.redirectTo,
    this.outlet,
    this.canActivate,
    this.canMatch,
    this.canActivateChild,
    this.canDeactivate,
    this.canLoad,
    this.data,
    this.resolve,
    this.resources,
    this.children,
    this.loadChildren,
    this.runGuardsAndResolvers,
    this.providers,
  }) : _title = title;

  final Object? _title;

  /// The title of the page: a `String`, a [ResolveFn] returning a String,
  /// or null to explicitly clear an inherited title.
  Object? get title => identical(_title, _noTitle) ? null : _title;

  /// Whether `title` was given (possibly null).
  bool get hasTitle => !identical(_title, _noTitle);

  /// The path to match against (no leading slash). `**` is a wildcard;
  /// `:name` segments are parameters. Mutually exclusive with [matcher].
  final String? path;

  /// How to match [path]; defaults to [PathMatch.prefix].
  final PathMatch? pathMatch;

  /// A custom URL-matching function. Cannot be used with [path].
  final UrlMatcher? matcher;

  /// The component to instantiate when the path matches.
  final ComponentDef<Object?>? component;

  /// Component rendered in place of [component] when it throws during
  /// rendering (Angular's `errorComponent`, see [withErrorBoundaries]).
  final ComponentDef<Object?>? errorComponent;

  /// Lazily loads the component of the route.
  final LoadComponent? loadComponent;

  /// A URL (`String`) or a [RedirectFunction] to redirect to when the path
  /// matches.
  final Object? redirectTo;

  /// Name of a `RouterOutlet` where the component can be placed.
  final String? outlet;

  final List<CanActivateFn>? canActivate;
  final List<CanMatchFn>? canMatch;
  final List<CanActivateChildFn>? canActivateChild;
  final List<CanDeactivateFn<Never>>? canDeactivate;

  /// Deprecated in Angular: use [canMatch].
  final List<CanLoadFn>? canLoad;

  /// Additional developer-defined data.
  final Data? data;

  /// Resolvers, by data key.
  final ResolveData? resolve;

  /// Creates the resources of the route, when `withRouterResources` is
  /// enabled (Angular's `resources`).
  ///
  /// It runs once, in an injection context, while the route is loaded. The
  /// navigation waits for the resources to load, unless they are
  /// [nonBlocking].
  final RouteResourcesFn? resources;

  /// Child routes.
  final Routes? children;

  /// Lazily loaded child routes.
  final LoadChildren? loadChildren;

  /// When guards and resolvers run; defaults to
  /// [RunGuardsAndResolvers.paramsChange].
  final RunGuardsAndResolvers? runGuardsAndResolvers;

  /// Providers of an [EnvironmentInjector] created for this route and its
  /// children.
  final List<Object>? providers;

  // TODO(router): `Route.resources` / `withRouterResources()` need the core
  // Resource API (`resource()`), which ngx_next does not have yet.
  // TODO(router): `Route.loadConfig` (Angular-internal lazy route config,
  // with deferred route injectors) is not ported.

  // ----- router-internal state (Angular's `_` properties) -----

  /// Injector created from [providers].
  EnvironmentInjector? _injector;

  /// Routes loaded by [loadChildren].
  Routes? _loadedRoutes;

  /// Injector of the loaded routes.
  EnvironmentInjector? _loadedInjector;

  /// Component loaded by [loadComponent].
  ComponentDef<Object?>? _loadedComponent;

  Route _copyWith({ComponentDef<Object?>? component, Routes? children}) => Route(
        title: _title,
        path: path,
        pathMatch: pathMatch,
        matcher: matcher,
        component: component ?? this.component,
        errorComponent: errorComponent,
        loadComponent: loadComponent,
        redirectTo: redirectTo,
        outlet: outlet,
        canActivate: canActivate,
        canMatch: canMatch,
        canActivateChild: canActivateChild,
        canDeactivate: canDeactivate,
        canLoad: canLoad,
        data: data,
        resolve: resolve,
        resources: resources,
        children: children ?? this.children,
        loadChildren: loadChildren,
        runGuardsAndResolvers: runGuardsAndResolvers,
        providers: providers,
      )
        .._injector = _injector
        .._loadedRoutes = _loadedRoutes
        .._loadedInjector = _loadedInjector
        .._loadedComponent = _loadedComponent;

  @override
  String toString() => "Route(path: '${path ?? ''}')";
}

/// Routes and injector loaded by `loadChildren` (Angular's
/// `LoadedRouterConfig`).
class LoadedRouterConfig {
  const LoadedRouterConfig(this.routes, this.injector);
  final Routes routes;
  final EnvironmentInjector? injector;
}

/// Where scroll and focus are reset after a navigation (Angular's
/// `NavigationBehaviorOptions.scroll`/`focusReset`).
enum NavigationResetBehavior { manual, afterTransition }

/// Options that modify the [Router] navigation strategy (Angular's
/// `NavigationBehaviorOptions`).
class NavigationBehaviorOptions {
  const NavigationBehaviorOptions({
    this.onSameUrlNavigation,
    this.skipLocationChange = false,
    this.replaceUrl = false,
    this.state,
    this.info,
    this.browserUrl,
    this.scroll,
    this.focusReset,
  });

  /// How to handle a navigation to the current URL for this navigation.
  final OnSameUrlNavigation? onSameUrlNavigation;

  /// Navigates without pushing a new state into history.
  final bool skipLocationChange;

  /// Navigates while replacing the current state in history.
  final bool replaceUrl;

  /// Developer-defined state persisted to the history state.
  final Map<String, Object?>? state;

  /// Transient developer-defined information (not persisted).
  final Object? info;

  /// The URL shown in the browser (a `String` or [UrlTree]) when different
  /// from the routed URL.
  final Object? browserUrl;

  /// Scroll handling for this navigation (experimental platform navigation).
  final NavigationResetBehavior? scroll;

  /// Focus handling for this navigation (experimental platform navigation).
  final NavigationResetBehavior? focusReset;
}

/// Options that modify the [Router] URL creation (Angular's
/// `UrlCreationOptions`).
class UrlCreationOptions {
  const UrlCreationOptions({
    this.relativeTo,
    this.queryParams,
    this.fragment,
    this.queryParamsHandling,
    this.preserveFragment = false,
  });

  /// Route to use for relative navigation (null: root).
  final ActivatedRoute? relativeTo;

  /// Query parameters of the URL.
  final Params? queryParams;

  /// Fragment of the URL.
  final String? fragment;

  /// How to handle query parameters (null: the router default).
  final QueryParamsHandling? queryParamsHandling;

  /// Whether to keep the current fragment.
  final bool preserveFragment;
}

/// Options for [Router.navigate] (Angular's `NavigationExtras`): URL
/// creation and navigation behaviour options.
class NavigationExtras extends NavigationBehaviorOptions implements UrlCreationOptions {
  const NavigationExtras({
    this.relativeTo,
    this.queryParams,
    this.fragment,
    this.queryParamsHandling,
    this.preserveFragment = false,
    super.onSameUrlNavigation,
    super.skipLocationChange,
    super.replaceUrl,
    super.state,
    super.info,
    super.browserUrl,
    super.scroll,
    super.focusReset,
  });

  @override
  final ActivatedRoute? relativeTo;
  @override
  final Params? queryParams;
  @override
  final String? fragment;
  @override
  final QueryParamsHandling? queryParamsHandling;
  @override
  final bool preserveFragment;
}

// ----- functional guard helpers (utils/functional_guards.ts) -----

/// Maps class-based `CanMatch` guards (tokens resolved with `inject`) to
/// functions.
List<CanMatchFn> mapToCanMatch(List<Object> providers) => [
      for (final provider in providers)
        (route, segments, snapshot) => inject<CanMatch>(provider).canMatch(route, segments, snapshot)
    ];

/// Maps class-based `CanActivate` guards to functions.
List<CanActivateFn> mapToCanActivate(List<Object> providers) => [
      for (final provider in providers)
        (route, state) => inject<CanActivate>(provider).canActivate(route, state)
    ];

/// Maps class-based `CanActivateChild` guards to functions.
List<CanActivateChildFn> mapToCanActivateChild(List<Object> providers) => [
      for (final provider in providers)
        (route, state) => inject<CanActivateChild>(provider).canActivateChild(route, state)
    ];

/// Maps class-based `CanDeactivate<T>` guards to functions.
List<CanDeactivateFn<T>> mapToCanDeactivate<T>(List<Object> providers) => [
      for (final provider in providers)
        (T component, currentRoute, currentState, nextState) =>
            inject<CanDeactivate<T>>(provider).canDeactivate(component, currentRoute, currentState, nextState)
    ];

/// Maps class-based `CanLoad` guards to functions.
List<CanLoadFn> mapToCanLoad(List<Object> providers) => [
      for (final provider in providers) (route, segments) => inject<CanLoad>(provider).canLoad(route, segments)
    ];

/// Maps a class-based `Resolve<T>` to a function.
ResolveFn<T> mapToResolve<T>(Object provider) =>
    (route, state) => inject<Resolve<T>>(provider).resolve(route, state);

// ----- utils/config.ts -----

EnvironmentInjector getOrCreateRouteInjectorIfNeeded(Route route, EnvironmentInjector currentInjector) {
  final providers = route.providers;
  if (providers != null && route._injector == null) {
    route._injector = EnvironmentInjector(providers, currentInjector, name: 'Route: ${route.path}');
  }
  return route._injector ?? currentInjector;
}

Routes? getLoadedRoutes(Route route) => route._loadedRoutes;
EnvironmentInjector? getLoadedInjector(Route route) => route._loadedInjector;
ComponentDef<Object?>? getLoadedComponent(Route route) => route._loadedComponent;
EnvironmentInjector? getProvidersInjector(Route route) => route._injector;

/// Validates a route configuration (Angular's `validateConfig`).
void validateConfig(Routes config, [String parentPath = '']) {
  for (final route in config) {
    final fullPath = _getFullPath(parentPath, route);
    _validateNode(route, fullPath);
  }
}

Never _invalidConfig(String fullPath, String message) =>
    throw RuntimeError(RouterErrorCode.invalidRouteConfig, "Invalid configuration of route '$fullPath'$message");

void _validateNode(Route route, String fullPath) {
  // Angular mixes truthiness (`!route.redirectTo`, so `''` counts as no
  // redirect) and `=== undefined` checks; both are kept.
  final hasRedirect = route.redirectTo != null;
  final truthyRedirect = hasRedirect && route.redirectTo != '';
  if (!truthyRedirect &&
      route.component == null &&
      route.loadComponent == null &&
      route.children == null &&
      route.loadChildren == null &&
      route.outlet != null &&
      route.outlet!.isNotEmpty &&
      route.outlet != PRIMARY_OUTLET) {
    _invalidConfig(fullPath,
        ': a componentless route without children or loadChildren cannot have a named outlet set');
  }
  if (truthyRedirect && route.children != null) {
    _invalidConfig(fullPath, ': redirectTo and children cannot be used together');
  }
  if (truthyRedirect && route.loadChildren != null) {
    _invalidConfig(fullPath, ': redirectTo and loadChildren cannot be used together');
  }
  if (route.children != null && route.loadChildren != null) {
    _invalidConfig(fullPath, ': children and loadChildren cannot be used together');
  }
  if (route.component != null && route.loadComponent != null) {
    _invalidConfig(fullPath, ': component and loadComponent cannot be used together');
  }
  if (hasRedirect) {
    final redirectTo = route.redirectTo;
    if (redirectTo is! String && redirectTo is! RedirectFunction) {
      _invalidConfig(fullPath, ': redirectTo must be a String or a RedirectFunction');
    }
  }
  if (truthyRedirect) {
    if (route.component != null || route.loadComponent != null) {
      _invalidConfig(fullPath, ': redirectTo and component/loadComponent cannot be used together');
    }
    if (route.canMatch != null || route.canActivate != null) {
      throw RuntimeError(
          RouterErrorCode.invalidRouteConfig,
          "Invalid configuration of route '$fullPath': redirectTo and "
          "${route.canMatch != null ? 'canMatch' : 'canActivate'} cannot be used together."
          'Redirects happen before guards are executed.');
    }
  }
  final path = route.path;
  if (path != null && path.isNotEmpty && route.matcher != null) {
    _invalidConfig(fullPath, ': path and matcher cannot be used together');
  }
  if (!hasRedirect &&
      route.component == null &&
      route.loadComponent == null &&
      route.children == null &&
      route.loadChildren == null) {
    throw RuntimeError(
        RouterErrorCode.invalidRouteConfig,
        "Invalid configuration of route '$fullPath'. One of the following must be provided: "
        'component, loadComponent, redirectTo, children or loadChildren');
  }
  if (path == null && route.matcher == null) {
    _invalidConfig(fullPath, ': routes must have either a path or a matcher specified');
  }
  if (path != null && path.startsWith('/')) {
    _invalidConfig(fullPath, ': path cannot start with a slash');
  }
  if (path == '' && hasRedirect && route.pathMatch == null) {
    const exp = "The default value of 'pathMatch' is 'prefix', but often the intent is to use 'full'.";
    throw RuntimeError(
        RouterErrorCode.invalidRouteConfig,
        "Invalid configuration of route '{path: \"$fullPath\", redirectTo: \"${route.redirectTo}\"}': "
        "please provide 'pathMatch'. $exp");
  }
  final children = route.children;
  if (children != null) validateConfig(children, fullPath);
}

String _getFullPath(String parentPath, Route currentRoute) {
  final path = currentRoute.path;
  final hasPath = path != null && path.isNotEmpty;
  if (parentPath.isEmpty && !hasPath) return '';
  if (parentPath.isNotEmpty && !hasPath) return '$parentPath/';
  if (parentPath.isEmpty && hasPath) return path;
  return '$parentPath/$path';
}

/// The outlet of a route (`primary` when unset or empty).
String getOutlet(Route route) {
  final outlet = route.outlet;
  return outlet == null || outlet.isEmpty ? PRIMARY_OUTLET : outlet;
}

/// Routes of [outletName] first, then the others (Angular's
/// `sortByMatchingOutlets`).
Routes sortByMatchingOutlets(Routes routes, String outletName) {
  final sortedConfig = [for (final r in routes) if (getOutlet(r) == outletName) r];
  for (final r in routes) {
    if (getOutlet(r) != outletName) sortedConfig.add(r);
  }
  return sortedConfig;
}

/// Makes a copy of the config and adds any default required properties
/// (Angular's `standardizeConfig`): componentless routes with children
/// rendered in a named outlet get the [EmptyOutletComponent].
Route standardizeConfig(Route r) {
  final children = r.children?.map(standardizeConfig).toList();
  final needsEmptyOutlet = r.component == null &&
      r.loadComponent == null &&
      (children != null || r.loadChildren != null) &&
      r.outlet != null &&
      r.outlet!.isNotEmpty &&
      r.outlet != PRIMARY_OUTLET;
  if (!needsEmptyOutlet && children == null) return r;
  if (!needsEmptyOutlet && _sameRoutes(children!, r.children!)) return r;
  return r._copyWith(component: needsEmptyOutlet ? emptyOutletComponentDef : null, children: children);
}

bool _sameRoutes(Routes a, Routes b) {
  for (var i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i])) return false;
  }
  return true;
}
