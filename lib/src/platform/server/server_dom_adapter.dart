import '../../core/render/dom_adapter.dart';
import 'dom.dart';

/// [DomAdapter] for the SSR DOM (Angular's `DominoAdapter` counterpart).
class ServerDomAdapter implements DomAdapter {
  ServerDomAdapter(this.document, {this.url, this.userAgent = '', this.cookies = const {}});

  @override
  final SDocument document;
  final Uri? url;
  final String userAgent;
  final Map<String, String> cookies;

  @override
  Object? querySelector(Object root, String selector) => (root as SParentNode).querySelector(selector);

  @override
  List<Object> querySelectorAll(Object root, String selector) => (root as SParentNode).querySelectorAll(selector);

  @override
  Object? getElementById(String id) => document.querySelector('#$id');

  @override
  Object get head => document.head;

  @override
  Object get body => document.body;

  @override
  String getTitle() => document.title;

  @override
  void setTitle(String title) => document.title = title;

  @override
  String? getAttribute(Object element, String name) => (element as SElement).getAttribute(name);

  @override
  String nodeName(Object node) => (node as SNode).nodeName;

  @override
  String? textContent(Object node) => (node as SNode).textContent;

  @override
  void remove(Object node) => (node as SNode).remove();

  @override
  String? getBaseHref() => document.querySelector('base')?.getAttribute('href');

  @override
  String getUserAgent() => userAgent;

  @override
  String? getCookie(String name) => cookies[name];

  /// The [cookies] serialized as a `document.cookie` string.
  @override
  String get cookie => [for (final e in cookies.entries) '${e.key}=${e.value}'].join('; ');
}
