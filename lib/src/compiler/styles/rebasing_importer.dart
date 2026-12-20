// Ported from the Angular CLI:
// angular-cli/packages/angular/build/src/tools/sass/rebasing-importer.ts
// (@angular/build 22.3.0).
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Porting notes:
//  - The importers are synchronous Dart Sass importers (Angular's module
//    importer is asynchronous because it calls esbuild's resolver; here the
//    module finder is synchronous).
//  - Files are read through [StylesheetFiles] (so builds can record them,
//    and the language server can read editor overlays) instead of
//    `readFileSync`. Upstream lists each searched directory once
//    (`readdirSync`) and matches the resolution candidates against the
//    listing; here every candidate is probed with [StylesheetFiles.read]
//    instead (a miss is a recorded dependency: creating that file can change
//    the resolution), and the probes are memoized by the compiler for the
//    duration of a build. The resolution is the same, except that on a
//    case-insensitive file system a candidate matches a file whose name
//    differs in case (as with Dart Sass's own filesystem importer).
//  - The rebased URL is `"<dir>||file:<url>"`, as upstream, when the files
//    of the URLs are resolved (see style_resources.dart), else the final
//    one, `"<dir>/<url>"`, relative to the entry stylesheet. It is left
//    unchanged when the stylesheet is in the entry's directory.
//  - No intermediate source maps are generated (ngx does not emit style
//    source maps).
import '../../sass/sass.dart' show Importer, ImporterResult, Syntax;
import '../../third_party/path/path.dart' as p;
import 'style_resources.dart' show rebasedUrlMarker;
import 'url_lexer.dart';

/// File access of the importers (and of the module resolution).
abstract interface class StylesheetFiles {
  /// The contents of the file at [path], or null if it does not exist (or is
  /// not a file). Used for stylesheets and for resolution probes: a probe
  /// that misses makes the result depend on the file staying missing; a
  /// stylesheet found is a dependency once loaded.
  String? read(String path);

  /// The contents of the file at [path] (or null), which the result depends
  /// on although it is not a stylesheet it loads (a package.json read to
  /// resolve a module, a symbolic link resolved to its target).
  String? readDependency(String path);
}

final RegExp _absoluteUrl = RegExp(r'^((?:\w+:)?\/\/|data:|chrome:|\/)');
final RegExp _functionInInterpolation = RegExp(r'#\{.+\(.+\)\}');
final RegExp _namespacedVariable = RegExp(r'^\w[\w_-]*\.\$');
final RegExp _escaped = RegExp('[()\\s\'"]');

/// A Sass Importer base class that provides the load logic to rebase all
/// `url()` functions within a stylesheet. The rebasing will ensure that the
/// URLs in the output of the Sass compiler reflect the final filesystem
/// location of the output CSS file.
///
/// This class provides the core of the rebasing functionality. To ensure
/// that each file is processed by this importer's load implementation, the
/// Sass compiler requires the importer's canonicalize function to return a
/// non-null value with the resolved location of the requested stylesheet.
/// Concrete implementations of this class must provide this canonicalize
/// functionality for rebasing to be effective.
abstract class UrlRebasingImporter extends Importer {
  /// [entryDirectory] is the directory of the entry stylesheet that was
  /// passed to the Sass compiler.
  UrlRebasingImporter(this.entryDirectory, this.files, {this.rebase = true, this.markUrls = false});

  final String entryDirectory;
  final StylesheetFiles files;

  /// Whether `url()`s are rebased (false: the stylesheets are loaded as is,
  /// as by Dart Sass's own filesystem importer).
  final bool rebase;

  /// Whether the directory a URL is rebased by is separated from the URL by
  /// [rebasedUrlMarker], so that the URL as written can be resolved (a
  /// package path, or an absolute URL in a Sass variable), as upstream
  /// does. The URLs are then completed by [StylesheetCompiler].
  final bool markUrls;

  @override
  ImporterResult? load(Uri canonicalUrl) {
    final stylesheetPath = p.fromUri(canonicalUrl);
    final stylesheetDirectory = p.dirname(stylesheetPath);
    var contents = files.read(stylesheetPath);
    if (contents == null) return null;

    // Rebase any URLs that are found
    final rebasedPath = p.relative(stylesheetDirectory, from: entryDirectory);
    if (rebase && rebasedPath != '.') {
      StringBuffer? updated;
      var copied = 0;
      for (final url in findUrls(contents)) {
        final value = url.value;
        // Skip if value is empty or Webpack-specific prefix
        if (value.isEmpty || value[0] == '~' || value[0] == '^') continue;
        // Skip if root-relative, absolute or protocol relative url
        if (_absoluteUrl.hasMatch(value)) continue;
        // Skip if a fragment identifier but not a Sass interpolation
        if (value[0] == '#' && (value.length < 2 || value[1] != '{')) continue;
        // Skip if value is value contains a function call
        if (_functionInInterpolation.hasMatch(value)) continue;

        // Sass variable usage either starts with a `$` or contains a namespace and a `.$`
        final valueNormalized = value[0] == r'$' || _namespacedVariable.hasMatch(value) ? '#{$value}' : value;
        // Normalize path separators and escape characters
        // https://developer.mozilla.org/en-US/docs/Web/CSS/url#syntax
        final rebasedUrl = p.split(rebasedPath).join('/').replaceAllMapped(_escaped, (m) => '\\${m[0]}');

        updated ??= StringBuffer();
        updated
          ..write(contents.substring(copied, url.start))
          // Always quote the URL to avoid potential downstream parsing problems
          ..write('"$rebasedUrl${markUrls ? rebasedUrlMarker : '/'}$valueNormalized"');
        copied = url.end;
      }
      if (updated != null) {
        updated.write(contents.substring(copied));
        contents = updated.toString();
      }
    }

    final syntax = switch (p.extension(stylesheetPath).toLowerCase()) {
      '.css' => Syntax.css,
      '.sass' => Syntax.sass,
      _ => Syntax.scss,
    };
    return ImporterResult(contents, syntax: syntax, sourceMapUrl: canonicalUrl);
  }
}

/// Provides the Sass importer logic to resolve relative stylesheet imports
/// via both import and use rules and also rebase any `url()` function usage
/// within those stylesheets. The rebasing will ensure that the URLs in the
/// output of the Sass compiler reflect the final filesystem location of the
/// output CSS file.
class RelativeUrlRebasingImporter extends UrlRebasingImporter {
  RelativeUrlRebasingImporter(super.entryDirectory, super.files, {super.rebase, super.markUrls});

  @override
  Uri? canonicalize(Uri url) => resolveImport(url, fromImport, true);

  /// Attempts to resolve a provided URL to a stylesheet file using the Sass
  /// compiler's resolution algorithm. Based on
  /// https://github.com/sass/dart-sass/blob/44d6bb6ac72fe6b93f5bfec371a1fffb18e6b76d/lib/src/importer/utils.dart
  ///
  /// [url] is the file protocol URL to resolve. If [fromImport] is true, the
  /// URL was from an import rule; otherwise from a use rule. If
  /// [checkDirectory] is true, try checking for a directory with the base
  /// name containing an index file. Returns a full resolved URL of the
  /// stylesheet file or `null` if not found.
  Uri? resolveImport(Uri url, bool fromImport, bool checkDirectory) {
    // Only file protocol URLs are supported by this importer
    if (url.scheme != 'file') return null;
    final String stylesheetPath;
    try {
      stylesheetPath = p.fromUri(url);
    } on ArgumentError {
      return null;
    }

    final directory = p.dirname(stylesheetPath);
    final extension = p.extension(stylesheetPath);
    final hasStyleExtension = extension == '.scss' || extension == '.sass' || extension == '.css';
    // Remove the style extension if present to allow adding the `.import` suffix
    final base = p.basename(stylesheetPath);
    final filename = hasStyleExtension ? base.substring(0, base.length - extension.length) : base;

    final importPotentials = <String>{};
    final defaultPotentials = <String>{};

    if (hasStyleExtension) {
      if (fromImport) {
        importPotentials.add('$filename.import$extension');
        importPotentials.add('_$filename.import$extension');
      }
      defaultPotentials.add('$filename$extension');
      defaultPotentials.add('_$filename$extension');
    } else {
      if (fromImport) {
        importPotentials.add('$filename.import.scss');
        importPotentials.add('$filename.import.sass');
        importPotentials.add('$filename.import.css');
        importPotentials.add('_$filename.import.scss');
        importPotentials.add('_$filename.import.sass');
        importPotentials.add('_$filename.import.css');
      }
      defaultPotentials.add('$filename.scss');
      defaultPotentials.add('$filename.sass');
      defaultPotentials.add('$filename.css');
      defaultPotentials.add('_$filename.scss');
      defaultPotentials.add('_$filename.sass');
      defaultPotentials.add('_$filename.css');
    }

    // Upstream matches the candidates against a directory listing; probing
    // the import-only candidates first gives the same result, since the
    // regular candidates only matter when none of them exists.
    final foundImports = [
      for (final candidate in importPotentials)
        if (files.read(p.join(directory, candidate)) != null) candidate,
    ];
    // `foundImports` will only contain elements if `fromImport` is true
    var result = _checkFound(foundImports);
    if (result == null) {
      final foundDefaults = [
        for (final candidate in defaultPotentials)
          if (files.read(p.join(directory, candidate)) != null) candidate,
      ];
      result = _checkFound(foundDefaults);
    }
    if (result != null) return p.toUri(p.join(directory, result));

    if (checkDirectory && !hasStyleExtension) {
      // Check for index files using filename as a directory (upstream only
      // does when a directory of that name exists; probing its index
      // candidates finds the same files, and records that creating one would
      // satisfy the load).
      return resolveImport(url.replace(path: '${url.path}/index'), fromImport, false);
    }
    return null;
  }

  /// Checks an array of potential stylesheet files to determine if there is
  /// a valid stylesheet file. More than one discovered file may indicate an
  /// error. Throws if there are ambiguous files discovered.
  static String? _checkFound(List<String> found) {
    if (found.isEmpty) {
      // Not found
      return null;
    }

    // More than one found file may be an error
    if (found.length > 1) {
      // Presence of CSS files alongside a Sass file does not cause an error
      final foundWithoutCss = [for (final f in found) if (p.extension(f) != '.css') f];
      // If the length is zero then there are two or more css files
      // If the length is more than one than there are two or more sass/scss files
      if (foundWithoutCss.length != 1) throw StateError('Ambiguous import detected.');

      // Return the non-CSS file (sass/scss files have priority)
      // https://github.com/sass/dart-sass/blob/44d6bb6ac72fe6b93f5bfec371a1fffb18e6b76d/lib/src/importer/utils.dart#L44-L47
      return foundWithoutCss[0];
    }

    return found[0];
  }
}

/// Finds the file URL of a non-relative module specifier (`node_modules`
/// packages, Dart `package:` URLs), given the URL of the stylesheet that
/// contains the load.
typedef ModuleFinder = Uri? Function(Uri url, Uri? containingUrl);

/// Provides the Sass importer logic to resolve module (npm package)
/// stylesheet imports and also rebase any `url()` function usage within
/// those stylesheets (upstream's `AsyncModuleUrlRebasingImporter`).
class ModuleUrlRebasingImporter extends RelativeUrlRebasingImporter {
  ModuleUrlRebasingImporter(super.entryDirectory, super.files, this.finder, {super.markUrls});

  final ModuleFinder finder;

  @override
  Uri? canonicalize(Uri url) {
    if (url.scheme == 'file') return super.canonicalize(url);
    final result = finder(url, containingUrl);
    return result == null ? null : super.canonicalize(result);
  }
}

/// Provides the Sass importer logic to resolve load paths located stylesheet
/// imports via both import and use rules and also rebase any `url()`
/// function usage within those stylesheets. The rebasing will ensure that
/// the URLs in the output of the Sass compiler reflect the final filesystem
/// location of the output CSS file.
class LoadPathsUrlRebasingImporter extends RelativeUrlRebasingImporter {
  LoadPathsUrlRebasingImporter(super.entryDirectory, super.files, this.loadPaths, {super.rebase, super.markUrls});

  final List<String> loadPaths;

  @override
  Uri? canonicalize(Uri url) {
    if (url.scheme == 'file') return super.canonicalize(url);
    // Other schemes (`package:`, `pkg:`, `sass:`) never name a file in a
    // load path.
    if (url.scheme.isNotEmpty) return null;

    for (final loadPath in loadPaths) {
      final result = super.canonicalize(p.toUri(p.join(loadPath, Uri.decodeFull(url.toString()))));
      if (result != null) return result;
    }
    return null;
  }
}
