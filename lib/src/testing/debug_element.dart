// Port of angular/packages/core/src/debug/debug_node.ts (DebugNode,
// DebugElement, getDebugNode) and platform-browser/src/dom/debug/by.ts (By),
// over the dev-mode discovery utilities of ngx (core/debug) and the node
// access of the test platform's renderer.
//
// Queries walk the rendered DOM in document order. Angular walks its logical
// view tree (TNodes), which visits the same nodes for rendered templates;
// nodes rendered outside of the DOM tree of the queried element (e.g. into
// an overlay container) are found by neither.
import '../core/debug/debug_registry.dart' show debugContextOf, debugTokenOfInstance;
import '../core/debug/discovery_utils.dart' as discovery;
import '../core/di/injector.dart';
import '../core/render/renderer.dart' show DomEvent;
import '../core/render/key_events.dart' show parseKeyEventName;
import 'test_platform.dart';

TestComponentRenderer? _activeRenderer;

/// The renderer of the current test module, used for node access by the
/// debug elements (set by TestBed).
TestComponentRenderer get activeTestRenderer {
  final r = _activeRenderer;
  if (r == null) {
    throw StateError('No test renderer: create a component with TestBed (or call TestBed.inject) first.');
  }
  return r;
}

set activeTestRenderer(TestComponentRenderer? renderer) => _activeRenderer = renderer;

/// A function that selects debug nodes (Angular's `Predicate`).
typedef DebugPredicate<T> = bool Function(T node);

/// A listener of a debug element (Angular's `DebugEventListener`).
class DebugEventListener {
  DebugEventListener(this.name, this.callback);

  /// The event name (`click`, `keyup.enter`, ...).
  final String name;

  /// The listener: calling it runs the template handler.
  final Function callback;
}

/// Returns the debug node of [nativeNode] (Angular's `getDebugNode`): a
/// [DebugElement] for elements, a [DebugNode] otherwise.
DebugNode? getDebugNode(Object? nativeNode) {
  if (nativeNode == null) return null;
  final r = activeTestRenderer;
  return r.nodeTypeOf(nativeNode) == 1 ? DebugElement(nativeNode) : DebugNode(nativeNode);
}

/// Maps debug elements to their native elements (Angular's
/// `asNativeElements`).
List<Object> asNativeElements(List<DebugElement> debugEls) => [for (final e in debugEls) e.nativeNode];

/// A node rendered by the application, with access to its injector,
/// component and listeners (Angular's `DebugNode`).
class DebugNode {
  DebugNode(this.nativeNode);

  /// The platform node (`web.Node` in the browser, `SNode` on the server).
  final Object nativeNode;

  TestComponentRenderer get _renderer => activeTestRenderer;

  /// The parent element, or null.
  DebugElement? get parent {
    final p = _renderer.parentOf(nativeNode);
    return p == null || _renderer.nodeTypeOf(p) != 1 ? null : DebugElement(p);
  }

  /// The element injector of the node (or the closest one).
  Injector get injector => discovery.getInjector(nativeNode);

  /// The component hosted by this node, or the component whose template
  /// contains it.
  Object? get componentInstance => discovery.getComponent(nativeNode) ?? discovery.getOwningComponent(nativeNode);

  /// The component hosted by this node, or the context of the view the node
  /// belongs to (the component, or an embedded view's context).
  Object? get context => discovery.getComponent(nativeNode) ?? discovery.getContext(nativeNode);

  /// The DOM listeners bound by templates and host bindings.
  List<DebugEventListener> get listeners => [
        for (final l in discovery.getListeners(nativeNode))
          if (l.type == 'dom') DebugEventListener(l.name, l.callback),
      ];

  /// The template reference variables declared on this node.
  ///
  /// TODO(testing): references (`#ref`) are compiled to fields of the
  /// generated views and not recorded for debugging; Angular reads them from
  /// the LView. Needs dev-mode emission of local refs by the compiler.
  Map<String, Object?> get references =>
      throw UnimplementedError('DebugNode.references is not supported yet: the compiler does not record '
          'template reference variables for debugging.');

  /// The DI tokens of this node (Angular's `providerTokens`): the tokens of
  /// the providers declared by its directives, then the component type and
  /// the directive types.
  List<Object> get providerTokens {
    final injector = debugContextOf(nativeNode)?.injector;
    if (injector == null) return const [];
    final component = injector.componentRef;
    final tokens = <Object>[...injector.debugProviderTokens, if (component != null) component.def.type];
    for (final d in injector.debugDirectiveInstances) {
      if (d == null || identical(d, component?.instance)) continue;
      final token = debugTokenOfInstance(d);
      if (token != null) tokens.add(token);
    }
    return tokens;
  }

  @override
  bool operator ==(Object other) => other is DebugNode && other.nativeNode == nativeNode;

  @override
  int get hashCode => nativeNode.hashCode;
}

/// An element rendered by the application (Angular's `DebugElement`).
class DebugElement extends DebugNode {
  DebugElement(super.nativeNode);

  /// The platform element.
  Object get nativeElement => nativeNode;

  /// The lower-case tag name.
  String get name => _renderer.nodeNameOf(nativeNode);

  /// The DOM properties of the element: the properties reflected by its
  /// attributes and the values written by property bindings.
  Map<String, Object?> get properties {
    final attrs = _renderer.attributesOf(nativeNode);
    final result = <String, Object?>{};
    attrs.forEach((name, value) {
      final property = _reflectedProperties[name];
      if (property != null) result[property] = value;
    });
    result.addAll(_renderer.boundPropertiesOf(nativeNode));
    return result;
  }

  /// The attributes of the element.
  Map<String, String?> get attributes => _renderer.attributesOf(nativeNode);

  /// The inline styles of the element, by dash-case property name.
  Map<String, String?> get styles {
    final style = _renderer.attributesOf(nativeNode)['style'];
    final result = <String, String?>{};
    if (style == null) return result;
    for (final decl in style.split(';')) {
      final i = decl.indexOf(':');
      if (i > 0) result[decl.substring(0, i).trim()] = decl.substring(i + 1).trim();
    }
    return result;
  }

  /// The classes of the element.
  Map<String, bool> get classes {
    final className = _renderer.attributesOf(nativeNode)['class'] ?? '';
    return {
      for (final c in className.split(' '))
        if (c.isNotEmpty) c: true,
    };
  }

  /// The child nodes (elements, text and comments).
  List<DebugNode> get childNodes => [for (final n in _renderer.childNodesOf(nativeNode)) getDebugNode(n)!];

  /// The child elements.
  List<DebugElement> get children => [
        for (final n in _renderer.childNodesOf(nativeNode))
          if (_renderer.nodeTypeOf(n) == 1) DebugElement(n),
      ];

  /// The first descendant element matching [predicate], or null.
  DebugElement? query(DebugPredicate<DebugElement> predicate) {
    DebugElement? found;
    _walk(nativeNode, (n) {
      if (_renderer.nodeTypeOf(n) != 1) return false;
      final e = DebugElement(n);
      if (predicate(e)) {
        found = e;
        return true;
      }
      return false;
    });
    return found;
  }

  /// The descendant elements matching [predicate], in document order.
  List<DebugElement> queryAll(DebugPredicate<DebugElement> predicate) {
    final matches = <DebugElement>[];
    _walk(nativeNode, (n) {
      if (_renderer.nodeTypeOf(n) == 1) {
        final e = DebugElement(n);
        if (predicate(e)) matches.add(e);
      }
      return false;
    });
    return matches;
  }

  /// The descendant nodes (text and comments included) matching
  /// [predicate], in document order.
  List<DebugNode> queryAllNodes(DebugPredicate<DebugNode> predicate) {
    final matches = <DebugNode>[];
    _walk(nativeNode, (n) {
      final node = getDebugNode(n)!;
      if (predicate(node)) matches.add(node);
      return false;
    });
    return matches;
  }

  /// Visits the descendants of [node] in document order until [visit]
  /// returns true.
  bool _walk(Object node, bool Function(Object node) visit) {
    for (final child in _renderer.childNodesOf(node)) {
      if (visit(child)) return true;
      if (_walk(child, visit)) return true;
    }
    return false;
  }

  /// Calls the DOM listeners of the element bound to [eventName] with
  /// [eventObj] (Angular's `triggerEventHandler`). Without [eventObj], an
  /// event of the platform is created.
  void triggerEventHandler(String eventName, [Object? eventObj]) {
    Object? event = eventObj;
    for (final listener in listeners) {
      if (listener.name != eventName) continue;
      event ??= _createEvent(eventName);
      Function.apply(listener.callback, [event]);
    }
  }

  DomEvent _createEvent(String eventName) {
    final key = parseKeyEventName(eventName);
    return _renderer.createEvent(key?.domEventName ?? eventName, nativeNode);
  }
}

/// DOM properties reflected by attributes (attribute → property).
const Map<String, String> _reflectedProperties = {
  'id': 'id',
  'class': 'className',
  'title': 'title',
  'href': 'href',
  'src': 'src',
  'alt': 'alt',
  'value': 'value',
  'type': 'type',
  'name': 'name',
  'placeholder': 'placeholder',
  'tabindex': 'tabIndex',
  'role': 'role',
  'lang': 'lang',
  'rel': 'rel',
  'target': 'target',
  'for': 'htmlFor',
};

/// Predicates for [DebugElement.query] (Angular's `By`).
abstract final class By {
  /// Matches all nodes.
  static DebugPredicate<DebugNode> all() => (_) => true;

  /// Matches elements matching the CSS [selector].
  static DebugPredicate<DebugElement> css(String selector) =>
      (e) => activeTestRenderer.nodeTypeOf(e.nativeNode) == 1 && activeTestRenderer.matchesSelector(e.nativeNode, selector);

  /// Matches nodes with a component or directive of [type].
  static DebugPredicate<DebugNode> directive(Type type) => (n) => n.providerTokens.contains(type);
}
