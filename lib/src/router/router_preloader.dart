// Port of angular/packages/router/src/router_preloader.ts.
part of 'router_library.dart';

/// Provides a preloading strategy (Angular's `PreloadingStrategy`).
///
/// Observables are mapped to futures: [preload] receives a function
/// starting the load of [route] and returns a future completing when the
/// preloading of the route is done.
abstract class PreloadingStrategy {
  const PreloadingStrategy();

  Future<Object?> preload(Route route, Future<Object?> Function() load);
}

/// Provides a preloading strategy that preloads all modules as quickly as
/// possible (Angular's `PreloadAllModules`).
///
/// ```dart
/// provideRouter(routes, [withPreloading(PreloadAllModules)])
/// ```
class PreloadAllModules extends PreloadingStrategy {
  const PreloadAllModules();

  @override
  Future<Object?> preload(Route route, Future<Object?> Function() load) =>
      Future<Object?>.sync(load).then<Object?>((v) => v, onError: (Object _) => null);
}

/// Provides a preloading strategy that does not preload any modules
/// (Angular's `NoPreloading`, the default).
class NoPreloading extends PreloadingStrategy {
  const NoPreloading();

  @override
  Future<Object?> preload(Route route, Future<Object?> Function() load) => Future<Object?>.value();
}

/// The preloader optimistically loads all router configurations to make
/// navigations into lazily-loaded sections of the application faster
/// (Angular's `RouterPreloader`).
///
/// The preloader runs in the background. When the router bootstraps, the
/// preloader starts listening to all navigation events. After every such
/// event, the preloader will check if any configurations can be loaded
/// lazily.
class RouterPreloader implements OnDestroy {
  RouterPreloader()
      : _router = inject<Router>(Router),
        _injector = inject<EnvironmentInjector>(EnvironmentInjector),
        _preloadingStrategy = inject<PreloadingStrategy>(PreloadingStrategy),
        _loader = inject<RouterConfigLoader>(RouterConfigLoader);

  final Router _router;
  final EnvironmentInjector _injector;
  final PreloadingStrategy _preloadingStrategy;
  final RouterConfigLoader _loader;

  StreamSubscription<Event>? _subscription;

  /// `concatMap`: preloads triggered by navigations run one after another.
  Future<void> _queue = Future<void>.value();

  void setUpPreloading() {
    _subscription = _router.events.listen((e) {
      if (e is! NavigationEnd) return;
      _queue = _queue.then((_) {
        if (_subscription == null) return null;
        return preload();
      }).catchError((Object error, StackTrace st) {
        // An error terminates the RxJS subscription (and is reported).
        _subscription?.cancel();
        _subscription = null;
        Zone.current.handleUncaughtError(error, st);
      });
    });
  }

  /// Preloads the lazy routes of the current configuration.
  Future<void> preload() => _processRoutes(_injector, _router.config);

  /// Unsubscribes from the router events.
  @override
  void ngOnDestroy() {
    _subscription?.cancel();
    _subscription = null;
  }

  // TODO(router): `loadConfig` / deferred route injectors
  // (`hasUnloadedConfig`, `DeferredInjector`) are not ported.
  Future<void> _processRoutes(EnvironmentInjector injector, Routes routes) {
    final res = <Future<void>>[];
    for (final route in routes) {
      final routeInjector = getOrCreateRouteInjectorIfNeeded(route, injector);
      final childInjector = route._loadedInjector ?? routeInjector;

      // Note that `canLoad` is only checked as a condition that prevents
      // `loadChildren` and not `loadComponent`. `canLoad` guards only block
      // loading of child routes by design which happens to include
      // `loadChildren` for standalone components.
      final preloadChildren = route.loadChildren != null && route._loadedRoutes == null && route.canLoad == null;
      if (preloadChildren || (route.loadComponent != null && route._loadedComponent == null)) {
        res.add(_preloadConfig(routeInjector, route, preloadChildren));
      }
      final children = route.children ?? route._loadedRoutes;
      if (children != null) {
        res.add(_processRoutes(childInjector, children));
      }
    }
    // `from(res).pipe(mergeAll())`: completes when all complete, fails on
    // the first error.
    return Future.wait(res, eagerError: true);
  }

  Future<void> _preloadConfig(EnvironmentInjector injector, Route route, bool preloadChildren) {
    return _preloadingStrategy.preload(route, () {
      if (injector.destroyed) return Future<Object?>.value();
      final loaders = <Future<Object?>>[];
      if (route.loadComponent != null && route._loadedComponent == null) {
        loaders.add(_loader.loadComponent(injector, route));
      }
      if (preloadChildren) {
        loaders.add(_loader
            .loadChildren(injector, route)
            .then((config) => _processRoutes(config.injector ?? injector, config.routes)));
      }
      return Future.wait(loaders, eagerError: true);
    });
  }
}
