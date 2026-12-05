part of 'router_library.dart';

// Port of angular/packages/router/src/utils/tree.ts.

class Tree<T extends Object> {
  Tree(this.rootNode);

  /// The root node (Angular's `_root`).
  final TreeNode<T> rootNode;

  T get root => rootNode.value;

  T? parent(T t) {
    final p = pathFromRoot(t);
    return p.length > 1 ? p[p.length - 2] : null;
  }

  List<T> children(T t) {
    final n = _findNode(t, rootNode);
    return n != null ? [for (final c in n.children) c.value] : <T>[];
  }

  T? firstChild(T t) {
    final n = _findNode(t, rootNode);
    return n != null && n.children.isNotEmpty ? n.children[0].value : null;
  }

  List<T> siblings(T t) {
    final p = _findPath(t, rootNode);
    if (p.length < 2) return <T>[];
    return [
      for (final c in p[p.length - 2].children)
        if (!identical(c.value, t)) c.value
    ];
  }

  List<T> pathFromRoot(T t) => [for (final s in _findPath(t, rootNode)) s.value];
}

// DFS for the node matching the value.
TreeNode<T>? _findNode<T extends Object>(T value, TreeNode<T> node) {
  if (identical(value, node.value)) return node;
  for (final child in node.children) {
    final n = _findNode(value, child);
    if (n != null) return n;
  }
  return null;
}

// Return the path to the node with the given value using DFS.
List<TreeNode<T>> _findPath<T extends Object>(T value, TreeNode<T> node) {
  if (identical(value, node.value)) return [node];
  for (final child in node.children) {
    final path = _findPath(value, child);
    if (path.isNotEmpty) {
      path.insert(0, node);
      return path;
    }
  }
  return [];
}

class TreeNode<T extends Object> {
  TreeNode(this.value, this.children);

  T value;
  List<TreeNode<T>> children;

  @override
  String toString() => 'TreeNode($value)';
}

/// Return the children of [node] indexed by outlet name.
Map<String, TreeNode<T>> nodeChildrenAsMap<T extends Object>(TreeNode<T>? node, String Function(T) outletOf) {
  final map = <String, TreeNode<T>>{};
  if (node != null) {
    for (final child in node.children) {
      map[outletOf(child.value)] = child;
    }
  }
  return map;
}
