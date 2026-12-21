// The connections of a `dart:io` server, followed so that a request is
// aborted when its client closes the connection (Node's `aborted` event of
// `IncomingMessage`, which `createWebRequestFromNodeRequest` of
// @angular/ssr/node listens to).
//
// `dart:io` does not report it: `HttpResponse.done` completes normally when
// the socket is gone, and the server stops reading the socket while a
// request is handled (no pipelining), so that the end of the connection is
// not seen either. [AngularServerSocket] reads its sockets for the server,
// keeping what the server does not read yet (up to a limit, after which it
// stops reading too), and records when each one ends.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// A [ServerSocket] for `HttpServer.listenOn`, whose connections are
/// followed: the requests of the server (`createWebRequestFromHttpRequest`)
/// are aborted when their client closes the connection.
///
/// ```dart
/// final server = HttpServer.listenOn(await AngularServerSocket.bind(InternetAddress.anyIPv4, 4000));
/// ```
class AngularServerSocket extends Stream<Socket> implements ServerSocket {
  AngularServerSocket._(this._server);

  /// Binds a server socket (see `ServerSocket.bind`).
  static Future<AngularServerSocket> bind(Object address, int port,
          {int backlog = 0, bool v6Only = false, bool shared = false}) async =>
      AngularServerSocket._(await ServerSocket.bind(address, port, backlog: backlog, v6Only: v6Only, shared: shared));

  final ServerSocket _server;

  @override
  StreamSubscription<Socket> listen(void Function(Socket event)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      _server
          .map<Socket>(_FollowedSocket.new)
          .listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  InternetAddress get address => _server.address;

  @override
  int get port => _server.port;

  @override
  Future<ServerSocket> close() async {
    await _server.close();
    return this;
  }
}

final Map<String, Future<void>> _connections = {};

String _connectionKey(InternetAddress remoteAddress, int remotePort, int localPort) =>
    '${remoteAddress.address}|$remotePort|$localPort';

/// Completes when the connection of [info] ends, when it is one of an
/// [AngularServerSocket]; null otherwise.
Future<void>? connectionClosed(HttpConnectionInfo? info) =>
    info == null ? null : _connections[_connectionKey(info.remoteAddress, info.remotePort, info.localPort)];

/// The most bytes kept for the server while it does not read the socket;
/// beyond, the socket is not read either (its end is then seen late).
const int _maxBufferedBytes = 256 * 1024;

/// A socket read as soon as it receives, for the server that reads it later.
class _FollowedSocket extends Stream<Uint8List> implements Socket {
  _FollowedSocket(this._socket) {
    _key = _readKey();
    if (_key case final key?) _connections[key] = _closed.future;
    _subscription = _socket.listen(_onData, onError: _onError, onDone: _onDone);
    _controller = StreamController<Uint8List>(
      onListen: () {},
      onPause: () {},
      onResume: _onResume,
      onCancel: () {
        _end();
        return _subscription.cancel();
      },
    );
  }

  final Socket _socket;
  late final StreamSubscription<Uint8List> _subscription;
  late final StreamController<Uint8List> _controller;
  final Completer<void> _closed = Completer<void>();
  String? _key;
  int _buffered = 0;
  bool _sourcePaused = false;

  String? _readKey() {
    try {
      return _connectionKey(_socket.remoteAddress, _socket.remotePort, _socket.port);
    } on SocketException {
      // Already closed.
      return null;
    }
  }

  void _onData(Uint8List data) {
    if (_controller.isPaused) {
      _buffered += data.length;
      if (_buffered > _maxBufferedBytes && !_sourcePaused) {
        _sourcePaused = true;
        _subscription.pause();
      }
    }
    _controller.add(data);
  }

  void _onResume() {
    _buffered = 0;
    if (_sourcePaused) {
      _sourcePaused = false;
      _subscription.resume();
    }
  }

  void _onError(Object error, StackTrace stackTrace) {
    _end();
    _controller.addError(error, stackTrace);
  }

  void _onDone() {
    _end();
    _controller.close();
  }

  void _end() {
    if (_closed.isCompleted) return;
    _closed.complete();
    if (_key case final key? when identical(_connections[key], _closed.future)) _connections.remove(key);
  }

  @override
  StreamSubscription<Uint8List> listen(void Function(Uint8List event)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      _controller.stream.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  // The rest: the socket.

  @override
  Encoding get encoding => _socket.encoding;

  @override
  set encoding(Encoding value) => _socket.encoding = value;

  @override
  void add(List<int> data) => _socket.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) => _socket.addError(error, stackTrace);

  @override
  Future<void> addStream(Stream<List<int>> stream) => _socket.addStream(stream);

  @override
  Future<void> close() {
    _end();
    return _socket.close();
  }

  @override
  Future<void> get done => _socket.done;

  @override
  Future<void> flush() => _socket.flush();

  @override
  void write(Object? object) => _socket.write(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) => _socket.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => _socket.writeCharCode(charCode);

  @override
  void writeln([Object? object = '']) => _socket.writeln(object);

  @override
  void destroy() {
    _end();
    _socket.destroy();
  }

  @override
  bool setOption(SocketOption option, bool enabled) => _socket.setOption(option, enabled);

  @override
  Uint8List getRawOption(RawSocketOption option) => _socket.getRawOption(option);

  @override
  void setRawOption(RawSocketOption option) => _socket.setRawOption(option);

  @override
  int get port => _socket.port;

  @override
  int get remotePort => _socket.remotePort;

  @override
  InternetAddress get address => _socket.address;

  @override
  InternetAddress get remoteAddress => _socket.remoteAddress;
}
