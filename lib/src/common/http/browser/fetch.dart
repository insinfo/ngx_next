// Port of angular/packages/common/http/src/fetch.ts (browser only).
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../../../core/di/injector.dart';
import '../backend.dart';
import '../body.dart';
import '../body_parser.dart';
import '../errors.dart';
import '../headers.dart';
import '../request.dart';
import '../response.dart';
import '../util.dart';
import 'blob.dart';

/// Provides a custom `fetch` implementation to [FetchBackend] (e.g. a mock
/// in tests). Angular's `FetchFactory`.
abstract class FetchFactory {
  JSPromise<web.Response> fetch(String url, web.RequestInit init);
}

@JS('fetch')
external JSPromise<web.Response> _globalFetch(JSAny input, web.RequestInit init);

/// Uses `fetch` to send requests to a backend server: the default
/// [HttpBackend] in the browser.
///
/// Does not support upload progress events (requests with
/// `reportUploadProgress` fail); use `withXhr()` for that.
class FetchBackend implements HttpBackend {
  FetchBackend()
      : _fetchFactory = inject<FetchFactory?>(FetchFactory, optional: true),
        _destroyRef = inject<DestroyRef>(DestroyRef),
        _maxResponseSize = inject<int?>(HTTP_FETCH_MAX_RESPONSE_SIZE);

  final FetchFactory? _fetchFactory;
  final DestroyRef _destroyRef;
  final int? _maxResponseSize;

  // Always reference the current global `fetch` (it may be patched by
  // external code after the backend is created).
  JSPromise<web.Response> _fetch(String url, web.RequestInit init) =>
      _fetchFactory?.fetch(url, init) ?? _globalFetch(url.toJS, init);

  @override
  Stream<HttpEvent<Object?>> handle(HttpRequest<Object?> request) {
    return Stream<HttpEvent<Object?>>.multi((controller) {
      // When the injector is destroyed, the subscriber is released without
      // completion (Angular unsubscribes the observer): no event is emitted.
      if (_destroyRef.destroyed) return;

      final aborter = web.AbortController();
      var done = false;
      var released = false;
      var timedOut = false;
      final sink = _Sink(
        next: (event) {
          if (released || _destroyRef.destroyed) return;
          if (event.type == HttpEventType.response) done = true;
          controller.addSync(event);
        },
        error: (Object error) {
          if (released || _destroyRef.destroyed) return;
          done = true;
          controller
            ..addErrorSync(error)
            ..closeSync();
        },
        complete: () {
          if (released || _destroyRef.destroyed) return;
          done = true;
          controller.closeSync();
        },
      );

      Timer? timeout;
      void release() {
        if (released) return;
        released = true;
        timeout?.cancel();
        if (!done) aborter.abort();
      }

      final unregisterOnDestroy = _destroyRef.onDestroy(release);

      _doRequest(request, aborter.signal, sink, () => timedOut).then((_) {}, onError: (Object error) {
        sink.error(HttpErrorResponse(error: error));
      });

      final ms = request.timeout;
      if (ms != null) {
        timeout = Timer(Duration(milliseconds: ms), () {
          if (!aborter.signal.aborted) {
            timedOut = true;
            aborter.abort(web.DOMException('signal timed out', 'TimeoutError'));
          }
        });
      }

      controller.onCancel = () {
        if (!_destroyRef.destroyed) unregisterOnDestroy();
        release();
      };
    });
  }

  Future<void> _doRequest(
      HttpRequest<Object?> request, web.AbortSignal signal, _Sink sink, bool Function() timedOut) async {
    final init = _createRequestInit(request);
    init.body = await toJsBody(request.serializeBody());
    init.signal = signal;
    final web.Response response;
    try {
      final fetchPromise = _fetch(request.urlWithParams, init);
      // Send the `Sent` event before awaiting the response.
      sink.next(const HttpSentEvent());
      response = await fetchPromise.toDart;
    } catch (error) {
      sink.error(HttpErrorResponse(
        error: timedOut() ? TimeoutException('Request timed out', Duration(milliseconds: request.timeout!)) : error,
        status: _jsIntProperty(error, 'status') ?? 0,
        statusText: _jsStringProperty(error, 'statusText'),
        url: request.urlWithParams,
      ));
      return;
    }

    if (_destroyRef.destroyed) {
      await response.body?.cancel().toDart;
      return;
    }

    final headers = _headersFrom(response.headers);
    final statusText = response.statusText;
    final url = response.url.isNotEmpty ? response.url : request.urlWithParams;
    var status = response.status;
    Object? body;

    final reportDownloadProgress = request.reportProgress || request.reportDownloadProgress;
    if (reportDownloadProgress) {
      sink.next(HttpHeaderResponse(headers: headers, status: status, statusText: statusText, url: url));
    }

    final stream = response.body;
    if (stream != null) {
      final contentType = response.headers.get(contentTypeHeader) ?? '';
      final contentLength = response.headers.get('content-length');
      final contentLengthValue = contentLength != null ? int.tryParse(contentLength.trim()) : null;
      final maxResponseSize = _maxResponseSize;
      if (maxResponseSize != null && contentLengthValue != null && contentLengthValue > maxResponseSize) {
        await stream.cancel().toDart;
        throw bodyTooLargeError(maxResponseSize);
      }

      final chunks = BytesBuilder(copy: false);
      final reader = stream.getReader() as web.ReadableStreamDefaultReader;
      var receivedLength = 0;
      web.TextDecoder? decoder;
      String? partialText;
      var canceled = false;

      while (true) {
        // Stop reading if the app is destroyed: release the network
        // resources of the stream.
        if (_destroyRef.destroyed) {
          await reader.cancel().toDart;
          canceled = true;
          break;
        }
        final web.ReadableStreamReadResult result;
        try {
          result = await reader.read().toDart;
        } catch (error) {
          if (timedOut()) {
            throw TimeoutException('Request timed out', Duration(milliseconds: request.timeout!));
          }
          rethrow;
        }
        if (_destroyRef.destroyed) {
          if (!result.done) await reader.cancel().toDart;
          canceled = true;
          break;
        }
        if (result.done) break;
        final chunk = (result.value! as JSUint8Array).toDart;
        chunks.add(chunk);
        receivedLength += chunk.length;

        if (maxResponseSize != null && receivedLength > maxResponseSize) {
          await reader.cancel().toDart;
          throw bodyTooLargeError(maxResponseSize);
        }

        if (reportDownloadProgress) {
          if (identical(request.responseType, HttpResponseType.text)) {
            partialText = (partialText ?? '') +
                (decoder ??= _textDecoder(contentType)).decode(chunk.toJS, web.TextDecodeOptions(stream: true));
          }
          sink.next(HttpDownloadProgressEvent(
            total: contentLengthValue,
            loaded: receivedLength,
            partialText: partialText,
          ));
        }
      }

      // `parseBody` cannot parse partially read chunks.
      if (canceled) return;

      final bytes = chunks.takeBytes();
      try {
        body = _parseBody(request, bytes, contentType, status);
      } catch (error) {
        sink.error(HttpErrorResponse(
          error: error,
          headers: _headersFrom(response.headers),
          status: response.status,
          statusText: response.statusText,
          url: url,
        ));
        return;
      }
    }

    // Same behavior as the XHR backend.
    if (status == 0) status = body != null ? HttpStatusCode.ok : 0;

    // Unsuccessful status codes are delivered on the error channel.
    final ok = status >= 200 && status < 300;
    final redirected = response.redirected;
    final responseType = response.type;
    if (ok) {
      sink.next(HttpResponse<Object?>(
        body: body,
        headers: headers,
        status: status,
        statusText: statusText,
        url: url,
        redirected: redirected,
        responseType: responseType,
      ));
      // The full body has been received and delivered.
      sink.complete();
    } else {
      sink.error(HttpErrorResponse(
        error: body,
        headers: headers,
        status: status,
        statusText: statusText,
        url: url,
        redirected: redirected,
        responseType: responseType,
      ));
    }
  }

  Object? _parseBody(HttpRequest<Object?> request, Uint8List bytes, String contentType, int status) {
    final responseType = request.responseType;
    if (identical(responseType, HttpResponseType.json)) {
      return parseJsonText(web.TextDecoder().decode(bytes.toJS), status);
    } else if (identical(responseType, HttpResponseType.text)) {
      return _textDecoder(contentType).decode(bytes.toJS);
    } else if (identical(responseType, HttpResponseType.blob)) {
      return JsHttpBlob(web.Blob(<JSAny>[bytes.toJS].toJS, web.BlobPropertyBag(type: contentType)));
    }
    return bytes;
  }

  web.RequestInit _createRequestInit(HttpRequest<Object?> req) {
    if (req.reportUploadProgress) {
      throw RuntimeError(
          HttpErrorCode.fetchUploadProgressNotSupported,
          ngDevModeEnabled
              ? 'The FetchBackend does not support upload progress reporting. Please use `withXhr()` on your '
                  '`provideHttpClient()` configuration if you want to report upload progress.'
              : null);
    }
    final init = web.RequestInit(method: req.method);
    final headers = web.Headers();
    // Set all the requested headers.
    req.headers.forEach((name, values) => headers.set(name, values.join(',')));
    // Add an Accept header if one isn't present already.
    if (!req.headers.has(acceptHeader)) headers.set(acceptHeader, acceptHeaderValue);
    // Auto-detect the Content-Type header if one isn't present already.
    if (!req.headers.has(contentTypeHeader)) {
      final detectedType = req.detectContentTypeHeader();
      if (detectedType != null) headers.set(contentTypeHeader, detectedType);
    }
    init.headers = headers;

    var credentials = req.credentials?.value;
    if (req.withCredentials) {
      if (ngDevModeEnabled && req.credentials != null) _warnCredentials(req);
      credentials = 'include';
    }
    if (credentials != null) init.credentials = credentials;
    init.keepalive = req.keepalive;
    final cache = req.cache;
    if (cache != null) init.cache = cache.value;
    final priority = req.priority;
    if (priority != null) init.priority = priority.value;
    final mode = req.mode;
    if (mode != null) init.mode = mode.value;
    final redirect = req.redirect;
    if (redirect != null) init.redirect = redirect.value;
    final referrer = req.referrer;
    if (referrer != null) init.referrer = referrer;
    final integrity = req.integrity;
    if (integrity != null) init.integrity = integrity;
    final referrerPolicy = req.referrerPolicy;
    if (referrerPolicy != null) init.referrerPolicy = referrerPolicy.value;
    return init;
  }
}

void _warnCredentials(HttpRequest<Object?> req) {
  consoleWarn(formatRuntimeError(
      HttpErrorCode.withCredentialsOverridesExplicitCredentials,
      'Angular detected that a `HttpClient` request has both `withCredentials: true` and '
      "`credentials: '${req.credentials!.value}'` options. The `withCredentials` option is overriding the "
      "explicit `credentials` setting to 'include'. Consider removing `withCredentials` and using "
      "`credentials: '${req.credentials!.value}'` directly for clarity."));
}

final class _Sink {
  _Sink({required this.next, required this.error, required this.complete});
  final void Function(HttpEvent<Object?> event) next;
  final void Function(Object error) error;
  final void Function() complete;
}

/// Response headers in fetch's iteration order (lowercase names, combined
/// values).
HttpHeaders _headersFrom(web.Headers headers) {
  final entries = <MapEntry<String, String>>[];
  headers.callMethod<JSAny?>(
    'forEach'.toJS,
    ((JSString value, JSString name) {
      entries.add(MapEntry(name.toDart, value.toDart));
    }).toJS,
  );
  return HttpHeaders.fromEntries(entries);
}

final RegExp _charsetRegex = RegExp(r'''charset=\s*["']?([^;"'\s]+)["']?''', caseSensitive: false);

/// A `TextDecoder` for the charset of the `Content-Type` header, falling
/// back to UTF-8 when absent or unsupported.
web.TextDecoder _textDecoder(String contentType) {
  final match = _charsetRegex.firstMatch(contentType);
  if (match != null) {
    try {
      return web.TextDecoder(match.group(1)!);
    } catch (_) {
      // RangeError for unknown labels: fall back to UTF-8.
    }
  }
  return web.TextDecoder();
}

int? _jsIntProperty(Object error, String name) {
  // ignore: invalid_runtime_check_with_js_interop_types
  if (error is! JSObject) return null;
  final v = error.getProperty<JSAny?>(name.toJS);
  // ignore: invalid_runtime_check_with_js_interop_types
  return v is JSNumber ? v.toDartInt : null;
}

String? _jsStringProperty(Object error, String name) {
  // ignore: invalid_runtime_check_with_js_interop_types
  if (error is! JSObject) return null;
  final v = error.getProperty<JSAny?>(name.toJS);
  // ignore: invalid_runtime_check_with_js_interop_types
  return v is JSString ? v.toDart : null;
}
