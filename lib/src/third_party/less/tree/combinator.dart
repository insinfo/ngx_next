// Port of less.js `lib/less/tree/combinator.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import 'node.dart';

class Combinator extends Node {
  Combinator(String? value) {
    this.value = value == ' ' ? ' ' : value?.trim() ?? '';
  }

  @override
  NodeType get type => NodeType.combinator;

  String get text => value as String;

  bool get emptyOrWhitespace => value == '' || value == ' ';

  @override
  void genCSS(Context context, CssOutput output) => output.add(toCSS(context));

  @override
  String toCSS(Context context) {
    final value = text;
    return context.compress || value.isEmpty || value == ' ' || value == '|' ? value : ' $value ';
  }
}
