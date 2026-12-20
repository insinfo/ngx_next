// Port of less.js `lib/less/tree/container.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import 'nested_at_rule.dart';
import 'node.dart';

class Container extends NestableAtRule {
  Container(super.rules, super.features, {super.index, super.fileInfo});

  @override
  NodeType get type => NodeType.container;

  @override
  void genCSS(Context context, CssOutput output) {
    output.add('@container ', ownFileInfo, ownIndex);
    features!.genCSS(context, output);
    outputRuleset(context, output, rules!);
  }

  bool _evaluated = false;

  @override
  Node eval(Context context) {
    if (_evaluated) return this;
    final container = Container(null, <Node>[], index: ownIndex, fileInfo: ownFileInfo)
      ..copyVisibility(this)
      .._evaluated = true;
    return evalInto(container, context);
  }
}
