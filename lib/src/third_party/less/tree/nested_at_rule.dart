// Port of less.js `lib/less/tree/nested-at-rule.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../js.dart';
import '../visitors/visitor.dart';
import 'anonymous.dart';
import 'atrule.dart';
import 'expression.dart';
import 'node.dart';
import 'paren.dart';
import 'ruleset.dart';
import 'selector.dart';
import 'value.dart';

final RegExp _endOfToken = RegExp(r'[\s(]');

/// Whether a fragment of a media query has a media type (`screen`).
bool _startsWithMediaType(Node fragment) {
  Object? head;
  if (fragment.type == NodeType.keyword || fragment.type == NodeType.anonymous) {
    head = fragment.value;
  } else if (fragment is Expression) {
    final parts = [
      for (final part in fragment.nodes)
        if (part.value != null) part.value
    ];
    var i = 0;
    if (parts.isNotEmpty) {
      final first = jsString(parts[0]).toLowerCase();
      if (first == 'not' || first == 'only') i++;
    }
    head = i < parts.length ? parts[i] : null;
  }
  if (head is! String || head.isEmpty) return false;
  // Inspect only the first token. A media type is a bare identifier; a feature
  // condition begins with '(' - e.g. an escaped ~"(max-width: 1px)" is an
  // Anonymous whose whole value is "(max-width: 1px)", which is not a media type.
  final text = head.trim();
  final end = text.indexOf(_endOfToken);
  final firstToken = (end == -1 ? text : text.substring(0, end)).toLowerCase();
  return firstToken.isNotEmpty && firstToken != 'and' && firstToken != 'or';
}

/// The base of [Media] and [Container]: the rules that bubble up to the root,
/// with their features joined to those of the rules around them.
abstract class NestableAtRule extends AtRule {
  /// [features] is a node or a list of nodes.
  NestableAtRule(List<Node>? rules, Object? features, {int? index, FileInfo? fileInfo})
      : super.nestable(index, fileInfo) {
    final selectors = Selector.createEmptySelectors(index, fileInfo);
    this.features = features is List<Node> ? Value(features) : Value([features as Node]);
    this.rules = [Ruleset(selectors, rules)..allowImports = true];
    setParents(selectors, this);
    setParent(this.features, this);
    setParents(this.rules, this);
  }

  Node? features;

  @override
  bool get isRulesetLike => true;

  @override
  void accept(TreeVisitor visitor) {
    if (features != null) features = visitor.visit(features);
    if (rules != null) rules = visitor.visitArray(rules!);
  }

  /// Evaluates the features and the rules into [result], a new node.
  Node evalInto(NestableAtRule result, Context context) {
    if (context.mediaBlocks == null) {
      context.mediaBlocks = [];
      context.mediaPath = [];
    }
    final block = rules![0] as Ruleset;
    if (debugInfo != null) {
      block.debugInfo = debugInfo;
      result.debugInfo = debugInfo;
    }
    result.features = features!.eval(context);
    context.mediaPath!.add(result);
    context.mediaBlocks!.add(result);
    final registry = context.frames[0].functionRegistry;
    if (registry != null) block.functionRegistry = registry.inherit();
    context.frames.insert(0, block);
    result.rules = [block.eval(context)];
    context.frames.removeAt(0);
    context.mediaPath!.removeLast();
    return context.mediaPath!.isEmpty ? result._evalTop(context) : result._evalNested(context);
  }

  void _evalFunction() {
    final values = features?.value;
    if (values is! List<Node>) return;
    for (var i = 0; i + 1 < values.length; i++) {
      final node = values[i];
      if ((node.type == NodeType.keyword || node.type == NodeType.variable) && node.noSpacing != false) {
        final paren = values[i + 1];
        if (paren is Paren && paren.noSpacing == true) {
          values[i] = Expression([node, paren], noSpacing: true);
          values.removeAt(i + 1);
        }
      }
    }
  }

  Node _evalTop(Context context) {
    _evalFunction();
    Node result = this;
    // Render all dependent Media blocks.
    if (context.mediaBlocks!.length > 1) {
      result = Ruleset(Selector.createEmptySelectors(index, fileInfo), context.mediaBlocks)
        ..copyVisibility(this)
        ..parent = this;
    }
    context.mediaBlocks = null;
    context.mediaPath = null;
    return result;
  }

  Node _evalNested(Context context) {
    _evalFunction();
    final path = <List<Node>>[];
    // Extract the media-query conditions separated with `,` (OR).
    for (final rule in [...context.mediaPath!, this]) {
      if (rule.type != type) {
        context.mediaBlocks!.remove(this);
        return this;
      }
      final features = (rule as NestableAtRule).features!;
      path.add(features is Value ? features.nodes : [features]);
    }

    // Trace all permutations to generate the resulting media-query.
    //
    // (a, b and c) with nested (d, e) ->
    //    a and d
    //    a and e
    //    b and c and d
    //    b and c and e
    features = Value([
      for (final fragments in _permute(path)) Expression(_join(fragments)),
    ]);
    setParent(features, this);

    // Fake a tree-node that doesn't output anything.
    return Ruleset([], []);
  }

  static List<Node> _join(List<Node> fragments) {
    // A media type nested inside conditions must move ahead of them
    // so the flattened query stays valid (issue #3694, #3764).
    final types = fragments.where(_startsWithMediaType).toList();
    if (types.isNotEmpty && types.length < fragments.length) {
      fragments = [...types, ...fragments.where((f) => !_startsWithMediaType(f))];
    }
    return [
      for (var i = 0; i < fragments.length; i++) ...[
        if (i > 0) Anonymous('and'),
        fragments[i],
      ],
    ];
  }

  static List<List<Node>> _permute(List<List<Node>> lists) {
    if (lists.length == 1) {
      return [
        for (final node in lists[0]) [node]
      ];
    }
    return [
      for (final rest in _permute(lists.sublist(1)))
        for (final node in lists[0]) [node, ...rest],
    ];
  }

  void bubbleSelectors(List<Selector>? selectors) {
    if (selectors == null) return;
    rules = [
      Ruleset([...selectors], [rules![0]])
    ];
    setParents(rules, this);
  }
}
