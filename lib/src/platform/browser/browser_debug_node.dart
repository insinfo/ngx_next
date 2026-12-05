// Dev-mode node access for the browser (see core/debug/debug_node.dart).
//
// Debug contexts are stored in a JS property of the DOM node (Angular's
// `__ngContext__` patch, render3/context_discovery.ts). The property holds a
// JSBoxedDartObject: package:web wrappers are not identity-stable under
// dart2wasm, so an Expando keyed by the wrapper cannot be used.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../core/debug/debug_node.dart';

/// Name of the JS property holding the debug context.
const String ngxContextProperty = '__ngxContext__';

class BrowserDebugNodeAdapter extends DebugNodeAdapter {
  const BrowserDebugNodeAdapter();

  static const BrowserDebugNodeAdapter instance = BrowserDebugNodeAdapter();

  static final JSString _key = ngxContextProperty.toJS;

  @override
  Object? readContext(Object node) {
    if (!isNode(node)) return null;
    // Only this adapter writes [_key], so the value is always a box.
    final v = (node as JSObject).getProperty<JSBoxedDartObject?>(_key);
    return v?.toDart;
  }

  @override
  void writeContext(Object node, Object? context) {
    if (!isNode(node)) return;
    final o = node as JSObject;
    if (context == null) {
      o.delete(_key);
    } else {
      o.setProperty(_key, context.toJSBox);
    }
  }

  @override
  Object? parentNode(Object node) => (node as web.Node).parentNode;

  @override
  List<Object> childNodes(Object node) {
    final list = (node as web.Node).childNodes;
    return [for (var i = 0; i < list.length; i++) list.item(i)!];
  }

  @override
  int nodeType(Object node) => (node as web.Node).nodeType;

  @override
  String nodeName(Object node) => (node as web.Node).nodeName.toLowerCase();

  @override
  String? getAttribute(Object node, String name) {
    final n = node as web.Node;
    if (n.nodeType != 1) return null;
    return (n as web.Element).getAttribute(name);
  }

  @override
  bool isSameNode(Object a, Object b) {
    if (identical(a, b)) return true;
    if (!isNode(a) || !isNode(b)) return false;
    return (a as web.Node).isSameNode(b as web.Node);
  }

  @override
  bool isNode(Object? node) =>
      // ignore: invalid_runtime_check_with_js_interop_types
      node is JSObject && node.instanceOfString('Node');

  @override
  String textContent(Object node) => (node as web.Node).textContent ?? '';
}
