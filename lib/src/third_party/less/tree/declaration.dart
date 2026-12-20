// Port of less.js `lib/less/tree/declaration.js`. Apache License 2.0, see LICENSE.

import '../constants.dart';
import '../contexts.dart';
import '../js.dart';
import '../less_error.dart';
import 'anonymous.dart';
import 'keyword.dart';
import 'node.dart';
import 'value.dart';

class Declaration extends Node {
  Declaration(this.name, Node value,
      {String? important, this.merge, int? index, FileInfo? fileInfo, this.inline = false, bool? variable})
      : important = important == null || important.isEmpty ? '' : ' ${important.trim()}',
        variable = variable ?? (name is String && name.startsWith('@')) {
    // The rules of a mixin call assigned to a variable.
    this.value = value is NodeArray ? Value([Anonymous(value.nodes)]) : value;
    ownIndex = index;
    ownFileInfo = fileInfo;
    setParent(valueNode, this);
  }

  @override
  NodeType get type => NodeType.declaration;

  /// A string, or the list of nodes (keywords, variables...) of a name that was
  /// not evaluated.
  final Object name;
  Node get valueNode => value as Node;

  /// With a leading space, or empty.
  String important;

  /// `+` or `+_` in the declarations that are merged with others.
  String? merge;
  bool get isMerged => merge != null && merge!.isNotEmpty;
  final bool inline;
  final bool variable;

  /// Whether the value was parsed, see `Ruleset.parseValue`.
  bool parsed = false;

  @override
  bool get allowRoot => true;

  @override
  void genCSS(Context context, CssOutput output) {
    output.add('${jsString(name)}${context.compress ? ':' : ': '}', fileInfo, index);
    try {
      valueNode.genCSS(context, output);
    } on LessError catch (e) {
      e.index = ownIndex;
      e.filename = ownFileInfo?.filename;
      rethrow;
    }
    output.add(important + (inline || (context.lastRule && context.compress) ? '' : ';'), ownFileInfo, ownIndex);
  }

  @override
  Node eval(Context context) {
    var name = this.name;
    bool? variable = this.variable;
    if (name is List<Node>) {
      // expand 'primitive' name directly to get
      // things faster (~10% for benchmark.less):
      name = name.length == 1 && name[0] is Keyword ? name[0].value! : _evalName(context, name);
      variable = false; // never treat expanded interpolation as new variable name
    }

    // @todo remove when parens-division is default
    final prevMath = context.math;
    final mathBypass = name == 'font' && context.math == LessMath.always;
    if (mathBypass) context.math = LessMath.parensDivision;
    try {
      context.importantScope.add(ImportantScope());
      final evaldValue = valueNode.eval(context);

      // A mixin call used as a property value (without a lookup) evaluates
      // to its ruleset, which arrives here as an array of rules; without
      // this guard it renders as `[object Object]`.
      if (!this.variable && (evaldValue.type == NodeType.detachedRuleset || evaldValue is NodeArray)) {
        throw LessError(
            message: 'Rulesets cannot be evaluated on a property.', index: index, filename: fileInfo.filename);
      }
      var important = this.important;
      final importantResult = context.importantScope.removeLast();
      if (important.isEmpty) important = importantResult.important ?? '';
      return Declaration(name, evaldValue,
          important: important, merge: merge, index: index, fileInfo: fileInfo, inline: inline, variable: variable);
    } on LessError catch (e) {
      if (e.index == null) {
        e.index = index;
        e.filename = fileInfo.filename;
      }
      rethrow;
    } finally {
      if (mathBypass) context.math = prevMath;
    }
  }

  static String _evalName(Context context, List<Node> name) {
    final output = StringCssOutput();
    for (final particle in name) {
      particle.eval(context).genCSS(context, output);
    }
    return output.toString();
  }

  @override
  Node makeImportant() => Declaration(name, valueNode,
      important: '!important', merge: merge, index: index, fileInfo: fileInfo, inline: inline);
}
