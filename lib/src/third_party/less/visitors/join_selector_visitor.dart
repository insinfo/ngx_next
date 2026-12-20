// Port of less.js `lib/less/visitors/join-selector-visitor.js`. Apache License 2.0, see LICENSE.

import '../tree/atrule.dart';
import '../tree/media.dart';
import '../tree/node.dart';
import '../tree/ruleset.dart';
import '../tree/selector.dart';
import 'visitor.dart';

/// Joins the selectors of the nested rulesets, in `Ruleset.paths`.
class JoinSelectorVisitor extends Visitor {
  final List<List<List<Selector>>> _contexts = [[]];

  void run(Node root) => visit(root);

  @override
  Node? enter(Node node) {
    switch (node.type) {
      case NodeType.declaration:
      case NodeType.mixinDefinition:
        visitDeeper = false;
      case NodeType.ruleset:
        _visitRuleset(node as Ruleset);
      case NodeType.media:
        final block = (node as Media).rules![0];
        if (block is Ruleset) block.root = _contexts.last.isEmpty;
      case NodeType.atRule:
        final atRule = node as AtRule;
        final rules = atRule.rules;
        if ((atRule.declarations == null || atRule.declarations!.isEmpty) && rules != null && rules.isNotEmpty) {
          final block = rules[0];
          if (block is Ruleset) block.root = atRule.isRooted || _contexts.last.isEmpty;
        }
      default:
    }
    return node;
  }

  @override
  void leave(Node? node, NodeType type) {
    if (type == NodeType.ruleset) _contexts.removeLast();
  }

  void _visitRuleset(Ruleset ruleset) {
    final context = _contexts.last;
    final paths = <List<Selector>>[];
    _contexts.add(paths);
    if (ruleset.root == true) return;

    var selectors = ruleset.selectors;
    if (selectors != null) {
      selectors = selectors.where((selector) => selector.isOutput).toList();
      ruleset.selectors = selectors.isEmpty ? selectors = null : selectors;
      if (selectors != null) ruleset.joinSelectors(paths, context, selectors);
    }
    if (selectors == null) ruleset.rules = null;
    ruleset.paths = paths;
  }
}
