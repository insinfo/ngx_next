// Dev-mode node access for the server DOM (see core/debug/debug_node.dart).
// SNodes are plain Dart objects, so debug contexts live in an Expando.
import '../../core/debug/debug_node.dart';
import 'dom.dart';

class ServerDebugNodeAdapter extends DebugNodeAdapter {
  ServerDebugNodeAdapter._();

  static final ServerDebugNodeAdapter instance = ServerDebugNodeAdapter._();

  final Expando<Object> _contexts = Expando<Object>('ngxDebugContext');

  @override
  Object? readContext(Object node) => _contexts[node];

  @override
  void writeContext(Object node, Object? context) => _contexts[node] = context;

  @override
  Object? parentNode(Object node) => (node as SNode).parent;

  @override
  List<Object> childNodes(Object node) => node is SParentNode ? List<Object>.of(node.children) : const [];

  @override
  int nodeType(Object node) => (node as SNode).nodeType;

  @override
  String nodeName(Object node) => node is SElement ? node.tagName.toLowerCase() : (node as SNode).nodeName;

  @override
  String? getAttribute(Object node, String name) => node is SElement ? node.getAttribute(name) : null;

  @override
  bool isSameNode(Object a, Object b) => identical(a, b);

  @override
  bool isNode(Object? node) => node is SNode;

  @override
  String textContent(Object node) => (node as SNode).textContent;
}
