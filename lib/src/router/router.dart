part of 'router_library.dart';

// Port of angular/packages/router/src/router.ts,
// statemanager/state_manager.ts and route_injector_cleanup.ts.

/// Keys of the router's history state.
const String _navigationIdKey = 'navigationId';
const String _routerPageIdKey = 'ɵrouterPageId';
const String _routerUrlKey = 'ɵrouterUrl';

RestoredState? _asRestoredState(Object? state) {
  if (state is Map<String, Object?>) return state;
  if (state is Map) return {for (final e in state.entries) '${e.key}': e.value};
  return null;
}

/// Handles the URL/history side effects of navigations (Angular's
/// `StateManager`). Defaults to [HistoryStateManager].
abstract class StateManager {
  StateManager()
      : urlSerializer = inject<UrlSerializer>(UrlSerializer),
        _options = inject<RouterConfigOptions?>(ROUTER_CONFIGURATION, optional: true) ?? const RouterConfigOptions(),
        location = inject<Location>(Location),
        urlHandlingStrategy = inject<UrlHandlingStrategy>(UrlHandlingStrategy),
        _routerStateInit = createEmptyState(null, inject<EnvironmentInjector>(EnvironmentInjector)) {
    routerState = _routerStateInit;
    _stateMemento = _createStateMemento();
  }

  final UrlSerializer urlSerializer;
  final RouterConfigOptions _options;
  late final CanceledNavigationResolution canceledNavigationResolution =
      _options.canceledNavigationResolution ?? CanceledNavigationResolution.replace;
  Location location;
  UrlHandlingStrategy urlHandlingStrategy;
  late final UrlUpdateStrategy urlUpdateStrategy = _options.urlUpdateStrategy ?? UrlUpdateStrategy.deferred;
  final RouterState _routerStateInit;

  UrlTree currentUrlTree = UrlTree();

  /// The [UrlTree] of the current router state.
  UrlTree getCurrentUrlTree() => currentUrlTree;

  late UrlTree rawUrlTree = currentUrlTree;

  /// The raw URL tree (including parts not handled by the
  /// `UrlHandlingStrategy`).
  UrlTree getRawUrlTree() => rawUrlTree;

  String createBrowserPath(Navigation navigation) {
    final finalUrl = navigation.finalUrl;
    final rawUrl = finalUrl != null ? urlHandlingStrategy.merge(finalUrl, navigation.initialUrl) : navigation.initialUrl;
    final url = navigation.targetBrowserUrl ?? rawUrl;
    return urlSerializer.serialize(url);
  }

  Map<String, Object?> routerUrlState(Navigation? navigation) {
    if (navigation?.targetBrowserUrl == null || navigation?.finalUrl == null) return {};
    return {_routerUrlKey: urlSerializer.serialize(navigation!.finalUrl!)};
  }

  void commitTransition(Navigation navigation) {
    final finalUrl = navigation.finalUrl;
    final targetRouterState = navigation.targetRouterState;
    if (finalUrl != null && targetRouterState != null) {
      currentUrlTree = finalUrl;
      rawUrlTree = urlHandlingStrategy.merge(finalUrl, navigation.initialUrl);
      routerState = targetRouterState;
    } else {
      rawUrlTree = navigation.initialUrl;
    }
  }

  late RouterState routerState;

  /// The current router state.
  RouterState getRouterState() => routerState;

  late _StateMemento _stateMemento;

  _StateMemento get stateMemento => _stateMemento;

  void updateStateMemento() => _stateMemento = _createStateMemento();

  _StateMemento _createStateMemento() => _StateMemento(rawUrlTree, currentUrlTree, routerState);

  /// The state of the current history entry.
  RestoredState? restoredState() => _asRestoredState(location.getState());

  /// Registers a listener for navigations not triggered by the router
  /// (back/forward buttons...).
  StreamSubscription<Object?> registerNonRouterCurrentEntryChangeListener(
      void Function(String url, RestoredState? state, NavigationTrigger trigger, NavigationExtras extras,
              bool hasUAVisualTransition)
          listener);

  /// Handles router events for the current navigation.
  void handleRouterEvent(Object e, Navigation currentTransition);
}

class _StateMemento {
  _StateMemento(this.rawUrlTree, this.currentUrlTree, this.routerState);
  final UrlTree rawUrlTree;
  final UrlTree currentUrlTree;
  final RouterState routerState;
}

/// Updates the browser history with `Location` (Angular's
/// `HistoryStateManager`).
class HistoryStateManager extends StateManager {
  HistoryStateManager();

  /// The id of the currently active page in the router. Updated to the
  /// new page id once the navigation is completed.
  int _currentPageId = 0;
  int _lastSuccessfulId = -1;

  /// The page id of the browser's history entry (read from the history
  /// state when `canceledNavigationResolution` is computed).
  int get _browserPageId {
    if (canceledNavigationResolution != CanceledNavigationResolution.computed) return _currentPageId;
    final id = restoredState()?[_routerPageIdKey];
    return id is num ? id.toInt() : _currentPageId;
  }

  @override
  StreamSubscription<Object?> registerNonRouterCurrentEntryChangeListener(
      void Function(String url, RestoredState? state, NavigationTrigger trigger, NavigationExtras extras,
              bool hasUAVisualTransition)
          listener) {
    return location.subscribe((event) {
      if (event.type == 'popstate') {
        // The `setTimeout` was added in #12160 and is likely to support
        // Angular/AngularJS hybrid apps.
        Timer.run(() {
          listener(event.url!, _asRestoredState(event.state), NavigationTrigger.popstate,
              const NavigationExtras(replaceUrl: true), event.hasUAVisualTransition);
        });
      }
    });
  }

  @override
  void handleRouterEvent(Object e, Navigation currentTransition) {
    if (e is NavigationStart) {
      updateStateMemento();
    } else if (e is NavigationSkipped) {
      commitTransition(currentTransition);
    } else if (e is RoutesRecognized) {
      if (urlUpdateStrategy == UrlUpdateStrategy.eager) {
        if (!currentTransition.extras.skipLocationChange) {
          _setBrowserUrl(createBrowserPath(currentTransition), currentTransition);
        }
      }
    } else if (e is BeforeActivateRoutes) {
      commitTransition(currentTransition);
      if (urlUpdateStrategy == UrlUpdateStrategy.deferred && !currentTransition.extras.skipLocationChange) {
        _setBrowserUrl(createBrowserPath(currentTransition), currentTransition);
      }
    } else if (e is NavigationCancel) {
      if (!isRedirectingEvent(e)) {
        _restoreHistory(currentTransition);
      } else if (e.code == NavigationCancellationCode.Redirect &&
          identical(routerState, currentTransition.targetRouterState)) {
        // A redirect after the state was committed (e.g. from a guard
        // running after BeforeActivateRoutes) resets the internal state.
        _resetInternalState(currentTransition);
      }
    } else if (e is NavigationError) {
      _restoreHistory(currentTransition, true);
    } else if (e is NavigationEnd) {
      _lastSuccessfulId = e.id;
      _currentPageId = _browserPageId;
    }
  }

  void _setBrowserUrl(String path, Navigation navigation) {
    final extras = navigation.extras;
    final id = navigation.id;
    if (location.isCurrentPathEqualTo(path) || extras.replaceUrl) {
      // replacements do not update the target page.
      final currentBrowserPageId = _browserPageId;
      final newState = {...?extras.state, ..._generateNgRouterState(id, currentBrowserPageId, navigation)};
      location.replaceState(path, '', newState);
    } else {
      final newState = {...?extras.state, ..._generateNgRouterState(id, _browserPageId + 1, navigation)};
      location.go(path, '', newState);
    }
  }

  /// Performs the necessary rollback action to restore the browser URL to
  /// the state before the transition.
  void _restoreHistory(Navigation navigation, [bool restoringFromCaughtError = false]) {
    if (canceledNavigationResolution == CanceledNavigationResolution.computed) {
      final currentBrowserPageId = _browserPageId;
      final targetPagePosition = _currentPageId - currentBrowserPageId;
      if (targetPagePosition != 0 && _lastSuccessfulId != -1) {
        location.historyGo(targetPagePosition);
      } else if (identical(getCurrentUrlTree(), navigation.finalUrl) && targetPagePosition == 0) {
        // We got to the activation stage (where currentUrlTree is set to
        // the navigation's finalUrl), but we weren't moving anywhere in
        // history (skipLocationChange or replaceUrl). We still need to
        // reset the router state back to what it was when the navigation
        // started.
        _resetInternalState(navigation);
        _resetUrlToCurrentUrlTree();
      } else {
        // The browser URL and router state was not updated before the
        // navigation cancelled so there's no restoration needed.
      }
    } else if (canceledNavigationResolution == CanceledNavigationResolution.replace) {
      // TODO(atscott): It seems like we should _always_ reset the state
      // here. It would be a no-op for `deferred` navigations that haven't
      // change the internal state yet because guards reject. For 'eager'
      // navigations, it seems like we also really should reset the state
      // because the navigation was cancelled.
      if (restoringFromCaughtError) _resetInternalState(navigation);
      _resetUrlToCurrentUrlTree();
    }
  }

  void _resetInternalState(Navigation navigation) {
    routerState = stateMemento.routerState;
    currentUrlTree = stateMemento.currentUrlTree;
    // Note here that we use the urlHandlingStrategy to get the reset
    // `rawUrlTree` because it may be different from the merge of the
    // current URL with the transition's final URL.
    rawUrlTree = urlHandlingStrategy.merge(currentUrlTree, navigation.finalUrl ?? rawUrlTree);
  }

  void _resetUrlToCurrentUrlTree() {
    location.replaceState(urlSerializer.serialize(getRawUrlTree()), '',
        _generateNgRouterState(_lastSuccessfulId, _currentPageId));
  }

  Map<String, Object?> _generateNgRouterState(int navigationId, int routerPageId, [Navigation? navigation]) {
    if (canceledNavigationResolution == CanceledNavigationResolution.computed) {
      return {_navigationIdKey: navigationId, _routerPageIdKey: routerPageId, ...routerUrlState(navigation)};
    }
    return {_navigationIdKey: navigationId, ...routerUrlState(navigation)};
  }
}

// ----- route_injector_cleanup.ts -----

/// Destroys route injectors that are no longer used (Angular's
/// `ROUTE_INJECTOR_CLEANUP`, see `withAutoCleanupInjectors`).
typedef RouteInjectorCleanup = void Function(
    RouteReuseStrategy routeReuseStrategy, RouterState routerState, Routes config);

const InjectionToken<RouteInjectorCleanup> ROUTE_INJECTOR_CLEANUP =
    InjectionToken<RouteInjectorCleanup>('RouteInjectorCleanup');

void routeInjectorCleanup(RouteReuseStrategy routeReuseStrategy, RouterState routerState, Routes config) {
  final activeRoutes = <Route>{};
  _collectDescendants(routerState.snapshot.root, activeRoutes);
  final storedHandles = routeReuseStrategy.retrieveStoredRouteHandles() ?? const [];
  for (final handle in storedHandles) {
    if (handle is DetachedRouteHandleInternal) {
      final snapshot = handle.route.value._snapshot;
      if (snapshot != null) {
        for (final s in snapshot.pathFromRoot) {
          final config = s.routeConfig;
          if (config != null) activeRoutes.add(config);
        }
      }
    }
  }
  _destroyUnusedInjectors(config, activeRoutes, routeReuseStrategy, false);
}

void _collectDescendants(ActivatedRouteSnapshot snapshot, Set<Route> activeRoutes) {
  final config = snapshot.routeConfig;
  if (config != null) activeRoutes.add(config);
  for (final child in snapshot.children) {
    _collectDescendants(child, activeRoutes);
  }
}

void _destroyUnusedInjectors(
    Routes routes, Set<Route> activeRoutes, RouteReuseStrategy strategy, bool inheritedForceDestroy) {
  for (final route in routes) {
    final shouldDestroyCurrentRoute = inheritedForceDestroy ||
        ((route._injector != null || route._loadedInjector != null) &&
            !activeRoutes.contains(route) &&
            (strategy.shouldDestroyInjector(route) ?? false));
    final children = route.children;
    if (children != null) {
      _destroyUnusedInjectors(children, activeRoutes, strategy, shouldDestroyCurrentRoute);
    }
    final loadedRoutes = route._loadedRoutes;
    if (route.loadChildren != null && loadedRoutes != null) {
      _destroyUnusedInjectors(loadedRoutes, activeRoutes, strategy, shouldDestroyCurrentRoute);
    }
    if (shouldDestroyCurrentRoute) {
      route._injector?.destroy();
      route._injector = null;
      route._loadedInjector?.destroy();
      route._loadedInjector = null;
    }
  }
}

// ----- router.ts -----

/// A service that facilitates navigation among views and URL manipulation
/// capabilities (Angular's `Router`).
///
/// * [events] is a synchronous broadcast `Stream<Event>` (RxJS `Subject`).
/// * [currentNavigation] and [lastSuccessfulNavigation] are signals.
/// * [navigate]/[navigateByUrl] return `Future<bool>`.
class Router implements OnDestroy {
  Router() {
    resetConfig(config);
    _subscribeToNavigationEvents();
    _navigationTransitions.setupNavigations(this);
  }

  final StateManager _stateManager = inject<StateManager>(StateManager);
  final RouterConfigOptions _options =
      inject<RouterConfigOptions?>(ROUTER_CONFIGURATION, optional: true) ?? const RouterConfigOptions();
  final PendingTasksInternal _pendingTasks = inject<PendingTasksInternal?>(PendingTasksInternal, optional: true) ?? PendingTasksInternal();
  final NavigationTransitions _navigationTransitions = inject<NavigationTransitions>(NavigationTransitions);
  final UrlSerializer _urlSerializer = inject<UrlSerializer>(UrlSerializer);
  final Location _location = inject<Location>(Location);
  final UrlHandlingStrategy _urlHandlingStrategy = inject<UrlHandlingStrategy>(UrlHandlingStrategy);
  final EnvironmentInjector _injector = inject<EnvironmentInjector>(EnvironmentInjector);

  late final UrlUpdateStrategy _urlUpdateStrategy = _options.urlUpdateStrategy ?? UrlUpdateStrategy.deferred;

  UrlTree get _currentUrlTree => _stateManager.getCurrentUrlTree();
  UrlTree get _rawUrlTree => _stateManager.getRawUrlTree();

  bool _disposed = false;
  StreamSubscription<Object?>? _nonRouterCurrentEntryChangeSubscription;
  StreamSubscription<Object>? _eventsSubscription;

  final Subject<Event> _events = Subject<Event>();

  /// An event stream for routing events (synchronous broadcast stream).
  Stream<Event> get events => _events;

  /// The current state of routing in this NgModule.
  RouterState get routerState => _stateManager.getRouterState();

  /// True if at least one navigation event has occurred, false otherwise.
  bool navigated = false;

  /// A strategy for re-using routes.
  RouteReuseStrategy routeReuseStrategy = inject<RouteReuseStrategy>(RouteReuseStrategy);

  /// Cleans up route injectors after navigations (with
  /// `withAutoCleanupInjectors`).
  final RouteInjectorCleanup? injectorCleanup =
      inject<RouteInjectorCleanup?>(ROUTE_INJECTOR_CLEANUP, optional: true);

  /// How to handle a navigation request to the current URL.
  late OnSameUrlNavigation onSameUrlNavigation = _options.onSameUrlNavigation ?? OnSameUrlNavigation.ignore;

  /// The routes of the router (standardized by [resetConfig]).
  Routes config = _flattenRoutes(inject<List<Object?>?>(ROUTES, optional: true));

  /// Indicates whether the application has opted in to binding Router data
  /// to component inputs.
  final bool componentInputBindingEnabled = inject<RoutedComponentInputBinder?>(INPUT_BINDER, optional: true) != null;

  /// The current navigation (null when none is in progress).
  late final Signal<Navigation?> currentNavigation = _navigationTransitions.currentNavigation.asReadonly();

  void _subscribeToNavigationEvents() {
    _eventsSubscription = _navigationTransitions.events.listen((e) {
      try {
        final currentTransition = _navigationTransitions.currentTransition;
        final currentNavigation = untracked(() => _navigationTransitions.currentNavigation());
        if (currentTransition != null && currentNavigation != null) {
          _stateManager.handleRouterEvent(e, currentNavigation);
          if (e is NavigationCancel &&
              e.code != NavigationCancellationCode.Redirect &&
              e.code != NavigationCancellationCode.SupersededByNewNavigation) {
            // It seems weird that `navigated` is set to `true` when the
            // navigation is rejected, however it's how things were written
            // initially. Investigation would need to be done to determine
            // if this can be removed.
            navigated = true;
          } else if (e is NavigationEnd) {
            navigated = true;
            injectorCleanup?.call(routeReuseStrategy, routerState, config);
          } else if (e is RedirectRequest) {
            final opts = e.navigationBehaviorOptions;
            final mergedTree = _urlHandlingStrategy.merge(e.url, currentTransition.currentRawUrl);
            final prev = currentTransition.extras;
            // Allow the redirect to override the extras.
            final extras = NavigationExtras(
              scroll: opts?.scroll ?? prev.scroll,
              focusReset: opts?.focusReset ?? prev.focusReset,
              browserUrl: opts != null && opts.browserUrl != null ? opts.browserUrl : prev.browserUrl,
              info: opts != null && opts.info != null ? opts.info : prev.info,
              skipLocationChange: opts != null ? opts.skipLocationChange || prev.skipLocationChange : prev.skipLocationChange,
              replaceUrl: (opts?.replaceUrl ?? false) ||
                  prev.replaceUrl ||
                  _urlUpdateStrategy == UrlUpdateStrategy.eager ||
                  isBrowserTriggeredNavigation(currentTransition.source),
              onSameUrlNavigation: opts?.onSameUrlNavigation,
              state: opts?.state,
            );
            _scheduleNavigation(mergedTree, NavigationTrigger.imperative, null, extras,
                currentTransition.hasUAVisualTransition, currentTransition.completer);
          }
        }
        // Note that it's important to have the Router process the events
        // _before_ the event is pushed through the public observable. This
        // ensures the correct router state is in place before applications
        // observe the events.
        if (e is Event) _events.add(e);
      } catch (err) {
        _navigationTransitions.transitionAbortWithErrorSubject.add(err);
      }
    });
  }

  /// Sets the root component of the router state (called on bootstrap).
  void resetRootComponentType(ComponentDef<Object?> rootComponentType) {
    // TODO: vsavkin router 4.0 should make the root component set to null
    // this will simplify the lifecycle of the router.
    routerState.root.component = rootComponentType;
    _navigationTransitions.rootComponentType = rootComponentType;
  }

  /// Sets up the location change listener and performs the initial
  /// navigation.
  void initialNavigation() {
    setUpLocationChangeListener();
    if (!_navigationTransitions.hasRequestedNavigation) {
      _navigateToSyncWithBrowser(_location.path(true), NavigationTrigger.imperative, _stateManager.restoredState(),
          const NavigationExtras(replaceUrl: true));
    }
  }

  /// Sets up the location change listener. This listener detects
  /// navigations triggered from outside the Router (the browser back/forward
  /// buttons, for example) and schedules a corresponding Router navigation
  /// so that the correct events, guards, etc. are triggered.
  void setUpLocationChangeListener() {
    _nonRouterCurrentEntryChangeSubscription ??=
        _stateManager.registerNonRouterCurrentEntryChangeListener((url, state, source, extras, hasUAVisualTransition) {
      _navigateToSyncWithBrowser(url, source, state, extras, hasUAVisualTransition);
    });
  }

  /// Schedules a router navigation to synchronize Router state with the
  /// browser state.
  void _navigateToSyncWithBrowser(String url, NavigationTrigger source, RestoredState? state, NavigationExtras extras,
      [bool hasUAVisualTransition = false]) {
    // The `navigationId` in the state tells whether the navigation was
    // triggered by the router.
    final navigationId = state?[_navigationIdKey];
    final restoredState = navigationId != null && navigationId != 0 ? state : null;
    // The browser URL may differ from the routed URL (`browserUrl`).
    final routerUrlValue = state?[_routerUrlKey];
    final routerUrl = routerUrlValue is String && routerUrlValue.isNotEmpty ? routerUrlValue : url;
    if (routerUrlValue is String && routerUrlValue.isNotEmpty) {
      extras = _copyExtras(extras, browserUrl: url);
    }
    // Separate to NavigationStart.restoredState, we must also restore the
    // state to history.state and generate a new navigationId, since it will
    // be overwritten.
    if (state != null) {
      final stateCopy = {...state}
        ..remove(_navigationIdKey)
        ..remove(_routerPageIdKey)
        ..remove(_routerUrlKey);
      if (stateCopy.isNotEmpty) extras = _copyExtras(extras, state: stateCopy);
    }
    final urlTree = parseUrl(routerUrl);
    _scheduleNavigation(urlTree, source, restoredState, extras, hasUAVisualTransition).catchError((Object e) {
      if (_disposed) return false;
      _reportError(e);
      return false;
    });
  }

  void _reportError(Object e) {
    final app = _injector.get<ApplicationRef?>(ApplicationRef, optional: true);
    final handler = app?.errorHandler ?? _injector.get<ErrorHandler?>(ErrorHandler, optional: true) ?? const ErrorHandler();
    handler.handleError(e);
  }

  /// The current URL.
  String get url => serializeUrl(_currentUrlTree);

  /// Returns the current [Navigation] object when the router is
  /// navigating, and null when idle.
  Navigation? getCurrentNavigation() => untracked(() => _navigationTransitions.currentNavigation());

  /// The [Navigation] object of the most recent navigation to succeed.
  Signal<Navigation?> get lastSuccessfulNavigation => _navigationTransitions.lastSuccessfulNavigation;

  /// Resets the route configuration used for navigation and generating
  /// links.
  void resetConfig(Routes config) {
    if (ngDevModeEnabled) validateConfig(config);
    this.config = config.map(standardizeConfig).toList();
    navigated = false;
  }

  @override
  void ngOnDestroy() => dispose();

  /// Disposes of the router.
  void dispose() {
    _events.unsubscribeAll();
    _navigationTransitions.complete();
    _nonRouterCurrentEntryChangeSubscription?.cancel();
    _nonRouterCurrentEntryChangeSubscription = null;
    _disposed = true;
    _eventsSubscription?.cancel();
  }

  /// Appends URL segments to the current URL tree to create a new URL tree.
  UrlTree createUrlTree(List<Object?> commands, [UrlCreationOptions navigationExtras = const UrlCreationOptions()]) {
    final relativeTo = navigationExtras.relativeTo;
    final queryParams = navigationExtras.queryParams;
    final fragment = navigationExtras.fragment;
    final f = navigationExtras.preserveFragment ? _currentUrlTree.fragment : fragment;
    Params? q;
    switch (navigationExtras.queryParamsHandling ?? _options.defaultQueryParamsHandling) {
      case QueryParamsHandling.merge:
        q = {..._currentUrlTree.queryParams, ...?queryParams};
      case QueryParamsHandling.preserve:
        q = _currentUrlTree.queryParams;
      default:
        q = queryParams;
    }
    UrlSegmentGroup relativeToUrlSegmentGroup;
    try {
      final relativeToSnapshot = relativeTo != null ? relativeTo.snapshot : routerState.snapshot.root;
      relativeToUrlSegmentGroup = createSegmentGroupFromRoute(relativeToSnapshot);
    } catch (e) {
      // This is strictly for backwards compatibility with tests that create
      // ActivatedRoute objects that are not part of the router state tree
      // (`relativeTo.snapshot` unset). Fall back to the current URL tree.
      if (commands.isEmpty || commands[0] is! String || !(commands[0] as String).startsWith('/')) {
        // Navigations that were absolute in the old way of creating
        // UrlTrees would still work because they wouldn't attempt to match
        // the segments in the `ActivatedRoute` to the `currentUrlTree` but
        // instead just replace the root segment with the navigation result.
        // Non-absolute navigations would fail to apply the commands because
        // the logic could not find the segment to replace, so they'd act
        // like there were no commands.
        commands = const [];
      }
      relativeToUrlSegmentGroup = _currentUrlTree.root;
    }
    return createUrlTreeFromSegmentGroup(relativeToUrlSegmentGroup, commands, q, f, _urlSerializer);
  }

  /// Navigates to a view using an absolute route path (a `String` or a
  /// [UrlTree]). Completes with true when navigation succeeds, false when
  /// it fails or is skipped, or with an error when an error occurs.
  Future<bool> navigateByUrl(Object url, [NavigationBehaviorOptions extras = const NavigationBehaviorOptions()]) {
    final urlTree = url is UrlTree ? url : parseUrl(url as String);
    final mergedTree = _urlHandlingStrategy.merge(urlTree, _rawUrlTree);
    return _scheduleNavigation(mergedTree, NavigationTrigger.imperative, null, _asExtras(extras));
  }

  /// Navigate based on the provided array of commands and a starting point.
  /// If no starting route is provided, the navigation is absolute.
  Future<bool> navigate(List<Object?> commands, [NavigationExtras extras = const NavigationExtras()]) {
    _validateCommands(commands);
    return navigateByUrl(createUrlTree(commands, extras), extras);
  }

  /// Serializes a [UrlTree] into a string.
  String serializeUrl(UrlTree url) => _urlSerializer.serialize(url);

  /// Parses a string into a [UrlTree] (`/` when the URL is invalid).
  UrlTree parseUrl(String url) {
    try {
      return _urlSerializer.parse(url);
    } catch (e) {
      // ignore: avoid_print
      print(formatRuntimeError(
          RouterErrorCode.errorParsingUrl, "Error parsing URL $url. Falling back to '/' instead. \n$e"));
      return _urlSerializer.parse('/');
    }
  }

  /// Returns whether the url is activated. [matchOptions] is `true` (exact),
  /// `false` (subset) or an [IsActiveMatchOptions].
  bool isActive(Object url, Object matchOptions) {
    final IsActiveMatchOptions options;
    if (matchOptions == true) {
      options = exactMatchOptions;
    } else if (matchOptions == false) {
      options = subsetMatchOptions;
    } else {
      options = matchOptions as IsActiveMatchOptions;
    }
    final urlTree = url is UrlTree ? url : parseUrl(url as String);
    return containsTree(_currentUrlTree, urlTree, options);
  }

  Future<bool> _scheduleNavigation(
      UrlTree rawUrl, NavigationTrigger source, RestoredState? restoredState, NavigationExtras extras,
      [bool hasUAVisualTransition = false, Completer<bool>? priorPromise]) {
    if (_disposed) return Future.value(false);
    final completer = priorPromise ?? Completer<bool>();
    // Indicate that the navigation is happening.
    final taskId = _pendingTasks.add();
    afterNextNavigation(this, () {
      // Remove pending task in a microtask to allow for cancelled initial
      // navigations and redirects within the same task.
      scheduleMicrotask(() => _pendingTasks.remove(taskId));
    });
    _navigationTransitions.handleNavigationRequest(
      source: source,
      restoredState: restoredState,
      currentUrlTree: _currentUrlTree,
      currentRawUrl: _currentUrlTree,
      rawUrl: rawUrl,
      extras: extras,
      hasUAVisualTransition: hasUAVisualTransition,
      completer: completer,
      currentSnapshot: routerState.snapshot,
      currentRouterState: routerState,
    );
    // Make sure that the error is propagated even though
    // `processNavigations` catch handler does not rethrow.
    return completer.future;
  }
}

Routes _flattenRoutes(List<Object?>? routes) {
  if (routes == null) return [];
  final out = <Route>[];
  void add(Object? r) {
    if (r is Route) {
      out.add(r);
    } else if (r is List) {
      r.forEach(add);
    }
  }

  routes.forEach(add);
  return out;
}

void _validateCommands(List<Object?> commands) {
  for (var i = 0; i < commands.length; i++) {
    final cmd = commands[i];
    if (cmd == null) {
      throw RuntimeError(RouterErrorCode.nullishCommand, 'The requested path contains $cmd segment at index $i');
    }
  }
}
