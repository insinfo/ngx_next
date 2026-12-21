// The server output of `ngx build` (`outputMode: "server"`, or `ssr` with an
// entry): port of the Angular CLI's `generateAngularServerAppManifest` and
// `generateAngularServerAppEngineManifest`
// (angular-cli/packages/angular/build/src/utils/server-rendering/manifest.ts,
// @angular/build 22.3.0), and the server program.
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// The CLI bundles the server (`server.mjs`, from `ssr.entry`) with the server
// application (`main.server.mjs`) and the manifests, whose pages are modules
// (`assets-chunks/`). `ngx build` generates the manifests as Dart libraries in
// `.dart_tool/ngx/server/`, with the pages as constants, and a program that
// sets the manifest of the engine and runs the `main` of `ssr.entry`; the
// program is compiled to an executable (`dart compile exe`) in
// `<outputPath>/server/server` (`server.exe` on Windows).
//
// A localized application (`localize`, several locales) has one server
// application per locale, as in the CLI (`<subPath>/main.server.mjs`), but
// one executable: the translations of a Dart program are constants of its
// compilation, so the executable is compiled with those of every locale and
// `-Dngx.i18nLocalePerIsolate=true`, and each locale is rendered in its own
// isolate, started when its first request comes (see
// `ssr/locale_isolates.dart`). With one locale, the server application is in
// the main isolate, compiled with `-Dngx.locale`.
//
// The executable runs on the operating system and architecture of the machine
// that built it (`dart compile exe` does not cross-compile with Dart 3.6).
// TODO(application): a kernel output (`dart compile kernel`, run with
// `dart run server.dill`), portable between platforms, as an alternative
// output of the server.
import 'dart:convert';
import 'dart:io';

import '../../common/http/sha256.dart' show generateHash;
import '../../third_party/path/path.dart' as p;
import '../serve/diagnostics.dart';
import '../serve/processes.dart';
import '../serve/web_compiler.dart';
import '../template_maps.dart';
import '../localize.dart' show findLocaleLibrary;
import 'nonce.dart' show findNonce;
import 'options.dart';

/// The library of the manifest of the server application.
const String serverAppManifestFileName = 'angular_app_manifest.dart';

/// The library of the manifest of the engine.
const String serverAppEngineManifestFileName = 'angular_app_engine_manifest.dart';

/// The page of the server (the CLI's `INDEX_HTML_SERVER`).
const String indexHtmlServer = 'index.server.html';

/// The name of the executable of the server in the server output.
String get serverExecutableName => Platform.isWindows ? 'server.exe' : 'server';

/// The library of the manifest of the server application (the CLI's
/// `angular-app-manifest.mjs`): its pages ([htmlFiles], by their path in the
/// browser output, with `index.server.html`), the stylesheets of its critical
/// CSS ([cssFiles] by their path, with [inlineCriticalCss]), its routes, its
/// locale and its base href. [serverLibrary] is the URI of the library of the
/// server application (its top-level `serverApplication`).
String generateAngularServerAppManifest({
  required Map<String, String> htmlFiles,
  Map<String, String> cssFiles = const {},
  required bool inlineCriticalCss,
  required List<Map<String, Object?>>? routes,
  required String? locale,
  required String baseHref,
  required String serverLibrary,
  String? publicPath,
}) {
  final assets = StringBuffer();
  final constants = StringBuffer();
  var index = 0;
  for (final MapEntry(key: path, value: text) in htmlFiles.entries) {
    if (p.posix.extension(path) != '.html') continue;
    final name = '_asset${index++}';
    // The size of the response: the UTF-8 bytes of the page.
    final size = utf8.encode(text).length;
    // Asset paths are derived from route paths and can contain arbitrary
    // characters: they are serialized.
    assets.writeln('    ${dartStringLiteral(path)}: ServerAsset(size: $size, hash: ${dartStringLiteral(generateHash(text))}, '
        'text: _text$name),');
    constants
      ..writeln()
      ..writeln('Future<String> _text$name() async => $name;')
      ..writeln()
      ..writeln('const String $name = ${dartStringLiteral(text)};');
  }
  final criticalCss = <String, String>{
    if (inlineCriticalCss)
      for (final MapEntry(key: path, value: css) in cssFiles.entries)
        if (p.posix.extension(path) == '.css') _stylesheetHref(path, publicPath): css,
  };
  final indexHtml = htmlFiles[indexHtmlServer];
  final nonce = indexHtml == null ? null : findNonce(indexHtml);
  final code = StringBuffer()
    ..writeln('// GENERATED CODE - DO NOT MODIFY BY HAND.')
    ..writeln('// The manifest of the server application (`ngx build`).')
    ..writeln('// ignore_for_file: type=lint')
    ..writeln("import 'package:ngx_next/src/ssr/engine_support.dart' show AngularAppManifest, ServerAsset;")
    ..writeln()
    ..writeln("import ${dartStringLiteral(serverLibrary)} as server;")
    ..writeln()
    ..writeln('final AngularAppManifest angularAppManifest = AngularAppManifest(')
    ..writeln('  bootstrap: () async => server.serverApplication,')
    ..writeln('  baseHref: ${dartStringLiteral(baseHref)},');
  if (criticalCss.isNotEmpty) code.writeln('  criticalCssStylesheets: ${dartLiteral(criticalCss)},');
  if (nonce != null) code.writeln('  nonce: ${dartStringLiteral(nonce)},');
  code
    ..writeln('  locale: ${dartLiteral(locale)},')
    ..writeln('  routes: ${routes == null ? 'null' : '<Map<String, Object?>>[${routes.map(dartLiteral).join(', ')}]'},')
    ..writeln('  assets: {')
    ..write(assets)
    ..writeln('  },')
    ..writeln(');')
    ..write(constants);
  return '$code';
}

/// The href of the stylesheet [path] in the pages (the CLI's
/// `joinUrlParts(publicPath ?? '', file.path)`): `CriticalCss` matches the
/// path of the output with the links of the pages.
String _stylesheetHref(String path, String? publicPath) {
  if (publicPath == null || publicPath.isEmpty) return path;
  return publicPath.endsWith('/') ? '$publicPath$path' : '$publicPath/$path';
}

/// The library of the manifest of the engine (the CLI's
/// `angular-app-engine-manifest.mjs`) of an application that is not
/// localized: one server application, of the source locale.
String generateAngularServerAppEngineManifest(
    {required List<String> allowedHosts, required String? baseHref, required String sourceLocale}) {
  // Remove trailing slash but retain leading slash.
  var basePath = baseHref == null || baseHref.isEmpty ? '/' : baseHref;
  if (basePath.length > 1 && basePath.endsWith('/')) basePath = basePath.substring(0, basePath.length - 1);
  return '''
// GENERATED CODE - DO NOT MODIFY BY HAND.
// The manifest of the engine of the server (`ngx build`).
// ignore_for_file: type=lint
import 'package:ngx_next/src/ssr/app_engine.dart' show angularServerAppEntryPoint;
import 'package:ngx_next/src/ssr/engine_support.dart'
    show AngularAppEngineManifest, EntryPointExports, setAngularAppManifest;

import '$serverAppManifestFileName' as app;

final AngularAppEngineManifest angularAppEngineManifest = AngularAppEngineManifest(
  basePath: ${dartStringLiteral(basePath)},
  allowedHosts: ${dartLiteral(allowedHosts)},
  supportedLocales: ${dartLiteral({sourceLocale: ''})},
  entryPoints: {
    '': _entryPoint,
  },
);

/// The server application (the CLI's `main.server.mjs`, which sets its
/// manifest when it is imported).
Future<EntryPointExports> _entryPoint() async {
  setAngularAppManifest(app.angularAppManifest);
  return angularServerAppEntryPoint();
}
''';
}

/// A server application of a localized application: its [locale], the
/// folder of its pages ([subPath]), the library of its manifest
/// ([manifestLibrary], relative to the manifest of the engine) and the
/// library of its locale data in `package:ngx_next/locales/`
/// ([localeDataLibrary], with its constants [localeData] and
/// [extraLocaleData]), if there is one.
class ServerLocale {
  const ServerLocale({
    required this.locale,
    required this.subPath,
    required this.manifestLibrary,
    this.localeDataLibrary,
    this.localeData,
    this.extraLocaleData,
  });

  final String locale;
  final String subPath;
  final String manifestLibrary;
  final String? localeDataLibrary;
  final String? localeData;
  final String? extraLocaleData;
}

/// The library of the manifest of the engine of a localized application
/// (the CLI's `angular-app-engine-manifest.mjs` with `localize`): the
/// supported locales by their sub-path, and the entry point of each locale.
/// With several [locales], an entry point starts the isolate of its locale
/// (the program is compiled with `-Dngx.i18nLocalePerIsolate=true`); with
/// one, the server application is in the main isolate.
String generateLocalizedAngularServerAppEngineManifest(
    {required List<String> allowedHosts, required String? baseHref, required List<ServerLocale> locales}) {
  var basePath = baseHref == null || baseHref.isEmpty ? '/' : baseHref;
  if (basePath.length > 1 && basePath.endsWith('/')) basePath = basePath.substring(0, basePath.length - 1);
  final isolates = locales.length > 1;
  final code = StringBuffer('''
// GENERATED CODE - DO NOT MODIFY BY HAND.
// The manifest of the engine of the server (`ngx build`), of the locales of
// the application.
// ignore_for_file: type=lint
''');
  if (locales.any((l) => l.localeDataLibrary != null)) {
    code.writeln("import 'package:ngx_next/common.dart' show registerLocaleData;");
  }
  if (isolates) {
    code
      ..writeln("import 'package:ngx_next/src/ssr/engine_support.dart' show AngularAppEngineManifest;")
      ..writeln("import 'package:ngx_next/src/ssr/locale_isolates.dart'")
      ..writeln('    show LocaleServerAppStart, runLocaleServerApp, spawnLocaleServerApp;');
  } else {
    code
      ..writeln("import 'package:ngx_next/src/ssr/app_engine.dart' show angularServerAppEntryPoint;")
      ..writeln("import 'package:ngx_next/src/ssr/engine_support.dart'")
      ..writeln('    show AngularAppEngineManifest, EntryPointExports, setAngularAppManifest;');
  }
  for (final (i, locale) in locales.indexed) {
    if (locale.localeDataLibrary case final data?) {
      code.writeln("import 'package:ngx_next/locales/$data' as locale_data$i;");
    }
  }
  code.writeln();
  for (final (i, locale) in locales.indexed) {
    code.writeln('import ${dartStringLiteral(locale.manifestLibrary)} as app$i;');
  }
  code
    ..writeln()
    ..writeln('final AngularAppEngineManifest angularAppEngineManifest = AngularAppEngineManifest(')
    ..writeln('  basePath: ${dartStringLiteral(basePath)},')
    ..writeln('  allowedHosts: ${dartLiteral(allowedHosts)},')
    ..writeln('  supportedLocales: ${dartLiteral({for (final l in locales) l.locale: l.subPath})},')
    ..writeln('  entryPoints: {');
  for (final (i, locale) in locales.indexed) {
    final entry = isolates ? '() => spawnLocaleServerApp(${dartStringLiteral(locale.locale)}, _locale$i)' : '_entryPoint$i';
    code.writeln('    ${dartStringLiteral(locale.subPath)}: $entry,');
  }
  code
    ..writeln('  },')
    ..writeln(');');
  for (final (i, locale) in locales.indexed) {
    final register = locale.localeDataLibrary == null
        ? null
        : 'registerLocaleData(locale_data$i.${locale.localeData}, ${dartStringLiteral(locale.locale)}'
            '${locale.extraLocaleData == null ? '' : ', locale_data$i.${locale.extraLocaleData}'})';
    code.writeln();
    if (isolates) {
      code
        ..writeln('/// The server application of ${locale.locale}, in its isolate.')
        ..writeln('void _locale$i(LocaleServerAppStart start) => runLocaleServerApp(start,')
        ..writeln('    locale: ${dartStringLiteral(locale.locale)},')
        ..writeln('    manifest: () => app$i.angularAppManifest,')
        ..writeln('    registerLocaleData: ${register == null ? 'null' : '() => $register'});');
    } else {
      code
        ..writeln('/// The server application of ${locale.locale} (the CLI\'s `main.server.mjs`).')
        ..writeln('Future<EntryPointExports> _entryPoint$i() async {');
      if (register != null) code.writeln('  $register;');
      code
        ..writeln('  setAngularAppManifest(app$i.angularAppManifest);')
        ..writeln('  return angularServerAppEntryPoint();')
        ..writeln('}');
    }
  }
  return '$code';
}

/// A server application of the build: that of a locale, or the only one.
/// [htmlFiles] are its pages (with `index.server.html`), [cssFiles] its
/// stylesheets, [routes] its route tree, [subPath] the folder of its pages in
/// the browser output and [baseHref] its base href.
class ServerApplicationBuild {
  const ServerApplicationBuild({
    required this.htmlFiles,
    required this.cssFiles,
    required this.routes,
    required this.locale,
    required this.subPath,
    required this.baseHref,
  });

  final Map<String, String> htmlFiles;
  final Map<String, String> cssFiles;
  final List<Map<String, Object?>>? routes;

  /// Null when the application is not localized.
  final String? locale;
  final String subPath;
  final String baseHref;
}

/// The program of the server: sets the manifest of the engine, then runs the
/// `main` of the library [entry] (`ssr.entry`), with or without arguments,
/// in the zone of the global error handlers (see `ssr/io_errors.dart`).
String generateServerProgram(String entry) => '''
// GENERATED CODE - DO NOT MODIFY BY HAND.
// The program of the server (`ngx build`): the `main` of "ssr.entry", with
// the manifests of the build.
// ignore_for_file: type=lint
import 'package:ngx_next/src/ssr/engine_support.dart' show setAngularAppEngineManifest;
import 'package:ngx_next/src/ssr/io_errors.dart' show runWithGlobalErrorHandlers;

import ${dartStringLiteral(entry)} as entry;
import '$serverAppEngineManifestFileName' show angularAppEngineManifest;

// The errors nobody handles are logged once the engine is created (Angular's
// attachNodeGlobalErrorHandlers), instead of ending the server.
Future<void> main(List<String> args) => runWithGlobalErrorHandlers(() async {
      setAngularAppEngineManifest(angularAppEngineManifest);
      final Function run = entry.main;
      if (run is dynamic Function(List<String>)) {
        await run(args);
      } else {
        await (run as dynamic Function())();
      }
    });
''';

/// Generates the server program of [options] with its manifests in
/// `.dart_tool/ngx/server/` and compiles it to [serverExecutableName] there:
/// the executable, or null when it fails ([errors] says why). [applications]
/// are the server applications: the only one, or one per locale; [defines]
/// those of the compilation of the only one (`ngx.locale` of a locale).
Future<String?> compileServer(ApplicationOptions options,
    {required List<ServerApplicationBuild> applications,
    required Map<String, String> defines,
    required DartSdk sdk,
    required PackageConfig packages,
    required TemplateDiagnosticMapper mapper,
    required bool verbose,
    required void Function(String) log,
    required List<String> errors}) async {
  final root = options.root;
  final dir = p.join(root, '.dart_tool', 'ngx', 'server');
  if (Directory(dir).existsSync()) Directory(dir).deleteSync(recursive: true);
  Directory(dir).createSync(recursive: true);
  final program = p.join(dir, 'main.dart');
  String uriOf(String library) =>
      packages.packageUriFor(library)?.toString() ??
      p.split(p.relative(library, from: dir)).map(Uri.encodeComponent).join('/');
  String manifestOf(ServerApplicationBuild app) => generateAngularServerAppManifest(
        htmlFiles: app.htmlFiles,
        cssFiles: app.cssFiles,
        inlineCriticalCss: options.inlineCritical,
        routes: app.routes,
        locale: app.locale,
        baseHref: app.baseHref,
        serverLibrary: uriOf(options.server!),
        publicPath: options.deployUrl,
      );
  var compilationDefines = defines;
  if (applications.length == 1 && applications.single.locale == null) {
    File(p.join(dir, serverAppManifestFileName)).writeAsStringSync(manifestOf(applications.single));
    File(p.join(dir, serverAppEngineManifestFileName)).writeAsStringSync(generateAngularServerAppEngineManifest(
        allowedHosts: options.allowedHosts, baseHref: options.baseHref, sourceLocale: options.lang ?? 'en-US'));
  } else {
    // One manifest per locale, and their locale data.
    final ngx = packages.packages['ngx_next'];
    final locales = <ServerLocale>[];
    for (final (i, app) in applications.indexed) {
      final library = 'angular_app_manifest_$i.dart';
      File(p.join(dir, library)).writeAsStringSync(manifestOf(app));
      final data = ngx == null ? null : findLocaleLibrary(app.locale!, p.join(ngx, 'locales'));
      locales.add(ServerLocale(
        locale: app.locale!,
        subPath: app.subPath,
        manifestLibrary: library,
        localeDataLibrary: data?.file,
        localeData: data?.data,
        extraLocaleData: data?.extra,
      ));
    }
    File(p.join(dir, serverAppEngineManifestFileName)).writeAsStringSync(generateLocalizedAngularServerAppEngineManifest(
        allowedHosts: options.allowedHosts, baseHref: options.baseHref, locales: locales));
    // Several locales: every translation, selected by the isolate of each.
    if (applications.length > 1) compilationDefines = const {'ngx.i18nLocalePerIsolate': 'true'};
  }
  File(program).writeAsStringSync(generateServerProgram(uriOf(options.ssrEntry!)));

  final output = p.join(dir, serverExecutableName);
  // The package configuration is given, as a copy with absolute URIs: newer
  // SDKs resolve the dependencies of the package before `dart compile exe`
  // (an implicit `pub get`, for the build hooks), which rewrites
  // `.dart_tool/package_config.json` when it is not up to date with the
  // pubspec, and they do not look for it from the program, generated in
  // .dart_tool.
  final packagesCopy = p.join(dir, 'package_config.json');
  _writeAbsolutePackageConfig(p.join(root, '.dart_tool', 'package_config.json'), packagesCopy);
  final args = [
    'compile',
    'exe',
    '--packages=$packagesCopy',
    if (options.optimizationScripts) '-Dngx.prod=true' else '--enable-asserts',
    ...defineArguments({
      ...compilationDefines,
      // The locale of the translations of several locales is that of each
      // isolate.
      for (final MapEntry(:key, :value) in options.defines.entries)
        if (applications.length == 1 || key != 'ngx.locale') key: value,
    }),
    '-o',
    output,
    p.relative(program, from: root),
  ];
  if (verbose) log('ngx: ${sdk.dart} ${args.join(' ')}');
  final r = await runTool(sdk.dart, args, workingDirectory: root);
  final out = '${r.stdout}\n${r.stderr}';
  if (r.exitCode != 0 || !File(output).existsSync()) {
    final diagnostics = mapper.mapAll(parseCfeDiagnostics(out, source: 'server', root: root));
    if (RegExp(r"main.*isn't defined|Undefined name 'main'").hasMatch(out)) {
      errors.add('The "ssr.entry" library ${p.relative(options.ssrEntry!, from: root)} must have a top-level `main`.');
    }
    errors.addAll([for (final d in diagnostics) if (d.isError) d.format()]);
    errors.add('The compilation of the server failed:\n${out.trim()}');
    return null;
  }
  return output;
}

/// Writes the package configuration [source] to [target], with the URIs of
/// the packages made absolute (they are relative to the file).
void _writeAbsolutePackageConfig(String source, String target) {
  final json = jsonDecode(File(source).readAsStringSync()) as Map<String, Object?>;
  final base = File(source).absolute.uri;
  final packages = [
    for (final package in (json['packages'] as List? ?? const []).cast<Map<String, Object?>>())
      {...package, 'rootUri': base.resolve(package['rootUri']! as String).toString()},
  ];
  File(target).writeAsStringSync(jsonEncode({...json, 'packages': packages}));
}

/// [value] as a Dart string literal (single quotes; `$`, quotes, backslashes
/// and control characters escaped).
String dartStringLiteral(String value) {
  final out = StringBuffer("'");
  for (final rune in value.runes) {
    switch (rune) {
      case 0x5C:
        out.write(r'\\');
      case 0x27:
        out.write(r"\'");
      case 0x24:
        out.write(r'\$');
      case 0x0A:
        out.write(r'\n');
      case 0x0D:
        out.write(r'\r');
      case 0x09:
        out.write(r'\t');
      default:
        if (rune < 0x20 || rune == 0x7F) {
          out.write(r'\x');
          out.write(rune.toRadixString(16).padLeft(2, '0'));
        } else {
          out.writeCharCode(rune);
        }
    }
  }
  out.write("'");
  return '$out';
}

/// [value] (JSON: maps with string keys, lists, strings, numbers, booleans,
/// null) as a Dart literal.
String dartLiteral(Object? value) => switch (value) {
      null => 'null',
      final String s => dartStringLiteral(s),
      final bool b => '$b',
      final num n => '$n',
      final List<String> list => '<String>[${list.map(dartStringLiteral).join(', ')}]',
      final List<Object?> list => '<Object?>[${list.map(dartLiteral).join(', ')}]',
      final Map<String, String> map =>
        '<String, String>{${map.entries.map((e) => '${dartStringLiteral(e.key)}: ${dartStringLiteral(e.value)}').join(', ')}}',
      final Map<String, Object?> map =>
        '<String, Object?>{${map.entries.map((e) => '${dartStringLiteral(e.key)}: ${dartLiteral(e.value)}').join(', ')}}',
      _ => throw ArgumentError.value(value, 'value', 'not JSON'),
    };

/// The program of a server that runs from the sources, without a build (the
/// SSR of `ngx serve`, and the server that the prerendering of
/// `outputMode: "server"` starts): the manifests of the engine with the page
/// [indexHtml] (a file, read for each request: `index.server.html` and
/// `index.csr.html`), the routes read from the application at the first
/// request, and the pages of the prerendered routes rendered on request
/// (Angular's `AngularAppEngine.ɵallowStaticRouteRender` of the development
/// server).
///
/// [entry] is the URI of the library of the server (`ssr.entry`), whose
/// `main` runs; without it the program is the server of the engine alone
/// (the CLI's internal SSR middleware): it listens on `HOST` (default
/// 127.0.0.1) and `PORT`, and answers with the application, or a 404.
String generateRuntimeServerProgram({
  required String? entry,
  required String serverLibrary,
  required String indexHtml,
  required String baseHref,
  required List<String> allowedHosts,
  required String sourceLocale,
  String? locale,
}) {
  var basePath = baseHref.isEmpty ? '/' : baseHref;
  if (basePath.length > 1 && basePath.endsWith('/')) basePath = basePath.substring(0, basePath.length - 1);
  final code = StringBuffer('''
// GENERATED CODE - DO NOT MODIFY BY HAND.
// The server, from the sources (`ngx serve`, the prerendering of `ngx build`).
// ignore_for_file: type=lint
import 'dart:async';
import 'dart:io';

import 'package:ngx_next/src/ssr/app.dart' show getOrCreateAngularServerApp, AngularServerAppOptions;
import 'package:ngx_next/src/ssr/app_engine.dart' show AngularAppEngine, angularServerAppEntryPoint;
import 'package:ngx_next/src/ssr/engine_support.dart'
    show AngularAppEngineManifest, AngularAppManifest, EntryPointExports, ServerAsset, setAngularAppEngineManifest, setAngularAppManifest;
import 'package:ngx_next/src/ssr/io.dart' show createWebRequestFromHttpRequest, writeResponseToHttpResponse;
import 'package:ngx_next/src/ssr/io_errors.dart' show attachNodeGlobalErrorHandlers, runWithGlobalErrorHandlers;

import ${dartStringLiteral(serverLibrary)} as server;
''');
  if (entry != null) code.writeln('import ${dartStringLiteral(entry)} as entry;');
  code.write('''

Future<String> _index() => File(${dartStringLiteral(indexHtml)}).readAsString();

final AngularAppManifest _appManifest = AngularAppManifest(
  bootstrap: () async => server.serverApplication,
  baseHref: ${dartStringLiteral(baseHref)},
  locale: ${dartLiteral(locale)},
  routes: null,
  assets: {
    'index.server.html': ServerAsset(size: 0, hash: '', text: _index),
    'index.csr.html': ServerAsset(size: 0, hash: '', text: _index),
  },
);

Future<EntryPointExports> _entryPoint() async {
  setAngularAppManifest(_appManifest);
  return angularServerAppEntryPoint();
}

// The errors nobody handles are logged once the engine is created (Angular's
// attachNodeGlobalErrorHandlers), instead of ending the server.
Future<void> main(List<String> args) => runWithGlobalErrorHandlers(() => _main(args));

Future<void> _main(List<String> args) async {
  // The pages of the prerendered routes are rendered on request.
  AngularAppEngine.allowStaticRouteRender = true;
  setAngularAppEngineManifest(AngularAppEngineManifest(
    basePath: ${dartStringLiteral(basePath)},
    allowedHosts: ${dartLiteral(allowedHosts)},
    supportedLocales: ${dartLiteral({sourceLocale: ''})},
    entryPoints: {'': _entryPoint},
  ));
''');
  if (entry != null) {
    code.write('''
  final Function run = entry.main;
  if (run is dynamic Function(List<String>)) {
    await run(args);
  } else {
    await (run as dynamic Function())();
  }
}
''');
  } else {
    code.write('''
  setAngularAppManifest(_appManifest);
  // As the server of an AngularIoAppEngine: a render error is logged, the
  // server goes on.
  attachNodeGlobalErrorHandlers();
  final app = getOrCreateAngularServerApp(const AngularServerAppOptions(allowStaticRouteRender: true));
  final host = Platform.environment['HOST'] ?? '127.0.0.1';
  final httpServer = await HttpServer.bind(host, int.parse(Platform.environment['PORT'] ?? '4000'));
  stdout.writeln('listening on http://\$host:\${httpServer.port}');
  await for (final request in httpServer) {
    unawaited(() async {
      try {
        final response = await app.handle(createWebRequestFromHttpRequest(request,
            trustProxyHeaders: Platform.environment['NG_TRUST_PROXY_HEADERS']?.split(',')));
        if (response != null) return await writeResponseToHttpResponse(response, request.response);
        request.response.statusCode = HttpStatus.notFound;
      } catch (error, stackTrace) {
        stderr.writeln('An error occurred while rendering \${request.uri}: \$error\\n\$stackTrace');
        request.response.statusCode = HttpStatus.internalServerError;
      }
      await request.response.close();
    }());
  }
}
''');
  }
  return '$code';
}
