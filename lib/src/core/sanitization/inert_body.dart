// Port of angular/packages/core/src/sanitization/inert_body.ts (the
// `InertBodyHelper` contract) plus the DOM helpers the HTML sanitizer uses
// from angular/packages/core/src/util/dom.ts (`getFirstChild`,
// `getNextSibling`, `getNodeName`) and html_sanitizer.ts
// (`getTemplateContent`, `clearInertBodyElement`).
//
// Angular picks the strategy from the global `document` (DOMParser, falling
// back to an inert `<template>` document). ngx_next has no global document,
// so each platform provides its strategy through DI under the
// [InertBodyHelper] token:
// * browser: DOMParser / inert template document over package:web
//   (lib/src/platform/browser/dom_sanitizer_impl.dart);
// * server and any non-browser platform: the pure-Dart WHATWG parser
//   (html5_inert_body.dart, provided by lib/src/platform/server/inert_html.dart).
//
// The helper also exposes the few node accessors the sanitizer needs, so the
// sanitizer runs unchanged over either tree. `N` is the platform node type.

/// DOM node type constants used by the sanitizer (`Node.ELEMENT_NODE`, ...).
abstract final class InertNodeType {
  static const int element = 1;
  static const int text = 3;
}

/// Gets hold of an inert tree of DOM elements containing dirty HTML that
/// needs sanitizing (Angular's `InertBodyHelper`), and reads that tree.
abstract class InertBodyHelper<N extends Object> {
  const InertBodyHelper();

  /// Get an inert DOM element containing DOM created from the dirty HTML
  /// string provided. Returns null if the HTML could not be parsed.
  N? getInertBodyElement(String html);

  /// `element.innerHTML` (the HTML fragment serialization of its children).
  String getInnerHtml(N element);

  /// Angular's `getTemplateContent`: the contents fragment if [node] is an
  /// HTML `<template>` element, null otherwise.
  N? getTemplateContent(N node);

  /// Removes all children of [parent] (`while (p.firstChild) p.firstChild.remove()`).
  void removeAllChildren(N parent);

  /// `node.firstChild`, without clobbering checks (used for the root only,
  /// like Angular's `sanitizeChildren`).
  N? firstChild(N node);

  /// Angular's `getFirstChild`: `node.firstChild`, throwing if the property
  /// is clobbered (in the browser, a form control named `firstChild`).
  N? getFirstChild(N node);

  /// Angular's `getNextSibling`: `node.nextSibling`, throwing if the property
  /// is clobbered.
  N? getNextSibling(N node);

  /// `node.nodeType` (see [InertNodeType]); any non-number value (a
  /// clobbered property) must map to a value that is neither element nor text.
  int nodeType(N node);

  /// Angular's `getNodeName`: `node.nodeName`, or `'FORM'` if clobbered.
  String getNodeName(N node);

  /// `node.nodeValue` of a text node.
  String nodeValue(N node);

  /// `element.attributes.length`.
  int attributeCount(N element);

  /// `element.attributes.item(index).name`.
  String attributeName(N element, int index);

  /// `element.attributes.item(index).value`.
  String attributeValue(N element, int index);

  /// `element.getAttribute(name)`.
  String? getAttribute(N element, String name);

  /// Angular's `clearInertBodyElement`.
  void clearInertBodyElement(N inertBodyElement) {
    removeAllChildren(getTemplateContent(inertBodyElement) ?? inertBodyElement);
  }
}
