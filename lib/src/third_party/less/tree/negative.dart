// Port of less.js `lib/less/tree/negative.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import 'dimension.dart';
import 'node.dart';
import 'operation.dart';

class Negative extends Node {
  Negative(Node node) {
    value = node;
  }

  @override
  NodeType get type => NodeType.negative;

  @override
  void genCSS(Context context, CssOutput output) {
    output.add('-');
    (value as Node).genCSS(context, output);
  }

  @override
  Node eval(Context context) => context.isMathOn('*')
      ? Operation('*', [Dimension(-1), value as Node], isSpaced: false).eval(context)
      : Negative((value as Node).eval(context));
}
