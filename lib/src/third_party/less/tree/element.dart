// Port of less.js `lib/less/tree/element.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../visitors/visitor.dart';
import 'combinator.dart';
import 'node.dart';
import 'paren.dart';

class Element extends Node {
  /// [value] is a string or a node.
  Element(this.combinator, Object? value, {this.isVariable = false, int? index, FileInfo? fileInfo}) {
    this.value = value is String ? value.trim() : value ?? '';
    ownIndex = index;
    ownFileInfo = fileInfo;
    combinator.parent = this;
  }

  @override
  NodeType get type => NodeType.element;

  Combinator combinator;
  final bool isVariable;

  @override
  void accept(TreeVisitor visitor) {
    final value = this.value;
    combinator = visitor.visit(combinator) as Combinator;
    if (value is Node) this.value = visitor.visit(value);
  }

  @override
  Element eval(Context context) {
    final value = this.value;
    return Element(combinator, value is Node ? value.eval(context) : value,
        isVariable: isVariable, index: index, fileInfo: fileInfo)
      ..copyVisibility(this);
  }

  @override
  void genCSS(Context context, CssOutput output) => output.add(toCSS(context), fileInfo, index);

  @override
  String toCSS(Context context) {
    final value = this.value;
    final String text;
    if (value is Node) {
      final firstSelector = context.firstSelector;
      // selector in parens should not be affected by outer selector
      // flags (breaks only interpolated selectors - see #1973)
      if (value is Paren) context.firstSelector = true;
      text = value.toCSS(context);
      context.firstSelector = firstSelector;
    } else {
      text = value as String;
    }
    if (text.isEmpty && combinator.text.startsWith('&')) return '';
    return combinator.toCSS(context) + text;
  }
}
