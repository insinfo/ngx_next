// Port of angular/packages/platform-server/src/http.ts
// (relativeUrlsTransformerInterceptorFn, SERVER_HTTP_PROVIDERS) and url.ts
// (resolveUrl).
import '../../../core/di/injector.dart';
import '../../../core/render/dom_adapter.dart';
import '../../../platform/server/render.dart' show INITIAL_URL;
import '../errors.dart';
import '../interceptor.dart';
import '../request.dart';
import '../response.dart';
import '../url.dart';
import '../util.dart';

/// Matches a URL scheme.
final RegExp _urlSchemaRegexp = RegExp(r'^(?:[a-zA-Z][a-zA-Z0-9+\-.]*:)');

/// Matches `http:` or `https:`.
final RegExp _httpOrHttpsProtocolRegexp = RegExp(r'^https?:', caseSensitive: false);

/// Matches an HTTP(S) URL without an authority (no `//` or `\\`), which
/// WHATWG resolves relative to a base of the same scheme.
final RegExp _httpOrHttpsNoAuthorityRegexp = RegExp(r'^https?:(?![/\\]{2})', caseSensitive: false);

/// Resolves [urlStr] against [origin] (Angular platform-server's
/// `resolveUrl`), rejecting protocol-relative URLs unless
/// [allowProtocolRelative] and suspicious origin changes.
Uri resolveUrl(String? urlStr, Uri origin, {bool allowProtocolRelative = false, bool allowOriginChange = true}) {
  if (urlStr == null || urlStr.isEmpty) return origin;

  // Fast path: a valid, standard absolute URL. URLs without an authority
  // (`http:/path`, `http:path`) must be resolved against the origin.
  Uri? resolved;
  if (!_httpOrHttpsNoAuthorityRegexp.hasMatch(urlStr)) {
    try {
      resolved = parseWhatwgUrl(urlStr);
    } on FormatException {
      resolved = null;
    }
  }
  if (resolved != null) {
    if (_isDisallowedProtocolRelative(resolved, allowProtocolRelative)) _throwProtocolRelativeUrlError(urlStr);
    if (!_isSafeOriginChange(resolved, origin, urlStr, allowOriginChange)) _throwSuspiciousUrlError(urlStr);
    return resolved;
  }

  // Malformed absolute URLs (e.g. a double port) fail to parse even against
  // a base.
  try {
    parseWhatwgUrl(urlStr, Uri.parse('http://fake'));
  } on FormatException {
    throw RuntimeError(HttpErrorCode.invalidUrl, ngDevModeEnabled ? 'Invalid URL: $urlStr' : urlStr);
  }

  // A legitimate protocol-relative URL.
  if (urlStr.startsWith('//')) {
    if (!allowProtocolRelative) _throwProtocolRelativeUrlError(urlStr);
    return parseWhatwgUrl(urlStr, origin);
  }

  resolved = parseWhatwgUrl(urlStr, origin);
  if (_isDisallowedProtocolRelative(resolved, allowProtocolRelative)) _throwProtocolRelativeUrlError(urlStr);
  if (!_isSafeOriginChange(resolved, origin, urlStr, allowOriginChange)) _throwSuspiciousUrlError(urlStr);
  return resolved;
}

bool _isDisallowedProtocolRelative(Uri resolved, bool allowProtocolRelative) =>
    !allowProtocolRelative && resolved.path.startsWith('//');

Never _throwProtocolRelativeUrlError(String urlStr) => throw RuntimeError(HttpErrorCode.protocolRelativeUrlNotAllowed,
    ngDevModeEnabled ? 'Protocol relative URLs are not allowed in this context. URL: $urlStr' : urlStr);

Never _throwSuspiciousUrlError(String urlStr) => throw RuntimeError(
    HttpErrorCode.suspiciousUrlChangeOrigin,
    ngDevModeEnabled
        ? 'URL $urlStr changed origin unexpectedly. This is suspicious and may indicate a security bypass attempt.'
        : urlStr);

bool _isSafeOriginChange(Uri resolved, Uri origin, String urlStr, bool allowOriginChange) {
  if (urlOrigin(origin) == urlOrigin(resolved)) return true;
  if (!allowOriginChange) return false;
  return _httpOrHttpsProtocolRegexp.hasMatch(urlStr) && !_httpOrHttpsNoAuthorityRegexp.hasMatch(urlStr);
}

/// The URL being rendered, resolved like Angular's server document location
/// (`resolveUrl(config.url, 'http://localhost')`): relative URLs are
/// resolved against `http://localhost`.
Uri? _renderLocation() {
  final url = inject<String?>(INITIAL_URL, optional: true);
  if (url == null) return null;
  try {
    return resolveUrl(url, Uri.parse('http://localhost/'));
  } on Object {
    return null;
  }
}

/// Resolves relative request URLs against the URL being rendered (and the
/// document's `<base href>`), so that `http.get('/api/x')` works during
/// server-side rendering as it does in the browser.
Stream<HttpEvent<Object?>> relativeUrlsTransformerInterceptorFn(HttpRequest<Object?> request, HttpHandlerFn next) {
  // URLs with a scheme (and an authority for http(s)) are left unchanged.
  if (_urlSchemaRegexp.hasMatch(request.url) && !_httpOrHttpsNoAuthorityRegexp.hasMatch(request.url)) {
    return next(request);
  }
  final location = _renderLocation();
  if (location == null || !location.scheme.startsWith('http')) return next(request);

  final urlPrefix = Uri.parse(urlOrigin(location));
  final baseHref = inject<DomAdapter?>(DomAdapter, optional: true)?.getBaseHref() ?? location.toString();
  final baseUrl = parseWhatwgUrl(baseHref, urlPrefix);
  final parsedUrl = resolveUrl(request.url, baseUrl, allowProtocolRelative: true);
  return next(request.clone(url: parsedUrl.toString()));
}

/// The HTTP providers of the server platform (Angular's
/// `SERVER_HTTP_PROVIDERS`): resolves relative request URLs against the
/// rendered URL and exposes it to the XSRF same-origin check.
///
/// Add them to the providers of `renderApplication` (after the
/// application's own providers).
///
/// TODO(http): `bootstrapServerApplication` (lib/src/platform/server) should
/// include these providers itself, as Angular's platform-server does.
EnvironmentProviders serverHttpProviders() {
  return EnvironmentProviders([
    const ValueProvider(HTTP_ROOT_INTERCEPTOR_FNS, relativeUrlsTransformerInterceptorFn, multi: true),
    FactoryProvider(HTTP_LOCATION_HREF, () {
      final href = _renderLocation()?.toString();
      return () => href;
    }),
  ]);
}
