// The server-side HttpBackend: `dart:io`'s HttpClient. It plays the role of
// Angular's `FetchBackend` on Node.js (fetch.ts), with the same event,
// status and body parsing semantics, and additionally reports upload
// progress.
import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

import '../../../core/di/injector.dart';
import '../backend.dart';
import '../body.dart';
import '../body_parser.dart';
import '../headers.dart';
import '../request.dart';
import '../response.dart';
import '../url.dart';
import 'integrity.dart';

/// The `dart:io` client used by [IoHttpBackend]. By default one client is
/// shared by every application of the isolate, so concurrent server renders
/// reuse keep-alive connections (`dart:io`'s client keeps no cookies or
/// credentials, so sharing it does not leak state between requests).
// ignore: constant_identifier_names
const InjectionToken<io.HttpClient> IO_HTTP_CLIENT =
    InjectionToken<io.HttpClient>('IO_HTTP_CLIENT', factory: _sharedClient);

io.HttpClient? _shared;

io.HttpClient _sharedClient() => _shared ??= io.HttpClient()..idleTimeout = const Duration(seconds: 5);

/// Closes the shared `dart:io` client (e.g. at the end of a static site
/// generation run, so idle keep-alive sockets do not delay the exit).
void closeSharedIoHttpClient({bool force = false}) {
  _shared?.close(force: force);
  _shared = null;
}

/// Size of the chunks written when reporting upload progress.
const int _uploadChunkSize = 64 * 1024;

/// Sends requests with `dart:io`: the default [HttpBackend] on the server
/// (selected by `provideHttpClient()` on the VM).
///
/// URLs must be absolute; during server rendering, `serverHttpProviders()`
/// resolves relative URLs against the URL being rendered, as Angular's
/// platform-server does.
///
/// Fetch options that only make sense in a browser (`credentials`, `mode`,
/// `cache`, `priority`, `keepalive`, `referrer`, `referrerPolicy`) are
/// ignored, like Node's fetch does. `redirect` and `integrity` are honored.
class IoHttpBackend implements HttpBackend {
  IoHttpBackend()
      : _client = inject<io.HttpClient>(IO_HTTP_CLIENT),
        _destroyRef = inject<DestroyRef>(DestroyRef),
        _maxResponseSize = inject<int?>(HTTP_FETCH_MAX_RESPONSE_SIZE);

  final io.HttpClient _client;
  final DestroyRef _destroyRef;
  final int? _maxResponseSize;

  @override
  Stream<HttpEvent<Object?>> handle(HttpRequest<Object?> request) {
    return Stream<HttpEvent<Object?>>.multi((controller) {
      // The subscriber is released without completion when the injector is
      // destroyed (Angular unsubscribes the observer).
      if (_destroyRef.destroyed) return;
      _IoRequest(this, request, controller).start();
    });
  }
}

final class _IoRequest {
  _IoRequest(this._backend, this.req, this.controller);

  final IoHttpBackend _backend;
  final HttpRequest<Object?> req;
  final MultiStreamController<HttpEvent<Object?>> controller;

  io.HttpClientRequest? _ioRequest;
  StreamSubscription<List<int>>? _bodySubscription;
  Timer? _timeout;
  bool _released = false;
  bool _done = false;
  bool _timedOut = false;
  void Function()? _unregisterOnDestroy;

  bool get _inactive => _released || _backend._destroyRef.destroyed;

  void start() {
    _unregisterOnDestroy = _backend._destroyRef.onDestroy(_release);
    controller.onCancel = () {
      final unregister = _unregisterOnDestroy;
      if (unregister != null && !_backend._destroyRef.destroyed) unregister();
      _release();
    };
    final ms = req.timeout;
    if (ms != null) {
      _timeout = Timer(Duration(milliseconds: ms), () {
        if (_done || _released) return;
        _timedOut = true;
        _abortTransport(TimeoutException('Request timed out', Duration(milliseconds: ms)));
        _error(HttpErrorResponse(
          error: TimeoutException('Request timed out', Duration(milliseconds: ms)),
          status: 0,
          url: req.urlWithParams,
        ));
      });
    }
    _doRequest().then((_) {}, onError: (Object error) {
      if (_timedOut) return;
      _error(HttpErrorResponse(error: error));
    });
  }

  void _next(HttpEvent<Object?> event) {
    if (_inactive || _done) return;
    controller.addSync(event);
  }

  void _error(HttpErrorResponse error) {
    if (_inactive || _done) return;
    _done = true;
    _timeout?.cancel();
    controller
      ..addErrorSync(error)
      ..closeSync();
  }

  void _complete(HttpResponse<Object?> response) {
    if (_inactive || _done) return;
    _done = true;
    _timeout?.cancel();
    controller
      ..addSync(response)
      ..closeSync();
  }

  /// Unsubscription or injector destruction: abort the request.
  void _release() {
    if (_released) return;
    _released = true;
    _timeout?.cancel();
    if (!_done) _abortTransport(null);
  }

  void _abortTransport(Object? reason) {
    _ioRequest?.abort(reason);
    _bodySubscription?.cancel();
  }

  Future<void> _doRequest() async {
    final Uri uri;
    final List<int>? bodyBytes;
    String? multipartContentType;
    try {
      uri = parseWhatwgUrl(req.urlWithParams);
      if (uri.scheme != 'http' && uri.scheme != 'https') {
        throw FormatException('Unsupported URL scheme', req.urlWithParams);
      }
      final body = req.serializeBody();
      if (body == null) {
        bodyBytes = null;
      } else if (body is HttpFormData) {
        final boundary = generateMultipartBoundary();
        multipartContentType = 'multipart/form-data; boundary=$boundary';
        bodyBytes = await encodeMultipart(body, boundary);
      } else if (body is HttpBlob) {
        bodyBytes = await body.bytes();
      } else {
        bodyBytes = serializedBodyBytes(body) ?? (throw ArgumentError.value(body, 'body', 'Unsupported request body'));
      }
    } catch (error) {
      // Like fetch rejecting with a TypeError for invalid requests.
      _error(HttpErrorResponse(error: error, status: 0, url: req.urlWithParams));
      return;
    }
    if (_inactive) return;

    final io.HttpClientResponse response;
    try {
      final opening = _backend._client.openUrl(req.method, uri);
      // Send the `Sent` event before awaiting the response.
      _next(const HttpSentEvent());
      final ioRequest = _ioRequest = await opening;
      if (_inactive) {
        ioRequest.abort();
        return;
      }
      _configure(ioRequest, bodyBytes, multipartContentType);
      if (bodyBytes != null) {
        if (req.reportProgress || req.reportUploadProgress) {
          await _writeWithProgress(ioRequest, bodyBytes);
        } else {
          ioRequest.add(bodyBytes);
        }
      }
      response = await ioRequest.close();
    } catch (error) {
      if (_timedOut || _inactive) return;
      _error(HttpErrorResponse(error: error, status: 0, url: req.urlWithParams));
      return;
    }
    if (_inactive) {
      _discard(response);
      return;
    }

    if (req.redirect == HttpRequestRedirect.error && response.isRedirect) {
      _discard(response);
      _error(HttpErrorResponse(
        error: io.RedirectException('Unexpected redirect (redirect mode is "error")', response.redirects),
        status: 0,
        url: req.urlWithParams,
      ));
      return;
    }

    final headers = _headersFrom(response.headers);
    final statusText = response.reasonPhrase;
    final url = _finalUrl(uri, response);
    final status = response.statusCode;
    final reportDownloadProgress = req.reportProgress || req.reportDownloadProgress;
    final integrity = IntegrityMetadata.parse(req.integrity);
    void reportHeaders() =>
        _next(HttpHeaderResponse(headers: headers, status: status, statusText: statusText, url: url));
    if (reportDownloadProgress && integrity == null) reportHeaders();

    final contentType = response.headers.value(io.HttpHeaders.contentTypeHeader) ?? '';
    final contentLength = response.contentLength >= 0 ? response.contentLength : null;
    final maxResponseSize = _backend._maxResponseSize;
    if (maxResponseSize != null && contentLength != null && contentLength > maxResponseSize) {
      _discard(response);
      throw bodyTooLargeError(maxResponseSize);
    }

    final bytes = await _readBody(response, contentType, contentLength, reportDownloadProgress && integrity == null);
    if (bytes == null) return;
    if (integrity != null) {
      // As in fetch, there is no response before the whole body is verified,
      // and one that does not match is a network error.
      if (!integrity.matches(bytes)) {
        _error(HttpErrorResponse(error: IntegrityException(req.urlWithParams), status: 0, url: req.urlWithParams));
        return;
      }
      if (reportDownloadProgress) {
        reportHeaders();
        if (bytes.isNotEmpty) {
          _next(HttpDownloadProgressEvent(
            loaded: bytes.length,
            total: contentLength,
            partialText: identical(req.responseType, HttpResponseType.text)
                ? encodingForContentType(contentType).decode(bytes)
                : null,
          ));
        }
      }
    }

    Object? body;
    if (bytes.isNotEmpty) {
      try {
        body = parseBodyBytes(req, bytes, contentType, status);
      } catch (error) {
        _error(HttpErrorResponse(error: error, headers: headers, status: status, statusText: statusText, url: url));
        return;
      }
    }

    final redirected = response.redirects.isNotEmpty;
    if (status >= 200 && status < 300) {
      _complete(HttpResponse<Object?>(
        body: body,
        headers: headers,
        status: status,
        statusText: statusText,
        url: url,
        redirected: redirected,
        responseType: 'basic',
      ));
    } else {
      _error(HttpErrorResponse(
        error: body,
        headers: headers,
        status: status,
        statusText: statusText,
        url: url,
        redirected: redirected,
        responseType: 'basic',
      ));
    }
  }

  void _configure(io.HttpClientRequest ioRequest, List<int>? body, String? multipartContentType) {
    final redirect = req.redirect ?? HttpRequestRedirect.follow;
    ioRequest.followRedirects = redirect == HttpRequestRedirect.follow;
    // Fetch's redirect limit.
    ioRequest.maxRedirects = 20;
    final headers = ioRequest.headers;
    req.headers.forEach((name, values) => headers.set(name, values.join(',')));
    if (!req.headers.has(acceptHeader)) headers.set(acceptHeader, acceptHeaderValue);
    if (!req.headers.has(contentTypeHeader)) {
      final detectedType = multipartContentType ?? req.detectContentTypeHeader();
      if (detectedType != null) headers.set(contentTypeHeader, detectedType);
    }
    if (body != null) ioRequest.contentLength = body.length;
  }

  Future<void> _writeWithProgress(io.HttpClientRequest ioRequest, List<int> bytes) async {
    final total = bytes.length;
    var loaded = 0;
    final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    while (loaded < total) {
      if (_inactive) return;
      final end = loaded + _uploadChunkSize < total ? loaded + _uploadChunkSize : total;
      ioRequest.add(Uint8List.sublistView(data, loaded, end));
      await ioRequest.flush();
      loaded = end;
      _next(HttpUploadProgressEvent(loaded: loaded, total: total));
    }
  }

  /// Buffers the body, emitting download progress events. Returns null when
  /// the request was released or failed.
  Future<Uint8List?> _readBody(
      io.HttpClientResponse response, String contentType, int? contentLength, bool reportProgress) {
    final completer = Completer<Uint8List?>();
    final chunks = BytesBuilder(copy: false);
    var received = 0;
    final maxResponseSize = _backend._maxResponseSize;
    final isText = identical(req.responseType, HttpResponseType.text);
    StringBuffer? partialText;
    Sink<List<int>>? decoder;
    if (reportProgress && isText) {
      partialText = StringBuffer();
      decoder = encodingForContentType(contentType)
          .decoder
          .startChunkedConversion(StringConversionSink.fromStringSink(partialText));
    }

    _bodySubscription = response.listen(
      (chunk) {
        if (_inactive) {
          _bodySubscription?.cancel();
          if (!completer.isCompleted) completer.complete(null);
          return;
        }
        chunks.add(chunk);
        received += chunk.length;
        if (maxResponseSize != null && received > maxResponseSize) {
          _bodySubscription?.cancel();
          if (!completer.isCompleted) completer.completeError(bodyTooLargeError(maxResponseSize));
          return;
        }
        if (reportProgress) {
          decoder?.add(chunk);
          _next(HttpDownloadProgressEvent(
            loaded: received,
            total: contentLength,
            partialText: partialText?.toString(),
          ));
        }
      },
      onError: (Object error) {
        if (!completer.isCompleted) {
          if (_timedOut || _inactive) {
            completer.complete(null);
          } else {
            completer.completeError(error);
          }
        }
      },
      onDone: () {
        if (!completer.isCompleted) completer.complete(_inactive ? null : chunks.takeBytes());
      },
      cancelOnError: true,
    );
    return completer.future;
  }
}

/// Stops reading [response]; cancelling the subscription closes the
/// connection.
void _discard(io.HttpClientResponse response) {
  unawaited(response.listen(null, onError: (Object _) {}).cancel());
}

/// Response headers like fetch's `Headers`: lowercase names, repeated
/// values combined with `, ` except `set-cookie`.
HttpHeaders _headersFrom(io.HttpHeaders headers) {
  final entries = <MapEntry<String, String>>[];
  headers.forEach((name, values) {
    if (name == 'set-cookie') {
      for (final v in values) {
        entries.add(MapEntry(name, v));
      }
    } else {
      entries.add(MapEntry(name, values.join(', ')));
    }
  });
  return HttpHeaders.fromEntries(entries);
}

String _finalUrl(Uri uri, io.HttpClientResponse response) {
  var url = uri;
  for (final r in response.redirects) {
    url = url.resolveUri(r.location);
  }
  return url.toString();
}
