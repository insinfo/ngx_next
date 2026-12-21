// Sass and Less compilation of component and global stylesheets with Angular
// CLI 22 parity: the importers, options and diagnostics of
// angular-cli/packages/angular/build/src/tools/esbuild/stylesheets/sass-language.ts
// and less-language.ts, and angular-cli/packages/angular/build/src/tools/sass/sass-service.ts
// (@angular/build 22.3.0), on the in-process ports of Dart Sass and of less.js
// (lib/src/third_party/less/), synchronously.
//
// Sass:
//
// * Output style `expanded`, `quietDeps: true` (no deprecation warnings from
//   stylesheets loaded through load paths or modules), the configured
//   `silence`/`fatal`/`futureDeprecations`.
// * Importers: relative loads (with `url()` rebasing, see
//   rebasing_importer.dart), then modules (Dart `package:` URLs through the
//   compiler's package resolution; `node_modules` packages and `pkg:` URLs as
//   the CLI resolves them with esbuild, including its package deep-import
//   fallback), then the include paths, then the `SASS_PATH` load paths (as
//   Dart Sass adds them, without `url()` rebasing).
//
// Less (its default options, with `rewriteUrls: 'all'`):
//
// * Imports: see less_files.dart. The `url()`s of imported files are rewritten
//   by Less, relative to the entry stylesheet.
// * Less logs its warnings (those of deprecations) where the CLI does not see
//   them: they are not reported here either.
//
// Both:
//
// * Every file access goes through the compiler's `readFile` (in builds,
//   `Program.readFile`, which records what was read, found or missing):
//   stylesheets, and also the resolution probes (partial, extension and index
//   candidates, node_modules package.json files and entries). Nothing is
//   listed or stat'ed directly.
// * The files a result depends on are reported in [StylesheetResult.inputs]
//   (see there), so builds can record them and invalidate the right outputs
//   when one changes or a missing one is created.
//
// Caching: a compiled stylesheet is reused (across builds) while its source
// and the contents of all its inputs are unchanged (missing inputs still
// missing). Within a build (between two [StylesheetCompiler.beginBuild]
// calls) file contents and probes are shared by all compilations, and module
// resolutions and parsed stylesheets by the compilations of the entry
// stylesheets of one directory (one Sass import cache per entry directory,
// since rebased contents depend on it), like the CLI's per-rebuild Sass
// caches.
//
// Minification and source maps (`StyleOptions.minify` / `sourceMap`): the
// compiled CSS (Sass or Less output, or the CSS as written) is processed by the
// port of esbuild 0.28.2's CSS pipeline (lib/src/third_party/esbuild_css/), as the
// CLI bundles every stylesheet with esbuild: parsed, mangled and printed
// (minified or not), legal comments moved to the end (component styles) or
// kept in place / removed (global styles, `removeSpecialComments`), and the
// mappings composed with the source map of Sass or Less. This is part of the
// cached compilation, so an unchanged stylesheet is not processed again. The same
// port bundles the `@import`s left in the CSS (those of plain CSS files),
// when [StylesheetCompiler.resources] is set, and converts what the browsers
// of `StyleOptions.targets` do not support (nested rules, colors, vendor
// prefixes...). A stylesheet that needs none of this is used as compiled (no
// esbuild pass), unlike in the CLI, which always prints stylesheets with
// esbuild.
//
// `url()` resources (see style_resources.dart) are resolved in the resulting
// CSS when [StylesheetCompiler.resources] says where they go: the files are
// reported in [StylesheetResult.media] (the build copies them) or embedded.
// Otherwise relative URLs are rebased to the entry stylesheet and then
// resolve at runtime against the document (or the linked stylesheet).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../sass/sass.dart'
    show Deprecation, FileSpan, Importer, OutputStyle, SassException, SingleMapping, SourceSpan, Syntax, Trace;
import '../../third_party/esbuild_css/data_url.dart' show cssOfDataUrl, prettyDataUrl;
import '../../third_party/esbuild_css/minify.dart';
import '../../third_party/esbuild_css/source_map.dart' show Mapping, lineStarts;
import '../../third_party/less/less.dart' as less;
import '../../third_party/path/path.dart' as p;
import '../../third_party/sass/src/compile.dart' as c;
import '../../third_party/sass/src/import_cache.dart' show ImportCache, SharedStylesheets;
import '../../third_party/sass/src/logger.dart' show LoggerWithDeprecationType;
import '../text_file.dart';
import 'browser_targets.dart' show LoweringFilter;
import 'less_files.dart';
import 'node_module_resolver.dart';
import 'rebasing_importer.dart';
import 'style_options.dart';
import 'style_resources.dart';

/// First line of the CSS files ngx generates from Sass and Less stylesheets
/// (global stylesheets, see `lib/src/cli/global_styles.dart`).
const String generatedCssMarker = '/* GENERATED CODE - DO NOT MODIFY BY HAND.';

/// Whether [css] (the contents of a `.css` file) was generated by ngx.
bool isGeneratedCss(String css) => css.startsWith(generatedCssMarker);

/// An error or warning of a stylesheet compilation.
class StylesheetDiagnostic {
  StylesheetDiagnostic(this.message,
      {required this.isError, this.path, this.text, this.offset = 0, this.end = 0, this.inSource = false});

  final String message;
  final bool isError;

  /// The file the diagnostic is located in, with its [text]; null when it is
  /// located in the compiled inline source ([inSource]) or has no location.
  final String? path;
  final String? text;

  /// Whether [offset]/[end] are offsets in the source passed to
  /// [StylesheetCompiler.compileInline].
  final bool inSource;
  final int offset;
  final int end;

  /// Whether the diagnostic has a location ([path] or [inSource]).
  bool get hasLocation => path != null || inSource;

  /// 1-based line and column of [offset] in [text] (or [source]).
  ({int line, int column}) location([String? source]) {
    final src = text ?? source ?? '';
    var line = 1;
    var lineStart = 0;
    final limit = offset < src.length ? offset : src.length;
    for (var i = 0; i < limit; i++) {
      if (src.codeUnitAt(i) == 10) {
        line++;
        lineStart = i + 1;
      }
    }
    return (line: line, column: limit - lineStart + 1);
  }

  @override
  String toString() {
    final kind = isError ? 'error' : 'warning';
    if (path == null) return '$kind: $message';
    final loc = location();
    return '$path:${loc.line}:${loc.column}: $kind: $message';
  }
}

/// The result of compiling a stylesheet.
class StylesheetResult {
  StylesheetResult(this.css, this.diagnostics, this.inputs, {this.sourceMap, this.media = const {}});

  /// The CSS, or null when the compilation failed. It has no
  /// `sourceMappingURL` comment (see [inlineSourceMapComment] and
  /// [linkedSourceMapComment]).
  final String? css;

  /// The version 3 source map of [css] (JSON), when source maps are enabled
  /// (`StyleOptions.sourceMap`, and not hidden for component stylesheets).
  final String? sourceMap;
  final List<StylesheetDiagnostic> diagnostics;

  /// Absolute paths of the files the result depends on: a change to any of
  /// them (or the creation of a missing one) can change it. They are the
  /// entry file, the stylesheets it loaded (partials, modules, package
  /// stylesheets), the files read to resolve modules (package.json files,
  /// symbolic links), and the resolution candidates found missing by the
  /// compilations of the entry stylesheets of the same directory in the same
  /// build (Sass caches resolutions across them, so which compilation probed
  /// a candidate is not known; this may include candidates of another
  /// stylesheet of the directory). After a failure, every file probed.
  final List<String> inputs;

  /// The files the URLs of [css] refer to that must be in the
  /// [mediaDirectory] of `web/`: by their name there, the absolute path of
  /// the file to copy. They are [inputs] too, as the files looked for.
  final Map<String, String> media;

  bool get failed => css == null;
}

/// The comment that embeds [sourceMap] (JSON) in a stylesheet as a `data:`
/// URL, appended to its CSS (which ends with a newline), like esbuild's
/// `sourcemap: 'inline'`.
String inlineSourceMapComment(String sourceMap) =>
    '/*# sourceMappingURL=data:application/json;base64,${base64.encode(utf8.encode(sourceMap))} */\n';

/// The comment that links a stylesheet to its map file [url] (relative to
/// the stylesheet), like esbuild's `sourcemap: 'linked'`.
String linkedSourceMapComment(String url) => '/*# sourceMappingURL=$url */\n';

/// Compiles Sass and Less stylesheets (see the file comment).
class StylesheetCompiler {
  /// [workspaceRoot] is the package root: relative include paths resolve
  /// against it, and it scopes cached module resolutions (as the CLI's
  /// working directory). [packageResolver] maps Dart `package:` URLs to
  /// `file:` URLs. [readFile] reads every file (null: missing or not a
  /// file; default: from disk), [readBytes] those referenced by `url()`;
  /// [realPath] resolves symbolic links of
  /// node_modules resolutions (default: from the file system).
  /// [packageUrlFor] maps a `file:` URL to its Dart `package:` URL (or
  /// returns it unchanged), for the source names of stylesheets outside the
  /// package root in source maps.
  StylesheetCompiler({
    StyleOptions? options,
    String? workspaceRoot,
    Uri? Function(Uri packageUrl)? packageResolver,
    Uri? Function(Uri fileUrl)? packageUrlFor,
    String? Function(String path)? readFile,
    Uint8List? Function(String path)? readBytes,
    String Function(String path)? realPath,
    this.resources,
  })  : options = options ?? StyleOptions(),
        workspaceRoot = p.normalize(p.absolute(workspaceRoot ?? Directory.current.path)),
        _packageResolver = packageResolver,
        _packageUrlFor = packageUrlFor,
        _readFile = readFile ?? readTextFile,
        _readBytes = readBytes ?? _readBytesFromDisk,
        _nodeModules = NodeModuleResolver(production: options?.minify ?? false, realPath: realPath) {
    _includePaths = [for (final path in this.options.includePaths) p.normalize(p.join(this.workspaceRoot, path))];
    _sassPath = [
      for (final path in (this.options.sassPath ?? '').split(Platform.isWindows ? ';' : ':'))
        if (path.isNotEmpty) p.normalize(p.join(this.workspaceRoot, path)),
    ];
    _silence = this.options.silencedDeprecations;
    _fatal = this.options.fatalDeprecationSet;
    _future = this.options.futureDeprecationSet;
  }

  final StyleOptions options;
  final String workspaceRoot;
  final Uri? Function(Uri)? _packageResolver;
  final Uri? Function(Uri)? _packageUrlFor;
  final String? Function(String) _readFile;
  final Uint8List? Function(String) _readBytes;

  /// Where the files referenced by `url()` go; null: the URLs are left as
  /// they are.
  final StyleResourceOutput? resources;
  late final List<String> _includePaths;
  late final List<String> _sassPath;
  late final Set<Deprecation> _silence;
  late final Set<Deprecation> _fatal;
  late final Set<Deprecation> _future;

  static Uint8List? _readBytesFromDisk(String path) {
    try {
      return File(path).readAsBytesSync();
    } on FileSystemException {
      return null;
    }
  }

  // Per build.
  final Map<String, String?> _contents = {};
  final Map<String, _Asset?> _assets = {};
  final Map<String, _Context> _contexts = {};

  final NodeModuleResolver _nodeModules;

  // Across builds.
  final Map<String, _CacheEntry> _cache = {};

  /// Number of Sass and Less compilations run (cache misses), for statistics.
  int compilations = 0;

  /// Number of stylesheets processed by the esbuild CSS port (minified
  /// and/or mapped; cache misses), for statistics.
  int processed = 0;

  /// Starts a build: files may have changed since the previous one, so
  /// everything read from the file system is forgotten. Compiled results
  /// stay cached; they are revalidated against their inputs.
  void beginBuild() {
    _contents.clear();
    _assets.clear();
    _contexts.clear();
  }

  String? _read(String path) {
    if (_contents.containsKey(path)) return _contents[path];
    return _contents[path] = _readFile(path);
  }

  /// The file at [path], referenced by a `url()`; null when missing.
  _Asset? _asset(String path) {
    if (_assets.containsKey(path)) return _assets[path];
    final bytes = _readBytes(path);
    if (bytes == null) return _assets[path] = null;
    return _assets[path] = _Asset(mediaFileName(path, bytes), resources?.webDir == null ? dataUrl(path, bytes) : null);
  }

  /// Compiles the stylesheet file at [path] whose contents are [source]
  /// (`.scss`, `.sass`, `.less`; `.css` is returned unchanged unless processed,
  /// see [StyleOptions.minify] and [StyleOptions.sourceMap]). [global]: a
  /// global stylesheet (legal comments and
  /// hidden source maps are handled as the CLI's global styles bundle does;
  /// its CSS file is next to it), else a component stylesheet, inlined in
  /// the document unless [linked] (from its own directory: its URLs are then
  /// left as they are).
  StylesheetResult compileFile(String path, String source, {bool global = false, bool linked = false}) {
    path = p.normalize(p.absolute(path));
    final language = StyleLanguage.forPath(path);
    final kind = global ? 'global' : linked ? 'linked' : 'file';
    return _cached('$kind:$path', source, language, () {
      final urls = linked ? null : _urls(p.dirname(path), global: global);
      switch (language) {
        case StyleLanguage.css:
          return _result(_Sheet(source, path: path, isFile: true, urls: urls), global: global, inputs: [path]);
        case StyleLanguage.scss:
        case StyleLanguage.sass:
        case StyleLanguage.less:
          return _compile(source, language, urls: urls, entryPath: path, global: global);
      }
    });
  }

  /// Compiles an inline stylesheet ([source]) of [language], declared in
  /// [containingFile] (relative loads resolve against its directory, as in
  /// the CLI). [id] identifies the inline stylesheet within its file for
  /// caching (the CLI uses `?class=<name>&order=<n>`) and names it in source
  /// maps (`<containing file>?<id>`). Inline stylesheets are component
  /// stylesheets. CSS is returned unchanged unless it has to be processed
  /// (see the file comment).
  StylesheetResult compileInline(String source,
      {required String containingFile, required StyleLanguage language, required String id}) {
    containingFile = p.normalize(p.absolute(containingFile));
    if (language == StyleLanguage.css &&
        !_processes(false) &&
        (resources == null || !_hasUrl(source)) &&
        !_lowering.matches(source)) {
      return StylesheetResult(source, const [], const []);
    }
    return _cached('inline:$containingFile?$id', source, language, () {
      final urls = _urls(p.dirname(containingFile), global: false);
      switch (language) {
        case StyleLanguage.css:
          return _result(_Sheet(source, path: containingFile, inlineId: id, urls: urls), global: false, inputs: const []);
        case StyleLanguage.scss:
        case StyleLanguage.sass:
        case StyleLanguage.less:
          return _compile(source, language, urls: urls, entryPath: containingFile, global: false, inlineId: id);
      }
    });
  }

  StylesheetResult _cached(String key, String source, StyleLanguage language, StylesheetResult Function() compile) {
    final hit = _cache[key];
    if (hit != null &&
        hit.source == source &&
        hit.language == language &&
        hit.inputs.every((i) => _read(i.$1) == i.$2) &&
        hit.assets.every((a) => _asset(a.$1)?.name == a.$2)) {
      return hit.result;
    }
    final assets = _assetReads = {};
    final StylesheetResult result;
    try {
      result = compile();
    } finally {
      _assetReads = null;
    }
    _cache[key] = _CacheEntry(
        source,
        language,
        [
          for (final i in result.inputs)
            if (!assets.contains(i)) (i, _read(i)),
        ],
        [for (final a in assets) (a, _asset(a)?.name)],
        result);
    return result;
  }

  /// The files the running compilation looked for with [_asset].
  Set<String>? _assetReads;

  /// Compiles the Sass or Less stylesheet [source] into the resulting CSS of
  /// [StylesheetResult].
  StylesheetResult _compile(String source, StyleLanguage language,
      {required _UrlResolver? urls, required String entryPath, required bool global, String? inlineId}) {
    final (sheet, diagnostics, inputs) =
        _preprocess(source, language, entryPath: entryPath, inlineId: inlineId, urls: urls, map: _maps(global));
    if (sheet == null) return StylesheetResult(null, diagnostics, inputs);
    return _result(sheet, global: global, inputs: inputs, diagnostics: diagnostics);
  }

  /// Compiles the Sass or Less stylesheet [source] (with a source map if
  /// [map]); returns its CSS (null when it failed), and its diagnostics and
  /// inputs.
  (_Sheet?, List<StylesheetDiagnostic>, List<String>) _preprocess(String source, StyleLanguage language,
      {required String entryPath, required _UrlResolver? urls, required bool map, String? inlineId}) {
    compilations++;
    return language == StyleLanguage.less
        ? _compileLess(source, entryPath: entryPath, urls: urls, map: map, inlineId: inlineId)
        : _compileSass(source,
            entryPath: entryPath,
            syntax: language == StyleLanguage.sass ? Syntax.sass : Syntax.scss,
            urls: urls,
            map: map,
            inlineId: inlineId);
  }

  (_Sheet?, List<StylesheetDiagnostic>, List<String>) _compileLess(String source,
      {required String entryPath, required _UrlResolver? urls, required bool map, String? inlineId}) {
    final inline = inlineId != null;
    final files = LessCompilationFiles(
      workspaceRoot: workspaceRoot,
      nodeModules: _nodeModules,
      readFile: _read,
      readAsset: (path) {
        _assetReads?.add(path);
        return _asset(path) == null ? null : _readBytes(path);
      },
      packageResolver: _packageResolver,
    );
    if (!inline) files.inputs.add(entryPath);
    final logger = _CollectingLogger(this, p.toUri(entryPath), source, inline: inline);
    try {
      final result = less.render(
          source,
          less.LessOptions(
            filename: LessCompilationFiles.lessName(entryPath),
            paths: [for (final path in _includePaths) LessCompilationFiles.lessName(path)],
            rewriteUrls: less.RewriteUrls.all,
            // The files have their absolute path in the map.
            sourceMap:
                map ? const less.SourceMapOptions(basepath: '', outputSourceFiles: true, disableAnnotation: true) : null,
          ),
          files: files);
      final lessMap = result.map;
      final sheet = _Sheet(result.css,
          path: entryPath,
          inlineId: inlineId,
          urls: urls,
          logger: logger,
          map: lessMap == null ? null : _fromLess(lessMap));
      return (sheet, logger.diagnostics, files.inputs.toList());
    } on less.LessError catch (e) {
      final line = (e.line ?? 1) - 1;
      final column = e.line == null ? 0 : e.column!;
      final filename = e.filename;
      logger.diagnostics.add(logger.locate(
          e.message, p.toUri(filename == null ? entryPath : files.pathOf(filename)), line, column, line, column,
          isError: true));
      return (null, logger.diagnostics, files.inputs.toList());
    }
  }

  /// Compiles the Sass stylesheet [source], see [_preprocess].
  (_Sheet?, List<StylesheetDiagnostic>, List<String>) _compileSass(String source,
      {required String entryPath,
      required Syntax syntax,
      required _UrlResolver? urls,
      required bool map,
      String? inlineId}) {
    final inline = inlineId != null;
    final entryUrl = p.toUri(entryPath);
    final entryDirectory = p.dirname(entryPath);
    final context = _contexts[entryDirectory] ??= _Context(this, entryDirectory);
    final logger = _CollectingLogger(this, entryUrl, source, inline: inline);
    final inputs = <String>{if (!inline) entryPath};
    final probes = context.probes = _Probes();
    // What a successful result depends on besides the stylesheets it loaded
    // (see [StylesheetResult.inputs]).
    void addResolution() => inputs
      ..addAll(probes.dependencies)
      ..addAll(probes.misses);
    void addLoaded(Iterable<Uri> urls) {
      for (final url in urls) {
        if (url.scheme == 'file' && url != entryUrl) inputs.add(p.fromUri(url));
      }
    }

    try {
      final result = c.compileString(
        source,
        syntax: syntax,
        logger: logger,
        // A new import cache per compilation (as each compilation of the
        // CLI), so that every load is resolved again, through [_Context.read]
        // into [probes]; the resolutions are memoized by the importers and
        // the parsed stylesheets shared through [_Context.parses].
        importCache: ImportCache.only(context.importers, sharedStylesheets: context.parses),
        importer: context.relative,
        url: entryUrl,
        style: OutputStyle.expanded,
        quietDeps: true,
        // The CSS is inlined into Dart code or served as UTF-8.
        charset: false,
        silenceDeprecations: _silence,
        fatalDeprecations: _fatal,
        futureDeprecations: _future,
        sourceMap: map,
      );
      addLoaded(result.loadedUrls);
      addResolution();
      final sassMap = map ? result.sourceMap : null;
      final sheet = _Sheet(result.css,
          path: entryPath,
          inlineId: inlineId,
          urls: urls,
          logger: logger,
          map: sassMap == null ? null : _fromSass(sassMap));
      return (sheet, logger.diagnostics, inputs.toList());
    } on SassException catch (e) {
      addLoaded(e.loadedUrls);
      final span = e.span;
      if (span.sourceUrl case final url? when url.scheme == 'file' && url != entryUrl) inputs.add(p.fromUri(url));
      // A load that could not be resolved may succeed once one of the
      // candidates exists; an ambiguous one once one of the candidates is
      // removed.
      addResolution();
      inputs.addAll(probes.probed);
      logger.diagnostics.add(logger.locate(e.message, span.sourceUrl, span.start.line, span.start.column,
          span.end.line, span.end.column, fallbackText: span.file.getText(0), isError: true));
      return (null, logger.diagnostics, inputs.toList());
    }
  }

  /// Whether stylesheets of this kind ([global] or component) are processed
  /// by the esbuild CSS port.
  bool _processes(bool global) => global ? options.processGlobalStyles : options.processComponentStyles;

  late final LoweringFilter _lowering = LoweringFilter(options.targets);

  /// Whether [css] has something that the browsers of [StyleOptions.targets]
  /// do not support.
  bool _needsLowering(String css) {
    if (!_lowering.matches(css)) return false;
    String print(CssTargets? targets) => minifyCss(
            css, CssMinifyOptions(minifySyntax: false, minifyWhitespace: false, targets: targets))
        .css;
    return print(options.targets) != print(null);
  }

  /// Whether stylesheets of this kind get source maps (component stylesheet
  /// maps are disabled when hidden, as in the CLI).
  bool _maps(bool global) => options.sourceMap && (global || !options.sourceMapHidden);

  static final RegExp _url = RegExp(r'url\(', caseSensitive: false);
  static final RegExp _import = RegExp('@import', caseSensitive: false);

  /// Whether [css] may refer to files.
  static bool _hasUrl(String css) => css.contains(_url) || css.contains(_import);

  /// The resolution of the URLs of a stylesheet in [directory].
  _UrlResolver? _urls(String directory, {required bool global}) {
    final output = resources;
    return output == null ? null : _UrlResolver(this, output, directory, global: global);
  }

  /// The result of the entry stylesheet [sheet], which depends on [inputs].
  StylesheetResult _result(_Sheet sheet,
      {required bool global,
      required List<String> inputs,
      List<StylesheetDiagnostic> diagnostics = const []}) {
    final css = sheet.css;
    if (_processes(global) || _needsLowering(css)) {
      return _process(sheet, global: global, inputs: inputs, diagnostics: diagnostics);
    }
    final urls = sheet.urls;
    if (urls == null || !_hasUrl(css)) return StylesheetResult(joinRebasedUrls(css), diagnostics, inputs);
    // The stylesheets it imports are bundled (the CLI bundles every
    // stylesheet); otherwise it is used as compiled.
    if (css.contains(_import)) {
      for (final (url, start, end) in cssImports(css)) {
        if (urls.resolveImport(url, start, end) == null) continue;
        urls.messages.clear();
        return _process(sheet, global: global, inputs: inputs, diagnostics: diagnostics);
      }
    }
    final rewritten = rewriteCssUrls(css, urls.rewrite);
    return StylesheetResult(joinRebasedUrls(rewritten), [...diagnostics, ..._located(urls.messages, sheet)],
        {...inputs, ...?_assetReads}.toList(),
        media: urls.media);
  }

  /// Processes [entry] with the esbuild CSS port (bundles the stylesheets it
  /// imports, converts it for [StyleOptions.targets], minifies it and/or maps
  /// it, see the file comment), like the CLI's esbuild stylesheet bundles.
  StylesheetResult _process(_Sheet entry,
      {required bool global,
      required List<String> inputs,
      required List<StylesheetDiagnostic> diagnostics}) {
    processed++;
    final map = _maps(global);
    final entryUrl = p.toUri(entry.path);
    final dependencies = [...inputs];
    final all = [...diagnostics];
    final sheets = Map<CssFile, _Sheet>.identity();
    final imported = <String, CssFile?>{};
    var failed = false;

    late final CssFile? Function(String path) import;
    CssFile fileOf(_Sheet sheet) {
      final url = p.toUri(sheet.path);
      final path = sheet.path;
      final urls = sheet.urls;
      final file = CssFile(
        sheet.css,
        inputSourceMap: sheet.map,
        // The `sourceMappingURL` comment of a CSS file is followed, as esbuild
        // does for its inputs; for third-party stylesheets only with
        // [StyleOptions.sourceMapVendor].
        loadSourceMap: sheet.isFile ? (url) => _loadSourceMap(url, path, dependencies) : null,
        packagePath: sheet.isDataUrl ? '' : _packagePath(path),
        comment: path == _UrlResolver.disabled
            ? null
            : sheet.isDataUrl
                ? prettyDataUrl(path)
                : _sourceName(url.toString(), url, sheet.inlineId).$1,
        rewriteUrl: urls?.rewrite,
        resolveImport: urls == null
            ? null
            : (url, start, end) {
                final path = urls.resolveImport(url, start, end);
                return path == null ? null : import(path);
              },
      );
      sheets[file] = sheet;
      return file;
    }

    // An import that fails to compile is bundled as an empty stylesheet.
    import = (path) {
      if (imported.containsKey(path)) return imported[path];
      if (path == entry.path && entry.inlineId == null) {
        return imported[path] = sheets.keys.firstWhere((f) => identical(sheets[f], entry));
      }
      if (path == _UrlResolver.disabled || path.startsWith('data:')) {
        return imported[path] =
            fileOf(_Sheet(path == _UrlResolver.disabled ? '' : cssOfDataUrl(path)!,
                path: path, isDataUrl: true, urls: entry.urls!.forDataUrl()));
      }
      dependencies.add(path);
      final source = _read(path) ?? '';
      final urls = entry.urls!.forImport(p.dirname(path));
      _Sheet? sheet;
      switch (StyleLanguage.forPath(path)) {
        case StyleLanguage.css:
          sheet = _Sheet(source, path: path, isFile: true, urls: urls);
        case final StyleLanguage language:
          final (compiled, diagnostics, inputs) =
              _preprocess(source, language, entryPath: path, urls: urls, map: map);
          sheet = compiled;
          all.addAll([
            for (final d in diagnostics)
              d.path != null || !d.inSource
                  ? d
                  : StylesheetDiagnostic(d.message,
                      isError: d.isError, path: path, text: source, offset: d.offset, end: d.end),
          ]);
          dependencies.addAll(inputs);
      }
      if (sheet == null) failed = true;
      return imported[path] = fileOf(sheet ?? _Sheet('', path: path, isFile: true, urls: urls));
    };

    // The entry is in [sheets] before its imports are resolved.
    final file = fileOf(entry);
    final bundle = bundleCss(
        file,
        CssBundleOptions(
          minifySyntax: options.minify,
          minifyWhitespace: options.minify,
          // The CLI's global styles bundle sets `legalComments`; component
          // stylesheet bundles use esbuild's default (`eof`).
          legalComments: global
              ? (options.removeSpecialComments ? LegalComments.none : LegalComments.inline)
              : LegalComments.endOfFile,
          sourceMap: map,
          targets: options.targets,
        ));
    sheets.forEach((file, sheet) {
      all.addAll(_located([
        for (final (f, message) in bundle.messages)
          if (identical(f, file)) message,
        ...?sheet.urls?.messages,
      ], sheet));
    });
    final reads = {...dependencies, ...?_assetReads}.toList();
    if (failed) return StylesheetResult(null, all, reads);

    String? sourceMap;
    if (bundle.mappings case final mappings?) {
      final sources = <String>[];
      final contents = <String?>[];
      final ignoreList = <int>[];
      for (final (file, map) in bundle.sources) {
        final sheet = sheets[file]!;
        if (sheet.isDataUrl) {
          sources.add('dataurl:${sheet.path}');
          contents.add(sheet.css);
          continue;
        }
        final url = p.toUri(sheet.path);
        contents.addAll(map?.sourcesContent ?? [sheet.css]);
        for (final source in map?.sources ?? [url.toString()]) {
          final (name, thirdParty) = _sourceName(source, sheet == entry ? entryUrl : url, sheet.inlineId);
          if (thirdParty && !options.sourceMapVendor) ignoreList.add(sources.length);
          sources.add(name);
        }
      }
      sourceMap = sourceMapJson(
          sources: sources,
          sourcesContent: options.sourcesContent ? contents : null,
          mappings: mappings,
          names: bundle.names,
          ignoreList: ignoreList);
    }
    return StylesheetResult(joinRebasedUrls(bundle.css), all, reads,
        sourceMap: sourceMap, media: entry.urls?.media ?? const {});
  }

  /// The name of the third-party stylesheet [path] in the notices of its
  /// legal comments; empty for a first-party one.
  String _packagePath(String path) {
    if (!_isThirdParty(path)) return '';
    final segments = p.split(path);
    final at = segments.lastIndexOf('node_modules');
    return at < 0 ? _relativeName(path) : segments.skip(at + 1).join('/');
  }

  /// The diagnostics of the [messages] about the CSS of [sheet].
  List<StylesheetDiagnostic> _located(List<LogMessage> messages, _Sheet sheet) {
    final all = <StylesheetDiagnostic>[];
    final css = sheet.css;
    final logger = sheet.logger;
    for (final m in messages) {
      final end = m.offset + m.length;
      if (sheet.isFile) {
        all.add(StylesheetDiagnostic(m.text,
            isError: m.isError, path: sheet.path, text: css, offset: m.offset, end: end));
      } else if (sheet.isDataUrl) {
        all.add(StylesheetDiagnostic('${m.text} (in the imported stylesheet ${prettyDataUrl(sheet.path)})',
            isError: m.isError));
      } else if (logger == null) {
        all.add(StylesheetDiagnostic(m.text, isError: m.isError, inSource: true, offset: m.offset, end: end));
      } else {
        // In the CSS compiled by Sass or Less: located in its sources through
        // their source map when there is one.
        final (line, column) = _lineColumn(css, m.offset);
        final mapping = sheet.map?.find(line, column);
        all.add(mapping != null
            ? logger.locate(m.text, Uri.parse(sheet.map!.sources[mapping.sourceIndex]), mapping.originalLine,
                mapping.originalColumn, mapping.originalLine, mapping.originalColumn, isError: m.isError)
            : StylesheetDiagnostic('${m.text} (in the CSS compiled from ${p.basename(sheet.path)}, line ${line + 1}, '
                'column ${column + 1})',
                isError: m.isError));
      }
    }
    return all;
  }

  /// The map of a Sass compilation as an esbuild input source map (sources
  /// are the canonical URLs of the loaded stylesheets).
  static InputSourceMap _fromSass(SingleMapping map) {
    final mappings = <Mapping>[];
    for (final line in map.lines) {
      for (final e in line.entries) {
        final source = e.sourceUrlId;
        if (source == null) continue;
        mappings.add(Mapping(line.line, e.column, source, e.sourceLine!, e.sourceColumn!, e.sourceNameId ?? -1));
      }
    }
    return InputSourceMap(map.urls, [
      for (final f in map.files)
        if (f == null) null else joinRebasedUrls(f.getText(0))
    ], mappings, map.names);
  }

  /// The map of a Less compilation as an esbuild input source map.
  static InputSourceMap _fromLess(less.SourceMapGenerator map) => InputSourceMap(
      [for (final source in map.sources) p.toUri(source).toString()],
      map.sourcesContent ?? const [],
      [
        for (final m in map.mappings)
          Mapping(m.generatedLine, m.generatedColumn, m.source, m.originalLine, m.originalColumn, -1)
      ],
      const []);

  /// Loads the source map [url] of the CSS file [cssPath] (its
  /// `sourceMappingURL` comment), recording the map file in [inputs]. Its
  /// sources are resolved to absolute URLs.
  InputSourceMap? _loadSourceMap(String url, String cssPath, List<String> inputs) {
    if (_isThirdParty(cssPath) && !options.sourceMapVendor) return null;
    final ref = Uri.tryParse(url);
    if (ref == null) return null;
    final cssUrl = p.toUri(cssPath);
    Uri mapUrl;
    String? json;
    if (ref.scheme == 'data') {
      final data = ref.data;
      if (data == null) return null;
      mapUrl = cssUrl;
      try {
        json = utf8.decode(data.contentAsBytes());
      } on FormatException {
        return null;
      }
    } else if (ref.scheme.isEmpty || ref.scheme == 'file') {
      mapUrl = cssUrl.resolveUri(ref);
      final mapPath = p.fromUri(mapUrl);
      // Recorded found or missing: creating or changing it changes the map.
      inputs.add(mapPath);
      json = _read(mapPath);
    } else {
      return null;
    }
    if (json == null) return null;
    final map = InputSourceMap.parse(json);
    if (map == null) return null;
    return InputSourceMap(
        [for (final s in map.sources) mapUrl.resolve(s).toString()], map.sourcesContent, map.mappings, map.names);
  }

  /// The name of the source [url] in source maps, and whether it is a
  /// third-party stylesheet. Sources are relative to the package root
  /// (`lib/src/app.scss`), `packages/<package>/<path>` for Dart packages
  /// outside it (the URL `ngx serve` serves them at), never absolute paths.
  /// The entry of an inline stylesheet is `<containing file>?<id>`.
  (String, bool) _sourceName(String url, Uri entryUrl, String? inlineId) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'file') return (url, false);
    final path = p.fromUri(uri);
    if (inlineId != null && uri == entryUrl) return ('${_relativeName(path)}?$inlineId', false);
    return (_relativeName(path), _isThirdParty(path));
  }

  /// [path] relative to the package root, with `/` separators (see
  /// [_sourceName]).
  String _relativeName(String path) {
    if (!p.isWithin(workspaceRoot, path)) {
      final package = _packageUrlFor?.call(p.toUri(path));
      if (package != null && package.scheme == 'package') return 'packages/${package.path}';
    }
    return p.split(p.relative(path, from: workspaceRoot)).join('/');
  }

  /// Whether [path] is a third-party stylesheet: in `node_modules` (as the
  /// CLI's source map ignore list and esbuild's legal comment attribution
  /// decide), or outside the package root (Dart package dependencies).
  bool _isThirdParty(String path) => p.split(path).contains('node_modules') || !p.isWithin(workspaceRoot, path);

  /// The 0-based line and column of [offset] in [text] (esbuild's line
  /// breaks; columns in UTF-16 code units).
  static (int, int) _lineColumn(String text, int offset) {
    final starts = lineStarts(text);
    var lo = 0;
    var hi = starts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (starts[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return (lo, offset - starts[lo]);
  }

  /// Finds a module specifier (upstream's `findFileUrl` of the CLI's Sass
  /// language plugin), plus Dart `package:` URLs.
  Uri? _findModule(Uri url, Uri? containingUrl, _Context context) {
    if (url.scheme == 'package') return _packageResolver?.call(url);
    final specifier = url.toString();
    final containingPath = containingUrl?.scheme == 'file' ? p.fromUri(containingUrl) : null;
    final resolveDir = containingPath != null ? p.dirname(containingPath) : workspaceRoot;
    final isPackage = _isPackageUrl(specifier);
    final scope = _packageScope(containingPath);
    final cacheKey = isPackage ? '$scope:$specifier' : '${containingUrl ?? ''}:$specifier';
    return context.resolve('module $cacheKey', () {
      final path = specifier.startsWith('pkg:') ? specifier.substring(4) : specifier;
      final result = _nodeModules.resolve(path, resolveDir, context);
      if (result != null) return p.toUri(result.path);
      // Check for package deep imports
      if (!isPackage) return null;
      final (packageName, pathSegments) = _parsePackageName(specifier);
      // Caching package root locations is particularly beneficial for
      // `@material/*` packages which extensively use deep imports.
      final rootKey = '$scope:$packageName';
      final packageRoot = context.resolve('package root $rootKey', () {
        // Use the required presence of a package root `package.json` file to resolve the location
        final packageJson = _nodeModules.resolve('$packageName/package.json', resolveDir, context)?.path;
        if (packageJson == null) return null;
        // The root depends on it (it is not a loaded stylesheet).
        context.readDependency(packageJson);
        return p.dirname(packageJson);
      });
      // Package not found could be because of an error or the specifier is
      // intended to be found via a later stage of the resolution process
      // (`loadPaths`, etc.).
      if (packageRoot != null) return p.toUri(p.joinAll([packageRoot, ...pathSegments]));
      return null;
    });
  }

  /// Upstream's `isPackageUrl`.
  static bool _isPackageUrl(String url) {
    if (url.startsWith('pkg:')) return true;
    return url.isNotEmpty && !url.startsWith('.') && !url.startsWith('/') && !url.startsWith(r'\') && !url.contains(':');
  }

  /// Upstream's `parsePackageName`.
  static (String, List<String>) _parsePackageName(String url) {
    final parts = (url.startsWith('pkg:') ? url.substring(4) : url).split('/');
    final hasScope = parts.length >= 2 && parts[0].startsWith('@');
    final nameOrScope = parts[0];
    final nameOrFirstPath = parts.length > 1 ? parts[1] : null;
    final pathPart = parts.length > 2 ? parts.sublist(2) : const <String>[];
    final packageName = hasScope ? '$nameOrScope/$nameOrFirstPath' : nameOrScope;
    final segments = !hasScope && nameOrFirstPath != null && nameOrFirstPath.isNotEmpty
        ? [nameOrFirstPath, ...pathPart]
        : pathPart;
    return (packageName, segments);
  }

  /// Upstream's `getPackageScope`: the scope that qualifies the cached
  /// package resolutions of a stylesheet. A stylesheet within `node_modules`
  /// uses the root of its enclosing package, since every file of a package
  /// resolves its dependencies against the same `node_modules` directories.
  /// All other stylesheets use the working directory, allowing component
  /// stylesheets to share package resolutions.
  String _packageScope(String? containingPath) {
    final segments = containingPath == null ? const <String>[] : p.split(p.dirname(containingPath));
    final index = segments.lastIndexOf('node_modules');
    if (index == -1) return workspaceRoot;
    final packageNameLength = index + 1 < segments.length && segments[index + 1].startsWith('@') ? 2 : 1;
    final end = (index + 1 + packageNameLength).clamp(0, segments.length);
    return p.joinAll(segments.sublist(0, end));
  }
}

class _CacheEntry {
  _CacheEntry(this.source, this.language, this.inputs, this.assets, this.result);
  final String source;
  final StyleLanguage language;

  /// Each input with its contents when compiled (null: missing).
  final List<(String, String?)> inputs;

  /// Each file looked for by the resolution of a `url()`, with its name in
  /// the media directory (which has the hash of its contents; null:
  /// missing).
  final List<(String, String?)> assets;
  final StylesheetResult result;
}

/// A stylesheet as CSS: the one compiled, or one that its CSS imports.
class _Sheet {
  _Sheet(this.css,
      {required this.path, this.isFile = false, this.isDataUrl = false, this.inlineId, this.urls, this.logger, this.map});

  final String css;

  /// The stylesheet, or the file declaring an inline one ([inlineId]); see
  /// also [isDataUrl].
  final String path;

  /// Whether [css] is the content of [path], as written.
  final bool isFile;

  /// Whether [path] is the `data:` URL of an `@import`.
  final bool isDataUrl;
  final String? inlineId;

  /// The resolution of its URLs; null: they are left as they are.
  final _UrlResolver? urls;

  /// The logger of the Sass or Less compilation of [css], and the map of [css]
  /// to its sources.
  final _CollectingLogger? logger;
  final InputSourceMap? map;
}

/// A file referenced by a `url()`.
class _Asset {
  _Asset(this.name, this.dataUrl);

  /// Its name in the media directory.
  final String name;

  /// Set for a library (see [StyleResourceOutput]).
  final String? dataUrl;
}

/// Resolves the URLs of one stylesheet (see style_resources.dart).
class _UrlResolver implements StylesheetFiles {
  _UrlResolver(this.compiler, this.output, this.directory, {required this.global})
      : entryDirectory = directory,
        inDataUrl = false,
        media = {};

  _UrlResolver._import(_UrlResolver entry, this.directory, {this.inDataUrl = false})
      : compiler = entry.compiler,
        output = entry.output,
        entryDirectory = entry.entryDirectory,
        global = entry.global,
        media = entry.media;

  /// The resolver of a stylesheet of [directory] bundled into this one.
  _UrlResolver forImport(String directory) => _UrlResolver._import(this, directory);

  /// The resolver of a stylesheet that this one imports with a `data:` URL.
  _UrlResolver forDataUrl() => _UrlResolver._import(this, directory, inDataUrl: true);

  final StylesheetCompiler compiler;
  final StyleResourceOutput output;

  /// Whether the stylesheet has no directory: nothing is relative to it.
  final bool inDataUrl;

  /// The directory of the stylesheet.
  final String directory;

  /// The directory of the entry stylesheet.
  final String entryDirectory;

  /// Whether the CSS is a file in [entryDirectory], else it is in the
  /// document.
  final bool global;

  /// See [StylesheetResult.media].
  final Map<String, String> media;
  final List<LogMessage> messages = [];

  /// The URL [text] without the directory Sass rebased it by, and that
  /// directory (see [rebasedUrlMarker]).
  static (String, String) _split(String text) {
    final marker = text.indexOf(rebasedUrlMarker);
    return marker < 0
        ? (text, '')
        : (text.substring(marker + rebasedUrlMarker.length), text.substring(0, marker));
  }

  /// [url], of a stylesheet in [rebase], relative to the entry stylesheet.
  String _rebased(String url, String rebase) {
    if (directory != entryDirectory) rebase = p.join(p.relative(directory, from: entryDirectory), rebase);
    return rebase.isEmpty ? url : '${p.split(p.normalize(rebase)).join('/')}/$url';
  }

  /// The stylesheet imported by the `@import` of [text] at [start]..[end]: a
  /// file, the `data:` URL of one, or [disabled]; null when it is loaded by the
  /// browser.
  String? resolveImport(String text, int start, int end) {
    final (url, rebase) = _split(text);
    if (url.startsWith('data:')) {
      try {
        return cssOfDataUrl(url) == null ? null : url;
      } on FormatException catch (e) {
        messages.add(LogMessage(false, start, end - start, 'Could not load data URL: ${e.message}'));
        return null;
      }
    }
    // `#name` is in the `imports` of package.json.
    if ((isExternalUrl(url) && !url.startsWith('#')) || hasOtherScheme(url)) return null;
    final path = _find(url, rebase) ?? _find(url.substring(0, urlSuffixStart(url)), rebase);
    if (path == null && !_isPublished(_rebased(url, rebase))) _unresolved(url, start, end);
    return path;
  }

  String rewrite(String text, int start, int end, CssUrlKind kind) {
    final (url, rebase) = _split(text);
    if (kind == CssUrlKind.unused || isExternalUrl(url) || hasOtherScheme(url)) return url;
    final rebased = _rebased(url, rebase);
    if (kind == CssUrlKind.import) return rebased;

    var suffix = '';
    var path = _find(url, rebase);
    if (path == null) {
      final at = urlSuffixStart(url);
      if (at < url.length) {
        suffix = url.substring(at);
        path = _find(url.substring(0, at), rebase);
      }
    }
    if (path == null) {
      if (!_isPublished(rebased)) _unresolved(url, start, end);
      return rebased;
    }
    if (path == disabled) return '';
    final asset = compiler._asset(path)!;
    if (asset.dataUrl case final data?) return suffix.startsWith('#') ? '$data$suffix' : data;
    final webDir = output.webDir!;
    final base = global ? entryDirectory : webDir;
    final deployUrl = compiler.options.deployUrl;
    if (p.isWithin(webDir, path)) {
      // With a deploy URL, the files of `web/` are under it.
      if (deployUrl != null) return '$deployUrl${relativeUrl(path, webDir).substring(2)}$suffix';
      final written = rebased.substring(0, rebased.length - suffix.length);
      // Already relative to the document (or to the CSS file).
      if (rebased == text && p.equals(p.normalize(p.join(base, written)), path)) return text;
      return '${relativeUrl(path, base)}$suffix';
    }
    media[asset.name] = path;
    final options = compiler.options;
    final name = options.mediaHashing ? asset.name : unhashedMediaFileName(asset.name);
    final published = p.join(webDir, options.mediaOutputDirectory, name);
    if (deployUrl != null) return '$deployUrl${relativeUrl(published, webDir).substring(2)}$suffix';
    return '${relativeUrl(published, base)}$suffix';
  }

  /// The file [url] names: relative to the stylesheet that has it (in
  /// [rebase], relative to [directory]), a file of a Dart package
  /// (`package:`), or of a package of `node_modules`; or [disabled].
  String? _find(String url, String rebase) {
    if (url.startsWith('package:')) {
      final uri = Uri.tryParse(url);
      final file = uri == null ? null : compiler._packageResolver?.call(uri);
      if (file == null || file.scheme != 'file') return null;
      final path = p.normalize(p.fromUri(file));
      return _exists(path) ? path : null;
    }
    if (inDataUrl) return null;
    final from = p.normalize(p.join(directory, rebase));
    final path = p.normalize(p.join(from, url));
    if (!compiler._nodeModules.isRemapped(path, this)) {
      if (_exists(path)) return path;
      if (url.startsWith('.') || url.startsWith('~') || url.startsWith('^')) return null;
    }
    final found = compiler._nodeModules.resolve(url, from, this);
    if (found == null) return null;
    if (found.disabled) return disabled;
    return _exists(found.path) ? found.path : null;
  }

  /// The file that a package does without (see [ResolvedModule]).
  static const String disabled = '';

  bool _exists(String path) {
    compiler._assetReads?.add(path);
    return compiler._asset(path) != null;
  }

  /// Whether [url] resolves at runtime: a file of `web/`, or of a Dart
  /// package by the path development servers serve it at.
  bool _isPublished(String url) {
    if (inDataUrl) return false;
    var path = url.substring(0, urlSuffixStart(url));
    try {
      path = Uri.decodeComponent(path);
    } on ArgumentError {
      // Not escaped.
    }
    if (path.startsWith('packages/')) {
      final file = compiler._packageResolver?.call(Uri(scheme: 'package', path: path.substring('packages/'.length)));
      if (file != null && file.scheme == 'file' && _exists(p.normalize(p.fromUri(file)))) return true;
    }
    final webDir = output.webDir;
    return webDir != null && _exists(p.normalize(p.join(webDir, path)));
  }

  void _unresolved(String url, int start, int end) {
    final hint = switch (url[0]) {
      '~' => ' You can remove the tilde and use a relative path to reference it.',
      '^' => ' You can remove the caret.',
      _ => '',
    };
    messages.add(LogMessage(
        false,
        start,
        end - start,
        'Could not resolve "$url": it is not a file relative to the stylesheet or in a package, '
        'and the URL is left as it is.$hint'));
  }

  // The files read by the resolution in `node_modules`.

  @override
  String? read(String path) {
    if (p.basename(path) == 'package.json') return readDependency(path);
    return _exists(path) ? '' : null;
  }

  @override
  String? readDependency(String path) {
    compiler._assetReads?.add(path);
    compiler._asset(path);
    return compiler._read(path);
  }
}

/// The files a compilation probed, those found missing, and the
/// non-stylesheet files its resolutions depend on.
class _Probes {
  final Set<String> probed = {};
  final Set<String> misses = {};
  final Set<String> dependencies = {};

  void addAll(_Probes other) {
    probed.addAll(other.probed);
    misses.addAll(other.misses);
    dependencies.addAll(other.dependencies);
  }
}

/// The importers, module resolutions and parsed stylesheets shared by the
/// compilations of the entry stylesheets of one directory during a build
/// (rebased contents depend on the entry directory). Module resolutions are
/// cached by upstream for a whole rebuild; here per directory, with the files
/// each resolution probed, which are added to the probes of every
/// compilation that uses it.
class _Context implements StylesheetFiles {
  _Context(this.compiler, String entryDirectory) {
    final mark = compiler.resources != null;
    relative = RelativeUrlRebasingImporter(entryDirectory, this, markUrls: mark);
    // Not the importers `ImportCache(importers:)` adds for `SASS_PATH`
    // (Dart Sass filesystem importers, which would read the file system
    // directly): the same load paths, read through [read].
    importers = <Importer>[
      ModuleUrlRebasingImporter(entryDirectory, this, (url, containingUrl) => compiler._findModule(url, containingUrl, this),
          markUrls: mark),
      if (compiler._includePaths.isNotEmpty)
        LoadPathsUrlRebasingImporter(entryDirectory, this, compiler._includePaths, markUrls: mark),
      if (compiler._sassPath.isNotEmpty)
        LoadPathsUrlRebasingImporter(entryDirectory, this, compiler._sassPath, rebase: false),
    ];
  }

  final StylesheetCompiler compiler;
  late final RelativeUrlRebasingImporter relative;
  late final List<Importer> importers;
  final SharedStylesheets parses = SharedStylesheets();

  /// Module resolutions (upstream's `scope:url` / `containingUrl:url` keys,
  /// and the package roots of the deep import fallback), with their probes.
  final Map<String, (Object?, _Probes)> _resolutions = {};

  /// The probes of the running compilation.
  _Probes probes = _Probes();

  /// The resolution of [key], computed by [resolve] once.
  T resolve<T>(String key, T Function() resolve) {
    final outer = probes;
    final cached = _resolutions[key];
    if (cached != null) {
      outer.addAll(cached.$2);
      return cached.$1 as T;
    }
    final own = probes = _Probes();
    final T result;
    try {
      result = resolve();
    } finally {
      probes = outer;
    }
    _resolutions[key] = (result, own);
    outer.addAll(own);
    return result;
  }

  @override
  String? read(String path) {
    final contents = compiler._read(path);
    probes.probed.add(path);
    if (contents == null) probes.misses.add(path);
    return contents;
  }

  @override
  String? readDependency(String path) {
    final contents = read(path);
    if (contents != null) probes.dependencies.add(path);
    return contents;
  }
}

/// Collects the diagnostics of a compilation: Sass warnings and `@debug`
/// messages (upstream's logger reports warnings to esbuild; `@debug` output is a
/// warning here).
class _CollectingLogger extends LoggerWithDeprecationType {
  _CollectingLogger(this.compiler, this.entryUrl, this.source, {required this.inline});

  final StylesheetCompiler compiler;
  final Uri entryUrl;
  final String source;
  final bool inline;
  final List<StylesheetDiagnostic> diagnostics = [];

  @override
  void internalWarn(String message, {FileSpan? span, Trace? trace, Deprecation? deprecation}) {
    final text = deprecation == null ? message : 'Deprecation [${deprecation.id}]: $message';
    if (span != null) {
      diagnostics.add(locate(text, span.sourceUrl, span.start.line, span.start.column, span.end.line, span.end.column,
          fallbackText: span.file.getText(0)));
      return;
    }
    // `@warn` has a stack trace but no span: locate it at the innermost frame.
    final frame = trace?.frames.firstOrNull;
    final line = frame?.line;
    if (frame != null && line != null) {
      final column = (frame.column ?? 1) - 1;
      diagnostics.add(locate(text, frame.uri, line - 1, column, line - 1, column));
      return;
    }
    diagnostics.add(StylesheetDiagnostic(text, isError: false));
  }

  @override
  void debug(String message, SourceSpan span) {
    diagnostics.add(locate('DEBUG: $message', span.sourceUrl, span.start.line, span.start.column, span.end.line,
        span.end.column));
  }

  /// A diagnostic at the 0-based [line]/[column] range of [url].
  StylesheetDiagnostic locate(String message, Uri? url, int line, int column, int endLine, int endColumn,
      {String? fallbackText, bool isError = false}) {
    if (url == entryUrl) {
      final start = _offset(source, line, column);
      final end = _offset(source, endLine, endColumn);
      return inline
          ? StylesheetDiagnostic(message, isError: isError, inSource: true, offset: start, end: end)
          : StylesheetDiagnostic(message,
              isError: isError, path: p.fromUri(url), text: source, offset: start, end: end);
    }
    if (url != null && url.scheme == 'file') {
      final path = p.fromUri(url);
      // Offsets in the file as written (rebased `url()`s may have shifted
      // columns of the text Sass parsed).
      final text = compiler._read(path) ?? fallbackText ?? '';
      return StylesheetDiagnostic(message,
          isError: isError, path: path, text: text, offset: _offset(text, line, column), end: _offset(text, endLine, endColumn));
    }
    return StylesheetDiagnostic(message, isError: isError);
  }

  /// The offset of 0-based [line] / [column] in [text] (clamped to the line).
  static int _offset(String text, int line, int column) {
    var start = 0;
    for (var l = 0; l < line; l++) {
      final nl = text.indexOf('\n', start);
      if (nl == -1) return text.length;
      start = nl + 1;
    }
    var lineEnd = text.indexOf('\n', start);
    if (lineEnd == -1) lineEnd = text.length;
    final offset = start + column;
    return offset > lineEnd ? lineEnd : offset;
  }
}
