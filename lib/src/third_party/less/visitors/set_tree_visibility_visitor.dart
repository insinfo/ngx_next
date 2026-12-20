// Port of less.js `lib/less/visitors/set-tree-visibility-visitor.js`. Apache License 2.0, see LICENSE.

import '../tree/mixin_call.dart';
import '../tree/node.dart';
import '../tree/selector.dart';
import 'visitor.dart';

/// Marks the nodes outside of what is imported by reference as visible.
class SetTreeVisibilityVisitor implements TreeVisitor {
  SetTreeVisibilityVisitor({required this.visible});
  final bool visible;

  void run(Node root) => visit(root);

  @override
  List<T> visitArray<T extends Node>(List<T> nodes) {
    for (var i = 0; i < nodes.length; i++) {
      visit(nodes[i]);
    }
    return nodes;
  }

  @override
  Node? visit(Node? node) {
    if (node == null || node.blocksVisibility) return node;
    if (node is NodeArray) {
      visitArray(node.nodes);
      return node;
    }
    if (visible) {
      node.ensureVisibility();
    } else {
      node.ensureInvisibility();
    }
    node.accept(this);
    return node;
  }

  @override
  void visitArgs(List<MixinArg> args) {}

  @override
  void visitPaths(List<List<Selector>> paths) => paths.forEach(visitArray);
}
