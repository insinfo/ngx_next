// Port of angular/packages/common/http/testing/src/request.ts.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../body.dart';
import '../headers.dart';
import '../platform/platform.dart' as platform;
import '../request.dart';
import '../response.dart';

/// A mock request made by the application under test, that can be answered
/// with [flush], [error] or [event].
///
/// Events are delivered synchronously, like Angular's `TestRequest`.
class TestRequest {
  TestRequest(this.request, this._controller);

  /// The request that was made.
  final HttpRequest<Object?> request;
  final MultiStreamController<HttpEvent<Object?>> _controller;
  bool _cancelled = false;

  /// Whether the request was cancelled (its subscription was cancelled)
  /// after it was sent.
  bool get cancelled => _cancelled;

  /// Marks the request as cancelled (used by the testing backend).
  void markCancelled() => _cancelled = true;

  /// Resolves the request by returning a [body] plus additional HTTP
  /// information (such as response headers).
  ///
  /// The [body] is converted to the request's response type: JSON values
  /// (maps, lists, strings, numbers, booleans) for `json`, a `String` for
  /// `text` (other JSON values are encoded), a `Uint8List`/`ByteBuffer` for
  /// `arrayBuffer`, an `HttpBlob` (or bytes) for `blob`.
  ///
  /// A `null` body with no [status] responds `204 No Content`; a status
  /// outside of 2xx produces an [HttpErrorResponse] whose `error` is the
  /// body.
  void flush(Object? body, {HttpHeaders? headers, int? status, String? statusText}) {
    if (_cancelled) throw StateError('Cannot flush a cancelled request.');
    final url = request.urlWithParams;
    final responseHeaders = headers ?? HttpHeaders();
    final converted = _maybeConvertBody(request.responseType, body);
    var resolvedStatus = status ?? HttpStatusCode.ok;
    var resolvedStatusText = statusText;
    if (status == null) {
      if (converted == null) {
        resolvedStatus = HttpStatusCode.noContent;
        resolvedStatusText = _orDefault(resolvedStatusText, 'No Content');
      } else {
        resolvedStatusText = _orDefault(resolvedStatusText, 'OK');
      }
    }
    if (resolvedStatusText == null) {
      throw StateError('statusText is required when setting a custom status.');
    }
    if (resolvedStatus >= 200 && resolvedStatus < 300) {
      _controller
        ..addSync(HttpResponse<Object?>(
          body: converted,
          headers: responseHeaders,
          status: resolvedStatus,
          statusText: resolvedStatusText,
          url: url,
        ))
        ..closeSync();
    } else {
      _controller
        ..addErrorSync(HttpErrorResponse(
          error: converted,
          headers: responseHeaders,
          status: resolvedStatus,
          statusText: resolvedStatusText,
          url: url,
        ))
        ..closeSync();
    }
  }

  /// Resolves the request by returning an error (Angular passes a
  /// `ProgressEvent`/`ErrorEvent`; any object is accepted here, e.g. a
  /// `SocketException` or a `TimeoutException`).
  void error(Object error, {HttpHeaders? headers, int? status, String? statusText}) {
    if (_cancelled) throw StateError('Cannot return an error for a cancelled request.');
    _controller
      ..addErrorSync(HttpErrorResponse(
        error: error,
        headers: headers ?? HttpHeaders(),
        status: status ?? 0,
        statusText: statusText ?? '',
        url: request.urlWithParams,
      ))
      ..closeSync();
  }

  /// Delivers an arbitrary [HttpEvent] (such as a progress event) on the
  /// response stream for this request.
  void event(HttpEvent<Object?> event) {
    if (_cancelled) throw StateError('Cannot send events to a cancelled request.');
    _controller.addSync(event);
  }
}

// `statusText ||= ...`: an empty status text is replaced too.
String _orDefault(String? value, String fallback) => value == null || value.isEmpty ? fallback : value;

Object? _maybeConvertBody(HttpResponseType<Object?> responseType, Object? body) {
  if (body == null) return null;
  switch (responseType.name) {
    case 'arraybuffer':
      return _toArrayBufferBody(body);
    case 'blob':
      return _toBlob(body);
    case 'json':
      return _toJsonBody(body);
    case 'text':
      return _toTextBody(body);
    default:
      throw StateError('Unsupported responseType: ${responseType.name}');
  }
}

Uint8List _toArrayBufferBody(Object body) {
  if (body is Uint8List) return body;
  if (body is ByteBuffer) return body.asUint8List();
  throw StateError('Automatic conversion to ArrayBuffer is not supported for response type.');
}

HttpBlob _toBlob(Object body) {
  if (body is HttpBlob) return body;
  if (body is Uint8List) return platform.createPlatformBlob(body, '');
  if (body is ByteBuffer) return platform.createPlatformBlob(body.asUint8List(), '');
  throw StateError('Automatic conversion to Blob is not supported for response type.');
}

Object _toJsonBody(Object body, [String format = 'JSON']) {
  if (body is Uint8List || body is ByteBuffer) {
    throw StateError('Automatic conversion to $format is not supported for ArrayBuffers.');
  }
  if (body is HttpBlob) throw StateError('Automatic conversion to $format is not supported for Blobs.');
  if (body is String || body is num || body is bool || body is Map || body is List) return body;
  throw StateError('Automatic conversion to $format is not supported for response type.');
}

String _toTextBody(Object body) {
  if (body is String) return body;
  if (body is Uint8List || body is ByteBuffer) {
    throw StateError('Automatic conversion to text is not supported for ArrayBuffers.');
  }
  if (body is HttpBlob) throw StateError('Automatic conversion to text is not supported for Blobs.');
  return jsonEncode(_toJsonBody(body, 'text'));
}
