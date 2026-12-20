// Port of less.js `lib/less/tree/assignment.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import 'node.dart';

/// `opacity=50`, in the arguments of a function.
class Assignment extends Node {
  Assignment(this.key, Node value) {
    this.value = value;
  }

  @override
  NodeType get type => NodeType.assignment;

  final String key;

  @override
  Node eval(Context context) => Assignment(key, (value as Node).eval(context));

  @override
  void genCSS(Context context, CssOutput output) {
    output.add('$key=');
    (value as Node).genCSS(context, output);
  }
}
