// Port of angular/packages/common/http/src/request.ts.
import 'dart:convert';
import 'dart:typed_data';

import 'body.dart';
import 'context.dart';
import 'errors.dart';
import 'headers.dart';
import 'params.dart';
import 'platform/platform.dart' as platform;
import 'util.dart';

const String contentTypeHeader = 'Content-Type';
const String acceptHeader = 'Accept';
const String textContentType = 'text/plain';
const String jsonContentType = 'application/json';
const String acceptHeaderValue = '$jsonContentType, $textContentType, */*';

const Object _unchanged = _Unchanged();

class _Unchanged {
  const _Unchanged();
}

/// Per-request configuration of the SSR transfer cache (Angular's
/// `HttpTransferCacheRequestOptions = {includeHeaders?: string[]} | boolean`).
///
/// * [disabled] (`false`): never cache this request.
/// * [enabled] (`true`) or `HttpTransferCacheRequestOptions(...)`: cache it
///   (this also opts `POST` requests in), optionally overriding the headers
///   included in the cached response.
final class HttpTransferCacheRequestOptions {
  const HttpTransferCacheRequestOptions({this.includeHeaders}) : enabled = true;

  const HttpTransferCacheRequestOptions._disabled()
      : enabled = false,
        includeHeaders = null;

  /// `transferCache: false`. (`transferCache: true` is
  /// `const HttpTransferCacheRequestOptions()`.)
  static const HttpTransferCacheRequestOptions disabled = HttpTransferCacheRequestOptions._disabled();

  /// Whether the request may use the transfer cache.
  final bool enabled;

  /// Response headers to include in the cached response (request-level
  /// override of the global `includeHeaders`).
  final List<String>? includeHeaders;
}

/// An outgoing HTTP request with an optional typed body.
///
/// Instances should be assumed to be immutable. To modify an [HttpRequest],
/// use [clone].
class HttpRequest<T> {
  /// Creates a request (Angular's `new HttpRequest(method, url, body,
  /// init)`). The URL parameters in [params] are appended to [url] (see
  /// [urlWithParams]).
  HttpRequest(
    String method,
    this.url, {
    this.body,
    HttpHeaders? headers,
    HttpContext? context,
    HttpParams? params,
    this.reportProgress = false,
    this.reportUploadProgress = false,
    this.reportDownloadProgress = false,
    HttpResponseType<Object?>? responseType,
    this.withCredentials = false,
    this.credentials,
    this.keepalive = false,
    this.priority,
    this.cache,
    this.mode,
    this.redirect,
    this.referrer,
    this.integrity,
    this.referrerPolicy,
    this.transferCache,
    this.timeout,
  })  : method = method.toUpperCase(),
        headers = headers ?? HttpHeaders(),
        context = context ?? HttpContext(),
        params = params ?? HttpParams(),
        responseType = responseType ?? HttpResponseType.json,
        urlWithParams = _urlWithParams(url, params) {
    final t = timeout;
    if (t != null && t < 1) {
      throw RuntimeError(
          HttpErrorCode.invalidTimeoutValue, ngDevModeEnabled ? '`timeout` must be a positive integer value' : '');
    }
  }

  /// The request body, or null if one isn't set.
  ///
  /// Bodies are not enforced to be immutable, as they can include a
  /// reference to any user-defined data type. However, interceptors should
  /// take care to preserve idempotence by treating them as such.
  final T? body;

  /// Outgoing headers for this request.
  final HttpHeaders headers;

  /// Shared and mutable context that can be used by interceptors.
  final HttpContext context;

  /// Deprecated (Angular 22): use [reportUploadProgress] and
  /// [reportDownloadProgress].
  final bool reportProgress;

  /// Report upload progress events. The fetch backend rejects such requests;
  /// the XHR backend (`withXhr()`) and the server backend support them.
  final bool reportUploadProgress;

  /// Report download progress events.
  final bool reportDownloadProgress;

  /// Whether this request should be sent with outgoing credentials (cookies).
  final bool withCredentials;

  /// The credentials mode of the request.
  final HttpRequestCredentials? credentials;

  /// With fetch, keep the request alive if the page is unloaded.
  final bool keepalive;

  /// How the request interacts with the browser's HTTP cache.
  final HttpRequestCache? cache;

  /// The relative priority of the request.
  final HttpRequestPriority? priority;

  /// The mode of the request (CORS, same-origin, ...).
  final HttpRequestMode? mode;

  /// How redirects are handled.
  final HttpRequestRedirect? redirect;

  /// The referrer of the request: a same-origin URL, `about:client` or `''`.
  final String? referrer;

  /// Subresource integrity metadata.
  final String? integrity;

  /// The referrer policy of the request.
  final HttpReferrerPolicy? referrerPolicy;

  /// The expected response type of the server.
  final HttpResponseType<Object?> responseType;

  /// The outgoing HTTP method (uppercase).
  final String method;

  /// Outgoing URL parameters.
  final HttpParams params;

  /// The outgoing URL, without parameters.
  final String url;

  /// The outgoing URL with all URL parameters set.
  final String urlWithParams;

  /// The transfer cache option of the request (null: use the global
  /// configuration).
  final HttpTransferCacheRequestOptions? transferCache;

  /// The timeout for the backend HTTP request, in milliseconds.
  final int? timeout;

  static String _urlWithParams(String url, HttpParams? params) {
    if (params == null) return url;
    final encoded = params.toString();
    if (encoded.isEmpty) return url;
    // Strip the fragment before checking for existing query parameters so
    // parameters are inserted before it (otherwise they would only be
    // visible to the frontend, which could bypass security checks).
    var urlWithoutFragment = url;
    var fragment = '';
    final hashIdx = url.indexOf('#');
    if (hashIdx != -1) {
      fragment = url.substring(hashIdx);
      urlWithoutFragment = url.substring(0, hashIdx);
    }
    final qIdx = urlWithoutFragment.indexOf('?');
    final sep = qIdx == -1 ? '?' : (qIdx < urlWithoutFragment.length - 1 ? '&' : '');
    return '$urlWithoutFragment$sep$encoded$fragment';
  }

  /// Transforms the free-form body into a serialized format suitable for
  /// transmission: `String`, bytes (`Uint8List`/`ByteBuffer`/`TypedData`),
  /// [HttpBlob], [HttpFormData] and native platform bodies (DOM `Blob`,
  /// `FormData`, `URLSearchParams`, `ArrayBuffer`) are returned as-is,
  /// [HttpParams] are URL-encoded, maps/lists/booleans and other objects are
  /// JSON-encoded and numbers use their string form.
  Object? serializeBody() {
    final body = this.body;
    if (body == null) return null;
    if (body is String || body is TypedData || body is ByteBuffer || body is HttpBlob || body is HttpFormData) {
      return body;
    }
    if (platform.isNativeBody(body)) return body;
    if (body is HttpParams) return body.toString();
    if (body is num) return jsToString(body);
    return jsonEncode(body);
  }

  /// Examines the body and attempts to infer an appropriate MIME type for
  /// it. Returns null if no such type can be inferred.
  String? detectContentTypeHeader() {
    final body = this.body;
    if (body == null) return null;
    // FormData bodies rely on the platform's content type (with boundary).
    if (body is HttpFormData) return null;
    // Blobs usually have their own content type.
    if (body is HttpBlob) return body.type.isEmpty ? null : body.type;
    // Raw bytes have unknown contents.
    if (body is TypedData || body is ByteBuffer) return null;
    // Strings are assumed to be plain text.
    if (body is String) return textContentType;
    if (body is HttpParams) return 'application/x-www-form-urlencoded;charset=UTF-8';
    if (platform.isNativeBody(body)) return platform.nativeBodyContentType(body);
    // Objects, lists, numbers and booleans are encoded as JSON.
    return jsonContentType;
  }

  /// Copies this request, overriding the given fields.
  ///
  /// [body] may be set to null to remove the body; omit it to keep the
  /// current one. [setHeaders] and [setParams] set individual headers and
  /// parameters on top of [headers]/[params]. The type argument [V] is the
  /// body type of the clone (inferred from the context, e.g. `Object?` when
  /// passed to an interceptor's `next`).
  HttpRequest<V> clone<V>({
    Object? body = _unchanged,
    String? method,
    String? url,
    HttpHeaders? headers,
    HttpContext? context,
    HttpParams? params,
    Map<String, Object>? setHeaders,
    Map<String, Object>? setParams,
    bool? reportProgress,
    bool? reportUploadProgress,
    bool? reportDownloadProgress,
    HttpResponseType<Object?>? responseType,
    bool? withCredentials,
    HttpRequestCredentials? credentials,
    bool? keepalive,
    HttpRequestPriority? priority,
    HttpRequestCache? cache,
    HttpRequestMode? mode,
    HttpRequestRedirect? redirect,
    String? referrer,
    String? integrity,
    HttpReferrerPolicy? referrerPolicy,
    HttpTransferCacheRequestOptions? transferCache,
    int? timeout,
  }) {
    var newHeaders = headers ?? this.headers;
    var newParams = params ?? this.params;
    if (setHeaders != null) {
      setHeaders.forEach((name, value) => newHeaders = newHeaders.set(name, value));
    }
    if (setParams != null) {
      setParams.forEach((param, value) => newParams = newParams.set(param, value));
    }
    final newBody = identical(body, _unchanged) ? this.body : body;
    return HttpRequest<V>(
      method ?? this.method,
      url ?? this.url,
      body: newBody as V?,
      params: newParams,
      headers: newHeaders,
      context: context ?? this.context,
      reportProgress: reportProgress ?? this.reportProgress,
      reportUploadProgress: reportUploadProgress ?? this.reportUploadProgress,
      reportDownloadProgress: reportDownloadProgress ?? this.reportDownloadProgress,
      responseType: responseType ?? this.responseType,
      withCredentials: withCredentials ?? this.withCredentials,
      transferCache: transferCache ?? this.transferCache,
      keepalive: keepalive ?? this.keepalive,
      cache: cache ?? this.cache,
      priority: priority ?? this.priority,
      timeout: timeout ?? this.timeout,
      mode: mode ?? this.mode,
      redirect: redirect ?? this.redirect,
      credentials: credentials ?? this.credentials,
      referrer: referrer ?? this.referrer,
      integrity: integrity ?? this.integrity,
      referrerPolicy: referrerPolicy ?? this.referrerPolicy,
    );
  }

  @override
  String toString() => 'HttpRequest($method $urlWithParams)';
}

/// Bytes of a serialized body, for backends that write bytes (`String`
/// bodies are UTF-8 encoded). Returns null for bodies that need async
/// reading ([HttpBlob], [HttpFormData]) or native platform bodies.
Uint8List? serializedBodyBytes(Object body) {
  if (body is String) return utf8.encode(body);
  return asBytes(body);
}
