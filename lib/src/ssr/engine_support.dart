// The supporting parts of the server engine of @angular/ssr: redirect
// responses (src/utils/redirect.ts), the locales of the requests
// (src/i18n.ts), the hooks (src/hooks.ts), the assets and the manifests
// (src/assets.ts, src/manifest.ts), 22.3.0.
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
import '../common/util/console.dart';
import '../core/view/view.dart' show ngDevModeEnabled;
import 'fetch.dart';
import 'server_application.dart';

// ----- redirect.ts -----

/// The redirect status codes.
const Set<int> validRedirectResponseCodes = {301, 302, 303, 307, 308};

bool isValidRedirectResponseCode(int code) => validRedirectResponseCodes.contains(code);

/// A redirect response to [location], with `Vary: X-Forwarded-Prefix` (the
/// location depends on it).
Response createRedirectResponse(String location, [int? status, Object? headers]) {
  status ??= 302;
  if (ngDevModeEnabled && !isValidRedirectResponseCode(status)) {
    throw ArgumentError('Invalid redirect status code: $status. '
        'Please use one of the following redirect response codes: ${validRedirectResponseCodes.join(', ')}.');
  }
  final responseHeaders = switch (headers) {
    final Headers h => h,
    final Map<String, String> m => Headers(m),
    null => Headers(),
    _ => throw ArgumentError.value(headers, 'headers'),
  };
  if (ngDevModeEnabled && responseHeaders.has('location')) {
    consoleWarn('Location header "${responseHeaders.get('location')}" will be ignored and set to "$location".');
  }
  final vary = <String>{'X-Forwarded-Prefix'};
  for (final v in responseHeaders.get('Vary')?.split(',') ?? const <String>[]) {
    final value = v.trim();
    if (value.isNotEmpty) vary.add(value);
  }
  responseHeaders
    ..set('Vary', vary.join(', '))
    ..set('Location', location);
  return Response(null, ResponseOptions(status: status, headers: responseHeaders));
}

// ----- i18n.ts -----

/// The first segment of the path of [url] after [basePath]: a locale, maybe.
String getPotentialLocaleIdFromUrl(Uri url, String basePath) {
  final pathname = url.path;
  var start = basePath.length;
  if (start < pathname.length && pathname[start] == '/') start++;
  if (start > pathname.length) return '';
  var end = pathname.indexOf('/', start);
  if (end == -1) end = pathname.length;
  return pathname.substring(start, end);
}

List<(String, double)> _parseLanguageHeader(String header) {
  if (header == '*') return const [('*', 1)];
  final parsed = [
    for (final item in header.split(','))
      () {
        final parts = item.split(';');
        final locale = parts[0].trim();
        final q = parts.length > 1 ? parts[1].trim() : null;
        var quality = q != null && q.startsWith('q=') ? double.tryParse(q.substring(2)) : null;
        if (quality == null || quality.isNaN || quality < 0 || quality > 1) quality = 1;
        return (locale, quality);
      }(),
  ];
  // A stable sort, by quality.
  final indexed = parsed.indexed.toList()
    ..sort((a, b) {
      final byQuality = b.$2.$2.compareTo(a.$2.$2);
      return byQuality != 0 ? byQuality : a.$1.compareTo(b.$1);
    });
  // A Map keeps the first of the duplicates (in quality order) at its place,
  // with the value of the last.
  final map = <String, double>{};
  for (final (_, (locale, quality)) in indexed) {
    map[locale] = quality;
  }
  return [for (final e in map.entries) (e.key, e.value)];
}

/// The locale of [supportedLocales] that the `Accept-Language` [header]
/// prefers.
String? getPreferredLocale(String header, List<String> supportedLocales) {
  if (supportedLocales.length < 2) return supportedLocales.firstOrNull;
  final parsed = _parseLanguageHeader(header);
  if (parsed.isEmpty || (parsed.length == 1 && parsed.first.$1 == '*')) return supportedLocales.first;
  final normalizedSupported = <String, String>{for (final l in supportedLocales) l.toLowerCase(): l};
  String? bestMatch;
  final qualityZero = <String>{};
  for (final (locale, quality) in parsed) {
    final normalized = locale.toLowerCase();
    if (quality == 0) {
      qualityZero.add(normalized);
      continue;
    }
    if (normalizedSupported.containsKey(normalized)) return normalizedSupported[normalized];
    if (bestMatch != null) continue;
    final languagePrefix = normalized.split('-').first;
    for (final supported in normalizedSupported.keys) {
      if (supported.startsWith(languagePrefix)) {
        bestMatch = normalizedSupported[supported];
        break;
      }
    }
  }
  if (bestMatch != null) return bestMatch;
  for (final MapEntry(key: normalized, value: locale) in normalizedSupported.entries) {
    if (!qualityZero.contains(normalized)) return locale;
  }
  return null;
}

// ----- hooks.ts -----

/// The context of an `html:transform:pre` hook.
typedef HtmlTransformContext = ({Uri url, String html});

/// Transforms the page before it is rendered.
typedef HtmlTransformHandler = Future<String> Function(HtmlTransformContext context);

/// The hooks of the server application: `html:transform:pre`.
class Hooks {
  final Map<String, List<HtmlTransformHandler>> _store = {};

  /// Runs the hooks [name] on [context]: the transformed page.
  Future<String> run(String name, HtmlTransformContext context) async {
    switch (name) {
      case 'html:transform:pre':
        final hooks = _store[name];
        if (hooks == null) return context.html;
        var html = context.html;
        for (final hook in hooks) {
          html = await hook((url: context.url, html: html));
        }
        return html;
      default:
        throw ArgumentError('Running hook "$name" is not supported.');
    }
  }

  void on(String name, HtmlTransformHandler handler) => (_store[name] ??= []).add(handler);

  bool has(String name) => _store[name]?.isNotEmpty ?? false;
}

// ----- manifest.ts, assets.ts -----

/// A file of the server application (a page).
class ServerAsset {
  const ServerAsset({required this.text, required this.hash, required this.size});

  final Future<String> Function() text;
  final String hash;
  final int size;
}

/// What the build knows of a server application (one per locale).
class AngularAppManifest {
  const AngularAppManifest({
    required this.baseHref,
    required this.assets,
    required this.bootstrap,
    this.criticalCssStylesheets,
    this.nonce,
    this.routes,
    this.locale,
    this.entryPointToBrowserMapping,
  });

  final String baseHref;

  /// The pages: `index.server.html`, `index.csr.html`, the prerendered ones.
  final Map<String, ServerAsset> assets;

  /// The server application.
  final Future<ServerApplication> Function() bootstrap;

  /// The stylesheets of the critical CSS (Angular's `criticalCssPlans`), by
  /// their URL in the browser output.
  final Map<String, String>? criticalCssStylesheets;

  /// The CSP nonce of the critical CSS.
  final String? nonce;

  /// The routes (the serializable route tree); null: extracted when the
  /// first request comes (in development).
  final List<Map<String, Object?>>? routes;
  final String? locale;
  final Map<String, List<String>>? entryPointToBrowserMapping;
}

/// What the engine asks of the server application of a locale: the
/// response to a request (`AngularServerApp`, or the application of a locale
/// rendered in another isolate).
abstract interface class ServerAppHandler {
  /// The response to [request], or null when the application has no route
  /// for it. [requestContext] is the `REQUEST_CONTEXT` of the render.
  Future<Response?> handle(Request request, [Object? requestContext]);
}

/// The server application of a locale.
class EntryPointExports {
  const EntryPointExports({required this.getOrCreateAngularServerApp, required this.destroyAngularServerApp});

  final ServerAppHandler Function({bool allowStaticRouteRender, Hooks? hooks}) getOrCreateAngularServerApp;
  final void Function() destroyAngularServerApp;
}

/// What the build knows of the server applications.
class AngularAppEngineManifest {
  const AngularAppEngineManifest({
    required this.entryPoints,
    required this.basePath,
    required this.supportedLocales,
    this.allowedHosts = const [],
  });

  /// The server application of each locale, by its sub-path.
  final Map<String, Future<EntryPointExports> Function()> entryPoints;
  final String basePath;

  /// The sub-path of each locale.
  final Map<String, String> supportedLocales;
  final List<String> allowedHosts;
}

AngularAppManifest? _angularAppManifest;
AngularAppEngineManifest? _angularAppEngineManifest;

void setAngularAppManifest(AngularAppManifest manifest) => _angularAppManifest = manifest;

AngularAppManifest getAngularAppManifest() =>
    _angularAppManifest ??
    (throw StateError('Angular app manifest is not set. '
        'Please ensure you are using `ngx build` with "outputMode": "server" to build your server application.'));

void setAngularAppEngineManifest(AngularAppEngineManifest manifest) => _angularAppEngineManifest = manifest;

AngularAppEngineManifest getAngularAppEngineManifest() =>
    _angularAppEngineManifest ??
    (throw StateError('Angular app engine manifest is not set. '
        'Please ensure you are using `ngx build` with "outputMode": "server" to build your server application.'));

/// The pages of [manifest].
class ServerAssets {
  const ServerAssets(this.manifest);

  final AngularAppManifest manifest;

  ServerAsset getServerAsset(String path) =>
      manifest.assets[path] ?? (throw StateError("Server asset '$path' does not exist."));

  bool hasServerAsset(String path) => manifest.assets.containsKey(path);

  ServerAsset getIndexServerHtml() => getServerAsset('index.server.html');
}
