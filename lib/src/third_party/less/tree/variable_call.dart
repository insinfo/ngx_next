// Port of less.js `lib/less/tree/variable-call.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../less_error.dart';
import 'detached_ruleset.dart';
import 'node.dart';
import 'ruleset.dart';
import 'variable.dart';

/// `@detached();`
class VariableCall extends Node {
  VariableCall(this.variable, int? index, FileInfo? fileInfo) {
    ownIndex = index;
    ownFileInfo = fileInfo;
  }

  @override
  NodeType get type => NodeType.variableCall;

  final String variable;

  @override
  bool get allowRoot => true;

  @override
  Node eval(Context context) {
    var detached = Variable(variable, index, fileInfo).eval(context);
    if (detached is! DetachedRuleset || detached.ruleset == null) {
      final value = detached.value;
      final Node rules;
      if (detached.nodeRules != null) {
        rules = detached;
      } else if (detached is NodeArray) {
        rules = Ruleset(null, detached.nodes);
      } else if (value is List<Node>) {
        rules = Ruleset(null, value);
      } else {
        throw LessError.wrap(LessError(message: 'Could not evaluate variable call $variable'), null);
      }
      detached = DetachedRuleset(rules);
    }
    return detached.callEval(context);
  }
}
