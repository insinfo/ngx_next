// Port of less.js `lib/less/tree/value.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../visitors/visitor.dart';
import 'node.dart';

/// A list of expressions, with commas between them.
class Value extends Node {
  Value(List<Node> value) {
    this.value = value;
  }

  @override
  NodeType get type => NodeType.value;

  List<Node> get nodes => value as List<Node>;

  @override
  void accept(TreeVisitor visitor) => value = visitor.visitArray(nodes);

  @override
  Node eval(Context context) {
    final nodes = this.nodes;
    return nodes.length == 1 ? nodes[0].eval(context) : Value([for (final node in nodes) node.eval(context)]);
  }

  @override
  void genCSS(Context context, CssOutput output) {
    final nodes = this.nodes;
    for (var i = 0; i < nodes.length; i++) {
      nodes[i].genCSS(context, output);
      if (i + 1 < nodes.length) output.add(context.compress ? ',' : ', ');
    }
  }
}
