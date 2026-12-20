// Port of less.js `lib/less/tree/operation.js`. Apache License 2.0, see LICENSE.

import '../constants.dart';
import '../contexts.dart';
import '../less_error.dart';
import '../visitors/visitor.dart';
import 'color.dart';
import 'dimension.dart';
import 'node.dart';

class Operation extends Node {
  Operation(this.op, this.operands, {required this.isSpaced});

  @override
  NodeType get type => NodeType.operation;

  final String op;
  List<Node> operands;
  final bool isSpaced;

  @override
  void accept(TreeVisitor visitor) => operands = visitor.visitArray(operands);

  @override
  Node eval(Context context) {
    var a = operands[0].eval(context), b = operands[1].eval(context);
    if (!context.isMathOn(op)) return Operation(op, [a, b], isSpaced: isSpaced);

    final op_ = op == './' ? '/' : op;
    if (a is Dimension && b is Color) a = a.toColor();
    if (b is Dimension && a is Color) b = b.toColor();
    if (a is Dimension && b is Dimension) return a.operate(context, op_, b);
    if (a is Color && b is Color) return a.operate(context, op_, b);
    if (a is Operation && a.op == '/' && context.math == LessMath.parensDivision) {
      return Operation(op, [a, b], isSpaced: isSpaced);
    }
    throw LessError(type: 'Operation', message: 'Operation on an invalid type');
  }

  @override
  void genCSS(Context context, CssOutput output) {
    operands[0].genCSS(context, output);
    if (isSpaced) output.add(' ');
    output.add(op);
    if (isSpaced) output.add(' ');
    operands[1].genCSS(context, output);
  }
}
