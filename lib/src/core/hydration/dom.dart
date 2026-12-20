// DOM access needed by hydration that is not part of the Renderer API
// (Angular's hydration code uses the native DOM directly: firstChild,
// nodeType, getAttribute...). Implemented by the browser and the server
// renderers (see `Renderer.hydrationDom`).

import '../render/node_map.dart';

/// Node types (`Node.nodeType`).
abstract final class DomNodeType {
  static const int element = 1;
  static const int text = 3;
  static const int comment = 8;
  static const int document = 9;
}

/// Node navigation and inspection for hydration.
abstract class HydrationDom {
  const HydrationDom();

  /// Whether [a] and [b] are the same node (or both null).
  bool isSameNode(Object? a, Object? b) => identical(a, b);

  /// An empty map keyed by nodes.
  NodeMap<V> createNodeMap<V extends Object>() => ExpandoNodeMap<V>();

  Object? firstChild(Object node);
  Object? nextSibling(Object node);
  Object? previousSibling(Object node);
  Object? parentNode(Object node);

  /// `Node.nodeType` ([DomNodeType]).
  int nodeType(Object node);

  /// Whether [target] (a node, or another event target such as the window)
  /// is an element.
  bool isElement(Object target);

  /// The lowercase tag name of an element.
  String tagName(Object element);

  String? getAttribute(Object element, String name);
  bool hasAttribute(Object element, String name) => getAttribute(element, name) != null;

  /// The data of a text or comment node.
  String nodeValue(Object node);

  /// Whether [node] is in the document (`Node.isConnected`).
  bool isConnected(Object node);

  /// The document's `<body>`.
  Object? body(Object document);

  /// The comment nodes under [root], in document order.
  List<Object> comments(Object root) {
    final out = <Object>[];
    var node = firstChild(root);
    while (node != null) {
      final type = nodeType(node);
      if (type == DomNodeType.comment) out.add(node);
      final child = type == DomNodeType.element ? firstChild(node) : null;
      if (child != null) {
        node = child;
        continue;
      }
      Object? current = node;
      node = null;
      while (current != null && !isSameNode(current, root)) {
        final next = nextSibling(current);
        if (next != null) {
          node = next;
          break;
        }
        current = parentNode(current);
      }
    }
    return out;
  }

  /// The elements under [root] having attribute [name], in document order.
  Iterable<Object> elementsWithAttribute(Object root, String name) sync* {
    var node = firstChild(root);
    while (node != null) {
      final isElement = nodeType(node) == DomNodeType.element;
      if (isElement && hasAttribute(node, name)) yield node;
      final child = isElement ? firstChild(node) : null;
      if (child != null) {
        node = child;
        continue;
      }
      Object? current = node;
      node = null;
      while (current != null && !isSameNode(current, root)) {
        final next = nextSibling(current);
        if (next != null) {
          node = next;
          break;
        }
        current = parentNode(current);
      }
    }
  }
}

/// Port of `siblingAfter`: the node [skip] siblings after [from].
Object? siblingAfter(HydrationDom dom, int skip, Object? from) {
  var current = from;
  for (var i = 0; i < skip; i++) {
    if (current == null) return null;
    current = dom.nextSibling(current);
  }
  return current;
}
