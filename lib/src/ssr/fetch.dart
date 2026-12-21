// The parts of the Fetch API (`Headers`, `Request`, `Response`,
// `AbortController`) that the server engine of @angular/ssr works with: its
// `AngularAppEngine.handle` takes a web `Request` and answers a `Response`.
// Without `dart:io`: the adapter of `dart:io` (`AngularIoAppEngine`, like
// the `AngularNodeAppEngine` of @angular/ssr/node) converts its requests.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

/// HTTP headers, with names that ignore the case (the Fetch `Headers`).
class Headers {
  Headers([Map<String, String>? init]) {
    init?.forEach(append);
  }

  /// Headers with the values of [other].
  Headers.from(Headers other) {
    for (final MapEntry(:key, :value) in other._values.entries) {
      _values[key] = [...value];
    }
  }

  final Map<String, List<String>> _values = {};

  /// The values of [name], joined by `, `; null when there is none.
  String? get(String name) {
    final values = _values[name.toLowerCase()];
    return values == null ? null : values.join(', ');
  }

  /// The values of `Set-Cookie`, one by one.
  List<String> getSetCookie() => [...?_values['set-cookie']];

  bool has(String name) => _values.containsKey(name.toLowerCase());

  void set(String name, String value) => _values[name.toLowerCase()] = [value];

  void append(String name, String value) => (_values[name.toLowerCase()] ??= []).add(value);

  void delete(String name) => _values.remove(name.toLowerCase());

  /// The headers, sorted by their lowercase name, with the values of a name
  /// joined (except `Set-Cookie`, one entry per value), as Fetch iterates
  /// them.
  Iterable<MapEntry<String, String>> entries() sync* {
    for (final name in _values.keys.toList()..sort()) {
      if (name == 'set-cookie') {
        for (final v in _values[name]!) {
          yield MapEntry(name, v);
        }
      } else {
        yield MapEntry(name, _values[name]!.join(', '));
      }
    }
  }

  /// [entries] as a map.
  Map<String, String> toMap() => {for (final e in entries()) e.key: e.value};
}

/// The error of an aborted operation (the `DOMException` named `AbortError`).
class AbortError implements Exception {
  AbortError(this.message);

  final String message;

  String get name => 'AbortError';

  @override
  String toString() => 'AbortError: $message';
}

/// Aborts the operations of its [signal].
class AbortController {
  final AbortSignal signal = AbortSignal._();

  void abort([Object? reason]) => signal._abort(reason ?? AbortError('This operation was aborted'));
}

/// Tells that an operation is aborted (the Fetch `AbortSignal`).
class AbortSignal {
  AbortSignal._();

  /// A signal that is never aborted.
  factory AbortSignal.never() => AbortSignal._();

  /// A signal aborted already, with [reason].
  factory AbortSignal.abort([Object? reason]) => AbortSignal._().._abort(reason ?? AbortError('This operation was aborted'));

  bool _aborted = false;
  Object? _reason;
  final List<void Function()> _listeners = [];

  bool get aborted => _aborted;
  Object? get reason => _reason;

  /// How many listeners wait for the abort (for tests).
  int get listenerCount => _listeners.length;

  void addListener(void Function() listener) => _listeners.add(listener);

  void removeListener(void Function() listener) => _listeners.remove(listener);

  void _abort(Object? reason) {
    if (_aborted) return;
    _aborted = true;
    _reason = reason;
    for (final listener in [..._listeners]) {
      _listeners.remove(listener);
      listener();
    }
  }
}

/// An HTTP request (the Fetch `Request`).
class Request {
  Request(Object url,
      {this.method = 'GET', Headers? headers, this.body, AbortSignal? signal, this.referrer = 'about:client'})
      : url = _normalizeUrl(url is Uri ? url : Uri.parse(url as String)),
        headers = headers ?? Headers(),
        signal = signal ?? AbortSignal.never();

  /// An HTTP URL has at least the path `/` (as WHATWG URLs).
  static Uri _normalizeUrl(Uri url) => url.hasAuthority && url.path.isEmpty ? url.replace(path: '/') : url;

  final Uri url;
  final String method;
  final Headers headers;

  /// The body of a request that has one.
  final Stream<List<int>>? body;
  final AbortSignal signal;

  /// The referrer of the request: a URL, or `about:client` (Fetch's
  /// default) without one.
  final String referrer;

  /// This request with [headers] (Fetch's `new Request(request, {headers})`):
  /// the body goes to the new request, which this one no longer reads.
  Request withHeaders(Headers headers) =>
      Request(url, method: method, headers: headers, body: body, signal: signal, referrer: referrer);

  /// The body as bytes (empty without one).
  Future<Uint8List> bytes() async {
    final stream = body;
    if (stream == null) return Uint8List(0);
    final builder = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  /// The body as UTF-8 text (empty without one).
  Future<String> text() async => utf8.decode(await bytes(), allowMalformed: true);

  /// The body as JSON.
  Future<Object?> json() async => jsonDecode(await text());
}

/// An HTTP response (the Fetch `Response`).
class Response {
  /// [body] is a String, bytes, a byte stream, or null.
  Response([Object? body, ResponseOptions options = const ResponseOptions()])
      : status = options.status,
        statusText = options.statusText,
        headers = options.headers ?? Headers(),
        _body = switch (body) {
          null => null,
          final String text => Stream.value(utf8.encode(text)),
          final List<int> bytes => Stream.value(bytes),
          final Stream<List<int>> stream => stream,
          _ => throw ArgumentError.value(body, 'body', 'must be a String, bytes or a byte stream'),
        };

  final int status;
  final String statusText;
  final Headers headers;
  final Stream<List<int>>? _body;
  bool _bodyUsed = false;

  bool get ok => status >= 200 && status < 300;

  /// The body; it can be read once.
  Stream<List<int>>? get body {
    if (_body == null) return null;
    if (_bodyUsed) throw StateError('The body of the response was read already.');
    _bodyUsed = true;
    return _body;
  }

  /// The body as bytes (empty without one).
  Future<Uint8List> bytes() async {
    final stream = body;
    if (stream == null) return Uint8List(0);
    final builder = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  /// The body as UTF-8 text (empty without one).
  Future<String> text() async => utf8.decode(await bytes(), allowMalformed: true);
}

/// The `init` of a [Response].
class ResponseOptions {
  const ResponseOptions({this.status = 200, this.statusText = '', this.headers});

  final int status;
  final String statusText;
  final Headers? headers;
}

/// [future], or an [AbortError] (`<label> was aborted.`) when [signal] is
/// aborted first (port of `promiseWithAbort` of @angular/ssr/src/utils/promise.ts).
Future<T> promiseWithAbort<T>(Future<T> future, AbortSignal signal, String label) {
  final completer = Completer<T>();
  void abortHandler() {
    if (!completer.isCompleted) completer.completeError(AbortError('$label was aborted.\n${signal.reason}'));
  }

  if (signal.aborted) {
    abortHandler();
  } else {
    signal.addListener(abortHandler);
  }
  future.then((value) {
    if (!completer.isCompleted) completer.complete(value);
  }, onError: (Object e, StackTrace st) {
    if (!completer.isCompleted) completer.completeError(e, st);
  }).whenComplete(() => signal.removeListener(abortHandler));
  return completer.future;
}
