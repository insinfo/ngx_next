// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see the LICENSE
// file in this directory.
//
// Port of ngrouter 4.0.0-dev.3 `lib/src/directives/router_outlet_directive.dart`
// (AngularDart router), written with the ngx_next core annotations.
//
// ngx_next: routed components are created from the `ComponentDef` of their
// `ComponentFactory`, detached from the outlet's view container (as
// AngularDart's `ComponentFactory.create`), then inserted on activation.

import 'dart:async';

import '../../../core/di/injector.dart';
import '../../../core/metadata.dart';
import '../../../core/view/control_flow.dart';
import '../../../core/view/view.dart' show ComponentDef, ComponentRef, ngDevModeEnabled;
import '../../core/component_factory.dart';
import '../lifecycle.dart';
import '../route_definition.dart';
import '../router/router.dart';
import '../router/router_outlet_token.dart';
import '../router/router_state.dart';
import '../router_hook.dart';

/// Reserves a location in the DOM as an outlet for the AngularDart [Router].
///
/// A router outlet renders part of the current route in a hierarchical fashion;
/// that is, multiple router outlets may be embedded inside of each-other, with
/// each outlet responsible for rendering a part of the URL:
/// ```html
/// <!-- Imagine "/users/bob" is being rendered -->
///
/// <template router-outlet>
///   <!-- view of "UsersShellComponent" -->
///   <template router-outlet>
///     <!-- view of "UserViewComponent" -->
///   </template>
/// </template>
/// ```
@Directive(
  selector: 'router-outlet',
)
class RouterOutlet implements OnInit, OnDestroy {
  final ViewContainerRef _viewContainerRef;
  final Router _router;
  final RouterHook? _routerHook;

  // A mapping of {ComponentFactory} -> created {ComponentRef}.
  final _loadedComponents = <ComponentFactory<Object>, ComponentRef<Object>>{};

  // Factory that was used to create the active component.
  ComponentFactory<Object>? _activeComponentFactory;

  // Route definitions registered with this outlet.
  List<RouteDefinition> _routes = const [];

  RouterOutlet(
    @Optional() RouterOutletToken? token,
    this._viewContainerRef,
    this._router,
    @Optional() this._routerHook,
  ) {
    token?.routerOutlet = this;
  }

  ComponentRef<Object>? get _activeComponent {
    return _loadedComponents[_activeComponentFactory];
  }

  /// Registers a list of [routes] to render at this location when matched.
  ///
  /// Note that it's possible for more than one route to match the same path, so
  /// order of definition matters. The router attempts to match routes in order,
  /// so the first route to match will be rendered.
  ///
  /// There are a few notable cases to be aware of when defining routes.
  ///
  ///   * Always place a route that matches `/` last. Otherwise, this route will
  ///     be created every time the router navigates in an attempt to resolve a
  ///     child route of `/`.
  ///
  ///   * Never define a route that matches `/.*`, *and* another route that
  ///     matches `/`. Either remove the route that matches `/`, if they share
  ///     the same parameters; or match `/.+` instead of `/.*`, if they have
  ///     distinct parameters.
  @Input()
  set routes(List<RouteDefinition> routes) {
    if (ngDevModeEnabled) {
      for (final route in routes) {
        route.assertValid();
      }
      var hasDefault = false;
      for (final route in routes) {
        if (route.useAsDefault) {
          if (hasDefault) {
            throw StateError('Only one route can be used as default');
          }
          hasDefault = true;
        }
      }
    }
    _routes = routes;
  }

  /// Route definitions registered with this outlet.
  List<RouteDefinition> get routes => _routes;

  @override
  void ngOnInit() {
    _router.registerRootOutlet(this);
  }

  @override
  void ngOnDestroy() {
    for (var loadedComponent in _loadedComponents.values) {
      loadedComponent.destroy();
    }
    _viewContainerRef.clear();
    _router.unregisterRootOutlet(this);
  }

  /// Returns the component created by [componentFactory], prepared for routing.
  ///
  /// If the component is currently active, or reusable, a cached instance will
  /// be returned instead of creating a new one.
  ComponentRef<Object> prepare(ComponentFactory<Object> componentFactory) {
    return _loadedComponents.putIfAbsent(componentFactory, () {
      final componentRef = _createDetached(
          componentFactory.def, _RouterOutletInjector(RouterOutletToken(), _viewContainerRef.injector));
      componentRef.changeDetectorRef.detectChanges();
      return componentRef;
    });
  }

  /// Activates and renders the component created by [componentFactory].
  ///
  /// If the component has already been activated and is reusable, a cached
  /// instance will be reused instead of creating a new one.
  Future<void> activate(
    ComponentFactory<Object> componentFactory,
    RouterState? oldState,
    RouterState newState,
  ) async {
    final activeComponent = _activeComponent;
    if (activeComponent != null) {
      final shouldReuse = await _shouldReuse(
        activeComponent.instance,
        oldState!,
        newState,
      );
      if (shouldReuse) {
        // If both routes render the same component, don't detach it from DOM.
        if (identical(_activeComponentFactory, componentFactory)) return;
        // Detach the active component, keeping it cached for reuse.
        for (var i = _viewContainerRef.length - 1; i >= 0; --i) {
          _viewContainerRef.detach(i);
        }
      } else {
        // Destroy the active component.
        _loadedComponents.remove(_activeComponentFactory);
        activeComponent.destroy();
        _viewContainerRef.clear();
      }
    }
    // Render the new component in the outlet.
    _activeComponentFactory = componentFactory;
    final component = prepare(componentFactory);
    _viewContainerRef.insert(component.rootView!);
    component.changeDetectorRef.detectChanges();
  }

  FutureOr<bool> _shouldReuse(
    Object instance,
    RouterState oldState,
    RouterState newState,
  ) {
    if (instance is CanReuse) {
      return instance.canReuse(oldState, newState);
    }
    final routerHook = _routerHook;
    if (routerHook != null) {
      return routerHook.canReuse(instance, oldState, newState);
    }
    return false;
  }

  /// Creates the component [def] with [injector] as its parent injector, in
  /// the outlet's view container but not inserted in it (AngularDart's
  /// `ComponentFactory.create`): its host view is inserted by [activate].
  // TODO(compat): this is `ViewContainerRef.createComponent` without the
  // insertion; Angular's standalone `createComponent()` function would let
  // the core own it. It also skips hydration (`claimComponentHost`), which
  // the compatibility layer does not support.
  ComponentRef<Object> _createDetached(ComponentDef<Object> def, Injector injector) {
    final container = _viewContainerRef.container;
    final renderer = container.renderer;
    // The host element is created by the default renderer, as by
    // `ViewContainerRef.createComponent`.
    final host = renderer.createRenderer(null, null).createElement(_tagFromSelector(def.selector));
    renderer.addStyleHost(host);
    final ref = def.create(
        renderer: renderer, hostElement: host, parentInjector: injector, parentView: container.hostView);
    ComponentHostView(ref, container.hostView).create();
    return ref;
  }
}

/// The element name of a component selector (`'div'` for attribute or class
/// selectors), as `ViewContainerRef.createComponent` creates host elements.
String _tagFromSelector(String selector) {
  final m = RegExp(r'^[a-zA-Z][\w-]*').firstMatch(selector.split(',').first.trim());
  return m?.group(0) ?? 'div';
}

/// The injector of a routed component: provides its [RouterOutletToken], then
/// delegates to the outlet's injector (AngularDart's
/// `Injector.map({RouterOutletToken: token}, parent)`).
class _RouterOutletInjector extends Injector {
  _RouterOutletInjector(this._token, this._parent);

  final RouterOutletToken _token;
  final Injector _parent;

  @override
  Object? getOrNotFound(Object token, Object? notFound,
      {bool self = false, bool skipSelf = false, bool host = false}) {
    if (!skipSelf && identical(token, RouterOutletToken)) return _token;
    if (self) return notFound;
    return _parent.getOrNotFound(token, notFound, host: host);
  }
}
