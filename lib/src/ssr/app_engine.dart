// Port of the server engine of @angular/ssr
// (angular-cli/packages/angular/ssr/src/app-engine.ts, 22.3.0): validates the
// requests (`allowedHosts`, `trustProxyHeaders`), finds the server
// application of their locale and lets it answer.
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
import '../common/util/console.dart';
import 'app.dart';
import 'engine_support.dart';
import 'fetch.dart';
import 'url.dart';
import 'validation.dart';

/// The options of an [AngularAppEngine].
class AngularAppEngineOptions {
  const AngularAppEngineOptions({this.allowedHosts, this.trustProxyHeaders});

  /// The hostnames a request may name (in its URL and its `Host`,
  /// `X-Forwarded-Host` and `Forwarded` headers): names, `*.<domain>`, or
  /// `*` (any: only behind a proxy that validates them). The manifest adds
  /// those of the build.
  final List<String>? allowedHosts;

  /// The proxy headers (`Forwarded`, `X-Forwarded-*`) that are trusted: true
  /// for all, or their names. The others are removed from the requests.
  final Object? trustProxyHeaders;
}

/// Answers the requests of the server applications of the build (Angular's
/// `AngularAppEngine`).
class AngularAppEngine {
  AngularAppEngine([AngularAppEngineOptions? options])
      : _trustProxyHeaders = normalizeTrustProxyHeaders(options?.trustProxyHeaders) {
    _allowedHosts = _getAllowedHosts(options);
  }

  /// Whether the routes of `RenderMode.prerender` are rendered (Angular's
  /// `ɵallowStaticRouteRender`, for the build and the development server).
  static bool allowStaticRouteRender = false;

  /// Whether the hosts of the requests are not checked (Angular's
  /// `ɵdisableAllowedHostsCheck`, for the development server).
  static bool disableAllowedHostsCheck = false;

  /// The hooks of the server applications (Angular's `ɵhooks`).
  static Hooks hooks = Hooks();

  final AngularAppEngineManifest _manifest = getAngularAppEngineManifest();
  late final Set<String> _allowedHosts;
  late final List<String> _supportedLocales = _manifest.supportedLocales.keys.toList();
  final Set<String> _trustProxyHeaders;
  final Map<String, Future<EntryPointExports>> _entryPointsCache = {};

  Set<String> _getAllowedHosts(AngularAppEngineOptions? options) {
    final hosts = {...?options?.allowedHosts, ..._manifest.allowedHosts};
    if (hosts.contains('*')) {
      consoleWarn('Allowing all hosts via "*" is a security risk. This configuration should only be used when '
          'validation for "Host" and "X-Forwarded-Host" headers is performed in another layer, such as a load balancer '
          'or reverse proxy. For more information see: '
          'https://angular.dev/best-practices/security#preventing-server-side-request-forgery-ssrf');
    }
    return hosts;
  }

  /// The response to [request], or null when no application answers it.
  /// A request with a host that is not allowed, or with invalid proxy
  /// headers, is answered with a 400.
  Future<Response?> handle(Request request, [Object? requestContext]) async {
    final secured = sanitizeRequestHeaders(request, _trustProxyHeaders);
    try {
      validateRequest(secured, _allowedHosts, disableAllowedHostsCheck);
    } on FormatException catch (error) {
      return _handleValidationError(secured.url, error.message);
    }
    final serverApp = await _getAngularServerAppForRequest(secured);
    if (serverApp != null) return serverApp.handle(secured, requestContext);
    if (_supportedLocales.length > 1) return _redirectBasedOnAcceptLanguage(secured);
    return null;
  }

  Response? _redirectBasedOnAcceptLanguage(Request request) {
    final pathname = request.url.path;
    if (pathname != _manifest.basePath) return null;
    final header = request.headers.get('Accept-Language');
    final preferred = getPreferredLocale(header == null || header.isEmpty ? '*' : header, _supportedLocales);
    if (preferred == null) return null;
    final subPath = _manifest.supportedLocales[preferred];
    if (subPath == null) return null;
    final prefix = getFirstHeaderValue(request.headers.get('X-Forwarded-Prefix')) ?? '';
    return createRedirectResponse(joinUrlParts([prefix, pathname, subPath]), 302, {'Vary': 'Accept-Language'});
  }

  Future<ServerAppHandler?> _getAngularServerAppForRequest(Request request) async {
    final entryPoint = _getEntryPointExportsForUrl(request.url);
    if (entryPoint == null) return null;
    final exports = await entryPoint;
    return exports.getOrCreateAngularServerApp(allowStaticRouteRender: allowStaticRouteRender, hooks: hooks);
  }

  Future<EntryPointExports>? _getEntryPointExports(String potentialLocale) {
    if (_entryPointsCache[potentialLocale] case final cached?) return cached;
    final entryPoint = _manifest.entryPoints[potentialLocale];
    if (entryPoint == null) return null;
    return _entryPointsCache[potentialLocale] = entryPoint();
  }

  Future<EntryPointExports>? _getEntryPointExportsForUrl(Uri url) {
    if (_supportedLocales.length == 1) return _getEntryPointExports(_manifest.supportedLocales[_supportedLocales.first]!);
    final potentialLocale = getPotentialLocaleIdFromUrl(url, _manifest.basePath);
    return _getEntryPointExports(potentialLocale) ?? _getEntryPointExports('');
  }

  Response _handleValidationError(Uri url, String message) {
    consoleError('ERROR: Bad Request ("$url").\n$message\n\n'
        'For more information, see https://angular.dev/best-practices/security#preventing-server-side-request-forgery-ssrf');
    return Response(message,
        ResponseOptions(status: 400, statusText: 'Bad Request', headers: Headers({'Content-Type': 'text/plain'})));
  }
}

/// The [EntryPointExports] of the server application of the current
/// manifest (what the generated entry point of a locale exports).
EntryPointExports angularServerAppEntryPoint() => EntryPointExports(
      getOrCreateAngularServerApp: ({bool allowStaticRouteRender = false, Hooks? hooks}) => getOrCreateAngularServerApp(
          AngularServerAppOptions(allowStaticRouteRender: allowStaticRouteRender, hooks: hooks)),
      destroyAngularServerApp: destroyAngularServerApp,
    );
