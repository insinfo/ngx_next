// Port of less.js `lib/less/tree/quoted.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../parser/lookup_pattern.dart';
import 'interpolated_variable.dart';
import 'node.dart';

class Quoted extends Node {
  Quoted(this.quote, String value, {this.escaped = true, int? index, FileInfo? fileInfo}) {
    this.value = value;
    ownIndex = index;
    ownFileInfo = fileInfo;
  }

  @override
  NodeType get type => NodeType.quoted;

  /// The quote, or an empty string.
  final String quote;

  /// Whether it is written without its quotes.
  final bool escaped;

  /// What refers to a variable or to a property in the string, in the first
  /// group that matches. Wider in the values that are not parsed.
  RegExp? _variables;
  RegExp? _properties;

  static final RegExp _looseVariables = RegExp('@($variableWithLookups)|@\\{($variableWithLookups)\\}');
  static final RegExp _looseProperties = RegExp(r'\$([\w-]+)|\$\{([\w-]+)\}');

  /// Replaces `@name` and `$name` too, as in an expression.
  void allowBareReferences() {
    _variables = _looseVariables;
    _properties = _looseProperties;
  }

  @override
  bool get allowRoot => escaped;

  String get text => value as String;

  @override
  void genCSS(Context context, CssOutput output) {
    if (!escaped) output.add(quote, fileInfo, index);
    output.add(text);
    if (!escaped) output.add(quote);
  }

  bool get containsVariables => text.contains('@') && (_variables ?? variableInterpolation).hasMatch(text);

  bool get containsProperties => text.contains(r'$') && (_properties ?? propertyInterpolation).hasMatch(text);

  @override
  Node eval(Context context) {
    String replace(String text, RegExp pattern, Node Function(String raw, int? index, FileInfo? fileInfo) resolve) {
      while (true) {
        final replaced = text.replaceAllMapped(pattern, (m) {
          final v = resolve(m[1] ?? m[2]!, index, fileInfo).eval(context);
          return v is Quoted ? v.text : v.toCSS(context);
        });
        if (replaced == text) return text;
        text = replaced;
      }
    }

    var text = this.text;
    if (text.contains('@')) text = replace(text, _variables ?? variableInterpolation, resolveInterpolatedVariable);
    if (text.contains(r'$')) text = replace(text, _properties ?? propertyInterpolation, resolveInterpolatedProperty);
    return Quoted(quote, text, escaped: escaped, index: index, fileInfo: fileInfo);
  }

  @override
  bool get isComparable => true;

  @override
  int? compareTo(Node other) {
    // when comparing quoted strings allow the quote to differ
    if (other is Quoted && !escaped && !other.escaped) return text.compareTo(other.text).sign;
    return toCSS(Context()) == other.toCSS(Context()) ? 0 : null;
  }
}
