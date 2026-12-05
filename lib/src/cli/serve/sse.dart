// Server-Sent Events hub for `/__ngx/events` (live reload, CSS hot swap,
// error overlay). SSE is one-way, needs no client library, and browsers
// reconnect on their own.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

class SseHub {
  SseHub({this.keepAlive = const Duration(seconds: 15)});

  /// Interval of the comment pings that keep proxies from closing idle streams.
  final Duration keepAlive;
  final Set<_SseClient> _clients = {};
  bool _closed = false;

  int get clientCount => _clients.length;

  /// Takes over [request] as an event stream. [initial] events are sent
  /// right away (e.g. `hello` with the build id and current errors).
  Future<void> handle(HttpRequest request, {List<(String, Object?)> initial = const []}) async {
    final res = request.response;
    if (_closed) {
      res.statusCode = HttpStatus.serviceUnavailable;
      await res.close();
      return;
    }
    res
      ..statusCode = HttpStatus.ok
      ..bufferOutput = false
      ..headers.set(HttpHeaders.contentTypeHeader, 'text/event-stream; charset=utf-8')
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-cache, no-transform')
      ..headers.set('x-accel-buffering', 'no');
    res.headers.chunkedTransferEncoding = true;
    final client = _SseClient(res, onClosed: _clients.remove);
    _clients.add(client);
    client.send('retry: 500\n\n');
    for (final (name, data) in initial) {
      client.send(encodeEvent(name, data));
    }
    client.timer = Timer.periodic(keepAlive, (_) => client.send(': ping\n\n'));
    // Completes when the browser goes away (write error) or on close().
    await client.done;
  }

  /// Sends event [name] with JSON [data] to every connected browser.
  void broadcast(String name, [Object? data]) {
    final frame = encodeEvent(name, data);
    for (final c in _clients.toList()) {
      c.send(frame);
    }
  }

  /// Ends every stream. Never waits on the network: a browser that stopped
  /// reading must not block shutdown.
  Future<void> close() async {
    _closed = true;
    for (final c in _clients.toList()) {
      c.close();
    }
    _clients.clear();
  }

  static String encodeEvent(String name, Object? data) {
    final json = jsonEncode(data);
    // jsonEncode never emits raw newlines, so one data line is enough.
    return 'event: $name\ndata: $json\n\n';
  }
}

class _SseClient {
  _SseClient(this.res, {required this.onClosed}) {
    res.done.then((_) => _finish(), onError: (Object _) => _finish());
  }

  final HttpResponse res;
  final void Function(_SseClient) onClosed;
  final Completer<void> _done = Completer<void>();
  Timer? timer;
  // Writes are chained so that a flush is never pending while adding data.
  Future<void> _tail = Future<void>.value();
  bool _dead = false;

  Future<void> get done => _done.future;

  void send(String frame) {
    if (_dead) return;
    _tail = _tail.then((_) async {
      if (_dead) return;
      try {
        res.write(frame);
        await res.flush();
      } on Object {
        _finish();
      }
    });
  }

  void close() {
    if (_dead) return;
    _finish();
    // Ends the chunked stream once queued frames are written; errors mean
    // the browser is already gone.
    _tail.then((_) => res.close()).then((_) {}, onError: (Object _) {});
  }

  void _finish() {
    if (_dead) return;
    _dead = true;
    timer?.cancel();
    onClosed(this);
    if (!_done.isCompleted) _done.complete();
  }
}

/// Minimal SSE frame parser, used by the tests (and handy for tooling).
class SseEvent {
  SseEvent(this.name, this.data);
  final String name;
  final String data;
  Object? get json => jsonDecode(data);
  @override
  String toString() => 'SseEvent($name, $data)';
}

/// Parses an event stream. Cancelling the result cancels [bytes] at once
/// (a transformer, not an `async*` function, which would only notice the
/// cancellation at its next `yield`).
Stream<SseEvent> parseSse(Stream<List<int>> bytes) {
  var name = 'message';
  final data = <String>[];
  return bytes.transform(utf8.decoder).transform(const LineSplitter()).transform(
    StreamTransformer<String, SseEvent>.fromHandlers(handleData: (line, sink) {
      if (line.isEmpty) {
        if (data.isNotEmpty) sink.add(SseEvent(name, data.join('\n')));
        name = 'message';
        data.clear();
      } else if (line.startsWith(':')) {
        // Comment (keep-alive ping).
      } else if (line.startsWith('event:')) {
        name = line.substring(6).trim();
      } else if (line.startsWith('data:')) {
        data.add(line.substring(5).trimLeft());
      }
    }),
  );
}
