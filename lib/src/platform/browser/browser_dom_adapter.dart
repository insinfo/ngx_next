import 'package:web/web.dart' as web;

import '../../core/render/dom_adapter.dart';

/// [DomAdapter] for the browser (Angular's `BrowserDomAdapter`).
class BrowserDomAdapter implements DomAdapter {
  BrowserDomAdapter([web.Document? document]) : document = document ?? web.document;

  @override
  final web.Document document;

  // Document and Element both implement the ParentNode mixin. JS interop
  // extension types erase to JSObject, so viewing either as an Element only
  // affects which static members are visible; the call is the same.
  @override
  Object? querySelector(Object root, String selector) => (root as web.Element).querySelector(selector);

  @override
  List<Object> querySelectorAll(Object root, String selector) {
    final list = (root as web.Element).querySelectorAll(selector);
    return [for (var i = 0; i < list.length; i++) list.item(i)!];
  }

  @override
  Object? getElementById(String id) => document.getElementById(id);

  @override
  Object get head => document.head!;

  @override
  Object get body => document.body!;

  @override
  String getTitle() => document.title;

  @override
  void setTitle(String title) => document.title = title;

  @override
  String? getAttribute(Object element, String name) => (element as web.Element).getAttribute(name);

  @override
  String nodeName(Object node) => (node as web.Node).nodeName;

  @override
  String? textContent(Object node) => (node as web.Node).textContent;

  @override
  void remove(Object node) {
    final n = node as web.Node;
    n.parentNode?.removeChild(n);
  }

  @override
  String? getBaseHref() => document.querySelector('base')?.getAttribute('href');

  @override
  String getUserAgent() => web.window.navigator.userAgent;

  @override
  String? getCookie(String name) {
    for (final c in document.cookie.split(';')) {
      final i = c.indexOf('=');
      final k = (i < 0 ? c : c.substring(0, i)).trim();
      if (k == name) return Uri.decodeComponent(i < 0 ? '' : c.substring(i + 1).trim());
    }
    return null;
  }
}
