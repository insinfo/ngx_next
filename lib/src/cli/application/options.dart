// The options of the application output of `ngx build`: the options of the
// Angular CLI application builder (@angular/build:application) that apply to
// a Dart application, read from ngx.json (with its configurations) and the
// command line, and normalized as `normalizeOptions` does
// (angular-cli/packages/angular/build/src/builders/application/options.ts,
// @angular/build 22.3.0).
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// A package is an application, and `ngx build` writes its output, when it has
// the `browser` option (the entry point of the browser application, as in
// angular.json). Without it, `ngx build` only generates the `*.ngx.dart` files.
//
// Extensions of ngx (not options of the CLI): `compiler` (`dart2js`, the
// default, or `dart2wasm`) and `compilerOptions.optimizationLevel` (the `-O`
// of the compiler, which defaults to 4 for dart2js and 2 for dart2wasm with
// `optimization.scripts`, else 1 and 0).
import 'dart:io';

import '../../third_party/path/path.dart' as p;
import '../localize.dart' show LocaleOutput;
import '../project_config.dart' show projectConfigFile;

/// The CLI's `outputHashing`.
enum OutputHashing { none, all, media, bundles }

/// The CLI's `crossOrigin`.
enum CrossOrigin {
  none('none'),
  anonymous('anonymous'),
  useCredentials('use-credentials');

  const CrossOrigin(this.value);

  /// The value of the option and of the `crossorigin` attribute.
  final String value;

  static CrossOrigin? parse(String value) => values.where((c) => c.value == value).firstOrNull;
}

/// The compiler of the application (an extension of ngx).
enum ApplicationCompiler { dart2js, dart2wasm }

/// An entry of `assets`, normalized as `normalizeAssetPatterns` does.
class AssetPattern {
  const AssetPattern(
      {required this.glob, required this.input, required this.output, this.ignore = const [], this.followSymlinks = false});

  final String glob;

  /// The directory [glob] applies to, relative to the package root, with `/`
  /// separators (empty for the root): the same form on every platform, like
  /// [output] and the globs; [inputPath] is the directory on disk.
  final String input;

  /// The directory of the output the files go to, relative and with `/`
  /// separators (empty for the root of the browser output).
  final String output;
  final List<String> ignore;
  final bool followSymlinks;

  /// The directory [glob] applies to in the package at [root].
  String inputPath(String root) => input.isEmpty ? root : p.normalize(p.joinAll([root, ...p.posix.split(input)]));

  @override
  String toString() => 'AssetPattern($glob in "$input" -> "$output", ignore: $ignore)';
}

/// The `index` option.
class IndexHtmlOptions {
  const IndexHtmlOptions({required this.input, required this.output, required this.preloadInitial});

  /// The source file, absolute.
  final String input;

  /// The path of the file in the browser output, with `/` separators.
  final String output;

  /// Whether `preload` and `modulepreload` links are written for the initial
  /// files (none but the entry with dart2js, see `generateIndexHtml`).
  final bool preloadInitial;
}

/// The normalized options of the application output.
class ApplicationOptions {
  ApplicationOptions({
    required this.root,
    required this.projectName,
    required this.browser,
    required this.webDir,
    required this.outputBase,
    this.outputBrowser = 'browser',
    this.outputMedia = 'media',
    this.deleteOutputPath = true,
    this.outputHashing = OutputHashing.none,
    this.baseHref,
    this.deployUrl,
    this.subresourceIntegrity = false,
    this.crossOrigin = CrossOrigin.none,
    this.extractLicenses = true,
    this.optimizationScripts = false,
    this.minifyStyles = false,
    this.inlineCritical = false,
    this.inlineFonts = false,
    this.sourceMapScripts = false,
    this.sourceMapStyles = false,
    this.sourceMapHidden = false,
    this.sourceMapVendor = false,
    this.sourcesContent = true,
    this.index,
    this.assets,
    this.compiler = ApplicationCompiler.dart2js,
    this.optimizationLevel,
    this.defines = const {},
    this.lang,
    this.serviceWorker,
    this.autoCsp = false,
    this.autoCspUnsafeEval = false,
    this.locales = const [],
    this.server,
    this.prerender,
    this.appShell = false,
    this.outputMode,
    this.ssr = false,
    this.ssrEntry,
    this.outputServer = 'server',
    this.allowedHosts = const [],
    this.warnings = const [],
  });

  /// The package root, absolute.
  final String root;

  /// The `name` of the pubspec.
  final String projectName;

  /// The entry point of the application, absolute.
  final String browser;

  /// The directory the development server serves (`web/`), absolute.
  final String webDir;

  /// `outputPath.base`, absolute.
  final String outputBase;
  final String outputBrowser;
  final String outputMedia;
  final bool deleteOutputPath;
  final OutputHashing outputHashing;
  final String? baseHref;

  /// `deployUrl` (the CLI's `publicPath`).
  final String? deployUrl;
  final bool subresourceIntegrity;
  final CrossOrigin crossOrigin;
  final bool extractLicenses;

  /// `optimization.scripts`: an optimized compilation, with
  /// `-Dngx.prod=true` (the CLI defines `ngDevMode` as false).
  final bool optimizationScripts;
  final bool minifyStyles;
  final bool inlineCritical;
  final bool inlineFonts;
  final bool sourceMapScripts;
  final bool sourceMapStyles;
  final bool sourceMapHidden;
  final bool sourceMapVendor;
  final bool sourcesContent;

  /// Null when `index` is false.
  final IndexHtmlOptions? index;

  /// Null when ngx.json has no `assets`: the files of [webDir] that are not
  /// sources (see `resolveDefaultAssets`).
  final List<AssetPattern>? assets;
  final ApplicationCompiler compiler;

  /// `compilerOptions.optimizationLevel`; see [effectiveOptimizationLevel].
  final int? optimizationLevel;

  /// The constants of `String.fromEnvironment` (`-D`).
  final Map<String, String> defines;

  /// The `lang` of the page: the source locale, when the project defines one
  /// (the CLI's `hasDefinedSourceLocale`).
  final String? lang;

  /// The service worker configuration (`ngsw-config.json`), absolute; null
  /// without `serviceWorker`.
  final String? serviceWorker;

  /// `security.autoCsp`, and its `unsafeEval`.
  final bool autoCsp;
  final bool autoCspUnsafeEval;

  /// The locales of `localize`, each compiled and published in
  /// `<browser>/<subPath>/`; empty when the application is not localized.
  final List<LocaleOutput> locales;

  /// The `server` option: the library of the server application (with its
  /// top-level `serverApplication`), absolute.
  final String? server;

  /// `prerender`, normalized; null without it.
  final PrerenderOptions? prerender;

  /// `appShell`: the route `shell` is prerendered as the page of the others.
  final bool appShell;

  /// `outputMode`: `static`, `server`, or null.
  final String? outputMode;

  /// `ssr`: the pages are rendered by a server ([ssrEntry]).
  final bool ssr;

  /// `ssr.entry`: the library of the server (its `main`, which serves the
  /// requests with the engine of `package:ngx_next/ssr_io.dart`), absolute;
  /// null without it.
  final String? ssrEntry;

  /// `outputPath.server`: the directory of the server output.
  final String outputServer;

  /// `security.allowedHosts`: the hosts the server engine answers.
  final List<String> allowedHosts;

  /// The warnings of the normalization (the CLI logs them).
  final List<String> warnings;

  /// Whether the page is rendered on the server too (the CLI's
  /// `generateDedicatedSSRContent`): the client page then gets the `ngcm`
  /// attribute, and the server page the event dispatch contract.
  bool get generateDedicatedSsrContent => ssr || prerender != null || appShell;

  /// Whether the build writes the server output (the CLI's
  /// `!outputOptions.ignoreServer`, with an `ssr.entry`): the executable of
  /// the server and `index.server.html`, in [serverOutput].
  bool get writesServer => server != null && ssrEntry != null && outputMode != 'static';

  /// The server output directory, absolute.
  String get serverOutput => p.join(outputBase, outputServer);

  /// The browser output directory, absolute.
  String get browserOutput => outputBrowser.isEmpty ? outputBase : p.join(outputBase, outputBrowser);

  bool get hashBundles => outputHashing == OutputHashing.all || outputHashing == OutputHashing.bundles;
  bool get hashMedia => outputHashing == OutputHashing.all || outputHashing == OutputHashing.media;

  /// The `-O` of the compilation.
  int get effectiveOptimizationLevel =>
      optimizationLevel ??
      switch (compiler) {
        ApplicationCompiler.dart2js => optimizationScripts ? 4 : 1,
        ApplicationCompiler.dart2wasm => optimizationScripts ? 2 : 0,
      };

  /// The name of the entry point without `.dart` (`main`): the CLI names the
  /// bundle of the browser entry `main`.
  String get entryName => p.basenameWithoutExtension(browser);

  /// The URL with which the pages of `ngx serve` load the application
  /// (`main.dart.js` for `web/main.dart`), relative to [webDir].
  String get developmentScriptUrl {
    final rel = p.isWithin(webDir, browser) ? p.relative(browser, from: webDir) : p.basename(browser);
    return '${p.split(rel).join('/')}.js';
  }
}

/// The `prerender` option (the CLI's `prerenderOptions`).
class PrerenderOptions {
  const PrerenderOptions({this.discoverRoutes = true, this.routesFile, this.format = 'directory'});

  /// Whether the routes of the router configuration are prerendered.
  final bool discoverRoutes;

  /// The file with the routes to prerender, one per line, absolute.
  final String? routesFile;

  /// `directory` (`/foo` in `foo/index.html`) or `file` (`foo.html`).
  final String format;
}

/// The name of the client page when the routes are prerendered.
const String indexHtmlCsr = 'index.csr.html';

/// Options of the command line that override those of ngx.json (null: not
/// given).
class ApplicationOverrides {
  const ApplicationOverrides({
    this.browser,
    this.outputPath,
    this.outputHashing,
    this.baseHref,
    this.deployUrl,
    this.subresourceIntegrity,
    this.crossOrigin,
    this.extractLicenses,
    this.deleteOutputPath,
    this.index,
    this.compiler,
    this.defines = const {},
    this.server,
    this.prerender,
    this.appShell,
    this.outputMode,
    this.ssr,
  });

  final String? browser;
  final String? outputPath;
  final String? outputHashing;
  final String? baseHref;
  final String? deployUrl;
  final bool? subresourceIntegrity;
  final String? crossOrigin;
  final bool? extractLicenses;
  final bool? deleteOutputPath;
  final String? index;
  final String? compiler;
  final Map<String, String> defines;
  final String? server;
  final bool? prerender;
  final bool? appShell;
  final String? outputMode;

  /// `--ssr` / `--no-ssr` (with `--ssr`, the entry of ngx.json stays).
  final bool? ssr;
}

/// Whether the project at [root] is built as an application: [overrides] or
/// the ngx.json [options] (with the configurations applied) have `browser`.
bool isApplication(Map<String, Object?> options, ApplicationOverrides overrides) =>
    overrides.browser != null || options['browser'] != null;

/// The options of the application output of the package at [root], from the
/// ngx.json [options] (with the configurations applied, and `optimization`
/// and `sourceMap` already overridden by the command line) and the command
/// line [overrides]. Throws a [FormatException] for an invalid option.
///
/// [locales] are those of `localize` (see `loadI18nSettings`).
ApplicationOptions normalizeApplicationOptions(String root, Map<String, Object?> options,
    {ApplicationOverrides overrides = const ApplicationOverrides(), List<LocaleOutput> locales = const []}) {
  root = p.normalize(p.absolute(root));
  Never fail(String message) => throw FormatException('$projectConfigFile: $message');
  String? string(String name) {
    final value = options[name];
    if (value == null || value is String) return value as String?;
    fail('"$name" must be a string.');
  }

  bool? boolean(String name) {
    final value = options[name];
    if (value == null || value is bool) return value as bool?;
    fail('"$name" must be a boolean.');
  }

  final warnings = <String>[];
  final outputMode = overrides.outputMode ?? string('outputMode');
  if (outputMode != null && outputMode != 'static' && outputMode != 'server') {
    fail('"outputMode" must be static or server, got "$outputMode".');
  }
  // ssr: true, or {"entry": <the library of the server>}. The CLI's
  // `platform` (node or neutral) does not apply: the server is a Dart program.
  // `--ssr` keeps the entry of ngx.json.
  final ssrOption = options['ssr'];
  Object? ssrValue = switch (overrides.ssr) {
    null => ssrOption,
    false => false,
    true => ssrOption is Map<String, Object?> ? ssrOption : true,
  };
  String? ssrEntry;
  switch (ssrValue) {
    case null || false || true:
      break;
    case final Map<String, Object?> object:
      _keys(object, const {'entry'}, 'ssr');
      final entry = object['entry'];
      if (entry != null) {
        if (entry is! String || !entry.endsWith('.dart')) fail('"ssr.entry" must be the path of a Dart file.');
        ssrEntry = p.normalize(p.join(root, entry));
        if (!File(ssrEntry).existsSync()) fail('the "ssr.entry" library "$entry" does not exist.');
      }
    default:
      fail('"ssr" must be a boolean or an object.');
  }
  final serverValue = overrides.server ?? options['server'];
  String? server;
  switch (serverValue) {
    case null || false:
      break;
    case '':
      fail('The "server" option cannot be an empty string.');
    case final String path:
      if (!path.endsWith('.dart')) fail('"server" must be a Dart file, got "$path".');
      server = p.normalize(p.join(root, path));
      if (!File(server).existsSync()) fail('the "server" entry point "$path" does not exist.');
    default:
      fail('"server" must be the path of a Dart file or false.');
  }
  if (outputMode == 'server') {
    if (server == null) fail('The "server" option is required when "outputMode" is set to "server".');
    if (ssrEntry == null) fail('The "ssr.entry" option is required when "outputMode" is set to "server".');
  }
  if (outputMode != null && server == null) ssrValue = false;
  final ssr = ssrValue != null && ssrValue != false;
  if (ssr && ssrEntry == null && outputMode == null && server != null) {
    warnings.add('The "ssr" option without "entry" writes no server: the server is the program of "ssr.entry".');
  }
  // TODO(application): the server output of a localized application. The CLI
  // bundles one server application per locale (`<locale>/main.server.mjs`)
  // and an engine manifest that loads the application of the locale of each
  // request. A Dart program is compiled with the constants of one locale
  // (`-Dngx.locale`): the design is one executable per locale
  // (`server/<locale>/server`) behind a dispatcher (`server/server`, with the
  // engine manifest of every locale) that forwards each request to the
  // executable of its locale, or redirects `/` by `Accept-Language`.
  if (ssr && ssrEntry != null && server != null && outputMode != 'static' && locales.isNotEmpty) {
    fail('"localize" is not supported with the server output yet (only with the static output).');
  }
  final prerenderValue = overrides.prerender ?? options['prerender'];
  var format = 'directory';
  if (prerenderValue is Map<String, Object?>) {
    _keys(prerenderValue, const {'routesFile', 'discoverRoutes', 'format'}, 'prerender');
    final f = prerenderValue['format'];
    if (f != null) {
      if (f != 'directory' && f != 'file') fail('"prerender.format" must be directory or file.');
      format = f as String;
    }
  } else if (prerenderValue != null && prerenderValue is! bool) {
    fail('"prerender" must be a boolean or an object.');
  }
  var prerender = prerenderValue;
  var appShellValue = overrides.appShell ?? options['appShell'];
  if (appShellValue != null && appShellValue is! bool) fail('"appShell" must be a boolean.');
  if (outputMode != null) {
    if (prerender != null && (prerender is bool || !(prerender as Map).containsKey('format'))) {
      warnings.add('The "prerender" option has no effect when "outputMode" is specified (only "format" is supported).');
    }
    prerender = server != null;
    if (appShellValue != null) {
      warnings.add('The "appShell" option is not considered when "outputMode" is specified.');
      appShellValue = null;
    }
  }
  PrerenderOptions? prerenderOptions;
  if (prerender == true || prerender is Map<String, Object?>) {
    final object = prerender is Map<String, Object?> ? prerender : const <String, Object?>{};
    final discover = object['discoverRoutes'] ?? true;
    if (discover is! bool) fail('"prerender.discoverRoutes" must be a boolean.');
    final routesFile = object['routesFile'];
    if (routesFile != null && routesFile is! String) fail('"prerender.routesFile" must be a path.');
    prerenderOptions = PrerenderOptions(
        discoverRoutes: discover,
        routesFile: routesFile == null ? null : p.normalize(p.join(root, routesFile as String)),
        format: format);
  }
  final appShell = appShellValue == true;
  if ((ssr || prerenderOptions != null || appShell) && server == null) {
    fail('The "server" option is required when enabling "ssr", "prerender" or "appShell".');
  }
  // serviceWorker: false, true (ngsw-config.json at the package root) or a path.
  final serviceWorker = options['serviceWorker'];
  String? serviceWorkerConfig;
  switch (serviceWorker) {
    case null || false:
      break;
    case true:
      serviceWorkerConfig = p.join(root, 'ngsw-config.json');
    case final String path:
      serviceWorkerConfig = p.normalize(p.join(root, path));
    default:
      fail('"serviceWorker" must be false, true or the path of the service worker configuration.');
  }
  var autoCsp = false;
  var unsafeEval = false;
  var allowedHosts = const <String>[];
  final security = options['security'];
  if (security != null) {
    if (security is! Map<String, Object?>) fail('"security" must be an object.');
    _keys(security, const {'allowedHosts', 'autoCsp'}, 'security');
    final hosts = security['allowedHosts'];
    if (hosts != null) {
      if (hosts is! List || hosts.any((h) => h is! String)) fail('"security.allowedHosts" must be a list of hosts.');
      allowedHosts = hosts.cast<String>();
    }
    switch (security['autoCsp']) {
      case null || false:
        break;
      case true:
        autoCsp = true;
      case final Map<String, Object?> object:
        _keys(object, const {'unsafeEval'}, 'security.autoCsp');
        final value = object['unsafeEval'] ?? false;
        if (value is! bool) fail('"security.autoCsp.unsafeEval" must be a boolean.');
        autoCsp = true;
        unsafeEval = value;
      default:
        fail('"security.autoCsp" must be a boolean or an object.');
    }
  }

  final browser = overrides.browser ?? string('browser') ?? fail('"browser" is required for the application output.');
  if (!browser.endsWith('.dart')) fail('"browser" must be a Dart file, got "$browser".');
  final browserPath = p.normalize(p.join(root, browser));
  if (!File(browserPath).existsSync()) fail('the "browser" entry point "$browser" does not exist.');
  final webDir = p.join(root, 'web');

  // outputPath: a string or {base, browser, server, media}.
  final projectName = readProjectName(root);
  var base = p.join('dist', projectName);
  var outputBrowser = 'browser';
  var outputServer = 'server';
  var outputMedia = 'media';
  final outputPath = overrides.outputPath ?? options['outputPath'];
  switch (outputPath) {
    case null:
      break;
    case String():
      base = outputPath;
    case Map<String, Object?>():
      _keys(outputPath, const {'base', 'browser', 'server', 'media'}, 'outputPath');
      final b = outputPath['base'];
      if (b is! String) fail('"outputPath.base" is required and must be a string.');
      base = b;
      String dir(String name, String fallback, RegExp pattern) {
        final value = outputPath[name] ?? fallback;
        if (value is! String || !pattern.hasMatch(value)) {
          fail('"outputPath.$name" must be a directory name (letters, digits, "-", "_" and ".").');
        }
        return value;
      }

      outputBrowser = dir('browser', 'browser', RegExp(r'^[-\w.]*$'));
      outputServer = dir('server', 'server', RegExp(r'^[-\w.]*$'));
      outputMedia = dir('media', 'media', RegExp(r'^[-\w.]+$'));
    default:
      fail('"outputPath" must be a string or an object.');
  }
  final outputBase = p.normalize(p.join(root, base));
  if (p.equals(outputBase, root) || p.isWithin(outputBase, root)) {
    fail('"outputPath" must not be the package root or one of its parent directories.');
  }

  final hashingName = overrides.outputHashing ?? string('outputHashing') ?? 'none';
  final outputHashing = OutputHashing.values.asNameMap()[hashingName] ??
      fail('"outputHashing" must be none, all, media or bundles, got "$hashingName".');

  final crossOriginName = overrides.crossOrigin ?? string('crossOrigin') ?? 'none';
  final crossOrigin = CrossOrigin.parse(crossOriginName) ??
      fail('"crossOrigin" must be none, anonymous or use-credentials, got "$crossOriginName".');

  final optimization = _normalizeOptimization(options['optimization'], fail);
  final sourceMap = _normalizeSourceMaps(options['sourceMap'], fail);

  // index: a string, {input, output, preloadInitial} or false.
  IndexHtmlOptions? index;
  final indexValue = overrides.index ?? options['index'];
  final serviceWorkerEnabled = serviceWorker != null && serviceWorker != false;
  // With prerendering, the client page is `index.csr.html`: hosts serve an
  // `index.html` as the page of `/`, which the prerendering may write.
  String outputName(String name) => (ssr || prerenderOptions != null) && name == 'index.html' ? indexHtmlCsr : name;
  switch (indexValue) {
    case false:
      index = null;
    case null:
      index = IndexHtmlOptions(
          input: p.join(webDir, 'index.html'), output: outputName('index.html'), preloadInitial: !serviceWorkerEnabled);
    case String():
      index = IndexHtmlOptions(
          input: p.normalize(p.join(root, indexValue)),
          output: outputName(p.basename(indexValue)),
          preloadInitial: !serviceWorkerEnabled);
    case Map<String, Object?>():
      _keys(indexValue, const {'input', 'output', 'preloadInitial'}, 'index');
      final input = indexValue['input'];
      if (input is! String || input.isEmpty) fail('"index.input" is required and must be a path.');
      final output = indexValue['output'] ?? 'index.html';
      if (output is! String || output.isEmpty) fail('"index.output" must be a path.');
      final preload = indexValue['preloadInitial'] ?? !serviceWorkerEnabled;
      if (preload is! bool) fail('"index.preloadInitial" must be a boolean.');
      final rel = p.posix.normalize(output.replaceAll(r'\', '/'));
      if (rel.startsWith('../') || rel == '..' || p.posix.isAbsolute(rel)) {
        fail('"index.output" must be within the output path.');
      }
      // The CLI writes the file at the root of the output, by its name.
      index = IndexHtmlOptions(
          input: p.normalize(p.join(root, input)), output: outputName(p.posix.basename(rel)), preloadInitial: preload);
    default:
      fail('"index" must be a path, an object or false.');
  }

  if (autoCsp && (ssr || prerenderOptions != null || appShell)) fail('Cannot set both SSR and auto-CSP at the same time.');
  if (index == null && (ssr || prerenderOptions != null || appShell)) {
    fail('The "index" option cannot be set to false when enabling "ssr", "prerender" or "appShell".');
  }
  final assets = options['assets'] == null ? null : _normalizeAssetPatterns(options['assets'], root, webDir, fail);

  final compilerName = overrides.compiler ?? string('compiler') ?? 'dart2js';
  final compiler = ApplicationCompiler.values.asNameMap()[compilerName] ??
      fail('"compiler" must be dart2js or dart2wasm, got "$compilerName".');
  int? optimizationLevel;
  final compilerOptions = options['compilerOptions'];
  if (compilerOptions != null) {
    if (compilerOptions is! Map<String, Object?>) fail('"compilerOptions" must be an object.');
    _keys(compilerOptions, const {'optimizationLevel'}, 'compilerOptions');
    final level = compilerOptions['optimizationLevel'];
    if (level != null) {
      if (level is! int || level < 0 || level > 4) {
        fail('"compilerOptions.optimizationLevel" must be an integer from 0 to 4.');
      }
      optimizationLevel = level;
    }
  }

  String? lang;
  final i18n = options['i18n'];
  if (i18n is Map<String, Object?>) {
    switch (i18n['sourceLocale']) {
      case final String code:
        lang = code;
      case {'code': final String code}:
        lang = code;
    }
  }

  final baseHref = overrides.baseHref ?? string('baseHref');
  final deployUrl = overrides.deployUrl ?? string('deployUrl');
  return ApplicationOptions(
    root: root,
    projectName: projectName,
    browser: browserPath,
    webDir: webDir,
    outputBase: outputBase,
    outputBrowser: outputBrowser,
    outputMedia: outputMedia,
    deleteOutputPath: overrides.deleteOutputPath ?? boolean('deleteOutputPath') ?? true,
    outputHashing: outputHashing,
    baseHref: baseHref,
    deployUrl: deployUrl,
    subresourceIntegrity: overrides.subresourceIntegrity ?? boolean('subresourceIntegrity') ?? false,
    crossOrigin: crossOrigin,
    extractLicenses: overrides.extractLicenses ?? boolean('extractLicenses') ?? true,
    optimizationScripts: optimization.scripts,
    minifyStyles: optimization.minify,
    inlineCritical: optimization.inlineCritical,
    inlineFonts: optimization.inlineFonts,
    sourceMapScripts: sourceMap.scripts,
    sourceMapStyles: sourceMap.styles,
    sourceMapHidden: sourceMap.hidden,
    sourceMapVendor: sourceMap.vendor,
    sourcesContent: sourceMap.sourcesContent,
    index: index,
    assets: assets,
    compiler: compiler,
    optimizationLevel: optimizationLevel,
    defines: overrides.defines,
    lang: lang,
    serviceWorker: serviceWorkerConfig,
    server: server,
    prerender: prerenderOptions,
    appShell: appShell,
    outputMode: outputMode,
    ssr: ssr,
    ssrEntry: ssr ? ssrEntry : null,
    outputServer: outputServer,
    allowedHosts: allowedHosts,
    warnings: warnings,
    autoCsp: autoCsp,
    autoCspUnsafeEval: unsafeEval,
    locales: locales,
  );
}

/// The `name` of the pubspec of the package at [root].
String readProjectName(String root) {
  final pubspec = File(p.join(root, 'pubspec.yaml'));
  if (!pubspec.existsSync()) throw FormatException('no pubspec.yaml in $root.');
  final name = RegExp(r'''^name:\s*['"]?([A-Za-z_][\w]*)['"]?\s*(?:#.*)?$''', multiLine: true)
      .firstMatch(pubspec.readAsStringSync())?[1];
  if (name == null) throw FormatException('${pubspec.path} has no name.');
  return name;
}

/// `normalizeOptimization`, with ngx's default (absent: false).
({bool scripts, bool minify, bool inlineCritical, bool inlineFonts}) _normalizeOptimization(
    Object? value, Never Function(String) fail) {
  if (value == null || value is bool) {
    final on = value == true;
    return (scripts: on, minify: on, inlineCritical: on, inlineFonts: on);
  }
  if (value is! Map<String, Object?>) fail('"optimization" must be a boolean or an object.');
  _keys(value, const {'scripts', 'styles', 'fonts'}, 'optimization');
  bool flag(Object? v, String what) {
    if (v == null || v is bool) return v == true;
    fail('"$what" must be a boolean.');
  }

  final styles = value['styles'];
  bool minify, inlineCritical;
  if (styles is Map<String, Object?>) {
    minify = flag(styles['minify'], 'optimization.styles.minify');
    inlineCritical = flag(styles['inlineCritical'], 'optimization.styles.inlineCritical');
  } else {
    minify = inlineCritical = flag(styles, 'optimization.styles');
  }
  final fonts = value['fonts'];
  bool inlineFonts;
  if (fonts is Map<String, Object?>) {
    _keys(fonts, const {'inline'}, 'optimization.fonts');
    inlineFonts = flag(fonts['inline'], 'optimization.fonts.inline');
  } else {
    inlineFonts = flag(fonts, 'optimization.fonts');
  }
  return (
    scripts: flag(value['scripts'], 'optimization.scripts'),
    minify: minify,
    inlineCritical: inlineCritical,
    inlineFonts: inlineFonts
  );
}

/// `normalizeSourceMaps` (absent: false; `sourcesContent` defaults to true,
/// as esbuild does when the CLI leaves it undefined).
({bool scripts, bool styles, bool hidden, bool vendor, bool sourcesContent}) _normalizeSourceMaps(
    Object? value, Never Function(String) fail) {
  if (value == null || value is bool) {
    final on = value == true;
    return (scripts: on, styles: on, hidden: false, vendor: false, sourcesContent: true);
  }
  if (value is! Map<String, Object?>) fail('"sourceMap" must be a boolean or an object.');
  _keys(value, const {'scripts', 'styles', 'hidden', 'vendor', 'sourcesContent'}, 'sourceMap');
  bool flag(String name, {bool absent = false}) {
    final v = value[name];
    if (v == null) return absent;
    if (v is bool) return v;
    fail('"sourceMap.$name" must be a boolean.');
  }

  return (
    scripts: flag('scripts'),
    styles: flag('styles'),
    hidden: flag('hidden'),
    vendor: flag('vendor'),
    sourcesContent: flag('sourcesContent', absent: true),
  );
}

/// `normalizeAssetPatterns`: a path (of a file or a directory) or
/// `{glob, input, output, ignore, followSymlinks}`. The source root of a
/// Dart application is `web/`.
List<AssetPattern> _normalizeAssetPatterns(Object? value, String root, String webDir, Never Function(String) fail) {
  if (value is! List) fail('"assets" must be an array.');
  bool within(String dir, String path) => p.equals(dir, path) || p.isWithin(dir, path);
  final patterns = <AssetPattern>[];
  for (final entry in value) {
    AssetPattern pattern;
    if (entry is String) {
      final path = p.normalize(p.join(root, entry));
      final String base;
      if (within(webDir, path)) {
        base = webDir;
      } else if (within(root, path)) {
        base = root;
      } else {
        fail('the $entry asset path must be within the package root.');
      }
      final isDirectory = !File(path).existsSync() || FileSystemEntity.isDirectorySync(path);
      final input = isDirectory ? path : p.dirname(path);
      pattern = AssetPattern(
          glob: isDirectory ? '**/*' : p.basename(path),
          input: _posix(p.relative(input, from: root)),
          output: _posix(p.relative(input, from: base)));
    } else if (entry is Map<String, Object?>) {
      _keys(entry, const {'glob', 'input', 'output', 'ignore', 'followSymlinks'}, 'assets[]');
      final glob = entry['glob'];
      final input = entry['input'];
      if (glob is! String) fail('"glob" of an asset is required and must be a string.');
      if (input is! String) fail('"input" of an asset is required and must be a path.');
      final inputPath = p.normalize(p.join(root, input));
      if (!within(root, inputPath)) fail('the $input asset path must be within the package root.');
      final output = entry['output'] ?? '';
      if (output is! String) fail('"output" of an asset must be a path.');
      final ignore = entry['ignore'] ?? const [];
      if (ignore is! List || ignore.any((e) => e is! String)) fail('"ignore" of an asset must be an array of globs.');
      final follow = entry['followSymlinks'] ?? false;
      if (follow is! bool) fail('"followSymlinks" of an asset must be a boolean.');
      pattern = AssetPattern(
          glob: glob,
          input: _posix(p.relative(inputPath, from: root)),
          output: _posix(p.normalize(p.join('.', output.replaceFirst(RegExp(r'^[/\\]+'), '')))),
          ignore: ignore.cast<String>(),
          followSymlinks: follow);
    } else {
      fail('an asset must be a path or an object.');
    }
    if (pattern.output == '..' || pattern.output.startsWith('../')) {
      fail('an asset cannot be written to a location outside of the output path.');
    }
    patterns.add(pattern);
  }
  return patterns;
}

String _posix(String path) {
  final s = p.split(path).join('/');
  return s == '.' ? '' : s;
}

void _keys(Map<String, Object?> map, Set<String> allowed, String what) {
  for (final key in map.keys) {
    if (!allowed.contains(key)) {
      throw FormatException('$projectConfigFile: unknown option "$what.$key" (expected ${allowed.join(', ')}).');
    }
  }
}
