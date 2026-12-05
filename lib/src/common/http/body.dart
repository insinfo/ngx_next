// Platform-neutral body types and request option values.
//
// Angular's bodies and response types use DOM classes (ArrayBuffer, Blob,
// FormData) and DOM string unions (RequestCredentials, RequestCache, ...).
// ngx_next maps them to neutral Dart types so the same code runs in the
// browser and on the server:
//
// * ArrayBuffer -> `Uint8List` (any `TypedData`/`ByteBuffer` is accepted as
//   a request body);
// * Blob -> [HttpBlob] (the browser backends return a `JsHttpBlob` that wraps
//   the native `Blob` without copying, see `package:ngx_next/http_browser.dart`);
// * FormData -> [HttpFormData] (native `FormData`/`URLSearchParams`/`Blob`
//   objects are also accepted as bodies in the browser);
// * the DOM string unions -> enums whose [value] is the DOM string.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// The expected response type of the server; selects how the response body
/// is parsed and types the result of `HttpClient` calls.
///
/// Mirrors Angular's `responseType: 'json' | 'text' | 'arraybuffer' |
/// 'blob'`:
///
/// ```dart
/// http.get<User>('/user');                                   // Stream<User> (JSON)
/// http.get('/readme', responseType: HttpResponseType.text);  // Stream<String>
/// http.getResponse('/logo', responseType: HttpResponseType.arrayBuffer); // Stream<HttpResponse<Uint8List>>
/// ```
final class HttpResponseType<T> {
  const HttpResponseType._(this.name);

  /// The Angular/DOM name: `'json'`, `'text'`, `'arraybuffer'` or `'blob'`.
  final String name;

  /// Parse the body as JSON (the default). The JSON value (`Map`, `List`,
  /// `String`, `num`, `bool` or null) is cast to the requested type.
  static const HttpResponseType<Object?> json = HttpResponseType<Object?>._('json');

  /// Return the body as a `String` (decoded with the response charset).
  static const HttpResponseType<String> text = HttpResponseType<String>._('text');

  /// Return the raw body bytes (Angular's `ArrayBuffer`).
  static const HttpResponseType<Uint8List> arrayBuffer = HttpResponseType<Uint8List>._('arraybuffer');

  /// Return the body as an [HttpBlob].
  static const HttpResponseType<HttpBlob> blob = HttpResponseType<HttpBlob>._('blob');

  /// The four response types, for parsing names.
  static const List<HttpResponseType<Object?>> values = [json, text, arrayBuffer, blob];

  /// Looks up a response type by its DOM name.
  static HttpResponseType<Object?> byName(String name) {
    for (final v in values) {
      if (v.name == name) return v;
    }
    throw ArgumentError.value(name, 'name', 'Unknown response type');
  }

  @override
  String toString() => name;
}

/// Binary data with a MIME type: the neutral counterpart of the DOM `Blob`.
///
/// `HttpBlob(bytes, type: ...)` creates an in-memory blob. In the browser,
/// responses read with [HttpResponseType.blob] are `JsHttpBlob`s wrapping the
/// native `Blob` (use `toJSBlob()` from `package:ngx_next/http_browser.dart`
/// to get a DOM `Blob` for any [HttpBlob]).
abstract interface class HttpBlob {
  /// Creates an in-memory blob.
  factory HttpBlob(List<int> bytes, {String type}) = BytesHttpBlob;

  /// The MIME type, or `''` if unknown.
  String get type;

  /// The size in bytes.
  int get size;

  /// Reads the content (Blob's `arrayBuffer()`/`bytes()`).
  Future<Uint8List> bytes();

  /// Reads the content as UTF-8 text (Blob's `text()`).
  Future<String> text();
}

/// An [HttpBlob] held in memory.
final class BytesHttpBlob implements HttpBlob {
  BytesHttpBlob(List<int> bytes, {this.type = ''}) : data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);

  /// The content.
  final Uint8List data;

  @override
  final String type;

  @override
  int get size => data.length;

  @override
  Future<Uint8List> bytes() => Future<Uint8List>.value(data);

  @override
  Future<String> text() => Future<String>.value(utf8.decode(data, allowMalformed: true));

  @override
  String toString() => 'HttpBlob(size: $size, type: $type)';
}

/// One entry of an [HttpFormData].
final class HttpFormDataEntry {
  const HttpFormDataEntry._(this.name, this.value, this.filename);

  final String name;

  /// A `String` or an [HttpBlob].
  final Object value;

  /// The file name sent for blob values.
  final String? filename;
}

/// A set of key/value pairs encoded as `multipart/form-data`: the neutral
/// counterpart of the DOM `FormData`.
///
/// The browser backends convert it to a native `FormData` (so the browser
/// chooses the boundary); the server backend encodes it with
/// [encodeMultipart].
class HttpFormData {
  final List<HttpFormDataEntry> _entries = <HttpFormDataEntry>[];

  /// Appends a string value.
  void append(String name, String value) => _entries.add(HttpFormDataEntry._(name, value, null));

  /// Appends a file. [filename] defaults to `'blob'`, like the DOM.
  void appendBlob(String name, HttpBlob blob, [String? filename]) =>
      _entries.add(HttpFormDataEntry._(name, blob, filename ?? 'blob'));

  /// Replaces all values of [name] with a string value.
  void set(String name, String value) {
    delete(name);
    append(name, value);
  }

  /// Replaces all values of [name] with a file.
  void setBlob(String name, HttpBlob blob, [String? filename]) {
    delete(name);
    appendBlob(name, blob, filename);
  }

  void delete(String name) => _entries.removeWhere((e) => e.name == name);

  bool has(String name) => _entries.any((e) => e.name == name);

  /// The first value of [name] (a `String` or [HttpBlob]), or null.
  Object? get(String name) {
    for (final e in _entries) {
      if (e.name == name) return e.value;
    }
    return null;
  }

  List<Object> getAll(String name) => [
        for (final e in _entries)
          if (e.name == name) e.value
      ];

  List<HttpFormDataEntry> get entries => List.unmodifiable(_entries);
}

/// Generates a multipart boundary like browsers do.
String generateMultipartBoundary() {
  final random = math.Random.secure();
  final out = StringBuffer('----ngxFormBoundary');
  const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  for (var i = 0; i < 16; i++) {
    out.write(chars[random.nextInt(chars.length)]);
  }
  return out.toString();
}

/// Encodes [form] as a `multipart/form-data` body with [boundary], following
/// the HTML "multipart/form-data encoding algorithm" (names and file names
/// escape `"`, CR and LF as `%22`, `%0D` and `%0A`).
Future<Uint8List> encodeMultipart(HttpFormData form, String boundary) async {
  final out = BytesBuilder(copy: false);
  final dashBoundary = utf8.encode('--$boundary\r\n');
  for (final entry in form._entries) {
    out.add(dashBoundary);
    final name = _escapeMultipartName(entry.name);
    final value = entry.value;
    if (value is String) {
      out
        ..add(utf8.encode('Content-Disposition: form-data; name="$name"\r\n\r\n'))
        ..add(utf8.encode(value.replaceAll(RegExp(r'\r\n|\r|\n'), '\r\n')))
        ..add(const [13, 10]);
    } else {
      final blob = value as HttpBlob;
      final type = blob.type.isEmpty ? 'application/octet-stream' : blob.type;
      out
        ..add(utf8.encode('Content-Disposition: form-data; name="$name"; '
            'filename="${_escapeMultipartName(entry.filename!)}"\r\n'
            'Content-Type: $type\r\n\r\n'))
        ..add(await blob.bytes())
        ..add(const [13, 10]);
    }
  }
  out.add(utf8.encode('--$boundary--\r\n'));
  return out.takeBytes();
}

String _escapeMultipartName(String name) => name.replaceAll('\n', '%0A').replaceAll('\r', '%0D').replaceAll('"', '%22');

/// Converts a `TypedData`/`ByteBuffer` request body to bytes without copying.
Uint8List? asBytes(Object body) {
  if (body is Uint8List) return body;
  if (body is ByteBuffer) return body.asUint8List();
  if (body is TypedData) return body.buffer.asUint8List(body.offsetInBytes, body.lengthInBytes);
  return null;
}

// ---------------------------------------------------------------------------
// Fetch `RequestInit` option values
// ---------------------------------------------------------------------------

/// Fetch `RequestCredentials`.
enum HttpRequestCredentials {
  omit('omit'),
  sameOrigin('same-origin'),
  include('include');

  const HttpRequestCredentials(this.value);

  /// The DOM string value.
  final String value;
}

/// Fetch `RequestCache`.
enum HttpRequestCache {
  defaultCache('default'),
  noStore('no-store'),
  reload('reload'),
  noCache('no-cache'),
  forceCache('force-cache'),
  onlyIfCached('only-if-cached');

  const HttpRequestCache(this.value);
  final String value;
}

/// Fetch `RequestMode`.
enum HttpRequestMode {
  navigate('navigate'),
  sameOrigin('same-origin'),
  noCors('no-cors'),
  cors('cors');

  const HttpRequestMode(this.value);
  final String value;
}

/// Fetch `RequestRedirect`.
enum HttpRequestRedirect {
  follow('follow'),
  error('error'),
  manual('manual');

  const HttpRequestRedirect(this.value);
  final String value;
}

/// Fetch `RequestPriority`.
enum HttpRequestPriority {
  high('high'),
  low('low'),
  auto('auto');

  const HttpRequestPriority(this.value);
  final String value;
}

/// Fetch `ReferrerPolicy`.
enum HttpReferrerPolicy {
  empty(''),
  noReferrer('no-referrer'),
  noReferrerWhenDowngrade('no-referrer-when-downgrade'),
  sameOrigin('same-origin'),
  origin('origin'),
  strictOrigin('strict-origin'),
  originWhenCrossOrigin('origin-when-cross-origin'),
  strictOriginWhenCrossOrigin('strict-origin-when-cross-origin'),
  unsafeUrl('unsafe-url');

  const HttpReferrerPolicy(this.value);
  final String value;
}
