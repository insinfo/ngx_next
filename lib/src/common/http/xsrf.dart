// Port of angular/packages/common/http/src/xsrf.ts.
import '../../core/application_ref.dart' show PLATFORM_ID, isPlatformServer;
import '../../core/di/injector.dart';
import '../../core/render/dom_adapter.dart';
import '../util/root_injectables.dart';
import 'backend.dart';
import 'interceptor.dart';
import 'request.dart';
import 'response.dart';
import 'url.dart';

/// Whether the XSRF interceptor is enabled (disabled by
/// `withNoXsrfProtection()`).
// ignore: constant_identifier_names
const InjectionToken<bool> XSRF_ENABLED = InjectionToken<bool>('XSRF_ENABLED', factory: _true);

bool _true() => true;

// ignore: constant_identifier_names
const String XSRF_DEFAULT_COOKIE_NAME = 'XSRF-TOKEN';

/// Name of the cookie holding the XSRF token.
// ignore: constant_identifier_names
const InjectionToken<String> XSRF_COOKIE_NAME = InjectionToken<String>('XSRF_COOKIE_NAME', factory: _defaultCookieName);

String _defaultCookieName() => XSRF_DEFAULT_COOKIE_NAME;

// ignore: constant_identifier_names
const String XSRF_DEFAULT_HEADER_NAME = 'X-XSRF-TOKEN';

/// Name of the request header carrying the XSRF token.
// ignore: constant_identifier_names
const InjectionToken<String> XSRF_HEADER_NAME = InjectionToken<String>('XSRF_HEADER_NAME', factory: _defaultHeaderName);

String _defaultHeaderName() => XSRF_DEFAULT_HEADER_NAME;

/// Retrieves the current XSRF token to use with the next outgoing request.
///
/// Provided in root by [HttpXsrfCookieExtractor]; provide another
/// implementation to customize it.
abstract class HttpXsrfTokenExtractor {
  /// Gets the XSRF token to use with an outgoing request. Called for every
  /// request, so the token may change between requests.
  String? getToken();
}

/// [HttpXsrfTokenExtractor] which retrieves the token from a cookie (through
/// the platform `DomAdapter.getCookie`). Always null on the server.
class HttpXsrfCookieExtractor implements HttpXsrfTokenExtractor {
  HttpXsrfCookieExtractor()
      : _cookieName = inject<String>(XSRF_COOKIE_NAME),
        _dom = inject<DomAdapter?>(DomAdapter, optional: true),
        _isServer = isPlatformServer(inject<String?>(PLATFORM_ID, optional: true) ?? 'browser');

  final String _cookieName;
  final DomAdapter? _dom;
  final bool _isServer;

  /// Number of cookie reads (for testing).
  int parseCount = 0;

  @override
  String? getToken() {
    if (_isServer) return null;
    final dom = _dom;
    if (dom == null) return null;
    // TODO(http): Angular parses `document.cookie` with `parseCookieValue`
    // (tolerant percent-decoding, DQUOTE stripping) and re-parses only when
    // the cookie string changed. `DomAdapter.getCookie` (core) should follow
    // `parseCookieValue`, and expose the raw cookie string so the parse can
    // be cached; until then every call reads the cookie.
    parseCount++;
    return dom.getCookie(_cookieName);
  }
}

final InjectableDef<HttpXsrfCookieExtractor> _cookieExtractorDef =
    InjectableDef<HttpXsrfCookieExtractor>(token: HttpXsrfCookieExtractor, factory: HttpXsrfCookieExtractor.new);

final InjectableDef<HttpXsrfTokenExtractor> _tokenExtractorDef = InjectableDef<HttpXsrfTokenExtractor>(
  token: HttpXsrfTokenExtractor,
  factory: () => injectProvidedInRoot<HttpXsrfCookieExtractor>(_cookieExtractorDef),
);

/// Injects the [HttpXsrfTokenExtractor] (`providedIn: 'root'`, defaulting
/// to [HttpXsrfCookieExtractor]).
HttpXsrfTokenExtractor injectXsrfTokenExtractor() => injectProvidedInRoot<HttpXsrfTokenExtractor>(_tokenExtractorDef);

/// The functional XSRF interceptor: adds the XSRF token header to mutating
/// requests sent to the same origin as the current page.
Stream<HttpEvent<Object?>> xsrfInterceptorFn(HttpRequest<Object?> req, HttpHandlerFn next) {
  // Skip non-mutating requests: they generally don't require a token.
  if (!inject<bool>(XSRF_ENABLED) || req.method == 'GET' || req.method == 'HEAD' || req.method == 'QUERY') {
    return next(req);
  }

  try {
    final locationHref = inject<String? Function()>(HTTP_LOCATION_HREF)();
    if (locationHref == null) return next(req);
    final locationOrigin = urlOrigin(parseWhatwgUrl(locationHref));
    if (locationOrigin == 'null') return next(req);
    // Resolving against the origin normalizes `//host` and similar URLs for
    // a consistent same-origin comparison.
    final requestOrigin = urlOrigin(parseWhatwgUrl(req.url, Uri.parse(locationOrigin)));
    if (locationOrigin != requestOrigin) return next(req);
  } on FormatException {
    // Invalid URLs are handled gracefully.
    return next(req);
  }

  final token = injectXsrfTokenExtractor().getToken();
  final headerName = inject<String>(XSRF_HEADER_NAME);

  // Don't overwrite an existing header of the same name.
  var request = req;
  if (token != null && !req.headers.has(headerName)) {
    request = req.clone(headers: req.headers.set(headerName, token));
  }
  return next(request);
}

/// Class-based interceptor adding the XSRF token (Angular's
/// `HttpXsrfInterceptor`, used by the deprecated `HttpClientXsrfModule`).
class HttpXsrfInterceptor implements HttpInterceptor {
  HttpXsrfInterceptor() : _injector = inject<EnvironmentInjector>(EnvironmentInjector);

  final EnvironmentInjector _injector;

  @override
  Stream<HttpEvent<Object?>> intercept(HttpRequest<Object?> initialRequest, HttpHandler next) {
    return _injector.runInContext(() => xsrfInterceptorFn(initialRequest, next.handle));
  }
}
