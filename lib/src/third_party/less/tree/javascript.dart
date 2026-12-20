// Port of less.js `lib/less/tree/javascript.js` and `js-eval-node.js`. Apache
// License 2.0, see LICENSE.

import '../contexts.dart';
import '../less_error.dart';
import 'node.dart';

/// Inline JavaScript: `` `1 + 1` ``.
///
/// TODO(less): evaluating it needs a JavaScript engine, which neither Dart nor
/// this package have: it is an error even when `javascriptEnabled` is set (as
/// it is not by default, in Less and in the Angular CLI).
class JavaScript extends Node {
  JavaScript(this.expression, {required this.escaped, int? index, FileInfo? fileInfo}) {
    ownIndex = index;
    ownFileInfo = fileInfo;
  }

  @override
  NodeType get type => NodeType.javascript;

  final String expression;
  final bool escaped;

  @override
  Node eval(Context context) => throw LessError(
      message: context.javascriptEnabled
          ? 'Inline JavaScript is not supported: this compiler cannot run `$expression`.'
          : 'Inline JavaScript is not enabled. Is it set in your options?',
      filename: fileInfo.filename,
      index: index);
}
