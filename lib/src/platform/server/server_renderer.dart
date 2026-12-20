// Server renderer: implements Renderer on top of the lightweight SSR DOM.
// Plays the role of Angular's DomRendererFactory2 over Domino in
// platform-server; the renderer factory (view encapsulation, component
// styles) is shared with the browser (core/render/dom_renderer_factory.dart).
import '../../core/debug/debug_node.dart' show DebugNodeAdapter;
import '../../core/di/injector.dart' show Injector;
import '../../core/render/dom_renderer_factory.dart';
import '../../core/render/renderer.dart';
import '../../core/view/view.dart' show ngDevModeEnabled;
import '../../core/render/shared_styles_host.dart';
import '../../core/hydration/dom.dart' show HydrationDom;
import '../../core/hydration/hooks.dart' show HydrationHooks;
import 'dom.dart';
import 'server_hydration_dom.dart';
import 'server_debug_node.dart';

/// DOM properties that reflect to attributes when rendered on the server.
const Map<String, String> _propertyToAttribute = {
  'className': 'class',
  'htmlFor': 'for',
  'id': 'id',
  'title': 'title',
  'href': 'href',
  'src': 'src',
  'srcdoc': 'srcdoc',
  'alt': 'alt',
  'value': 'value',
  'type': 'type',
  'name': 'name',
  'placeholder': 'placeholder',
  'tabIndex': 'tabindex',
  'role': 'role',
  'lang': 'lang',
  'dir': 'dir',
  'accessKey': 'accesskey',
  'rel': 'rel',
  'target': 'target',
  'width': 'width',
  'height': 'height',
  'colSpan': 'colspan',
  'rowSpan': 'rowspan',
  'action': 'action',
  'method': 'method',
  'content': 'content',
};

const Set<String> _booleanProperties = {
  'checked', 'disabled', 'selected', 'readOnly', 'required', 'hidden', //
  'multiple', 'autofocus', 'open', 'novalidate', 'noValidate',
};

/// The renderer of an application over the SSR DOM: the default renderer
/// and the renderer factory creating the renderers of component views (see
/// [createRenderer]).
///
/// Used by the server platform, and with the browser platform id in tests
/// (browser semantics over the SSR DOM: shadow roots are then attached and
/// serialized as declarative shadow roots).
class ServerRenderer extends Renderer {
  ServerRenderer(this.document) : _factory = _ServerRendererFactory(document) {
    _factory.defaultRenderer = this;
  }

  /// A renderer of a component type, sharing the document and the factory
  /// of [base]. State shared by all the renderers of the application
  /// belongs in the factory.
  ServerRenderer._derived(ServerRenderer base)
      : document = base.document,
        _factory = base._factory;

  /// Node access for the dev-mode debug utilities.
  @override
  DebugNodeAdapter get debugNodeAdapter => ServerDebugNodeAdapter.instance;

  @override
  final SDocument document;

  final _ServerRendererFactory _factory;

  @override
  Renderer createRenderer(Object? hostElement, RendererType? type) => _factory.createRenderer(hostElement, type);

  @override
  void addStyleHost(Object hostElement) => _factory.addStyleHost(hostElement);

  @override
  void componentReplaced(Object hostElement, String componentId) =>
      _factory.componentReplaced(hostElement, componentId);

  @override
  void attachApplication(Injector injector) => _factory.attach(injector);

  /// See [DomRendererFactory.listenWithPlugin] (used by the test renderer).
  void Function()? listenWithPlugin(Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]) =>
      _factory.listenWithPlugin(target, eventName, callback, options);

  /// See [DomRendererFactory.traceListener] (used by the test renderer).
  void Function(DomEvent event) traceListener(Object target, String eventName, void Function(DomEvent event) callback) =>
      _factory.traceListener(target, eventName, callback);

  @override
  StyleDom get styleDom => _factory.dom;

  @override
  HydrationDom get hydrationDom => ServerHydrationDom.instance;

  @override
  HydrationHooks? get hydration => _factory.hydration;

  @override
  set hydration(HydrationHooks? value) => _factory.hydration = value;

  @override
  Object createElement(String name, [String? namespace]) => SElement(name, namespace);

  @override
  Object createComment(String value) => SComment(value);

  @override
  Object createText(String value) => SText(value);

  @override
  void appendChild(Object parent, Object newChild) => (parent as SParentNode).appendChild(newChild as SNode);

  @override
  void insertBefore(Object parent, Object newChild, Object? refChild, [bool isMove = false]) =>
      (parent as SParentNode).insertBefore(newChild as SNode, refChild as SNode?);

  @override
  void removeChild(Object? parent, Object oldChild, [bool requireSynchronousElementRemoval = false]) => (oldChild as SNode).remove();

  @override
  Object selectRootElement(Object selectorOrNode, {bool preserveContent = false}) {
    final el = selectorOrNode is SElement
        ? selectorOrNode
        : document.querySelector(selectorOrNode as String);
    if (el == null) throw StateError('NG05104: The selector "$selectorOrNode" did not match any elements');
    if (!preserveContent) el.clear();
    return el;
  }

  @override
  Object? parentNode(Object node) => (node as SNode).parent;

  @override
  String? childNamespace(Object parent) => switch (parent) {
        SElement(namespace: 'math') => 'math',
        SElement(namespace: 'svg', :final tagName) when tagName.toLowerCase() != 'foreignobject' => 'svg',
        _ => null,
      };

  @override
  Object? nextSibling(Object node) => (node as SNode).nextSibling;

  @override
  void setAttribute(Object el, String name, String value, [String? namespace]) {
    final prefix = namespace == null ? null : _nsPrefix(namespace);
    (el as SElement).setAttribute(prefix == null ? name : '$prefix:$name', value);
  }

  @override
  void removeAttribute(Object el, String name, [String? namespace]) {
    final prefix = namespace == null ? null : _nsPrefix(namespace);
    (el as SElement).removeAttribute(prefix == null ? name : '$prefix:$name');
  }

  String? _nsPrefix(String ns) {
    for (final e in namespaceUris.entries) {
      if (e.value == ns || e.key == ns) return e.key;
    }
    return ns;
  }

  @override
  void addClass(Object el, String name) => (el as SElement).addClass(name);

  @override
  void removeClass(Object el, String name) => (el as SElement).removeClass(name);

  @override
  void setStyle(Object el, String style, String value, [int flags = 0]) {
    final important = flags & RendererStyleFlags.important != 0;
    if (style.startsWith('--')) style = namespaceStyleProperty(style, _factory.cssVarNamespace);
    (el as SElement).setStyle(_dashCase(style), important ? '$value !important' : value);
  }

  @override
  void removeStyle(Object el, String style, [int flags = 0]) {
    if (style.startsWith('--')) style = namespaceStyleProperty(style, _factory.cssVarNamespace);
    (el as SElement).removeStyle(_dashCase(style));
  }

  @override
  void setProperty(Object el, String name, Object? value) {
    if (ngDevModeEnabled) checkNoSyntheticProp(name, 'property');
    final e = el as SElement;
    switch (name) {
      case 'innerHTML':
        e.clear();
        e.innerHtml = value?.toString();
        return;
      case 'textContent':
      case 'innerText':
        e
          ..innerHtml = null
          ..clear()
          ..appendChild(SText(value?.toString() ?? ''));
        return;
    }
    if (_booleanProperties.contains(name)) {
      final attr = name.toLowerCase();
      if (value == true) {
        e.setAttribute(attr, '');
      } else {
        e.removeAttribute(attr);
      }
      return;
    }
    final attr = _propertyToAttribute[name];
    if (attr != null) {
      if (value == null) {
        e.removeAttribute(attr);
      } else {
        e.setAttribute(attr, value.toString());
      }
      return;
    }
    e.properties[name] = value;
  }

  @override
  void setValue(Object node, String value) {
    if (node is SText) {
      node.data = value;
    } else if (node is SComment) {
      node.data = value;
    }
  }

  @override
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]) => _noop;

  @override
  ElementHandle elementHandle(Object element) => ServerElementHandle(element as SElement, this);

  static void _noop() {}

  @override
  void clearChildren(Object el) => (el as SParentNode).clear();

}

/// [DomRendererFactory] of the SSR DOM. Without an application, it renders
/// in server mode.
class _ServerRendererFactory extends DomRendererFactory {
  _ServerRendererFactory(SDocument document)
      : dom = _ServerStyleDom(document),
        super(serverMode: true);

  @override
  final _ServerStyleDom dom;

  @override
  late final ServerRenderer defaultRenderer;

  @override
  Renderer createNoneRenderer(ComponentStyles styles) => _NoneEncapsulationServerRenderer(defaultRenderer, styles);

  @override
  Renderer createEmulatedRenderer(ComponentStyles styles, String contentAttr) =>
      _EmulatedEncapsulationServerRenderer(defaultRenderer, styles, contentAttr);

  @override
  Renderer createShadowRenderer(Object hostElement, Object shadowRoot, SharedStylesHost? stylesHost) =>
      _ShadowDomServerRenderer(defaultRenderer, hostElement as SElement, shadowRoot as SShadowRoot, stylesHost);
}

/// Renderer of a component without encapsulation: releases the
/// component's styles when its view is destroyed.
class _NoneEncapsulationServerRenderer extends ServerRenderer {
  _NoneEncapsulationServerRenderer(super.base, ComponentStyles styles)
      : _styles = styles,
        super._derived();

  final ComponentStyles _styles;

  @override
  void destroy() => _styles.release();
}

/// Renderer of an emulated component: adds the component's `_ngcontent-*`
/// attribute to the elements it creates.
class _EmulatedEncapsulationServerRenderer extends _NoneEncapsulationServerRenderer {
  _EmulatedEncapsulationServerRenderer(super.base, super.styles, this._contentAttr);

  final String _contentAttr;

  @override
  Object createElement(String name, [String? namespace]) {
    final el = super.createElement(name, namespace);
    (el as SElement).setAttribute(_contentAttr, '');
    return el;
  }
}

/// Renderer of a shadow DOM component (browser platform over the SSR DOM):
/// the children of the host element go into its shadow root.
class _ShadowDomServerRenderer extends ServerRenderer {
  _ShadowDomServerRenderer(super.base, this._hostEl, this._shadowRoot, this._stylesHost) : super._derived();

  final SElement _hostEl;
  final SShadowRoot _shadowRoot;
  final SharedStylesHost? _stylesHost;

  Object _nodeOrShadowRoot(Object node) => identical(node, _hostEl) ? _shadowRoot : node;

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

/// [StyleDom] over the SSR DOM.
class _ServerStyleDom implements StyleDom {
  _ServerStyleDom(this.document);

  final SDocument document;

  @override
  Object get head => document.head;

  @override
  Object createElement(String tagName) => SElement(tagName);

  @override
  String localName(Object element) => (element as SElement).tagName.toLowerCase();

  @override
  String? getAttribute(Object element, String name) => (element as SElement).getAttribute(name);

  @override
  void setAttribute(Object element, String name, String value) => (element as SElement).setAttribute(name, value);

  @override
  void removeAttribute(Object element, String name) => (element as SElement).removeAttribute(name);

  @override
  String textContent(Object node) => (node as SNode).textContent;

  @override
  void setTextContent(Object node, String text) => (node as SParentNode)
    ..clear()
    ..appendChild(SText(text));

  @override
  void appendChild(Object parent, Object child) => (parent as SParentNode).appendChild(child as SNode);

  @override
  void remove(Object node) => (node as SNode).remove();

  @override
  Object? parentNode(Object node) => (node as SNode).parent;

  @override
  List<Object> querySelectorAll(Object root, String selector) => (root as SParentNode).querySelectorAll(selector);

  @override
  Object styleHostOf(Object hostElement) {
    SNode root = hostElement as SNode;
    for (var p = root.parent; p != null; p = p.parent) {
      root = p;
    }
    if (root is SDocument) return root.head;
    if (root is SShadowRoot) return root;
    // Disconnected element: the document.
    return document.head;
  }

  @override
  Object attachShadow(Object element) => (element as SElement).attachShadow();

  @override
  Object? shadowRootOf(Object element) => (element as SElement).shadowRoot;

  @override
  String? get baseHref => document.querySelector('base')?.getAttribute('href') ?? '';
}

String _dashCase(String s) {
  if (s.startsWith('--')) return s;
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (c >= 0x41 && c <= 0x5A) {
      b
        ..write('-')
        ..writeCharCode(c + 32);
    } else {
      b.writeCharCode(c);
    }
  }
  return b.toString();
}

/// [ElementHandle] over a server DOM element. Interaction methods (focus,
/// click...) are no-ops on the server, as in Angular's server DOM (Domino).
class ServerElementHandle implements ElementHandle {
  ServerElementHandle(this.element, this._renderer);
  final SElement element;
  final ServerRenderer _renderer;

  @override
  Object get native => element;

  @override
  String get value {
    final v = element.properties['value'];
    if (v != null) return v.toString();
    return element.getAttribute('value') ?? '';
  }

  @override
  set value(String value) => _renderer.setProperty(element, 'value', value);

  @override
  bool get checked {
    final v = element.properties['checked'];
    if (v is bool) return v;
    return element.getAttribute('checked') != null;
  }

  @override
  set checked(bool value) => _renderer.setProperty(element, 'checked', value);

  @override
  bool get disabled => element.getAttribute('disabled') != null;

  @override
  set disabled(bool value) => _renderer.setProperty(element, 'disabled', value);

  @override
  String get textContent => element.textContent;

  @override
  set textContent(String value) => _renderer.setProperty(element, 'textContent', value);

  @override
  String get tagName => element.tagName.toUpperCase();

  @override
  String get id => element.getAttribute('id') ?? '';

  @override
  String? getAttribute(String name) => element.getAttribute(name);

  @override
  List<String>? get selectedOptionValues {
    if (element.tagName.toLowerCase() != 'select') return null;
    final values = <String>[];
    _collectSelectedOptions(element, values);
    return values;
  }

  static void _collectSelectedOptions(SParentNode parent, List<String> values) {
    for (final child in parent.children) {
      if (child is! SElement) continue;
      if (child.tagName.toLowerCase() == 'option') {
        final selected = child.properties['selected'];
        if (selected is bool ? selected : child.hasAttribute('selected')) values.add(_optionValue(child));
      } else {
        _collectSelectedOptions(child, values);
      }
    }
  }

  /// `HTMLOptionElement.value`: the `value` property or attribute, else the
  /// text with whitespace stripped and collapsed.
  static String _optionValue(SElement option) {
    final property = option.properties['value'];
    if (property != null) return property.toString();
    final attribute = option.getAttribute('value');
    if (attribute != null) return attribute;
    return option.textContent.trim().split(RegExp(r'[ \t\n\f\r]+')).join(' ');
  }

  @override
  void setAttribute(String name, String value) => element.setAttribute(name, value);

  @override
  void removeAttribute(String name) => element.removeAttribute(name);

  @override
  bool hasAttribute(String name) => element.getAttribute(name) != null;

  @override
  void focus({bool preventScroll = false, bool? focusVisible}) {}

  @override
  void blur() {}

  @override
  void click() {}

  @override
  void select() {}

  @override
  void scrollIntoView() {}
}
