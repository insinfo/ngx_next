// Port of angular/packages/common/src/dom_adapter.ts: the document-level
// operations needed by platform services (Title, Meta, TransferState, SEO)
// that are not part of Renderer. Implemented by the browser and server
// platforms.
abstract class DomAdapter {
  Object get document;
  Object? querySelector(Object root, String selector);
  List<Object> querySelectorAll(Object root, String selector);
  Object? getElementById(String id);
  Object get head;
  Object get body;
  String getTitle();
  void setTitle(String title);
  String? getAttribute(Object element, String name);
  String nodeName(Object node);
  String? textContent(Object node);
  void remove(Object node);
  String? getBaseHref();
  String getUserAgent();
  /// The value of the cookie [name] (Angular's `parseCookieValue` over
  /// `document.cookie`), or null.
  String? getCookie(String name);

  /// The raw cookie string of the document (`document.cookie`): `''` when
  /// there are no cookies or the platform has none.
  String get cookie;
}
