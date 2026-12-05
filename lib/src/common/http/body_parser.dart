// Response body parsing shared by the backends that buffer the body as
// bytes (port of `FetchBackend.parseBody` and `getTextDecoder` in
// angular/packages/common/http/src/fetch.ts).
import 'dart:convert';
import 'dart:typed_data';

import '../../core/application_ref.dart' show PLATFORM_ID, isPlatformServer;
import '../../core/di/injector.dart';
import 'body.dart';
import 'errors.dart';
import 'request.dart';
import 'util.dart';

/// 1 MB.
const int _defaultSsrMaxResponseBodySize = 1024 * 1024;

/// The maximum buffered response body size of the fetch backend and of the
/// server (`dart:io`) backend, in bytes. Only enabled by default during SSR
/// (1 MB), to prevent unbounded buffering when a response stream never
/// terminates. Provide null to disable the limit.
// ignore: constant_identifier_names
const InjectionToken<int?> HTTP_FETCH_MAX_RESPONSE_SIZE =
    InjectionToken<int?>('HTTP_FETCH_MAX_RESPONSE_SIZE', factory: _defaultMaxResponseSize);

int? _defaultMaxResponseSize() =>
    isPlatformServer(inject<String?>(PLATFORM_ID, optional: true) ?? 'browser') ? _defaultSsrMaxResponseBodySize : null;

/// The error raised when a response body exceeds
/// [HTTP_FETCH_MAX_RESPONSE_SIZE].
RuntimeError bodyTooLargeError(int maxResponseSize) => RuntimeError(HttpErrorCode.fetchResponseBodyTooLarge,
    ngDevModeEnabled ? 'Fetch response body exceeded the configured buffer limit ($maxResponseSize bytes).' : null);

/// Matches the XSSI protection prefix `)]}',\n` some servers put in front of
/// JSON responses.
final RegExp xssiPrefix = RegExp(r"^\)\]\}',?\n");

final RegExp _charsetRegex = RegExp(r'''charset=\s*["']?([^;"'\s]+)["']?''', caseSensitive: false);

/// The text decoding for the charset of [contentType] (UTF-8 when absent or
/// unsupported), decoding malformed input with replacement characters like
/// `TextDecoder`.
Encoding encodingForContentType(String contentType) {
  final match = _charsetRegex.firstMatch(contentType);
  if (match != null) {
    final label = match.group(1)!.toLowerCase();
    if (label != 'utf-8' && label != 'utf8') {
      final enc = Encoding.getByName(label);
      if (enc != null) return enc;
    }
  }
  return const Utf8Codec(allowMalformed: true);
}

/// Decodes a JSON response text: strips the XSSI prefix and returns null
/// for an empty body. Non-JSON error bodies (non-2xx [status]) are returned
/// as text; parse errors of successful responses are rethrown.
Object? parseJsonText(String text, int status) {
  final stripped = text.replaceFirst(xssiPrefix, '');
  if (stripped.isEmpty) return null;
  try {
    return jsonDecode(stripped);
  } on FormatException {
    if (status < 200 || status >= 300) return stripped;
    rethrow;
  }
}

/// Parses a fully buffered response body according to the request's
/// response type.
Object? parseBodyBytes(HttpRequest<Object?> request, Uint8List bytes, String contentType, int status) {
  final responseType = request.responseType;
  if (identical(responseType, HttpResponseType.json)) {
    // Like fetch's `new TextDecoder()`, JSON is always decoded as UTF-8.
    return parseJsonText(utf8.decode(bytes, allowMalformed: true), status);
  } else if (identical(responseType, HttpResponseType.text)) {
    return encodingForContentType(contentType).decode(bytes);
  } else if (identical(responseType, HttpResponseType.blob)) {
    return BytesHttpBlob(bytes, type: contentType);
  }
  return bytes;
}
