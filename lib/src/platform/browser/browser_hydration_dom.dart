// [HydrationDom] over the browser DOM (package:web).
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../core/hydration/dom.dart';
import '../../core/render/node_map.dart';
import 'node_map.dart' as nodes;

class BrowserHydrationDom extends HydrationDom {
  const BrowserHydrationDom();

  static const BrowserHydrationDom instance = BrowserHydrationDom();

  @override
  bool isSameNode(Object? a, Object? b) => nodes.isSameNode(a, b);

  @override
  NodeMap<V> createNodeMap<V extends Object>() => nodes.createNodeMap<V>();

  @override
  Object? firstChild(Object node) => (node as web.Node).firstChild;

  @override
  Object? nextSibling(Object node) => (node as web.Node).nextSibling;

  @override
  Object? previousSibling(Object node) => (node as web.Node).previousSibling;

  @override
  Object? parentNode(Object node) => (node as web.Node).parentNode;

  @override
  int nodeType(Object node) => (node as web.Node).nodeType;

  @override
  bool isElement(Object target) => (target as JSObject).instanceOfString('Element');

  @override
  String tagName(Object element) => (element as web.Element).localName;

  @override
  String? getAttribute(Object element, String name) {
    final node = element as web.Node;
    return node.nodeType == DomNodeType.element ? (node as web.Element).getAttribute(name) : null;
  }

  @override
  bool hasAttribute(Object element, String name) {
    final node = element as web.Node;
    return node.nodeType == DomNodeType.element && (node as web.Element).hasAttribute(name);
  }

  @override
  String nodeValue(Object node) => (node as web.Node).nodeValue ?? '';

  @override
  bool isConnected(Object node) => (node as web.Node).isConnected;

  @override
  Object? body(Object document) => (document as web.Document).body;

  @override
  List<Object> comments(Object root) {
    final out = <Object>[];
    final document = (root as web.Node).ownerDocument ?? web.document;
    final iterator = document.createNodeIterator(root, 0x80 /* NodeFilter.SHOW_COMMENT */);
    var node = iterator.nextNode();
    while (node != null) {
      out.add(node);
      node = iterator.nextNode();
    }
    return out;
  }
}
