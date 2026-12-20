// The renderers of component views in test applications.
//
// The platform renderers are also renderer factories: each component type
// gets its own renderer (view encapsulation, style usage), created by the
// platform's factory. The test renderers observe what views do (bound
// properties, and on the server the listeners, since the server DOM has no
// events). They wrap every per-component renderer in an
// [ObservedComponentRenderer], which forwards to the platform renderer and
// reports the observed calls to the test renderer.
import '../core/debug/debug_node.dart' show DebugNodeAdapter;
import '../core/di/injector.dart' show Injector;
import '../core/render/renderer.dart';
import '../core/render/shared_styles_host.dart' show StyleDom;

/// What a test renderer observes in the renderers of component views.
abstract interface class ComponentRendererObserver {
  /// The renderer of a component view (wrapped).
  Renderer createRenderer(Object? hostElement, RendererType? type);

  /// Records that [name] of [el] was set to [value] by a property binding.
  void recordProperty(Object el, String name, Object? value);

  /// Adds a listener for a view rendered with [renderer].
  void Function() listenWith(Renderer renderer, Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]);

  /// The element handle of [element] for a view rendered with [renderer].
  ElementHandle elementHandleWith(Renderer renderer, Object element);
}

/// Wraps the per-component renderers created by [Renderer.createRenderer]
/// of [owner]'s platform renderer, one wrapper per platform renderer (the
/// factory caches renderers per component type; identity is kept).
class ObservedRenderers {
  ObservedRenderers(this.owner);

  final ComponentRendererObserver owner;
  final Expando<ObservedComponentRenderer> _wrappers = Expando<ObservedComponentRenderer>('ngxObservedRenderer');

  /// [created] (returned by the platform factory) wrapped, unless it is the
  /// default renderer [defaultRenderer] itself.
  Renderer wrap(Renderer created, Renderer defaultRenderer) {
    if (identical(created, defaultRenderer)) return defaultRenderer;
    return _wrappers[created] ??= ObservedComponentRenderer(created, owner);
  }
}

/// A per-component renderer of a test application: forwards to the
/// platform's renderer [inner] and reports property writes, listeners and
/// element handles to [owner].
class ObservedComponentRenderer extends Renderer {
  ObservedComponentRenderer(this.inner, this.owner);

  /// The platform's renderer of the component type.
  final Renderer inner;
  final ComponentRendererObserver owner;

  @override
  Object get document => inner.document;

  @override
  Object createElement(String name, [String? namespace]) => inner.createElement(name, namespace);

  @override
  Object createComment(String value) => inner.createComment(value);

  @override
  Object createText(String value) => inner.createText(value);

  @override
  void appendChild(Object parent, Object newChild) => inner.appendChild(parent, newChild);

  @override
  void insertBefore(Object parent, Object newChild, Object? refChild, [bool isMove = false]) =>
      inner.insertBefore(parent, newChild, refChild, isMove);

  @override
  void removeChild(Object? parent, Object oldChild, [bool requireSynchronousElementRemoval = false]) =>
      inner.removeChild(parent, oldChild, requireSynchronousElementRemoval);

  @override
  Object selectRootElement(Object selectorOrNode, {bool preserveContent = false}) =>
      inner.selectRootElement(selectorOrNode, preserveContent: preserveContent);

  @override
  Object? parentNode(Object node) => inner.parentNode(node);
  @override
  String? childNamespace(Object parent) => inner.childNamespace(parent);

  @override
  Object? nextSibling(Object node) => inner.nextSibling(node);

  @override
  void setAttribute(Object el, String name, String value, [String? namespace]) =>
      inner.setAttribute(el, name, value, namespace);

  @override
  void setTrustedAttribute(Object el, String name, Object value, [String? namespace]) =>
      inner.setTrustedAttribute(el, name, value, namespace);

  @override
  void removeAttribute(Object el, String name, [String? namespace]) => inner.removeAttribute(el, name, namespace);

  @override
  void addClass(Object el, String name) => inner.addClass(el, name);

  @override
  void removeClass(Object el, String name) => inner.removeClass(el, name);

  @override
  void setStyle(Object el, String style, String value, [int flags = 0]) => inner.setStyle(el, style, value, flags);

  @override
  void removeStyle(Object el, String style, [int flags = 0]) => inner.removeStyle(el, style, flags);

  @override
  void setProperty(Object el, String name, Object? value) {
    owner.recordProperty(el, name, value);
    inner.setProperty(el, name, value);
  }

  @override
  void setValue(Object node, String value) => inner.setValue(node, value);

  @override
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]) =>
      owner.listenWith(inner, target, eventName, callback, options);

  @override
  void Function() listenAnimation(Object target, String eventName, void Function(Object event) callback) =>
      inner.listenAnimation(target, eventName, callback);

  @override
  void clearChildren(Object el) => inner.clearChildren(el);

  @override
  void begin() => inner.begin();

  @override
  void end() => inner.end();

  @override
  Future<void> whenRenderingDone() => inner.whenRenderingDone();

  @override
  Renderer createRenderer(Object? hostElement, RendererType? type) => owner.createRenderer(hostElement, type);

  @override
  void destroy() => inner.destroy();

  @override
  void addStyleHost(Object hostElement) => inner.addStyleHost(hostElement);

  @override
  void componentReplaced(Object hostElement, String componentId) =>
      inner.componentReplaced(hostElement, componentId);

  @override
  void attachApplication(Injector injector) => inner.attachApplication(injector);

  @override
  StyleDom? get styleDom => inner.styleDom;

  @override
  ElementHandle elementHandle(Object element) => owner.elementHandleWith(inner, element);

  @override
  DebugNodeAdapter? get debugNodeAdapter => inner.debugNodeAdapter;
}
