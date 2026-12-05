// Port of angular/packages/common/http/src/transfer_cache.ts.
import 'dart:convert';
import 'dart:typed_data';

import '../../core/application_ref.dart' show APP_BOOTSTRAP_LISTENER, ApplicationRef, PLATFORM_ID, isPlatformServer;
import '../../core/di/injector.dart';
import '../../core/transfer_state.dart';
import '../../core/view/view.dart' show ComponentRef;
import 'body.dart';
import 'errors.dart';
import 'headers.dart';
import 'interceptor.dart';
import 'request.dart';
import 'response.dart';
import 'platform/platform.dart' as platform;
import 'sha256.dart';
import 'url.dart';
import 'util.dart';

/// Options to configure how the transfer cache caches requests made via
/// `HttpClient` during server-side rendering.
class HttpTransferCacheOptions {
  const HttpTransferCacheOptions({
    this.filter,
    this.includeHeaders,
    this.includePostRequests = false,
    this.includeRequestsWithAuthHeaders = false,
    this.includeRequestsWithCredentials = false,
    this.includeNonCacheableRequests = false,
  });

  /// Returns whether a request should be included in the cache.
  final bool Function(HttpRequest<Object?> req)? filter;

  /// Response headers to include in cached responses (none by default).
  final List<String>? includeHeaders;

  /// Enables caching of `POST` requests (only `GET`, `QUERY` and `HEAD` are
  /// cached by default), e.g. for GraphQL.
  final bool includePostRequests;

  /// Enables caching of requests with `Authorization`,
  /// `Proxy-Authorization` or `Cookie` headers.
  final bool includeRequestsWithAuthHeaders;

  /// Enables caching of requests sent with `withCredentials` or the fetch
  /// credentials modes `include`/`same-origin`.
  final bool includeRequestsWithCredentials;

  /// Enables caching of requests and responses whose `Cache-Control`
  /// forbids caching (`no-cache`, `no-store`, `private`), responses with a
  /// `Set-Cookie` header, and requests with the `no-cache`/`no-store` fetch
  /// cache modes.
  final bool includeNonCacheableRequests;
}

/// Maps the origins used by the server to the origins used by the client,
/// so cached server requests are recognized on the client:
///
/// ```dart
/// ValueProvider(HTTP_TRANSFER_CACHE_ORIGIN_MAP, {'http://internal:8080': 'https://example.com'})
/// ```
///
/// Must only be provided on the server: providing it in the browser throws.
// ignore: constant_identifier_names
const InjectionToken<Map<String, String>> HTTP_TRANSFER_CACHE_ORIGIN_MAP =
    InjectionToken<Map<String, String>>('HTTP_TRANSFER_CACHE_ORIGIN_MAP');

// Keys within the cached response data structure.
const String _body = 'b';
const String _headers = 'h';
const String _status = 's';
const String _statusText = 'st';
const String _reqUrl = 'u';
const String _responseType = 'rt';

/// The resolved transfer cache configuration (Angular's `CacheOptions`).
final class TransferCacheConfig {
  TransferCacheConfig(this.options, {required this.isServer});

  final HttpTransferCacheOptions options;
  final bool isServer;

  /// Whether cached responses may be used / stored: true until the
  /// application is stable after bootstrap.
  bool isCacheActive = true;

  TransferState? getTransferState(Injector injector) => injector.get<TransferState?>(TransferState, optional: true);
}

/// The transfer cache configuration (provided by [withHttpTransferCache]).
// ignore: constant_identifier_names
const InjectionToken<TransferCacheConfig> CACHE_OPTIONS =
    InjectionToken<TransferCacheConfig>('HTTP_TRANSFER_STATE_CACHE_OPTIONS');

const List<String> _allowedMethods = ['GET', 'HEAD', 'QUERY'];

bool _canUseOrCacheRequest(HttpRequest<Object?> req, TransferCacheConfig config) {
  final options = config.options;
  final requestOptions = req.transferCache;
  final method = req.method;
  if (!config.isCacheActive ||
      (requestOptions != null && !requestOptions.enabled) ||
      // POST requests are allowed either globally or at request level.
      (method == 'POST' && !options.includePostRequests && requestOptions == null) ||
      (method != 'POST' && !_allowedMethods.contains(method)) ||
      // Requests with authentication or cookie headers.
      (!options.includeRequestsWithAuthHeaders && _hasAuthHeaders(req)) ||
      // Requests sent with credentials.
      (!options.includeRequestsWithCredentials && _hasOutgoingCredentials(req)) ||
      // Requests that forbid caching via Cache-Control or the fetch cache mode.
      (!options.includeNonCacheableRequests &&
          (_hasUncacheableCacheControl(req.headers) || _isNonCacheableRequest(req.cache))) ||
      (options.filter != null && !options.filter!(req))) {
    return false;
  }
  return true;
}

List<String>? _getHeadersToInclude(TransferCacheConfig config, HttpTransferCacheRequestOptions? requestOptions) {
  // Request-specific config takes precedence over the global config.
  final requestHeaders = requestOptions?.includeHeaders;
  return requestHeaders ?? config.options.includeHeaders;
}

/// Retrieves the cached response for [req], or null.
///
/// [originMap] maps origins (not needed when [storeKey] is given);
/// [skipUseCacheChecks] skips the eligibility checks (when they were already
/// performed).
HttpResponse<Object?>? retrieveStateFromCache(
  HttpRequest<Object?> req,
  TransferCacheConfig config,
  TransferState transferState,
  Map<String, String>? originMap, {
  StateKey<Map<String, Object?>>? storeKey,
  bool skipUseCacheChecks = false,
}) {
  if (!skipUseCacheChecks && !_canUseOrCacheRequest(req, config)) return null;

  if (!config.isServer && originMap != null) {
    throw RuntimeError(
        HttpErrorCode.httpOriginMapUsedInClient,
        ngDevModeEnabled
            ? 'Angular detected that the `HTTP_TRANSFER_CACHE_ORIGIN_MAP` token is configured and present in the '
                'client side code. Please ensure that this token is only provided in the server code of the '
                'application.'
            : null);
  }

  storeKey ??=
      makeCacheKey(req, config.isServer && originMap != null ? _mapRequestOriginUrl(req.url, originMap) : req.url);

  final response = transferState.get<Object?>(StateKey<Object?>(storeKey.key), null);
  if (response is! Map) return null;

  final undecodedBody = response[_body];
  final responseType = response[_responseType];
  Object? body = undecodedBody;
  switch (responseType) {
    case 'arraybuffer':
      body = _fromBase64(undecodedBody! as String);
    case 'blob':
      body = platform.createPlatformBlob(_fromBase64(undecodedBody! as String), '');
  }

  final rawHeaders = response[_headers];
  final headerMap = <String, Object>{
    if (rawHeaders is Map)
      for (final e in rawHeaders.entries) e.key as String: [for (final v in e.value as List) v as String],
  };
  final url = response[_reqUrl] as String?;
  HttpHeaders headers;
  if (ngDevModeEnabled) {
    // Warn when a header that was not transferred is read.
    headers = _MissingHeadersDetection(req.url, headerMap, _getHeadersToInclude(config, req.transferCache) ?? const []);
  } else {
    headers = HttpHeaders(headerMap);
  }

  return HttpResponse<Object?>(
    body: body,
    headers: headers,
    status: (response[_status] as num?)?.toInt(),
    statusText: response[_statusText] as String?,
    url: url,
  );
}

/// The transfer cache interceptor: serves requests from [TransferState]
/// while the application is not yet stable, and stores responses in it on
/// the server.
Stream<HttpEvent<Object?>> transferCacheInterceptorFn(HttpRequest<Object?> req, HttpHandlerFn next) {
  final config = inject<TransferCacheConfig>(CACHE_OPTIONS);
  if (!_canUseOrCacheRequest(req, config)) return next(req);

  final transferState = inject<TransferState>(TransferState);
  final originMap = inject<Map<String, String>?>(HTTP_TRANSFER_CACHE_ORIGIN_MAP, optional: true);
  final requestUrl = config.isServer && originMap != null ? _mapRequestOriginUrl(req.url, originMap) : req.url;
  final storeKey = makeCacheKey(req, requestUrl);

  final cachedResponse =
      retrieveStateFromCache(req, config, transferState, null, storeKey: storeKey, skipUseCacheChecks: true);
  if (cachedResponse != null) return Stream<HttpEvent<Object?>>.value(cachedResponse);

  final events = next(req);
  if (!config.isServer) return events;

  // Not in the cache: make the request and cache the response (server).
  return events.map((event) {
    if (event is HttpResponse<Object?>) {
      final headers = event.headers;
      // Only cache responses that are not non-cacheable.
      if (!config.options.includeNonCacheableRequests &&
          (_hasUncacheableCacheControl(headers) || headers.has('set-cookie'))) {
        return event;
      }
      final responseType = req.responseType;
      final Object? body;
      if (identical(responseType, HttpResponseType.arrayBuffer) || identical(responseType, HttpResponseType.blob)) {
        final bytes = _syncBytes(event.body);
        if (bytes == null) {
          if (ngDevModeEnabled && event.body != null) {
            consoleWarn('Angular detected a `${responseType.name}` response for `${req.url}` whose bytes cannot be '
                'read synchronously; it is not stored in the HTTP transfer cache.');
          }
          if (event.body != null) return event;
        }
        body = bytes == null ? null : base64Encode(bytes);
      } else {
        body = event.body;
      }
      transferState.set<Map<String, Object?>>(storeKey, {
        _body: body,
        _headers: _getFilteredHeaders(headers, _getHeadersToInclude(config, req.transferCache)),
        _status: event.status,
        _statusText: event.statusText,
        _reqUrl: requestUrl,
        _responseType: responseType.name,
      });
    }
    return event;
  });
}

Uint8List? _syncBytes(Object? body) {
  if (body is Uint8List) return body;
  if (body is BytesHttpBlob) return body.data;
  return null;
}

/// Whether the request has authentication or cookie headers.
bool _hasAuthHeaders(HttpRequest<Object?> req) {
  final headers = req.headers;
  return headers.has('authorization') || headers.has('proxy-authorization') || headers.has('cookie');
}

const Set<String> _uncacheableCacheControlDirectives = {'no-store', 'private', 'no-cache'};

bool _hasUncacheableCacheControl(HttpHeaders headers) {
  final values = headers.getAll('cache-control');
  if (values == null) return false;
  return values.any((cacheControl) => cacheControl.split(',').any((directive) {
        final name = directive.split('=').first.trim().toLowerCase();
        return _uncacheableCacheControlDirectives.contains(name);
      }));
}

bool _isNonCacheableRequest(HttpRequestCache? cache) =>
    cache == HttpRequestCache.noCache || cache == HttpRequestCache.noStore;

bool _hasOutgoingCredentials(HttpRequest<Object?> req) =>
    req.withCredentials ||
    req.credentials == HttpRequestCredentials.include ||
    req.credentials == HttpRequestCredentials.sameOrigin;

Map<String, List<String>> _getFilteredHeaders(HttpHeaders headers, List<String>? includeHeaders) {
  if (includeHeaders == null) return const {};
  final map = <String, List<String>>{};
  for (final key in includeHeaders) {
    final values = headers.getAll(key);
    if (values != null) map[key] = values;
  }
  return map;
}

final String _fieldSeparator = String.fromCharCode(0);

/// The [TransferState] key of a request: the SHA-256 hash of its method,
/// response type, URL, string body and sorted parameters.
StateKey<Map<String, Object?>> makeCacheKey(HttpRequest<Object?> request, String mappedRequestUrl) {
  final encodedParams = sortAndSerializeFormUrlEncoded(request.params.toString());
  final serialized = request.serializeBody();
  String serializedBody;
  if (serialized is String) {
    serializedBody = serialized;
  } else {
    final searchParams = serialized == null ? null : platform.nativeUrlSearchParamsString(serialized);
    serializedBody = searchParams != null ? sortAndSerializeFormUrlEncoded(searchParams) : '';
  }
  // NUL cannot occur in a valid URL or in encoded params, so field
  // boundaries cannot be forged by field content (unlike a `|` separator).
  final key = [request.method, request.responseType.name, mappedRequestUrl, serializedBody, encodedParams]
      .join(_fieldSeparator);
  return makeStateKey<Map<String, Object?>>(generateHash(key));
}

Uint8List _fromBase64(String value) => base64Decode(value);

/// Returns the providers enabling the HTTP transfer cache.
///
/// During server-side rendering the responses of requests made via
/// `HttpClient` are stored in [TransferState]; in the browser, the first
/// requests (until the application is stable) are served from it, avoiding
/// duplicate requests. Add it to the providers of both the server and the
/// browser application (Angular enables it through
/// `provideClientHydration()`).
List<Object> withHttpTransferCache([HttpTransferCacheOptions cacheOptions = const HttpTransferCacheOptions()]) {
  return [
    FactoryProvider(
      CACHE_OPTIONS,
      () => TransferCacheConfig(cacheOptions,
          isServer: isPlatformServer(inject<String?>(PLATFORM_ID, optional: true) ?? 'browser')),
    ),
    const ValueProvider(HTTP_ROOT_INTERCEPTOR_FNS, transferCacheInterceptorFn, multi: true),
    FactoryProvider(
      APP_BOOTSTRAP_LISTENER,
      () {
        final appRef = inject<ApplicationRef>(ApplicationRef);
        final cacheState = inject<TransferCacheConfig>(CACHE_OPTIONS);
        return (ComponentRef<Object?> _) {
          appRef.whenStable().then((_) => cacheState.isCacheActive = false);
        };
      },
      multi: true,
    ),
  ];
}

/// Headers that warn (once per header and method) when a header that was
/// not transferred by the cache is read (Angular's Proxy-based
/// `appendMissingHeadersDetection`).
final class _MissingHeadersDetection extends HttpHeaders {
  _MissingHeadersDetection(this._url, Map<String, Object> headers, this._headersToInclude) : super(headers);

  final String _url;
  final List<String> _headersToInclude;
  final Set<String> _warningProduced = <String>{};

  void _check(String method, String headerName) {
    final key = '$method:$headerName'.toLowerCase();
    if (!_headersToInclude.contains(headerName) && _warningProduced.add(key)) {
      final truncatedUrl = _truncateMiddle(_url);
      consoleWarn(formatRuntimeError(
          HttpErrorCode.headersAlteredByTransferCache,
          'Angular detected that the `$headerName` header is accessed, but the value of the header was not '
          'transferred from the server to the client by the HttpTransferCache. To include the value of the '
          '`$headerName` header for the `$truncatedUrl` request, use the `includeHeaders` list. The '
          '`includeHeaders` can be defined either on a request level by adding the `transferCache` parameter, '
          'or on an application level by adding the `httpCacheTransfer.includeHeaders` argument to the '
          '`provideClientHydration()` call. '));
    }
  }

  @override
  String? get(String name) {
    _check('get', name);
    return super.get(name);
  }

  @override
  bool has(String name) {
    _check('has', name);
    return super.has(name);
  }

  @override
  List<String>? getAll(String name) {
    _check('getAll', name);
    return super.getAll(name);
  }
}

String _truncateMiddle(String s, [int maxLength = 100]) {
  if (s.length <= maxLength) return s;
  if (maxLength == 1) return '${s.substring(0, 1)}...';
  final halfLimit = (maxLength / 2).round();
  return '${s.substring(0, halfLimit)}...${s.substring(s.length - halfLimit)}';
}

String _mapRequestOriginUrl(String url, Map<String, String> originMap) {
  final String origin;
  try {
    origin = urlOrigin(parseWhatwgUrl(url));
  } on FormatException {
    // Relative URLs have the opaque `resolve://` origin.
    return url;
  }
  final mappedOrigin = originMap[origin];
  if (mappedOrigin == null) return url;
  if (ngDevModeEnabled) _verifyMappedOrigin(mappedOrigin);
  return url.replaceFirst(origin, mappedOrigin);
}

void _verifyMappedOrigin(String url) {
  Uri parsed;
  try {
    parsed = parseWhatwgUrl(url);
  } on FormatException {
    parsed = Uri.parse(url);
  }
  final path = parsed.path.isEmpty ? '/' : parsed.path;
  if (path != '/') {
    throw RuntimeError(
        HttpErrorCode.httpOriginMapContainsPath,
        'Angular detected a URL with a path segment in the value provided for the '
        '`HTTP_TRANSFER_CACHE_ORIGIN_MAP` token: $url. The map should only contain origins '
        'without any other segments.');
  }
}
