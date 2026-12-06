// [AnimationDom] over the browser DOM (package:web).
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'animation_dom.dart';

const AnimationDom platformAnimationDom = WebAnimationDom();

class WebAnimationDom extends AnimationDom {
  const WebAnimationDom();

  @override
  bool isElementNode(Object? node) {
    if (node is! JSObject) return false;
    final type = node.getProperty<JSAny?>('nodeType'.toJS);
    return type != null && type.typeofEquals('number') && (type as JSNumber).toDartInt == 1;
  }

  @override
  Object? parentNode(Object node) {
    final n = node as web.Node;
    // Consider the host to support shadow DOM.
    return n.parentNode ?? (node as JSObject).getProperty<JSObject?>('host'.toJS);
  }

  @override
  bool isDocumentElement(Object node) {
    final doc = (node as web.Node).ownerDocument;
    return doc != null && (doc.documentElement as JSAny?).strictEquals(node as JSAny).toDart;
  }

  @override
  Object? bodyOf(Object document) => (document as web.Document).body;

  @override
  List<Object> querySelectorAll(Object element, String selector) {
    final list = (element as web.Element).querySelectorAll(selector);
    return [for (var i = 0; i < list.length; i++) list.item(i)!];
  }

  @override
  Object? querySelector(Object element, String selector) => (element as web.Element).querySelector(selector);

  @override
  int childElementCount(Object element) => (element as web.Element).childElementCount;

  web.DOMTokenList? _classList(Object element) =>
      (element as JSObject).getProperty<web.DOMTokenList?>('classList'.toJS);

  @override
  bool hasClass(Object element, String className) => _classList(element)?.contains(className) ?? false;

  @override
  void addClass(Object element, String className) => _classList(element)?.add(className);

  @override
  void removeClass(Object element, String className) => _classList(element)?.remove(className);

  JSObject? _style(Object element) => (element as JSObject).getProperty<JSObject?>('style'.toJS);

  @override
  String getStyle(Object element, String camelProp) {
    final v = _style(element)?.getProperty<JSAny?>(camelProp.toJS);
    return v != null && v.typeofEquals('string') ? (v as JSString).toDart : '';
  }

  @override
  void setStyle(Object element, String camelProp, String value) =>
      _style(element)?.setProperty(camelProp.toJS, value.toJS);

  @override
  String computeStyle(Object element, String prop) {
    final style = web.window.getComputedStyle(element as web.Element) as JSObject;
    final v = style.getProperty<JSAny?>(prop.toJS);
    return v != null && v.typeofEquals('string') ? (v as JSString).toDart : '';
  }

  static JSObject? _cachedBodyStyle;
  static bool _isWebkit = false;
  static bool _checkedBody = false;

  @override
  bool validateStyleProperty(String prop) {
    if (!_checkedBody) {
      _checkedBody = true;
      _cachedBodyStyle = web.document.body?.style as JSObject?;
      _isWebkit = _cachedBodyStyle?.has('WebkitAppearance') ?? false;
    }
    final style = _cachedBodyStyle;
    var result = true;
    // Webkit is the only real popular vendor prefix nowadays.
    final vendorPrefixed = prop.length > 5 && prop.substring(1, 6) == 'ebkit';
    if (style != null && !vendorPrefixed) {
      result = style.has(prop);
      if (!result && _isWebkit && prop.isNotEmpty) {
        result = style.has('Webkit${prop[0].toUpperCase()}${prop.substring(1)}');
      }
    }
    return result;
  }

  @override
  Object? getData(Object node, String key) {
    final v = (node as JSObject).getProperty<JSAny?>('__ngx_$key'.toJS);
    return v == null ? null : (v as JSBoxedDartObject).toDart;
  }

  @override
  void setData(Object node, String key, Object? value) {
    final o = node as JSObject;
    if (value == null) {
      o.delete('__ngx_$key'.toJS);
    } else {
      o.setProperty('__ngx_$key'.toJS, value.toJSBox);
    }
  }

  @override
  bool isSameNode(Object? a, Object? b) =>
      identical(a, b) || (a is JSAny && b is JSAny && a.strictEquals(b).toDart);
}
