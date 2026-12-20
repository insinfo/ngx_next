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
        _inputBinder = inject<RoutedComponentInputBinder?>(INPUT_BINDER, optional: true),
        _errorBoundaryHandler = inject<RouterErrorBoundaryHandler?>(ROUTER_ERROR_BOUNDARY_HANDLER, optional: true);

  ComponentRef<Object?>? _activated;

  /// The [ComponentRef] of the activated component, if any.
  ComponentRef<Object?>? get activatedComponentRef => _activated;

  ActivatedRoute? _activatedRoute;

  bool _isErrorComponentActive = false;

  /// Whether the error component of the route is displayed (see
  /// [withErrorBoundaries]).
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
  final RouterErrorBoundaryHandler? _errorBoundaryHandler;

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
    // The root view of the component (created by `createComponent`) is
    // re-inserted; it was detached from the container by [detach].
    _location.insert(ref.rootView!);
    _inputBinder?.bindActivatedRouteToOutletComponent(this);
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

    // The error handling only exists when the application opts in to it with
    // `withErrorBoundaries`. Without it, errors propagate as usual.
    final errorBoundaryHandler = _errorBoundaryHandler;
    if (ngDevModeEnabled &&
        errorBoundaryHandler == null &&
        snapshot.routeConfig?.errorComponent != null &&
        !_warnedAboutMissingErrorBoundaries) {
      // ignore: avoid_print
      print("The route '${snapshot.routeConfig!.path ?? ''}' defines an 'errorComponent', but router "
          "error boundaries are not enabled. Add 'withErrorBoundaries()' to 'provideRouter' "
          'for it to take effect.');
      _warnedAboutMissingErrorBoundaries = true;
    }

    final ComponentRef<Object?> componentRef;
    if (errorBoundaryHandler == null) {
      componentRef = _activateComponent(component, activatedRoute, environmentInjector, childContexts, null);
    } else {
      void onError(Object error, ErrorDetails? details) => errorBoundaryHandler.handleError(
          error, details, this, activatedRoute, environmentInjector, childContexts);
      try {
        componentRef = _activateComponent(component, activatedRoute, environmentInjector, childContexts, onError);
      } catch (error, stackTrace) {
        try {
          onError(error, null);
        } catch (e) {
          // Not handled: the error keeps the stack trace of where it was
          // thrown.
          if (identical(e, error)) Error.throwWithStackTrace(error, stackTrace);
          rethrow;
        }
        return;
      }
    }
    _changeDetector.markForCheck();
    activateEvents.emit(componentRef.instance);
  }

  /// Creates [component] for [activatedRoute] and makes it the component
  /// rendered by this outlet, binding the route data to its inputs (Angular's
  /// `activateComponent`).
  ///
  /// Shared by the regular activation and by the error boundaries, which
  /// render the route's `errorComponent` in place of the component that
  /// failed.
  ComponentRef<Object?> _activateComponent(
      ComponentDef<Object?> component,
      ActivatedRoute activatedRoute,
      EnvironmentInjector environmentInjector,
      ChildrenOutletContexts childContexts,
      ViewErrorCallback? onError) {
    final location = _location;
    final componentRef = _activated = location.createComponent<Object?>(component,
        index: location.length,
        injector: OutletInjector(activatedRoute, childContexts, location.injector, routerOutletData),
        environmentInjector: environmentInjector,
        onError: onError);
    _inputBinder?.bindActivatedRouteToOutletComponent(this);
    return componentRef;
  }

  /// Destroys the activated component (if any), emitting `deactivate`.
  void destroyActivatedComponent() {
    final activated = _activated;
    if (activated == null) return;
    final c = component;
    final wasErrorComponentActive = _isErrorComponentActive;
    _inputBinder?.unsubscribeFromRouteData(this);
    activated.destroy();
    _activated = null;
    _isErrorComponentActive = false;
    if (!wasErrorComponentActive) {
      deactivateEvents.emit(c);
    }
  }
}

/// The injector of routed components (Angular's `OutletInjector`): provides
/// the route's [ActivatedRoute], the [ChildrenOutletContexts] of the nested
/// outlets and [ROUTER_OUTLET_DATA], and delegates everything else to the
/// outlet's element injector.
class OutletInjector extends Injector implements LinkedInjector {
  OutletInjector(this._route, this._childContexts, this.parent, this._outletData);

  final ActivatedRoute _route;
  final ChildrenOutletContexts _childContexts;

  /// The element injector of the outlet.
  @override
  final Injector parent;
  final Signal<Object?> _outletData;

  @override
  Object? getOrNotFound(Object token, Object? notFound,
      {bool self = false, bool skipSelf = false, bool host = false}) {
    if (token == ActivatedRoute) return _route;
    if (token == ChildrenOutletContexts) return _childContexts;
    if (identical(token, ROUTER_OUTLET_DATA)) return _outletData;
    return parent.getOrNotFound(token, notFound, self: self, skipSelf: skipSelf, host: host);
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
  RoutedComponentInputBinder(this._options, [this._resourcesFeature]);

  final ComponentInputBindingOptions _options;
  final RouterResourcesFeatureImplementation? _resourcesFeature;
  final Map<RouterOutlet, _RouteDataSubscription> _outletDataSubscriptions =
      <RouterOutlet, _RouteDataSubscription>{};
  final Map<RouterOutlet, Set<String>> _outletSeenKeys = <RouterOutlet, Set<String>>{};

  final Map<RouterOutlet, List<EffectRef>> _outletEffects = <RouterOutlet, List<EffectRef>>{};

  void bindActivatedRouteToOutletComponent(RouterOutlet outlet) {
    unsubscribeFromRouteData(outlet);
    _subscribeToRouteData(outlet);
  }

  void unsubscribeFromRouteData(RouterOutlet outlet) {
    _outletDataSubscriptions.remove(outlet)?.cancel();
    _outletSeenKeys.remove(outlet);
    final effects = _outletEffects.remove(outlet);
    if (effects != null) {
      for (final effect in effects) {
        effect.destroy();
      }
    }
  }

  void _subscribeToRouteData(RouterOutlet outlet) {
    final activatedRoute = outlet.activatedRoute;
    var boundToResources = const <String>{};
    final resourcesFeature = _resourcesFeature;
    final activated = outlet.activatedComponentRef;
    if (resourcesFeature != null && activated != null) {
      final (effects, handledInputs) = resourcesFeature.createResourceOutletBindingEffects(
          activated, activatedRoute, outlet.isErrorComponentActive);
      if (effects.isNotEmpty) _outletEffects[outlet] = effects;
      boundToResources = handledInputs;
    }
    // Set when a value arrives for an outlet that no longer shows the route
    // (the first value is delivered while the subscription is created).
    var stale = false;
    final subscription = _RouteDataSubscription(activatedRoute, _options.queryParams, (data) {
      final componentRef = outlet.activatedComponentRef;
      if (!outlet.isActivated || componentRef == null || !identical(outlet.activatedRoute, activatedRoute)) {
        stale = true;
        unsubscribeFromRouteData(outlet);
        return;
      }
      final seenKeys = _outletSeenKeys[outlet] ??= <String>{};
      for (final key in data.keys) {
        if (key is String) seenKeys.add(key);
      }
      final behavior = _options.unmatchedInputBehavior ?? UnmatchedInputBehavior.alwaysUndefined;
      for (final templateName in componentRef.def.inputs.keys) {
        if (boundToResources.contains(templateName)) continue;
        if (outlet.isErrorComponentActive && templateName == 'error') continue;
        final value = data[templateName];
        if (data.containsKey(templateName) || behavior == UnmatchedInputBehavior.alwaysUndefined || seenKeys.contains(templateName)) {
          componentRef.setInput(templateName, value);
        }
      }
    });
    if (stale) {
      subscription.cancel();
    } else {
      _outletDataSubscriptions[outlet] = subscription;
    }
  }
}


/// `combineLatest([queryParams ?? of({}), params, data]).pipe(switchMap(...))`
/// of `RoutedComponentInputBinder`, subscribed with [_onData].
///
/// The first combined value (the current values of the route's subjects)
/// is delivered synchronously by the constructor, as RxJS does for
/// `BehaviorSubject`s, so the inputs are set before the component's first
/// change detection. Later values are delivered in a microtask, dropping a
/// pending value when a newer one arrives (`switchMap` over
/// `Promise.resolve`).
class _RouteDataSubscription {
  _RouteDataSubscription(ActivatedRoute route, bool includeQueryParams, this._onData)
      : _latestQueryParams = includeQueryParams ? route.queryParamsSubject.value : const <String, Object?>{},
        _latestParams = route.paramsSubject.value,
        _latestData = route.dataSubject.value,
        _route = route {
    if (includeQueryParams) {
      _subscriptions.add(route.queryParamsSubject.changes.listen((v) {
        _latestQueryParams = v;
        _emit();
      }));
    }
    _subscriptions.add(route.paramsSubject.changes.listen((v) {
      _latestParams = v;
      _emit();
    }));
    _subscriptions.add(route.dataSubject.changes.listen((v) {
      _latestData = v;
      _emit();
    }));
    _emit();
  }

  final ActivatedRoute _route;
  final void Function(Map<Object, Object?> data) _onData;
  final List<StreamSubscription<Object?>> _subscriptions = <StreamSubscription<Object?>>[];
  Params _latestQueryParams;
  Params _latestParams;
  Data _latestData;
  int _index = 0;
  int _generation = 0;
  bool _cancelled = false;

  void _emit() {
    final merged = <Object, Object?>{
      ..._latestQueryParams,
      ..._latestParams,
      ..._latestData,
      ...?_route.resources,
    };
    final i = _index++;
    final g = ++_generation;
    if (i == 0) {
      _onData(merged);
    } else {
      scheduleMicrotask(() {
        if (g == _generation && !_cancelled) _onData(merged);
      });
    }
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _generation++;
    for (final s in _subscriptions) {
      s.cancel();
    }
    _subscriptions.clear();
  }
}
