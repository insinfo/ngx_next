// Port of less.js `lib/less/transform-tree.js`. Apache License 2.0, see LICENSE.
//
// TODO(less): the visitors of plugins, which are JavaScript, and the option
// `variables` (variables as nodes, for the users of the API of less.js).

import 'contexts.dart';
import 'tree/ruleset.dart';
import 'visitors/extend_visitor.dart';
import 'visitors/join_selector_visitor.dart';
import 'visitors/set_tree_visibility_visitor.dart';
import 'visitors/to_css_visitor.dart';

/// Evaluates [root] into the tree that is written as CSS.
Ruleset transformTree(Ruleset root, Context context) {
  final evald = root.eval(context);
  JoinSelectorVisitor().run(evald);
  SetTreeVisibilityVisitor(visible: true).run(evald);
  ExtendVisitor(context.logger).run(evald);
  ToCSSVisitor(Context(compress: context.compress)).run(evald);
  return evald;
}
