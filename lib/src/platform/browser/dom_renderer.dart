// Browser renderer on top of package:web.
// Port of angular/packages/platform-browser/src/dom/dom_renderer.ts
// (DefaultDomRenderer2, NoneEncapsulationDomRenderer,
// EmulatedEncapsulationDomRenderer2, ShadowDomRenderer; the factory part is
// shared with the server in core/render/dom_renderer_factory.dart),
// events/dom_events.ts and the KeyEventsPlugin wiring.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../core/di/injector.dart' show Injector;
import '../../core/render/dom_renderer_factory.dart';
import '../../core/render/key_events.dart';
import '../../core/debug/debug_node.dart' show DebugNodeAdapter;
import '../../core/render/renderer.dart';
import '../../core/view/view.dart' show ngDevModeEnabled;
import '../../core/render/shared_styles_host.dart';
import '../../core/zone/ng_zone.dart' show bindEventListenerToZone;
import '../../core/hydration/dom.dart' show HydrationDom;
import '../../core/hydration/hooks.dart' show HydrationHooks;
import 'browser_hydration_dom.dart';
import 'browser_debug_node.dart';

/// Whether the program is compiled by dart2wasm, where JS strings and DOM
/// calls cost more than with dart2js (each crosses the Wasm boundary).
const bool _isWasm = bool.fromEnvironment('dart.tool.dart2wasm');

/// `'content'` as a JS string, converted once (dart2wasm).
final JSString _contentProperty = 'content'.toJS;

/// The browser renderer of an application: the default renderer and the
/// renderer factory creating the renderers of component views (see
/// [createRenderer]).
class DomRenderer extends Renderer {
  DomRenderer([web.Document? document]) : this._root(document ?? web.document);

  DomRenderer._root(this.document) : _factory = _BrowserRendererFactory(document) {
    _factory.defaultRenderer = this;
  }

  /// A renderer of a component type, sharing the document and the factory
  /// of [base] (the per-type renderers of `DomRendererFactory2`). State
  /// shared by all the renderers of the application belongs in the factory.
  DomRenderer._derived(DomRenderer base)
      : document = base.document,
        _factory = base._factory;

  /// Node access for the dev-mode debug utilities.
  @override
  DebugNodeAdapter get debugNodeAdapter => BrowserDebugNodeAdapter.instance;

  @override
  final web.Document document;

  final _BrowserRendererFactory _factory;

  @override
  Renderer createRenderer(Object? hostElement, RendererType? type) => _factory.createRenderer(hostElement, type);

  @override
  void addStyleHost(Object hostElement) => _factory.addStyleHost(hostElement);

  @override
  void componentReplaced(Object hostElement, String componentId) =>
      _factory.componentReplaced(hostElement, componentId);

  @override
  void attachApplication(Injector injector) => _factory.attach(injector);

  @override
  StyleDom get styleDom => _factory.dom;

  @override
  HydrationDom get hydrationDom => BrowserHydrationDom.instance;

  @override
  HydrationHooks? get hydration => _factory.hydration;

  @override
  set hydration(HydrationHooks? value) => _factory.hydration = value;

  @override
  Object createElement(String name, [String? namespace]) {
    if (namespace != null) {
      return document.createElementNS(namespaceUris[namespace] ?? namespace, name);
    }
    if (_isWasm) return (document as _WasmDocument).createElement(_WasmStrings.of(name));
    return document.createElement(name);
  }

  @override
  Object createComment(String value) => document.createComment(value);

  @override
  Object createText(String value) => document.createTextNode(value);

  @override
  @pragma('dart2js:as:trust')
  void appendChild(Object parent, Object newChild) {
    _templateContent(parent as web.Node).appendChild(newChild as web.Node);
  }

  @override
  @pragma('dart2js:as:trust')
  void insertBefore(Object parent, Object newChild, Object? refChild, [bool isMove = false]) {
    _templateContent(parent as web.Node).insertBefore(newChild as web.Node, refChild as web.Node?);
  }

  /// The node children of [node] go into: its content fragment for a
  /// `<template>` element (Angular's `isTemplateNode`), else [node].
  @pragma('dart2js:prefer-inline')
  @pragma('dart2js:as:trust')
  web.Node _templateContent(web.Node node) {
    // Angular's `isTemplateNode`. A type test such as
    // `isA<HTMLTemplateElement>()` would look the constructor up by name on
    // each call, and fail for nodes of another window.
    if (_isWasm) {
      // dart2wasm converts strings between Dart and JS: `'content' in node`
      // with the property name converted once, then `nodeName` only for
      // the few elements having a `content` property (`<meta>` has one).
      if ((node as JSObject).hasProperty(_contentProperty).toDart && 'TEMPLATE' == node.nodeName) {
        return (node as web.HTMLTemplateElement).content;
      }
      return node;
    }
    // dart2js: the constant receiver makes it compare with `===`. Cheaper
    // than `'content' in node`, which misses through the whole prototype
    // chain of every other element type (16 vs 44 ns per call in Chrome
    // with a mix of element types).
    if ('TEMPLATE' == node.nodeName) return (node as web.HTMLTemplateElement).content;
    return node;
  }

  @override
  @pragma('dart2js:as:trust')
  void removeChild(Object? parent, Object oldChild, [bool requireSynchronousElementRemoval = false]) {
    // Angular's `DefaultDomRenderer2.removeChild`: `oldChild.remove()`, a
    // no-op for detached nodes.
    (oldChild as _ChildNode).remove();
  }

  @override
  Object selectRootElement(Object selectorOrNode, {bool preserveContent = false}) {
    final el = selectorOrNode is String ? document.querySelector(selectorOrNode) : selectorOrNode as web.Element;
    if (el == null) {
      throw StateError('NG05104: The selector "$selectorOrNode" did not match any elements');
    }
    if (!preserveContent) el.textContent = '';
    return el;
  }

  @override
  @pragma('dart2js:as:trust')
  Object? parentNode(Object node) => (node as web.Node).parentNode;

  @override
  String? childNamespace(Object parent) {
    if ((parent as web.Node).nodeType != web.Node.ELEMENT_NODE) return null;
    parent as web.Element;
    final uri = parent.namespaceURI;
    if (uri == namespaceUris['math']) return 'math';
    return uri == namespaceUris['svg'] && parent.localName.toLowerCase() != 'foreignobject' ? 'svg' : null;
  }

  @override
  @pragma('dart2js:as:trust')
  Object? nextSibling(Object node) => (node as web.Node).nextSibling;

  @override
  @pragma('dart2js:as:trust')
  void setAttribute(Object el, String name, String value, [String? namespace]) {
    final e = el as web.Element;
    if (namespace != null) {
      final ns = namespaceUris[namespace];
      if (ns != null) {
        e.setAttributeNS(ns, '$namespace:$name', value);
      } else {
        e.setAttribute('$namespace:$name', value);
      }
    } else if (_isWasm) {
      (e as _WasmElement).setAttribute(_WasmStrings.of(name), _WasmStrings.value(value));
    } else {
      e.setAttribute(name, value);
    }
  }

  @override
  void setTrustedAttribute(Object el, String name, Object value, [String? namespace]) {
    if (!_isTrustedTypeObject(value)) {
      setAttribute(el, name, value.toString(), namespace);
      return;
    }
    final e = el as _TrustedElement;
    final trusted = value as JSAny;
    final ns = namespaceUris[namespace];
    if (ns != null) {
      e.setAttributeNS(ns, '$namespace:$name', trusted);
    } else {
      e.setAttribute(namespace == null ? name : '$namespace:$name', trusted);
    }
  }

  @override
  @pragma('dart2js:as:trust')
  void removeAttribute(Object el, String name, [String? namespace]) {
    final e = el as web.Element;
    if (namespace != null) {
      final ns = namespaceUris[namespace];
      if (ns != null) {
        e.removeAttributeNS(ns, name);
      } else {
        e.removeAttribute('$namespace:$name');
      }
    } else {
      e.removeAttribute(name);
    }
  }

  @override
  @pragma('dart2js:as:trust')
  void addClass(Object el, String name) => _isWasm
      ? ((el as web.Element).classList as _WasmTokenList).add(_WasmStrings.of(name))
      : (el as web.Element).classList.add(name);

  @override
  @pragma('dart2js:as:trust')
  void removeClass(Object el, String name) => _isWasm
      ? ((el as web.Element).classList as _WasmTokenList).remove(_WasmStrings.of(name))
      : (el as web.Element).classList.remove(name);

  @override
  @pragma('dart2js:as:trust')
  void setStyle(Object el, String style, String value, [int flags = 0]) {
    final s = (el as web.HTMLElement).style;
    final isVariable = style.startsWith('--');
    if (isVariable) style = namespaceStyleProperty(style, _factory.cssVarNamespace);
    if (isVariable || flags & (RendererStyleFlags.dashCase | RendererStyleFlags.important) != 0) {
      s.setProperty(style, value, flags & RendererStyleFlags.important != 0 ? 'important' : '');
    } else if (_isWasm) {
      (s as _WasmStyle).setProperty(_WasmStrings.of(style), value.toJS);
    } else {
      s.setProperty(style, value);
    }
  }

  @override
  @pragma('dart2js:as:trust')
  void removeStyle(Object el, String style, [int flags = 0]) {
    final element = el as web.HTMLElement;
    // Without a `style` attribute the element has no inline declaration to
    // remove (CSSOM writes are reflected in the attribute), and
    // removeProperty is not free even then: a binding to an empty value on
    // a new element (half of the cells of a striped table) skips it.
    if (!element.hasAttribute('style')) return;
    if (style.startsWith('--')) style = namespaceStyleProperty(style, _factory.cssVarNamespace);
    if (_isWasm) {
      (element.style as _WasmStyle).removeProperty(_WasmStrings.of(style));
    } else {
      element.style.removeProperty(style);
    }
  }

  @override
  void setProperty(Object el, String name, Object? value) {
    if (ngDevModeEnabled) checkNoSyntheticProp(name, 'property');
    (el as JSObject).setProperty(name.toJS, _toJs(value));
  }

  static JSAny? _toJs(Object? v) {
    if (v == null) return null;
    if (v is String) return v.toJS;
    if (v is bool) return v.toJS;
    if (v is num) return v.toJS;
    if (v is JSAny) return v;
    return v.jsify();
  }

  @override
  @pragma('dart2js:as:trust')
  void setValue(Object node, String value) => (node as web.Node).nodeValue = value;

  @override
  ElementHandle elementHandle(Object element) => BrowserElementHandle(element as web.Element);

  @override
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]) {
    callback = _factory.traceListener(target, eventName, callback);
    final removeFromPlugin = _factory.listenWithPlugin(target, eventName, callback, options);
    if (removeFromPlugin != null) return removeFromPlugin;
    final web.EventTarget t = target is String
        ? switch (target) {
            'window' => web.window,
            'document' => document,
            'body' => document.body!,
            _ => target as web.EventTarget,
          }
        : target as web.EventTarget;
    // Like Zone.js' patched addEventListener: the listener runs in the zone
    // that registered it (the Angular zone, as an event task).
    final zoned = bindEventListenerToZone(callback);
    final key = parseKeyEventName(eventName);
    // The closures are built by separate functions so that they capture
    // final parameters only (no shared context object per listener).
    final jsListener = key == null ? _eventListener(zoned) : _keyEventListener(zoned, key.fullKey);
    final domEvent = key?.domEventName ?? eventName;
    return options == null
        ? _addListener(t, domEvent, jsListener)
        : _addListenerWithOptions(t, domEvent, jsListener, options);
  }

  static JSFunction _eventListener(void Function(DomEvent event) callback) =>
      ((web.Event e) => callback(BrowserDomEvent(e))).toJS;

  static JSFunction _keyEventListener(void Function(DomEvent event) callback, String fullKey) => ((web.Event e) {
        final ev = BrowserDomEvent(e);
        if (matchEventFullKeyCode(ev, fullKey)) callback(ev);
      }).toJS;

  static void Function() _addListener(web.EventTarget target, String domEvent, JSFunction listener) {
    if (_isWasm) return _addWasmListener(target as _WasmEventTarget, _WasmStrings.of(domEvent), listener);
    target.addEventListener(domEvent, listener);
    return () => target.removeEventListener(domEvent, listener);
  }

  static void Function() _addListenerWithOptions(
      web.EventTarget target, String domEvent, JSFunction listener, ListenerOptions options) {
    // Only the options that are set: the default of `passive` depends on the
    // event.
    final jsOptions = web.AddEventListenerOptions();
    if (options.capture case final capture?) jsOptions.capture = capture;
    if (options.once case final once?) jsOptions.once = once;
    if (options.passive case final passive?) jsOptions.passive = passive;
    target.addEventListener(domEvent, listener, jsOptions);
    return () => target.removeEventListener(domEvent, listener, jsOptions);
  }

  static void Function() _addWasmListener(_WasmEventTarget target, JSString domEvent, JSFunction listener) {
    target.addEventListener(domEvent, listener);
    return () => target.removeEventListener(domEvent, listener);
  }

  @override
  @pragma('dart2js:as:trust')
  void clearChildren(Object el) => (el as web.Node).textContent = '';

}

/// [DomRendererFactory] of the browser.
class _BrowserRendererFactory extends DomRendererFactory {
  _BrowserRendererFactory(web.Document document)
      : dom = _BrowserStyleDom(document),
        super(serverMode: false);

  @override
  final _BrowserStyleDom dom;

  @override
  late final DomRenderer defaultRenderer;

  @override
  Renderer createNoneRenderer(ComponentStyles styles) => _NoneEncapsulationDomRenderer(defaultRenderer, styles);

  @override
  Renderer createEmulatedRenderer(ComponentStyles styles, String contentAttr) =>
      _EmulatedEncapsulationDomRenderer(defaultRenderer, styles, contentAttr);

  @override
  Renderer createShadowRenderer(Object hostElement, Object shadowRoot, SharedStylesHost? stylesHost) =>
      _ShadowDomRenderer(defaultRenderer, hostElement as web.Element, shadowRoot as web.ShadowRoot, stylesHost);
}

/// Renderer of a component without encapsulation: releases the
/// component's styles when its view is destroyed (Angular's
/// `NoneEncapsulationDomRenderer`).
class _NoneEncapsulationDomRenderer extends DomRenderer {
  _NoneEncapsulationDomRenderer(super.base, ComponentStyles styles)
      : _styles = styles,
        super._derived();

  final ComponentStyles _styles;

  @override
  void destroy() => _styles.release();
}

/// Renderer of an emulated component: adds the component's
/// `_ngcontent-*` attribute to the elements it creates (Angular's
/// `EmulatedEncapsulationDomRenderer2`).
class _EmulatedEncapsulationDomRenderer extends _NoneEncapsulationDomRenderer {
  _EmulatedEncapsulationDomRenderer(super.base, super.styles, this._contentAttr);

  final String _contentAttr;

  @override
  Object createElement(String name, [String? namespace]) {
    final el = super.createElement(name, namespace);
    (el as web.Element).setAttribute(_contentAttr, '');
    return el;
  }
}

/// Renderer of a shadow DOM component: the children of the host element go
/// into its shadow root (Angular's `ShadowDomRenderer`).
class _ShadowDomRenderer extends DomRenderer {
  _ShadowDomRenderer(super.base, this._hostEl, this._shadowRoot, this._stylesHost) : super._derived();

  final web.Element _hostEl;
  final web.ShadowRoot _shadowRoot;
  final SharedStylesHost? _stylesHost;

  Object _nodeOrShadowRoot(Object node) => node == _hostEl ? _shadowRoot : node;

  @override
  void appendChild(Object parent, Object newChild) => super.appendChild(_nodeOrShadowRoot(parent), newChild);

  @override
  void insertBefore(Object parent, Object newChild, Object? refChild, [bool isMove = false]) =>
      super.insertBefore(_nodeOrShadowRoot(parent), newChild, refChild);

  @override
  void removeChild(Object? parent, Object oldChild, [bool requireSynchronousElementRemoval = false]) => super.removeChild(null, oldChild);

  @override
  Object? parentNode(Object node) {
    final parent = super.parentNode(_nodeOrShadowRoot(node));
    return parent == null ? null : _nodeOrShadowRoot(parent);
  }

  @override
  void destroy() => _stylesHost?.removeHost(_shadowRoot);
}

/// [StyleDom] over the browser DOM.
class _BrowserStyleDom implements StyleDom {
  _BrowserStyleDom(this.document);

  final web.Document document;

  @override
  Object get head => document.head!;

  @override
  Object createElement(String tagName) => document.createElement(tagName);

  @override
  String localName(Object element) => (element as web.Element).localName;

  @override
  String? getAttribute(Object element, String name) => (element as web.Element).getAttribute(name);

  @override
  void setAttribute(Object element, String name, String value) => (element as web.Element).setAttribute(name, value);

  @override
  void removeAttribute(Object element, String name) => (element as web.Element).removeAttribute(name);

  @override
  String textContent(Object node) => (node as web.Node).textContent ?? '';

  @override
  void setTextContent(Object node, String text) => (node as web.Node).textContent = text;

  @override
  void appendChild(Object parent, Object child) => (parent as web.Node).appendChild(child as web.Node);

  @override
  void remove(Object node) {
    final n = node as web.Node;
    n.parentNode?.removeChild(n);
  }

  @override
  Object? parentNode(Object node) => (node as web.Node).parentNode;

  @override
  List<Object> querySelectorAll(Object root, String selector) {
    // Document, Element and ShadowRoot share the ParentNode mixin; viewing
    // the root as an Element only selects the static members.
    final list = (root as web.Element).querySelectorAll(selector);
    return [for (var i = 0; i < list.length; i++) list.item(i)!];
  }

  @override
  Object styleHostOf(Object hostElement) {
    final root = (hostElement as web.Node).getRootNode();
    // Connected to a document: its head. In a shadow root (a document
    // fragment with a host): the shadow root. Disconnected: the document.
    if (root.nodeType == web.Node.DOCUMENT_NODE) return (root as web.Document).head ?? head;
    if (root.nodeType == web.Node.DOCUMENT_FRAGMENT_NODE && (root as JSObject).has('host')) return root;
    return head;
  }

  @override
  Object attachShadow(Object element) => (element as web.Element).attachShadow(web.ShadowRootInit(mode: 'open'));

  @override
  Object? shadowRootOf(Object element) => (element as web.Element).shadowRoot;

  @override
  String? get baseHref {
    // Angular's BrowserDomAdapter.getBaseHref: the path of the `<base>`
    // href resolved against the document.
    final href = document.querySelector('base')?.getAttribute('href');
    if (href == null) return null;
    return Uri.parse(document.baseURI).resolve(href).path;
  }
}

/// [DomEvent] backed by a `web.Event`.
class BrowserDomEvent implements DomEvent, KeyCodeEvent {
  BrowserDomEvent(this.event);
  final web.Event event;

  @override
  Object get native => event;

  @override
  String get type => event.type;

  @override
  DomEventTarget? get target {
    final t = event.target;
    return t == null ? null : BrowserEventTarget(t);
  }

  @override
  DomEventTarget? get currentTarget {
    final t = event.currentTarget;
    return t == null ? null : BrowserEventTarget(t);
  }

  bool get _isKeyboard => event.has('key');

  @override
  String? get key => _isKeyboard ? (event as web.KeyboardEvent).key : null;

  @override
  String? get code => _isKeyboard ? (event as web.KeyboardEvent).code : null;

  @override
  int get keyCode => _isKeyboard ? (event as web.KeyboardEvent).keyCode : 0;

  bool _flag(String name) {
    final v = (event as JSObject).getProperty<JSAny?>(name.toJS);
    return v != null && v.typeofEquals('boolean') && (v as JSBoolean).toDart;
  }

  @override
  bool get altKey => _flag('altKey');
  @override
  bool get ctrlKey => _flag('ctrlKey');
  @override
  bool get metaKey => _flag('metaKey');
  @override
  bool get shiftKey => _flag('shiftKey');

  @override
  num? get clientX => event.has('clientX') ? (event as web.MouseEvent).clientX : null;
  @override
  num? get clientY => event.has('clientY') ? (event as web.MouseEvent).clientY : null;
  @override
  int? get button => event.isA<web.MouseEvent>() ? (event as web.MouseEvent).button : null;

  @override
  void preventDefault() => event.preventDefault();
  @override
  void stopPropagation() => event.stopPropagation();
  @override
  bool get defaultPrevented => event.defaultPrevented;
}

class BrowserEventTarget implements DomEventTarget {
  BrowserEventTarget(this.target);
  final web.EventTarget target;

  @override
  Object get native => target;

  @override
  String get value {
    final v = (target as JSObject).getProperty<JSAny?>('value'.toJS);
    return v != null && v.typeofEquals('string') ? (v as JSString).toDart : '';
  }

  @override
  bool get checked {
    final v = (target as JSObject).getProperty<JSAny?>('checked'.toJS);
    return v != null && v.typeofEquals('boolean') && (v as JSBoolean).toDart;
  }

  @override
  String? getAttribute(String name) {
    final t = target;
    return (t as JSObject).has('getAttribute') ? (t as web.Element).getAttribute(name) : null;
  }

  @override
  List<String>? get selectedOptionValues {
    final t = target as JSObject;
    if (!t.isA<web.HTMLSelectElement>()) return null;
    final select = t as web.HTMLSelectElement;
    final values = <String>[];
    // As SelectMultipleControlValueAccessor: `selectedOptions` when the
    // browser has it, else the selected entries of `options`.
    if (t.has('selectedOptions')) {
      final options = select.selectedOptions;
      for (var i = 0; i < options.length; i++) {
        values.add((options.item(i)! as web.HTMLOptionElement).value);
      }
    } else {
      final options = select.options;
      for (var i = 0; i < options.length; i++) {
        final option = options.item(i)! as web.HTMLOptionElement;
        if (option.selected) values.add(option.value);
      }
    }
    return values;
  }
}

/// [ElementHandle] over a browser element.
class BrowserElementHandle extends BrowserEventTarget implements ElementHandle {
  BrowserElementHandle(this.element) : super(element);
  final web.Element element;

  JSObject get _js => element as JSObject;

  @override
  set value(String value) => _js.setProperty('value'.toJS, value.toJS);

  @override
  set checked(bool value) => _js.setProperty('checked'.toJS, value.toJS);

  @override
  bool get disabled {
    final v = _js.getProperty<JSAny?>('disabled'.toJS);
    return v != null && v.typeofEquals('boolean') && (v as JSBoolean).toDart;
  }

  @override
  set disabled(bool value) => _js.setProperty('disabled'.toJS, value.toJS);

  @override
  String get textContent => element.textContent ?? '';

  @override
  set textContent(String value) => element.textContent = value;

  @override
  String get tagName => element.tagName;

  @override
  String get id => element.id;

  @override
  void setAttribute(String name, String value) => element.setAttribute(name, value);

  @override
  void removeAttribute(String name) => element.removeAttribute(name);

  @override
  bool hasAttribute(String name) => element.hasAttribute(name);

  @override
  void focus({bool preventScroll = false, bool? focusVisible}) {
    if (!preventScroll && focusVisible == null) return _call('focus');
    if (!_js.has('focus')) return;
    final options = JSObject();
    if (preventScroll) options.setProperty('preventScroll'.toJS, true.toJS);
    if (focusVisible != null) options.setProperty('focusVisible'.toJS, focusVisible.toJS);
    _js.callMethod<JSAny?>('focus'.toJS, options);
  }

  @override
  void blur() => _call('blur');

  @override
  void click() => _call('click');

  @override
  void select() => _call('select');

  @override
  void scrollIntoView() => element.scrollIntoView();

  void _call(String method) {
    if (_js.has(method)) _js.callMethod<JSAny?>(method.toJS);
  }
}

/// A node that can be removed from its parent (the DOM `ChildNode` mixin of
/// elements, text and comment nodes, the nodes views are made of).
extension type _ChildNode._(JSObject _) implements JSObject {
  external void remove();
}

/// dart2wasm: the JS strings of the names (tags, attributes, classes,
/// styles, events) and static attribute values the renderer passes to the
/// DOM. Converting a Dart string to JS copies it character by character
/// across the Wasm boundary, a large share of creating nodes; these strings
/// are the literals of the templates, a small set, so their conversions are
/// kept. Each cache is bounded: the values of `[attr.x]` bindings go
/// through the same calls and must not grow it without limit (past the
/// bound, strings are converted on each call as before).
abstract final class _WasmStrings {
  static const int _limit = 1024;
  static final Map<String, JSString> _names = {};
  static final Map<String, JSString> _values = {};

  static JSString of(String name) => _lookup(_names, name);

  static JSString value(String value) => _lookup(_values, value);

  static JSString _lookup(Map<String, JSString> cache, String s) {
    final cached = cache[s];
    if (cached != null) return cached;
    final js = s.toJS;
    if (cache.length < _limit) cache[s] = js;
    return js;
  }
}

/// Whether [value] is an object of Trusted Types, which are strings in the
/// browsers without them.
bool _isTrustedTypeObject(Object value) {
  if (value is num || value is bool) return false;
  // With dart2wasm, a Dart object is not a JS value.
  // ignore: invalid_runtime_check_with_js_interop_types
  if (value is! JSAny || !(web.window as JSObject).has('trustedTypes')) return false;
  final types = web.window.trustedTypes;
  return types.isHTML(value) || types.isScriptURL(value) || types.isScript(value);
}

/// The methods of an element that take objects of Trusted Types.
extension type _TrustedElement._(JSObject _) implements JSObject {
  external void setAttribute(String name, JSAny value);
  external void setAttributeNS(String namespace, String name, JSAny value);
}

// dart2wasm views of DOM APIs taking already converted strings (see
// [_WasmStrings]).

extension type _WasmDocument._(JSObject _) implements JSObject {
  external web.Element createElement(JSString localName);
}

extension type _WasmElement._(JSObject _) implements JSObject {
  external void setAttribute(JSString name, JSString value);
}

extension type _WasmTokenList._(JSObject _) implements JSObject {
  external void add(JSString token);
  external void remove(JSString token);
}

extension type _WasmStyle._(JSObject _) implements JSObject {
  external void setProperty(JSString property, JSString value);
  external void removeProperty(JSString property);
}

extension type _WasmEventTarget._(JSObject _) implements JSObject {
  external void addEventListener(JSString type, JSFunction listener);
  external void removeEventListener(JSString type, JSFunction listener);
}
