// A minimal Chrome DevTools Protocol client for benchmark/three_way (dart:io
// only): starts a headless Chrome with a fresh profile, connects to its
// browser endpoint and drives one page target over a flat session.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A CDP command that failed, or an exception thrown by evaluated code.
class CdpException implements Exception {
  CdpException(this.message);
  final String message;

  @override
  String toString() => 'CdpException: $message';
}

/// A Chrome process with a fresh profile and a page attached over CDP.
class ChromeSession {
  ChromeSession._(this._process, this._profile, this._socket);

  final Process _process;
  final Directory _profile;
  final WebSocket _socket;
  final Map<int, Completer<Map<String, Object?>>> _pending = {};
  int _nextId = 1;
  String? _sessionId;

  /// Starts [chrome] headless with a fresh profile, plus [extraArgs], and
  /// attaches to a new blank page.
  static Future<ChromeSession> start(String chrome, {List<String> extraArgs = const []}) async {
    final profile = Directory.systemTemp.createTempSync('three_way_chrome_');
    final process = await Process.start(chrome, [
      '--headless=new',
      '--remote-debugging-port=0',
      '--user-data-dir=${profile.path}',
      '--no-first-run',
      '--no-default-browser-check',
      '--disable-extensions',
      '--disable-component-update',
      '--disable-sync',
      '--disable-default-apps',
      '--disable-background-networking',
      '--disable-background-timer-throttling',
      '--disable-renderer-backgrounding',
      '--disable-backgrounding-occluded-windows',
      '--window-size=1280,800',
      ...extraArgs,
      'about:blank',
    ]);
    process.stdout.drain<void>();
    process.stderr.drain<void>();
    // Chrome writes the port and the browser endpoint to DevToolsActivePort.
    final portFile = File('${profile.path}/DevToolsActivePort');
    final deadline = DateTime.now().add(const Duration(seconds: 30));
    List<String>? lines;
    while (DateTime.now().isBefore(deadline)) {
      if (portFile.existsSync()) {
        final l = portFile.readAsLinesSync();
        if (l.length >= 2 && l[1].isNotEmpty) {
          lines = l;
          break;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    if (lines == null) {
      process.kill();
      throw CdpException('Chrome did not open its DevTools port within 30 s');
    }
    final socket = await WebSocket.connect('ws://127.0.0.1:${lines[0]}${lines[1]}');
    final session = ChromeSession._(process, profile, socket);
    socket.listen(session._onMessage, onDone: session._onDone, onError: (Object _) => session._onDone());
    final target = await session.send('Target.createTarget', params: {'url': 'about:blank'}, browser: true);
    final attached = await session.send('Target.attachToTarget',
        params: {'targetId': target['targetId'], 'flatten': true}, browser: true);
    session._sessionId = attached['sessionId']! as String;
    return session;
  }

  void _onMessage(Object? data) {
    final message = jsonDecode(data! as String) as Map<String, Object?>;
    final id = message['id'];
    if (id is! int) return; // An event.
    final completer = _pending.remove(id);
    if (completer == null) return;
    final error = message['error'];
    if (error != null) {
      completer.completeError(CdpException(jsonEncode(error)));
    } else {
      completer.complete((message['result'] as Map<String, Object?>?) ?? const {});
    }
  }

  void _onDone() {
    for (final c in _pending.values) {
      c.completeError(CdpException('The DevTools connection closed'));
    }
    _pending.clear();
  }

  /// Sends [method] to the page (or, with [browser], to the browser).
  Future<Map<String, Object?>> send(String method, {Map<String, Object?> params = const {}, bool browser = false}) {
    final id = _nextId++;
    final completer = _pending[id] = Completer<Map<String, Object?>>();
    _socket.add(jsonEncode({
      'id': id,
      'method': method,
      'params': params,
      if (!browser && _sessionId != null) 'sessionId': _sessionId,
    }));
    return completer.future;
  }

  /// Evaluates [expression] in the page, awaiting a promise result, and
  /// returns its value (serialized by value).
  Future<Object?> evaluate(String expression, {Duration timeout = const Duration(minutes: 5)}) async {
    final r = await send('Runtime.evaluate', params: {
      'expression': expression,
      'awaitPromise': true,
      'returnByValue': true,
    }).timeout(timeout);
    final exception = r['exceptionDetails'] as Map<String, Object?>?;
    if (exception != null) {
      final ex = exception['exception'] as Map<String, Object?>?;
      throw CdpException('${ex?['description'] ?? ex?['value'] ?? exception['text']}');
    }
    return (r['result']! as Map<String, Object?>)['value'];
  }

  /// Navigates to [url] and waits until `expression` (a JavaScript
  /// expression) is truthy in the page.
  Future<void> navigateAndWait(String url, String expression, {Duration timeout = const Duration(seconds: 60)}) async {
    await send('Page.navigate', params: {'url': url});
    await evaluate(
        'new Promise((resolve, reject) => {'
        ' const end = Date.now() + ${timeout.inMilliseconds};'
        ' const poll = () => { let v; try { v = ($expression); } catch (e) {}'
        '  if (v) resolve(true); else if (Date.now() > end) reject(new Error("timeout waiting for: " + ${jsonEncode(expression)}));'
        '  else setTimeout(poll, 5); };'
        ' poll(); })',
        timeout: timeout + const Duration(seconds: 5));
  }

  /// The browser's product string (`HeadlessChrome/<version>`).
  Future<String> version() async => (await send('Browser.getVersion', browser: true))['product']! as String;

  /// Closes the browser and deletes its profile.
  Future<void> close() async {
    try {
      await send('Browser.close', browser: true).timeout(const Duration(seconds: 5));
    } on Object {
      // Killed below.
    }
    await _socket.close();
    _process.kill();
    await _process.exitCode;
    for (var i = 0; i < 10; i++) {
      try {
        _profile.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        // Chrome may still hold files of its profile for a moment.
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  }
}

/// A static file server for the benchmark outputs: no caching, and the
/// headers of a cross-origin isolated page (COOP/COEP), so that
/// `performance.now()` has 5 µs resolution instead of 100 µs.
class StaticServer {
  StaticServer._(this._server, this.root);

  final HttpServer _server;
  final Directory root;

  int get port => _server.port;

  static const _types = {
    'html': 'text/html; charset=utf-8',
    'js': 'text/javascript; charset=utf-8',
    'mjs': 'text/javascript; charset=utf-8',
    'css': 'text/css; charset=utf-8',
    'json': 'application/json',
    'wasm': 'application/wasm',
    'txt': 'text/plain; charset=utf-8',
  };

  static Future<StaticServer> start(Directory root) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final s = StaticServer._(server, root);
    server.listen(s._handle);
    return s;
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    var path = Uri.decodeComponent(request.uri.path);
    if (path.endsWith('/')) path = '${path}index.html';
    final file = File('${root.path}$path');
    if (path.contains('..') || !file.existsSync()) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    final headers = response.headers
      ..set(HttpHeaders.cacheControlHeader, 'no-store')
      ..set('Cross-Origin-Opener-Policy', 'same-origin')
      ..set('Cross-Origin-Embedder-Policy', 'require-corp');
    final type = _types[path.split('.').last];
    if (type != null) headers.set(HttpHeaders.contentTypeHeader, type);
    response.contentLength = file.lengthSync();
    await response.addStream(file.openRead());
    await response.close();
  }

  Future<void> close() => _server.close(force: true);
}
