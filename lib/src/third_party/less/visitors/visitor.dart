// Port of less.js `lib/less/visitors/visitor.js`. Apache License 2.0, see LICENSE.

import '../tree/mixin_call.dart';
import '../tree/node.dart';
import '../tree/selector.dart';

/// What `Node.accept` gives its children to.
abstract interface class TreeVisitor {
  /// Returns the node to put in the place of [node]: null to remove it, and a
  /// [NodeArray] for several.
  Node? visit(Node? node);

  List<T> visitArray<T extends Node>(List<T> nodes);

  void visitArgs(List<MixinArg> args);

  void visitPaths(List<List<Selector>> paths);
}

/// Upstream finds the methods of an implementation by the name of the type of
/// the node (`visitRuleset`, `visitRulesetOut`...). Here a visitor extends this
/// class, and [enter] and [leave] are what calls them.
abstract class Visitor implements TreeVisitor {
  /// Whether what [enter] returns replaces the node.
  bool get isReplacing => false;

  /// Set to false by [enter] for the children not to be visited.
  bool visitDeeper = true;

  Node? enter(Node node);

  void leave(Node? node, NodeType type) {}

  @override
  Node? visit(Node? node) {
    if (node == null || node is HoleNode) return null;
    if (node.type == NodeType.node) return node;
    final type = node.type;
    visitDeeper = true;
    final entered = enter(node);
    final result = isReplacing ? entered : node;
    if (visitDeeper && result != null) {
      if (result is NodeArray) {
        for (final child in result.nodes) {
          child.accept(this);
        }
      } else {
        result.accept(this);
      }
    }
    leave(result, type);
    return result;
  }

  @override
  List<T> visitArray<T extends Node>(List<T> nodes) {
    // Non-replacing
    if (!isReplacing) {
      for (var i = 0; i < nodes.length; i++) {
        visit(nodes[i]);
      }
      return nodes;
    }

    // Replacing
    final out = <T>[];
    for (var i = 0; i < nodes.length; i++) {
      final result = visit(nodes[i]);
      if (result is NodeArray) {
        _flatten(result.nodes, out);
      } else if (result != null) {
        out.add(result as T);
      }
    }
    return out;
  }

  static void _flatten<T extends Node>(List<Node> nodes, List<T> out) {
    for (final node in nodes) {
      if (node is NodeArray) {
        _flatten(node.nodes, out);
      } else {
        out.add(node as T);
      }
    }
  }

  @override
  void visitArgs(List<MixinArg> args) {
    for (final arg in args) {
      visit(arg.value);
    }
  }

  @override
  void visitPaths(List<List<Selector>> paths) {}
}
