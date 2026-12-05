// Port of angular/packages/router/src/router_outlet_context.ts.
part of 'router_library.dart';

/// Store contextual information about a [RouterOutlet] (Angular's
/// `OutletContext`).
class OutletContext {
  OutletContext(this._rootInjector) : children = ChildrenOutletContexts(_rootInjector);

  final EnvironmentInjector _rootInjector;

  RouterOutletContract? outlet;
  ActivatedRoute? route;
  ChildrenOutletContexts children;
  ComponentRef<Object?>? attachRef;

  /// The environment injector of the route, or the root injector.
  EnvironmentInjector get injector {
    final r = route;
    if (r != null && r._hasSnapshot) return r.snapshot._environmentInjector;
    return _rootInjector;
  }

  /// Replaces the children contexts with fresh ones.
  void resetChildren() {
    children = ChildrenOutletContexts(_rootInjector);
  }
}

/// Store contextual information about the children (= nested)
/// [RouterOutlet]s (Angular's `ChildrenOutletContexts`, provided in root).
class ChildrenOutletContexts {
  ChildrenOutletContexts(this._rootInjector);

  /// Creates the contexts with the current [EnvironmentInjector] (DI
  /// factory).
  ChildrenOutletContexts.fromInjector() : _rootInjector = inject<EnvironmentInjector>(EnvironmentInjector);

  final EnvironmentInjector _rootInjector;

  /// The contexts of the child outlets, by outlet name.
  Map<String, OutletContext> contexts = <String, OutletContext>{};

  /// Called when a `RouterOutlet` directive is instantiated.
  void onChildOutletCreated(String childName, RouterOutletContract outlet) {
    final context = getOrCreateContext(childName);
    context.outlet = outlet;
    contexts[childName] = context;
  }

  /// Called when a `RouterOutlet` directive is destroyed. We need to keep
  /// the context as the outlet could be destroyed inside a NgIf and might
  /// be re-created later.
  void onChildOutletDestroyed(String childName) {
    final context = getContext(childName);
    if (context != null) {
      context.outlet = null;
      context.attachRef = null;
    }
  }

  /// Called when the corresponding route is deactivated during navigation.
  /// Because the component get destroyed, all children outlet are
  /// destroyed.
  Map<String, OutletContext> onOutletDeactivated() {
    final contexts = this.contexts;
    this.contexts = <String, OutletContext>{};
    return contexts;
  }

  void onOutletReAttached(Map<String, OutletContext> contexts) {
    this.contexts = contexts;
  }

  OutletContext getOrCreateContext(String childName) {
    var context = getContext(childName);
    if (context == null) {
      context = OutletContext(_rootInjector);
      contexts[childName] = context;
    }
    return context;
  }

  OutletContext? getContext(String childName) => contexts[childName];
}
