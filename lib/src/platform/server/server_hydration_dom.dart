// [HydrationDom] over the SSR DOM: used by the server to annotate the
// rendered views, and by tests hydrating server-rendered HTML parsed into an
// SSR DOM with browser semantics.
import '../../core/hydration/dom.dart';
import 'dom.dart';

class ServerHydrationDom extends HydrationDom {
  const ServerHydrationDom();

  static const ServerHydrationDom instance = ServerHydrationDom();

  @override
  Object? firstChild(Object node) {
    if (node is! SParentNode) return null;
    final children = node.children;
    return children.isEmpty ? null : children.first;
  }

  @override
  Object? nextSibling(Object node) => (node as SNode).nextSibling;

  @override
  Object? previousSibling(Object node) {
    final n = node as SNode;
    final parent = n.parent;
    if (parent == null) return null;
    final i = parent.children.indexOf(n);
    return i > 0 ? parent.children[i - 1] : null;
  }

  @override
  Object? parentNode(Object node) => (node as SNode).parent;

  @override
  int nodeType(Object node) => (node as SNode).nodeType;

  @override
  bool isElement(Object target) => target is SElement;

  @override
  String tagName(Object element) => asciiLowerCase((element as SElement).tagName);

  @override
  String? getAttribute(Object element, String name) => element is SElement ? element.getAttribute(name) : null;

  @override
  String nodeValue(Object node) => switch (node) {
        SText(:final data) => data,
        SComment(:final data) => data,
        _ => '',
      };

  @override
  bool isConnected(Object node) {
    SNode? current = node as SNode;
    while (current != null) {
      if (current is SDocument) return true;
      current = current is SShadowRoot ? current.host : current.parent;
    }
    return false;
  }

  @override
  Object? body(Object document) => (document as SDocument).body;
}
