// Port of less.js `lib/less/tree/attribute.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../js.dart';
import 'node.dart';

/// `[key op value cif]`, where the key and the value are a string or a node.
class Attribute extends Node {
  Attribute(this.key, this.op, Object? value, this.cif) {
    this.value = value;
  }

  @override
  NodeType get type => NodeType.attribute;

  final Object key;
  final String? op;

  /// The case-sensitivity flag.
  final String? cif;

  @override
  Node eval(Context context) {
    final key = this.key;
    final value = this.value;
    return Attribute(key is Node ? key.eval(context) : key, op, value is Node ? value.eval(context) : value, cif);
  }

  @override
  void genCSS(Context context, CssOutput output) => output.add(toCSS(context));

  @override
  String toCSS(Context context) {
    final key = this.key;
    var text = key is Node ? key.toCSS(context) : key as String;
    if (op != null) {
      final value = this.value;
      if (value == null) jsTypeError("Cannot read properties of null (reading 'toCSS')");
      text += op!;
      text += value is Node ? value.toCSS(context) : value as String;
    }
    if (cif != null) text = '$text $cif';
    return '[$text]';
  }
}
