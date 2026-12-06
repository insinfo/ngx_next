// Browser renderer on top of package:web.
// Port of angular/packages/platform-browser/src/dom/dom_renderer.ts
// (DefaultDomRenderer2), events/dom_events.ts and the KeyEventsPlugin wiring.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../core/render/key_events.dart';
import '../../core/debug/debug_node.dart' show DebugNodeAdapter;
import '../../core/render/renderer.dart';
import 'browser_debug_node.dart';

class DomRenderer extends Renderer {
  DomRenderer([web.Document? document]) : document = document ?? web.document;

  /// Node access for the dev-mode debug utilities.
  @override
  DebugNodeAdapter get debugNodeAdapter => BrowserDebugNodeAdapter.instance;

  @override
  final web.Document document;

  final Set<String> _registeredStyles = {};

  @override
  Object createElement(String name, [String? namespace]) {
    if (namespace != null) {
      return document.createElementNS(namespaceUris[namespace] ?? namespace, name);
    }
    return document.createElement(name);
  }

  @override
  Object createComment(String value) => document.createComment(value);

  @override
  Object createText(String value) => document.createTextNode(value);

  @override
  void appendChild(Object parent, Object newChild) {
    _templateContent(parent as web.Node).appendChild(newChild as web.Node);
  }

  @override
  void insertBefore(Object parent, Object newChild, Object? refChild) {
    _templateContent(parent as web.Node).insertBefore(newChild as web.Node, refChild as web.Node?);
  }

  web.Node _templateContent(web.Node node) {
    if (node.nodeName == 'TEMPLATE') {
      return (node as web.HTMLTemplateElement).content;
    }
    return node;
  }

  @override
  void removeChild(Object? parent, Object oldChild) {
    final node = oldChild as web.Node;
    node.parentNode?.removeChild(node);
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
  Object? parentNode(Object node) => (node as web.Node).parentNode;

  @override
  Object? nextSibling(Object node) => (node as web.Node).nextSibling;

  @override
  void setAttribute(Object el, String name, String value, [String? namespace]) {
    final e = el as web.Element;
    if (namespace != null) {
      final ns = namespaceUris[namespace];
      if (ns != null) {
        e.setAttributeNS(ns, '$namespace:$name', value);
      } else {
        e.setAttribute('$namespace:$name', value);
      }
    } else {
      e.setAttribute(name, value);
    }
  }

  @override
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
  void addClass(Object el, String name) => (el as web.Element).classList.add(name);

  @override
  void removeClass(Object el, String name) => (el as web.Element).classList.remove(name);

  @override
  void setStyle(Object el, String style, String value, [int flags = 0]) {
    final s = (el as web.HTMLElement).style;
    if (flags & (RendererStyleFlags.dashCase | RendererStyleFlags.important) != 0) {
      s.setProperty(style, value, flags & RendererStyleFlags.important != 0 ? 'important' : '');
    } else {
      s.setProperty(style, value);
    }
  }

  @override
  void removeStyle(Object el, String style, [int flags = 0]) {
    (el as web.HTMLElement).style.removeProperty(style);
  }

  @override
  void setProperty(Object el, String name, Object? value) {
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
  void setValue(Object node, String value) => (node as web.Node).nodeValue = value;

  @override
  ElementHandle elementHandle(Object element) => BrowserElementHandle(element as web.Element);

  @override
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback) {
    final web.EventTarget t = switch (target) {
      'window' => web.window,
      'document' => document,
      'body' => document.body!,
      _ => target as web.EventTarget,
    };
    final key = parseKeyEventName(eventName);
    final JSFunction listener;
    final String domEvent;
    if (key != null) {
      domEvent = key.domEventName;
      listener = ((web.Event e) {
        final ev = BrowserDomEvent(e);
        if (matchEventFullKeyCode(ev, key.fullKey)) callback(ev);
      }).toJS;
    } else {
      domEvent = eventName;
      listener = ((web.Event e) => callback(BrowserDomEvent(e))).toJS;
    }
    t.addEventListener(domEvent, listener);
    return () => t.removeEventListener(domEvent, listener);
  }

  @override
  void clearChildren(Object el) => (el as web.Node).textContent = '';

  @override
  void registerStyles(String componentId, List<String> styles) {
    if (styles.isEmpty || !_registeredStyles.add(componentId)) return;
    // Reuse styles emitted by SSR for this component, if present.
    if (document.querySelector('style[ng-style-id="$componentId"]') != null) return;
    final style = document.createElement('style')
      ..setAttribute('ng-style-id', componentId)
      ..textContent = styles.join('\n');
    document.head!.appendChild(style);
  }
}

/// [DomEvent] backed by a `web.Event`.
class BrowserDomEvent implements DomEvent {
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
  void focus() => _call('focus');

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
