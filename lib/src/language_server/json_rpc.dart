// JSON-RPC 2.0 over the LSP base protocol (`Content-Length` framed messages),
// written against dart:io/dart:convert only (no vscode-jsonrpc equivalent).
//
// Ordering model (mirrors vscode-jsonrpc):
// * Responses to server->client requests and `$/cancelRequest` are handled as
//   soon as they are parsed, so a handler awaiting the client never deadlocks
//   and cancellation can overtake queued requests.
// * Every other message is dispatched strictly in arrival order, one at a
//   time; a request handler finishes (and its response is written) before the
//   next message is dispatched. This guarantees that `didChange` is applied
//   before any request that follows it.
// * Dispatching starts on the next event loop turn and the loop yields
//   between two queued messages, so input that arrives meanwhile (typically
//   `$/cancelRequest`) is parsed before the next queued request starts.
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

/// JSON-RPC and LSP error codes.
abstract final class ErrorCodes {
  static const parseError = -32700;
  static const invalidRequest = -32600;
  static const methodNotFound = -32601;
  static const invalidParams = -32602;
  static const internalError = -32603;
  static const serverNotInitialized = -32002;
  static const unknownErrorCode = -32001;
  static const requestFailed = -32803;
  static const serverCancelled = -32802;
  static const contentModified = -32801;
  static const requestCancelled = -32800;
}

/// An error that is sent back to the peer as a JSON-RPC error response.
class ResponseError implements Exception {
  ResponseError(this.code, this.message, [this.data]);

  final int code;
  final String message;
  final Object? data;

  Map<String, Object?> toJson() => {'code': code, 'message': message, if (data != null) 'data': data};

  @override
  String toString() => 'ResponseError($code): $message';
}

/// Cancellation state of one incoming request (`$/cancelRequest`).
class CancellationToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  /// Throws the LSP `RequestCancelled` error if the client cancelled the request.
  void throwIfCancelled() {
    if (_cancelled) throw ResponseError(ErrorCodes.requestCancelled, 'Request cancelled');
  }
}

typedef RequestHandler = FutureOr<Object?> Function(Object? params, CancellationToken token);
typedef NotificationHandler = FutureOr<void> Function(Object? params);

/// Encodes one message with its `Content-Length` header.
Uint8List encodeMessage(Object? message) {
  final body = utf8.encode(jsonEncode(message));
  final header = ascii.encode('Content-Length: ${body.length}\r\n\r\n');
  return (BytesBuilder(copy: false)
        ..add(header)
        ..add(body))
      .takeBytes();
}

/// Incremental decoder for the LSP base protocol.
///
/// Feed it raw input chunks with [add]; it calls [onMessage] with the UTF-8
/// decoded body of every complete message. Header parse errors are reported
/// through [onError] and the decoder resynchronizes at the next header.
class MessageFramer {
  MessageFramer(this.onMessage, this.onError);

  final void Function(String body) onMessage;
  final void Function(String error) onError;

  static const _maxHeaderBytes = 16 * 1024;

  Uint8List _buf = Uint8List(64 * 1024);
  int _start = 0;
  int _end = 0;
  int _scanFrom = 0;
  int? _contentLength;

  void add(List<int> chunk) {
    if (chunk.isEmpty) return;
    _reserve(chunk.length);
    _buf.setRange(_end, _end + chunk.length, chunk);
    _end += chunk.length;
    _drain();
  }

  void _reserve(int n) {
    if (_end + n <= _buf.length) return;
    final live = _end - _start;
    if (live + n <= _buf.length && _start > 0) {
      _buf.setRange(0, live, _buf, _start);
    } else {
      var size = _buf.length * 2;
      while (size < live + n) {
        size *= 2;
      }
      final next = Uint8List(size)..setRange(0, live, _buf, _start);
      _buf = next;
    }
    _scanFrom -= _start;
    if (_scanFrom < 0) _scanFrom = 0;
    _start = 0;
    _end = live;
  }

  void _drain() {
    while (true) {
      var length = _contentLength;
      if (length == null) {
        final headerEnd = _findHeaderEnd();
        if (headerEnd < 0) {
          if (_end - _start > _maxHeaderBytes) {
            onError('Message header exceeds $_maxHeaderBytes bytes; discarding input.');
            _start = _end = _scanFrom = 0;
          }
          return;
        }
        final header = latin1.decode(Uint8List.sublistView(_buf, _start, headerEnd));
        _start = headerEnd + 4;
        _scanFrom = _start;
        length = _parseHeader(header);
        if (length == null) continue;
        _contentLength = length;
      }
      if (_end - _start < length) return;
      final bytes = Uint8List.sublistView(_buf, _start, _start + length);
      _start += length;
      _scanFrom = _start;
      _contentLength = null;
      String body;
      try {
        body = utf8.decode(bytes);
      } on FormatException catch (e) {
        onError('Message body is not valid UTF-8: ${e.message}');
        continue;
      }
      if (_start == _end) _start = _end = _scanFrom = 0;
      onMessage(body);
    }
  }

  /// Index of the `\r\n\r\n` that terminates the header, or -1.
  int _findHeaderEnd() {
    for (var i = _scanFrom < _start ? _start : _scanFrom; i + 3 < _end; i++) {
      if (_buf[i] == 13 && _buf[i + 1] == 10 && _buf[i + 2] == 13 && _buf[i + 3] == 10) return i;
    }
    _scanFrom = _end - 3 > _start ? _end - 3 : _start;
    return -1;
  }

  int? _parseHeader(String header) {
    int? length;
    for (final line in header.split('\r\n')) {
      if (line.isEmpty) continue;
      final colon = line.indexOf(':');
      if (colon <= 0) {
        onError('Malformed header line "$line".');
        return null;
      }
      final name = line.substring(0, colon).trim().toLowerCase();
      final value = line.substring(colon + 1).trim();
      if (name == 'content-length') {
        length = int.tryParse(value);
        if (length == null || length < 0) {
          onError('Invalid Content-Length "$value".');
          return null;
        }
      } else if (name == 'content-type') {
        final charset = RegExp(r'charset\s*=\s*([^;\s]+)', caseSensitive: false).firstMatch(value)?.group(1);
        if (charset != null && !const {'utf-8', 'utf8'}.contains(charset.toLowerCase())) {
          onError('Unsupported charset "$charset"; only utf-8 is supported.');
          return null;
        }
      }
    }
    if (length == null) onError('Message header without Content-Length.');
    return length;
  }
}

class _Incoming {
  _Incoming(this.method, this.id, this.params, this.token);

  final String method;
  final Object? id;
  final Object? params;

  /// Non-null exactly for requests.
  final CancellationToken? token;
}

/// A bidirectional JSON-RPC connection over a byte stream pair.
class JsonRpcConnection {
  JsonRpcConnection(this._input, this._output, {void Function(String message)? log}) : _log = log ?? ((_) {});

  final Stream<List<int>> _input;
  final StreamSink<List<int>> _output;
  final void Function(String message) _log;

  final _requestHandlers = <String, RequestHandler>{};
  final _notificationHandlers = <String, NotificationHandler>{};
  final _queue = ListQueue<_Incoming>();
  final _tokens = <Object, CancellationToken>{};
  final _outgoing = <int, Completer<Object?>>{};
  late final _framer = MessageFramer(_onMessageText, (e) => _log('[json-rpc] $e'));

  StreamSubscription<List<int>>? _subscription;
  final _closed = Completer<void>();
  bool _draining = false;
  bool _outputClosed = false;
  int _nextId = 0;

  /// Called for requests that have no registered handler. Defaults to
  /// answering `MethodNotFound`.
  RequestHandler? fallbackRequestHandler;

  /// Called for notifications that have no registered handler.
  NotificationHandler? fallbackNotificationHandler;

  /// Completes when the input stream ends or [close] is called.
  Future<void> get done => _closed.future;

  void onRequest(String method, RequestHandler handler) => _requestHandlers[method] = handler;

  void onNotification(String method, NotificationHandler handler) => _notificationHandlers[method] = handler;

  /// Starts reading the input stream.
  void listen() {
    _subscription ??= _input.listen(
      _framer.add,
      onError: (Object e) => _log('[json-rpc] input error: $e'),
      onDone: close,
      cancelOnError: false,
    );
  }

  /// Stops reading input and fails all pending outgoing requests.
  Future<void> close() async {
    if (_closed.isCompleted) return;
    _closed.complete();
    final sub = _subscription;
    _subscription = null;
    for (final c in _outgoing.values) {
      c.completeError(ResponseError(ErrorCodes.unknownErrorCode, 'Connection closed'));
    }
    _outgoing.clear();
    await sub?.cancel();
  }

  /// Sends a notification to the client.
  void sendNotification(String method, [Object? params]) {
    _write({'jsonrpc': '2.0', 'method': method, if (params != null) 'params': params});
  }

  /// Sends a request to the client and completes with its result.
  Future<Object?> sendRequest(String method, [Object? params]) {
    if (_closed.isCompleted) {
      return Future.error(ResponseError(ErrorCodes.unknownErrorCode, 'Connection closed'));
    }
    final id = _nextId++;
    final completer = Completer<Object?>();
    _outgoing[id] = completer;
    _write({'jsonrpc': '2.0', 'id': id, 'method': method, if (params != null) 'params': params});
    return completer.future;
  }

  void _write(Map<String, Object?> message) {
    if (_outputClosed) return;
    try {
      _output.add(encodeMessage(message));
    } on StateError {
      // The sink was closed underneath us (client went away).
      _outputClosed = true;
    }
  }

  void _sendError(Object? id, ResponseError error) {
    _write({'jsonrpc': '2.0', 'id': id, 'error': error.toJson()});
  }

  void _onMessageText(String text) {
    Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException catch (e) {
      _sendError(null, ResponseError(ErrorCodes.parseError, 'Parse error: ${e.message}'));
      return;
    }
    if (json is! Map<String, Object?>) {
      // LSP does not support JSON-RPC batches.
      _sendError(null, ResponseError(ErrorCodes.invalidRequest, 'Expected a JSON object'));
      return;
    }
    final method = json['method'];
    final id = json['id'];
    if (method is! String) {
      if (json.containsKey('result') || json.containsKey('error')) {
        _onResponse(id, json);
      } else {
        _sendError(id, ResponseError(ErrorCodes.invalidRequest, 'Message has neither method nor result'));
      }
      return;
    }
    final params = json['params'];
    if (method == r'$/cancelRequest') {
      final cancelId = params is Map<String, Object?> ? params['id'] : null;
      if (cancelId != null) _tokens[cancelId]?._cancelled = true;
      return;
    }
    CancellationToken? token;
    if (json.containsKey('id')) {
      if (id is! int && id is! String) {
        _sendError(null, ResponseError(ErrorCodes.invalidRequest, 'Request id must be a number or a string'));
        return;
      }
      token = CancellationToken();
      _tokens[id as Object] = token;
    }
    _queue.add(_Incoming(method, id, params, token));
    if (!_draining) {
      _draining = true;
      // On the next event loop turn (like vscode-jsonrpc's setImmediate), so
      // input that is already buffered, which may hold a cancellation of
      // this very request, is parsed first.
      Timer.run(_drain);
    }
  }

  void _onResponse(Object? id, Map<String, Object?> json) {
    final completer = id is int ? _outgoing.remove(id) : null;
    if (completer == null) {
      _log('[json-rpc] response for unknown request id $id');
      return;
    }
    final error = json['error'];
    if (error is Map<String, Object?>) {
      final code = error['code'];
      final message = error['message'];
      completer.completeError(ResponseError(
        code is int ? code : ErrorCodes.unknownErrorCode,
        message is String ? message : 'Unknown error',
        error['data'],
      ));
    } else {
      completer.complete(json['result']);
    }
  }

  Future<void> _drain() async {
    try {
      while (_queue.isNotEmpty && !_closed.isCompleted) {
        final message = _queue.removeFirst();
        if (message.token == null) {
          await _dispatchNotification(message);
        } else {
          await _dispatchRequest(message);
        }
        if (_queue.isNotEmpty) await Future<void>.delayed(Duration.zero);
      }
    } finally {
      _draining = false;
    }
  }

  Future<void> _dispatchNotification(_Incoming message) async {
    final handler = _notificationHandlers[message.method] ?? fallbackNotificationHandler;
    if (handler == null) {
      if (!message.method.startsWith(r'$/')) _log('[json-rpc] unhandled notification ${message.method}');
      return;
    }
    try {
      await handler(message.params);
    } catch (e, st) {
      _log('[json-rpc] error in notification ${message.method}: $e\n$st');
    }
  }

  Future<void> _dispatchRequest(_Incoming message) async {
    final token = message.token!;
    final id = message.id as Object;
    try {
      token.throwIfCancelled();
      final handler = _requestHandlers[message.method] ?? fallbackRequestHandler;
      if (handler == null) throw ResponseError(ErrorCodes.methodNotFound, 'Unhandled method ${message.method}');
      final result = await handler(message.params, token);
      token.throwIfCancelled();
      _write({'jsonrpc': '2.0', 'id': id, 'result': result});
    } on ResponseError catch (e) {
      _sendError(id, e);
    } catch (e, st) {
      _log('[json-rpc] error in request ${message.method}: $e\n$st');
      _sendError(id, ResponseError(ErrorCodes.requestFailed, 'Request ${message.method} failed: $e'));
    } finally {
      _tokens.remove(id);
    }
  }
}
