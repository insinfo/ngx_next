// Port of angular/packages/router/src/directives/router_outlet.ts.
part of '../router_library.dart';

bool _warnedAboutMissingErrorBoundaries = false;

/// Resets the one-time warning about `errorComponent` without error
/// boundaries (tests).
void resetMissingErrorBoundariesWarning() {
  _warnedAboutMissingErrorBoundaries = false;
}

/// An [InjectionToken] provided by the [RouterOutlet] to the components it
/// renders: a signal of the outlet's `routerOutletData` input.
const InjectionToken<Signal<Object?>> ROUTER_OUTLET_DATA = InjectionToken<Signal<Object?>>('RouterOutlet data');

/// An interface that defines the contract for developing a component outlet
/// for the [Router] (Angular's `RouterOutletContract`).
///
/// An outlet acts as a placeholder that Angular dynamically fills based on
/// the current router state. A custom outlet registers itself in the
/// [ChildrenOutletContexts] (`onChildOutletCreated` /
/// `onChildOutletDestroyed`).
abstract class RouterOutletContract {
  /// Whether the given outlet is activated.
  bool get isActivated;

  /// Whether the outlet currently shows the route's error component.
  bool get isErrorComponentActive => false;

  /// The instance of the activated component or null if the outlet is not
  /// activated.
  Object? get component;

  /// The [Data] of the [ActivatedRoute] snapshot.
  Data get activatedRouteData;

  /// The [ActivatedRoute] for the outlet or null if the outlet is not
  /// activated.
  ActivatedRoute? get activatedRoute;

  /// Called by the [Router] when the outlet should activate (create a
  /// component).
  void activateWith(ActivatedRoute activatedRoute, EnvironmentInjector environmentInjector);

  /// A request to destroy the currently activated component.
  void deactivate();

  /// A request to detach the activated component, to be reused later.
  ComponentRef<Object?> detach();

  /// Called when the activated component (stored by a
  /// [RouteReuseStrategy]) should be re-attached to the outlet.
  void attach(ComponentRef<Object?> ref, ActivatedRoute activatedRoute);

  /// Emits an activate event when a new component is instantiated.
  OutputEmitterRef<Object?>? get activateEvents => null;

  /// Emits a deactivate event when a component is destroyed.
  OutputEmitterRef<Object?>? get deactivateEvents => null;

  /// Emits an attached component instance when the [RouteReuseStrategy]
  /// instructs to re-attach a previously detached subtree.
  OutputEmitterRef<Object?>? get attachEvents => null;

  /// Emits a detached component instance when the [RouteReuseStrategy]
  /// instructs to detach the subtree.
  OutputEmitterRef<Object?>? get detachEvents => null;

  /// Used to indicate that the outlet is able to bind data from the
  /// [Router] to the outlet component's inputs.
  bool get supportsBindingToComponentInputs => false;
}

/// Acts as a placeholder that Angular dynamically fills based on the
/// current router state (Angular's `RouterOutlet`).
///
/// ```html
/// <router-outlet></router-outlet>
/// <router-outlet name='left'></router-outlet>
/// <router-outlet [routerOutletData]="data"></router-outlet>
/// ```
///
/// Outputs: `(activate)`, `(deactivate)`, `(attach)`, `(detach)`.
@Directive(selector: 'router-outlet', exportAs: 'outlet')
class RouterOutlet extends RouterOutletContract implements OnDestroy, OnInit, OnChanges {
  RouterOutlet()
      : _parentContexts = inject<ChildrenOutletContexts>(ChildrenOutletContexts),
        _location = inject<ViewContainerRef>(ViewContainerRef),
        _changeDetector = inject<ChangeDetectorRef>(ChangeDetectorRef),
        _inputBinder = inject<RoutedComponentInputBinder?>(INPUT_BINDER, optional: true);

  ComponentRef<Object?>? _activated;

  /// The [ComponentRef] of the activated component, if any.
  ComponentRef<Object?>? get activatedComponentRef => _activated;

  ActivatedRoute? _activatedRoute;

  bool _isErrorComponentActive = false;

  /// Whether the error component of the route is displayed.
  // TODO(router): error boundaries (`withErrorBoundaries`,
  // `ROUTER_ERROR_BOUNDARY_HANDLER`) are not ported: they need per-component
  // error routing in core (`ErrorDetails` / `onError` of createComponent).
  @override
  bool get isErrorComponentActive => _isErrorComponentActive;

  /// The name of the outlet.
  @Input()
  String name = PRIMARY_OUTLET;

  @override
  final OutputEmitterRef<Object?> activateEvents = output<Object?>(alias: 'activate');

  @override
  final OutputEmitterRef<Object?> deactivateEvents = output<Object?>(alias: 'deactivate');

  @override
  final OutputEmitterRef<Object?> attachEvents = output<Object?>(alias: 'attach');

  @override
  final OutputEmitterRef<Object?> detachEvents = output<Object?>(alias: 'detach');

  /// Data provided to the activated components through
  /// [ROUTER_OUTLET_DATA].
  final InputSignal<Object?> routerOutletData = input<Object?>(null);

  final ChildrenOutletContexts _parentContexts;
  final ViewContainerRef _location;
  final ChangeDetectorRef _changeDetector;
  final RoutedComponentInputBinder? _inputBinder;

  @override
  bool get supportsBindingToComponentInputs => true;

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    final change = changes['name'];
    if (change != null) {
      if (change.firstChange) {
        // The first change is handled by ngOnInit. Because ngOnChanges
        // doesn't get called when no input is set, ngOnInit would need to
        // handle it anyway.
        return;
      }
      final previousValue = change.previousValue as String;
      if (_isTrackedInParentContexts(previousValue)) {
        deactivate();
        _parentContexts.onChildOutletDestroyed(previousValue);
      }
      _initializeOutletWithName();
    }
  }

  @override
  void ngOnDestroy() {
    // Ensure that the registered outlet is this one before removing it from
    // the context.
    if (_isTrackedInParentContexts(name)) {
      _parentContexts.onChildOutletDestroyed(name);
    }
    _inputBinder?.unsubscribeFromRouteData(this);
  }

  bool _isTrackedInParentContexts(String outletName) =>
      identical(_parentContexts.getContext(outletName)?.outlet, this);

  @override
  void ngOnInit() {
    _initializeOutletWithName();
  }

  void _initializeOutletWithName() {
    _parentContexts.onChildOutletCreated(name, this);
    if (_activated != null) return;
    // If the outlet was not instantiated at the time the route got activated
    // we need to populate the outlet when it is initialized (ie inside a
    // NgIf).
    final context = _parentContexts.getContext(name);
    final route = context?.route;
    if (route != null) {
      final attachRef = context!.attachRef;
      if (attachRef != null) {
        // `attachRef` is populated when there is an existing component to
        // mount.
        attach(attachRef, route);
      } else {
        // Otherwise the component defined in the configuration is created.
        activateWith(route, context.injector);
      }
    }
  }

  @override
  bool get isActivated => _activated != null;

  /// The currently activated component instance.
  ///
  /// Throws if the outlet is not activated.
  @override
  Object? get component {
    final activated = _activated;
    if (activated == null) {
      throw RuntimeError(RouterErrorCode.outletNotActivated, ngDevModeEnabled ? 'Outlet is not activated' : null);
    }
    return activated.instance;
  }

  @override
  ActivatedRoute get activatedRoute {
    if (_activated == null) {
      throw RuntimeError(RouterErrorCode.outletNotActivated, ngDevModeEnabled ? 'Outlet is not activated' : null);
    }
    return _activatedRoute!;
  }

  @override
  Data get activatedRouteData {
    final route = _activatedRoute;
    if (route != null) return route.snapshot.data;
    return <Object, Object?>{};
  }

  /// Called when the `RouteReuseStrategy` instructs to detach the subtree.
  @override
  ComponentRef<Object?> detach() {
    final cmp = _activated;
    if (cmp == null) {
      throw RuntimeError(RouterErrorCode.outletNotActivated, ngDevModeEnabled ? 'Outlet is not activated' : null);
    }
    _isErrorComponentActive = false;
    _location.detach();
    _activated = null;
    _activatedRoute = null;
    detachEvents.emit(cmp.instance);
    return cmp;
  }

  /// Called when the `RouteReuseStrategy` instructs to re-attach a
  /// previously detached subtree.
  @override
  void attach(ComponentRef<Object?> ref, ActivatedRoute activatedRoute) {
    _activated = ref;
    _activatedRoute = activatedRoute;
    _isErrorComponentActive = false;
    _location.container.insert(_routedHostViewFor(ref, _location.container.hostView));
    _inputBinder?.bindActivatedRouteToOutletComponent(this, _location.injector);
    attachEvents.emit(ref.instance);
  }

  @override
  void deactivate() {
    _activatedRoute = null;
    destroyActivatedComponent();
  }

  @override
  void activateWith(ActivatedRoute activatedRoute, EnvironmentInjector environmentInjector) {
    if (isActivated) {
      throw RuntimeError(RouterErrorCode.outletAlreadyActivated,
          ngDevModeEnabled ? 'Cannot activate an already activated outlet' : null);
    }
    _activatedRoute = activatedRoute;
    _isErrorComponentActive = false;
    final snapshot = activatedRoute.snapshot;
    final component = snapshot.component!;
    final childContexts = _parentContexts.getOrCreateContext(name).children;

    if (ngDevModeEnabled && snapshot.routeConfig?.errorComponent != null && !_warnedAboutMissingErrorBoundaries) {
      // ignore: avoid_print
      print("The route '${snapshot.routeConfig!.path ?? ''}' defines an 'errorComponent', but router "
          'error boundaries are not supported by ngx_next yet: it is ignored.');
      _warnedAboutMissingErrorBoundaries = true;
    }

    final componentRef = activateComponent(component, activatedRoute, environmentInjector, childContexts);
    _changeDetector.markForCheck();
    activateEvents.emit(componentRef.instance);
  }

  /// Destroys the activated component (if any), emitting `deactivate`.
  void destroyActivatedComponent() {
    final activated = _activated;
    if (activated == null) return;
    final c = component;
    final wasErrorComponentActive = _isErrorComponentActive;
    _inputBinder?.unsubscribeFromRouteData(this);
    _destroyRoutedComponent(activated);
    _activated = null;
    _isErrorComponentActive = false;
    if (!wasErrorComponentActive) {
      deactivateEvents.emit(c);
    }
  }

  /// Creates [component] in this outlet.
  ///
  /// The component gets an injector resolving [ActivatedRoute],
  /// [ChildrenOutletContexts] and [ROUTER_OUTLET_DATA] for the route, then
  /// the element injectors of the outlet, then [environmentInjector] (the
  /// route's injector), like Angular's `createComponent` with an
  /// `environmentInjector`.
  ComponentRef<Object?> activateComponent(ComponentDef<Object?> component, ActivatedRoute activatedRoute,
      EnvironmentInjector environmentInjector, ChildrenOutletContexts childContexts) {
    final container = _location.container;
    final renderer = container.renderer;
    final host = renderer.createElement(_hostTagFromSelector(component.selector));
    // TODO(core): ViewContainerRef.createComponent has no `environmentInjector`
    // option and its host view never runs the component's pre-order hooks
    // (ngOnInit/ngDoCheck), so the outlet creates the ComponentRef itself.
    // TODO(core): `ComponentRef.create<Object?>` with a compiler-generated
    // `ComponentDef<SomeCmp>` relies on covariant generics: a fully typed
    // creation needs a `ComponentDef<C>.createRef(...)` method that uses the
    // def's own type argument.
    final componentRef = ComponentRef.create<Object?>(component,
        renderer: renderer,
        hostElement: host,
        parentInjector: _OutletInjector(
            activatedRoute, childContexts, _location.injector, environmentInjector, routerOutletData),
        parentView: container.hostView);
    container.insert(_routedHostViewFor(componentRef, container.hostView), container.length);
    _activated = componentRef;
    _inputBinder?.bindActivatedRouteToOutletComponent(this, _location.injector);
    return componentRef;
  }
}

/// The host views of routed components, kept while a component is detached
/// by a [RouteReuseStrategy].
final Expando<_RoutedComponentHostView> _detachedHostViews = Expando<_RoutedComponentHostView>('routedHostView');

_RoutedComponentHostView _routedHostViewFor(ComponentRef<Object?> ref, View parent) =>
    _detachedHostViews[ref] ??= _RoutedComponentHostView(ref, parent);

/// Destroys a routed component and removes it from its outlet (Angular's
/// `ComponentRef.destroy` also detaches the view from its container).
// TODO(core): ngx_next's `ComponentRef.destroy` does not remove the host view
// from its ViewContainer; once it does, this can call `ref.destroy()`.
void _destroyRoutedComponent(ComponentRef<Object?> ref) {
  final view = _detachedHostViews[ref];
  _detachedHostViews[ref] = null;
  if (view != null) {
    // Removes the view from its container (if attached) and destroys the
    // component it hosts.
    view.destroy();
  } else {
    ref.destroy();
  }
}

/// Host view of a component created by a [RouterOutlet]: inserts the host
/// element in the outlet's container and runs the component's pre-order
/// lifecycle hooks (ngOnChanges/ngOnInit/ngDoCheck) on each check, as Ivy
/// does for dynamically created components.
class _RoutedComponentHostView extends View {
  _RoutedComponentHostView(this.ref, View parent) : super(ref.renderer, parent, checkAlways: true) {
    addComponent(ref);
  }

  final ComponentRef<Object?> ref;

  @override
  Injector get injector => ref.injector;

  @override
  void createView() {}

  @override
  void updateView() {
    ref.ngDoCheckHooks();
  }

  @override
  List<Object> get rootNodes => [ref.hostElement];
}

String _hostTagFromSelector(String selector) {
  final m = RegExp(r'^[a-zA-Z][\w-]*').firstMatch(selector.split(',').first.trim());
  return m?.group(0) ?? 'div';
}

const Object _notFoundMarker = Object();

/// The injector of routed components (Angular's `OutletInjector`).
///
/// Resolution order: the outlet's own tokens, then the element injectors
/// above the outlet, then the route's [EnvironmentInjector]. Angular gets
/// the same order from `createComponent(..., {injector, environmentInjector})`
/// (element injectors are checked with `NOT_FOUND_CHECK_ONLY_ELEMENT_INJECTOR`
/// before the environment injector).
class _OutletInjector extends Injector {
  _OutletInjector(this._route, this._childContexts, this._parent, this._environmentInjector, this._outletData);

  final ActivatedRoute _route;
  final ChildrenOutletContexts _childContexts;
  final Injector _parent;
  final EnvironmentInjector _environmentInjector;
  final Signal<Object?> _outletData;

  Object? _own(Object token) {
    if (token == ActivatedRoute) return _route;
    if (token == ChildrenOutletContexts) return _childContexts;
    if (identical(token, ROUTER_OUTLET_DATA)) return _outletData;
    return _notFoundMarker;
  }

  @override
  Object? getOrNotFound(Object token, Object? notFound,
      {bool self = false, bool skipSelf = false, bool host = false}) {
    if (!skipSelf) {
      final own = _own(token);
      if (!identical(own, _notFoundMarker)) return own;
    }
    if (self) return notFound;
    final fromElements = _getFromElementInjectors(_parent, token);
    if (!identical(fromElements, _notFoundMarker)) return fromElements;
    return _environmentInjector.getOrNotFound(token, notFound);
  }
}

/// Looks [token] up in the chain of element injectors starting at
/// [injector], stopping at the first non-element (environment) injector.
Object? _getFromElementInjectors(Injector injector, Object token) {
  Injector current = injector;
  while (true) {
    if (current is NodeInjector) {
      final v = current.getOrNotFound(token, _notFoundMarker, self: true);
      if (!identical(v, _notFoundMarker)) return v;
      current = current.parent;
    } else if (current is _OutletInjector) {
      final v = current._own(token);
      if (!identical(v, _notFoundMarker)) return v;
      current = current._parent;
    } else {
      return _notFoundMarker;
    }
  }
}

/// Provides the routed component input binder (Angular's `INPUT_BINDER`).
const InjectionToken<RoutedComponentInputBinder> INPUT_BINDER =
    InjectionToken<RoutedComponentInputBinder>('Router Input Binder');

/// Injectable used as a tree-shakable provider for opting in to binding
/// router data to component inputs (Angular's `RoutedComponentInputBinder`).
///
/// The component inputs are set from the route data, path params and query
/// params (when enabled), in that order of precedence.
class RoutedComponentInputBinder {
  RoutedComponentInputBinder(this._options);

  final ComponentInputBindingOptions _options;
  final Map<RouterOutlet, StreamSubscription<Object?>> _outletDataSubscriptions =
      <RouterOutlet, StreamSubscription<Object?>>{};
  final Map<RouterOutlet, Set<String>> _outletSeenKeys = <RouterOutlet, Set<String>>{};

  // TODO(router): the resources feature (`withRouterResources`) adds
  // resource-bound inputs (`createResourceOutletBindingEffects`).

  void bindActivatedRouteToOutletComponent(RouterOutlet outlet, Injector injector) {
    unsubscribeFromRouteData(outlet);
    _subscribeToRouteData(outlet, injector);
  }

  void unsubscribeFromRouteData(RouterOutlet outlet) {
    _outletDataSubscriptions.remove(outlet)?.cancel();
    _outletSeenKeys.remove(outlet);
  }

  void _subscribeToRouteData(RouterOutlet outlet, Injector injector) {
    final activatedRoute = outlet.activatedRoute;
    final subscription = _combineRouteData(activatedRoute, _options.queryParams).listen((data) {
      final componentRef = outlet.activatedComponentRef;
      if (!outlet.isActivated || componentRef == null || !identical(outlet.activatedRoute, activatedRoute)) {
        unsubscribeFromRouteData(outlet);
        return;
      }
      final seenKeys = _outletSeenKeys[outlet] ??= <String>{};
      for (final key in data.keys) {
        if (key is String) seenKeys.add(key);
      }
      final behavior = _options.unmatchedInputBehavior ?? UnmatchedInputBehavior.alwaysUndefined;
      for (final templateName in componentRef.def.inputs.keys) {
        if (outlet.isErrorComponentActive && templateName == 'error') continue;
        final value = data[templateName];
        if (data.containsKey(templateName) || behavior == UnmatchedInputBehavior.alwaysUndefined || seenKeys.contains(templateName)) {
          _setRoutedInput(componentRef, templateName, value);
        }
      }
    });
    _outletDataSubscriptions[outlet] = subscription;
  }
}

/// Previous values set on routed component inputs.
final Expando<Map<String, Object?>> _routedInputValues = Expando<Map<String, Object?>>('routedInputs');

/// Angular's `ComponentRef.setInput`: skips values identical to the
/// previous one and records the change for `ngOnChanges`.
// TODO(core): ngx_next's ComponentRef.setInput neither records the change
// for ngOnChanges nor skips identical values; move this into core.
void _setRoutedInput(ComponentRef<Object?> ref, String name, Object? value) {
  final previousValues = _routedInputValues[ref] ??= <String, Object?>{};
  final hadPrevious = previousValues.containsKey(name);
  final previous = hadPrevious ? previousValues[name] : unset;
  if (hadPrevious && identical(previous, value)) return;
  previousValues[name] = value;
  ref.recordChange(name, previous, value);
  ref.setInput(name, value);
}

/// `combineLatest([queryParams ?? of({}), params, data]).pipe(switchMap(...))`
/// of `RoutedComponentInputBinder`: the first combined value (from the
/// current values of the route's subjects) is delivered synchronously when
/// the stream is listened to, so inputs are set before the component's first
/// change detection; later values are delivered in a microtask, dropping a
/// pending value when a newer one arrives (`switchMap` over
/// `Promise.resolve`).
Stream<Map<Object, Object?>> _combineRouteData(ActivatedRoute route, bool includeQueryParams) {
  late StreamController<Map<Object, Object?>> controller;
  final subscriptions = <StreamSubscription<Object?>>[];
  var latestQueryParams = includeQueryParams ? route.queryParamsSubject.value : const <String, Object?>{};
  var latestParams = route.paramsSubject.value;
  var latestData = route.dataSubject.value;
  var index = 0;
  var generation = 0;

  void emit() {
    final merged = <Object, Object?>{...latestQueryParams, ...latestParams, ...latestData};
    // TODO(router): `...activatedRoute.resources` (router resources).
    final i = index++;
    final g = ++generation;
    if (i == 0) {
      controller.add(merged);
    } else {
      scheduleMicrotask(() {
        if (g == generation && !controller.isClosed) controller.add(merged);
      });
    }
  }

  controller = StreamController<Map<Object, Object?>>(
    sync: true,
    onListen: () {
      if (includeQueryParams) {
        subscriptions.add(route.queryParamsSubject.changes.listen((v) {
          latestQueryParams = v;
          emit();
        }));
      }
      subscriptions.add(route.paramsSubject.changes.listen((v) {
        latestParams = v;
        emit();
      }));
      subscriptions.add(route.dataSubject.changes.listen((v) {
        latestData = v;
        emit();
      }));
      emit();
    },
    onCancel: () {
      generation++;
      for (final s in subscriptions) {
        s.cancel();
      }
      subscriptions.clear();
    },
  );
  return controller.stream;
}
