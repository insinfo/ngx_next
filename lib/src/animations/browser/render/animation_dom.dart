// Platform node operations of the animation engine.
//
// Angular's animation engine (packages/animations/browser) reads and writes
// DOM nodes directly: `element.classList`, `element.style[prop]`,
// `node.nodeType`, `querySelectorAll`, `getComputedStyle` and expando
// properties (`element[REMOVAL_FLAG]`). In ngx nodes are opaque objects
// (`web.Node` in the browser, `SNode` of the server DOM), so these accesses go
// through an [AnimationDom], which drivers expose as [AnimationDriver.dom].
//
// The default for the current platform is selected by conditional import:
// the browser DOM under `dart:js_interop`, the server DOM elsewhere.
import 'animation_dom_vm.dart' if (dart.library.js_interop) 'animation_dom_web.dart' as impl;

/// Node operations used by the animation engine and drivers.
abstract class AnimationDom {
  const AnimationDom();

  /// The default for the current platform: the browser DOM in the browser,
  /// the server DOM (`package:ngx_next/server.dart`) elsewhere.
  static AnimationDom get platform => impl.platformAnimationDom;

  /// `node.nodeType === 1`.
  bool isElementNode(Object? node);

  /// `node.parentNode || node.host`: the parent node, or the host of a
  /// shadow root (null when there is none).
  Object? parentNode(Object node);

  /// Whether [node] is the document element (`<html>`), where Angular's
  /// `getParentElement` stops.
  bool isDocumentElement(Object node);

  /// `document.body` of [document].
  Object? bodyOf(Object document);

  /// `element.querySelectorAll(selector)`, in document order.
  List<Object> querySelectorAll(Object element, String selector);

  /// `element.querySelector(selector)`.
  Object? querySelector(Object element, String selector);

  /// `element.childElementCount`.
  int childElementCount(Object element);

  /// `element.classList.contains(className)` (false for nodes without a
  /// class list).
  bool hasClass(Object element, String className);

  /// `element.classList?.add(className)`.
  void addClass(Object element, String className);

  /// `element.classList?.remove(className)`.
  void removeClass(Object element, String className);

  /// `element.style[camelProp]` (an empty string when not set).
  String getStyle(Object element, String camelProp);

  /// `element.style[camelProp] = value`; an empty [value] removes the
  /// inline style.
  void setStyle(Object element, String camelProp, String value);

  /// `window.getComputedStyle(element)[prop]`.
  String computeStyle(Object element, String prop);

  /// Whether [prop] (camelCase) is a CSS property supported by the platform
  /// (Angular: `prop in document.body.style`, with the `Webkit` fallback).
  bool validateStyleProperty(String prop);

  /// Reads the value stored on [node] under [key] (Angular's expando
  /// properties such as `element[REMOVAL_FLAG]`).
  Object? getData(Object node, String key);

  /// Stores [value] on [node] under [key]; null removes it.
  void setData(Object node, String key, Object? value);

  /// Whether [a] and [b] are the same platform node. The same DOM node may
  /// be reached through different Dart wrappers (dart2wasm).
  bool isSameNode(Object? a, Object? b) => identical(a, b) || a == b;
}
