// Port of less.js `lib/less/parse.js`, `lib/less/parse-tree.js`,
// `lib/less/render.js` and `lib/less/default-options.js`. Apache License 2.0,
// see LICENSE.

/// A port of the Less compiler, see README.md.
library;

import 'constants.dart';
import 'contexts.dart';
import 'environment/file_manager.dart';
import 'functions/default.dart';
import 'import_manager.dart';
import 'less_error.dart';
import 'logger.dart';
import 'parser/parser.dart';
import 'source_map_generator.dart';
import 'source_map_output.dart';
import 'transform_tree.dart';
import 'tree/node.dart';

export 'constants.dart';
export 'environment/file_manager.dart' show LessFiles;
export 'less_error.dart';
export 'logger.dart';
export 'source_map_generator.dart';
export 'source_map_output.dart' show SourceMapOptions;

/// The options of a compilation, with the names and the defaults of less.js.
class LessOptions {
  const LessOptions({
    this.filename,
    this.paths = const [],
    this.math = LessMath.parensDivision,
    this.strictUnits = false,
    this.rewriteUrls = RewriteUrls.off,
    this.rootpath = '',
    this.urlArgs = '',
    this.compress = false,
    this.dumpLineNumbers,
    this.strictImports = false,
    this.processImports = true,
    this.javascriptEnabled = false,
    this.disablePluginRule = false,
    this.globalVars,
    this.modifyVars,
    this.banner,
    this.quiet = false,
    this.quietDeprecations = false,
    this.sourceMap,
  });

  /// The name of the file of the input.
  final String? filename;

  /// Sets available include paths.
  /// If the file in an `@import` rule does not exist at that exact location,
  /// less will look for it at the location(s) passed to this option.
  final List<String> paths;

  /// How to process math, see [LessMath].
  final int math;

  /// Without this option, less attempts to guess at the output unit when it does maths.
  final bool strictUnits;

  /// By default URLs are kept as-is, so if you import a file in a sub-directory
  /// that references an image, exactly the same URL will be output in the css.
  /// This option allows you to re-write URL's in imported files so that the
  /// URL is always relative to the base imported file. See [RewriteUrls].
  final int rewriteUrls;

  /// Allows you to add a path to every generated import and url in your css.
  /// This does not affect less import statements that are processed, just ones
  /// that are left in the output css.
  final String rootpath;

  /// This option allows you to specify a argument to go on to every URL.
  final String urlArgs;

  /// Compress using less built-in compression (deprecated).
  final bool compress;

  /// `comments`, `mediaquery` or `all` (deprecated).
  final String? dumpLineNumbers;
  final bool strictImports;
  final bool processImports;

  /// Inline JavaScript. It cannot be run here: this only changes the error.
  final bool javascriptEnabled;
  final bool disablePluginRule;

  /// Effectively the declaration is put at the top of your base Less file,
  /// meaning it can be used but it also can be overridden if this variable
  /// is defined in the file.
  final Map<String, String>? globalVars;

  /// As opposed to the global variable option, this puts the declaration at the
  /// end of your base file, meaning it will override anything defined in your Less file.
  final Map<String, String>? modifyVars;

  /// A text to put at the beginning of the input.
  final String? banner;

  /// Whether no warning, or none of a deprecation, is logged.
  final bool quiet;
  final bool quietDeprecations;

  /// Null for no source map.
  final SourceMapOptions? sourceMap;
}

class LessResult {
  LessResult(this.css, this.map, this.imports);
  final String css;

  /// Null also when there is no CSS.
  final SourceMapGenerator? map;

  /// The names of the files that were imported.
  final List<String> imports;
}

/// Compiles [input]. Throws a [LessError].
LessResult render(String input, LessOptions options, {LessFiles? files, LessLogger? logger}) {
  final fileManager = files == null ? null : FileManager(files, paths: options.paths);
  final parseContext = ParseContext(
    rewriteUrls: options.rewriteUrls,
    rootpath: options.rootpath,
    strictImports: options.strictImports,
    dumpLineNumbers: options.dumpLineNumbers,
    processImports: options.processImports,
    disablePluginRule: options.disablePluginRule,
    quiet: options.quiet,
    quietDeprecations: options.quietDeprecations,
    fileManager: fileManager,
    logger: logger,
  );

  final filename = options.filename ?? 'input';
  final entryPath = filename.substring(0, filename.lastIndexOf(RegExp(r'[/\\]')) + 1);
  final rootpath = options.rootpath;
  final imports = ImportManager(parseContext, filename);
  final rootFileInfo = FileInfo(
    filename: filename,
    rewriteUrls: options.rewriteUrls,
    // add in a missing trailing slash
    rootpath: rootpath.isEmpty || rootpath.endsWith('/') ? rootpath : '$rootpath/',
    currentDirectory: entryPath,
    entryPath: entryPath,
    rootFilename: filename,
  );

  DefaultFunc.reset();
  try {
    final root = Parser(parseContext, imports, rootFileInfo)
        .parse(input, globalVars: options.globalVars, modifyVars: options.modifyVars, banner: options.banner);
    try {
      final evald = transformTree(
          root,
          Context(
            compress: options.compress,
            math: options.math,
            strictUnits: options.strictUnits,
            urlArgs: options.urlArgs,
            javascriptEnabled: options.javascriptEnabled,
            rewriteUrls: options.rewriteUrls,
            fileManager: fileManager,
            logger: logger,
          ));

      if (options.compress) {
        logger?.warn('The compress option has been deprecated. '
            'We recommend you use a dedicated css minifier, for instance see less-plugin-clean-css.');
      }
      final context = Context(
        compress: options.compress,
        dumpLineNumbers: options.dumpLineNumbers,
        strictUnits: options.strictUnits,
        numPrecision: 8,
      );
      final sourceMap = options.sourceMap;
      if (sourceMap == null) return LessResult(evald.toCSS(context), null, imports.imports);
      final (:css, :map) = genCSSWithSourceMap(evald, context, imports, sourceMap, inputFilename: options.filename);
      return LessResult(css, map, imports.imports);
    } on LessError catch (e) {
      throw LessError.wrap(e, imports.contents);
    }
  } on StackOverflowError {
    throw LessError.wrap(LessError(message: 'Maximum call stack size exceeded'), imports.contents, filename);
  }
}
