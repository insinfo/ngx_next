// Port of less.js `lib/less/tree/node.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../functions/function_registry.dart';
import '../js.dart';
import '../visitors/visitor.dart';
import 'declaration.dart';
import 'ruleset.dart';
import 'selector.dart';

/// The file of a node (upstream's `FileInfo`).
class FileInfo {
  const FileInfo({
    this.filename,
    this.rootpath,
    this.currentDirectory = '',
    this.rootFilename,
    this.entryPath = '',
    this.rewriteUrls = 0,
    this.reference = false,
  });

  /// The full resolved filename of the file.
  final String? filename;

  /// The path to prepend to the URLs of the file.
  final String? rootpath;

  /// The path to the current file, absolute.
  final String currentDirectory;

  /// The filename of the base file.
  final String? rootFilename;

  /// The absolute path to the entry file.
  final String entryPath;

  /// Whether to adjust the URLs to be relative.
  final int rewriteUrls;

  /// Whether the file should not be output, and only output the parts that are
  /// referenced.
  final bool reference;

  static const FileInfo none = FileInfo();
}

/// The line of a ruleset, for `dumpLineNumbers`.
typedef DebugInfo = ({int lineNumber, String? fileName});

/// Where CSS is written to.
abstract interface class CssOutput {
  void add(String? chunk, [FileInfo? fileInfo, int? index, bool mapLines]);
  bool get isEmpty;
}

class StringCssOutput implements CssOutput {
  final StringBuffer _out = StringBuffer();

  /// As upstream, adding an empty string counts.
  @override
  bool isEmpty = true;

  @override
  void add(String? chunk, [FileInfo? fileInfo, int? index, bool mapLines = false]) {
    isEmpty = false;
    if (chunk != null) _out.write(chunk);
  }

  @override
  String toString() => _out.toString();
}

/// The classes of nodes, with the names upstream has in messages.
enum NodeType {
  node(''),
  color('Color'),
  atRule('AtRule'),
  detachedRuleset('DetachedRuleset'),
  operation('Operation'),
  dimension('Dimension'),
  unit('Unit'),
  keyword('Keyword'),
  variable('Variable'),
  property('Property'),
  ruleset('Ruleset'),
  element('Element'),
  attribute('Attribute'),
  combinator('Combinator'),
  selector('Selector'),
  quoted('Quoted'),
  expression('Expression'),
  declaration('Declaration'),
  call('Call'),
  url('Url'),
  import('Import'),
  comment('Comment'),
  anonymous('Anonymous'),
  value('Value'),
  javascript('JavaScript'),
  assignment('Assignment'),
  condition('Condition'),
  queryInParens('QueryInParens'),
  paren('Paren'),
  media('Media'),
  container('Container'),
  unicodeDescriptor('UnicodeDescriptor'),
  negative('Negative'),
  extend('Extend'),
  variableCall('VariableCall'),
  namespaceValue('NamespaceValue'),
  mixinCall('MixinCall'),
  mixinDefinition('MixinDefinition');

  const NodeType(this.label);
  final String label;
}

/// The base of the nodes of the tree.
///
/// What upstream reads from any node (`value`, `noSpacing`...) is a member of
/// this class; [value] has the type of the node's (a string, a number, a node
/// or a list of nodes).
class Node {
  NodeType get type => NodeType.node;

  Node? parent;
  int? visibilityBlocks;
  bool? nodeVisible;
  Object? value;

  /// Upstream's `_index` and `_fileInfo`: see [index] and [fileInfo] for those
  /// of the node or of the one it is in.
  int? ownIndex;
  FileInfo? ownFileInfo;

  /// Whether the parts of an expression are printed without spaces; null when
  /// it was not decided.
  bool? noSpacing;

  /// Whether the node may be in the root of the stylesheet.
  bool get allowRoot => false;

  /// Whether the node has to be evaluated before the rest of its ruleset
  /// (definitions, which keep the frames around them).
  bool get evalFirst => false;

  void setParent(Node? node, Node parent) => node?.parent = parent;

  void setParents(List<Node>? nodes, Node parent) {
    if (nodes == null) return;
    for (var i = 0; i < nodes.length; i++) {
      nodes[i].parent = parent;
    }
  }

  int get index {
    Node? node = this;
    while (node != null) {
      final index = node.ownIndex;
      if (index != null && index != 0) return index;
      node = node.parent;
    }
    return 0;
  }

  FileInfo get fileInfo {
    Node? node = this;
    while (node != null) {
      final info = node.ownFileInfo;
      if (info != null) return info;
      node = node.parent;
    }
    return FileInfo.none;
  }

  bool get isRulesetLike => false;

  /// The rules of a block (upstream's `rules` of any node).
  List<Node>? get nodeRules => null;

  /// The functions visible in a frame.
  FunctionRegistry? get functionRegistry => null;

  String toCSS(Context context) {
    final output = StringCssOutput();
    genCSS(context, output);
    return output.toString();
  }

  void genCSS(Context context, CssOutput output) => output.add(value == null ? null : jsString(value));

  void accept(TreeVisitor visitor) {
    final value = this.value;
    if (value is Node) this.value = visitor.visit(value);
  }

  /// The value of the node. A [NodeArray] when upstream returns an array, and a
  /// [BoolNode] for a boolean.
  Node eval(Context context) => this;

  static double operate(String op, double a, double b) => switch (op) {
        '+' => a + b,
        '-' => a - b,
        '*' => a * b,
        '/' => a / b,
        _ => double.nan,
      };

  static double fround(Context? context, double value) {
    final precision = context?.numPrecision;
    if (precision == null) return value;
    if (value == value.truncateToDouble() && value.abs() < 1e15) return value;
    // add "epsilon" to ensure numbers like 1.000000005 (represented as 1.000000004999...) are properly rounded:
    return double.parse((value + 2e-16).toStringAsFixed(precision));
  }

  /// Whether [compareTo] is implemented.
  bool get isComparable => false;

  /// The order of this node and [other]; null when they are different but have
  /// no order.
  int? compareTo(Node other) => null;

  /// Returns
  /// -1: a < b
  /// 0: a = b
  /// 1: a > b
  /// and null for a != b.
  static int? compare(Node a, Node b) {
    if (a.isComparable &&
        // for "symmetric results" force toCSS-based comparison
        // of Quoted or Anonymous if either value is one of those
        !(b.type == NodeType.quoted || b.type == NodeType.anonymous)) {
      return a.compareTo(b);
    } else if (b.isComparable) {
      final result = b.compareTo(a);
      return result == null ? null : -result;
    } else if (a.type != b.type) {
      return null;
    }

    final aValue = a.value;
    final bValue = b.value;
    if (aValue is! List<Node>) {
      return aValue == bValue ? 0 : null;
    }
    if (bValue is! List<Node>) {
      return null;
    }
    if (aValue.length != bValue.length) {
      return null;
    }
    for (var i = 0; i < aValue.length; i++) {
      if (compare(aValue[i], bValue[i]) != 0) return null;
    }
    return 0;
  }

  bool get blocksVisibility => (visibilityBlocks ?? 0) != 0;

  void addVisibilityBlock() => visibilityBlocks = (visibilityBlocks ?? 0) + 1;

  void removeVisibilityBlock() => visibilityBlocks = (visibilityBlocks ?? 0) - 1;

  void ensureVisibility() => nodeVisible = true;

  void ensureInvisibility() => nodeVisible = false;

  bool get isVisible => nodeVisible ?? false;

  /// Upstream's `copyVisibilityInfo(node.visibilityInfo())`.
  void copyVisibility(Node node) {
    visibilityBlocks = node.visibilityBlocks;
    nodeVisible = node.nodeVisible;
  }

  // What the frames of a context are asked for. Those of the imports have nodes
  // without variables: upstream fails there, and leaves the import to the
  // browser.

  Declaration? findVariable(String name) => jsTypeError('frame.variable is not a function');

  List<Declaration>? findProperty(String name) => jsTypeError('frame.property is not a function');

  List<MixinMatch> findMixins(Selector selector, {Ruleset? self, bool Function(Ruleset rule)? filter}) =>
      jsTypeError('context.frames[i].find is not a function');

  /// The node with `!important` in its declarations.
  Node makeImportant() => this;

  /// As the string of a JavaScript object, which is what upstream writes where
  /// a node is taken for a string.
  @override
  String toString() => '[object Object]';
}

/// An array, where upstream's `eval` returns one instead of a node (the rules
/// of a mixin call or of an import).
class NodeArray extends Node {
  NodeArray(this.nodes);
  final List<Node> nodes;

  @override
  bool get allowRoot => true;

  @override
  void genCSS(Context context, CssOutput output) => jsTypeError('value[i].genCSS is not a function');

  @override
  void accept(TreeVisitor visitor) {}
}

/// A boolean, where upstream's `eval` returns one instead of a node (that of a
/// condition).
class BoolNode extends Node {
  BoolNode(this.isTrue);
  final bool isTrue;

  @override
  bool get allowRoot => true;

  /// Whether the result of an `eval` is truthy.
  static bool truthy(Node node) => node is! BoolNode || node.isTrue;

  @override
  void genCSS(Context context, CssOutput output) => jsTypeError('value[i].genCSS is not a function');
}

/// A missing element of an array: that of the `@arguments` of a parameter that
/// is a pattern. The visitors remove it.
class HoleNode extends Node {
  @override
  void genCSS(Context context, CssOutput output) => jsUndefined('genCSS');

  @override
  void accept(TreeVisitor visitor) {}
}

/// The value of a variable that was declared without one (`@a: ;`), which
/// upstream only notices when the variable is used.
class MissingNode extends Node {
  @override
  Node eval(Context context) => jsTypeError("Cannot read properties of null (reading 'eval')");

  @override
  void genCSS(Context context, CssOutput output) => jsTypeError("Cannot read properties of null (reading 'genCSS')");
}

/// What a frame has for the selector of a mixin call.
class MixinMatch {
  MixinMatch(this.rule, this.path);
  final Ruleset rule;

  /// The namespaces of the mixin, from the inside out.
  final List<Ruleset> path;
}
