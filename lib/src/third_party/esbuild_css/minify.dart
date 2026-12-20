// The esbuild CSS minifier for one stylesheet: parse, mangle, link and
// print, like `esbuild --bundle --minify` does for a CSS entry point whose
// `@import`s are external; `bundle.dart` links several.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

import 'dart:convert';

import 'bundle.dart';
import 'compat.dart';
import 'log.dart';
import 'printer.dart';
import 'source_map.dart';

export 'bundle.dart';
export 'compat.dart';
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
    this.targets,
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

  /// See [CssBundleOptions.targets].
  final CssTargets? targets;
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

/// Minifies one stylesheet, whose `@import`s are external (see [bundleCss]).
CssMinifyResult minifyCss(String source,
    [CssMinifyOptions options = const CssMinifyOptions()]) {
  final bundle = bundleCss(
      CssFile(source,
          inputSourceMap: options.inputSourceMap,
          loadSourceMap: options.loadSourceMap,
          packagePath: options.isThirdParty ? options.sourcePath : '',
          comment: options.fileComment,
          rewriteUrl: options.rewriteUrl),
      CssBundleOptions(
          minifySyntax: options.minifySyntax,
          minifyWhitespace: options.minifyWhitespace,
          asciiOnly: options.asciiOnly,
          legalComments: options.legalComments,
          sourceMap: options.sourceMap,
          targets: options.targets));
  return CssMinifyResult(
      bundle.css,
      bundle.mappings,
      bundle.names,
      [for (final (_, message) in bundle.messages) message],
      bundle.sources.isEmpty ? null : bundle.sources.single.$2);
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
