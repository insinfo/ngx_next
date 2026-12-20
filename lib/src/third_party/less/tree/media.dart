// Port of less.js `lib/less/tree/media.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import 'nested_at_rule.dart';
import 'node.dart';

class Media extends NestableAtRule {
  Media(super.rules, super.features, {super.index, super.fileInfo});

  @override
  NodeType get type => NodeType.media;

  @override
  void genCSS(Context context, CssOutput output) {
    output.add('@media ', ownFileInfo, ownIndex);
    features!.genCSS(context, output);
    outputRuleset(context, output, rules!);
  }

  @override
  Node eval(Context context) =>
      evalInto(Media(null, <Node>[], index: ownIndex, fileInfo: ownFileInfo)..copyVisibility(this), context);
}
