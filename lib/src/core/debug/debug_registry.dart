// Dev-mode side tables linking rendered nodes, directive/component
// instances, injectors and views (Angular's `LContext` / `__ngContext__`
// discovery in render3/context_discovery.ts).
//
// Every function here is only called behind `if (ngDevModeEnabled)` by the
// runtime, so release builds contain none of it and the view/DI classes keep
// no extra fields.
import '../application_ref.dart' show ApplicationRef;
import '../di/injector.dart' show Injector;
import '../render/renderer.dart';
import '../view/control_flow.dart' show ForView, TemplateView;
import '../view/view.dart';
import 'debug_node.dart';

/// Debug data attached to a rendered node.
final class DebugElementContext {
  DebugElementContext(this.node);

  /// The node this context belongs to.
  final Object node;

  /// The element injector of the node (elements with directives, components
  /// or providers; anchors of `<ng-template>`/`<ng-container>`).
  NodeInjector? injector;

  /// Template listeners registered on the node.
  List<DebugListener>? listeners;

  /// Reads the template reference variables declared on the node.
  Map<String, Object?> Function()? references;

  /// What hydration did with the node, if it was rendered by the server.
  DebugHydrationInfo? hydration;

  // Markers computed lazily by [refreshDebugMarkers]; valid when their epoch
  // equals the current marker epoch.
  ComponentRef<Object?>? _projectedInto;
  int _projectionEpoch = -1;
  View? _rootOf;
  int _rootEpoch = -1;

  /// The component this node is projected into (`<ng-content>`), if any.
  ComponentRef<Object?>? get projectedInto => _projectionEpoch == _markerEpoch ? _projectedInto : null;

  /// The embedded view this node is a root node of, if any.
  View? get rootOfView => _rootEpoch == _markerEpoch ? _rootOf : null;

  /// The component hosted by this node, if any.
  ComponentRef<Object?>? get component => injector?.componentRef;
}

/// Angular's `HydrationStatus`.
enum DebugHydrationStatus { hydrated, skipped, mismatched }

/// What hydration did with a server-rendered element (Angular's
/// `HydrationInfo`).
final class DebugHydrationInfo {
  const DebugHydrationInfo(this.status, {this.expectedNodeDetails, this.actualNodeDetails});

  final DebugHydrationStatus status;

  /// For a mismatch, the expected and actual nodes.
  final String? expectedNodeDetails;
  final String? actualNodeDetails;
}

/// Records what hydration did with [node] (Angular's
/// `markRNodeAsClaimedByHydration` and `markRNodeAsSkippedByHydration`).
void debugRecordHydration(Renderer renderer, Object node, DebugHydrationInfo info) =>
    _contextFor(_adapterOf(renderer), node).hydration = info;

/// Records a mismatch at [node] on the closest element hosting a component
/// (Angular's `markRNodeAsHavingHydrationMismatch`): the component tree of
/// DevTools only shows components and directives.
void debugRecordHydrationMismatch(Renderer renderer, Object? node, {String? expected, String? actual}) {
  final adapter = _adapterOf(renderer);
  var current = node;
  while (current != null && debugContextOf(current)?.component == null) {
    current = adapter.parentNode(current);
  }
  if (current != null) {
    _contextFor(adapter, current).hydration = DebugHydrationInfo(DebugHydrationStatus.mismatched,
        expectedNodeDetails: expected, actualNodeDetails: actual);
  }
}

/// A listener registered by a template (Angular's `Listener` debug type).
class DebugListener {
  DebugListener(this.name, this.element, this.callback, {this.useCapture = false, required this.type});

  /// Event name.
  final String name;

  /// Element the listener is bound to.
  final Object element;

  /// The callback invoked when the event fires.
  final Function callback;

  /// Whether the listener uses capture.
  final bool useCapture;

  /// `'dom'` for native events, `'output'` for directive outputs.
  final String type;
}

// ---------------------------------------------------------------------------
// Node adapter
// ---------------------------------------------------------------------------

DebugNodeAdapter? _adapter;

/// The node adapter of the running platform (the adapter of the first
/// renderer that registered a node, or an Expando-based fallback).
DebugNodeAdapter get debugNodeAdapter => _adapter ??= ExpandoDebugNodeAdapter();

/// Installs [adapter] as the platform adapter (done automatically from the
/// renderer of the first registered node).
set debugNodeAdapter(DebugNodeAdapter adapter) => _adapter = adapter;

DebugNodeAdapter _adapterOf(Renderer renderer) {
  final a = renderer.debugNodeAdapter;
  if (a != null) {
    _adapter ??= a;
    return a;
  }
  return debugNodeAdapter;
}

/// The debug context of [node], or null.
DebugElementContext? debugContextOf(Object node) {
  final c = debugNodeAdapter.readContext(node);
  return c is DebugElementContext ? c : null;
}

DebugElementContext _contextFor(DebugNodeAdapter adapter, Object node) {
  final existing = adapter.readContext(node);
  if (existing is DebugElementContext) return existing;
  final created = DebugElementContext(node);
  adapter.writeContext(node, created);
  return created;
}

// ---------------------------------------------------------------------------
// Registrations (called by the runtime in dev mode)
// ---------------------------------------------------------------------------

final Set<ComponentRef<Object?>> _liveComponents = <ComponentRef<Object?>>{};
final Set<ApplicationRef> _applications = <ApplicationRef>{};
final Expando<ComponentRef<Object?>> _componentOfInstance = Expando<ComponentRef<Object?>>('ngxComponentRef');
final Expando<NodeInjector> _injectorOfInstance = Expando<NodeInjector>('ngxNodeInjector');
final Expando<Object> _tokenOfInstance = Expando<Object>('ngxDirectiveToken');
final Map<Object, DirectiveDef<Object?>> _directiveDefs = <Object, DirectiveDef<Object?>>{};

/// Components that are alive, in creation order.
Iterable<ComponentRef<Object?>> get debugLiveComponents => _liveComponents;

/// Applications that bootstrapped a component, in bootstrap order.
Iterable<ApplicationRef> get debugApplications => _applications;

void debugRegisterApplication(ApplicationRef app) {
  if (_applications.add(app)) app.onDestroy(() => _applications.remove(app));
}

/// Registers an element injector (called by the `NodeInjector` constructor).
void debugRegisterNodeInjector(NodeInjector injector) {
  _contextFor(_adapterOf(injector.renderer), injector.element).injector = injector;
}

/// Registers a created component.
void debugRegisterComponent(ComponentRef<Object?> ref) {
  _liveComponents.add(ref);
  final instance = ref.instance;
  if (instance != null) {
    _componentOfInstance[instance] = ref;
    _injectorOfInstance[instance] = ref.injector;
    _tokenOfInstance[instance] = ref.def.type;
  }
  // Not its view, which hot module replacement replaces.
  (ref.rootView ?? ref.parentView ?? ref.componentView).onDestroy(() => _liveComponents.remove(ref));
}

/// Registers a directive instance created by (or registered in) [injector].
void debugRegisterDirectiveInstance(NodeInjector injector, Object token, Object? instance) {
  if (instance == null || !_canExpand(instance)) return;
  _injectorOfInstance[instance] = injector;
  _tokenOfInstance[instance] = token;
}

/// Records the definition of directive [token].
void debugRegisterDirectiveDef(Object token, DirectiveDef<Object?> def) => _directiveDefs[token] = def;

/// Records a template listener.
void debugRecordListener(View view, Object target, String name, Function callback, {required String type}) {
  if (target is String) return; // window / document / body targets
  final ctx = _contextFor(_adapterOf(view.renderer), target);
  (ctx.listeners ??= <DebugListener>[]).add(DebugListener(name, target, callback, type: type));
}

/// Records the template reference variables declared on [node] (called by
/// generated code). They are read when asked for.
void debugRecordReferences(View view, Object node, Map<String, Object?> Function() read) =>
    _contextFor(_adapterOf(view.renderer), node).references = read;

/// The component ref of a component instance.
ComponentRef<Object?>? debugComponentRefOf(Object instance) =>
    _canExpand(instance) ? _componentOfInstance[instance] : null;

/// Whether [o] can key an [Expando] (debug lookups receive arbitrary
/// values, e.g. from the DevTools property explorer).
bool _canExpand(Object o) => o is! num && o is! String && o is! bool && o is! Record;

/// The element injector a component/directive instance lives in.
NodeInjector? debugInjectorOfInstance(Object instance) => _canExpand(instance) ? _injectorOfInstance[instance] : null;

/// The DI token (class) of a component/directive instance.
Object? debugTokenOfInstance(Object instance) => _canExpand(instance) ? _tokenOfInstance[instance] : null;

/// The definition of a directive instance, when known.
DirectiveDef<Object?>? debugDirectiveDefOf(Object instance) {
  final token = debugTokenOfInstance(instance);
  return token == null ? null : _directiveDefs[token];
}

/// Display name of a component/directive class token: the compiler's
/// ClassDebugInfo name when known (dart2js may minify `Type.toString`).
String debugClassNameOfToken(Object token) {
  final dir = _directiveDefs[token]?.debugInfo?.className;
  if (dir != null) return dir;
  for (final ref in _liveComponents) {
    if (ref.def.type == token) return ref.def.debugInfo?.className ?? '$token';
  }
  return '$token';
}

// ---------------------------------------------------------------------------
// Lazily computed markers (projection, embedded view roots)
// ---------------------------------------------------------------------------

int _markerEpoch = 0;

/// Recomputes which nodes are projected into which component and which
/// nodes are root nodes of embedded views. Done on demand by discovery
/// utilities (cost proportional to the live view tree).
void refreshDebugMarkers() {
  final adapter = debugNodeAdapter;
  final epoch = ++_markerEpoch;
  for (final ref in _liveComponents) {
    final slots = ref.projectableNodes;
    if (slots != null) {
      for (final slot in slots) {
        for (final item in slot) {
          for (final native in collectNativeNodes(item)) {
            final ctx = _contextFor(adapter, native);
            ctx
              .._projectedInto = ref
              .._projectionEpoch = epoch;
          }
        }
      }
    }
    _markEmbeddedRoots(adapter, ref.componentView, epoch);
  }
}

void _markEmbeddedRoots(DebugNodeAdapter adapter, View view, int epoch) {
  for (final container in view.debugContainers) {
    for (final child in container.views) {
      if (child is EmbeddedView) {
        for (final root in child.rootItems) {
          if (root is ViewContainer) continue;
          final ctx = _contextFor(adapter, root);
          ctx
            .._rootOf = child
            .._rootEpoch = epoch;
        }
      }
      _markEmbeddedRoots(adapter, child, epoch);
    }
  }
}

/// The view that created [node] (Angular's `getLContext(node).lView`), or
/// null for nodes outside of any view (e.g. the host element of a root
/// component, which belongs to the root view).
View? debugOwningViewOfNode(Object node, {bool refresh = true}) {
  if (refresh) refreshDebugMarkers();
  final adapter = debugNodeAdapter;
  Object? cur = node;
  while (cur != null) {
    final ctx = debugContextOf(cur);
    if (ctx != null) {
      final injector = ctx.injector;
      if (injector != null) return injector.view;
      final root = ctx.rootOfView;
      if (root != null) return root;
      final projected = ctx.projectedInto;
      if (projected != null) return projected.parentView;
    }
    final parent = adapter.parentNode(cur);
    if (parent == null) return null;
    final host = debugContextOf(parent)?.component;
    if (host != null) return host.componentView;
    cur = parent;
  }
  return null;
}

/// The nearest element injector of [node] (itself or a logical ancestor in
/// its declaration view), falling back to the injector of its view.
Injector? debugInjectorOfNode(Object node, {bool refresh = true}) {
  if (refresh) refreshDebugMarkers();
  final adapter = debugNodeAdapter;
  Object? cur = node;
  while (cur != null) {
    final ctx = debugContextOf(cur);
    if (ctx != null) {
      final injector = ctx.injector;
      if (injector != null) return injector;
      final root = ctx.rootOfView;
      if (root != null) return root.injector;
      final projected = ctx.projectedInto;
      if (projected != null) return projected.injector;
    }
    final parent = adapter.parentNode(cur);
    if (parent == null) return null;
    final host = debugContextOf(parent)?.component;
    if (host != null) return host.injector;
    cur = parent;
  }
  return null;
}

/// The component whose template declares [view] (walking embedded views up
/// to their insertion parents, as Angular's `getLViewParent`).
ComponentRef<Object?>? debugComponentOfView(View? view) {
  var v = view;
  while (v != null) {
    if (v is ComponentView<Object?>) return v.ref;
    v = v.parentView;
  }
  return null;
}

/// The template context of [view] (Angular's `lView[CONTEXT]`).
Object? debugViewContext(View view) {
  if (view is ComponentView<Object?>) return view.ref.instance;
  if (view is TemplateView<View, Object?>) return view.context;
  if (view is ForView<View, Object?>) return view;
  // TODO(ngx): @if/@switch/@defer views have no context object of their
  // own; Angular exposes the alias value (or the parent context).
  return debugComponentOfView(view)?.instance;
}
