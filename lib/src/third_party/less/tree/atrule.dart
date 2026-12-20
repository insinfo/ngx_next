// Port of less.js `lib/less/tree/atrule.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../js.dart';
import '../visitors/visitor.dart';
import 'declaration.dart';
import 'extend.dart';
import 'merge_rules.dart';
import 'node.dart';
import 'ruleset.dart';
import 'selector.dart';

class AtRule extends Node {
  /// [block] is a [Ruleset], or its evaluated rules (a list).
  AtRule(this.name, Node? value, Object? block,
      {int? index, FileInfo? fileInfo, this.debugInfo, this.isRooted = false}) {
    this.value = value;
    ownIndex = index;
    ownFileInfo = fileInfo;
    if (block == null) return;
    if (block is List<Node>) {
      var allRulesetDeclarations = true;
      for (final rule in block) {
        if (rule.type == NodeType.ruleset && rule.nodeRules != null) {
          allRulesetDeclarations = allRulesetDeclarations && declarationsBlock(rule.nodeRules!, mergeable: true);
        }
      }
      if (declarationsBlock(block) && !isRooted) {
        simpleBlock = true;
        declarations = block;
      } else if (allRulesetDeclarations && block.length == 1 && !isRooted && value == null) {
        simpleBlock = true;
        declarations = block[0].nodeRules ?? block;
      } else {
        rules = block;
      }
    } else {
      final ruleset = block as Ruleset;
      if (declarationsBlock(ruleset.rules!) && !isRooted && value == null) {
        simpleBlock = true;
        declarations = ruleset.rules;
      } else {
        rules = [ruleset];
        ruleset.selectors = Selector.createEmptySelectors(index, fileInfo);
      }
    }
    if (!simpleBlock) {
      for (final rule in rules!) {
        if (rule is Ruleset) rule.allowImports = true;
      }
    }
    setParents(declarations, this);
    setParents(rules, this);
  }

  /// For the rules with their own way to set the fields.
  AtRule.nestable(int? index, FileInfo? fileInfo)
      : name = '',
        isRooted = false {
    ownIndex = index;
    ownFileInfo = fileInfo;
  }

  @override
  NodeType get type => NodeType.atRule;

  final String name;

  /// The rules of the block, or its declarations when it has nothing else.
  List<Node>? rules;
  List<Node>? declarations;
  bool simpleBlock = false;
  final bool isRooted;
  DebugInfo? debugInfo;

  /// Set by the extend visitor.
  List<Extend> allExtends = const [];

  @override
  bool get allowRoot => true;

  @override
  List<Node>? get nodeRules => rules;

  static bool declarationsBlock(List<Node> rules, {bool mergeable = false}) {
    for (final node in rules) {
      if (node is Declaration) {
        if (!mergeable && node.isMerged) return false;
      } else if (node.type != NodeType.comment) {
        return false;
      }
    }
    return true;
  }

  @override
  void accept(TreeVisitor visitor) {
    final value = this.value;
    if (rules != null) {
      rules = visitor.visitArray(rules!);
    } else if (declarations != null) {
      declarations = visitor.visitArray(declarations!);
    }
    if (value != null) this.value = visitor.visit(value as Node);
  }

  @override
  bool get isRulesetLike => rules != null || !isCharset;

  bool get isCharset => name == '@charset';

  @override
  void genCSS(Context context, CssOutput output) {
    output.add(name, fileInfo, index);
    final value = this.value;
    if (value != null) {
      output.add(' ');
      (value as Node).genCSS(context, output);
    }
    final rules = this.rules ?? declarations;
    if (rules != null) {
      outputRuleset(context, output, rules);
    } else {
      output.add(';');
    }
  }

  @override
  Node eval(Context context) {
    // media stored inside other atrule should not bubble over it
    // backpup media bubbling information
    final mediaPathBackup = context.mediaPath;
    final mediaBlocksBackup = context.mediaBlocks;
    // deleted media bubbling information
    context.mediaPath = [];
    context.mediaBlocks = [];

    final value = (this.value as Node?)?.eval(context);
    var rules = this.rules ?? declarations;
    if (rules != null) {
      rules = _evalRoot(context, rules);
      final first = rules[0].nodeRules;
      if (first != null &&
          first.isNotEmpty &&
          declarationsBlock(first, mergeable: true) &&
          !isRooted &&
          value == null) {
        mergeRules(first);
        rules = first;
        for (final rule in rules) {
          if (rule is Declaration) rule.merge = null;
        }
      }
      if (simpleBlock) rules = [for (final rule in rules) rule.eval(context)];
    }

    // restore media bubbling information
    context.mediaPath = mediaPathBackup;
    context.mediaBlocks = mediaBlocksBackup;
    return AtRule(name, value, rules, index: index, fileInfo: fileInfo, debugInfo: debugInfo, isRooted: isRooted)
      ..copyVisibility(this);
  }

  List<Node> _evalRoot(Context context, List<Node> rules) {
    var ampersandCount = 0;
    var noAmpersandCount = 0;
    var noAmpersands = true;

    if (!simpleBlock) rules = [rules[0].eval(context)];

    // Whether all the elements of the selectors seen so far are `&`.
    var hasSelectors = false;
    var allAmpersands = true;
    for (final frame in context.frames) {
      if (frame is Ruleset &&
          frame.type == NodeType.ruleset &&
          (frame.rules?.isNotEmpty ?? false) &&
          frame.root != true &&
          (frame.selectors?.isNotEmpty ?? false)) {
        hasSelectors = true;
        allAmpersands = allAmpersands &&
            frame.selectors!.every((s) => s.elements.isNotEmpty && s.elements.every((e) => e.value == '&'));
      }
      if (hasSelectors) {
        if (allAmpersands) {
          noAmpersands = false;
          noAmpersandCount++;
        } else {
          ampersandCount++;
        }
      }
    }

    final mixedAmpersands = ampersandCount > 0 && noAmpersandCount > 0 && !noAmpersands;
    if ((isRooted && ampersandCount > 0 && noAmpersandCount == 0 && noAmpersands) || !mixedAmpersands) {
      if (rules.isEmpty) jsTypeError("Cannot set properties of undefined (setting 'root')");
      final first = rules[0];
      if (first is Ruleset) first.root = true;
    }
    return rules;
  }

  @override
  Declaration? findVariable(String name) {
    // assuming that there is only one rule at this point - that is how parser constructs the rule
    return rules?[0].findVariable(name);
  }

  @override
  List<MixinMatch> findMixins(Selector selector, {Ruleset? self, bool Function(Ruleset rule)? filter}) {
    // assuming that there is only one rule at this point - that is how parser constructs the rule
    return (rules ?? jsUndefined('length'))[0].findMixins(selector, self: self, filter: filter);
  }

  void outputRuleset(Context context, CssOutput output, List<Node> rules) {
    context.tabLevel++;

    // Compressed
    if (context.compress) {
      output.add('{');
      for (final rule in rules) {
        rule.genCSS(context, output);
      }
      output.add('}');
      context.tabLevel--;
      return;
    }

    // Non-compressed
    final tabSetStr = '\n${'  ' * (context.tabLevel - 1)}';
    final tabRuleStr = '$tabSetStr  ';
    if (rules.isEmpty) {
      output.add(' {$tabSetStr}');
    } else {
      output.add(' {$tabRuleStr');
      rules[0].genCSS(context, output);
      for (var i = 1; i < rules.length; i++) {
        output.add(tabRuleStr);
        rules[i].genCSS(context, output);
      }
      output.add('$tabSetStr}');
    }
    context.tabLevel--;
  }
}
