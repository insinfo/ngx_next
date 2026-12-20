// Port of less.js `lib/less/functions/function-caller.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../js.dart';
import '../tree/expression.dart';
import '../tree/node.dart';
import '../tree/operation.dart';
import 'function_registry.dart';

/// The call of a function, which is what `this` is in upstream's functions.
class FunctionCaller {
  FunctionCaller(String name, this.context, this.index, this.fileInfo) {
    final registry = context.frames.isEmpty ? jsUndefined('functionRegistry') : context.frames[0].functionRegistry;
    _function = (registry ?? jsUndefined('get')).find(name.toLowerCase());
  }

  final Context context;
  final int index;
  final FileInfo fileInfo;
  late final ({LessFunction function, bool evalArgs})? _function;

  bool get isValid => _function != null;

  Object? call(List<Node>? args) {
    final (:function, :evalArgs) = _function!;
    final list = <Node>[];
    for (final arg in args ?? jsUndefined('eval')) {
      final node = evalArgs ? arg.eval(context) : arg;
      if (node.type == NodeType.comment) continue;
      if (node is! Expression) {
        list.add(node);
        continue;
      }
      // This code is terrible and should be replaced as per this issue...
      // https://github.com/less/less.js/issues/2477
      final subNodes = [
        for (final subNode in node.nodes)
          if (subNode.type != NodeType.comment) subNode
      ];
      if (subNodes.length != 1) {
        list.add(Expression(subNodes));
      } else {
        // https://github.com/less/less.js/issues/3616
        final only = subNodes[0];
        list.add(node.parens && only is Operation && only.op == '/' ? node : only);
      }
    }
    return function(this, Args(list));
  }
}
