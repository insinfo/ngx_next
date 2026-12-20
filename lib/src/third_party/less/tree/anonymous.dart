// Port of less.js `lib/less/tree/anonymous.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../js.dart';
import 'node.dart';

/// A piece of CSS that is not looked into: a string, or (in the variables that
/// hold a mixin call) a list of nodes.
class Anonymous extends Node {
  Anonymous(Object? value, {int? index, FileInfo? fileInfo, this.mapLines = false, this.rulesetLike = false}) {
    this.value = value;
    ownIndex = index;
    ownFileInfo = fileInfo;
  }

  @override
  NodeType get type => NodeType.anonymous;

  final bool mapLines;
  final bool rulesetLike;

  /// Whether the value is CSS, not Less that can be parsed.
  bool preventReparse = false;

  @override
  bool get allowRoot => true;

  @override
  Node eval(Context context) =>
      Anonymous(value, index: ownIndex, fileInfo: ownFileInfo, mapLines: mapLines, rulesetLike: rulesetLike)
        ..copyVisibility(this)
        ..preventReparse = preventReparse;

  @override
  bool get isComparable => true;

  @override
  int? compareTo(Node other) => toCSS(Context()) == other.toCSS(Context()) ? 0 : null;

  @override
  bool get isRulesetLike => rulesetLike;

  @override
  void genCSS(Context context, CssOutput output) {
    final value = this.value;
    nodeVisible = value != null && value != '';
    if (nodeVisible!) output.add(value is String ? value : jsString(value), ownFileInfo, ownIndex, mapLines);
  }
}
