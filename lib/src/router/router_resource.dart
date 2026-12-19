// Port of angular/packages/router/src/router_resource.ts,
// router_resource_feature.ts and operators/setup_and_run_resources.ts.
part of 'router_library.dart';

/// The resources of a route, by name: the result of [Route.resources].
typedef ResourceResult = Map<String, Resource<Object?>>;

/// The resources of an [ActivatedRoute], by name.
typedef RouterResources = Map<String, RouterResource<Object?>>;

/// The contextual information given to a [Route.resources] function
/// (Angular's `ResourceContext`).
class ResourceContext {
  const ResourceContext({
    required this.params,
    required this.queryParams,
    required this.fragment,
    required this.data,
    required this.resources,
  });

  /// The path and matrix parameters of the route.
  final Signal<Params> params;

  /// The query parameters of the route.
  final Signal<Params> queryParams;

  /// The URL fragment.
  final Signal<String?> fragment;

  /// The data provided in the route configuration, and the resolved data.
  final Signal<Data> data;

  /// The resources inherited from the ancestor routes, by name.
  ///
  /// Read it in a reactive context such as the `params` function of a
  /// resource (`params: (c) => c.chain(ctx.resources()['user']!)`) rather than
  /// synchronously in the `resources` function: those of the ancestors may
  /// still be running.
  final Signal<ResourceResult> resources;
}

/// The resources given as non-blocking (Angular's `BLOCKING_SYMBOL`).
final Expando<bool> _nonBlockingResources = Expando<bool>('nonBlocking');

/// Marks [resource] as non-blocking: the router does not wait for it to
/// complete the navigation (Angular's `nonBlocking`).
R nonBlocking<R extends Resource<Object?>>(R resource) {
  _nonBlockingResources[resource] = true;
  return resource;
}

/// A resource of a route: its state is frozen during the navigations, and
/// until the reload that follows a cancelled one (Angular's
/// `InternalRouterResource`).
final class RouterResource<T> implements GenericResource<T> {
  RouterResource._(this._source, this._resource, this._frozenSnapshot)
      : _isBlocking = _nonBlockingResources[_source] != true;

  /// The resource given by the route configuration.
  final Resource<T> _source;
  final Resource<T> _resource;
  final Signal<ResourceSnapshot<T>?> _frozenSnapshot;

  /// Whether navigations wait for the resource.
  final bool _isBlocking;

  @override
  Signal<T> get value => _resource.value;

  @override
  Signal<ResourceStatus> get status => _resource.status;

  @override
  Signal<Object?> get error => _resource.error;

  @override
  Signal<bool> get isLoading => _resource.isLoading;

  @override
  Signal<ResourceSnapshot<T>> get snapshot => _resource.snapshot;

  @override
  bool hasValue() => _resource.hasValue();

  @override
  R withValueType<R>(R Function<V>(Resource<V> resource) fn) => fn<T>(this);

  /// Reloads the resource. Returns false when it does not support it, or
  /// during a navigation (or the recovery of a cancelled one): the router is
  /// tracking its state then.
  bool reload() {
    if (_frozenSnapshot() != null) return false;
    return _reloadResource(_source);
  }
}

bool _reloadResource(Resource<Object?> resource) => switch (resource) {
      WritableResource<Object?>() => resource.reload(),
      RouterResource<Object?>() => resource.reload(),
      _ => false,
    };

/// Wraps [source] to make it cooperate with the router: its state is frozen
/// during the navigations, and restored when they are cancelled (Angular's
/// `routerResource`). Must be called in an injection context.
RouterResource<T> routerResource<T>(Resource<T> source) {
  if (ngDevModeEnabled) assertInInjectionContext(routerResource);
  final router = inject<Router>(Router);

  // Keeps the previous state displayed during the pending navigations or the
  // recovery of a cancelled one.
  final frozenSnapshot = signal<ResourceSnapshot<T>?>(null);

  // After a cancelled navigation the router reverts to the previous state,
  // which may load the resource again because the signals it depends on
  // changed. The frozen state is kept until then, to avoid showing the loading
  // of data that was just displayed.
  final isRollbackRecoveryPending = signal(false);

  final subscription = router.events.listen((e) {
    switch (e) {
      case NavigationStart():
        isRollbackRecoveryPending.set(false);
        if (untracked(frozenSnapshot.call) == null) frozenSnapshot.set(untracked(source.snapshot.call));
      case NavigationEnd():
        frozenSnapshot.set(null);
        isRollbackRecoveryPending.set(false);
      case NavigationSkipped():
        // Navigating to the current URL cancels the navigation in progress.
        if (untracked(frozenSnapshot.call) != null) isRollbackRecoveryPending.set(true);
      case NavigationError():
        isRollbackRecoveryPending.set(true);
      case NavigationCancel(:final code):
        if (code != NavigationCancellationCode.SupersededByNewNavigation &&
            code != NavigationCancellationCode.Redirect) {
          isRollbackRecoveryPending.set(true);
        }
      default:
    }
  });
  inject<DestroyRef>(DestroyRef).onDestroy(subscription.cancel);

  effect((_) {
    if (isRollbackRecoveryPending() && !source.isLoading()) {
      isRollbackRecoveryPending.set(false);
      frozenSnapshot.set(null);
    }
  });

  final resource = resourceFromSnapshots<T>(() => frozenSnapshot() ?? source.snapshot());
  return RouterResource<T>._(source, resource, frozenSnapshot);
}

/// [routerResource] with the value type that [source] was created with
/// (the resources of a route are listed as `Resource<Object?>`).
RouterResource<Object?> _wrapResource(Resource<Object?> source) =>
    source is GenericResource<Object?> ? source.withValueType(routerResource) : routerResource<Object?>(source);

/// The contract between the router and the route resources (Angular's
/// `RouterResourcesFeatureImplementation`), provided by
/// [withRouterResources].
abstract interface class RouterResourcesFeatureImplementation {
  /// Runs the [Route.resources] functions of the new routes of [transition],
  /// and waits for the blocking resources.
  Future<void> setupAndRunResources(NavigationTransition transition, AbortSignal abortSignal);

  /// Binds the values of the blocking resources of [route] to the inputs of
  /// the routed component. Returns the effects, and the inputs they handle.
  (List<EffectRef>, Set<String>) createResourceOutletBindingEffects(
      ComponentRef<Object?> componentRef, ActivatedRoute route, bool isErrorComponentActive);
}

const InjectionToken<RouterResourcesFeatureImplementation> ROUTER_RESOURCES_FEATURE =
    InjectionToken<RouterResourcesFeatureImplementation>('Router Resources Feature');

/// The implementation of the route resources.
class RouterResourcesFeatureImpl implements RouterResourcesFeatureImplementation {
  const RouterResourcesFeatureImpl();

  /// Non-blocking resources are bound as [Resource]s by the route data.
  /// Blocking ones are resolved when the navigation completes: their value is
  /// bound, and kept up to date by an effect.
  @override
  (List<EffectRef>, Set<String>) createResourceOutletBindingEffects(
      ComponentRef<Object?> componentRef, ActivatedRoute route, bool isErrorComponentActive) {
    final effects = <EffectRef>[];
    final handledInputs = <String>{};
    final resources = route.resources;
    if (resources == null) return (effects, handledInputs);
    for (final name in componentRef.def.inputs.keys) {
      if (isErrorComponentActive && name == 'error') continue;
      final resource = resources[name];
      if (resource == null || !resource._isBlocking) continue;
      componentRef.setInput(name, untracked(resource.value.call));
      effects.add(runInInjectionContext(
          componentRef.injector, () => effect((_) => componentRef.setInput(name, resource.value()))));
      handledInputs.add(name);
    }
    return (effects, handledInputs);
  }

  @override
  Future<void> setupAndRunResources(NavigationTransition transition, AbortSignal abortSignal) async {
    final newlyCreatedRoutes = transition.newlyCreatedRoutes;
    final targetRouterState = transition.targetRouterState;
    if (newlyCreatedRoutes == null || targetRouterState == null || abortSignal.aborted) return;

    final setups = <Future<void>>[];
    void traverse(TreeNode<ActivatedRoute> node, ActivatedRoute? parentRoute) {
      final route = node.value;
      final resources = route.routeConfig?.resources;
      if (resources != null || parentRoute?._resourceContextSignal != null) {
        _initializeRouteResources(route, parentRoute);
      }
      if (resources != null) {
        if (newlyCreatedRoutes.contains(route)) {
          setups.add(_setupNewRouterResources(route, parentRoute, resources, abortSignal));
        } else {
          _updateExistingResources(route);
        }
      }
      for (final child in node.children) {
        traverse(child, route);
      }
    }

    traverse(targetRouterState.rootNode, null);
    await Future.wait(setups, eagerError: true);

    final blocking = <Future<void>>[];
    _finalizeResources(targetRouterState.rootNode, null, blocking, abortSignal);
    await Future.wait(blocking, eagerError: true);
  }

  /// Initializes the signal behind `ctx.resources` of the descendants of
  /// [route].
  ///
  /// Parents first, before any `resources` function reads it: the descendants
  /// always have a signal to read, even while the asynchronous function of an
  /// ancestor is pending.
  static void _initializeRouteResources(ActivatedRoute route, ActivatedRoute? parentRoute) {
    if (route._resourceContextSignal != null) return;
    // The inherited resources are those of the parent at activation time. A
    // `RouteReuseStrategy` that detaches a child while its parent is
    // deactivated loses them: reattaching it under a new parent is not
    // supported.
    final parentContext = parentRoute?._resourceContextSignal;
    if (route.routeConfig?.resources == null) {
      route._resourceContextSignal = parentContext;
      return;
    }
    final ownRawResources = route._ownRawResourcesSignal = signal<ResourceResult?>(null);
    route._resourceContextSignal = computed(() {
      final parentResources = parentContext?.call();
      final ownResources = ownRawResources();
      if (ownResources == null) {
        // Keeps the resources that read it in their `params` loading while the
        // `resources` function of this route runs.
        if (isInParamsFunction()) throw ResourceParamsStatus.loading;
        throw RuntimeError(
            RouterErrorCode.cannotReadResourcesSynchronously,
            ngDevModeEnabled
                ? "Router resources should be accessed inside a resource's 'params' "
                    "(e.g. `resource(params: (c) => c.chain(ctx.resources()['name']!), ...)`)."
                : null);
      }
      return {...?parentResources, ...ownResources};
    });
  }

  static Future<void> _setupNewRouterResources(ActivatedRoute route, ActivatedRoute? parentRoute,
      RouteResourcesFn resourcesFn, AbortSignal abortSignal) async {
    // Attached to the route, which destroys it when deactivated.
    final injector = route._localInjector ??= createEnvironmentInjector([], route._futureSnapshot._environmentInjector);
    final context = ResourceContext(
      params: route.paramsSignal,
      queryParams: route.queryParamsSignal,
      fragment: route.fragmentSignal,
      data: route.dataSignal,
      resources: parentRoute?._resourceContextSignal ?? signal<ResourceResult>(const {}).asReadonly(),
    );
    final resultOr = runInInjectionContext(injector, () => resourcesFn(context));
    final result = resultOr is Future<ResourceResult> ? await resultOr : resultOr;
    if (abortSignal.aborted) return;
    // The route exposes the wrappers, frozen during the navigations, and its
    // descendants get the raw resources, so that the chained ones can load.
    route._ownResources = runInInjectionContext(
        injector, () => {for (final MapEntry(:key, :value) in result.entries) key: _wrapResource(value)});
    route._ownRawResourcesSignal?.set(result);
  }

  /// Retries the failed resources of a reused route: they are not loaded
  /// again by themselves when the parameters did not change.
  static void _updateExistingResources(ActivatedRoute route) {
    final ownResources = route._ownResources;
    if (ownResources == null) return;
    for (final RouterResource(:_source) in ownResources.values) {
      if (untracked(_source.status.call) == ResourceStatus.error) _reloadResource(_source);
    }
  }

  /// Sets the resources of the routes, once all the `resources` functions
  /// completed, and collects the blocking ones.
  static void _finalizeResources(TreeNode<ActivatedRoute> node, ActivatedRoute? parentRoute,
      List<Future<void>> blocking, AbortSignal abortSignal) {
    final route = node.value;
    if (route._resourceContextSignal != null) {
      final ownResources = route._ownResources;
      final resources = route._resources ??= {...?parentRoute?.resources, ...?ownResources};
      route._futureSnapshot._resources = resources;
      final injector = route._localInjector;
      if (ownResources != null && injector != null && !abortSignal.aborted) {
        for (final resource in ownResources.values) {
          if (resource._isBlocking) blocking.add(_waitForResource(resource._source, injector, abortSignal));
        }
      }
    }
    for (final child in node.children) {
      _finalizeResources(child, route, blocking, abortSignal);
    }
  }

  /// Completes when [source] is not loading, with its error if it failed.
  static Future<void> _waitForResource(
      Resource<Object?> source, EnvironmentInjector injector, AbortSignal abortSignal) {
    final completer = Completer<void>();
    EffectRef? blockingEffect;
    void Function()? removeAbortListener;
    void Function()? unregisterDestroy;

    void done([Object? error]) {
      if (completer.isCompleted) return;
      blockingEffect?.destroy();
      removeAbortListener?.call();
      unregisterDestroy?.call();
      error == null ? completer.complete() : completer.completeError(error);
    }

    removeAbortListener = abortSignal.onAbort(done);
    unregisterDestroy = injector.get<DestroyRef>(DestroyRef).onDestroy(done);
    blockingEffect = runInInjectionContext(
        injector,
        () => effect((_) {
              if (completer.isCompleted) return;
              if (source.status() == ResourceStatus.error) {
                done(source.error());
              } else if (!source.isLoading()) {
                done();
              }
            }, manualCleanup: true));
    return completer.future;
  }
}
