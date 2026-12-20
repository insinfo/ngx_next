// Port of less.js `lib/less/tree/query-in-parens.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../js.dart';
import '../visitors/visitor.dart';
import 'node.dart';

/// `(100px < width <= 200px)`, in the features of an at-rule.
class QueryInParens extends Node {
  QueryInParens(this.op, this.lvalue, this.mvalue, this.op2, this.rvalue, int? index) {
    ownIndex = index;
  }

  @override
  NodeType get type => NodeType.queryInParens;

  final String op;

  /// The first operands are missing in `(name:)`, which is an error when it is
  /// evaluated.
  Node? lvalue;
  Node? mvalue;
  final String? op2;
  Node? rvalue;

  @override
  void accept(TreeVisitor visitor) {
    lvalue = visitor.visit(lvalue);
    mvalue = visitor.visit(mvalue);
    if (rvalue != null) rvalue = visitor.visit(rvalue);
  }

  @override
  Node eval(Context context) => QueryInParens(op, (lvalue ?? jsUndefined('eval')).eval(context), mvalue!.eval(context),
      op2, rvalue?.eval(context), ownIndex ?? 0);

  @override
  void genCSS(Context context, CssOutput output) {
    lvalue!.genCSS(context, output);
    output.add(' $op ');
    mvalue!.genCSS(context, output);
    if (rvalue != null) {
      output.add(' $op2 ');
      rvalue!.genCSS(context, output);
    }
  }
}
