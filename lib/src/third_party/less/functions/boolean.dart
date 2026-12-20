// Port of less.js `lib/less/functions/boolean.js`. Apache License 2.0, see LICENSE.

import '../js.dart';
import '../less_error.dart';
import '../tree/anonymous.dart';
import '../tree/keyword.dart';
import '../tree/node.dart';
import 'function_caller.dart';
import 'function_registry.dart';

Object? boolean(FunctionCaller call, Args args) {
  final condition = args[0];
  return condition != null && BoolNode.truthy(condition) ? Keyword.yes : Keyword.no;
}

/// Functions with evalArgs set to false are sent context
/// as the first argument.
Object? ifFunction(FunctionCaller call, Args args) {
  if (BoolNode.truthy(args.require(0, 'eval').eval(call.context))) {
    return (args[1] ?? jsUndefined('eval')).eval(call.context);
  }
  return args[2]?.eval(call.context) ?? Anonymous(null);
}

Object? isDefined(FunctionCaller call, Args args) {
  try {
    args.require(0, 'eval').eval(call.context);
    return Keyword.yes;
  } on LessError {
    return Keyword.no;
  }
}
