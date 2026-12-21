// Stylesheet options of a build: the Angular CLI application builder's
// `inlineStyleLanguage`, `stylePreprocessorOptions` (`includePaths` and
// `sass.{silence,fatal,future}Deprecations`), `optimization.styles`
// (`minify`, `removeSpecialComments`, `inlineCritical`) and the style part of
// `sourceMap` (`styles`, `hidden`, `vendor`, `sourcesContent`), and the
// browsers of the project (browserslist).
import 'dart:convert';
import 'dart:io';

import '../../sass/sass.dart' show Deprecation, Version;
import 'browser_targets.dart';

export 'browser_targets.dart' show CssTargets;

/// The language of a stylesheet (Angular CLI `inlineStyleLanguage` values).
enum StyleLanguage {
  css,
  scss,

  /// The indented Sass syntax.
  sass,

  /// Less, compiled by the port in `lib/src/third_party/less/`.
  less;

  /// The extensions of the languages that are compiled to CSS.
  static const List<String> preprocessedExtensions = ['.scss', '.sass', '.less'];

  /// The language named [value] (`css`, `scss`, `sass` or `less`), or null.
  static StyleLanguage? tryParse(String value) {
    for (final l in values) {
      if (l.name == value) return l;
    }
    return null;
  }

  /// The language of a stylesheet file by its extension, as the Angular CLI
  /// selects the stylesheet plugin (`.scss`, `.sass`, `.less`; anything else
  /// is CSS).
  static StyleLanguage forPath(String path) {
    final dot = path.lastIndexOf('.');
    final slash = path.lastIndexOf(RegExp(r'[/\\]'));
    if (dot <= slash + 1) return css;
    return switch (path.substring(dot + 1).toLowerCase()) {
      'scss' => scss,
      'sass' => sass,
      'less' => less,
      _ => css,
    };
  }

  /// Whether [path] is a stylesheet to compile to CSS (with the extension in
  /// lower case).
  static bool isPreprocessed(String path) => preprocessedExtensions.any(path.endsWith);

  /// Whether stylesheets of this language are compiled by Sass.
  bool get isSass => this == scss || this == sass;
}

/// How component and global stylesheets are preprocessed.
///
/// Everything here changes the CSS a build produces, so it is all part of
/// [cacheKey] (for build caches keyed on the build options).
class StyleOptions {
  /// Options with Angular CLI's defaults. [sassPath] defaults to the
  /// `SASS_PATH` environment variable (see [sassPath]).
  StyleOptions({
    this.inlineStyleLanguage = StyleLanguage.css,
    this.includePaths = const [],
    this.silenceDeprecations = const [],
    this.fatalDeprecations = const [],
    this.futureDeprecations = const [],
    String? sassPath,
    this.minify = false,
    this.removeSpecialComments = false,
    this.inlineCritical = false,
    this.sourceMap = false,
    this.sourceMapHidden = false,
    this.sourceMapVendor = false,
    this.sourcesContent = true,
    CssTargets? targets,
    this.deployUrl,
    this.mediaOutputDirectory = 'media',
    this.mediaHashing = true,
  })  : sassPath = sassPath ?? Platform.environment['SASS_PATH'],
        targets = targets ?? angularBrowserTargets {
    // Fails early (and in one place) on unknown deprecation ids.
    _deprecations(silenceDeprecations, 'silenceDeprecations');
    _deprecations(fatalDeprecations, 'fatalDeprecations', allowVersions: true);
    _deprecations(futureDeprecations, 'futureDeprecations');
  }

  /// The language of inline `styles` (and of `<style>` elements of inline
  /// templates), Angular CLI `inlineStyleLanguage` (default `css`).
  final StyleLanguage inlineStyleLanguage;

  /// Extra Sass load paths and Less search paths (Angular CLI
  /// `stylePreprocessorOptions.includePaths`), absolute or relative to the
  /// package root.
  final List<String> includePaths;

  /// Sass deprecation ids that are not reported
  /// (`stylePreprocessorOptions.sass.silenceDeprecations`).
  final List<String> silenceDeprecations;

  /// Sass deprecation ids (or Dart Sass versions, for every deprecation of
  /// that version) reported as errors
  /// (`stylePreprocessorOptions.sass.fatalDeprecations`).
  final List<String> fatalDeprecations;

  /// Future Sass deprecation ids opted into
  /// (`stylePreprocessorOptions.sass.futureDeprecations`).
  final List<String> futureDeprecations;

  /// The `SASS_PATH` load paths (separated by `;` on Windows, `:`
  /// elsewhere); by default the environment variable when these options were
  /// created. Dart Sass adds them as load paths after the include paths, as
  /// it does under the Angular CLI (the compiler does it with an importer
  /// that reads through its file access instead, see `StylesheetCompiler`).
  /// Relative directories resolve against the package root, like
  /// [includePaths] (Dart Sass resolves them against the working directory,
  /// which is the package root when ngx is run from it).
  final String? sassPath;

  /// Minifies component and global stylesheets with the esbuild CSS
  /// minifier port (`optimization.styles.minify`; Angular CLI default: on in
  /// production). See `lib/src/third_party/esbuild_css/`.
  final bool minify;

  /// Removes legal comments (`/*! ... */`, `@license`, `@preserve`) from
  /// global stylesheets instead of keeping them in place
  /// (`optimization.styles.removeSpecialComments`, esbuild `legalComments`
  /// `none` instead of `inline`). Component stylesheets always move them to
  /// the end of the stylesheet (esbuild's default `eof`), as in the CLI.
  final bool removeSpecialComments;

  /// `optimization.styles.inlineCritical`: it has no effect on the
  /// stylesheets themselves.
  ///
  /// Server rendered pages inline their critical CSS with `CriticalCss`
  /// (`package:ngx_next/server.dart`), as `@angular/ssr` does.
  ///
  /// TODO(application): the Angular CLI also does it on the `index.html` it
  /// generates; the application output of `ngx build` (lib/src/cli/application/)
  /// will (stage 2).
  final bool inlineCritical;

  /// Generates source maps for stylesheets (`sourceMap.styles`): an inline
  /// `data:` URL map per component stylesheet, and a `.css.map` file next to
  /// each global stylesheet (served by `ngx serve`). Sources are
  /// package-relative paths (never absolute ones).
  final bool sourceMap;

  /// `sourceMap.hidden`: global stylesheet maps are written without the
  /// `sourceMappingURL` comment; component stylesheets get no map (the CLI
  /// disables them: an inline map could not be hidden).
  final bool sourceMapHidden;

  /// `sourceMap.vendor`: also map third-party stylesheets (in
  /// `node_modules` or in Dart packages outside the package root) back to
  /// their own sources by following their `sourceMappingURL` comments;
  /// without it third-party sources are listed in the map's
  /// `x_google_ignoreList`.
  ///
  /// In the CLI `vendor` only selects whether script maps of
  /// `node_modules` files are followed (stylesheet maps are always composed
  /// with esbuild's input maps and get no ignore list); ngx has no script
  /// maps, so it applies the same meaning to stylesheets.
  final bool sourceMapVendor;

  /// `sourceMap.sourcesContent`: embeds the sources in the maps (default
  /// true, as in the CLI).
  final bool sourcesContent;

  /// The browsers the stylesheets are for (the CLI's browserslist
  /// configuration): those that Angular supports by default. What they do not
  /// support (nested rules, colors...) is converted, and the vendor prefixes
  /// they need are added.
  final CssTargets targets;

  /// The CLI's `deployUrl` (esbuild's `publicPath`) for the URLs of the files
  /// the stylesheets reference: set by the application output of `ngx build`.
  /// Null: they are relative to the document (component stylesheets) or to
  /// the CSS file (global stylesheets).
  final String? deployUrl;

  /// The directory of the output the files referenced by the stylesheets are
  /// copied to (`outputPath.media` of the application output). The build
  /// always writes them to `web/media/`; with another name, only the
  /// application output has them where the URLs say.
  final String mediaOutputDirectory;

  /// Whether the URLs of those files have their hash (`outputHashing` `all`
  /// or `media` of the application output); the files of `web/media/` always
  /// have it.
  final bool mediaHashing;

  /// Whether all component stylesheets are processed by the esbuild CSS port
  /// (minified and/or mapped). Otherwise only those with something to bundle
  /// or to convert for [targets] are.
  bool get processComponentStyles => minify || (sourceMap && !sourceMapHidden);

  /// Whether all global stylesheets are processed by the esbuild CSS port.
  bool get processGlobalStyles => minify || sourceMap;

  Set<Deprecation> get silencedDeprecations => _deprecations(silenceDeprecations, 'silenceDeprecations');
  Set<Deprecation> get fatalDeprecationSet => _deprecations(fatalDeprecations, 'fatalDeprecations', allowVersions: true);
  Set<Deprecation> get futureDeprecationSet => _deprecations(futureDeprecations, 'futureDeprecations');

  /// A string identifying everything in these options that affects
  /// compiled CSS.
  String get cacheKey => jsonEncode({
        'inlineStyleLanguage': inlineStyleLanguage.name,
        'includePaths': includePaths,
        'silenceDeprecations': silenceDeprecations,
        'fatalDeprecations': fatalDeprecations,
        'futureDeprecations': futureDeprecations,
        'SASS_PATH': sassPath,
        'minify': minify,
        'removeSpecialComments': removeSpecialComments,
        'inlineCritical': inlineCritical,
        'sourceMap': sourceMap,
        'sourceMapHidden': sourceMapHidden,
        'sourceMapVendor': sourceMapVendor,
        'sourcesContent': sourcesContent,
        'targets': '$targets',
        // Only when set, so that the key of the other builds does not change.
        if (deployUrl != null) 'deployUrl': deployUrl,
        if (mediaOutputDirectory != 'media') 'mediaOutputDirectory': mediaOutputDirectory,
        if (!mediaHashing) 'mediaHashing': false,
      });

  /// A copy with the given fields replaced.
  StyleOptions copyWith({
    StyleLanguage? inlineStyleLanguage,
    List<String>? includePaths,
    List<String>? silenceDeprecations,
    List<String>? fatalDeprecations,
    List<String>? futureDeprecations,
    bool? minify,
    bool? removeSpecialComments,
    bool? inlineCritical,
    bool? sourceMap,
    bool? sourceMapHidden,
    bool? sourceMapVendor,
    bool? sourcesContent,
    CssTargets? targets,
    String? deployUrl,
    String? mediaOutputDirectory,
    bool? mediaHashing,
  }) =>
      StyleOptions(
        inlineStyleLanguage: inlineStyleLanguage ?? this.inlineStyleLanguage,
        includePaths: includePaths ?? this.includePaths,
        silenceDeprecations: silenceDeprecations ?? this.silenceDeprecations,
        fatalDeprecations: fatalDeprecations ?? this.fatalDeprecations,
        futureDeprecations: futureDeprecations ?? this.futureDeprecations,
        sassPath: sassPath,
        minify: minify ?? this.minify,
        removeSpecialComments: removeSpecialComments ?? this.removeSpecialComments,
        inlineCritical: inlineCritical ?? this.inlineCritical,
        sourceMap: sourceMap ?? this.sourceMap,
        sourceMapHidden: sourceMapHidden ?? this.sourceMapHidden,
        sourceMapVendor: sourceMapVendor ?? this.sourceMapVendor,
        sourcesContent: sourcesContent ?? this.sourcesContent,
        targets: targets ?? this.targets,
        deployUrl: deployUrl ?? this.deployUrl,
        mediaOutputDirectory: mediaOutputDirectory ?? this.mediaOutputDirectory,
        mediaHashing: mediaHashing ?? this.mediaHashing,
      );

  static Set<Deprecation> _deprecations(List<String> ids, String option, {bool allowVersions = false}) {
    final out = <Deprecation>{};
    for (final id in ids) {
      final d = Deprecation.fromId(id);
      if (d != null) {
        out.add(d);
        continue;
      }
      if (allowVersions) {
        try {
          out.addAll(Deprecation.forVersion(Version.parse(id)));
          continue;
        } on FormatException {
          // Reported below.
        }
      }
      throw FormatException('Unknown Sass deprecation "$id" in $option '
          '(see https://sass-lang.com/documentation/js-api/interfaces/deprecations/).');
    }
    return out;
  }
}
