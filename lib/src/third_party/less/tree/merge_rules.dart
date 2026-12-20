// Port of less.js `lib/less/tree/merge-rules.js`. Apache License 2.0, see LICENSE.

import '../js.dart';
import 'declaration.dart';
import 'expression.dart';
import 'node.dart';
import 'value.dart';

/// Joins the declarations of [rules] with `+:` and `+_:`, in the first of each
/// property.
void mergeRules(List<Node>? rules) {
  if (rules == null || !rules.any((r) => r is Declaration && r.isMerged)) return;
  final groups = <String, List<Declaration>>{};
  for (var i = 0; i < rules.length; i++) {
    final rule = rules[i];
    if (rule is! Declaration || !rule.isMerged) continue;
    final group = groups[jsString(rule.name)];
    if (group == null) {
      groups[jsString(rule.name)] = [rule];
    } else {
      group.add(rule);
      rules.removeAt(i--);
    }
  }
  for (final group in groups.values) {
    final result = group[0];
    var space = <Node>[];
    final comma = <Node>[Expression(space)];
    for (final rule in group) {
      if (rule.merge == '+' && space.isNotEmpty) comma.add(Expression(space = []));
      space.add(rule.valueNode);
      if (result.important.isEmpty) result.important = rule.important;
    }
    result.value = Value(comma);
  }
}
