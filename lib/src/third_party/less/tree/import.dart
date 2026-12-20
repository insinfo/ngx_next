// Port of less.js `lib/less/tree/import.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../js.dart';
import '../less_error.dart';
import '../visitors/visitor.dart';
import 'anonymous.dart';
import 'expression.dart';
import 'media.dart';
import 'node.dart';
import 'paren.dart';
import 'quoted.dart';
import 'ruleset.dart';
import 'url.dart';

/// The options of an import: `@import (optional, reference) "foo";`
class ImportOptions {
  /// `less` (true) or `css` (false).
  bool? less;

  /// `multiple` (true) or `once` (false).
  bool multiple = false;
  bool inline = false;
  bool reference = false;
  bool optional = false;

  // TODO(less): `isPlugin` and `pluginArgs`: see the parser's `plugin`.
}

/// CSS `@import` node
///
/// The general strategy here is that we don't want to wait for the parsing to
/// be completed, before we start importing the file. That's because in the
/// context of a browser, most of the time will be spent waiting for the server
/// to respond.
///
/// On creation, we push the import path to our import queue, though this is in
/// the parser (here: the import visitor). When the file is fetched and parsed,
/// [root] is set.
class Import extends Node {
  Import(this.path, this.features, this.options, {int? index, FileInfo? fileInfo}) {
    ownIndex = index;
    ownFileInfo = fileInfo;
    if (options.less != null || options.inline) {
      css = options.less != true || options.inline;
    } else if (_css.hasMatch(pathText ?? '')) {
      css = true;
    }
    setParent(features, this);
    setParent(path, this);
  }

  static final RegExp _css = RegExp(r'[#.&?]css([?;].*)?$');

  @override
  NodeType get type => NodeType.import;

  final ImportOptions options;
  Node? path;
  Node? features;

  /// Whether it is left as an import of CSS; null when it is not known yet.
  bool? css;
  bool? _layerCss;

  /// The [Ruleset] of the file, or its text in an `inline` import.
  Object? root;
  String? importedFilename;

  /// Whether the file is not output here, as it was imported before.
  bool skip = false;

  /// As [skip], when it is only known at the evaluation.
  bool Function()? skipWhen;
  LessError? error;

  @override
  bool get allowRoot => true;

  @override
  void accept(TreeVisitor visitor) {
    if (features != null) features = visitor.visit(features);
    path = visitor.visit(path);
    final root = this.root;
    if (!options.inline && root is Node) this.root = visitor.visit(root);
  }

  @override
  void genCSS(Context context, CssOutput output) {
    if (css == true && !(path!.ownFileInfo ?? jsUndefined('reference')).reference) {
      output.add('@import ', ownFileInfo, ownIndex);
      path!.genCSS(context, output);
      if (features != null) {
        output.add(' ');
        features!.genCSS(context, output);
      }
      output.add(';');
    }
  }

  Node get _pathNode {
    final path = this.path!;
    return path is Url ? path.value as Node : path;
  }

  /// The path, when it is a string.
  String? get pathText {
    final value = _pathNode.value;
    return value is String ? value : null;
  }

  bool get isVariableImport {
    final path = _pathNode;
    return path is! Quoted || path.containsVariables;
  }

  Import evalForImport(Context context) =>
      Import(_pathNode.eval(context), features, options, index: ownIndex ?? 0, fileInfo: ownFileInfo)
        ..copyVisibility(this);

  Node evalPath(Context context) {
    final path = this.path!.eval(context);
    if (path is! Url) {
      // Add the rootpath if the URL requires a rewrite
      final text = path.value;
      if (ownFileInfo != null && text is String && text.isNotEmpty && context.pathRequiresRewrite(text)) {
        path.value = context.rewritePath(text, ownFileInfo!.rootpath);
      } else {
        path.value = context.normalizePathOf(text);
      }
    }
    return path;
  }

  /// A [NodeArray] with the rules of the file, or a node.
  @override
  Node eval(Context context) {
    final result = _doEval(context);
    if (options.reference || blocksVisibility) {
      if (result is NodeArray) {
        for (final node in result.nodes) {
          node.addVisibilityBlock();
        }
      } else {
        result.addVisibilityBlock();
      }
    }
    return result;
  }

  static bool _isLayer(List<Node> features) {
    final name = features[0];
    return name.type == NodeType.keyword && name.value == 'layer' && features[1] is Paren;
  }

  /// The parts of the query at [features], when there are some.
  static List<Node>? _parts(List<Node> features) {
    final value = features[0].value;
    return value is List<Node> && value.length >= 2 ? value : null;
  }

  /// Moves `layer` and its name into one expression.
  static void _joinLayer(List<Node> parts) {
    final layer = Expression(parts.sublist(0, 2), noSpacing: true);
    parts
      ..[0] = layer
      ..removeAt(1);
  }

  Node _doEval(Context context) {
    final features = this.features?.eval(context);
    if (skipWhen != null) {
      skip = skipWhen!();
      skipWhen = null;
    }
    if (skip) return NodeArray([]);

    final own = this.features?.value;
    final ownFeatures = own is List<Node> && own.isNotEmpty ? own : null;
    if (ownFeatures != null && ownFeatures[0] is Expression) {
      final parts = _parts(ownFeatures);
      if (parts != null && _isLayer(parts)) css = false;
    }

    final root = this.root;
    if (options.inline) {
      final contents = Anonymous(root,
          index: 0,
          fileInfo: FileInfo(filename: importedFilename, reference: path!.ownFileInfo?.reference ?? false),
          mapLines: true,
          rulesetLike: true);
      return this.features != null ? Media([contents], own) : NodeArray([contents]);
    } else if (css == true || _layerCss == true) {
      final newImport = Import(evalPath(context), features, options, index: ownIndex ?? 0);
      if (_layerCss == true) {
        newImport.css = _layerCss;
        newImport.path!.ownFileInfo = ownFileInfo;
      }
      if (newImport.css != true && error != null) throw error!;
      return newImport;
    } else if (root is Ruleset) {
      if (ownFeatures != null && ownFeatures.length == 1 && ownFeatures[0] is Expression) {
        final parts = _parts(ownFeatures);
        if (parts != null && _isLayer(parts)) {
          _layerCss = true;
          _joinLayer(parts);
          return this;
        }
      }
      final ruleset = Ruleset(null, [...root.rules!])..evalImports(context);
      return this.features != null ? Media(ruleset.rules, own) : NodeArray(ruleset.rules!);
    } else {
      if (ownFeatures != null) {
        final parts = _parts(ownFeatures);
        if (parts != null && _isLayer(parts)) {
          css = true;
          _joinLayer(parts);
          return this;
        }
      }
      return NodeArray([]);
    }
  }
}
