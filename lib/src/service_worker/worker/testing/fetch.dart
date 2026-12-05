// Port of angular/packages/service-worker/worker/testing/fetch.ts: in-memory
// Fetch API types.
import 'dart:convert';
import 'dart:typed_data';

import '../scope.dart';

/// A body backed by a string (`null` is an empty body).
class MockBody implements SwBody {
  MockBody(this.bodyText);

  /// The raw body (Angular's `_body`).
  final String? bodyText;

  @override
  bool bodyUsed = false;

  @override
  Future<Uint8List> arrayBuffer() async {
    final body = _getBody();
    final view = Uint8List(body.length);
    for (var i = 0; i < body.length; i++) {
      view[i] = body.codeUnitAt(i); // Truncated to the low byte, like a Uint8Array.
    }
    return view;
  }

  @override
  Future<Object?> json() async => jsonDecode(_getBody());

  @override
  Future<String> text() async => _getBody();

  String _getBody() {
    if (bodyUsed) throw StateError('Cannot reuse body without cloning.');
    bodyUsed = true;
    // According to the spec, a `null` body results in an empty
    // `ReadableStream` (which for our needs is equivalent to `''`).
    return bodyText ?? '';
  }
}

/// In-memory `Headers` (names are lowercased).
class MockHeaders implements SwHeaders {
  MockHeaders([Object? headers]) {
    if (headers == null) return;
    if (headers is SwHeaders) {
      headers.forEach((value, name) => set(name, value));
    } else if (headers is Map) {
      headers.forEach((name, value) => set(name as String, value as String));
    } else if (headers is Iterable) {
      for (final pair in headers) {
        final list = pair as List;
        set(list[0] as String, list[1] as String);
      }
    } else {
      throw ArgumentError.value(headers, 'headers');
    }
  }

  final Map<String, String> map = {};

  @override
  void append(String name, String value) => map[name.toLowerCase()] = value;

  @override
  void delete(String name) => map.remove(name.toLowerCase());

  @override
  void forEach(void Function(String value, String name) action) => map.forEach((k, v) => action(v, k));

  @override
  String? get(String name) {
    final v = map[name.toLowerCase()];
    return v == null || v.isEmpty ? null : v;
  }

  @override
  bool has(String name) => map.containsKey(name.toLowerCase());

  @override
  Iterable<String> get keys => map.keys;

  @override
  void set(String name, String value) => map[name.toLowerCase()] = value;
}

/// In-memory `Request`.
class MockRequest extends MockBody implements SwRequest {
  MockRequest(this.url, [SwRequestInit init = const SwRequestInit()])
      : headers = init.headers != null ? MockHeaders(init.headers) : MockHeaders(),
        cache = init.cache ?? 'default',
        mode = init.mode ?? 'cors',
        credentials = init.credentials ?? 'same-origin',
        method = init.method ?? 'GET',
        redirect = init.redirect ?? 'follow',
        referrer = init.referrer ?? 'about:client',
        referrerPolicy = init.referrerPolicy ?? '',
        destination = init.destination ?? 'document',
        super(init.body);

  @override
  String url;
  @override
  final String cache;
  @override
  final String credentials;
  @override
  final String destination;
  @override
  final MockHeaders headers;
  @override
  final String method;
  @override
  final String mode;
  @override
  final String redirect;
  @override
  final String referrer;
  @override
  final String referrerPolicy;

  @override
  MockRequest clone() {
    if (bodyUsed) throw StateError('Body already consumed');
    return MockRequest(
      url,
      SwRequestInit(
        body: bodyText,
        cache: cache,
        mode: mode,
        credentials: credentials,
        headers: headers,
        redirect: redirect,
        referrer: referrer,
        referrerPolicy: referrerPolicy,
      ),
    );
  }

  /// Requests compare by URL, method, mode and headers (for `expect`s like
  /// Jasmine's `toHaveBeenCalledWith(new MockRequest(...))`).
  @override
  bool operator ==(Object other) =>
      other is MockRequest &&
      other.url == url &&
      other.method == method &&
      other.mode == mode &&
      other.cache == cache &&
      other.credentials == credentials &&
      _mapEquals(other.headers.map, headers.map);

  @override
  int get hashCode => Object.hash(url, method, mode);

  @override
  String toString() => 'MockRequest($method $url)';
}

/// In-memory `Response`.
class MockResponse extends MockBody implements SwResponse {
  MockResponse(String? body,
      {int status = 200,
      String statusText = 'OK',
      Object? headers,
      this.type = 'basic',
      this.redirected = false,
      this.url = ''})
      : status = status,
        statusText = statusText,
        headers = headers != null ? MockHeaders(headers) : MockHeaders(),
        super(body);

  /// From a [SwResponseInit] (the `Adapter.newResponse` arguments).
  factory MockResponse.init(String? body, [SwResponseInit? init]) => MockResponse(
        body,
        status: init?.status ?? 200,
        statusText: init?.statusText ?? 'OK',
        headers: init?.headers,
      );

  @override
  final MockHeaders headers;
  @override
  bool get ok => status >= 200 && status < 300;
  @override
  final int status;
  @override
  final String statusText;
  @override
  final String type;
  @override
  final String url;
  @override
  final bool redirected;

  @override
  MockResponse clone() {
    if (bodyUsed) throw StateError('Body already consumed');
    return MockResponse(bodyText,
        status: status, statusText: statusText, headers: headers, type: type, redirected: redirected, url: url);
  }

  @override
  String toString() => 'MockResponse($status $statusText)';
}

bool _mapEquals(Map<String, String> a, Map<String, String> b) {
  if (a.length != b.length) return false;
  for (final e in a.entries) {
    if (b[e.key] != e.value) return false;
  }
  return true;
}
