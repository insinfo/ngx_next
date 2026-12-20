// Port of angular/packages/common/http/src/xhr.ts and of `XhrFactory`
// (angular/packages/common/src/xhr.ts) / `BrowserXhr` (browser only).
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../../core/di/injector.dart';
import '../../../core/tracing.dart' show TRACING_SERVICE, TracingService;
import '../backend.dart';
import '../body.dart';
import '../body_parser.dart';
import '../errors.dart';
import '../headers.dart';
import '../request.dart';
import '../response.dart';
import '../util.dart';
import 'blob.dart';

/// A wrapper around the `XMLHttpRequest` constructor.
abstract class XhrFactory {
  web.XMLHttpRequest build();
}

/// The default [XhrFactory]: `new XMLHttpRequest()`.
class BrowserXhr implements XhrFactory {
  const BrowserXhr();

  @override
  web.XMLHttpRequest build() => web.XMLHttpRequest();
}

/// Warns about request options that XHR does not support.
void _validateXhrCompatibility(HttpRequest<Object?> req) {
  final unsupported = <(String, Object?, int)>[
    ('keepalive', req.keepalive ? true : null, HttpErrorCode.keepaliveNotSupportedWithXhr),
    ('cache', req.cache, HttpErrorCode.cacheNotSupportedWithXhr),
    ('priority', req.priority, HttpErrorCode.priorityNotSupportedWithXhr),
    ('mode', req.mode, HttpErrorCode.modeNotSupportedWithXhr),
    ('redirect', req.redirect, HttpErrorCode.redirectNotSupportedWithXhr),
    ('credentials', req.credentials, HttpErrorCode.credentialsNotSupportedWithXhr),
    ('integrity', (req.integrity?.isEmpty ?? true) ? null : req.integrity, HttpErrorCode.integrityNotSupportedWithXhr),
    ('referrer', (req.referrer?.isEmpty ?? true) ? null : req.referrer, HttpErrorCode.referrerNotSupportedWithXhr),
    ('referrerPolicy', req.referrerPolicy, HttpErrorCode.referrerPolicyNotSupportedWithXhr),
  ];
  for (final (property, value, errorCode) in unsupported) {
    if (value != null) {
      consoleWarn(formatRuntimeError(
          errorCode,
          'Angular detected that a `HttpClient` request with the `$property` option was sent using XHR, which '
          'does not support it. To use the `$property` option, use the Fetch API by removing `withXhr()` from '
          'the `provideHttpClient()` call.'));
    }
  }
}

/// Uses `XMLHttpRequest` to send requests to a backend server. Supports
/// upload and download progress events. Enabled with `withXhr()`.
class HttpXhrBackend implements HttpBackend {
  HttpXhrBackend([XhrFactory? xhrFactory])
      : _xhrFactory = xhrFactory ?? inject<XhrFactory?>(XhrFactory, optional: true) ?? const BrowserXhr();

  final XhrFactory _xhrFactory;

  final TracingService? _tracing = inject<TracingService?>(TRACING_SERVICE, optional: true);

  @override
  Stream<HttpEvent<Object?>> handle(HttpRequest<Object?> req) {
    // Better error message for HttpClient.jsonp() without JSONP support.
    if (req.method == 'JSONP') {
      throw RuntimeError(
          HttpErrorCode.missingJsonpModule,
          ngDevModeEnabled
              ? 'Cannot make a JSONP request without JSONP support. To fix the problem, either add the '
                  '`withJsonpSupport()` call (if `provideHttpClient()` is used) or import the '
                  '`HttpClientJsonpModule` in the root NgModule.'
              : null);
    }
    if (ngDevModeEnabled) _validateXhrCompatibility(req);

    // Everything happens on subscription.
    return Stream<HttpEvent<Object?>>.multi((controller) => _XhrRequest(_xhrFactory, req, controller, _tracing).start());
  }
}

final class _XhrRequest {
  _XhrRequest(this._factory, this.req, this.controller, this._tracing);

  final XhrFactory _factory;
  final HttpRequest<Object?> req;
  final MultiStreamController<HttpEvent<Object?>> controller;
  final TracingService? _tracing;
  late final web.XMLHttpRequest xhr;
  HttpHeaderResponse? _headerResponse;
  bool _sentHeaders = false;
  bool _cancelled = false;
  Object? _reqBody;
  late final bool _reportUploadProgress = req.reportProgress || req.reportUploadProgress;
  late final bool _reportDownloadProgress = req.reportProgress || req.reportDownloadProgress;

  late final JSFunction _onLoad = _listener((_) => _handleLoad());
  late final JSFunction _onError = _listener(_handleError);
  late final JSFunction _onTimeout = _listener(_handleTimeout);
  late final JSFunction _onDownProgress = _listener((e) => _handleDownProgress(e as web.ProgressEvent));
  late final JSFunction _onUpProgress = _listener((e) => _handleUpProgress(e as web.ProgressEvent));

  /// [handler] as a listener bound to the tracing context of the
  /// subscription (Angular's `maybePropagateTrace`).
  JSFunction _listener(void Function(web.Event event) handler) {
    final traced = _tracing?.propagate<web.Event>(handler) ?? handler;
    return ((web.Event e) => traced(e)).toJS;
  }

  void start() {
    xhr = _factory.build();
    xhr.open(req.method, req.urlWithParams);
    if (req.withCredentials) xhr.withCredentials = true;

    // Add all the requested headers.
    req.headers.forEach((name, values) => xhr.setRequestHeader(name, values.join(',')));
    // Add an Accept header if one isn't present already.
    if (!req.headers.has(acceptHeader)) xhr.setRequestHeader(acceptHeader, acceptHeaderValue);
    // Auto-detect the Content-Type header if one isn't present already.
    if (!req.headers.has(contentTypeHeader)) {
      final detectedType = req.detectContentTypeHeader();
      if (detectedType != null) xhr.setRequestHeader(contentTypeHeader, detectedType);
    }
    final timeout = req.timeout;
    if (timeout != null) xhr.timeout = timeout;

    // JSON is requested as text: an XSSI-prefixed JSON response would make
    // the browser's JSON parsing fail, and responseText would then be
    // inaccessible to strip the prefix.
    final responseType = req.responseType.name;
    xhr.responseType = responseType != 'json' ? responseType : 'text';

    _reqBody = req.serializeBody();

    xhr.addEventListener('load', _onLoad);
    xhr.addEventListener('error', _onError);
    xhr.addEventListener('timeout', timeout != null ? _onTimeout : _onError);
    xhr.addEventListener('abort', _onError);
    if (_reportDownloadProgress) xhr.addEventListener('progress', _onDownProgress);
    // Upload progress depends on whether there is a body to upload.
    if (_reportUploadProgress && _reqBody != null) xhr.upload.addEventListener('progress', _onUpProgress);

    controller.onCancel = _cancel;

    if (needsAsyncConversion(_reqBody)) {
      toJsBody(_reqBody).then((body) {
        if (_cancelled) return;
        _send(body);
      }, onError: (Object e) {
        if (_cancelled) return;
        controller
          ..addErrorSync(HttpErrorResponse(error: e, url: req.urlWithParams))
          ..closeSync();
      });
    } else {
      _send(toJsBodySync(_reqBody));
    }
  }

  void _send(JSAny? body) {
    // Fire the request and notify the stream that it was fired.
    if (body == null) {
      xhr.send();
    } else {
      xhr.send(body);
    }
    controller.addSync(const HttpSentEvent());
  }

  /// Extracts (and memoizes) the [HttpHeaderResponse] from the XHR state.
  HttpHeaderResponse _partialFromXhr() {
    final cached = _headerResponse;
    if (cached != null) return cached;
    final statusText = xhr.statusText.isNotEmpty ? xhr.statusText : 'OK';
    final headers = HttpHeaders.fromRawString(xhr.getAllResponseHeaders());
    final url = xhr.responseURL.isNotEmpty ? xhr.responseURL : req.url;
    return _headerResponse = HttpHeaderResponse(headers: headers, status: xhr.status, statusText: statusText, url: url);
  }

  Object? _readResponse() {
    final response = xhr.response;
    if (response == null) return null;
    switch (req.responseType.name) {
      case 'arraybuffer':
        return (response as JSArrayBuffer).toDart.asUint8List();
      case 'blob':
        return JsHttpBlob(response as web.Blob);
      default:
        return (response as JSString).toDart;
    }
  }

  void _handleLoad() {
    final partial = _partialFromXhr();
    final headers = partial.headers;
    final statusText = partial.statusText;
    final url = partial.url;
    var status = partial.status;

    Object? body;
    if (status != HttpStatusCode.noContent) body = _readResponse();

    // Normalize another potential bug (this one comes from CORS).
    if (status == 0) status = _truthy(body) ? HttpStatusCode.ok : 0;

    var ok = status >= 200 && status < 300;

    // JSON was requested as text: parse it.
    if (identical(req.responseType, HttpResponseType.json) && body is String) {
      final originalBody = body;
      final stripped = body.replaceFirst(xssiPrefix, '');
      try {
        body = stripped.isNotEmpty ? jsonDecode(stripped) : null;
      } on FormatException catch (error) {
        // Not JSON: deliver the original body (with any XSSI prefix). For
        // a 2xx status this is still a parse error.
        body = originalBody;
        if (ok) {
          ok = false;
          body = HttpJsonParseError(error, originalBody);
        }
      }
    }

    _removeListeners();
    if (ok) {
      controller
        ..addSync(HttpResponse<Object?>(body: body, headers: headers, status: status, statusText: statusText, url: url))
        ..closeSync();
    } else {
      controller
        ..addErrorSync(
            HttpErrorResponse(error: body, headers: headers, status: status, statusText: statusText, url: url))
        ..closeSync();
    }
  }

  void _handleError(web.Event error) {
    final url = _partialFromXhr().url;
    _removeListeners();
    controller
      ..addErrorSync(HttpErrorResponse(
        error: error,
        status: xhr.status,
        statusText: xhr.statusText.isNotEmpty ? xhr.statusText : 'Unknown Error',
        url: url,
      ))
      ..closeSync();
  }

  void _handleTimeout(web.Event _) {
    final url = _partialFromXhr().url;
    _removeListeners();
    controller
      ..addErrorSync(HttpErrorResponse(
        error: TimeoutException('Request timed out', Duration(milliseconds: req.timeout!)),
        status: xhr.status,
        statusText: xhr.statusText.isNotEmpty ? xhr.statusText : 'Request timeout',
        url: url,
      ))
      ..closeSync();
  }

  void _handleDownProgress(web.ProgressEvent event) {
    // Send the HttpHeaderResponse event before the first progress event.
    if (!_sentHeaders) {
      controller.addSync(_partialFromXhr());
      _sentHeaders = true;
    }
    String? partialText;
    // For text responses, include the partial response for streaming reads.
    if (identical(req.responseType, HttpResponseType.text)) {
      final text = xhr.responseText;
      if (text.isNotEmpty) partialText = text;
    }
    controller.addSync(HttpDownloadProgressEvent(
      loaded: event.loaded,
      total: event.lengthComputable ? event.total : null,
      partialText: partialText,
    ));
  }

  void _handleUpProgress(web.ProgressEvent event) {
    controller.addSync(HttpUploadProgressEvent(
      loaded: event.loaded,
      total: event.lengthComputable ? event.total : null,
    ));
  }

  void _removeListeners() {
    xhr.removeEventListener('error', _onError);
    xhr.removeEventListener('abort', _onError);
    xhr.removeEventListener('load', _onLoad);
    xhr.removeEventListener('timeout', req.timeout != null ? _onTimeout : _onError);
    if (_reportDownloadProgress) xhr.removeEventListener('progress', _onDownProgress);
    if (_reportUploadProgress && _reqBody != null) xhr.upload.removeEventListener('progress', _onUpProgress);
  }

  void _cancel() {
    _cancelled = true;
    // On cancellation, remove all listeners and abort the in-flight request.
    _removeListeners();
    if (xhr.readyState != 4) xhr.abort();
  }
}

bool _truthy(Object? body) => body != null && !(body is String && body.isEmpty);
