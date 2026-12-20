// Port of less.js `lib/less/tree/call.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../functions/function_caller.dart';
import '../js.dart';
import '../less_error.dart';
import '../visitors/visitor.dart';
import 'anonymous.dart';
import 'node.dart';

/// A function call node.
class Call extends Node {
  Call(this.name, this.args, int? index, FileInfo? fileInfo) : calc = name == 'calc' {
    ownIndex = index;
    ownFileInfo = fileInfo;
  }

  @override
  NodeType get type => NodeType.call;

  final String name;
  List<Node>? args;
  final bool calc;

  @override
  void accept(TreeVisitor visitor) {
    final args = this.args;
    if (args != null) this.args = visitor.visitArray(args);
  }

  /// When evaluating a function call, we either find the function in the
  /// functionRegistry, in which case we call it, passing the  evaluated
  /// arguments, if this returns null or we cannot find the function, we simply
  /// print it out as it appeared originally [2].
  ///
  /// The reason why we evaluate the arguments, is in the case where we try to
  /// pass a variable to a function, like: `saturate(@color)`. The function
  /// should receive the value, not the variable.
  @override
  Node eval(Context context) {
    final currentMathContext = context.mathOn;
    context.mathOn = !calc;
    if (calc || context.inCalc) context.enterCalc();

    void exitCalc() {
      if (calc || context.inCalc) context.exitCalc();
      context.mathOn = currentMathContext;
    }

    Object? result;
    final funcCaller = FunctionCaller(name, context, index, fileInfo);
    if (funcCaller.isValid) {
      try {
        result = funcCaller.call(args);
        exitCalc();
      } on LessError catch (e) {
        if (e.hasLocation) rethrow;
        throw LessError(
            type: e.type ?? 'Runtime',
            message: 'Error evaluating function `$name`${e.message.isEmpty ? '' : ': ${e.message}'}',
            index: index,
            filename: fileInfo.filename,
            hasLocation: true);
      }
    }

    if (result != null) {
      // Results that that are not nodes are cast as Anonymous nodes
      // Falsy values or booleans are returned as empty nodes
      final Node node;
      if (result is Node && result is! BoolNode) {
        node = result;
      } else if (result is BoolNode || result is bool || result == '' || result == 0) {
        node = Anonymous(null);
      } else {
        node = Anonymous(jsString(result));
      }
      node
        ..ownIndex = ownIndex
        ..ownFileInfo = ownFileInfo;
      return node;
    }

    final evald = [for (final arg in args ?? jsUndefined('map')) arg.eval(context)];
    exitCalc();
    return Call(name, evald, index, fileInfo);
  }

  @override
  void genCSS(Context context, CssOutput output) {
    output.add('$name(', fileInfo, index);
    final args = this.args!;
    for (var i = 0; i < args.length; i++) {
      args[i].genCSS(context, output);
      if (i + 1 < args.length) output.add(', ');
    }
    output.add(')');
  }
}
