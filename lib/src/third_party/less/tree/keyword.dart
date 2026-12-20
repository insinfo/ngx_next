// Port of less.js `lib/less/tree/keyword.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../less_error.dart';
import 'node.dart';

class Keyword extends Node {
  Keyword(String value) {
    this.value = value;
  }

  static final Keyword yes = Keyword('true');
  static final Keyword no = Keyword('false');

  @override
  NodeType get type => NodeType.keyword;

  @override
  void genCSS(Context context, CssOutput output) {
    if (value == '%') throw LessError(type: 'Syntax', message: 'Invalid % without number');
    output.add(value as String);
  }
}
