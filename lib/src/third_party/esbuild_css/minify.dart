// The esbuild CSS minifier for one stylesheet: parse, mangle, link and
// print, like `esbuild --bundle --minify` does for a CSS entry point whose
// `@import`s are external (esbuild v0.28.2 `bundler`/`linker` CSS paths).
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

import 'dart:convert';

import 'ast.dart';
import 'log.dart';
import 'parser.dart';
import 'printer.dart';
import 'source_map.dart';

export 'log.dart' show LogMessage;
export 'printer.dart' show LegalComments;
export 'source_map.dart' show InputSourceMap;

final class CssMinifyOptions {
  const CssMinifyOptions({
    this.minifySyntax = true,
    this.minifyWhitespace = true,
    this.asciiOnly = true,
    this.legalComments = LegalComments.endOfFile,
    this.sourceMap = false,
    this.inputSourceMap,
    this.loadSourceMap,
    this.sourcePath = '',
    this.isThirdParty = false,
    this.fileComment,
    this.rewriteUrl,
  });

  final bool minifySyntax;
  final bool minifyWhitespace;

  /// esbuild's default `charset` (ASCII): escape non-ASCII characters.
  final bool asciiOnly;
  final LegalComments legalComments;

  /// Whether to compute source mappings ([CssMinifyResult.mappings]).
  final bool sourceMap;

  /// The map of the input CSS back to its sources (e.g. from Sass); mappings
  /// are composed through it like esbuild does.
  final InputSourceMap? inputSourceMap;

  /// Loads the map named by the stylesheet's `/*# sourceMappingURL=... */`
  /// comment when there is no [inputSourceMap] (esbuild's bundler
  /// `extractSourceMapFromComment`); returns null to ignore it.
  final InputSourceMap? Function(String url)? loadSourceMap;

  /// The package path of a stylesheet under `node_modules` (e.g.
  /// `bootstrap/dist/css/bootstrap.css`), used to attribute end-of-file
  /// legal comments like esbuild's "Bundled license information" block; empty
  /// for first-party stylesheets.
  final String sourcePath;
  final bool isThirdParty;

  /// The stylesheet's path as esbuild's bundler names it in the
  /// `/* path */` comment it prints before each file's rules when not
  /// minifying whitespace (its "pretty path", relative to the working
  /// directory); null: no comment.
  final String? fileComment;

  /// Returns the URL to print for each `url()` and `@import` (what the
  /// resolution of the import records does in esbuild).
  final CssUrlRewriter? rewriteUrl;
}

/// Returns the URL that replaces [url], the one of the `url()` token (when
/// [isUrl]; else of a rule that is not resolved: an `@import`, or a `url()`
/// in the prelude of an at-rule) at [start]..[end] of the stylesheet.
typedef CssUrlRewriter = String Function(String url, int start, int end,
    {required bool isUrl});

/// [source] with its `url()` tokens rewritten by [rewrite], and otherwise as
/// written.
String rewriteCssUrls(String source, CssUrlRewriter rewrite) {
  final ast = parseCss(Log(), source, const ParserOptions());
  // In order, once (the parser can read a token twice).
  final records = {
    for (final r in ast.importRecords)
      if (r.isUrl) r.start: r
  }.values.toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  StringBuffer? out;
  var copied = 0;
  for (final r in records) {
    final url = rewrite(r.path, r.start, r.end, isUrl: !r.isUnused);
    if (url == r.path) continue;
    (out ??= StringBuffer())
      ..write(source.substring(copied, r.start))
      ..write(cssUrl(url));
    copied = r.end;
  }
  if (out == null) return source;
  return (out..write(source.substring(copied))).toString();
}

final class CssMinifyResult {
  CssMinifyResult(this.css, this.mappings, this.names, this.messages,
      [this.inputSourceMap]);

  /// The minified CSS. It ends with a newline unless empty, like esbuild.
  final String css;

  /// The VLQ "mappings" of [css]: source indexes refer to the input source
  /// map's sources when one was given, else to the stylesheet itself (0).
  final String? mappings;
  final List<String> names;
  final List<LogMessage> messages;

  /// The input source map [mappings] were composed with (the given one or
  /// the one loaded through [CssMinifyOptions.loadSourceMap]), if any.
  final InputSourceMap? inputSourceMap;
}

CssMinifyResult minifyCss(String source,
    [CssMinifyOptions options = const CssMinifyOptions()]) {
  final log = Log();
  final ast = parseCss(
      log,
      source,
      ParserOptions(
          minifySyntax: options.minifySyntax,
          minifyWhitespace: options.minifyWhitespace));
  if (options.rewriteUrl case final rewrite?) {
    for (final r in ast.importRecords) {
      final url =
          rewrite(r.path, r.start, r.end, isUrl: r.isUrl && !r.isUnused);
      if (url == r.path) continue;
      r
        ..path = url
        ..isQuoted = !url.startsWith('data:');
    }
  }

  // Filter out "@charset", "@import" (external: hoisted) and the pre-import
  // "@layer" rules (printed as their own entry), like the linker.
  var hasCharset = false;
  var rules = <Rule>[];
  final externalImports = <RAtImport>[];
  var didFindAtImport = false;
  var didFindAtLayer = false;
  for (final rule in ast.rules) {
    final data = rule.data;
    switch (data) {
      case RAtCharset():
        hasCharset = true;
        continue;
      case RAtLayer():
        didFindAtLayer = true;
      case RAtImport():
        if (!didFindAtImport) {
          didFindAtImport = true;
          if (didFindAtLayer) {
            rules = [
              for (final r in rules)
                if (r.data is! RAtLayer) r
            ];
          }
        }
        externalImports.add(data);
        continue;
      default:
    }
    rules.add(rule);
  }

  // Remove top-level duplicate rules (done by the linker across files).
  if (options.minifySyntax) {
    rules = DeadRuleRemover().removeDeadRulesInPlace(rules);
  }

  final printer = CssPrinter(PrinterOptions(
    minifyWhitespace: options.minifyWhitespace,
    asciiOnly: options.asciiOnly,
    legalComments: options.legalComments,
  ));

  // "@charset" is the only thing that comes before "@import".
  if (hasCharset) {
    printer.printAst([Rule(0, RAtCharset('UTF-8'))], const [], const []);
  }

  // Pre-import layers, then external imports (the last of duplicate
  // unconditional imports wins, like the linker's import order).
  if (externalImports.isNotEmpty && ast.layersPreImport.isNotEmpty) {
    printer.printAst(
        [Rule(0, RAtLayer(ast.layersPreImport, null, 0))], const [], const []);
  }
  for (var i = 0; i < externalImports.length; i++) {
    final rule = externalImports[i];
    final path = ast.importRecords[rule.importRecordIndex].path;
    if (rule.importConditions == null &&
        externalImports.skip(i + 1).any((later) =>
            later.importConditions == null &&
            ast.importRecords[later.importRecordIndex].path == path)) {
      continue;
    }
    // TODO(styles): esbuild also folds duplicate imports whose conditions
    // are redundant (`isConditionalImportRedundant`); only exact
    // unconditional duplicates are folded here.
    printer.printAst([Rule(0, rule)], ast.importRecords, ast.symbols);
  }

  // The bundler's file comment (`newlineBeforeComment` after the prefix).
  if (!options.minifyWhitespace && options.fileComment != null) {
    printer.write('${printer.css.isEmpty ? '' : '\n'}/* ${options.fileComment} */\n');
  }

  // The mappings of the file start after the prefix.
  final prefix = printer.css;
  ChunkBuilder? builder;
  InputSourceMap? inputSourceMap;
  if (options.sourceMap) {
    inputSourceMap = options.inputSourceMap;
    if (inputSourceMap == null && ast.sourceMapComment != null) {
      inputSourceMap = options.loadSourceMap?.call(ast.sourceMapComment!);
    }
    builder = ChunkBuilder(lineStarts(source), inputSourceMap);
    printer.builder = builder;
  }
  printer.printAst(rules, ast.importRecords, ast.symbols);
  var mappings = builder?.generate();
  printer.builder = null;
  if (mappings != null && mappings.isNotEmpty && prefix.isNotEmpty) {
    final lines = lineStarts(prefix);
    mappings = shiftMappings(mappings, lines.length - 1, prefix.length - lines.last);
  }

  // Make sure the file ends with a newline.
  var css = printer.css;
  if (css.isNotEmpty && !css.endsWith('\n')) css += '\n';

  // Legal comments at the end of the file.
  final comments = printer.extractedLegalComments;
  if (options.legalComments == LegalComments.endOfFile && comments.isNotEmpty) {
    final out = StringBuffer(css);
    if (!options.isThirdParty) {
      for (final comment in comments) {
        out
          ..write(escapeClosingTag(comment, '/style'))
          ..write('\n');
      }
    } else {
      out
        ..write('/*! Bundled license information:\n')
        ..write('\n')
        ..write('${escapeClosingTag(options.sourcePath, '/style')}:\n');
      for (var comment in comments) {
        comment = escapeClosingTag(comment, '/style');
        if (comment.startsWith('//')) {
          out.write('  (*${comment.substring(2)} *)\n');
        } else if (comment.startsWith('/*') && comment.endsWith('*/')) {
          out.write(
              '  (${comment.substring(1, comment.length - 1).replaceAll('\n', '\n  ')})\n');
        }
      }
      out.write('*/\n');
    }
    css = out.toString();
  }

  return CssMinifyResult(css, mappings, builder?.names ?? const [],
      log.messages, inputSourceMap);
}

/// Serializes a version 3 source map like esbuild (`sources`,
/// `sourcesContent` when given, `mappings`, `names`).
String sourceMapJson({
  required List<String> sources,
  List<String?>? sourcesContent,
  required String mappings,
  List<String> names = const [],
  List<int>? ignoreList,
}) {
  final out = StringBuffer('{\n  "version": 3,\n  "sources": [');
  for (var i = 0; i < sources.length; i++) {
    if (i > 0) out.write(', ');
    out.write(jsonEncode(sources[i]));
  }
  out.write(']');
  if (sourcesContent != null) {
    out.write(',\n  "sourcesContent": [');
    for (var i = 0; i < sourcesContent.length; i++) {
      if (i > 0) out.write(', ');
      out.write(jsonEncode(sourcesContent[i]));
    }
    out.write(']');
  }
  out
    ..write(',\n  "mappings": ')
    ..write(jsonEncode(mappings))
    ..write(',\n  "names": [');
  for (var i = 0; i < names.length; i++) {
    if (i > 0) out.write(', ');
    out.write(jsonEncode(names[i]));
  }
  out.write(']');
  if (ignoreList != null && ignoreList.isNotEmpty) {
    out.write(',\n  "x_google_ignoreList": [${ignoreList.join(', ')}]');
  }
  out.write('\n}\n');
  return out.toString();
}
