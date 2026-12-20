// A renderer forwarding every call to another one: the base of the node
// renderers hydration hands to generated `createView()` methods (see
// `View.nodeRenderer`), which only change how template nodes are created
// and attached.
import '../debug/debug_node.dart' show DebugNodeAdapter;
import '../di/injector.dart' show Injector;
import '../render/renderer.dart';
import '../render/shared_styles_host.dart' show StyleDom;
import 'dom.dart' show HydrationDom;
import 'hooks.dart' show HydrationHooks;

abstract class DelegatingRenderer extends Renderer {
  DelegatingRenderer(this.delegate);

  /// The renderer of the view.
  final Renderer delegate;

  @override
  Object get document => delegate.document;
  @override
  Object createElement(String name, [String? namespace]) => delegate.createElement(name, namespace);
  @override
  Object createComment(String value) => delegate.createComment(value);
  @override
  Object createText(String value) => delegate.createText(value);
  @override
  void appendChild(Object parent, Object newChild) => delegate.appendChild(parent, newChild);
  @override
  void insertBefore(Object parent, Object newChild, Object? refChild, [bool isMove = false]) =>
      delegate.insertBefore(parent, newChild, refChild, isMove);
  @override
  void removeChild(Object? parent, Object oldChild, [bool requireSynchronousElementRemoval = false]) =>
      delegate.removeChild(parent, oldChild, requireSynchronousElementRemoval);
  @override
  Object selectRootElement(Object selectorOrNode, {bool preserveContent = false}) =>
      delegate.selectRootElement(selectorOrNode, preserveContent: preserveContent);
  @override
  Object? parentNode(Object node) => delegate.parentNode(node);
  @override
  String? childNamespace(Object parent) => delegate.childNamespace(parent);
  @override
  Object? nextSibling(Object node) => delegate.nextSibling(node);
  @override
  void setAttribute(Object el, String name, String value, [String? namespace]) =>
      delegate.setAttribute(el, name, value, namespace);
  @override
  void setTrustedAttribute(Object el, String name, Object value, [String? namespace]) =>
      delegate.setTrustedAttribute(el, name, value, namespace);
  @override
  void removeAttribute(Object el, String name, [String? namespace]) => delegate.removeAttribute(el, name, namespace);
  @override
  void addClass(Object el, String name) => delegate.addClass(el, name);
  @override
  void removeClass(Object el, String name) => delegate.removeClass(el, name);
  @override
  void setStyle(Object el, String style, String value, [int flags = 0]) => delegate.setStyle(el, style, value, flags);
  @override
  void removeStyle(Object el, String style, [int flags = 0]) => delegate.removeStyle(el, style, flags);
  @override
  void setProperty(Object el, String name, Object? value) => delegate.setProperty(el, name, value);
  @override
  void setValue(Object node, String value) => delegate.setValue(node, value);
  @override
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]) =>
      delegate.listen(target, eventName, callback, options);
  @override
  void Function() listenAnimation(Object target, String eventName, void Function(Object event) callback) =>
      delegate.listenAnimation(target, eventName, callback);
  @override
  void clearChildren(Object el) => delegate.clearChildren(el);
  @override
  void begin() => delegate.begin();
  @override
  void end() => delegate.end();
  @override
  Future<void> whenRenderingDone() => delegate.whenRenderingDone();
  @override
  Renderer createRenderer(Object? hostElement, RendererType? type) => delegate.createRenderer(hostElement, type);
  @override
  void destroy() => delegate.destroy();
  @override
  void addStyleHost(Object hostElement) => delegate.addStyleHost(hostElement);

  @override
  void componentReplaced(Object hostElement, String componentId) =>
      delegate.componentReplaced(hostElement, componentId);
  @override
  void attachApplication(Injector injector) => delegate.attachApplication(injector);
  @override
  StyleDom? get styleDom => delegate.styleDom;
  @override
  ElementHandle elementHandle(Object element) => delegate.elementHandle(element);
  @override
  DebugNodeAdapter? get debugNodeAdapter => delegate.debugNodeAdapter;
  @override
  HydrationDom? get hydrationDom => delegate.hydrationDom;
  @override
  HydrationHooks? get hydration => delegate.hydration;
  @override
  set hydration(HydrationHooks? value) => delegate.hydration = value;
}
