// Port of less.js `lib/less/tree/namespace-value.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../js.dart';
import '../less_error.dart';
import 'anonymous.dart';
import 'detached_ruleset.dart';
import 'node.dart';
import 'ruleset.dart';
import 'selector.dart';
import 'variable.dart';

/// `#namespace.mixin[@lookup]` or `@detached[lookup]`.
class NamespaceValue extends Node {
  NamespaceValue(Node ruleCall, this.lookups, [int? index, FileInfo? fileInfo]) {
    value = ruleCall;
    ownIndex = index;
    ownFileInfo = fileInfo;
  }

  @override
  NodeType get type => NodeType.namespaceValue;

  final List<String> lookups;

  @override
  Node eval(Context context) {
    var rules = (value as Node).eval(context);
    for (var name in lookups) {
      // Eval'd DRs return rulesets.
      // Eval'd mixins return rules, so let's make a ruleset if we need it.
      // We need to do this because of late parsing of values
      if (rules is NodeArray) rules = Ruleset([Selector(null)], rules.nodes);

      Node? found;
      if (name.isEmpty) {
        if (rules is! Ruleset) jsTypeError('rs.lastDeclaration is not a function');
        found = rules.lastDeclaration();
      } else if (name.startsWith('@')) {
        if (name.startsWith('@@')) name = '@${jsString(Variable(name.substring(1)).eval(context).value)}';
        found = rules is Ruleset ? rules.findVariable(name) : rules;
        if (found == null) {
          throw LessError(type: 'Name', message: 'variable $name not found', filename: fileInfo.filename, index: index);
        }
      } else {
        if (name.startsWith(r'$@')) {
          name = '\$${jsString(Variable(name.substring(1)).eval(context).value)}';
        } else if (!name.startsWith(r'$')) {
          name = '\$$name';
        }
        if (rules is Ruleset) {
          final properties = rules.findProperty(name);
          if (properties == null) {
            throw LessError(
                type: 'Name',
                message: 'property "${name.substring(1)}" not found',
                filename: fileInfo.filename,
                index: index);
          }
          found = properties.last;
        }
      }

      if (found == null) jsUndefined('value');
      if (found.value != null) {
        final value = found.eval(context).value;
        found = value is Node
            ? value
            : value is List<Node>
                ? NodeArray(value)
                : Anonymous(value);
      }
      rules = found is DetachedRuleset ? found.ruleset!.eval(context) : found;
    }
    return rules;
  }
}
