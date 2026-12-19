part of 'router_library.dart';

// Port of angular/packages/router/src/router_state.ts,
// create_router_state.ts and route_reuse_strategy.ts.

/// The state of the router as a tree of activated routes (Angular's
/// `RouterState`).
class RouterState extends Tree<ActivatedRoute> {
  RouterState(super.rootNode, this.snapshot) {
    _setRouterState<RouterState, ActivatedRoute>(this, rootNode, (r, s) => r._routerState = s);
  }

  /// The current snapshot of the router state.
  RouterStateSnapshot snapshot;

  @override
  String toString() => snapshot.toString();
}

RouterState createEmptyState(ComponentDef<Object?>? rootComponent, EnvironmentInjector injector) {
  final snapshot = createEmptyStateSnapshot(rootComponent, injector);
  final emptyUrl = BehaviorSubject<List<UrlSegment>>([UrlSegment('', {})]);
  final emptyParams = BehaviorSubject<Params>({});
  final emptyData = BehaviorSubject<Data>({});
  final emptyQueryParams = BehaviorSubject<Params>({});
  final fragment = BehaviorSubject<String?>('');
  final activated = ActivatedRoute._(emptyUrl, emptyParams, emptyQueryParams, fragment, emptyData, PRIMARY_OUTLET,
      rootComponent, snapshot.root);
  activated.snapshot = snapshot.root;
  final root = TreeNode<ActivatedRoute>(activated, []);
  return RouterState(root, snapshot);
}

RouterStateSnapshot createEmptyStateSnapshot(ComponentDef<Object?>? rootComponent, EnvironmentInjector injector) {
  final activated = ActivatedRouteSnapshot(
      [], const {}, const {}, '', const {}, PRIMARY_OUTLET, rootComponent, null, const {}, injector);
  return RouterStateSnapshot('', TreeNode<ActivatedRouteSnapshot>(activated, []));
}

/// Provides access to information about a route associated with a
/// component that is loaded in an outlet (Angular's `ActivatedRoute`).
///
/// Observables are mapped to broadcast [Stream]s backed by
/// [BehaviorSubject]s: a listener receives the current value first (in a
/// microtask after `listen`), then every change. The current values are
/// available synchronously through [snapshot] and the signal accessors
/// ([paramsSignal], ...).
class ActivatedRoute {
  ActivatedRoute._(this.urlSubject, this.paramsSubject, this.queryParamsSubject, this.fragmentSubject,
      this.dataSubject, this.outlet, this.component, ActivatedRouteSnapshot futureSnapshot)
      : _futureSnapshot = futureSnapshot;

  /// Creates a route with the given initial values (mainly for tests;
  /// Angular's constructor takes `BehaviorSubject`s).
  factory ActivatedRoute({
    List<UrlSegment>? url,
    Params? params,
    Params? queryParams,
    String? fragment,
    Data? data,
    String outlet = PRIMARY_OUTLET,
    ComponentDef<Object?>? component,
    required ActivatedRouteSnapshot futureSnapshot,
  }) =>
      ActivatedRoute._(
          BehaviorSubject<List<UrlSegment>>(url ?? []),
          BehaviorSubject<Params>(params ?? {}),
          BehaviorSubject<Params>(queryParams ?? {}),
          BehaviorSubject<String?>(fragment),
          BehaviorSubject<Data>(data ?? {}),
          outlet,
          component,
          futureSnapshot);

  ActivatedRouteSnapshot? _snapshot;

  /// The current snapshot of this route (set once the route is activated).
  ActivatedRouteSnapshot get snapshot => _snapshot!;
  set snapshot(ActivatedRouteSnapshot value) => _snapshot = value;

  bool get _hasSnapshot => _snapshot != null;

  ActivatedRouteSnapshot _futureSnapshot;
  late RouterState _routerState;

  final BehaviorSubject<List<UrlSegment>> urlSubject;
  final BehaviorSubject<Params> paramsSubject;
  final BehaviorSubject<Params> queryParamsSubject;
  final BehaviorSubject<String?> fragmentSubject;
  final BehaviorSubject<Data> dataSubject;

  /// The outlet name of the route.
  final String outlet;

  /// The component of the route (null for componentless routes).
  ComponentDef<Object?>? component;

  /// A stream of the URL segments matched by this route.
  Stream<List<UrlSegment>> get url => urlSubject;

  /// A stream of the matrix parameters scoped to this route.
  Stream<Params> get params => paramsSubject;

  /// A stream of the query parameters shared by all the routes.
  Stream<Params> get queryParams => queryParamsSubject;

  /// A stream of the URL fragment shared by all the routes.
  Stream<String?> get fragment => fragmentSubject;

  /// A stream of the static and resolved data of this route.
  Stream<Data> get data => dataSubject;

  Stream<String?>? _title;

  /// A stream of the resolved route title.
  Stream<String?> get title => _title ??= dataSubject.map((d) => d[RouteTitleKey] as String?);

  Stream<ParamMap>? _paramMap;
  Stream<ParamMap>? _queryParamMap;

  /// A stream of the required and optional parameters of this route.
  Stream<ParamMap> get paramMap => _paramMap ??= paramsSubject.map(convertToParamMap);

  /// A stream of the query parameters available to all routes.
  Stream<ParamMap> get queryParamMap => _queryParamMap ??= queryParamsSubject.map(convertToParamMap);

  /// The configuration used to match this route.
  Route? get routeConfig => _futureSnapshot.routeConfig;

  /// The root of the router state.
  ActivatedRoute get root => _routerState.root;

  /// The parent of this route in the router state tree.
  ActivatedRoute? get parent => _routerState.parent(this);

  /// The first child of this route in the router state tree.
  ActivatedRoute? get firstChild => _routerState.firstChild(this);

  /// The children of this route in the router state tree.
  List<ActivatedRoute> get children => _routerState.children(this);

  /// The path from the root of the router state tree to this route.
  List<ActivatedRoute> get pathFromRoot => _routerState.pathFromRoot(this);

  // ----- signals (Angular v22 `paramsSignal`, ... and `pending`) -----

  // ----- resources -----

  /// The resources of this route, including those inherited from its
  /// ancestors, with `withRouterResources` (see [Route.resources]).
  ///
  /// The map and the resources stay the same as long as the route is reused:
  /// their signals give the new state.
  RouterResources? get resources => _resources;
  RouterResources? _resources;
  RouterResources? _ownResources;
  WritableSignal<ResourceResult?>? _ownRawResourcesSignal;
  Signal<ResourceResult>? _resourceContextSignal;

  /// The injector of the resources, destroyed with the route.
  EnvironmentInjector? _localInjector;

  WritableSignal<bool>? _pending;
  Signal<Params>? _paramsSignal;
  Signal<Params>? _queryParamsSignal;
  Signal<ParamMap>? _paramMapSignal;
  Signal<ParamMap>? _queryParamMapSignal;
  Signal<String?>? _fragmentSignal;
  Signal<Data>? _dataSignal;

  /// Whether a navigation that changes this route is in progress: the
  /// signals below expose the future values while pending.
  Signal<bool> get pending {
    _initializeSignals();
    return _pending!.asReadonly();
  }

  Signal<Params> get paramsSignal {
    _initializeSignals();
    return _paramsSignal!;
  }

  Signal<Params> get queryParamsSignal {
    _initializeSignals();
    return _queryParamsSignal!;
  }

  Signal<ParamMap> get paramMapSignal {
    _initializeSignals();
    return _paramMapSignal!;
  }

  Signal<ParamMap> get queryParamMapSignal {
    _initializeSignals();
    return _queryParamMapSignal!;
  }

  Signal<String?> get fragmentSignal {
    _initializeSignals();
    return _fragmentSignal!;
  }

  Signal<Data> get dataSignal {
    _initializeSignals();
    return _dataSignal!;
  }

  /// Port of `initializeActivatedRoute`.
  void _initializeSignals() {
    if (_pending != null) return;
    final pendingSignal = _pending = signal(false);
    ActivatedRouteSnapshot current() => pendingSignal() || !_hasSnapshot ? _futureSnapshot : snapshot;
    _paramsSignal = computed(() => current().params);
    _queryParamsSignal = computed(() => current().queryParams);
    _paramMapSignal = computed(() => convertToParamMap(_paramsSignal!()));
    _queryParamMapSignal = computed(() => convertToParamMap(_queryParamsSignal!()));
    _fragmentSignal = computed(() => current().fragment);
    _dataSignal = computed(() => current().data);
  }

  void _setPending(ActivatedRouteSnapshot snapshot) {
    _futureSnapshot = snapshot;
    _pending?.set(true);
  }

  void _setSnapshot(ActivatedRouteSnapshot s) => _snapshot = s;

  @override
  String toString() => _hasSnapshot ? snapshot.toString() : 'Future($_futureSnapshot)';
}

/// How router parameters and data are inherited (Angular's
/// `ParamsInheritanceStrategy`).
enum ParamsInheritanceStrategy {
  /// Inherit from componentless or empty-path parents only.
  emptyOnly,

  /// Always inherit parent parameters, data and resolved data.
  always,
}

class _Inherited {
  _Inherited(this.params, this.data, this.resolve);
  final Params params;
  final Data data;
  final Data resolve;
}

/// Returns the inherited params, data and resolve for a given route
/// (Angular's `getInherited`).
_Inherited _getInherited(
    ActivatedRouteSnapshot route, ActivatedRouteSnapshot? parent, ParamsInheritanceStrategy paramsInheritanceStrategy) {
  final _Inherited inherited;
  final routeConfig = route.routeConfig;
  if (parent != null &&
      (paramsInheritanceStrategy == ParamsInheritanceStrategy.always ||
          routeConfig?.path == '' ||
          (parent.component == null && parent.routeConfig?.loadComponent == null))) {
    inherited = _Inherited(
      route.params.isEmpty ? parent.params : Map<String, Object?>.unmodifiable({...parent.params, ...route.params}),
      Map<Object, Object?>.unmodifiable({...parent.data, ...route.data}),
      {...route.data, ...parent.data, ...?routeConfig?.data, ...?route._resolvedData},
    );
  } else {
    inherited = _Inherited(
      Map<String, Object?>.unmodifiable({...route.params}),
      Map<Object, Object?>.unmodifiable({...route.data}),
      {...route.data, ...?route._resolvedData},
    );
  }
  if (routeConfig != null && hasStaticTitle(routeConfig)) {
    inherited.resolve[RouteTitleKey] = routeConfig.title;
  }
  return inherited;
}

/// The information about a route associated with a component loaded in an
/// outlet at a particular moment in time (Angular's
/// `ActivatedRouteSnapshot`).
class ActivatedRouteSnapshot implements PartialMatchRouteSnapshot {
  ActivatedRouteSnapshot(this.url, this.params, this.queryParams, this.fragment, this.data, this.outlet,
      this.component, this.routeConfig, ResolveData resolve, EnvironmentInjector environmentInjector)
      : _resolve = resolve,
        _environmentInjector = environmentInjector;

  /// The configuration used to match this route.
  @override
  final Route? routeConfig;

  ResolveData _resolve;
  Data? _resolvedData;
  late RouterStateSnapshot _routerState;
  ParamMap? _paramMapCache;
  ParamMap? _queryParamMapCache;
  final EnvironmentInjector _environmentInjector;

  /// The URL segments matched by this route.
  @override
  List<UrlSegment> url;

  /// The matrix parameters scoped to this route.
  @override
  Params params;

  /// The query parameters shared by all the routes.
  @override
  Params queryParams;

  /// The URL fragment shared by all the routes.
  @override
  String? fragment;

  /// The static and resolved data of this route.
  @override
  Data data;

  /// The resources of the route (see [ActivatedRoute.resources]).
  RouterResources? get resources => _resources;
  RouterResources? _resources;

  /// The outlet name of the route.
  @override
  final String outlet;

  /// The component of the route.
  ComponentDef<Object?>? component;

  /// The resolved route title.
  @override
  String? get title => data[RouteTitleKey] as String?;

  ActivatedRouteSnapshot get root => _routerState.root;
  ActivatedRouteSnapshot? get parent => _routerState.parent(this);
  ActivatedRouteSnapshot? get firstChild => _routerState.firstChild(this);
  List<ActivatedRouteSnapshot> get children => _routerState.children(this);
  List<ActivatedRouteSnapshot> get pathFromRoot => _routerState.pathFromRoot(this);

  @override
  ParamMap get paramMap => _paramMapCache ??= convertToParamMap(params);

  @override
  ParamMap get queryParamMap => _queryParamMapCache ??= convertToParamMap(queryParams);

  @override
  String toString() {
    final u = url.map((segment) => segment.toString()).join('/');
    final matched = routeConfig != null ? routeConfig!.path : '';
    return "Route(url:'$u', path:'$matched')";
  }
}

/// A copy of the pre-match fields of a snapshot (Angular's
/// `createPreMatchRouteSnapshot`).
class _PartialMatchRouteSnapshot implements PartialMatchRouteSnapshot {
  _PartialMatchRouteSnapshot(ActivatedRouteSnapshot s)
      : routeConfig = s.routeConfig,
        url = s.url,
        params = s.params,
        queryParams = s.queryParams,
        fragment = s.fragment,
        data = s.data,
        outlet = s.outlet,
        title = s.title,
        paramMap = s.paramMap,
        queryParamMap = s.queryParamMap;

  @override
  final Route? routeConfig;
  @override
  final List<UrlSegment> url;
  @override
  final Params params;
  @override
  final Params queryParams;
  @override
  final String? fragment;
  @override
  final Data data;
  @override
  final String outlet;
  @override
  final String? title;
  @override
  final ParamMap paramMap;
  @override
  final ParamMap queryParamMap;
}

PartialMatchRouteSnapshot createPreMatchRouteSnapshot(ActivatedRouteSnapshot snapshot) =>
    _PartialMatchRouteSnapshot(snapshot);

/// The state of the router at a moment in time (Angular's
/// `RouterStateSnapshot`).
class RouterStateSnapshot extends Tree<ActivatedRouteSnapshot> {
  RouterStateSnapshot(this.url, TreeNode<ActivatedRouteSnapshot> root) : super(root) {
    _setRouterState<RouterStateSnapshot, ActivatedRouteSnapshot>(this, root, (r, s) => r._routerState = s);
  }

  /// The url from which this snapshot was created.
  String url;

  @override
  String toString() => _serializeNode(rootNode);
}

void _setRouterState<U, T extends Object>(U state, TreeNode<T> node, void Function(T, U) set) {
  set(node.value, state);
  for (final c in node.children) {
    _setRouterState(state, c, set);
  }
}

String _serializeNode(TreeNode<ActivatedRouteSnapshot> node) {
  final c = node.children.isNotEmpty ? ' { ${node.children.map(_serializeNode).join(', ')} } ' : '';
  return '${node.value}$c';
}

/// Updates the route's observables and snapshot from its future snapshot
/// (Angular's `advanceActivatedRoute`). Emission order: queryParams,
/// fragment, params, url, data.
void advanceActivatedRoute(ActivatedRoute route) {
  if (route._hasSnapshot) {
    final currentSnapshot = route.snapshot;
    final nextSnapshot = route._futureSnapshot;
    route._setSnapshot(nextSnapshot);
    if (!shallowEqual(currentSnapshot.queryParams, nextSnapshot.queryParams)) {
      route.queryParamsSubject.add(nextSnapshot.queryParams);
    }
    if (currentSnapshot.fragment != nextSnapshot.fragment) {
      route.fragmentSubject.add(nextSnapshot.fragment);
    }
    if (!shallowEqual(currentSnapshot.params, nextSnapshot.params)) {
      route.paramsSubject.add(nextSnapshot.params);
    }
    if (!shallowEqualArrays(currentSnapshot.url, nextSnapshot.url)) {
      route.urlSubject.add(nextSnapshot.url);
    }
    if (!shallowEqual(currentSnapshot.data, nextSnapshot.data)) {
      route.dataSubject.add(nextSnapshot.data);
    }
  } else {
    route._setSnapshot(route._futureSnapshot);
    // This is for resolved data.
    route.dataSubject.add(route._futureSnapshot.data);
  }
}

bool equalParamsAndUrlSegments(ActivatedRouteSnapshot a, ActivatedRouteSnapshot b) {
  final equalUrlParams = shallowEqual(a.params, b.params) && equalSegments(a.url, b.url);
  final parentsMismatch = (a.parent == null) != (b.parent == null);
  return equalUrlParams && !parentsMismatch && (a.parent == null || equalParamsAndUrlSegments(a.parent!, b.parent!));
}

/// `typeof config.title === 'string' || config.title === null`.
bool hasStaticTitle(Route config) => config.title is String || (config.hasTitle && config.title == null);

// ----- create_router_state.ts -----

class _CreatedRouterState {
  _CreatedRouterState(this.newlyCreatedRoutes, this.state);
  final Set<ActivatedRoute> newlyCreatedRoutes;
  final RouterState state;
}

_CreatedRouterState createRouterState(
    RouteReuseStrategy routeReuseStrategy, RouterStateSnapshot curr, RouterState? prevState) {
  final newlyCreatedRoutes = <ActivatedRoute>{};
  final root = _createNode(routeReuseStrategy, curr.rootNode, prevState?.rootNode, newlyCreatedRoutes);
  return _CreatedRouterState(newlyCreatedRoutes, RouterState(root, curr));
}

TreeNode<ActivatedRoute> _createNode(RouteReuseStrategy routeReuseStrategy, TreeNode<ActivatedRouteSnapshot> curr,
    TreeNode<ActivatedRoute>? prevState, Set<ActivatedRoute> newlyCreatedRoutes) {
  // Reuse an activated route that is currently displayed on the screen.
  if (prevState != null && routeReuseStrategy.shouldReuseRoute(curr.value, prevState.value.snapshot)) {
    final value = prevState.value;
    value._setPending(curr.value);
    final children = _createOrReuseChildren(routeReuseStrategy, curr, prevState, newlyCreatedRoutes);
    return TreeNode<ActivatedRoute>(value, children);
  } else {
    if (routeReuseStrategy.shouldAttach(curr.value)) {
      // Retrieve an activated route that is used to be displayed, but is
      // not currently displayed.
      final detachedRouteHandle = routeReuseStrategy.retrieve(curr.value);
      if (detachedRouteHandle != null) {
        final tree = (detachedRouteHandle as DetachedRouteHandleInternal).route;
        tree.value._setPending(curr.value);
        tree.children = [
          for (final c in curr.children) _createNode(routeReuseStrategy, c, null, newlyCreatedRoutes)
        ];
        return tree;
      }
    }
    final value = _createActivatedRoute(curr.value);
    value._setPending(curr.value);
    newlyCreatedRoutes.add(value);
    final children = [for (final c in curr.children) _createNode(routeReuseStrategy, c, null, newlyCreatedRoutes)];
    return TreeNode<ActivatedRoute>(value, children);
  }
}

List<TreeNode<ActivatedRoute>> _createOrReuseChildren(RouteReuseStrategy routeReuseStrategy,
    TreeNode<ActivatedRouteSnapshot> curr, TreeNode<ActivatedRoute> prevState, Set<ActivatedRoute> newlyCreatedRoutes) {
  return [
    for (final child in curr.children) _createOrReuseChild(routeReuseStrategy, child, prevState, newlyCreatedRoutes)
  ];
}

TreeNode<ActivatedRoute> _createOrReuseChild(RouteReuseStrategy routeReuseStrategy,
    TreeNode<ActivatedRouteSnapshot> child, TreeNode<ActivatedRoute> prevState, Set<ActivatedRoute> newlyCreatedRoutes) {
  for (final p in prevState.children) {
    if (routeReuseStrategy.shouldReuseRoute(child.value, p.value.snapshot)) {
      return _createNode(routeReuseStrategy, child, p, newlyCreatedRoutes);
    }
  }
  return _createNode(routeReuseStrategy, child, null, newlyCreatedRoutes);
}

ActivatedRoute _createActivatedRoute(ActivatedRouteSnapshot c) => ActivatedRoute._(
    BehaviorSubject<List<UrlSegment>>(c.url),
    BehaviorSubject<Params>(c.params),
    BehaviorSubject<Params>(c.queryParams),
    BehaviorSubject<String?>(c.fragment),
    BehaviorSubject<Data>(c.data),
    c.outlet,
    c.component,
    c);

// ----- route_reuse_strategy.ts -----

/// Represents the detached route tree (Angular's `DetachedRouteHandle`);
/// opaque to applications.
abstract interface class DetachedRouteHandle {}

/// The internal shape of a [DetachedRouteHandle].
class DetachedRouteHandleInternal implements DetachedRouteHandle {
  DetachedRouteHandleInternal(this.contexts, this.componentRef, this.route);
  final Map<String, OutletContext> contexts;
  final ComponentRef<Object?> componentRef;
  final TreeNode<ActivatedRoute> route;
}

/// Destroys the component and the resources of a detached route.
void destroyDetachedRouteHandle(DetachedRouteHandle? handle) {
  if (handle is DetachedRouteHandleInternal) {
    handle.componentRef.destroy();
    handle.route.value._localInjector?.destroy();
  }
}

/// Provides a way to customize when activated routes get reused (Angular's
/// `RouteReuseStrategy`). Defaults to [DefaultRouteReuseStrategy].
abstract class RouteReuseStrategy {
  /// Whether the route (and its subtree) should be detached to be reused
  /// later.
  bool shouldDetach(ActivatedRouteSnapshot route);

  /// Stores the detached route; `null` handle means "forget it".
  void store(ActivatedRouteSnapshot route, DetachedRouteHandle? handle);

  /// Whether the route (and its subtree) should be reattached.
  bool shouldAttach(ActivatedRouteSnapshot route);

  /// Retrieves the previously stored route.
  DetachedRouteHandle? retrieve(ActivatedRouteSnapshot route);

  /// Whether a route should be reused.
  bool shouldReuseRoute(ActivatedRouteSnapshot future, ActivatedRouteSnapshot curr);

  /// All stored handles (used by `withExperimentalAutoCleanupInjectors`);
  /// null when not supported.
  List<DetachedRouteHandle>? retrieveStoredRouteHandles() => null;

  /// Whether the injector of [route] may be destroyed when it is no longer
  /// used; null when not supported.
  bool? shouldDestroyInjector(Route route) => null;
}

/// Reuses routes as long as their route config is the same (Angular's
/// `BaseRouteReuseStrategy`).
abstract class BaseRouteReuseStrategy extends RouteReuseStrategy {
  @override
  bool shouldDetach(ActivatedRouteSnapshot route) => false;

  @override
  void store(ActivatedRouteSnapshot route, DetachedRouteHandle? detachedTree) {}

  @override
  bool shouldAttach(ActivatedRouteSnapshot route) => false;

  @override
  DetachedRouteHandle? retrieve(ActivatedRouteSnapshot route) => null;

  @override
  bool shouldReuseRoute(ActivatedRouteSnapshot future, ActivatedRouteSnapshot curr) =>
      identical(future.routeConfig, curr.routeConfig);

  @override
  bool? shouldDestroyInjector(Route route) => true;
}

/// The default [RouteReuseStrategy].
class DefaultRouteReuseStrategy extends BaseRouteReuseStrategy {}
