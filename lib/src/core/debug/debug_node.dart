// Platform hooks of the dev-mode debug layer.
//
// Angular patches a `__ngContext__` property on every DOM node it creates
// (render3/context_discovery.ts). ngx keeps the hot path free of that: in dev
// mode only elements with an injector or listeners get a debug context, and
// how it is attached is decided by the platform: the browser stores it in a
// JS property of the node (identity of package:web wrappers is not stable
// under dart2wasm, so an Expando keyed by the wrapper would not work), the
// server DOM is made of Dart objects and uses an Expando.

/// Node access needed by the debug utilities (discovery, DevTools tree).
///
/// Returned by `Renderer.debugNodeAdapter`; renderers that return null get
/// [ExpandoDebugNodeAdapter], which can store contexts but cannot traverse.
abstract class DebugNodeAdapter {
  const DebugNodeAdapter();

  /// The debug context previously attached to [node], if any.
  Object? readContext(Object node);

  /// Attaches [context] to [node] (null detaches).
  void writeContext(Object node, Object? context);

  Object? parentNode(Object node);

  /// Child nodes of [node] in document order.
  List<Object> childNodes(Object node);

  /// DOM `nodeType`: 1 element, 3 text, 8 comment, 9 document, 11 fragment.
  int nodeType(Object node);

  /// Lower-case tag name for elements, `#text` / `#comment` otherwise.
  String nodeName(Object node);

  /// Value of attribute [name] of element [node].
  String? getAttribute(Object node, String name);

  /// Whether [a] and [b] are the same platform node. Needed because the
  /// same DOM node may be reached through different Dart wrappers.
  bool isSameNode(Object a, Object b) => identical(a, b) || a == b;

  /// Whether [node] can be passed to this adapter (e.g. a DOM node in the
  /// browser).
  bool isNode(Object? node);

  /// Text content, for previews.
  String textContent(Object node) => '';
}

/// Fallback adapter: contexts in an [Expando], no traversal.
class ExpandoDebugNodeAdapter extends DebugNodeAdapter {
  ExpandoDebugNodeAdapter();

  final Expando<Object> _contexts = Expando<Object>('ngxDebugContext');

  @override
  Object? readContext(Object node) => _contexts[node];

  @override
  void writeContext(Object node, Object? context) => _contexts[node] = context;

  @override
  Object? parentNode(Object node) => null;

  @override
  List<Object> childNodes(Object node) => const [];

  @override
  int nodeType(Object node) => 1;

  @override
  String nodeName(Object node) => '$node';

  @override
  String? getAttribute(Object node, String name) => null;

  /// Without platform knowledge, only nodes that got a debug context are
  /// known to be nodes.
  @override
  bool isNode(Object? node) => node != null && _contexts[node] != null;
}
