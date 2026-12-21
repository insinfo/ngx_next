// `ngx serve`: development server with incremental rebuilds, live reload,
// CSS hot swap, an error overlay and optional SSR. No build_runner/webdev.
// See serve/dev_server.dart for the pipeline and serve/ddc_compiler.dart
// for the compilation strategy.
import 'dart:async';
import 'dart:io';

import '../compiler/ngx/extended_diagnostics.dart' show ExtendedDiagnosticsOptions;
import '../compiler/styles/style_options.dart';
import '../localize/tools/diagnostics.dart' show DiagnosticHandlingStrategy;
import 'localize.dart';
import 'paths.dart';
import 'project_config.dart';
import 'template_maps.dart';
import 'serve/build_step.dart';
import 'serve/dart2js_compiler.dart';
import 'serve/dartforge_compiler.dart';
import 'serve/dartforge_ngx_build_step.dart';
import 'serve/ddc_compiler.dart';
import 'serve/dev_server.dart';
import 'serve/ngx_build_step.dart';
import 'serve/options.dart';
import 'serve/proxy.dart';
import 'serve/self_signed.dart';
import 'serve/ssr_compiler.dart';
import 'serve/ssr_engine.dart';
import 'serve/ssr_process.dart';
import 'serve/stylesheets.dart';
import 'serve/web_compiler.dart';

export 'serve/options.dart' show serveUsage;

/// Runs `ngx serve` until Ctrl+C. Returns the exit code.
Future<int> runServe(List<String> args) async {
  final ServeOptions o;
  try {
    o = ServeOptions.parse(args);
  } on UsageException catch (e) {
    stderr.write('$e\n\n$serveUsage');
    return 64;
  }
  if (o.help) {
    stdout.write(serveUsage);
    return 0;
  }

  final rootDir = Directory(o.root).absolute;
  if (!rootDir.existsSync()) return _fail('Package root "${o.root}" does not exist.');
  final root = normalizePath(rootDir.resolveSymbolicLinksSync());
  final packagesFile = joinPath(root, '.dart_tool/package_config.json');
  if (!File(packagesFile).existsSync()) return _fail('No .dart_tool/package_config.json in $root. Run `dart pub get` first.');
  final webDir = _abs(root, o.webDir);
  if (!Directory(webDir).existsSync()) return _fail('Web directory $webDir does not exist.');
  final entry = _abs(root, o.entry ?? '${o.webDir}/main.dart');
  if (!File(entry).existsSync()) return _fail('Entrypoint $entry does not exist.');
  final ssrOption = o.noSsr || o.ssr == null ? null : _abs(root, o.ssr!);
  if (ssrOption != null && !File(ssrOption).existsSync()) return _fail('SSR entrypoint $ssrOption does not exist.');

  final StyleOptions styles;
  final ExtendedDiagnosticsOptions extendedDiagnostics;
  final String host;
  final int port;
  final bool open;
  final I18nSettings i18n;
  final SecurityContext? securityContext;
  final DevProxy? proxy;
  final SsrEngineSettings? ssrEngine;
  var configurations = const <String>[];
  try {
    configurations = parseConfigurations(o.configurations);
    // Like `ng serve`, which builds with the `development` configuration by
    // default.
    if (configurations.isEmpty) configurations = const ['development'];
    final settings = loadServeSettings(root, configurations: configurations);
    host = o.host ?? settings.host ?? 'localhost';
    port = o.port ?? settings.port ?? 4200;
    open = o.open ?? settings.open ?? false;
    securityContext = o.ssl ?? settings.ssl ?? false
        ? _securityContext(root, host, o.sslCert ?? settings.sslCert, o.sslKey ?? settings.sslKey)
        : null;
    final proxyConfig = o.proxyConfig ?? settings.proxyConfig;
    proxy = proxyConfig == null ? null : DevProxy(loadProxyConfig(_abs(root, proxyConfig)));
    extendedDiagnostics = loadExtendedDiagnostics(root, configurations: configurations);
    i18n = loadI18nSettings(root, configurations: configurations);
    ssrEngine = resolveSsrEngine(loadProjectOptions(root, configurations: configurations),
        root: root, ssrOption: o.noSsr ? null : o.ssr, noSsr: o.noSsr);
    styles = loadStyleOptions(root,
        inlineStyleLanguage: o.inlineStyleLanguage,
        includePaths: o.styleIncludePaths.isEmpty ? null : o.styleIncludePaths,
        configurations: configurations,
        optimization: o.optimization,
        sourceMap: o.sourceMap,
        onWarning: (message) => stderr.writeln('warning: $message'));
  } on FormatException catch (e) {
    return _fail(e.message);
  }

  // SSR: the server of `--ssr`, or of ngx.json (`ssr.entry`, or the engine
  // alone) with the manifests of the server engine.
  final ssrEntry = ssrEngine?.entry ?? ssrOption;
  if (ssrEntry != null && !File(ssrEntry).existsSync()) return _fail('SSR entrypoint $ssrEntry does not exist.');
  if (ssrEngine != null && !File(ssrEngine.server).existsSync()) {
    return _fail('The "server" library ${ssrEngine.server} does not exist.');
  }

  final DartSdk sdk;
  final String? dartforge;
  try {
    sdk = DartSdk.detect(override: o.dartSdk);
    dartforge = o.compiler == WebCompilerKind.dartforge ? findDartForge(override: o.dartforge) : null;
  } on StateError catch (e) {
    return _fail(e.message);
  }
  // As `ng serve`: the application of one locale.
  if (i18n.localize.length > 1) {
    stderr.writeln('warning: "localize" of $projectConfigFile is ignored: ngx serve serves one locale at a time.');
  }
  final localeWarnings = <String>{};
  final locale = i18n.localize.length == 1 ? i18n.localize.single : null;
  final environment = {if (locale != null) 'ngx.locale': locale.locale, ...o.environment};
  String? localized(String? entry) => entry == null || locale == null
      ? null
      : joinPath(root, writeLocaleEntry(root, entry, locale.locale, onWarning: localeWarnings.add));
  final source = localized(entry), ssrSource = ssrEngine == null ? localized(ssrEntry) : null;
  for (final message in localeWarnings) {
    stderr.writeln('warning: $message');
  }
  final translations = i18n.translationsOf([if (locale != null) locale]);
  final outDir = joinPath(root, '.dart_tool/ngx/serve');
  final WebCompiler compiler = switch (o.compiler) {
    WebCompilerKind.ddc => DdcCompiler(
        root: root, entry: entry, webDir: webDir, outDir: outDir, sdk: sdk, packagesFile: packagesFile,
        source: source, environment: environment,
        sdkCacheDir: sharedSdkCacheDir(), log: stdout.writeln),
    WebCompilerKind.dart2js => Dart2JsCompiler(
        root: root, entry: entry, webDir: webDir, outDir: outDir, sdk: sdk, packagesFile: packagesFile,
        source: source, environment: environment,
        optimizationLevel: o.optimizationLevel ?? 1),
    WebCompilerKind.dart2wasm => Dart2WasmCompiler(
        root: root, entry: entry, webDir: webDir, outDir: outDir, sdk: sdk, packagesFile: packagesFile,
        source: source, environment: environment,
        optimizationLevel: o.optimizationLevel ?? 0),
    WebCompilerKind.dartforge => DartForgeCompiler(
        executable: dartforge!, root: root, entry: entry, webDir: webDir, outDir: outDir, sdk: sdk, packagesFile: packagesFile,
        source: source, environment: environment),
  };
  Future<NgxBuildStep> dartBuilder() => IsolateNgxBuildStep.spawn(
      root: root,
      verbose: o.verbose,
      styles: styles,
      extendedDiagnostics: extendedDiagnostics,
      translations: translations,
      missingTranslation: i18n.missingTranslation ?? DiagnosticHandlingStrategy.warning,
      duplicateTranslation: i18n.duplicateTranslation ?? DiagnosticHandlingStrategy.warning);
  // With DartForge, its native template generator writes the *.ngx.dart files,
  // as ngx build would. It reads ngx.json and its configurations itself; the
  // translations and the style options of the command line are only known to
  // ngx build.
  final nativeTemplates = dartforge != null &&
      translations.isEmpty &&
      o.inlineStyleLanguage == null &&
      o.styleIncludePaths.isEmpty &&
      o.optimization == null &&
      o.sourceMap == null;
  final NgxBuildStep buildStep = nativeTemplates
      ? DartForgeNgxBuildStep(executable: dartforge, root: root, configurations: configurations, fallback: dartBuilder)
      : await dartBuilder();
  // With the engine, the program sets its manifests (and the data of the
  // locale) and runs the entry.
  final ssrProgram = ssrEngine == null
      ? ssrEntry
      : writeSsrEngineProgram(ssrEngine,
          root: root,
          dir: joinPath(outDir, 'ssr'),
          indexHtml: joinPath(webDir, 'index.html'),
          host: host,
          packages: PackageConfig.load(File(packagesFile)),
          locale: locale?.locale);
  final ssr = ssrProgram == null
      ? null
      : SsrProcess(
          entry: ssrProgram,
          root: root,
          dartExecutable: sdk.vm,
          packagesFile: packagesFile,
          vmArgs: ['--enable-asserts', ...defineArguments(environment)],
          // The development server forwards the requests with the host of
          // the browser (`X-Forwarded-Host`), which the engine trusts.
          environment: {
            if (ssrEngine != null && !Platform.environment.containsKey('NG_TRUST_PROXY_HEADERS'))
              'NG_TRUST_PROXY_HEADERS': 'x-forwarded-host,x-forwarded-proto',
          },
          compiler: SsrCompiler(
              entry: ssrProgram, root: root, outDir: outDir, sdk: sdk, packagesFile: packagesFile,
              source: ssrSource, environment: environment));
  final watchDirs = {
    joinPath(root, 'lib'),
    webDir,
    joinPath(root, 'bin'),
    if (ssrEntry != null) normalizePath(File(ssrEntry).parent.path),
    if (ssrEngine != null) normalizePath(File(ssrEngine.server).parent.path),
  }.toList();
  final packages = PackageConfig.load(File(packagesFile));
  final server = DevServer(
    config: ServeConfig(
      root: root,
      webDir: webDir,
      entry: entry,
      host: host,
      port: port,
      securityContext: securityContext,
      watchDirs: watchDirs,
      translationFiles: [for (final paths in translations.values) for (final path in paths) _abs(root, path)],
      dependencyDirs: [
        for (final name in packages.localPackages)
          if (!watchDirs.any((dir) => isWithinPath(packages.packages[name]!, dir))) packages.packages[name]!,
      ],
    ),
    buildStep: buildStep,
    compiler: compiler,
    ssr: ssr,
    proxy: proxy,
    stylesheets: DevStylesheets(root: root, webDir: webDir, options: styles),
    templateDiagnostics: TemplateDiagnosticMapper(root, resolvePackageUri: (uri) {
      final packages = PackageConfig.load(File(packagesFile));
      return packages.resolve(uri.pathSegments.first, uri.pathSegments.skip(1).join('/'));
    }),
  );

  stdout.writeln('ngx serve: building ${_rel(entry, root)} with ${compiler.name}'
      '${locale == null ? '' : ' in ${locale.locale}'}'
      '${ssr == null ? '' : ' (SSR: ${ssrEntry == null ? 'the server engine' : _rel(ssrEntry, root)})'}...');
  final Uri url;
  try {
    url = await server.start();
  } on SocketException catch (e) {
    await server.close();
    return _fail('Cannot listen on $host:$port: ${e.osError?.message ?? e.message}. '
        'Is another server running? Use --port to pick another port.');
  }
  stdout
    ..writeln('')
    ..writeln('  ngx serve is running at $url')
    ..writeln('  Watching for changes. Press Ctrl+C to stop.')
    ..writeln('');
  if (open) unawaited(_openBrowser(url));

  final done = Completer<int>();
  var stopping = false;
  void onSignal(ProcessSignal signal) {
    if (stopping) {
      // Second Ctrl+C: stop waiting for children.
      exit(130);
    }
    stopping = true;
    stdout.writeln('\nngx serve: shutting down...');
    server
        .close()
        .timeout(const Duration(seconds: 5))
        .then((_) => done.complete(0), onError: (Object e) {
      stderr.writeln('ngx serve: shutdown did not finish cleanly: $e');
      done.complete(1);
    });
  }

  final subs = <StreamSubscription<ProcessSignal>>[
    ProcessSignal.sigint.watch().listen(onSignal),
    if (!Platform.isWindows) ProcessSignal.sigterm.watch().listen(onSignal),
  ];
  final code = await done.future;
  for (final s in subs) {
    await s.cancel();
  }
  return code;
}

/// The TLS certificate of `--ssl`: the one given, or a self-signed one.
SecurityContext _securityContext(String root, String host, String? certificate, String? key) {
  if ((certificate == null) != (key == null)) {
    throw const FormatException('--ssl-cert and --ssl-key must be used together.');
  }
  final files = certificate == null
      // `0.0.0.0` and `::` are not addresses to connect to.
      ? selfSignedCertificate(
          joinPath(root, '.dart_tool/ngx/ssl'), [if (host != '0.0.0.0' && host != '::') host])
      : CertificateFiles(_abs(root, certificate), _abs(root, key!));
  for (final path in [files.certificate, files.key]) {
    if (!File(path).existsSync()) throw FormatException('$path does not exist.');
  }
  try {
    return SecurityContext()
      ..useCertificateChain(files.certificate)
      ..usePrivateKey(files.key);
  } on TlsException catch (e) {
    throw FormatException('Cannot use the TLS certificate ${files.certificate}: ${e.osError?.message ?? e.message}');
  }
}

int _fail(String message) {
  stderr.writeln('ngx serve: $message');
  return 1;
}

String _abs(String root, String path) => joinPath(root, path);

String _rel(String path, String root) => relativePathWithin(path, root) ?? path;

Future<void> _openBrowser(Uri url) async {
  try {
    if (Platform.isMacOS) {
      await Process.run('open', [url.toString()]);
    } else if (Platform.isWindows) {
      await Process.run('cmd', ['/c', 'start', '', url.toString()]);
    } else {
      await Process.run('xdg-open', [url.toString()]);
    }
  } on ProcessException catch (e) {
    stderr.writeln('ngx serve: could not open a browser: ${e.message}');
  }
}
