// Port of less.js `lib/less/visitors/to-css-visitor.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../js.dart';
import '../less_error.dart';
import '../tree/anonymous.dart';
import '../tree/atrule.dart';
import '../tree/call.dart';
import '../tree/combinator.dart';
import '../tree/comment.dart';
import '../tree/declaration.dart';
import '../tree/element.dart';
import '../tree/merge_rules.dart';
import '../tree/mixin_definition.dart';
import '../tree/node.dart';
import '../tree/ruleset.dart';
import 'visitor.dart';

/// Leaves in the tree only what is output: rulesets that are not nested, with
/// declarations.
class ToCSSVisitor extends Visitor {
  ToCSSVisitor(this._context);
  final Context _context;
  bool _charset = false;

  @override
  bool get isReplacing => true;

  void run(Node root) => visit(root);

  @override
  Node? enter(Node node) {
    switch (node.type) {
      case NodeType.declaration:
        return node.blocksVisibility || (node as Declaration).variable ? null : node;
      case NodeType.mixinDefinition:
        // mixin definitions do not get eval'd - this means they keep state
        // so we have to clear that state here so it isn't used if toCSS is called twice
        (node as MixinDefinition).frames = [];
        return null;
      case NodeType.extend:
        return null;
      case NodeType.comment:
        return node.blocksVisibility || (node as Comment).isSilent(_context) ? null : node;
      case NodeType.media:
        node.accept(this);
        visitDeeper = false;
        return _resolveVisibility(node as AtRule);
      case NodeType.import:
        return node.blocksVisibility ? null : node;
      case NodeType.atRule:
        final atRule = node as AtRule;
        return atRule.rules != null && atRule.rules!.isNotEmpty
            ? _visitAtRuleWithBody(atRule)
            : _visitAtRuleWithoutBody(atRule);
      case NodeType.anonymous:
        if (node.blocksVisibility) return null;
        (node as Anonymous).accept(this);
        return node;
      case NodeType.ruleset:
        return _visitRuleset(node as Ruleset);
      default:
        return node;
    }
  }

  static bool _isEmpty(List<Node>? rules) => rules == null || rules.isEmpty;

  /// [node], unless everything in it was imported by reference and not used.
  static Node? _resolveVisibility(AtRule node) {
    if (!node.blocksVisibility) return _isEmpty(node.rules) ? null : node;

    if (_isEmpty(node.rules)) return null;
    final body = node.rules![0];
    if (body is Ruleset) {
      body.rules = body.rules?.where((rule) => rule.isVisible).toList();
    }
    if (_isEmpty(body.nodeRules)) return null;

    node.ensureVisibility();
    node.removeVisibilityBlock();
    return node;
  }

  static bool _isVisibleRuleset(Ruleset ruleset) {
    if (ruleset.firstRoot) return true;
    if (_isEmpty(ruleset.rules)) return false;
    return ruleset.root == true || (ruleset.paths != null && ruleset.paths!.isNotEmpty);
  }

  Node? _visitAtRuleWithBody(AtRule atRule) {
    atRule.accept(this);
    visitDeeper = false;
    if (!_isEmpty(atRule.rules)) mergeRules(atRule.rules![0].nodeRules);
    return _resolveVisibility(atRule);
  }

  Node? _visitAtRuleWithoutBody(AtRule atRule) {
    if (atRule.blocksVisibility) return null;
    if (atRule.isCharset) {
      // Only output the debug info together with subsequent @charset definitions
      // a comment (or @media statement) before the actual @charset atrule would
      // be considered illegal css as it has to be on the first line
      if (_charset) {
        if (atRule.debugInfo != null) {
          final comment = Comment('/* ${atRule.toCSS(_context).replaceAll('\n', '')} */\n')
            ..debugInfo = atRule.debugInfo;
          return visit(comment);
        }
        return null;
      }
      _charset = true;
    }
    return atRule;
  }

  static void _checkValidNodes(List<Node>? rules, {required bool isRoot}) {
    if (rules == null) return;
    Never fail(Node node, String message) =>
        throw LessError(message: message, index: node.index, filename: node.fileInfo.filename);
    for (final node in rules) {
      if (isRoot && node is Declaration && !node.variable) {
        fail(node, 'Properties must be inside selector blocks. They cannot be in the root');
      }
      if (node is Call) fail(node, "Function '${node.name}' did not return a root node");
      if (!node.allowRoot) fail(node, '${node.type.label} node returned by a function is not valid here');
    }
  }

  Node? _visitRuleset(Ruleset ruleset) {
    // at this point rulesets are nested into each other
    _checkValidNodes(ruleset.rules, isRoot: ruleset.firstRoot);

    final rulesets = <Node?>[];
    if (ruleset.root != true) {
      // remove invisible paths
      _compileRulesetPaths(ruleset);

      // remove rulesets from this ruleset body and compile them separately
      final rules = ruleset.rules;
      if (rules != null && rules.any((rule) => rule.nodeRules != null)) {
        ruleset.rules = [
          for (final rule in rules)
            if (rule.nodeRules == null) rule
        ];
        for (final rule in rules) {
          // visit because we are moving them out from being a child
          if (rule.nodeRules != null) rulesets.add(visit(rule));
        }
      }
      // accept the visitor to remove rules and refactor itself
      // then we can decide nogw whether we want it or not
      // compile body
      if (_isEmpty(ruleset.rules)) {
        ruleset.rules = null;
      } else {
        ruleset.accept(this);
      }
    } else {
      ruleset.accept(this);
    }
    visitDeeper = false;

    if (ruleset.rules != null) {
      mergeRules(ruleset.rules);
      _removeDuplicateRules(ruleset.rules!);
    }

    // now decide whether we keep the ruleset
    if (_isVisibleRuleset(ruleset)) {
      ruleset.ensureVisibility();
      rulesets.insert(0, ruleset);
    }

    return rulesets.length == 1 ? rulesets[0] : NodeArray([...rulesets.nonNulls]);
  }

  static void _compileRulesetPaths(Ruleset ruleset) {
    final paths = ruleset.paths;
    if (paths == null) return;
    ruleset.paths = paths.where((path) {
      final first = path[0].elements[0];
      if (first is! Element) jsUndefined('value');
      if (first.combinator.value == ' ') first.combinator = Combinator('');
      return path.any((selector) => selector.isVisible && selector.isOutput);
    }).toList();
  }

  void _removeDuplicateRules(List<Node> rules) {
    // remove duplicates
    final ruleCache = <String, Object>{};
    for (var i = rules.length - 1; i >= 0; i--) {
      final rule = rules[i];
      if (rule is! Declaration) continue;
      final name = rule.name as String;
      final known = ruleCache[name];
      if (known == null) {
        ruleCache[name] = rule;
        continue;
      }
      final texts = known is Declaration ? ruleCache[name] = {known.toCSS(_context)} : known as Set<String>;
      if (!texts.add(rule.toCSS(_context))) rules.removeAt(i);
    }
  }
}
