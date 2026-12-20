// Port of less.js `lib/less/tree/expression.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../visitors/visitor.dart';
import 'anonymous.dart';
import 'comment.dart';
import 'dimension.dart';
import 'node.dart';
import 'paren.dart';

class Expression extends Node {
  Expression(List<Node> value, {bool? noSpacing}) {
    this.value = value;
    this.noSpacing = noSpacing;
  }

  @override
  NodeType get type => NodeType.expression;

  List<Node> get nodes => value as List<Node>;

  /// Whether it was written in parentheses, and whether it is an operand.
  bool parens = false;
  bool parensInOp = false;

  @override
  void accept(TreeVisitor visitor) => value = visitor.visitArray(nodes);

  @override
  Node eval(Context context) {
    final nodes = this.nodes;
    final mathOn = context.isMathOn();
    var doubleParen = false;
    if (parens) context.inParenthesis();
    Node result;
    if (nodes.length > 1) {
      result = Expression([for (final node in nodes) node.eval(context)], noSpacing: noSpacing);
    } else if (nodes.length == 1) {
      final first = nodes[0];
      if (first is Expression && first.parens && !first.parensInOp && !context.inCalc) doubleParen = true;
      result = first.eval(context);
    } else {
      result = this;
    }
    if (parens) context.outOfParenthesis();
    if (parens && parensInOp && !mathOn && !doubleParen && result is! Dimension) {
      result = Paren(result);
    }
    if (result.noSpacing != true) result.noSpacing = noSpacing;
    return result;
  }

  @override
  void genCSS(Context context, CssOutput output) {
    final nodes = this.nodes;
    final spaced = noSpacing != true;
    for (var i = 0; i < nodes.length; i++) {
      nodes[i].genCSS(context, output);
      if (spaced && i + 1 < nodes.length) {
        final next = nodes[i + 1];
        if (next is! Anonymous || next.value != ',') output.add(' ');
      }
    }
  }

  void throwAwayComments() => value = [
        for (final node in nodes)
          if (node is! Comment) node
      ];
}
