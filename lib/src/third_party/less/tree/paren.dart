// Port of less.js `lib/less/tree/paren.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import 'node.dart';

class Paren extends Node {
  Paren(Node node) {
    value = node;
  }

  @override
  NodeType get type => NodeType.paren;

  @override
  void genCSS(Context context, CssOutput output) {
    output.add('(');
    (value as Node).genCSS(context, output);
    output.add(')');
  }

  @override
  Node eval(Context context) {
    final paren = Paren((value as Node).eval(context));
    if (noSpacing == true) paren.noSpacing = true;
    return paren;
  }
}
