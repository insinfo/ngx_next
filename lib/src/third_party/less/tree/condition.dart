// Port of less.js `lib/less/tree/condition.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../visitors/visitor.dart';
import 'node.dart';

class Condition extends Node {
  Condition(this.op, this.lvalue, this.rvalue, {int? index, this.negate = false}) {
    ownIndex = index;
  }

  @override
  NodeType get type => NodeType.condition;

  final String op;
  Node lvalue;
  Node rvalue;
  bool negate;

  @override
  void accept(TreeVisitor visitor) {
    lvalue = visitor.visit(lvalue)!;
    rvalue = visitor.visit(rvalue)!;
  }

  /// Returns a [BoolNode].
  @override
  Node eval(Context context) => BoolNode(isTrue(context));

  bool isTrue(Context context) {
    final a = lvalue.eval(context);
    final b = rvalue.eval(context);
    final bool result;
    switch (op) {
      case 'and':
        result = BoolNode.truthy(a) && BoolNode.truthy(b);
      case 'or':
        result = BoolNode.truthy(a) || BoolNode.truthy(b);
      default:
        result = switch (Node.compare(a, b)) {
          -1 => op == '<' || op == '=<' || op == '<=',
          0 => op == '=' || op == '>=' || op == '=<' || op == '<=',
          1 => op == '>' || op == '>=',
          _ => false,
        };
    }
    return negate ? !result : result;
  }
}
