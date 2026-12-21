/// The ngx_next router: a port of `@angular/router` (Angular v22), plus the
/// `Location` services of `@angular/common` it builds on.
///
/// ```dart
/// final routes = <Route>[
///   Route(path: '', component: homeDef),
///   Route(path: 'hero/:id', component: heroDef, canActivate: [authGuard]),
///   Route(path: 'admin', loadChildren: () async => (await loadAdmin()).routes),
///   Route(path: '**', redirectTo: ''),
/// ];
/// providers: [provideRouter(routes, [withComponentInputBinding()])]
/// ```
///
/// ## RxJS → Dart mapping
///
/// * `Observable`s of the router are synchronous, multicast [Stream]s with
///   RxJS ordering and re-entrancy: [Router.events], the `ActivatedRoute`
///   streams (`params`, `queryParams`, `data`, `url`, `fragment`, `title`,
///   `paramMap`, `queryParamMap`). The `ActivatedRoute` streams replay the
///   current value like a `BehaviorSubject`, in a microtask after `listen`
///   (Dart streams never deliver from inside `listen`); read the current
///   value synchronously from `snapshot` or the signal accessors.
/// * Signals are exposed where Angular v22 has them
///   ([Router.currentNavigation], [Router.lastSuccessfulNavigation],
///   `ActivatedRoute.paramsSignal`/`queryParamsSignal`/`dataSignal`/
///   `fragmentSignal`/`paramMapSignal`/`queryParamMapSignal`/`pending`,
///   [isActive]).
/// * Guards, resolvers, `redirectTo` functions and lazy loaders return a
///   value, a `Future`, or a `Stream` (`MaybeAsync`); a `Stream` behaves
///   like an `Observable` (guards take the first value, resolvers the
///   first value too, an empty stream cancels/skips as in Angular).
/// * Navigation results are `Future<bool>` (Angular's `Promise<boolean>`).
/// * `PreloadingStrategy.preload` returns a `Future`.
/// * Event ordering, navigation cancellation (`NavigationCancel` with
///   `SupersededByNewNavigation` when a navigation starts from an event
///   listener, `GuardRejected`, `NoDataFromResolver`, `Redirect`...) and the
///   asynchronous boundaries (the microtask after `NavigationStart`) follow
///   Angular's `switchMap` pipeline.
///
/// ## Dart specifics
///
/// * Components are referenced by their compiled `ComponentDef` (Angular's
///   component `Type`): `Route(component: heroDef)`,
///   `loadComponent: () async => heroDef`.
/// * Class-based guards and resolvers are mapped with [mapToCanActivate],
///   [mapToResolve]... (Angular's `mapTo*` helpers).
/// * `undefined` does not exist: optional values are `null`, and options
///   that Angular distinguishes by `undefined` use named defaults.
library;

export 'src/common/location/location.dart' hide LocationUrlChangeListeners;
export 'src/common/location/location_strategy.dart';
export 'src/common/location/platform_location.dart';
export 'src/common/location/server_platform_location.dart' show ServerPlatformLocation, defaultServerOrigin;
export 'src/common/location/viewport_scroller.dart';
export 'src/common/navigation/platform_navigation.dart' hide navigationUnset, registerPlatformNavigation;
export 'src/router/router_library.dart'
    hide
        AbortController,
        AbortError,
        AbortSignal,
        ActivateRoutes,
        AfterPreactivation,
        BeforeActivateRoutes,
        BeforeRoutesRecognized,
        DetachedRouteHandleInternal,
        EmptyError,
        ErrorBoundaryHandler,
        HistoryStateManager,
        // Internal (Angular's ɵloadChildren and the release of the blocking
        // initial navigation): for the route extraction of server rendering.
        loadRouteChildren,
        releaseBlockingInitialNavigation,
        NavigationCancelingError,
        NavigationDeferredHandle,
        NavigationStateManager,
        NavigationTransition,
        NavigationTransitions,
        OutletInjector,
        ROUTER_ERROR_BOUNDARY_HANDLER,
        ROUTER_RESOURCES_FEATURE,
        ReactiveRouterState,
        RedirectRequest,
        RouteInjectorCleanup,
        RoutedComponentInputBinder,
        RouterConfigLoader,
        RouterErrorBoundaryHandler,
        RouterErrorCode,
        RouterResourcesFeatureImpl,
        RouterResourcesFeatureImplementation,
        RouterScroller,
        StateManager,
        Tree,
        TreeNode,
        advanceActivatedRoute,
        createEmptyState,
        createEmptyStateSnapshot,
        createPreMatchRouteSnapshot,
        createRoot,
        createSegmentGroupFromRoute,
        createUrlTreeFromSegmentGroup,
        debugRecognize,
        decode,
        decodeQuery,
        encodeUriFragment,
        encodeUriQuery,
        encodeUriSegment,
        equalArraysOrString,
        equalParamsAndUrlSegments,
        equalPath,
        equalSegments,
        firstValueFrom,
        getLoadedComponent,
        getLoadedInjector,
        getLoadedRoutes,
        getOrCreateRouteInjectorIfNeeded,
        getOutlet,
        getProvidersInjector,
        hasStaticTitle,
        isBrowserTriggeredNavigation,
        isEmptyError,
        isNavigationCancelingError,
        isPublicRouterEvent,
        isRedirectingNavigationCancelingError,
        jsString,
        last,
        mapChildrenIntoArray,
        navigationCancelingError,
        redirectingNavigationError,
        resetMissingErrorBoundariesWarning,
        routeInjectorCleanup,
        routerResource,
        serializePath,
        serializePaths,
        shallowEqual,
        shallowEqualArrays,
        sortByMatchingOutlets,
        squashSegmentGroup,
        standardizeConfig,
        validateConfig,
        wrapIntoFutureOr;
