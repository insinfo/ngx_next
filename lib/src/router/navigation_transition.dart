part of 'router_library.dart';

// Port of angular/packages/router/src/navigation_transition.ts and
// operators/activate_routes.ts / load_components.ts.
//
// The RxJS `switchMap` pipeline is implemented with one [_NavigationRun]
// per navigation request: starting a new request "unsubscribes" the
// previous run (running its `finalize` logic synchronously, like
// `switchMap`), and every step checks whether its run is still open before
// continuing, so event ordering, re-entrancy (navigating from an event
// listener) and cancellation semantics match Angular's.

/// Handle used by the experimental platform-navigation integration to defer
/// a phase (Angular's `{deferredHandle?: Promise<void>}`).
class NavigationDeferredHandle {
  Future<void>? deferredHandle;
}

/// Information about a navigation operation (Angular's `Navigation`).
class Navigation {
  Navigation({
    required this.id,
    required this.initialUrl,
    required this.extractedUrl,
    this.finalUrl,
    this.targetBrowserUrl,
    this.targetRouterState,
    required this.trigger,
    required NavigationExtras extras,
    this.previousNavigation,
    required void Function() abort,
    required this.routesRecognizeHandler,
    required this.beforeActivateHandler,
  })  : _extras = extras,
        _abort = abort;

  /// The unique identifier of the current navigation.
  final int id;

  /// The target URL passed into `navigateByUrl`, before redirects.
  final UrlTree initialUrl;

  /// The target URL after being parsed by `UrlHandlingStrategy.extract`.
  final UrlTree extractedUrl;

  /// The extracted URL after redirects have been applied (unset until
  /// routes are recognized).
  UrlTree? finalUrl;

  /// The URL shown in the browser when it differs from the routed URL
  /// (`browserUrl` extra, parsed).
  final UrlTree? targetBrowserUrl;

  /// The target router state (set after guards and resolvers).
  RouterState? targetRouterState;

  /// What triggered the navigation.
  final NavigationTrigger trigger;

  /// Options that controlled the strategy used for this navigation.
  NavigationExtras get extras => _extras;
  NavigationExtras _extras;

  /// The previously successful navigation (its own previousNavigation is
  /// null).
  final Navigation? previousNavigation;

  void Function() _abort;

  /// Aborts the navigation if it has not yet been committed.
  void abort() => _abort();

  final NavigationDeferredHandle routesRecognizeHandler;
  final NavigationDeferredHandle beforeActivateHandler;

  Navigation _copyWithoutPrevious() => Navigation(
        id: id,
        initialUrl: initialUrl,
        extractedUrl: extractedUrl,
        finalUrl: finalUrl,
        targetBrowserUrl: targetBrowserUrl,
        targetRouterState: targetRouterState,
        trigger: trigger,
        extras: extras,
        previousNavigation: null,
        abort: _abort,
        routesRecognizeHandler: routesRecognizeHandler,
        beforeActivateHandler: beforeActivateHandler,
      );

  @override
  String toString() => 'Navigation(id: $id, initialUrl: $initialUrl)';
}

/// The internal state of a navigation (Angular's `NavigationTransition`).
class NavigationTransition {
  NavigationTransition({
    required this.id,
    required this.currentUrlTree,
    required this.extractedUrl,
    required this.currentRawUrl,
    required this.rawUrl,
    required this.extras,
    this.hasUAVisualTransition = false,
    required this.completer,
    required this.source,
    required this.restoredState,
    required this.currentSnapshot,
    required this.currentRouterState,
  });

  final int id;
  final UrlTree currentUrlTree;
  final UrlTree extractedUrl;
  final UrlTree currentRawUrl;
  UrlTree? urlAfterRedirects;
  final UrlTree rawUrl;
  NavigationExtras extras;
  final bool hasUAVisualTransition;

  /// Resolves the navigation Future (Angular's resolve/reject/promise).
  final Completer<bool> completer;
  final NavigationTrigger source;
  final RestoredState? restoredState;
  final RouterStateSnapshot currentSnapshot;
  RouterStateSnapshot? targetSnapshot;
  final RouterState currentRouterState;
  RouterState? targetRouterState;
  _Checks guards = _Checks();
  Object? guardsResult;
  Set<ActivatedRoute>? newlyCreatedRoutes;
  final NavigationDeferredHandle routesRecognizeHandler = NavigationDeferredHandle();
  final NavigationDeferredHandle beforeActivateHandler = NavigationDeferredHandle();

  void resolve(bool value) {
    if (!completer.isCompleted) completer.complete(value);
  }

  void reject(Object error, [StackTrace? stackTrace]) {
    if (!completer.isCompleted) completer.completeError(error, stackTrace);
  }
}

/// Handles errors of navigations (Angular's `NAVIGATION_ERROR_HANDLER`):
/// may return a [RedirectCommand].
typedef NavigationErrorHandler = Object? Function(NavigationError error);

const InjectionToken<NavigationErrorHandler> NAVIGATION_ERROR_HANDLER =
    InjectionToken<NavigationErrorHandler>('navigation error handler');

/// Returned by `afterPreactivation`: null continues synchronously.
typedef AfterPreactivation = Future<void>? Function();

/// One execution of the navigation pipeline (the inner subscription of the
/// `switchMap`).
class _NavigationRun {
  _NavigationRun(this.t);

  /// Angular's `overallTransitionState`.
  final NavigationTransition t;
  final AbortController abortController = AbortController();
  bool abortable = true;
  bool completedOrAborted = false;
  bool activationStarted = false;

  /// Once closed, no step of the run executes anymore (unsubscribed,
  /// completed or errored).
  bool closed = false;
  bool finalized = false;
  void Function()? removeAbortListener;
  StreamSubscription<Object>? abortWithErrorSubscription;
}

/// Error-free completion marker of a run.
class _RunClosed implements Exception {
  const _RunClosed();
}

/// Runs navigations (Angular's `NavigationTransitions`).
class NavigationTransitions {
  NavigationTransitions() {
    configLoader.onLoadEndListener = (r) => events.add(RouteConfigLoadEnd(r));
    configLoader.onLoadStartListener = (r) => events.add(RouteConfigLoadStart(r));
    _destroyRef.onDestroy(() => _destroyed = true);
  }

  final WritableSignal<Navigation?> currentNavigation = signal<Navigation?>(null, equal: (a, b) => false);
  NavigationTransition? currentTransition;
  final WritableSignal<Navigation?> lastSuccessfulNavigation = signal<Navigation?>(null);

  /// Events of the transitions, including the private ones
  /// ([BeforeActivateRoutes], [RedirectRequest], [BeforeRoutesRecognized]).
  final Subject<Object> events = Subject<Object>();

  /// Errors that abort the current transition (thrown by router event
  /// handlers).
  final Subject<Object> transitionAbortWithErrorSubject = Subject<Object>();

  final RouterConfigLoader configLoader = inject<RouterConfigLoader>(RouterConfigLoader);
  final EnvironmentInjector environmentInjector = inject<EnvironmentInjector>(EnvironmentInjector);
  final DestroyRef _destroyRef = inject<DestroyRef>(DestroyRef);
  final UrlSerializer urlSerializer = inject<UrlSerializer>(UrlSerializer);
  final ChildrenOutletContexts rootContexts = inject<ChildrenOutletContexts>(ChildrenOutletContexts);
  final Location location = inject<Location>(Location);
  final bool inputBindingEnabled = inject<RoutedComponentInputBinder?>(INPUT_BINDER, optional: true) != null;
  final TitleStrategy? titleStrategy = inject<TitleStrategy>(TitleStrategy);
  final RouterConfigOptions options =
      inject<RouterConfigOptions?>(ROUTER_CONFIGURATION, optional: true) ?? const RouterConfigOptions();
  late final ParamsInheritanceStrategy paramsInheritanceStrategy =
      options.paramsInheritanceStrategy ?? ParamsInheritanceStrategy.always;
  final UrlHandlingStrategy urlHandlingStrategy = inject<UrlHandlingStrategy>(UrlHandlingStrategy);
  final CreateViewTransition? createViewTransition =
      inject<CreateViewTransition?>(CREATE_VIEW_TRANSITION, optional: true);
  final NavigationErrorHandler? navigationErrorHandler =
      inject<NavigationErrorHandler?>(NAVIGATION_ERROR_HANDLER, optional: true);
  final RouterResourcesFeatureImplementation? _routerResourcesFeature =
      inject<RouterResourcesFeatureImplementation?>(ROUTER_RESOURCES_FEATURE, optional: true);

  int navigationId = 0;

  bool get hasRequestedNavigation => navigationId != 0;

  bool _setUp = false;
  bool _transitionsCompleted = false;
  Router? _router;
  _NavigationRun? _currentRun;

  /// Hook that enables you to pause navigation after the preactivation
  /// phase. Used by `withEnabledBlockingInitialNavigation`.
  AfterPreactivation afterPreactivation = () => null;

  ComponentDef<Object?>? rootComponentType;

  bool _destroyed = false;

  void complete() {
    _destroyed = true;
    _transitionsCompleted = true;
  }

  void handleNavigationRequest({
    required NavigationTrigger source,
    required RestoredState? restoredState,
    required UrlTree currentUrlTree,
    required UrlTree currentRawUrl,
    required UrlTree rawUrl,
    required NavigationExtras extras,
    bool hasUAVisualTransition = false,
    required Completer<bool> completer,
    required RouterStateSnapshot currentSnapshot,
    required RouterState currentRouterState,
  }) {
    final id = ++navigationId;
    untracked(() {
      if (!_setUp || _transitionsCompleted) return;
      _next(NavigationTransition(
        id: id,
        currentUrlTree: currentUrlTree,
        extractedUrl: urlHandlingStrategy.extract(rawUrl),
        currentRawUrl: currentRawUrl,
        rawUrl: rawUrl,
        extras: extras,
        hasUAVisualTransition: hasUAVisualTransition,
        completer: completer,
        source: source,
        restoredState: restoredState,
        currentSnapshot: currentSnapshot,
        currentRouterState: currentRouterState,
      ));
    });
  }

  /// Angular's `setupNavigations`: connects the pipeline to [router].
  void setupNavigations(Router router) {
    _router = router;
    _setUp = true;
  }

  /// `switchMap`: unsubscribes the previous run and starts a new one.
  void _next(NavigationTransition t) {
    final previous = _currentRun;
    if (previous != null) _finalize(previous);
    final run = _currentRun = _NavigationRun(t);
    // takeUntil(abortSignal): an abort cancels the navigation while it is
    // still abortable.
    run.removeAbortListener = run.abortController.signal.onAbort(() {
      if (run.closed || run.completedOrAborted || !run.abortable) return;
      _cancelNavigationTransition(
          run.t, '${run.abortController.signal.reason}', NavigationCancellationCode.Aborted);
      _completeRun(run);
    });
    // takeUntil(transitionAbortWithErrorSubject): errors thrown while
    // handling router events abort the transition with that error.
    run.abortWithErrorSubscription = transitionAbortWithErrorSubject.listen((err) {
      if (run.closed) return;
      _failRun(run, err, StackTrace.current);
    });
    _execute(run);
  }

  void _checkOpen(_NavigationRun run) {
    if (run.closed) throw const _RunClosed();
  }

  void _emit(_NavigationRun run, Object event) {
    events.add(event);
    _checkOpen(run);
  }

  Future<void> _execute(_NavigationRun run) async {
    try {
      await _pipeline(run);
      if (!run.closed) _completeRun(run);
    } on _RunClosed {
      // Unsubscribed or completed: nothing else to do.
    } catch (e, st) {
      if (!run.closed) _failRun(run, e, st);
    }
  }

  /// The body of the `switchMap` (Angular's `setupNavigations` inner
  /// pipeline). Returns normally when the inner observable completes.
  Future<void> _pipeline(_NavigationRun run) async {
    final router = _router!;
    var t = run.t;
    final overallTransitionState = t;

    bool shouldContinueNavigation() => !run.completedOrAborted && currentTransition?.id == overallTransitionState.id;

    // ----- switchMap #1: start -----
    // A navigation that was superseded while the transitions subject was
    // delivering it is canceled immediately.
    if (navigationId > overallTransitionState.id) {
      _cancelNavigationTransition(
          overallTransitionState,
          'Navigation ID ${overallTransitionState.id} is not equal to the current navigation id $navigationId',
          NavigationCancellationCode.SupersededByNewNavigation);
      return;
    }
    currentTransition = overallTransitionState;
    final lastSuccessful = lastSuccessfulNavigation();
    final browserUrl = t.extras.browserUrl;
    currentNavigation.set(Navigation(
      id: t.id,
      initialUrl: t.rawUrl,
      extractedUrl: t.extractedUrl,
      targetBrowserUrl: browserUrl is String ? urlSerializer.parse(browserUrl) : browserUrl as UrlTree?,
      trigger: t.source,
      extras: t.extras,
      previousNavigation: lastSuccessful?._copyWithoutPrevious(),
      abort: () => run.abortController.abort(),
      routesRecognizeHandler: t.routesRecognizeHandler,
      beforeActivateHandler: t.beforeActivateHandler,
    ));
    _checkOpen(run);
    final urlTransition = !router.navigated || _isUpdatingInternalState() || _isUpdatedBrowserUrl();
    final onSameUrlNavigation = t.extras.onSameUrlNavigation ?? router.onSameUrlNavigation;
    if (!urlTransition && onSameUrlNavigation != OnSameUrlNavigation.reload) {
      final reason = 'Navigation to ${t.rawUrl} was ignored because it is the same as the current Router URL.';
      events.add(NavigationSkipped(
          t.id, urlSerializer.serialize(t.rawUrl), reason, NavigationSkippedCode.IgnoredSameUrlNavigation));
      t.resolve(false);
      return;
    }
    if (urlHandlingStrategy.shouldProcessUrl(t.rawUrl)) {
      _emit(run, NavigationStart(t.id, urlSerializer.serialize(t.extractedUrl), t.source, t.restoredState));
      // This delay is required to match old behavior that forced
      // navigation to always be async.
      if (t.id != navigationId) return;
      await Future<void>.value();
      _checkOpen(run);
      final recognized = await _recognize(environmentInjector, configLoader, rootComponentType, router.config,
          t.extractedUrl, urlSerializer, paramsInheritanceStrategy, run.abortController.signal);
      _checkOpen(run);
      t.targetSnapshot = recognized.state;
      t.urlAfterRedirects = recognized.tree;
      // Update the currentNavigation so `getCurrentNavigation()` returns
      // the final URL.
      currentNavigation.update((nav) {
        nav!.finalUrl = t.urlAfterRedirects;
        return nav;
      });
      _checkOpen(run);
      _emit(run, const BeforeRoutesRecognized());
      final deferred = overallTransitionState.routesRecognizeHandler.deferredHandle;
      if (deferred != null) {
        await deferred;
        _checkOpen(run);
      }
      _emit(
          run,
          RoutesRecognized(t.id, urlSerializer.serialize(t.extractedUrl),
              urlSerializer.serialize(t.urlAfterRedirects!), t.targetSnapshot!));
    } else if (urlTransition && urlHandlingStrategy.shouldProcessUrl(t.currentRawUrl)) {
      // When the current URL shouldn't be processed, but the previous one
      // was, we handle this "error condition" by navigating to the
      // previously successful URL, but leaving the URL intact.
      _emit(run, NavigationStart(t.id, urlSerializer.serialize(t.extractedUrl), t.source, t.restoredState));
      final targetSnapshot = createEmptyState(rootComponentType, environmentInjector).snapshot;
      t.targetSnapshot = targetSnapshot;
      t.urlAfterRedirects = t.extractedUrl;
      t.extras = _copyExtras(t.extras, skipLocationChange: false, replaceUrl: false);
      currentTransition = t;
      currentNavigation.update((nav) {
        nav!.finalUrl = t.extractedUrl;
        return nav;
      });
      _checkOpen(run);
    } else {
      // When neither the current or previous URL can be processed, do
      // nothing other than update router's internal reference to the
      // current "settled" URL. This way the next navigation will be coming
      // from the current URL in the browser.
      final reason = 'Navigation was ignored because the UrlHandlingStrategy indicated neither the current URL '
          '${t.currentRawUrl} nor target URL ${t.rawUrl} should be processed.';
      events.add(NavigationSkipped(t.id, urlSerializer.serialize(t.extractedUrl), reason,
          NavigationSkippedCode.IgnoredByUrlHandlingStrategy));
      t.resolve(false);
      return;
    }

    // ----- Before Preactivation -----
    _emit(
        run,
        GuardsCheckStart(t.id, urlSerializer.serialize(t.extractedUrl), urlSerializer.serialize(t.urlAfterRedirects!),
            t.targetSnapshot!));
    t.guards = _getAllRouteGuards(t.targetSnapshot!, t.currentSnapshot, rootContexts);
    currentTransition = t;

    // ----- checkGuards -----
    final guardsResultOr = _checkGuards(t.guards, t.targetSnapshot!, t.currentSnapshot, (evt) => _emit(run, evt));
    final Object? guardsResult;
    if (guardsResultOr is Future<Object?>) {
      guardsResult = await guardsResultOr;
      _checkOpen(run);
    } else {
      guardsResult = guardsResultOr;
    }
    t.guardsResult = guardsResult;
    overallTransitionState.guardsResult = guardsResult;
    if (guardsResult != null && guardsResult is! bool) {
      throw redirectingNavigationError(urlSerializer, guardsResult);
    }
    _emit(
        run,
        GuardsCheckEnd(t.id, urlSerializer.serialize(t.extractedUrl), urlSerializer.serialize(t.urlAfterRedirects!),
            t.targetSnapshot!, guardsResult == true));
    if (!shouldContinueNavigation()) return;
    if (guardsResult != true) {
      _cancelNavigationTransition(t, '', NavigationCancellationCode.GuardRejected);
      return;
    }

    // ----- Resolve -----
    if (t.guards.canActivateChecks.isNotEmpty) {
      _emit(
          run,
          ResolveStart(t.id, urlSerializer.serialize(t.extractedUrl), urlSerializer.serialize(t.urlAfterRedirects!),
              t.targetSnapshot!));
      if (!shouldContinueNavigation()) return;
      final dataResolvedOr = _resolveData(t.guards, t.targetSnapshot!, paramsInheritanceStrategy);
      final bool dataResolved;
      if (dataResolvedOr is Future<bool>) {
        dataResolved = await dataResolvedOr;
        _checkOpen(run);
      } else {
        dataResolved = dataResolvedOr;
      }
      if (!dataResolved) {
        _cancelNavigationTransition(
            t, "At least one route resolver didn't emit any value.", NavigationCancellationCode.NoDataFromResolver);
        return;
      }
      _emit(
          run,
          ResolveEnd(t.id, urlSerializer.serialize(t.extractedUrl), urlSerializer.serialize(t.urlAfterRedirects!),
              t.targetSnapshot!));
    }

    // ----- createAndSetRouterState -----
    final created = createRouterState(router.routeReuseStrategy, t.targetSnapshot!, t.currentRouterState);
    t.targetRouterState = created.state;
    t.newlyCreatedRoutes = created.newlyCreatedRoutes;
    currentTransition = t;
    currentNavigation.update((nav) {
      nav!.targetRouterState = t.targetRouterState;
      return nav;
    });
    _checkOpen(run);

    // ----- loadComponents and setupAndRunResources -----
    final loaders = _collectComponentLoaders(t.targetRouterState!.rootNode, configLoader);
    final routerResourcesFeature = _routerResourcesFeature;
    if (routerResourcesFeature != null) {
      loaders.add(routerResourcesFeature.setupAndRunResources(t, run.abortController.signal));
    }
    if (loaders.isNotEmpty) {
      await Future.wait(loaders, eagerError: true);
      _checkOpen(run);
    }

    // ----- afterPreactivation (switchTap) -----
    final afterPre = afterPreactivation();
    if (afterPre != null) {
      await afterPre;
      _checkOpen(run);
    }

    // ----- view transition -----
    final viewTransitionStarted = createViewTransition?.call(environmentInjector,
        overallTransitionState.currentSnapshot.root, overallTransitionState.targetSnapshot!.root,
        overallTransitionState.hasUAVisualTransition);
    if (viewTransitionStarted != null) {
      await viewTransitionStarted;
      _checkOpen(run);
    }

    // ----- BeforeActivateRoutes -----
    run.abortable = false;
    _emit(run, const BeforeActivateRoutes());
    final deferredBeforeActivate = overallTransitionState.beforeActivateHandler.deferredHandle;
    if (deferredBeforeActivate != null) {
      await deferredBeforeActivate;
      _checkOpen(run);
    }

    // ----- activation -----
    run.activationStarted = true;
    ActivateRoutes(router.routeReuseStrategy, overallTransitionState.targetRouterState!,
            overallTransitionState.currentRouterState, (evt) => events.add(evt), inputBindingEnabled)
        .activate(rootContexts);
    t.newlyCreatedRoutes?.clear();
    if (run.closed) throw const _RunClosed();
    if (!shouldContinueNavigation()) return;
    _resetPendingRoutes(t.targetRouterState);
    run.completedOrAborted = true;
    currentNavigation.update((nav) {
      nav!._abort = _noop;
      return nav;
    });
    lastSuccessfulNavigation.set(untracked(() => currentNavigation()));
    events.add(NavigationEnd(
        t.id, urlSerializer.serialize(t.extractedUrl), urlSerializer.serialize(t.urlAfterRedirects!)));
    titleStrategy?.updateTitle(t.targetRouterState!.snapshot);
    t.resolve(true);
  }

  /// The run completed (the inner observable completed).
  void _completeRun(_NavigationRun run) {
    run.completedOrAborted = true;
    _finalize(run);
  }

  /// The run errored: `catchError` handler, then `finalize`.
  void _failRun(_NavigationRun run, Object e, StackTrace st) {
    run.closed = true;
    _detachRunListeners(run);
    _handleError(run, e, st);
    _finalize(run);
  }

  void _detachRunListeners(_NavigationRun run) {
    run.removeAbortListener?.call();
    run.removeAbortListener = null;
    run.abortWithErrorSubscription?.cancel();
    run.abortWithErrorSubscription = null;
  }

  /// Angular's `finalize` callback (also run when the run is unsubscribed
  /// because a newer navigation started).
  void _finalize(_NavigationRun run) {
    if (run.finalized) return;
    run.finalized = true;
    run.closed = true;
    if (identical(_currentRun, run)) _currentRun = null;
    _detachRunListeners(run);
    run.abortController.abort();
    final overallTransitionState = run.t;
    // If we haven't completed or aborted the navigation, it was superseded
    // by a newer one (or the router was destroyed).
    if (!run.completedOrAborted) {
      _cancelNavigationTransition(
          overallTransitionState,
          'Navigation ID ${overallTransitionState.id} is not equal to the current navigation id $navigationId',
          NavigationCancellationCode.SupersededByNewNavigation,
          !run.activationStarted);
    }
    // Only clear current navigation if it is still set to the one that
    // finalized.
    if (currentTransition?.id == overallTransitionState.id) {
      currentNavigation.set(null);
      currentTransition = null;
    }
  }

  /// Angular's `catchError` handler.
  void _handleError(_NavigationRun run, Object error, StackTrace st) {
    final overallTransitionState = run.t;
    run.completedOrAborted = true;
    _rollbackState(overallTransitionState, !run.activationStarted);
    // If the application is already destroyed, the catch block should not
    // execute anything in practice because other resources have already
    // been released and destroyed.
    if (_destroyed || environmentInjector.destroyed) {
      overallTransitionState.resolve(false);
      return;
    }
    var e = error;
    if (e is RedirectCommand) e = redirectingNavigationError(urlSerializer, e);
    if (e is NavigationCancelingError) {
      events.add(NavigationCancel(overallTransitionState.id, urlSerializer.serialize(overallTransitionState.extractedUrl),
          e.message, e.cancellationCode));
      // When redirecting, we need to delay resolving the navigation promise
      // and push it to the redirect navigation.
      if (!isRedirectingNavigationCancelingError(e)) {
        overallTransitionState.resolve(false);
      } else {
        events.add(RedirectRequest(e.url!, e.navigationBehaviorOptions));
      }
    } else {
      final navigationError = NavigationError(overallTransitionState.id,
          urlSerializer.serialize(overallTransitionState.extractedUrl), e, overallTransitionState.targetSnapshot);
      try {
        final handler = navigationErrorHandler;
        final navigationErrorHandlerResult =
            handler == null ? null : runInInjectionContext(environmentInjector, () => handler(navigationError));
        if (navigationErrorHandlerResult is RedirectCommand) {
          final redirecting = redirectingNavigationError(urlSerializer, navigationErrorHandlerResult);
          events.add(NavigationCancel(overallTransitionState.id,
              urlSerializer.serialize(overallTransitionState.extractedUrl), redirecting.message, redirecting.cancellationCode));
          events.add(RedirectRequest(
              navigationErrorHandlerResult.redirectTo, navigationErrorHandlerResult.navigationBehaviorOptions));
        } else {
          events.add(navigationError);
          Error.throwWithStackTrace(e, st);
        }
      } catch (ee, est) {
        // TODO(atscott): consider flipping the default behavior of
        // resolveNavigationPromiseOnError to be `resolve(false)` when
        // undefined. This is the most sane thing to do given that
        // applications very rarely handle the promise rejection and, as a
        // result, would get "unhandled promise rejection" console logs.
        if (options.resolveNavigationPromiseOnError) {
          overallTransitionState.resolve(false);
        } else {
          overallTransitionState.reject(ee, est);
        }
      }
    }
  }

  void _cancelNavigationTransition(NavigationTransition t, String reason, NavigationCancellationCode code,
      [bool resetFutureSnapshots = true]) {
    _rollbackState(t, resetFutureSnapshots);
    if (!_destroyed && !environmentInjector.destroyed) {
      events.add(NavigationCancel(t.id, urlSerializer.serialize(t.extractedUrl), reason, code));
    }
    t.resolve(false);
  }

  /// Whether we're navigating to somewhere that is not what the Router is
  /// currently set to.
  bool _isUpdatingInternalState() =>
      currentTransition?.extractedUrl.toString() != currentTransition?.currentUrlTree.toString();

  /// Whether we're updating the browser URL to something new (navigation is
  /// going to somewhere not displayed in the URL bar and we will update the
  /// URL bar if navigation succeeds).
  bool _isUpdatedBrowserUrl() {
    // The extracted URL is the part of the URL that this application cares
    // about. `extract` may return only part of the browser URL and that
    // part may have not changed even if some other portion of the URL did.
    final currentBrowserUrl = urlHandlingStrategy.extract(urlSerializer.parse(location.path(true)));
    final nav = untracked(() => currentNavigation());
    final targetBrowserUrl = nav?.targetBrowserUrl ?? nav?.extractedUrl;
    return currentBrowserUrl.toString() != targetBrowserUrl?.toString() && !(nav?.extras.skipLocationChange ?? false);
  }
}

void _noop() {}

NavigationExtras _copyExtras(NavigationBehaviorOptions e,
        {bool? skipLocationChange, bool? replaceUrl, Map<String, Object?>? state, Object? browserUrl = _keep}) =>
    NavigationExtras(
      relativeTo: e is NavigationExtras ? e.relativeTo : null,
      queryParams: e is NavigationExtras ? e.queryParams : null,
      fragment: e is NavigationExtras ? e.fragment : null,
      queryParamsHandling: e is NavigationExtras ? e.queryParamsHandling : null,
      preserveFragment: e is NavigationExtras && e.preserveFragment,
      onSameUrlNavigation: e.onSameUrlNavigation,
      skipLocationChange: skipLocationChange ?? e.skipLocationChange,
      replaceUrl: replaceUrl ?? e.replaceUrl,
      state: state ?? e.state,
      info: e.info,
      browserUrl: identical(browserUrl, _keep) ? e.browserUrl : browserUrl,
      scroll: e.scroll,
      focusReset: e.focusReset,
    );

const Object _keep = _Sentinel('keep');

NavigationExtras _asExtras(NavigationBehaviorOptions e) => e is NavigationExtras ? e : _copyExtras(e);

bool isBrowserTriggeredNavigation(NavigationTrigger source) => source != NavigationTrigger.imperative;

void _rollbackState(NavigationTransition t, bool resetFutureSnapshots) {
  final newlyCreatedRoutes = t.newlyCreatedRoutes;
  if (newlyCreatedRoutes != null) {
    for (final route in newlyCreatedRoutes) {
      route._localInjector?.destroy();
      route._localInjector = null;
    }
  }
  _resetPendingRoutes(t.targetRouterState, resetFutureSnapshots);
}

void _resetPendingRoutes(RouterState? targetRouterState, [bool isRollback = false]) {
  if (targetRouterState == null) return;
  void traverse(TreeNode<ActivatedRoute> node) {
    node.value._pending?.set(false);
    if (isRollback && node.value._hasSnapshot) {
      node.value._futureSnapshot = node.value.snapshot;
    }
    node.children.forEach(traverse);
  }

  traverse(targetRouterState.rootNode);
}

List<Future<void>> _collectComponentLoaders(TreeNode<ActivatedRoute> node, RouterConfigLoader configLoader) {
  final loaders = <Future<void>>[];
  final route = node.value;
  final snapshot = route._futureSnapshot;
  final loaded = snapshot.routeConfig?._loadedComponent;
  if (loaded != null) {
    snapshot.component = loaded;
    route.component = loaded;
  } else if (snapshot.routeConfig?.loadComponent != null) {
    final injector = snapshot._environmentInjector;
    loaders.add(configLoader.loadComponent(injector, snapshot.routeConfig!).then((loadedComponent) {
      snapshot.component = loadedComponent;
      route.component = loadedComponent;
    }));
  }
  for (final child in node.children) {
    loaders.addAll(_collectComponentLoaders(child, configLoader));
  }
  return loaders;
}

// ----- operators/activate_routes.ts -----

var _warnedAboutUnsupportedInputBinding = false;

class ActivateRoutes {
  ActivateRoutes(this.routeReuseStrategy, this.futureState, this.currState, this.forwardEvent, this.inputBindingEnabled);

  final RouteReuseStrategy routeReuseStrategy;
  final RouterState futureState;
  final RouterState? currState;
  final void Function(Event evt) forwardEvent;
  final bool inputBindingEnabled;

  void activate(ChildrenOutletContexts parentContexts) {
    final futureRoot = futureState.rootNode;
    final currRoot = currState?.rootNode;
    _setRouterState<RouterState, ActivatedRoute>(futureState, futureRoot, (r, s) => r._routerState = s);
    _deactivateChildRoutes(futureRoot, currRoot, parentContexts);
    advanceActivatedRoute(futureState.root);
    _activateChildRoutes(futureRoot, currRoot, parentContexts);
  }

  void _deactivateChildRoutes(
      TreeNode<ActivatedRoute> futureNode, TreeNode<ActivatedRoute>? currNode, ChildrenOutletContexts contexts) {
    final children = nodeChildrenAsMap(currNode, _routeOutlet);
    // Recurse on the routes active in the future state to de-activate
    // deeper children.
    for (final futureChild in futureNode.children) {
      final childOutletName = futureChild.value.outlet;
      _deactivateRoutes(futureChild, children[childOutletName], contexts);
      children.remove(childOutletName);
    }
    // De-activate the routes that will not be re-used.
    for (final v in children.values) {
      _deactivateRouteAndItsChildren(v, contexts);
    }
  }

  void _deactivateRoutes(
      TreeNode<ActivatedRoute> futureNode, TreeNode<ActivatedRoute>? currNode, ChildrenOutletContexts parentContext) {
    final future = futureNode.value;
    final curr = currNode?.value;
    if (identical(future, curr)) {
      // Reusing the node, check to see if the children need to be
      // de-activated.
      if (future.component != null) {
        // If we have a normal route, we need to go through an outlet.
        final context = parentContext.getContext(future.outlet);
        if (context != null) _deactivateChildRoutes(futureNode, currNode, context.children);
      } else {
        // If we have a componentless route, we recurse but keep the same
        // outlet map.
        _deactivateChildRoutes(futureNode, currNode, parentContext);
      }
    } else if (curr != null) {
      // Deactivate the current route which will not be re-used.
      _deactivateRouteAndItsChildren(currNode!, parentContext);
    }
  }

  void _deactivateRouteAndItsChildren(TreeNode<ActivatedRoute> route, ChildrenOutletContexts parentContexts) {
    // If there is no component, the Route is never attached to an outlet
    // (because there is no component to attach).
    final isErrorComponentActive = parentContexts.getContext(route.value.outlet)?.outlet?.isErrorComponentActive ?? false;
    if (!isErrorComponentActive &&
        route.value.component != null &&
        routeReuseStrategy.shouldDetach(route.value.snapshot)) {
      _detachAndStoreRouteSubtree(route, parentContexts);
    } else {
      _deactivateRouteAndOutlet(route, parentContexts);
    }
  }

  void _detachAndStoreRouteSubtree(TreeNode<ActivatedRoute> route, ChildrenOutletContexts parentContexts) {
    final context = parentContexts.getContext(route.value.outlet);
    final contexts = context != null && route.value.component != null ? context.children : parentContexts;
    final children = nodeChildrenAsMap(route, _routeOutlet);
    for (final treeNode in children.values) {
      _deactivateRouteAndItsChildren(treeNode, contexts);
    }
    if (context != null && context.outlet != null) {
      final componentRef = context.outlet!.detach();
      final childContexts = context.children.onOutletDeactivated();
      context.resetChildren();
      routeReuseStrategy.store(route.value.snapshot, DetachedRouteHandleInternal(childContexts, componentRef, route));
    }
  }

  void _deactivateRouteAndOutlet(TreeNode<ActivatedRoute> route, ChildrenOutletContexts parentContexts) {
    final context = parentContexts.getContext(route.value.outlet);
    // The context could be `null` if we are on a componentless route but
    // there may still be children that need deactivating.
    final contexts = context != null && route.value.component != null ? context.children : parentContexts;
    final children = nodeChildrenAsMap(route, _routeOutlet);
    for (final treeNode in children.values) {
      _deactivateRouteAndItsChildren(treeNode, contexts);
    }
    if (context != null) {
      if (context.outlet != null) {
        // Destroy the component.
        context.outlet!.deactivate();
        // Destroy the contexts for all the outlets that were in the
        // component.
        context.children.onOutletDeactivated();
      }
      // Clear the information about the attached component on the context
      // but keep the reference to the outlet.
      context.attachRef = null;
      context.route = null;
    }
    // Not reached by the routes that a `RouteReuseStrategy` detaches, which
    // keep their resources (see [destroyDetachedRouteHandle]).
    route.value._localInjector?.destroy();
  }

  void _activateChildRoutes(
      TreeNode<ActivatedRoute> futureNode, TreeNode<ActivatedRoute>? currNode, ChildrenOutletContexts contexts) {
    final children = nodeChildrenAsMap(currNode, _routeOutlet);
    for (final c in futureNode.children) {
      _activateRoutes(c, children[c.value.outlet], contexts);
      forwardEvent(ActivationEnd(c.value.snapshot));
    }
    if (futureNode.children.isNotEmpty) {
      forwardEvent(ChildActivationEnd(futureNode.value.snapshot));
    }
  }

  void _activateRoutes(
      TreeNode<ActivatedRoute> futureNode, TreeNode<ActivatedRoute>? currNode, ChildrenOutletContexts parentContexts) {
    final future = futureNode.value;
    final curr = currNode?.value;
    advanceActivatedRoute(future);
    // Reusing the node.
    if (identical(future, curr)) {
      if (future.component != null) {
        // If we have a normal route, we need to go through an outlet.
        final context = parentContexts.getOrCreateContext(future.outlet);
        if (context.outlet?.isErrorComponentActive ?? false) {
          context.outlet!.deactivate();
          context.outlet!.activateWith(future, context.injector);
        }
        _activateChildRoutes(futureNode, currNode, context.children);
      } else {
        // If we have a componentless route, we recurse but keep the same
        // outlet map.
        _activateChildRoutes(futureNode, currNode, parentContexts);
      }
    } else {
      if (future.component != null) {
        // If we have a normal route, we need to place the component into
        // the outlet and recurse.
        final context = parentContexts.getOrCreateContext(future.outlet);
        if (routeReuseStrategy.shouldAttach(future.snapshot)) {
          final stored = routeReuseStrategy.retrieve(future.snapshot)! as DetachedRouteHandleInternal;
          routeReuseStrategy.store(future.snapshot, null);
          context.children.onOutletReAttached(stored.contexts);
          context.attachRef = stored.componentRef;
          context.route = stored.route.value;
          if (context.outlet != null) {
            // Attach right away when the outlet has already been
            // instantiated. Otherwise attach from `RouterOutlet.ngOnInit`
            // when it is instantiated.
            context.outlet!.attach(stored.componentRef, stored.route.value);
          }
          advanceActivatedRoute(stored.route.value);
          _activateChildRoutes(futureNode, null, context.children);
        } else {
          context.attachRef = null;
          context.route = future;
          if (context.outlet != null) {
            // Activate the outlet when it has already been instantiated.
            // Otherwise it will get activated from its `ngOnInit` when
            // instantiated.
            context.outlet!.activateWith(future, context.injector);
          }
          _activateChildRoutes(futureNode, null, context.children);
        }
      } else {
        // If we have a componentless route, we recurse but keep the same
        // outlet map.
        _activateChildRoutes(futureNode, null, parentContexts);
      }
    }
    if (ngDevModeEnabled) {
      final context = parentContexts.getOrCreateContext(future.outlet);
      final outlet = context.outlet;
      if (outlet != null &&
          inputBindingEnabled &&
          !outlet.supportsBindingToComponentInputs &&
          !_warnedAboutUnsupportedInputBinding) {
        // ignore: avoid_print
        print("'withComponentInputBinding' feature is enabled but "
            'this application is using an outlet that may not support binding to component inputs.');
        _warnedAboutUnsupportedInputBinding = true;
      }
    }
  }
}

String _routeOutlet(ActivatedRoute r) => r.outlet;
