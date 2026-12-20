// Port of less.js `lib/less/tree/variable.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../js.dart';
import '../less_error.dart';
import 'call.dart';
import 'node.dart';

class Variable extends Node {
  Variable(this.name, [int? index, FileInfo? fileInfo]) {
    ownIndex = index;
    ownFileInfo = fileInfo;
  }

  @override
  NodeType get type => NodeType.variable;

  final String name;
  bool _evaluating = false;

  @override
  Node eval(Context context) {
    var name = this.name;
    if (name.startsWith('@@')) {
      name = '@${jsString(Variable(name.substring(1), index, fileInfo).eval(context).value)}';
    }

    if (_evaluating) {
      throw LessError(
          type: 'Name', message: 'Recursive variable definition for $name', filename: fileInfo.filename, index: index);
    }
    _evaluating = true;

    for (final frame in context.frames) {
      final v = frame.findVariable(name);
      if (v == null) continue;
      if (v.important.isNotEmpty) {
        if (context.importantScope.isEmpty) jsTypeError("Cannot set properties of undefined (setting 'important')");
        context.importantScope.last.important = v.important;
      }
      // If in calc, wrap vars in a function call to cascade evaluate args first
      final value = context.inCalc ? Call('_SELF', [v.valueNode], 0, null).eval(context) : v.valueNode.eval(context);
      if (BoolNode.truthy(value)) {
        _evaluating = false;
        return value;
      }
    }
    throw LessError(type: 'Name', message: 'variable $name is undefined', filename: fileInfo.filename, index: index);
  }
}
