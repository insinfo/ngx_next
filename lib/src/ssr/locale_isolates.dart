// The server applications of the locales of a localized application, each
// in its own isolate of the server (the Dart counterpart of the CLI's
// `<locale>/main.server.mjs`, which the engine imports when the first request
// of the locale comes).
//
// The translations of a Dart program are constants of its compilation
// (`-Dngx.locale`), and the messages are static fields of the views,
// initialized once per isolate: one isolate cannot render two locales. The
// server of a localized application (`ngx build` with `localize` and
// `"outputMode": "server"`) is compiled once with all the translations and
// `-Dngx.i18nLocalePerIsolate=true`; the entry point of a locale in the
// manifest of the engine ([spawnLocaleServerApp]) starts an isolate of the
// same isolate group, which selects the translations, the locale data and
// the manifest of its locale ([runLocaleServerApp]) and renders the requests
// of the locale. The engine, the server of "ssr.entry" and its static files
// stay in the main isolate; a request goes to the isolate of its locale as
// messages (its URL, headers, body chunks, abort), and so does the response
// (status, headers, body chunks, cancellation, back pressure).
//
// The isolates are of the same group: the messages are not serialized (the
// strings of the pages are shared, byte chunks are transferred), and the
// `requestContext` of a request and the hooks of the engine are sent as they
// are (they must be sendable between isolates: no sockets, ports or native
// resources). The global error handlers (`io_errors.dart`) are attached in
// the isolates of the locales when they are in the main isolate.
import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import '../core/i18n/i18n.dart' show i18nLocalePerIsolate, setIsolateI18nLocale;
import '../localize/localize.dart' show $localize;
import 'app.dart';
import 'engine_support.dart';
import 'fetch.dart';
import 'io_errors.dart';

/// The message an isolate of a locale starts with.
typedef LocaleServerAppStart = (SendPort, bool);

/// Starts the isolate of the server application of [locale], whose
/// [entryPoint] calls [runLocaleServerApp] (the entry point of the locale in
/// the manifest of the engine).
Future<EntryPointExports> spawnLocaleServerApp(String locale, void Function(LocaleServerAppStart start) entryPoint) async {
  // The ports do not keep the server alive (its sockets do), and their
  // messages are handled in the zone of the engine.
  final zone = Zone.current;
  final fromWorker = RawReceivePort(null, 'ngx ssr $locale')..keepIsolateAlive = false;
  final errors = RawReceivePort(null, 'ngx ssr $locale errors')..keepIsolateAlive = false;
  final connection = _WorkerConnection(locale);
  fromWorker.handler = (Object? message) => zone.runUnaryGuarded(connection._onMessage, message);
  errors.handler = (Object? message) => zone.runUnaryGuarded(connection._onIsolateError, message);
  try {
    await Isolate.spawn<LocaleServerAppStart>(entryPoint, (fromWorker.sendPort, nodeGlobalErrorHandlersAttached),
        errorsAreFatal: false, onError: errors.sendPort, debugName: 'ngx ssr $locale');
  } catch (_) {
    fromWorker.close();
    errors.close();
    rethrow;
  }
  await connection.ready;
  return EntryPointExports(
    getOrCreateAngularServerApp: ({bool allowStaticRouteRender = false, Hooks? hooks}) =>
        connection.getOrCreate(allowStaticRouteRender, hooks),
    destroyAngularServerApp: connection.destroy,
  );
}

/// Runs the server application of [locale] in the isolate started by
/// [spawnLocaleServerApp]: selects its translations, registers its locale
/// data ([registerLocaleData]) and sets its [manifest], then answers the
/// requests of the main isolate.
void runLocaleServerApp(LocaleServerAppStart start,
    {required String locale,
    required AngularAppManifest Function() manifest,
    void Function()? registerLocaleData}) {
  final (toMain, attached) = start;
  if (attached) attachNodeGlobalErrorHandlers();
  runWithGlobalErrorHandlers(() {
    // Before any message of a view is read. (A program compiled without
    // `-Dngx.i18nLocalePerIsolate=true` keeps the translations of its
    // compilation.)
    if (i18nLocalePerIsolate) setIsolateI18nLocale(locale);
    $localize.locale = locale;
    registerLocaleData?.call();
    setAngularAppManifest(manifest());
    _Worker(toMain).start();
  });
}

// Messages of the main isolate to an isolate of a locale (lists, the kind
// first):
//   ['create', allowStaticRouteRender, hooks]   getOrCreateAngularServerApp
//   ['destroy']                                destroyAngularServerApp
//   ['request', id, method, url, headers, referrer, hasBody, context, aborted, reason]
//   ['body', id, TransferableTypedData] ['bodyEnd', id] ['bodyError', id, message]
//   ['abort', id, reason]
//   ['pause', id] ['resume', id] ['cancel', id]  the body of the response
// and back:
//   [SendPort]                                 ready
//   ['response', id, null]                     no route
//   ['response', id, status, statusText, headers, hasBody]
//   ['chunk', id, TransferableTypedData] ['end', id]
//   ['failed', id, error, stackTrace]          `handle` failed
//   ['bodyFailed', id, error, stackTrace]      the body of the response failed
//   ['requestPause', id] ['requestResume', id] ['requestCancel', id]  the body of the request

/// The headers as sendable values: name and values.
List<Object> _headersToMessage(Headers headers) => [
      for (final MapEntry(key: name, value: value) in headers.entries()) [name, value],
    ];

Headers _headersFromMessage(Object? message) {
  final headers = Headers();
  for (final entry in (message! as List<Object?>).cast<List<Object?>>()) {
    headers.append(entry[0]! as String, entry[1]! as String);
  }
  return headers;
}

TransferableTypedData _transferable(List<int> chunk) =>
    TransferableTypedData.fromList([chunk is TypedData ? chunk as TypedData : Uint8List.fromList(chunk)]);

/// [error] and [stackTrace] as they can be sent: as they are, else as text.
List<Object?> _sendableError(Object error, StackTrace stackTrace) {
  try {
    // A probe: what cannot be sent fails here.
    final probe = RawReceivePort();
    try {
      probe.sendPort.send(error);
    } finally {
      probe.close();
    }
    return [error, stackTrace.toString()];
  } catch (_) {
    return [RemoteError('$error', '$stackTrace'), stackTrace.toString()];
  }
}

/// The main isolate's end of the isolate of a locale.
class _WorkerConnection {
  _WorkerConnection(this.locale);

  final String locale;
  final Completer<void> _ready = Completer<void>();
  late SendPort _toWorker;
  _RemoteServerApp? _app;
  int _nextId = 0;
  final Map<int, _PendingRequest> _requests = {};

  Future<void> get ready => _ready.future;

  ServerAppHandler getOrCreate(bool allowStaticRouteRender, Hooks? hooks) {
    final app = _app;
    if (app != null) return app;
    _toWorker.send(['create', allowStaticRouteRender, hooks]);
    return _app = _RemoteServerApp(this);
  }

  void destroy() {
    _app = null;
    _toWorker.send(const ['destroy']);
  }

  /// An error nobody handled in the isolate (the global error handlers are
  /// not attached there): an error nobody handled in the main isolate, as if
  /// the locale were rendered there.
  void _onIsolateError(Object? message) {
    final [error, stackTrace] = message! as List<Object?>;
    Zone.current.handleUncaughtError(RemoteError('$error', '$stackTrace'), StackTrace.fromString('$stackTrace'));
  }

  void _onMessage(Object? message) {
    if (message is SendPort) {
      _toWorker = message;
      _ready.complete();
      return;
    }
    final list = message! as List<Object?>;
    final id = list[1]! as int;
    final pending = _requests[id];
    if (pending == null) return;
    switch (list[0]) {
      case 'response':
        pending.onResponse(list);
      case 'chunk':
        pending.body?.add((list[2]! as TransferableTypedData).materialize().asUint8List());
      case 'end':
        _requests.remove(id);
        pending.close();
      case 'failed':
        _requests.remove(id);
        pending.fail(list[2]!, StackTrace.fromString(list[3]! as String));
      case 'bodyFailed':
        _requests.remove(id);
        pending.body?.addError(list[2]!, StackTrace.fromString(list[3]! as String));
        pending.close();
      case 'requestPause':
        pending.requestBody?.pause();
      case 'requestResume':
        pending.requestBody?.resume();
      case 'requestCancel':
        unawaited(pending.requestBody?.cancel());
    }
  }

  Future<Response?> handle(Request request, Object? requestContext) {
    final id = _nextId++;
    final pending = _requests[id] = _PendingRequest(this, id);
    try {
      _toWorker.send([
        'request',
        id,
        request.method,
        request.url.toString(),
        _headersToMessage(request.headers),
        request.referrer,
        request.body != null,
        requestContext,
        request.signal.aborted,
        request.signal.reason?.toString(),
      ]);
    } catch (error, stackTrace) {
      // A request context that cannot be sent to the isolate.
      _requests.remove(id);
      return Future.error(error, stackTrace);
    }
    if (request.body case final body?) {
      pending.requestBody = body.listen(
        (chunk) => _toWorker.send(['body', id, _transferable(chunk)]),
        onError: (Object error) => _toWorker.send(['bodyError', id, '$error']),
        onDone: () => _toWorker.send(['bodyEnd', id]),
        cancelOnError: true,
      );
    }
    if (!request.signal.aborted) {
      void abort() => _toWorker.send(['abort', id, request.signal.reason?.toString()]);
      request.signal.addListener(abort);
      pending.removeAbortListener = () => request.signal.removeListener(abort);
    }
    return pending.response.future;
  }
}

/// A request sent to the isolate of a locale, until its response is read.
class _PendingRequest {
  _PendingRequest(this._connection, this.id);

  final _WorkerConnection _connection;
  final int id;
  final Completer<Response?> response = Completer<Response?>();
  StreamController<List<int>>? body;
  StreamSubscription<List<int>>? requestBody;
  void Function()? removeAbortListener;

  void onResponse(List<Object?> message) {
    if (message[2] == null) {
      _connection._requests.remove(id);
      _done();
      response.complete(null);
      return;
    }
    final hasBody = message[5]! as bool;
    if (hasBody) {
      body = StreamController<List<int>>(
        onPause: () => _connection._toWorker.send(['pause', id]),
        onResume: () => _connection._toWorker.send(['resume', id]),
        onCancel: () {
          if (_connection._requests.remove(id) != null) _connection._toWorker.send(['cancel', id]);
          _done();
        },
      );
    } else {
      _connection._requests.remove(id);
      _done();
    }
    response.complete(Response(
        body?.stream,
        ResponseOptions(
            status: message[2]! as int,
            statusText: message[3]! as String,
            headers: _headersFromMessage(message[4]))));
  }

  void fail(Object error, StackTrace stackTrace) {
    _done();
    if (!response.isCompleted) {
      response.completeError(error, stackTrace);
    } else {
      body?.addError(error, stackTrace);
      unawaited(body?.close());
    }
  }

  void close() {
    _done();
    unawaited(body?.close());
  }

  void _done() {
    removeAbortListener?.call();
    removeAbortListener = null;
  }
}

/// The server application of a locale, in its isolate.
class _RemoteServerApp implements ServerAppHandler {
  _RemoteServerApp(this._connection);

  final _WorkerConnection _connection;

  @override
  Future<Response?> handle(Request request, [Object? requestContext]) => _connection.handle(request, requestContext);
}

/// The isolate's end: the requests of the main isolate, answered by the
/// server application of the locale.
class _Worker {
  _Worker(this._toMain);

  final SendPort _toMain;
  final ReceivePort _fromMain = ReceivePort();
  AngularServerAppOptions _options = const AngularServerAppOptions();
  final Map<int, _WorkerRequest> _requests = {};

  void start() {
    _fromMain.listen(_onMessage);
    _toMain.send(_fromMain.sendPort);
  }

  void _onMessage(Object? message) {
    final list = message! as List<Object?>;
    switch (list[0]) {
      case 'create':
        _options = AngularServerAppOptions(allowStaticRouteRender: list[1]! as bool, hooks: list[2] as Hooks?);
        return;
      case 'destroy':
        destroyAngularServerApp();
        return;
      case 'request':
        _handle(list);
        return;
    }
    final request = _requests[list[1]! as int];
    if (request == null) return;
    switch (list[0]) {
      case 'body':
        request.body?.add((list[2]! as TransferableTypedData).materialize().asUint8List());
      case 'bodyEnd':
        unawaited(request.body?.close());
      case 'bodyError':
        request.body
          ?..addError(StateError(list[2]! as String))
          ..close();
      case 'abort':
        request.abort.abort(list[2] ?? AbortError('This operation was aborted'));
      case 'pause':
        request.responseBody?.pause();
      case 'resume':
        request.responseBody?.resume();
      case 'cancel':
        _requests.remove(request.id);
        unawaited(request.responseBody?.cancel());
    }
  }

  Future<void> _handle(List<Object?> message) async {
    final id = message[1]! as int;
    final abort = AbortController();
    final hasBody = message[6]! as bool;
    final workerRequest = _requests[id] = _WorkerRequest(id, abort);
    // Aborted before it was sent.
    if (message[8]! as bool) abort.abort(message[9] ?? AbortError('This operation was aborted'));
    if (hasBody) {
      workerRequest.body = StreamController<List<int>>(
        onPause: () => _toMain.send(['requestPause', id]),
        onResume: () => _toMain.send(['requestResume', id]),
        onCancel: () => _toMain.send(['requestCancel', id]),
      );
    }
    final request = Request(Uri.parse(message[3]! as String),
        method: message[2]! as String,
        headers: _headersFromMessage(message[4]),
        referrer: message[5]! as String,
        body: workerRequest.body?.stream,
        signal: abort.signal);
    final Response? response;
    try {
      response = await getOrCreateAngularServerApp(_options).handle(request, message[7]);
    } catch (error, stackTrace) {
      _requests.remove(id);
      _toMain.send(['failed', id, ..._sendableError(error, stackTrace)]);
      return;
    }
    if (response == null) {
      _requests.remove(id);
      _toMain.send(['response', id, null]);
      return;
    }
    final body = response.body;
    _toMain.send([
      'response',
      id,
      response.status,
      response.statusText,
      _headersToMessage(response.headers),
      body != null,
    ]);
    if (body == null) {
      _requests.remove(id);
      return;
    }
    if (!_requests.containsKey(id)) return;
    workerRequest.responseBody = body.listen(
      (chunk) => _toMain.send(['chunk', id, _transferable(chunk)]),
      onError: (Object error, StackTrace stackTrace) {
        _requests.remove(id);
        unawaited(workerRequest.responseBody?.cancel());
        _toMain.send(['bodyFailed', id, ..._sendableError(error, stackTrace)]);
      },
      onDone: () {
        _requests.remove(id);
        _toMain.send(['end', id]);
      },
    );
  }
}

/// A request in the isolate of a locale.
class _WorkerRequest {
  _WorkerRequest(this.id, this.abort);

  final int id;
  final AbortController abort;
  StreamController<List<int>>? body;
  StreamSubscription<List<int>>? responseBody;
}
