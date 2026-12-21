// Port of angular/packages/router/src/provide_router.ts.
part of 'router_library.dart';

/// Sets up providers necessary to enable [Router] functionality for the
/// application. Allows to configure a set of routes as well as extra
/// features that should be enabled (Angular's `provideRouter`).
///
/// ```dart
/// final appRoutes = <Route>[];
/// await bootstrapApplication(appDef, providers: [
///   provideRouter(appRoutes, [
///     withDebugTracing(),
///     withRouterConfig(const RouterConfigOptions(paramsInheritanceStrategy: ParamsInheritanceStrategy.always)),
///   ]),
/// ]);
/// ```
EnvironmentProviders provideRouter(Routes routes, [List<RouterFeature> features = const <RouterFeature>[]]) {
  ensureRouterInjectables();
  return EnvironmentProviders(<Object>[
    ValueProvider(ROUTES, routes, multi: true),
    const FactoryProvider(ActivatedRoute, rootRoute),
    const FactoryProvider(APP_BOOTSTRAP_LISTENER, getBootstrapListener, multi: true),
    for (final feature in features) ...feature.providers,
  ]);
}

/// Registers multiple routes (Angular's `provideRoutes`, for libraries and
/// lazy configurations).
List<Object> provideRoutes(Routes routes) => <Object>[ValueProvider(ROUTES, routes, multi: true)];

/// The root [ActivatedRoute] (factory of the `ActivatedRoute` provider).
ActivatedRoute rootRoute() => inject<Router>(Router).routerState.root;

/// The kinds of router features (Angular's `RouterFeatureKind`).
enum RouterFeatureKind {
  preloadingFeature,
  debugTracingFeature,
  enabledBlockingInitialNavigationFeature,
  disabledInitialNavigationFeature,
  inMemoryScrollingFeature,
  routerConfigurationFeature,
  routerHashLocationFeature,
  navigationErrorHandlerFeature,
  componentInputBindingFeature,
  viewTransitionsFeature,
  autoCleanupInjectorsFeature,
  experimentalPlatformNavigationFeature,
  routerResourcesFeature,
  errorBoundariesFeature,

  /// ngx_next: [withServerRoutingResult].
  serverRoutingResultFeature,
}

/// Helper type to represent a Router feature (Angular's `RouterFeature`).
class RouterFeature {
  const RouterFeature(this.kind, this.providers);

  final RouterFeatureKind kind;
  final List<Object> providers;
}

/// Enables customizable scrolling behavior for router navigations (Angular's
/// `withInMemoryScrolling`).
RouterFeature withInMemoryScrolling([InMemoryScrollingOptions options = const InMemoryScrollingOptions()]) =>
    RouterFeature(RouterFeatureKind.inMemoryScrollingFeature, <Object>[
      FactoryProvider(ROUTER_SCROLLER, () => RouterScroller(options)),
    ]);

/// Uses the browser's Navigation API for the navigations of the router
/// (Angular's `withExperimentalPlatformNavigation`).
///
/// This feature is highly experimental and should not be used in production:
/// browser support is limited and in development.
///
/// * The router also handles the navigations started outside of it: links
///   without `routerLink` become navigations of the application.
/// * The browser restores the scroll position and the focus.
/// * The browser knows about the ongoing navigation, for its loading
///   indicator, stop button, accessibility announcements and performance
///   measurements.
///
/// It replaces [Location] by an implementation that uses the Navigation API,
/// so `provideLocationMocks()` cannot be used with it.
///
/// @experimental
RouterFeature withExperimentalPlatformNavigation() {
  registerPlatformNavigation();
  return RouterFeature(RouterFeatureKind.experimentalPlatformNavigationFeature, <Object>[
    const ClassProvider(NavigationStateManager, NavigationStateManager.new),
    const ExistingProvider(StateManager, NavigationStateManager),
    const ClassProvider(Location, NavigationAdapterForLocation.new),
    if (ngDevModeEnabled) provideEnvironmentInitializer(_checkPlatformNavigationLocation),
  ]);
}

void _checkPlatformNavigationLocation() {
  final location = inject<Location>(Location);
  if (location is NavigationAdapterForLocation) return;
  final name = '${location.runtimeType}';
  throw StateError("'withExperimentalPlatformNavigation' provides a 'Location' implementation that ensures navigation "
      'APIs are consistently used. An instance of $name was found instead.'
      "${name == 'SpyLocation' ? " 'provideLocationMocks' was likely used. 'withExperimentalPlatformNavigation' does "
          'not work with it because it overrides the Location implementation.' : ''}");
}

/// The bootstrap listener of `provideRouter`: starts the initial navigation
/// (unless blocking or disabled), the preloader and the scroller once the
/// root component is bootstrapped (Angular's `getBootstrapListener`).
void Function(ComponentRef<Object?>) getBootstrapListener() {
  final injector = inject<Injector>(Injector);
  return (bootstrappedComponentRef) {
    final ref = injector.get<ApplicationRef>(ApplicationRef);
    if (ref.components.isEmpty || !identical(bootstrappedComponentRef, ref.components[0])) return;

    final router = injector.get<Router>(Router);
    final bootstrapDone = injector.get<_BootstrapDone>(_BOOTSTRAP_DONE);

    if (injector.get<InitialNavigation>(_INITIAL_NAVIGATION) == InitialNavigation.enabledNonBlocking) {
      router.initialNavigation();
    }

    injector.get<RouterPreloader?>(_ROUTER_PRELOADER, optional: true)?.setUpPreloading();
    injector.get<RouterScroller?>(ROUTER_SCROLLER, optional: true)?.init();
    router.resetRootComponentType(ref.components[0].def);
    if (!bootstrapDone.closed) bootstrapDone.complete();
  };
}

/// Signals that the root component was bootstrapped (Angular's
/// `BOOTSTRAP_DONE` subject).
class _BootstrapDone {
  final Completer<void> _completer = Completer<void>();

  bool get closed => _completer.isCompleted;

  Future<void> get future => _completer.future;

  void complete() => _completer.complete();
}

_BootstrapDone _createBootstrapDone() => _BootstrapDone();

/// Ends the bootstrap phase of the blocking initial navigation of the
/// application of [injector], whose root component is not bootstrapped: the
/// extraction of the routes of @angular/ssr does it with
/// `navigationTransitions.afterPreactivation()?.next?.()`.
void releaseBlockingInitialNavigation(Injector injector) {
  final done = injector.get<_BootstrapDone?>(_BOOTSTRAP_DONE, optional: true);
  if (done != null && !done.closed) done.complete();
}

/// A subject used to indicate that the bootstrapping phase is done. When
/// initial navigation is `enabledBlocking`, the first navigation waits until
/// bootstrapping is finished before continuing to the activation phase.
const InjectionToken<_BootstrapDone> _BOOTSTRAP_DONE =
    InjectionToken<_BootstrapDone>('bootstrap done indicator', factory: _createBootstrapDone);

InitialNavigation _defaultInitialNavigation() => InitialNavigation.enabledNonBlocking;

const InjectionToken<InitialNavigation> _INITIAL_NAVIGATION =
    InjectionToken<InitialNavigation>('initial navigation', factory: _defaultInitialNavigation);

/// Configures initial navigation to start before the root component is
/// created (Angular's `withEnabledBlockingInitialNavigation`).
///
/// The bootstrap is blocked until the initial navigation is complete. This
/// should be set in case you use server-side rendering, but do not enable
/// hydration for your application.
RouterFeature withEnabledBlockingInitialNavigation() =>
    RouterFeature(RouterFeatureKind.enabledBlockingInitialNavigationFeature, <Object>[
      const ValueProvider(IS_ENABLED_BLOCKING_INITIAL_NAVIGATION, true),
      const ValueProvider(_INITIAL_NAVIGATION, InitialNavigation.enabledBlocking),
      provideAppInitializer(_blockingInitialNavigationInitializer),
    ]);

Future<void> _blockingInitialNavigationInitializer() async {
  final injector = inject<EnvironmentInjector>(EnvironmentInjector);
  final locationInitialized = injector.get<Future<Object?>?>(LOCATION_INITIALIZED, optional: true);
  if (locationInitialized != null) await locationInitialized;
  if (injector.destroyed) return;
  final completer = Completer<void>();
  void resolve() {
    if (!completer.isCompleted) completer.complete();
  }

  final router = injector.get<Router>(Router);
  final bootstrapDone = injector.get<_BootstrapDone>(_BOOTSTRAP_DONE);
  afterNextNavigation(router, resolve);
  injector.get<NavigationTransitions>(NavigationTransitions).afterPreactivation = () {
    // Unblock the application initialization (and so the bootstrap), then
    // wait for the root component to be bootstrapped before activating the
    // routes.
    resolve();
    return bootstrapDone.closed ? null : bootstrapDone.future;
  };
  router.initialNavigation();
  return completer.future;
}

/// Disables initial navigation (Angular's `withDisabledInitialNavigation`).
///
/// Use if there is a reason to have more control over when the router
/// starts its initial navigation due to some complex initialization logic.
RouterFeature withDisabledInitialNavigation() =>
    RouterFeature(RouterFeatureKind.disabledInitialNavigationFeature, <Object>[
      provideAppInitializer(() {
        inject<Router>(Router).setUpLocationChangeListener();
      }),
      const ValueProvider(_INITIAL_NAVIGATION, InitialNavigation.disabled),
    ]);

/// Enables logging of all internal navigation events to the console (Angular's
/// `withDebugTracing`). Has no effect when `ngDevModeEnabled` is false.
RouterFeature withDebugTracing() => RouterFeature(RouterFeatureKind.debugTracingFeature, <Object>[
      if (ngDevModeEnabled)
        EnvironmentInitializer(() {
          final router = inject<Router>(Router);
          router.events.listen((e) {
            // ignore: avoid_print
            print('Router Event: ${e.runtimeType}');
            // ignore: avoid_print
            print(stringifyEvent(e));
            // ignore: avoid_print
            print(e);
          });
        }),
    ]);

const InjectionToken<RouterPreloader> _ROUTER_PRELOADER = InjectionToken<RouterPreloader>('router preloader');

/// Allows to configure a preloading strategy to use (Angular's
/// `withPreloading`): [preloadingStrategy] is a DI token of a
/// [PreloadingStrategy] (e.g. [PreloadAllModules]) or an instance.
RouterFeature withPreloading(Object preloadingStrategy) =>
    RouterFeature(RouterFeatureKind.preloadingFeature, <Object>[
      const ExistingProvider(_ROUTER_PRELOADER, RouterPreloader),
      if (preloadingStrategy is PreloadingStrategy)
        ValueProvider(PreloadingStrategy, preloadingStrategy)
      else
        ExistingProvider(PreloadingStrategy, preloadingStrategy),
    ]);

/// Allows to provide extra parameters to configure Router (Angular's
/// `withRouterConfig`).
RouterFeature withRouterConfig(RouterConfigOptions options) =>
    RouterFeature(RouterFeatureKind.routerConfigurationFeature, <Object>[
      ValueProvider(ROUTER_CONFIGURATION, options),
    ]);

/// Provides the location strategy that uses the URL fragment instead of the
/// history API (Angular's `withHashLocation`).
RouterFeature withHashLocation() => const RouterFeature(RouterFeatureKind.routerHashLocationFeature, <Object>[
      ClassProvider(LocationStrategy, HashLocationStrategy.fromInjector),
    ]);

/// Provides a function which is called when a navigation error occurs
/// (Angular's `withNavigationErrorHandler`).
///
/// The handler runs in an injection context. It may return a
/// [RedirectCommand] to convert the error into a redirect.
RouterFeature withNavigationErrorHandler(NavigationErrorHandler handler) =>
    RouterFeature(RouterFeatureKind.navigationErrorHandlerFeature, <Object>[
      ValueProvider(NAVIGATION_ERROR_HANDLER, handler),
    ]);

/// Enables automatic destruction of unused route injectors (Angular's
/// `withAutoCleanupInjectors`).
RouterFeature withAutoCleanupInjectors() =>
    const RouterFeature(RouterFeatureKind.autoCleanupInjectorsFeature, <Object>[
      ValueProvider(ROUTE_INJECTOR_CLEANUP, routeInjectorCleanup),
    ]);

/// Alias of [withAutoCleanupInjectors] (Angular's
/// `withExperimentalAutoCleanupInjectors`).
RouterFeature withExperimentalAutoCleanupInjectors() => withAutoCleanupInjectors();

/// Enables binding information from the [Router] state directly to the
/// inputs of the component in [Route] configurations (Angular's
/// `withComponentInputBinding`).
RouterFeature withComponentInputBinding(
        [ComponentInputBindingOptions options = const ComponentInputBindingOptions()]) =>
    RouterFeature(RouterFeatureKind.componentInputBindingFeature, <Object>[
      FactoryProvider(
          INPUT_BINDER,
          () => RoutedComponentInputBinder(
              options, inject<RouterResourcesFeatureImplementation?>(ROUTER_RESOURCES_FEATURE, optional: true))),
    ]);

/// Enables view transitions in the Router by running the route activation
/// and deactivation inside of `document.startViewTransition` (Angular's
/// `withViewTransitions`). Navigations are not delayed when the browser
/// does not support view transitions beyond one macrotask.
RouterFeature withViewTransitions([ViewTransitionsFeatureOptions? options]) =>
    RouterFeature(RouterFeatureKind.viewTransitionsFeature, <Object>[
      const ValueProvider(CREATE_VIEW_TRANSITION, createViewTransition),
      FactoryProvider(
          VIEW_TRANSITION_OPTIONS,
          () => ViewTransitionOptions(
                skipNextTransition: options?.skipInitialTransition ?? false,
                onViewTransitionCreated: options?.onViewTransitionCreated,
              )),
    ]);

/// Enables the [Route.resources] of the routes (Angular's
/// `withRouterResources`).
///
/// ```dart
/// final routes = [
///   Route(path: 'user/:id', component: UserNgDef, resources: (ctx) => {
///     'user': resource(
///       params: (_) => ctx.params()['id'],
///       loader: (request) => fetchUser(request.params as String),
///     ),
///   }),
/// ];
/// provideRouter(routes, [withRouterResources(), withComponentInputBinding()])
/// ```
RouterFeature withRouterResources() => const RouterFeature(RouterFeatureKind.routerResourcesFeature, <Object>[
      ValueProvider(ROUTER_RESOURCES_FEATURE, RouterResourcesFeatureImpl()),
    ]);

/// Options of the router error boundaries (Angular's `ErrorBoundaryOptions`,
/// see [withErrorBoundaries]).
class ErrorBoundaryOptions {
  const ErrorBoundaryOptions({this.defaultErrorComponent, this.onError});

  /// The component rendered when an error occurs in a route that does not have
  /// its own `errorComponent`.
  final ComponentDef<Object?>? defaultErrorComponent;

  /// Called when a route-level error is caught by the router error boundaries.
  ///
  /// It runs in the root injection context, so it can use `inject` to get the
  /// providers available at the root of the application. The details are null
  /// when the creation of the component failed.
  final void Function(Object error, ErrorDetails? details)? onError;
}

/// Enables error boundaries in the router (Angular's `withErrorBoundaries`).
///
/// The router outlets become error boundaries: the `errorComponent` of the
/// route is rendered in place of a component that failed, and receives the
/// caught error in its `error` input (if it has one). A [RedirectCommand]
/// thrown by a routed component starts a navigation.
///
/// ```dart
/// provideRouter(routes, [
///   withErrorBoundaries(ErrorBoundaryOptions(defaultErrorComponent: GlobalErrorNgDef)),
/// ])
/// ```
RouterFeature withErrorBoundaries([ErrorBoundaryOptions options = const ErrorBoundaryOptions()]) =>
    RouterFeature(RouterFeatureKind.errorBoundariesFeature, <Object>[
      FactoryProvider(
          ROUTER_ERROR_BOUNDARY_HANDLER,
          () => ErrorBoundaryHandler(
              inject<Router>(Router), inject<EnvironmentInjector>(EnvironmentInjector), options)),
    ]);
