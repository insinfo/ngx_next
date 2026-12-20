// Port of less.js `lib/less/tree/property.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../js.dart';
import '../less_error.dart';
import 'declaration.dart';
import 'merge_rules.dart';
import 'node.dart';

/// `$prop`: the value of a property.
class Property extends Node {
  Property(this.name, int? index, FileInfo? fileInfo) {
    ownIndex = index;
    ownFileInfo = fileInfo;
  }

  @override
  NodeType get type => NodeType.property;

  final String name;
  bool _evaluating = false;

  @override
  Node eval(Context context) {
    if (_evaluating) {
      throw LessError(
          type: 'Name', message: 'Recursive property reference for $name', filename: fileInfo.filename, index: index);
    }
    _evaluating = true;

    for (final frame in context.frames) {
      final found = frame.findProperty(name);
      if (found == null) continue;
      final declarations = [
        for (final v in found)
          Declaration(v.name, v.valueNode,
              important: v.important,
              merge: v.merge,
              index: v.index,
              fileInfo: v.fileInfo,
              inline: v.inline,
              variable: v.variable),
      ];
      mergeRules(declarations);
      final last = declarations.last;
      if (last.important.isNotEmpty) {
        if (context.importantScope.isEmpty) jsTypeError("Cannot set properties of undefined (setting 'important')");
        context.importantScope.last.important = last.important;
      }
      final value = last.valueNode.eval(context);
      if (BoolNode.truthy(value)) {
        _evaluating = false;
        return value;
      }
    }
    throw LessError(type: 'Name', message: "Property '$name' is undefined", filename: fileInfo.filename, index: index);
  }
}
