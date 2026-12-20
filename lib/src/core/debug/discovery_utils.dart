// Port of angular/packages/core/src/render3/util/discovery_utils.ts and
// change_detection_utils.ts (`applyChanges`).
//
// The functions take platform nodes (a `web.Node` in the browser, an
// `SNode` on the server) or component/directive instances, like Angular's.
// They only work in dev mode: release builds do not record the side tables
// they read (see debug_registry.dart).
import '../di/injector.dart';
import '../metadata.dart' show ViewEncapsulation;
import '../signals/api.dart' show Signal;
import '../view/change_detection_scheduler.dart' show NotificationSource;
import '../view/view.dart';
import 'class_debug_info.dart';
import 'debug_registry.dart';

/// Returns the component instance hosted by [element], or null.
Object? getComponent(Object element) => debugContextOf(element)?.component?.instance;

/// Returns the class name of the component hosted by the closest ancestor of
/// [node], itself included, or null. [predicate] may skip components by
/// returning false (Angular's `ɵgetClosestComponentName`).
String? getClosestComponentName(Object node, [bool Function(Object element, String componentName)? predicate]) {
  for (Object? current = node; current != null; current = debugNodeAdapter.parentNode(current)) {
    final def = debugContextOf(current)?.component?.def;
    if (def == null) continue;
    final name = def.debugInfo?.className ?? '${def.type}';
    if (predicate == null || predicate(current, name)) return name;
  }
  return null;
}

/// Returns the context of the view [element] belongs to: the component
/// instance for elements of a component template, the template context for
/// elements of embedded views (`<ng-template>`, `@for` rows).
Object? getContext(Object element) {
  final view = debugOwningViewOfNode(element);
  return view == null ? null : debugViewContext(view);
}

/// Returns the component instance whose template contains [elementOrDir]
/// (an element, or a component/directive instance). Null for the host
/// elements of root components.
Object? getOwningComponent(Object elementOrDir) {
  final View? view;
  if (debugNodeAdapter.isNode(elementOrDir)) {
    view = debugOwningViewOfNode(elementOrDir);
  } else {
    final ref = debugComponentRefOf(elementOrDir);
    if (ref != null) {
      view = ref.parentView;
    } else {
      view = debugInjectorOfInstance(elementOrDir)?.view;
    }
  }
  return debugComponentOfView(view)?.instance;
}

/// Returns the root components of the application [elementOrDir] belongs to.
List<Object> getRootComponents(Object elementOrDir) {
  ComponentRef<Object?>? ref;
  if (debugNodeAdapter.isNode(elementOrDir)) {
    final view = debugOwningViewOfNode(elementOrDir);
    ref = view == null ? debugContextOf(elementOrDir)?.component : debugComponentOfView(view);
  } else {
    ref = debugComponentRefOf(elementOrDir) ?? debugComponentOfView(debugInjectorOfInstance(elementOrDir)?.view);
  }
  while (ref != null) {
    final parent = debugComponentOfView(ref.parentView);
    if (parent == null) break;
    ref = parent;
  }
  final instance = ref?.instance;
  return instance == null ? const [] : [instance];
}

/// Returns the injector of [elementOrDir]: the element injector of an
/// element/directive, or the closest one of a plain element.
///
/// TODO(ngx): Angular creates a NodeInjector for every element; plain
/// elements without directives have none in ngx, so the closest element (or
/// view) injector is returned instead, which resolves the same tokens.
Injector getInjector(Object elementOrDir) {
  if (debugNodeAdapter.isNode(elementOrDir)) {
    return debugInjectorOfNode(elementOrDir) ?? Injector.nullInjector;
  }
  return debugInjectorOfInstance(elementOrDir) ?? Injector.nullInjector;
}

/// Returns the directive instances on [node]. Does not include the
/// component instance (use [getComponent]), like Angular.
List<Object> getDirectives(Object node) {
  final adapter = debugNodeAdapter;
  if (adapter.nodeType(node) == 3) return const [];
  final injector = debugContextOf(node)?.injector;
  if (injector == null) return const [];
  final component = injector.componentRef?.instance;
  return [
    for (final d in injector.debugDirectiveInstances)
      if (d != null && !identical(d, component)) d,
  ];
}

/// Returns the host element of a component or directive instance.
Object? getHostElement(Object componentOrDirective) => debugInjectorOfInstance(componentOrDirective)?.element;

/// Returns the template reference variables (`#ref`) declared on
/// [elementOrDir] (an element, or the host element of a component/directive
/// instance), by name. None once its view is destroyed.
Map<String, Object?> getLocalRefs(Object elementOrDir) {
  final node = debugNodeAdapter.isNode(elementOrDir) ? elementOrDir : getHostElement(elementOrDir);
  if (node == null || !_isInLiveView(node)) return const {};
  return debugContextOf(node)?.references?.call() ?? const {};
}

bool _isInLiveView(Object node) {
  final view = debugOwningViewOfNode(node) ?? debugContextOf(node)?.component?.componentView;
  return view != null && !view.destroyed;
}

/// Returns the template listeners registered on [element], sorted by name.
/// None once its view is destroyed.
List<DebugListener> getListeners(Object element) {
  final listeners = debugContextOf(element)?.listeners;
  if (listeners == null || !_isInLiveView(element)) return const [];
  return List<DebugListener>.of(listeners)..sort((a, b) => a.name.compareTo(b.name));
}

/// Marks the view of [component] for check and synchronously runs change
/// detection from its root components (Angular's `applyChanges`).
void applyChanges(Object component) {
  final ref = debugComponentRefOf(component);
  if (ref == null) {
    throw ArgumentError('applyChanges: $component is not a component instance');
  }
  markViewDirty(ref.componentView, NotificationSource.debugApplyChanges);
  for (final root in getRootComponents(component)) {
    debugComponentRefOf(root)?.componentView.detectChanges();
  }
}

/// Whether [value] is a signal (`ng.isSignal`).
bool isSignal(Object? value) => value is Signal<Object?>;

/// Debug metadata of a component or directive (Angular's
/// `AngularComponentDebugMetadata` / `AngularDirectiveDebugMetadata`).
class DirectiveDebugMetadata {
  DirectiveDebugMetadata({
    required this.name,
    required this.inputs,
    required this.outputs,
    required this.isComponent,
    this.encapsulation,
    this.onPush,
    this.debugInfo,
  });

  /// Class name.
  final String name;

  /// Public input name → class property name.
  final Map<String, String> inputs;

  /// Public output name → class property name.
  final Map<String, String> outputs;
  final bool isComponent;

  /// Components only.
  final ViewEncapsulation? encapsulation;

  /// Components only: whether the component is OnPush.
  final bool? onPush;

  /// Compiler-emitted debug info (source location, member accessors).
  final ClassDebugInfo? debugInfo;
}

/// Returns the debug metadata of a component or directive instance.
DirectiveDebugMetadata? getDirectiveMetadata(Object? instance) {
  if (instance == null) return null;
  final ref = debugComponentRefOf(instance);
  if (ref != null) {
    final def = ref.def;
    return DirectiveDebugMetadata(
      name: def.debugInfo?.className ?? '${def.type}',
      inputs: def.inputs,
      outputs: def.outputs,
      isComponent: true,
      encapsulation: def.encapsulation,
      onPush: def.onPush,
      debugInfo: def.debugInfo,
    );
  }
  final def = debugDirectiveDefOf(instance);
  if (def != null) {
    return DirectiveDebugMetadata(
      name: def.debugInfo?.className ?? '${def.type}',
      inputs: def.inputs,
      outputs: def.outputs,
      isComponent: false,
      debugInfo: def.debugInfo,
    );
  }
  final token = debugTokenOfInstance(instance);
  if (token == null) return null;
  return DirectiveDebugMetadata(name: '$token', inputs: const {}, outputs: const {}, isComponent: false);
}

/// The class name of a component/directive instance (from its debug info
/// when available, `runtimeType` otherwise).
String debugClassNameOf(Object instance) {
  final meta = getDirectiveMetadata(instance);
  if (meta != null) return meta.name;
  return '${instance.runtimeType}';
}

/// The debug accessors of a component/directive instance, or null when the
/// compiler did not emit any.
List<DebugProperty>? debugPropertiesOf(Object instance) => getDirectiveMetadata(instance)?.debugInfo?.properties?.call();
