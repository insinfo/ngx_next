// Port of less.js `lib/less/tree/detached-ruleset.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../visitors/visitor.dart';
import 'node.dart';

class DetachedRuleset extends Node {
  DetachedRuleset(this.ruleset, [this.frames]) {
    setParent(ruleset, this);
  }

  @override
  NodeType get type => NodeType.detachedRuleset;

  Node? ruleset;
  final List<Node>? frames;

  @override
  bool get evalFirst => true;

  @override
  void accept(TreeVisitor visitor) => ruleset = visitor.visit(ruleset);

  @override
  Node eval(Context context) => DetachedRuleset(ruleset, frames ?? [...context.frames]);

  Node callEval(Context context) {
    final frames = this.frames;
    return ruleset!.eval(frames == null ? context : Context.eval(context, [...frames, ...context.frames]));
  }
}
