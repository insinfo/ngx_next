// The SSR of `ngx serve` with the server engine (package:ngx_next/ssr.dart),
// as `ng serve` renders the pages of an application with a `server`
// (@angular/build's SSR middlewares of the Vite development server): the
// `ssr.entry` of ngx.json (or of `--ssr`) runs with the manifests of the
// engine; without one, the engine alone serves the pages (the CLI's internal
// middleware). The prerendered routes are rendered on request.
import 'dart:io';

import '../application/server_output.dart' show generateRuntimeServerProgram;
import '../localize.dart' show findLocaleLibrary;
import '../paths.dart';
import 'web_compiler.dart' show PackageConfig;

/// The SSR of an application with the server engine.
class SsrEngineSettings {
  SsrEngineSettings(
      {required this.server, required this.entry, required this.baseHref, required this.allowedHosts, this.sourceLocale});

  /// The library of the server application (`server`), absolute.
  final String server;

  /// The program of the server (`ssr.entry` or `--ssr`), absolute; null: the
  /// engine alone.
  final String? entry;
  final String baseHref;

  /// `security.allowedHosts` of ngx.json.
  final List<String> allowedHosts;

  /// The source locale of `i18n`, if any.
  final String? sourceLocale;
}

/// The SSR of the ngx.json [project] options (with the configurations), or
/// null: SSR with the engine needs `server`. [ssrOption] is `--ssr`;
/// [noSsr] is `--no-ssr`. As `ng serve`: `ssr`, or `server` with
/// `prerender` or `outputMode`, turn SSR on.
SsrEngineSettings? resolveSsrEngine(Map<String, Object?> project,
    {required String root, String? ssrOption, bool noSsr = false}) {
  if (noSsr) return null;
  final server = project['server'];
  if (server is! String || server.isEmpty) return null;
  final ssr = project['ssr'];
  final prerender = project['prerender'];
  final on = ssrOption != null ||
      ssr == true ||
      ssr is Map ||
      project['outputMode'] != null ||
      (prerender != null && prerender != false);
  if (!on) return null;
  final configuredEntry = ssr is Map ? ssr['entry'] : null;
  final entry = ssrOption ?? (configuredEntry is String ? configuredEntry : null);
  final security = project['security'];
  final hosts = security is Map ? security['allowedHosts'] : null;
  final i18n = project['i18n'];
  String? sourceLocale;
  if (i18n is Map) {
    switch (i18n['sourceLocale']) {
      case final String code:
        sourceLocale = code;
      case {'code': final String code}:
        sourceLocale = code;
    }
  }
  final baseHref = project['baseHref'];
  return SsrEngineSettings(
    server: joinPath(root, server),
    entry: entry == null ? null : joinPath(root, entry),
    baseHref: baseHref is String ? baseHref : '/',
    allowedHosts: hosts is List ? [for (final h in hosts) if (h is String) h] : const [],
    sourceLocale: sourceLocale,
  );
}

/// Writes the program of the server of [settings] in [dir]: its path. The
/// pages are rendered into [indexHtml] (read for each request); [host] (the
/// host of the development server) is allowed; [locale] is the locale
/// served, whose data the program registers.
String writeSsrEngineProgram(SsrEngineSettings settings,
    {required String root,
    required String dir,
    required String indexHtml,
    required String host,
    required PackageConfig packages,
    String? locale}) {
  Directory(dir).createSync(recursive: true);
  final program = joinPath(dir, 'main.dart');
  String uriOf(String library) => packages.packageUriFor(library)?.toString() ?? Uri.file(library).toString();
  var code = generateRuntimeServerProgram(
    entry: settings.entry == null ? null : uriOf(settings.entry!),
    serverLibrary: uriOf(settings.server),
    indexHtml: indexHtml,
    baseHref: settings.baseHref,
    // As `ng serve`: the host of the development server is allowed, and
    // that of the child process, to which it forwards the requests.
    allowedHosts: [...settings.allowedHosts, host, '127.0.0.1'],
    sourceLocale: settings.sourceLocale ?? 'en-US',
    locale: locale,
  );
  if (locale != null) {
    final ngx = packages.packages['ngx_next'];
    final library = ngx == null ? null : findLocaleLibrary(locale, joinPath(ngx, 'locales'));
    if (library != null) {
      code = code
          .replaceFirst("import 'package:ngx_next/src/ssr/io.dart'",
              "import 'package:ngx_next/common.dart' show registerLocaleData;\n"
                  "import 'package:ngx_next/locales/${library.file}' as locale_data;\n"
                  "import 'package:ngx_next/src/ssr/io.dart'")
          .replaceFirst('Future<void> main(List<String> args) async {\n',
              "Future<void> main(List<String> args) async {\n  registerLocaleData(locale_data.${library.data}, '$locale'"
                  "${library.extra == null ? '' : ', locale_data.${library.extra}'});\n");
    }
  }
  File(program).writeAsStringSync(code);
  return program;
}
