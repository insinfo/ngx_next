// Server renderer: implements Renderer on top of the lightweight SSR DOM.
// Plays the role of Angular's ServerRendererFactory2 (platform-server/src/server_renderer.ts).
import '../../core/debug/debug_node.dart' show DebugNodeAdapter;
import '../../core/render/renderer.dart';
import 'dom.dart';
import 'server_debug_node.dart';

/// DOM properties that reflect to attributes when rendered on the server.
const Map<String, String> _propertyToAttribute = {
  'className': 'class',
  'htmlFor': 'for',
  'id': 'id',
  'title': 'title',
  'href': 'href',
  'src': 'src',
  'alt': 'alt',
  'value': 'value',
  'type': 'type',
  'name': 'name',
  'placeholder': 'placeholder',
  'tabIndex': 'tabindex',
  'role': 'role',
  'lang': 'lang',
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

class ServerRenderer extends Renderer {
  ServerRenderer(this.document);

  /// Node access for the dev-mode debug utilities.
  @override
  DebugNodeAdapter get debugNodeAdapter => ServerDebugNodeAdapter.instance;

  @override
  final SDocument document;

  final Set<String> _registeredStyles = {};

  @override
  Object createElement(String name, [String? namespace]) => SElement(name, namespace);

  @override
  Object createComment(String value) => SComment(value);

  @override
  Object createText(String value) => SText(value);

  @override
  void appendChild(Object parent, Object newChild) => (parent as SParentNode).appendChild(newChild as SNode);

  @override
  void insertBefore(Object parent, Object newChild, Object? refChild) =>
      (parent as SParentNode).insertBefore(newChild as SNode, refChild as SNode?);

  @override
  void removeChild(Object? parent, Object oldChild) => (oldChild as SNode).remove();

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
    (el as SElement).setStyle(_dashCase(style), important ? '$value !important' : value);
  }

  @override
  void removeStyle(Object el, String style, [int flags = 0]) => (el as SElement).removeStyle(_dashCase(style));

  @override
  void setProperty(Object el, String name, Object? value) {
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
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback) => _noop;

  @override
  ElementHandle elementHandle(Object element) => ServerElementHandle(element as SElement, this);

  static void _noop() {}

  @override
  void clearChildren(Object el) => (el as SParentNode).clear();

  @override
  void registerStyles(String componentId, List<String> styles) {
    if (styles.isEmpty || !_registeredStyles.add(componentId)) return;
    final style = SElement('style')
      ..setAttribute('ng-app-id', 'ngx')
      ..appendChild(SText(styles.join('\n')));
    document.head.appendChild(style);
  }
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
  void focus() {}

  @override
  void blur() {}

  @override
  void click() {}

  @override
  void select() {}

  @override
  void scrollIntoView() {}
}
