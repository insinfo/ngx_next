// Port of angular/packages/common/http/src/client.ts.
//
// Every verb method has the same options; keep them uniform when changing
// them.
//
// Angular's `HttpClient` methods are overloaded on `observe`
// ('body' | 'response' | 'events') and `responseType` ('json' | 'text' |
// 'arraybuffer' | 'blob'). Dart has no overloads or union return types, so:
//
// * `observe` selects the method: `get` (body), `getResponse`
//   (`HttpResponse<T>`), `getEvents` (`HttpEvent<T>`), and likewise for
//   every verb and for the generic `request`.
// * `responseType` is an [HttpResponseType] constant whose type argument
//   types the result: omitted means JSON cast to `T`;
//   `HttpResponseType.text` gives `String`, `.arrayBuffer` gives
//   `Uint8List`, `.blob` gives [HttpBlob]. Mismatches are compile errors:
//   `get<User>(url, responseType: HttpResponseType.text)` does not compile.
import 'dart:async';
import 'dart:typed_data';

import 'backend.dart';
import 'body.dart';
import 'context.dart';
import 'errors.dart';
import 'headers.dart';
import 'params.dart';
import 'request.dart';
import 'response.dart';
import 'util.dart';

/// Performs HTTP requests.
///
/// Every method returns a cold stream: nothing happens until it is listened
/// to; each listen sends the request through the interceptors and the
/// backend again (like re-subscribing to Angular's cold observable, e.g. for
/// retries), and cancelling the subscription aborts the request.
///
/// ```dart
/// final http = inject<HttpClient>(HttpClient);
/// final user = await http.get<Map<String, Object?>>('/api/user/1').single;
/// http.post<Hero>('/api/heroes', hero.toJson()).listen(...);
/// final text = await http.get('/readme', responseType: HttpResponseType.text).single;
/// http.getEvents('/big', reportDownloadProgress: true).listen((e) { ... });
/// ```
///
/// JSON bodies are decoded with `jsonDecode` and cast to `T`: use
/// `Map<String, dynamic>`, `List<dynamic>`, `Object?` or a primitive type
/// and map to models with `.map(Model.fromJson)`. Use a nullable `T` when the
/// server may return an empty body (e.g. 204 No Content).
class HttpClient {
  HttpClient(this._handler);

  final HttpHandler _handler;

  /// Sends a prebuilt [HttpRequest] and returns the raw event stream
  /// (Angular's `request(req)` overload).
  Stream<HttpEvent<Object?>> send(HttpRequest<Object?> req) => deferStream(() => _handler.handle(req));

  HttpRequest<Object?> _build(
    String method,
    String url,
    Object? body,
    HttpResponseType<Object?>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress,
    bool reportUploadProgress,
    bool reportDownloadProgress,
    bool withCredentials,
    HttpRequestCredentials? credentials,
    bool keepalive,
    HttpRequestPriority? priority,
    HttpRequestCache? cache,
    HttpRequestMode? mode,
    HttpRequestRedirect? redirect,
    String? referrer,
    String? integrity,
    HttpReferrerPolicy? referrerPolicy,
    HttpTransferCacheRequestOptions? transferCache,
    int? timeout,
  ) {
    return HttpRequest<Object?>(
      method,
      url,
      body: body,
      headers: headers ?? HttpHeaders(),
      context: context,
      params: params,
      reportProgress: reportProgress,
      reportUploadProgress: reportUploadProgress,
      reportDownloadProgress: reportDownloadProgress,
      // By default, JSON is assumed to be returned for all calls.
      responseType: responseType ?? HttpResponseType.json,
      withCredentials: withCredentials,
      transferCache: transferCache,
      keepalive: keepalive,
      priority: priority,
      cache: cache,
      mode: mode,
      redirect: redirect,
      credentials: credentials,
      referrer: referrer,
      referrerPolicy: referrerPolicy,
      integrity: integrity,
      timeout: timeout,
    );
  }

  /// observe: 'events'.
  Stream<HttpEvent<T>> _events<T>(HttpRequest<Object?> req) {
    return Stream<HttpEvent<T>>.multi((controller) {
      final Stream<HttpEvent<Object?>> source;
      try {
        source = _handler.handle(req);
      } catch (e, st) {
        controller
          ..addErrorSync(e, st)
          ..closeSync();
        return;
      }
      final sub = source.listen(
        (event) {
          if (event is HttpResponse<Object?>) {
            final HttpResponse<T> typed;
            try {
              typed = event.retype<T>();
            } catch (e, st) {
              controller.addErrorSync(e, st);
              return;
            }
            controller.addSync(typed);
          } else {
            // Every other event type is an `HttpEvent<Never>`.
            controller.addSync(event as HttpEvent<T>);
          }
        },
        onError: controller.addErrorSync,
        onDone: controller.closeSync,
      );
      controller
        ..onPause = sub.pause
        ..onResume = sub.resume
        ..onCancel = sub.cancel;
    });
  }

  /// observe: 'response' (`map` = false) or 'body' (`map` = true).
  Stream<R> _responses<R>(HttpRequest<Object?> req, R Function(HttpResponse<Object?> res) map) {
    return Stream<R>.multi((controller) {
      final Stream<HttpEvent<Object?>> source;
      try {
        source = _handler.handle(req);
      } catch (e, st) {
        controller
          ..addErrorSync(e, st)
          ..closeSync();
        return;
      }
      final sub = source.listen(
        (event) {
          if (event is! HttpResponse<Object?>) return;
          final R value;
          try {
            value = map(event);
          } catch (e, st) {
            controller.addErrorSync(e, st);
            return;
          }
          controller.addSync(value);
        },
        onError: controller.addErrorSync,
        onDone: controller.closeSync,
      );
      controller
        ..onPause = sub.pause
        ..onResume = sub.resume
        ..onCancel = sub.cancel;
    });
  }

  Stream<T> _body<T>(HttpRequest<Object?> req) {
    // A misbehaving interceptor might transform the body into a different
    // format than the requested responseType: validate it.
    final responseType = req.responseType;
    if (identical(responseType, HttpResponseType.arrayBuffer)) {
      return _responses<T>(req, (res) {
        final body = res.body;
        if (body != null && body is! Uint8List) {
          throw RuntimeError(
              HttpErrorCode.responseIsNotAnArrayBuffer, ngDevModeEnabled ? 'Response is not an ArrayBuffer.' : null);
        }
        return body as T;
      });
    } else if (identical(responseType, HttpResponseType.blob)) {
      return _responses<T>(req, (res) {
        final body = res.body;
        if (body != null && body is! HttpBlob) {
          throw RuntimeError(HttpErrorCode.responseIsNotABlob, ngDevModeEnabled ? 'Response is not a Blob.' : null);
        }
        return body as T;
      });
    } else if (identical(responseType, HttpResponseType.text)) {
      return _responses<T>(req, (res) {
        final body = res.body;
        if (body != null && body is! String) {
          throw RuntimeError(HttpErrorCode.responseIsNotAString, ngDevModeEnabled ? 'Response is not a string.' : null);
        }
        return body as T;
      });
    }
    // No validation needed for JSON responses, as they can be of any type.
    return _responses<T>(req, (res) => res.body as T);
  }

  Stream<HttpResponse<T>> _response<T>(HttpRequest<Object?> req) => _responses<HttpResponse<T>>(req, _retype<T>);

  static HttpResponse<T> _retype<T>(HttpResponse<Object?> res) => res.retype<T>();

  /// Constructs a `JSONP` request for the given URL and name of the callback
  /// parameter. Requires `withJsonpSupport()`.
  ///
  /// Deprecated in Angular 22.1: JSONP can cause XSS vulnerabilities. Use
  /// standard HTTP requests instead.
  Stream<T> jsonp<T>(String url, String callbackParam) {
    return _body<T>(HttpRequest<Object?>(
      'JSONP',
      url,
      params: HttpParams().append(callbackParam, 'JSONP_CALLBACK'),
      responseType: HttpResponseType.json,
    ));
  }

  /// Sends a request with an arbitrary [method] and emits the response body (as `T`).
  /// (Angular's `request(method, url, options)` with `observe: 'body'`.)
  Stream<T> request<T>(
    String method,
    String url, {
    Object? body,
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _body<T>(_build(
        method,
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Sends a request with an arbitrary [method] and emits the full [HttpResponse].
  /// (Angular's `request(method, url, options)` with `observe: 'response'`.)
  Stream<HttpResponse<T>> requestResponse<T>(
    String method,
    String url, {
    Object? body,
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _response<T>(_build(
        method,
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Sends a request with an arbitrary [method] and emits every [HttpEvent] (progress events need `reportProgress`/`reportDownloadProgress`/`reportUploadProgress`).
  /// (Angular's `request(method, url, options)` with `observe: 'events'`.)
  Stream<HttpEvent<T>> requestEvents<T>(
    String method,
    String url, {
    Object? body,
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _events<T>(_build(
        method,
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `GET` request that emits the response body (as `T`).
  Stream<T> get<T>(
    String url, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _body<T>(_build(
        'GET',
        url,
        null,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `GET` request that emits the full [HttpResponse].
  Stream<HttpResponse<T>> getResponse<T>(
    String url, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _response<T>(_build(
        'GET',
        url,
        null,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `GET` request that emits every [HttpEvent] (progress events need `reportProgress`/`reportDownloadProgress`/`reportUploadProgress`).
  Stream<HttpEvent<T>> getEvents<T>(
    String url, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _events<T>(_build(
        'GET',
        url,
        null,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `HEAD` request that emits the response body (as `T`).
  Stream<T> head<T>(
    String url, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _body<T>(_build(
        'HEAD',
        url,
        null,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `HEAD` request that emits the full [HttpResponse].
  Stream<HttpResponse<T>> headResponse<T>(
    String url, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _response<T>(_build(
        'HEAD',
        url,
        null,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `HEAD` request that emits every [HttpEvent] (progress events need `reportProgress`/`reportDownloadProgress`/`reportUploadProgress`).
  Stream<HttpEvent<T>> headEvents<T>(
    String url, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _events<T>(_build(
        'HEAD',
        url,
        null,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `OPTIONS` request that emits the response body (as `T`).
  Stream<T> options<T>(
    String url, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _body<T>(_build(
        'OPTIONS',
        url,
        null,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `OPTIONS` request that emits the full [HttpResponse].
  Stream<HttpResponse<T>> optionsResponse<T>(
    String url, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _response<T>(_build(
        'OPTIONS',
        url,
        null,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `OPTIONS` request that emits every [HttpEvent] (progress events need `reportProgress`/`reportDownloadProgress`/`reportUploadProgress`).
  Stream<HttpEvent<T>> optionsEvents<T>(
    String url, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _events<T>(_build(
        'OPTIONS',
        url,
        null,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `DELETE` request that emits the response body (as `T`).
  Stream<T> delete<T>(
    String url, {
    Object? body,
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _body<T>(_build(
        'DELETE',
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `DELETE` request that emits the full [HttpResponse].
  Stream<HttpResponse<T>> deleteResponse<T>(
    String url, {
    Object? body,
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _response<T>(_build(
        'DELETE',
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `DELETE` request that emits every [HttpEvent] (progress events need `reportProgress`/`reportDownloadProgress`/`reportUploadProgress`).
  Stream<HttpEvent<T>> deleteEvents<T>(
    String url, {
    Object? body,
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _events<T>(_build(
        'DELETE',
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `POST` request that emits the response body (as `T`).
  Stream<T> post<T>(
    String url,
    Object? body, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _body<T>(_build(
        'POST',
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `POST` request that emits the full [HttpResponse].
  Stream<HttpResponse<T>> postResponse<T>(
    String url,
    Object? body, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _response<T>(_build(
        'POST',
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `POST` request that emits every [HttpEvent] (progress events need `reportProgress`/`reportDownloadProgress`/`reportUploadProgress`).
  Stream<HttpEvent<T>> postEvents<T>(
    String url,
    Object? body, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _events<T>(_build(
        'POST',
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `PUT` request that emits the response body (as `T`).
  Stream<T> put<T>(
    String url,
    Object? body, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _body<T>(_build(
        'PUT',
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `PUT` request that emits the full [HttpResponse].
  Stream<HttpResponse<T>> putResponse<T>(
    String url,
    Object? body, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _response<T>(_build(
        'PUT',
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `PUT` request that emits every [HttpEvent] (progress events need `reportProgress`/`reportDownloadProgress`/`reportUploadProgress`).
  Stream<HttpEvent<T>> putEvents<T>(
    String url,
    Object? body, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _events<T>(_build(
        'PUT',
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `PATCH` request that emits the response body (as `T`).
  Stream<T> patch<T>(
    String url,
    Object? body, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _body<T>(_build(
        'PATCH',
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `PATCH` request that emits the full [HttpResponse].
  Stream<HttpResponse<T>> patchResponse<T>(
    String url,
    Object? body, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _response<T>(_build(
        'PATCH',
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `PATCH` request that emits every [HttpEvent] (progress events need `reportProgress`/`reportDownloadProgress`/`reportUploadProgress`).
  Stream<HttpEvent<T>> patchEvents<T>(
    String url,
    Object? body, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _events<T>(_build(
        'PATCH',
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `QUERY` request that emits the response body (as `T`).
  Stream<T> query<T>(
    String url,
    Object? body, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _body<T>(_build(
        'QUERY',
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `QUERY` request that emits the full [HttpResponse].
  Stream<HttpResponse<T>> queryResponse<T>(
    String url,
    Object? body, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _response<T>(_build(
        'QUERY',
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }

  /// Constructs a `QUERY` request that emits every [HttpEvent] (progress events need `reportProgress`/`reportDownloadProgress`/`reportUploadProgress`).
  Stream<HttpEvent<T>> queryEvents<T>(
    String url,
    Object? body, {
    HttpResponseType<T>? responseType,
    HttpHeaders? headers,
    HttpParams? params,
    HttpContext? context,
    bool reportProgress = false,
    bool reportUploadProgress = false,
    bool reportDownloadProgress = false,
    bool withCredentials = false,
    HttpRequestCredentials? credentials,
    bool keepalive = false,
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
    return _events<T>(_build(
        'QUERY',
        url,
        body,
        responseType,
        headers,
        params,
        context,
        reportProgress,
        reportUploadProgress,
        reportDownloadProgress,
        withCredentials,
        credentials,
        keepalive,
        priority,
        cache,
        mode,
        redirect,
        referrer,
        integrity,
        referrerPolicy,
        transferCache,
        timeout));
  }
}
