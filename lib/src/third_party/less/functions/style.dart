// Port of less.js `lib/less/functions/style.js`. Apache License 2.0, see LICENSE.

import '../less_error.dart';
import '../tree/anonymous.dart';
import '../tree/variable.dart';
import 'function_caller.dart';
import 'function_registry.dart';

Object? style(FunctionCaller call, Args args) {
  // When style() is used as a CSS function (e.g. @container style(--responsive: true)),
  // arguments won't be valid Less variables. Return undefined to let the
  // parser fall through and treat it as plain CSS.
  final name = args[0]?.value;
  if (name is! String) return null;
  try {
    final value = Variable(name, call.index, call.fileInfo).eval(call.context);
    return Anonymous('style(${value.toCSS(call.context)})');
  } on LessError {
    return null;
  }
}
