// The application output of `ngx build`, as the Angular CLI application
// builder writes it (execute-build.ts, execute-post-bundle.ts, @angular/build
// 22.3.0): after the `*.ngx.dart` files are generated, the application is
// compiled and published in `outputPath`:
//
//   dist/<project>/
//     3rdpartylicenses.txt          extractLicenses
//     browser/
//       index.html                  index
//       main-<hash>.js (+ .map)     the entry point (dart2js)
//       chunk-<hash>.js (+ .map)    the part files of `@defer`
//       styles-<hash>.css (+ .map)  the global stylesheets index.html links
//       media/<name>-<hash>.<ext>   the files the stylesheets reference
//       ...                         assets
//     server/                       outputMode "server" (see server_output.dart)
//       server                      the executable of the server
//       index.server.html           the page the server renders into
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
import 'dart:convert';
import 'dart:io';

import '../../compiler/styles/style_resources.dart' show assetHash, hashOfMediaFileName, unhashedMediaFileName;
import '../../compiler/styles/stylesheet_compiler.dart' show isGeneratedCss;
import '../../third_party/path/path.dart' as p;
import '../localize.dart' show LocaleOutput, writeLocaleEntry;
import '../media.dart' show mediaManifest;
import '../serve/diagnostics.dart';
import '../serve/processes.dart';
import '../serve/ssr_process.dart' show SsrProcess, SsrStartException;
import '../serve/web_compiler.dart';
import '../../ssr/prerender_protocol.dart';
import '../template_maps.dart';
import 'assets.dart';
import 'augment_index_html.dart' show languageDirectionFromLocales, sriIntegrity;
import 'dart2js_output.dart';
import 'dart2wasm_output.dart';
import 'html_rewriting_stream.dart';
import 'index_html_generator.dart';
import 'inline_fonts.dart';
import 'licenses.dart';
import 'inline_critical_css.dart';
import 'options.dart';
import 'prerender_step.dart';
import 'server_output.dart';
import 'service_worker.dart';
import 'stats_table.dart';

/// The result of [buildApplication].
class ApplicationBuildResult {
  ApplicationBuildResult({required this.errors, required this.warnings, required this.files, required this.elapsed});

  final List<String> errors;
  final List<String> warnings;

  /// The files written, relative to the output base, with `/` separators.
  final List<String> files;
  final Duration elapsed;

  bool get success => errors.isEmpty;
}

/// Compiles and publishes the application of [options] (whose `*.ngx.dart`
/// files are generated). [onLog] gets the progress and the table of the files.
/// [fonts] inlines the font stylesheets (by default from the internet, with
/// the cache of `.dart_tool/ngx/cache`).
Future<ApplicationBuildResult> buildApplication(ApplicationOptions options,
    {required DartSdk sdk,
    bool verbose = false,
    bool colors = false,
    void Function(String line)? onLog,
    InlineFontsProcessor? fonts}) async {
  final sw = Stopwatch()..start();
  final void Function(String) log = onLog ?? stdout.writeln;
  final errors = <String>[];
  final warnings = <String>[];
  ApplicationBuildResult done([List<String> files = const []]) =>
      ApplicationBuildResult(errors: errors, warnings: warnings, files: files, elapsed: sw.elapsed);

  final root = options.root;
  final packagesFile = File(p.join(root, '.dart_tool', 'package_config.json'));
  if (!packagesFile.existsSync()) {
    errors.add('${packagesFile.path} does not exist; run "dart pub get".');
    return done();
  }
  final packages = PackageConfig.load(packagesFile);

  String? html;
  if (options.index case final index?) {
    try {
      html = utf8.decode(File(index.input).readAsBytesSync());
    } on FileSystemException catch (e) {
      errors.add('Failed to read index HTML file "${index.input}": ${e.message}.');
      return done();
    }
  }

  // The builds: one, or one per locale of `localize`, each compiled with
  // `-Dngx.locale=<locale>` (the translations are inlined in the generated
  // code) and with the data of its locale registered.
  final compiledRoot = p.join(root, '.dart_tool', 'ngx', 'application', options.compiler.name);
  if (Directory(compiledRoot).existsSync()) Directory(compiledRoot).deleteSync(recursive: true);
  final builds = <_LocaleBuild>[];
  if (options.locales.isEmpty) {
    builds.add(_LocaleBuild(null, '', options.browser, const {}, options.lang, options.baseHref, compiledRoot));
  } else {
    for (final locale in options.locales) {
      final entry = writeLocaleEntry(root, options.browser, locale.locale, onWarning: warnings.add);
      builds.add(_LocaleBuild(
        locale.locale,
        locale.subPath,
        p.join(root, entry),
        {'ngx.locale': locale.locale},
        locale.locale,
        getLocaleBaseHref(options.baseHref, locale) ?? options.baseHref,
        p.join(compiledRoot, locale.locale),
      ));
    }
  }
  final mapper = TemplateDiagnosticMapper(root,
      resolvePackageUri: (u) => packages.resolve(u.pathSegments.first, u.pathSegments.skip(1).join('/')));
  for (final build in builds) {
    final bundle = await _compile(options, build, sdk: sdk, packages: packages, mapper: mapper, verbose: verbose,
        log: log, errors: errors, warnings: warnings);
    if (bundle == null) return done();
    build.bundle = bundle;
  }

  // What the builds share: the global stylesheets the page links, the files
  // the stylesheets reference, the assets.
  final shared = <OutputFile>[];
  final initialStyles = <String, InitialFile>{};
  final references = <String, String>{};
  final excludedAssets = <String>{if (options.index case final index?) index.input};
  final stylesheetNames = <String>[];
  if (html != null) {
    for (final href in _stylesheetLinks(html)) {
      final source = p.normalize(p.join(p.dirname(options.index!.input), href));
      if (!p.isWithin(options.webDir, source) || !source.endsWith('.css') || !File(source).existsSync()) continue;
      final rel = p.split(p.relative(source, from: options.webDir)).join('/');
      if (references.containsKey(rel)) continue;
      final css = _globalStylesheet(source, rel, options);
      shared.addAll(css);
      final name = p.basenameWithoutExtension(source);
      initialStyles[css.first.path] = InitialFile(name: name, type: 'style', entrypoint: true);
      stylesheetNames.add(name);
      references[rel] = css.first.path;
      excludedAssets
        ..add(source)
        ..add('$source.map');
    }
  }
  final mediaDir = p.join(options.webDir, 'media');
  final published = <String, String>{};
  for (final name in _readMediaManifest(root)) {
    final source = p.join(mediaDir, name);
    excludedAssets.add(source);
    final file = File(source);
    if (!file.existsSync()) continue;
    final outName = options.hashMedia ? name : unhashedMediaFileName(name);
    final previous = published[outName];
    if (previous != null && previous != name) {
      errors.add('Two output files share the same path but have different contents: '
          '${options.outputMedia}/$outName (from web/media/$previous and web/media/$name).');
      continue;
    }
    published[outName] = name;
    shared.add(OutputFile('${options.outputMedia}/$outName', file.readAsBytesSync()));
  }
  final List<AssetFile> assets;
  try {
    assets = options.assets == null
        ? resolveDefaultAssets(options.webDir, excludedAssets)
        : resolveAssets(options.assets!, root);
  } on FormatException catch (e) {
    errors.add(e.message);
    return done();
  }

  // The post-bundle steps of each build: index.html and the service worker.
  final ngx = packages.packages['ngx_next'];
  final fontsProcessor = options.inlineFonts
      ? (fonts ??
          InlineFontsProcessor(
              minify: options.minifyStyles, cacheDirectory: p.join(root, '.dart_tool', 'ngx', 'cache')))
      : null;
  List<OutputFile>? workerScripts;
  final prerenderedRoutes = <String, Map<String, Object?>>{};
  for (final build in builds) {
    final bundle = build.bundle!;
    final files = build.files..addAll([...bundle.files, ...shared]);
    final initialFiles = <String, InitialFile>{
      bundle.main: InitialFile(name: options.entryName, type: 'script', entrypoint: true),
      for (final module in bundle.modules) module: const InitialFile(name: '', type: 'script', depth: 1),
      ...initialStyles,
    };
    build.initial = initialFiles;
    if (html != null) {
      final byPath = {for (final f in files) f.path: f};
      String readAsset(String file) {
        final f = byPath[file];
        if (f == null) throw StateError('Output file does not exist: $file');
        return f.text;
      }

      final hinted = options.index!.preloadInitial;
      final result = await generateIndexHtml(
        html: html,
        options: options,
        initialFiles: initialFiles,
        readAsset: readAsset,
        // The CLI's insertion order: polyfills, global styles, global scripts, main.
        entrypoints: [
          for (final name in stylesheetNames) (name, false),
          (options.entryName, false),
        ],
        references: {...references, options.developmentScriptUrl: bundle.main},
        deferredChunksIntegrity: options.subresourceIntegrity
            ? {for (final chunk in bundle.chunks) chunk: sriIntegrity(readAsset(chunk))}
            : null,
        // The modules without a modulepreload (with their integrity) are
        // covered by the import map.
        chunksIntegrity: options.subresourceIntegrity && !hinted
            ? {for (final module in bundle.modules) module: sriIntegrity(readAsset(module))}
            : null,
        lang: build.lang,
        baseHref: build.baseHref,
        languageDirection: ngx == null ? null : languageDirectionFromLocales(p.join(ngx, 'locales')),
        stylesheets: {for (final f in files) if (f.path.endsWith('.css')) f.path: f.text},
        fonts: fontsProcessor,
      );
      warnings.addAll(result.warnings);
      errors.addAll(result.errors);
      files.add(OutputFile.text(options.index!.output, result.csrContent));

      build.ssrContent = result.ssrContent;

      // Prerendering (SSG) and the application shell.
      if ((options.prerender != null || options.appShell) && result.errors.isEmpty) {
        final prerendered = await _prerender(options, build, result.ssrContent!,
            sdk: sdk, packages: packages, mapper: mapper, verbose: verbose, log: log, errors: errors, warnings: warnings);
        if (prerendered != null) {
          // The routes of the manifest of the server (`outputMode: "server"`).
          if (options.outputMode == 'server') build.routeTree = prerendered.routeTree;
          final stylesheets = {for (final f in files) if (f.path.endsWith('.css')) f.path: f.text};
          final indexOutput = options.index!.output;
          final indexHasBeenPrerendered = prerendered.output.containsKey(indexOutput);
          for (final MapEntry(key: path, value: page) in prerendered.output.entries) {
            var content = page.content;
            if (options.inlineCritical) {
              final critical = inlineCriticalCss(content, stylesheets, deployUrl: options.deployUrl);
              warnings.addAll(critical.warnings);
              content = critical.content;
            }
            // The application shell replaces the client page `index.html`,
            // unless the route `/` was prerendered there.
            var filePath = path;
            if (page.appShellRoute && !indexHasBeenPrerendered) {
              filePath = indexOutput == indexHtmlCsr ? 'index.html' : indexOutput;
            }
            files
              ..removeWhere((f) => f.path == filePath)
              ..add(OutputFile.text(filePath, content));
          }
          prerenderedRoutes.addAll(prerendered.prerenderedRoutes);
        }
      }
    }
    if (options.serviceWorker case final config?) {
      try {
        final manifest = await generateServiceWorkerManifest(
            root: root,
            configPath: config,
            baseHref: build.baseHref ?? '/',
            indexHtml: options.index?.output,
            files: files,
            assets: assets);
        workerScripts ??= await serviceWorkerScripts(root: root, sdk: sdk, packages: packages, packagesFile: packagesFile);
        files
          ..add(OutputFile.text('ngsw.json', manifest))
          ..addAll(workerScripts);
      } on StateError catch (e) {
        errors.add(e.message);
      }
    }
  }
  if (errors.isNotEmpty) return done();

  // The server: its program, with the manifests of the build (one server
  // application per locale), compiled.
  String? serverExecutable;
  if (options.writesServer) {
    serverExecutable = await compileServer(options,
        applications: [
          for (final build in builds)
            ServerApplicationBuild(
              htmlFiles: {
                for (final f in build.files)
                  if (f.path.endsWith('.html')) f.path: f.text,
                if (build.ssrContent case final ssr?) indexHtmlServer: ssr,
              },
              cssFiles: {
                for (final f in build.files)
                  if (f.path.endsWith('.css')) f.path: f.text,
              },
              routes: build.routeTree,
              locale: build.locale,
              subPath: build.subPath,
              baseHref: build.baseHref ?? '/',
            ),
        ],
        defines: builds.length == 1 ? builds.single.defines : const {},
        sdk: sdk,
        packages: packages,
        mapper: mapper,
        verbose: verbose,
        log: log,
        errors: errors);
    if (serverExecutable == null) return done();
  }

  // Write.
  final base = Directory(options.outputBase);
  if (options.deleteOutputPath) _emptyDirectory(base);
  final written = <String>[];
  final browserPrefix = options.outputBrowser.isEmpty ? '' : '${options.outputBrowser}/';
  final stats = <BundleStats>[];
  final estimate = options.optimizationScripts || options.minifyStyles;
  for (final build in builds) {
    final prefix = build.subPath.isEmpty ? '' : '${build.subPath}/';
    for (final f in build.files) {
      File(_onDisk(options.browserOutput, '$prefix${f.path}'))
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(f.bytes);
      written.add('$browserPrefix$prefix${f.path}');
      // The table of the files: scripts and stylesheets, and the module of
      // dart2wasm.
      if (RegExp(r'\.(?:css|m?js|wasm)$').hasMatch(f.path) && !_isWorkerScript(f.path)) {
        stats.add(BundleStats(
          initial: build.initial.containsKey(f.path) || f.path.endsWith('.wasm'),
          file: '$prefix${f.path}',
          name: build.initial[f.path]?.name ?? (f.path.endsWith('.wasm') ? options.entryName : '-'),
          rawSize: f.bytes.length,
          transferSize: estimate ? estimatedTransferSize(f.bytes) : null,
        ));
      }
    }
    for (final asset in assets) {
      final target = File(_onDisk(options.browserOutput, '$prefix${asset.destination}'))..parent.createSync(recursive: true);
      File(asset.source).copySync(target.path);
      written.add('$browserPrefix$prefix${asset.destination}');
    }
  }
  final serverStats = <BundleStats>[];
  if (serverExecutable != null) {
    final serverPrefix = '${options.outputServer}/';
    // The page of the server of each locale, in its sub-path (as the CLI's
    // `<subPath>/index.server.html`).
    for (final build in builds) {
      if (build.ssrContent case final ssr?) {
        final prefix = build.subPath.isEmpty ? '' : '${build.subPath}/';
        File(p.joinAll([options.serverOutput, ...build.subPath.split('/').where((s) => s.isNotEmpty), indexHtmlServer]))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(ssr);
        written.add('$serverPrefix$prefix$indexHtmlServer');
      }
    }
    final target = p.join(options.serverOutput, serverExecutableName);
    Directory(options.serverOutput).createSync(recursive: true);
    File(serverExecutable).copySync(target);
    written.add('$serverPrefix$serverExecutableName');
    serverStats.add(BundleStats(
        initial: true, file: serverExecutableName, name: 'server', rawSize: File(target).lengthSync()));
  }
  if (options.server != null && (options.prerender != null || options.appShell)) {
    // `prerendered-routes.json`, at the root of the output.
    File(p.join(options.outputBase, 'prerendered-routes.json'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert({'routes': prerenderedRoutes}));
    written.add('prerendered-routes.json');
  }
  if (options.extractLicenses) {
    final inputs = {for (final build in builds) ...build.bundle!.inputs}.toList();
    final text = extractLicenses(inputs, root: root, sdkRoot: sdk.root, packages: packages);
    File(p.join(options.outputBase, '3rdpartylicenses.txt'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    written.add('3rdpartylicenses.txt');
  }
  final table = generateBuildStatsTable(stats,
      colors: colors,
      showTotalSize: true,
      showEstimatedTransferSize: estimate,
      verbose: verbose,
      serverData: serverStats);
  if (table.isNotEmpty) log('$table\n');
  if (options.server != null && (options.prerender != null || options.appShell)) {
    final n = prerenderedRoutes.length;
    log(colors ? '\x1B[35mPrerendered $n static route${n == 1 ? '.' : 's.'}\x1B[0m' : 'Prerendered $n static route${n == 1 ? '.' : 's.'}');
  }
  return done(written);
}

/// Prerenders the routes of [build] into the server page [document].
Future<PrerenderResult?> _prerender(ApplicationOptions options, _LocaleBuild build, String document,
    {required DartSdk sdk,
    required PackageConfig packages,
    required TemplateDiagnosticMapper mapper,
    required bool verbose,
    required void Function(String) log,
    required List<String> errors,
    required List<String> warnings}) async {
  final prerender = options.prerender;
  var routes = const <String>[];
  if (prerender?.routesFile case final file?) {
    try {
      routes = File(file).readAsStringSync().split(RegExp(r'\r?\n'));
    } on FileSystemException catch (e) {
      errors.add('Failed to read the routes file "$file": ${e.message}.');
      return null;
    }
  }
  // With an output mode and a server entry, the server of `ssr.entry` runs
  // during the prerendering (the CLI's `launchServer`): the pages are
  // rendered at its URL, so that the requests of the application to its
  // routes (an API) are answered.
  SsrProcess? server;
  var origin = 'http://localhost';
  if (options.outputMode != null && options.ssrEntry != null && options.server != null) {
    final dir = p.join(options.root, '.dart_tool', 'ngx', 'prerender', 'server');
    Directory(dir).createSync(recursive: true);
    final indexHtml = p.join(dir, indexHtmlServer);
    File(indexHtml).writeAsStringSync(document);
    String uriOf(String library) => packages.packageUriFor(library)?.toString() ?? Uri.file(library).toString();
    final program = p.join(dir, 'main.dart');
    File(program).writeAsStringSync(generateRuntimeServerProgram(
      entry: uriOf(options.ssrEntry!),
      serverLibrary: uriOf(options.server!),
      indexHtml: indexHtml,
      baseHref: build.baseHref ?? '/',
      allowedHosts: ['127.0.0.1', ...options.allowedHosts],
      sourceLocale: options.lang ?? 'en-US',
      locale: build.locale,
    ));
    final serverLog = StringBuffer();
    server = SsrProcess(
      entry: program,
      root: options.root,
      dartExecutable: sdk.vm,
      packagesFile: p.join(options.root, '.dart_tool', 'package_config.json'),
      vmArgs: [
        if (!options.optimizationScripts) '--enable-asserts',
        ...defineArguments({
          if (options.optimizationScripts) 'ngx.prod': 'true',
          ...build.defines,
          ...options.defines,
        }),
      ],
      onOutput: (line, {required bool isError}) {
        serverLog.writeln(line);
        if (verbose) log('[server] $line');
      },
    );
    try {
      origin = (await server.start()).origin;
    } on SsrStartException catch (e) {
      await server.close();
      errors.add('The server of "ssr.entry" did not start for the prerendering: ${e.message}\n${e.output}'.trim());
      return null;
    }
  }
  final request = PrerenderRequest(
    origin: origin,
    document: document,
    baseHref: build.baseHref ?? '/',
    // The CLI's `appShellOptions.route`.
    appShellRoute: options.appShell ? 'shell' : null,
    routes: routes,
    discoverRoutes: prerender?.discoverRoutes ?? false,
    outputMode: options.outputMode,
    format: prerender?.format ?? 'directory',
  );
  final PrerenderResult? result;
  try {
    result = await runPrerenderProgram(options, request,
        locale: build.locale,
        defines: build.defines,
        sdk: sdk,
        packages: packages,
        mapper: mapper,
        verbose: verbose,
        log: log,
        errors: errors,
        warnings: warnings);
  } finally {
    await server?.close();
  }
  if (result == null) return null;
  errors.addAll(result.errors);
  warnings.addAll(result.warnings);
  return result;
}

bool _isWorkerScript(String path) =>
    path == 'ngsw-worker.js' || path == 'safety-worker.js' || path == 'worker-basic.min.js';

/// A compilation of the application: the only one, or that of a locale.
class _LocaleBuild {
  _LocaleBuild(this.locale, this.subPath, this.entry, this.defines, this.lang, this.baseHref, this.compiledDir);

  final String? locale;

  /// The directory of the browser output, with `/` separators (empty: its
  /// root).
  final String subPath;

  /// The library compiled, absolute.
  final String entry;
  final Map<String, String> defines;
  final String? lang;
  final String? baseHref;
  final String compiledDir;
  Dart2JsBundle? bundle;
  Map<String, InitialFile> initial = const {};

  /// The files of the output of the build, relative to [subPath].
  final List<OutputFile> files = [];

  /// The page of the server (`index.server.html`), with prerendering or SSR.
  String? ssrContent;

  /// The route tree of the prerendering, for the manifest of the server.
  List<Map<String, Object?>>? routeTree;
}

/// Compiles [build]; null when it fails (with [errors]).
Future<Dart2JsBundle?> _compile(ApplicationOptions options, _LocaleBuild build,
    {required DartSdk sdk,
    required PackageConfig packages,
    required TemplateDiagnosticMapper mapper,
    required bool verbose,
    required void Function(String) log,
    required List<String> errors,
    required List<String> warnings}) async {
  final root = options.root;
  Directory(build.compiledDir).createSync(recursive: true);
  final wasm = options.compiler == ApplicationCompiler.dart2wasm;
  final args = [
    'compile',
    wasm ? 'wasm' : 'js',
    // The library may be generated in .dart_tool (localized entries), where
    // newer SDKs do not look for the package configuration of the package.
    '--packages=${p.join(root, '.dart_tool', 'package_config.json')}',
    '-O${options.effectiveOptimizationLevel}',
    if (options.optimizationScripts) '-Dngx.prod=true' else '--enable-asserts',
    ...defineArguments({...build.defines, ...options.defines}),
    // dart2wasm always writes the map: its sources are those of the licenses.
    if (!wasm && !options.sourceMapScripts) '--no-source-maps',
    '-o',
    p.join(build.compiledDir, wasm ? 'main.wasm' : 'main.js'),
    p.relative(build.entry, from: root),
  ];
  if (verbose) log('ngx: ${sdk.dart} ${args.join(' ')}');
  final r = await runTool(sdk.dart, args, workingDirectory: root);
  final output = '${r.stdout}\n${r.stderr}';
  final diagnostics = mapper.mapAll(parseCfeDiagnostics(output, source: options.compiler.name, root: root));
  for (final d in diagnostics) {
    (d.isError ? errors : warnings).add(d.format());
  }
  if (r.exitCode != 0) {
    if (!diagnostics.any((d) => d.isError)) errors.add('${options.compiler.name} failed:\n${output.trim()}');
    return null;
  }
  try {
    return wasm
        ? finalizeDart2WasmOutput(
            compiledDir: build.compiledDir,
            name: options.entryName,
            hashBundles: options.hashBundles,
            sourceMap: options.sourceMapScripts,
            sourceMapHidden: options.sourceMapHidden,
            sourcesContent: options.sourcesContent,
            sri: options.subresourceIntegrity,
            crossOrigin: options.crossOrigin,
            root: root,
            sdkRoot: sdk.root,
            packages: packages)
        : finalizeDart2JsOutput(
            compiledDir: build.compiledDir,
            compiledName: 'main.js',
            name: options.entryName,
            hashBundles: options.hashBundles,
            sourceMap: options.sourceMapScripts,
            sourceMapHidden: options.sourceMapHidden,
            sourcesContent: options.sourcesContent,
            root: root,
            sdkRoot: sdk.root,
            packages: packages);
  } on StateError catch (e) {
    errors.add(e.message);
    return null;
  } on FormatException catch (e) {
    errors.add(e.message);
    return null;
  }
}

/// The base href of [locale] (the CLI's `getLocaleBaseHref`): its `baseHref`,
/// else its `subPath`, after [baseHref].
String? getLocaleBaseHref(String? baseHref, LocaleOutput locale) {
  baseHref ??= '';
  final suffix = locale.baseHref ?? '${locale.subPath}/';
  if (suffix.isEmpty) return null;
  var joined = _addTrailingSlash(joinUrlParts([baseHref, suffix]));
  if (baseHref.isNotEmpty && !baseHref.startsWith('/')) joined = _stripLeadingSlash(joined);
  return joined;
}

/// The CLI's `joinUrlParts`.
String joinUrlParts(List<String> parts) {
  final normalized = <String>[];
  for (final part in parts) {
    if (part.isEmpty) continue;
    var s = part;
    if (part.startsWith('/')) s = s.substring(1);
    if (part.endsWith('/') && s.isNotEmpty) s = s.substring(0, s.length - 1);
    if (s.isNotEmpty) normalized.add(s);
  }
  final joined = normalized.join('/');
  return normalized.isNotEmpty && RegExp(r'^https?:\/\/').hasMatch(normalized.first) ? joined : '/$joined';
}

String _addTrailingSlash(String url) => url.endsWith('/') ? url : '$url/';

String _stripLeadingSlash(String url) => url.length > 1 && url.startsWith('/') ? url.substring(1) : url;

/// The `href`s of the stylesheets [html] links.
List<String> _stylesheetLinks(String html) {
  final hrefs = <String>[];
  RewritingStream(onStartTag: (tag, raw) {
    if (tag.tagName != 'link') return;
    final rel = tag.attribute('rel')?.toLowerCase().split(RegExp(r'\s+')) ?? const [];
    final href = tag.attribute('href');
    if (!rel.contains('stylesheet') || href == null || href.isEmpty) return;
    if (RegExp(r'^((?:\w+:)?\/\/|data:|\/|#)').hasMatch(href) || RegExp(r'^[A-Za-z][\w+.-]*:').hasMatch(href)) return;
    final cut = href.indexOf(RegExp('[?#]'));
    hrefs.add(Uri.decodeComponent(cut < 0 ? href : href.substring(0, cut)));
  }).transform(html);
  return hrefs;
}

/// The output files of the global stylesheet [source] (`rel` in `web/`): the
/// CSS file, named `[name]-[hash]` with `outputHashing` `all` or `bundles`,
/// and its map with `sourceMap.styles`. The marker of a stylesheet the build
/// compiled is removed, with the line of its map.
///
/// TODO(application): a hand-written `.css` file of `web/` is published as it
/// is (as `ngx serve` serves it); the CLI bundles, converts and minifies the
/// files of its `styles` option, which would need the esbuild port to process
/// plain global stylesheets too.
List<OutputFile> _globalStylesheet(String source, String rel, ApplicationOptions options) {
  var css = utf8.decode(File(source).readAsBytesSync());
  final generated = isGeneratedCss(css);
  final mapFile = File('$source.map');
  String? map = mapFile.existsSync() && options.sourceMapStyles ? mapFile.readAsStringSync() : null;
  if (generated) {
    css = css.substring(css.indexOf('\n') + 1);
    // generatedSourceMap: one line down.
    if (map != null) map = map.replaceFirst('"mappings": ";', '"mappings": "');
  }
  css = css.replaceFirst(RegExp(r'\n?/\*# sourceMappingURL=[^*]*\*/\s*$'), '\n');
  final dir = p.posix.dirname(rel);
  final name = p.basenameWithoutExtension(source);
  final outName = options.hashBundles ? '$name-${assetHash(utf8.encode(css))}.css' : '$name.css';
  final out = dir == '.' ? outName : '$dir/$outName';
  if (map == null) return [OutputFile.text(out, css)];
  final json = jsonDecode(map) as Map<String, Object?>;
  json['file'] = outName;
  if (!options.sourceMapHidden) css = '$css/*# sourceMappingURL=$outName.map */\n';
  return [OutputFile.text(out, css), OutputFile.text('$out.map', jsonEncode(json))];
}

Set<String> _readMediaManifest(String root) {
  try {
    return {
      for (final name in File(p.join(root, mediaManifest)).readAsLinesSync())
        if (name.isNotEmpty && hashOfMediaFileName(name) != null) name,
    };
  } on FileSystemException {
    return const {};
  }
}

/// The file [rel] (an output path, with `/` separators) of [dir].
String _onDisk(String dir, String rel) => p.normalize(p.joinAll([dir, ...rel.split('/')]));

/// Removes the contents of [dir], not [dir] itself (it may be mounted or a
/// symbolic link), as the CLI's `deleteOutputDir` does.
void _emptyDirectory(Directory dir) {
  if (!dir.existsSync()) return;
  for (final e in dir.listSync(followLinks: false)) {
    e.deleteSync(recursive: true);
  }
}
