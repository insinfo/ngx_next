part of 'router_library.dart';

// Port of
// angular/packages/router/src/statemanager/navigation_state_manager.ts.

/// The `info` of the navigations started by the router.
class _RouterNavigationInfo {
  const _RouterNavigationInfo({required this.intercept});

  final bool intercept;
}

/// The navigation being processed by [NavigationStateManager].
class _CurrentNavigation {
  _CurrentNavigation();

  _CurrentNavigation.from(_CurrentNavigation other)
      : removeAbortListener = other.removeAbortListener,
        routerTransition = other.routerTransition,
        rejectNavigateEvent = other.rejectNavigateEvent,
        resolveHandler = other.resolveHandler,
        navigationEvent = other.navigationEvent,
        commitUrl = other.commitUrl;

  void Function()? removeAbortListener;
  Navigation? routerTransition;

  /// Fails the intercepted `navigate` event.
  void Function()? rejectNavigateEvent;

  /// Finishes the intercepted `navigate` event.
  void Function()? resolveHandler;
  NavigateEvent? navigationEvent;

  /// Changes the URL. Set while the URL change is deferred.
  Future<void> Function()? commitUrl;
}

/// A [StateManager] on the browser's Navigation API (Angular's
/// `NavigationStateManager`): the navigations of the router are navigations
/// of the browser, and the router handles the ones started outside of it.
class NavigationStateManager extends StateManager {
  NavigationStateManager() {
    _appRootUrl = _browserUrl(
        location.prepareExternalUrl('/'), parseUrlParts(inject<PlatformLocation>(PlatformLocation).href));
    _activeHistoryEntry = _navigation.currentEntry!;
    final remove = _navigation.onNavigate(_handleNavigate);
    inject<DestroyRef>(DestroyRef).onDestroy(remove);
  }

  final EnvironmentInjector _injector = inject<EnvironmentInjector>(EnvironmentInjector);
  final PlatformNavigation _navigation = inject<PlatformNavigation>(PlatformNavigation);
  final bool _inMemoryScrollingEnabled = inject<RouterScroller?>(ROUTER_SCROLLER, optional: true) != null;
  final bool _precommitHandlerSupported = inject<bool>(PRECOMMIT_HANDLER_SUPPORTED);

  /// The root URL of the application, considering the base href.
  late final UrlParts _appRootUrl;

  /// The entry of the last successfully activated router state, to which the
  /// browser returns if a navigation is canceled or fails.
  late NavigationHistoryEntry _activeHistoryEntry;

  _CurrentNavigation _currentNavigation = _CurrentNavigation();

  /// Set while a traversal that was redirected changes the URL. A new browser
  /// navigation would abort it.
  Future<void>? _redirectedTraversal;

  /// The navigations started outside of the router. Listened to while the
  /// router handles them.
  final Subject<({String path, RestoredState? state, bool hasUAVisualTransition})> _nonRouterEntryChanges =
      Subject<({String path, RestoredState? state, bool hasUAVisualTransition})>();

  bool get _registered => _nonRouterEntryChanges.hasListener;

  @override
  StreamSubscription<Object?> registerNonRouterCurrentEntryChangeListener(
      void Function(String url, RestoredState? state, NavigationTrigger trigger, NavigationExtras extras,
              bool hasUAVisualTransition)
          listener) {
    _activeHistoryEntry = _navigation.currentEntry!;
    return _nonRouterEntryChanges.listen((change) => listener(
          change.path,
          change.state,
          NavigationTrigger.popstate,
          // Without precommit handlers, the URL has already changed.
          NavigationExtras(replaceUrl: !_precommitHandlerSupported),
          change.hasUAVisualTransition,
        ));
  }

  // `async`, as in Angular: an error does not abort the router navigation.
  @override
  Future<void> handleRouterEvent(Object e, Navigation currentTransition) async {
    final transition = currentTransition;
    _currentNavigation = _CurrentNavigation.from(_currentNavigation)..routerTransition = transition;
    if (e is NavigationStart) {
      updateStateMemento();
      // With precommit handlers, the navigation can be created now and
      // redirected later.
      if (_precommitHandlerSupported && _redirectedTraversal == null) _maybeCreateNavigationForTransition(transition);
    } else if (e is NavigationSkipped) {
      _finishNavigation();
      commitTransition(transition);
    } else if (e is BeforeRoutesRecognized) {
      transition.routesRecognizeHandler.deferredHandle = _defer(() async {
        if (urlUpdateStrategy == UrlUpdateStrategy.eager) return _commitUrl(transition);
        return true;
      });
    } else if (e is BeforeActivateRoutes) {
      transition.beforeActivateHandler.deferredHandle = _defer(() async {
        if (urlUpdateStrategy == UrlUpdateStrategy.deferred && !await _commitUrl(transition)) return false;
        commitTransition(transition);
        return true;
      });
    } else if (e is NavigationCancel || e is NavigationError) {
      // A redirect before the URL has changed is done by `commitUrl`, with
      // the same NavigateEvent.
      final redirectingBeforeUrlCommit = e is NavigationCancel &&
          e.code == NavigationCancellationCode.Redirect &&
          _currentNavigation.commitUrl != null;
      if (redirectingBeforeUrlCommit) {
        if (_currentNavigation.navigationEvent?.navigationType == NavigationType.traverse) {
          // Traversals cannot be redirected: commit this one, then the
          // redirect replaces its entry. Angular does not wait for the
          // commit, so that the redirect aborts the traversal.
          final event = _currentNavigation.navigationEvent!;
          _finishNavigation();
          _waitForRedirectedTraversal(event);
        }
        return;
      }
      unawaited(_cancel(transition, e));
    } else if (e is NavigationEnd) {
      final _CurrentNavigation(:resolveHandler, :removeAbortListener) = _currentNavigation;
      _currentNavigation = _CurrentNavigation();
      // The handler completes after the next render. The navigation can still
      // be aborted until then, which does not matter anymore.
      removeAbortListener?.call();
      _activeHistoryEntry = _navigation.currentEntry!;
      // The browser restores the scroll position and the focus when the
      // handler completes, so the new content must be rendered.
      // On the server there are no render hooks, and nothing to wait for.
      if (isPlatformServer(_injector.get<String>(PLATFORM_ID))) {
        resolveHandler?.call();
      } else {
        afterNextRender(() => resolveHandler?.call(), phase: AfterRenderPhase.read, injector: _injector);
      }
    }
  }

  /// A future that completes when [step] returns true. If it returns false
  /// the navigation stops there: the abort signal cancels it.
  static Future<void> _defer(Future<bool> Function() step) {
    final completer = Completer<void>();
    unawaited(step().then((proceed) {
      if (proceed) completer.complete();
    }));
    return completer.future;
  }

  /// Changes the URL; returns whether it did.
  Future<bool> _commitUrl(Navigation transition) async {
    try {
      if (_redirectedTraversal case final traversal?) await traversal;
      _maybeCreateNavigationForTransition(transition);
      final _CurrentNavigation(:navigationEvent, :commitUrl) = _currentNavigation;
      await commitUrl?.call();
      if (commitUrl == null && navigationEvent?.navigationType == NavigationType.traverse) {
        await _traversalCommitted(navigationEvent!);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void _maybeCreateNavigationForTransition(Navigation transition) {
    final _CurrentNavigation(:navigationEvent, :commitUrl) = _currentNavigation;
    // `commitUrl` can redirect the event. A traversal restores a previous
    // state as it is. Other navigations started outside of the router are
    // replaced by one that has the router's state.
    if (commitUrl != null ||
        (navigationEvent != null &&
            navigationEvent.navigationType == NavigationType.traverse &&
            _eventAndRouterDestinationsMatch(navigationEvent, transition))) {
      return;
    }
    // The new navigation aborts the signal of the previous event, which must
    // not abort this transition.
    _currentNavigation.removeAbortListener?.call();
    _navigate(createBrowserPath(transition), transition);
  }

  /// Starts the browser navigation of [transition].
  void _navigate(String internalPath, Navigation transition) {
    final path = transition.extras.skipLocationChange
        ? _navigation.currentEntry!.url!
        : location.prepareExternalUrl(internalPath);
    // https://issues.chromium.org/issues/460137775: the URL might not have
    // changed yet, although the router assumes it has and asks to replace the
    // entry.
    if (_navigation.transition == null && _currentNavigation.navigationEvent != null) {
      transition._extras = _copyExtras(transition.extras, replaceUrl: false);
    }
    final replace = location.isCurrentPathEqualTo(path) ||
        transition.extras.replaceUrl ||
        transition.extras.skipLocationChange;
    // Aborted navigations are expected: their errors are not reported.
    _navigation.navigate(
      path,
      state: _navigationState(transition),
      history: replace ? NavigationHistoryBehavior.replace : NavigationHistoryBehavior.push,
      info: const _RouterNavigationInfo(intercept: true),
    ).ignore();
  }

  /// Finishes the current navigation, changing the URL if needed.
  void _finishNavigation() {
    _currentNavigation.commitUrl?.call().ignore();
    _currentNavigation.resolveHandler?.call();
    _currentNavigation = _CurrentNavigation();
  }

  /// Makes the next navigation wait until the traversal of [event], which
  /// was redirected, has changed the URL.
  void _waitForRedirectedTraversal(NavigateEvent event) {
    final committed = _traversalCommitted(event);
    if (committed == null) return;
    late final Future<void> traversal;
    traversal = committed.whenComplete(() {
      if (identical(_redirectedTraversal, traversal)) _redirectedTraversal = null;
    });
    _redirectedTraversal = traversal;
  }

  /// Completes when the traversal of [event] has changed the URL or was
  /// aborted; null if it already has. Browsers change it some time after the
  /// event, even if the commit is not deferred.
  Future<void>? _traversalCommitted(NavigateEvent event) {
    final key = event.destination.key;
    if (event.signal.aborted || _navigation.currentEntry!.key == key) return null;
    final completer = Completer<void>();
    late final void Function() remove;
    void done() {
      if (completer.isCompleted) return;
      remove();
      completer.complete();
    }

    remove = _navigation.onCurrentEntryChange((_) {
      if (_navigation.currentEntry!.key == key) done();
    });
    event.signal.addListener(done);
    return completer.future;
  }

  /// Restores the browser URL to what it was before [transition].
  Future<void> _cancel(Navigation transition, Object cause) async {
    final event = _currentNavigation.navigationEvent;
    _currentNavigation.rejectNavigateEvent?.call();
    final cleared = _currentNavigation = _CurrentNavigation();
    // Do not reset the history if the navigation was redirected or
    // superseded.
    if (isRedirectingEvent(cause)) {
      if (cause is NavigationCancel &&
          cause.code == NavigationCancellationCode.Redirect &&
          identical(routerState, transition.targetRouterState)) {
        _resetInternalState(transition.finalUrl, false);
      }
      if (cause is NavigationCancel &&
          cause.code == NavigationCancellationCode.Redirect &&
          event?.navigationType == NavigationType.traverse) {
        _waitForRedirectedTraversal(event!);
      }
      return;
    }
    final isTraversalReset = canceledNavigationResolution == CanceledNavigationResolution.computed &&
        _navigation.currentEntry!.key != _activeHistoryEntry.key;
    _resetInternalState(transition.finalUrl, isTraversalReset);

    if (_navigation.currentEntry!.id == _activeHistoryEntry.id) return;

    // An abort might come from another navigation that is starting, which the
    // event does not tell: https://github.com/WICG/navigation-api/issues/288
    if (cause is NavigationCancel && cause.code == NavigationCancellationCode.Aborted) {
      await Future<void>.value();
      if (!identical(_currentNavigation, cleared)) return;
    }

    const info = _RouterNavigationInfo(intercept: false);
    if (isTraversalReset) {
      _navigation.traverseTo(_activeHistoryEntry.key, info: info).ignore();
    } else {
      _navigation.navigate(
        location.prepareExternalUrl(urlSerializer.serialize(getCurrentUrlTree())),
        state: _activeHistoryEntry.getState(),
        history: NavigationHistoryBehavior.replace,
        info: info,
      ).ignore();
    }
  }

  void _resetInternalState(UrlTree? finalUrl, bool traversalReset) {
    routerState = stateMemento.routerState;
    currentUrlTree = stateMemento.currentUrlTree;
    rawUrlTree =
        traversalReset ? stateMemento.rawUrlTree : urlHandlingStrategy.merge(currentUrlTree, finalUrl ?? rawUrlTree);
  }

  /// Handles the `navigate` events.
  void _handleNavigate(NavigateEvent event) {
    // Reloads must load the page again, and downloads would not happen if
    // they were intercepted.
    if (!event.canIntercept || event.navigationType == NavigationType.reload || event.downloadRequest != null) {
      return;
    }
    final eventInfo = event.info;
    final routerInfo = eventInfo is _RouterNavigationInfo ? eventInfo : null;
    if (routerInfo != null && !routerInfo.intercept) {
      // The router is restoring the URL. Without intercepting, the browser
      // would load it as a new document.
      event.intercept(const NavigationInterceptOptions(
          focusReset: NavigationResetBehavior.manual, scroll: NavigationResetBehavior.manual));
      return;
    }
    final triggeredByRouter = routerInfo != null;
    if (!triggeredByRouter) {
      if (!_isInApp(event.destination.url)) return;
      // The new navigation supersedes the router's. Navigations started by
      // the router have already cleaned up the previous one.
      _currentNavigation.routerTransition?.abort();
      if (!_registered) {
        _finishNavigation();
        return;
      }
    }

    final navigation = _currentNavigation = _CurrentNavigation.from(_currentNavigation)..navigationEvent = event;
    // If the browser aborts the navigation (stop button, another navigation),
    // the router's is aborted too.
    void abortHandler() => _currentNavigation.routerTransition?.abort();
    event.signal.addListener(abortHandler);
    navigation.removeAbortListener = () => event.signal.removeListener(abortHandler);

    final handler = Completer<void>()..future.ignore();
    final precommitHandler = Completer<void>()..future.ignore();
    navigation.rejectNavigateEvent = () {
      event.signal.removeListener(abortHandler);
      const reason = AbortError('The router canceled the navigation.');
      if (!precommitHandler.isCompleted) precommitHandler.completeError(reason);
      if (!handler.isCompleted) handler.completeError(reason);
    };
    navigation.resolveHandler = () {
      _currentNavigation.removeAbortListener?.call();
      if (!handler.isCompleted) handler.complete();
    };

    FutureOr<void> Function(NavigationPrecommitController controller)? precommit;
    if (_precommitHandlerSupported && event.cancelable) {
      final isTraversal = event.navigationType == NavigationType.traverse;
      final redirectController = Completer<NavigationPrecommitController>();
      precommit = (controller) {
        if (!isTraversal) redirectController.complete(controller);
        return precommitHandler.future;
      };
      navigation.commitUrl = () async {
        _currentNavigation.commitUrl = null; // Only called once.
        final transition = _currentNavigation.routerTransition;
        if (!isTraversal && transition != null && !transition.extras.skipLocationChange) {
          final internalPath = createBrowserPath(transition);
          final replace = location.isCurrentPathEqualTo(internalPath) || transition.extras.replaceUrl;
          final state = _navigationState(transition);
          final path = location.prepareExternalUrl(internalPath);
          (await redirectController.future).redirect(path,
              state: state, history: replace ? NavigationHistoryBehavior.replace : NavigationHistoryBehavior.push);
        }
        if (!precommitHandler.isCompleted) precommitHandler.complete();
        // Wait until the browser has changed the URL.
        try {
          await _navigation.transition?.committed;
        } catch (_) {
          // The abort signal cancels the navigation.
        }
      };
    }

    final extras = navigation.routerTransition?.extras;
    event.intercept(NavigationInterceptOptions(
      precommitHandler: precommit,
      handler: () => handler.future,
      scroll: _inMemoryScrollingEnabled
          ? NavigationResetBehavior.manual
          : extras?.scroll ?? NavigationResetBehavior.afterTransition,
      focusReset: extras?.focusReset,
    ));

    if (!triggeredByRouter) {
      _nonRouterEntryChanges.add((
        // `_isInApp` checked that the URL starts with the root URL.
        path: _browserUrl(event.destination.url).href.substring(_appRootUrl.href.length - 1),
        state: _asRestoredState(event.destination.getState()),
        hasUAVisualTransition: event.hasUAVisualTransition,
      ));
    }
  }

  bool _isInApp(String url) {
    final destination = _browserUrl(url);
    final rootPath = _appRootUrl.pathname;
    return destination.origin == _appRootUrl.origin &&
        (destination.pathname == rootPath ||
            destination.pathname.startsWith(rootPath.endsWith('/') ? rootPath : '$rootPath/'));
  }

  bool _eventAndRouterDestinationsMatch(NavigateEvent event, Navigation transition) {
    final eventUrl = _browserUrl(event.destination.url);
    final routerUrl = _browserUrl(location.prepareExternalUrl(createBrowserPath(transition)), eventUrl);
    return _sortedSearch(routerUrl.search) == _sortedSearch(eventUrl.search) &&
        routerUrl.hash == eventUrl.hash &&
        Location.stripTrailingSlash(routerUrl.pathname) == Location.stripTrailingSlash(eventUrl.pathname);
  }

  Map<String, Object?> _navigationState(Navigation transition) => {
        ...?transition.extras.state,
        ...routerUrlState(transition),
        // Used to restore the scroll position.
        _navigationIdKey: transition.id,
      };
}

final RegExp _notAsciiOrSpace = RegExp(r'[^\x21-\x7E]+', unicode: true);

/// Parses [url] as the browser's `URL` does, percent-encoding included.
UrlParts _browserUrl(String url, [UrlParts? base]) =>
    parseUrlParts(url.trim().replaceAllMapped(_notAsciiOrSpace, (m) => Uri.encodeComponent(m[0]!)), base: base);

/// The query parameters sorted by name (`URLSearchParams.sort()`).
String _sortedSearch(String search) {
  if (search.length < 2) return '';
  String decode(String value) {
    try {
      return Uri.decodeQueryComponent(value);
    } on ArgumentError {
      return value;
    }
  }

  final params = <String, List<String>>{};
  for (final param in search.substring(1).split('&')) {
    if (param.isEmpty) continue;
    final separator = param.indexOf('=');
    final name = decode(separator < 0 ? param : param.substring(0, separator));
    (params[name] ??= []).add(separator < 0 ? '' : decode(param.substring(separator + 1)));
  }
  return [
    for (final name in params.keys.toList()..sort())
      for (final value in params[name]!) '${Uri.encodeQueryComponent(name)}=${Uri.encodeQueryComponent(value)}',
  ].join('&');
}
