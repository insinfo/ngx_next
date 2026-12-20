// Port of less.js `lib/less/contexts.js`. Apache License 2.0, see LICENSE.

import 'constants.dart';
import 'environment/file_manager.dart';
import 'js.dart';
import 'logger.dart';
import 'tree/node.dart';

/// The options used whilst parsing (upstream's `contexts.Parse`).
class ParseContext {
  const ParseContext({
    this.rewriteUrls = RewriteUrls.off,
    this.rootpath = '',
    this.strictImports = false,
    this.dumpLineNumbers,
    this.processImports = true,
    this.disablePluginRule = false,
    this.quiet = false,
    this.quietDeprecations = false,
    this.fileManager,
    this.logger,
  });

  /// The context of the files [parent] imports: their imports are processed by
  /// the visitor of the entry file.
  ParseContext.imported(ParseContext parent)
      : rewriteUrls = parent.rewriteUrls,
        rootpath = parent.rootpath,
        strictImports = parent.strictImports,
        dumpLineNumbers = parent.dumpLineNumbers,
        processImports = false,
        disablePluginRule = false,
        quiet = parent.quiet,
        quietDeprecations = parent.quietDeprecations,
        fileManager = parent.fileManager,
        logger = parent.logger;

  /// See [RewriteUrls].
  final int rewriteUrls;

  /// Path to prepend to the URLs.
  final String rootpath;
  final bool strictImports;
  final String? dumpLineNumbers;
  final bool processImports;
  final bool disablePluginRule;

  /// Whether warnings, or only those of deprecations, are not logged.
  final bool quiet;
  final bool quietDeprecations;
  final FileManager? fileManager;
  final LessLogger? logger;
}

/// An entry of [Context.importantScope].
class ImportantScope {
  String? important;
}

/// The options and the state of an evaluation (upstream's `contexts.Eval`),
/// and those of the output of CSS (the object given to `toCSS`).
class Context {
  Context({
    this.compress = false,
    this.math,
    this.strictUnits = false,
    this.urlArgs = '',
    this.javascriptEnabled = false,
    this.rewriteUrls,
    this.numPrecision,
    this.dumpLineNumbers,
    this.fileManager,
    this.logger,
    List<Node>? frames,
  })  : frames = frames ?? [],
        importantScope = [];

  /// A context with the options of [parent] and other [frames].
  Context.eval(Context parent, this.frames)
      : compress = parent.compress,
        math = parent.math,
        strictUnits = parent.strictUnits,
        urlArgs = parent.urlArgs,
        importMultiple = parent.importMultiple,
        javascriptEnabled = parent.javascriptEnabled,
        importantScope = parent.importantScope,
        rewriteUrls = parent.rewriteUrls,
        numPrecision = null,
        dumpLineNumbers = null,
        fileManager = parent.fileManager,
        logger = parent.logger;

  final bool compress;

  /// See [LessMath]; null in the contexts of imports.
  int? math;

  /// Whether units need to evaluate correctly.
  final bool strictUnits;

  /// Arguments to add to the URLs.
  final String urlArgs;
  final bool javascriptEnabled;

  /// Used to bubble up `!important` statements.
  final List<ImportantScope> importantScope;
  final int? rewriteUrls;
  final FileManager? fileManager;
  final LessLogger? logger;

  /// Whether we are currently importing multiple copies.
  bool importMultiple = false;

  /// The rulesets around the node being evaluated, from the inside out.
  List<Node> frames;

  List<Node>? mediaBlocks;
  List<Node>? mediaPath;

  // Output.

  final int? numPrecision;
  final String? dumpLineNumbers;
  int tabLevel = 0;
  bool lastRule = false;
  bool firstSelector = false;

  int _calcDepth = 0;
  int _parensDepth = 0;
  bool inCalc = false;
  bool mathOn = true;

  void enterCalc() {
    _calcDepth++;
    inCalc = true;
  }

  void exitCalc() {
    _calcDepth--;
    if (_calcDepth == 0) inCalc = false;
  }

  void inParenthesis() => _parensDepth++;

  void outOfParenthesis() => _parensDepth--;

  bool isMathOn([String? op]) {
    if (!mathOn) return false;
    if (op == '/' && math != LessMath.always && _parensDepth == 0) return false;
    if ((math ?? LessMath.always) > LessMath.parensDivision) return _parensDepth > 0;
    return true;
  }

  bool pathRequiresRewrite(String path) =>
      rewriteUrls == RewriteUrls.local ? _isPathLocalRelative(path) : _isPathRelative(path);

  String rewritePath(String path, String? rootpath) {
    rootpath ??= '';
    var newPath = normalizePath(rootpath + path);

    // If a path was explicit relative and the rootpath was not an absolute path
    // we must ensure that the new path is also explicit relative.
    if (_isPathLocalRelative(path) && _isPathRelative(rootpath) && !_isPathLocalRelative(newPath)) {
      newPath = './$newPath';
    }
    return newPath;
  }

  /// [normalizePath] of the value of a node, which may not be a string.
  String normalizePathOf(Object? value) => switch (value) {
        String() => normalizePath(value),
        null => jsUndefined('split'),
        _ => jsTypeError('path.split is not a function'),
      };

  String normalizePath(String path) {
    if (!path.contains('.')) return path;
    final out = <String>[];
    for (final segment in path.split('/')) {
      switch (segment) {
        case '.':
          break;
        case '..':
          if (out.isEmpty || out.last == '..') {
            out.add(segment);
          } else {
            out.removeLast();
          }
        default:
          out.add(segment);
      }
    }
    return out.join('/');
  }
}

final RegExp _notRelative = RegExp(r'^(?:[a-z-]+:|/|#)', caseSensitive: false);

bool _isPathRelative(String path) => !_notRelative.hasMatch(path);

bool _isPathLocalRelative(String path) => path.startsWith('.');
