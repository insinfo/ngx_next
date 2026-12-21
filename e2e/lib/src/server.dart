import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Handles `/api/...` requests of an app (the local test backend of its
/// HttpClient calls). Returns false to answer 404.
typedef ApiHandler = Future<bool> Function(HttpRequest request, String path);

const _contentTypes = {
  'html': 'text/html; charset=utf-8',
  'js': 'text/javascript',
  'mjs': 'text/javascript',
  'wasm': 'application/wasm',
  'map': 'application/json',
  'css': 'text/css; charset=utf-8',
  'json': 'application/json',
  'png': 'image/png',
  'svg': 'image/svg+xml',
  'ico': 'image/x-icon',
};

/// Serves a compiled app: its static files, the `/api` backend, and its
/// pages, either `index.html` for every path without an extension (a
/// single-page app with path routing) or, with [ssrPort], the page rendered
/// by the app's SSR process.
class AppServer {
  AppServer._(this._server, this.dir, this.api, this.ssrPort);

  static Future<AppServer> start(Directory dir, {ApiHandler? api, int? ssrPort}) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final s = AppServer._(server, dir, api, ssrPort);
    server.listen(s._handle);
    return s;
  }

  final HttpServer _server;
  final Directory dir;
  ApiHandler? api;
  final int? ssrPort;
  final HttpClient _client = HttpClient();

  /// Requests of the browser, by path (to check which part files were
  /// loaded).
  final List<String> requests = [];

  /// Requests of the SSR server (its `HttpClient` calls to the API).
  final List<String> serverRequests = [];

  String get origin => 'http://127.0.0.1:${_server.port}';

  Future<void> close() async {
    _client.close(force: true);
    await _server.close(force: true);
  }

  /// The page of [path], as a static host configured as the Angular
  /// documentation says: the prerendered page of the route
  /// (`<route>/index.html`), else the client page (`index.csr.html` when
  /// the routes are prerendered, else `index.html`).
  File _page(String path) {
    final decoded = Uri.decodeComponent(path);
    if (!decoded.contains('..')) {
      final prerendered = File('${dir.path}${decoded.endsWith('/') ? decoded : '$decoded/'}index.html');
      if (prerendered.existsSync()) return prerendered;
    }
    final csr = File('${dir.path}/index.csr.html');
    return csr.existsSync() ? csr : File('${dir.path}/index.html');
  }

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path;
    // dart:io's HttpClient (the SSR server) identifies itself as `Dart/...`.
    final fromServer = request.headers.value(HttpHeaders.userAgentHeader)?.startsWith('Dart/') ?? false;
    (fromServer ? serverRequests : requests).add(path);
    final response = request.response;
    try {
      if (path.startsWith('/api/')) {
        if (api == null || !await api!(request, path.substring(4))) {
          response.statusCode = HttpStatus.notFound;
          response.headers.contentType = ContentType.json;
          response.write(jsonEncode({'error': 'not found', 'path': path}));
        }
        await response.close();
        return;
      }
      final last = path.split('/').last;
      final isPage = path == '/' || !last.contains('.') || last == 'index.html';
      if (isPage && ssrPort != null) {
        await _proxySsr(request);
        return;
      }
      final file = isPage ? _page(path) : File('${dir.path}${Uri.decodeComponent(path)}');
      if (path == '/favicon.ico' && !file.existsSync()) {
        response.statusCode = HttpStatus.noContent;
        await response.close();
        return;
      }
      if (path.contains('..') || !file.existsSync()) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }
      final type = _contentTypes[file.path.split('.').last];
      if (type != null) response.headers.set(HttpHeaders.contentTypeHeader, type);
      response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      await response.addStream(file.openRead());
      await response.close();
    } catch (e) {
      try {
        response.statusCode = HttpStatus.internalServerError;
        response.write('$e');
        await response.close();
      } catch (_) {
        // The response was already started.
      }
    }
  }

  Future<void> _proxySsr(HttpRequest request) async {
    final upstream = await _client.get('127.0.0.1', ssrPort!, request.uri.toString());
    upstream.headers.set('x-e2e-origin', origin);
    final r = await upstream.close();
    request.response.statusCode = r.statusCode;
    request.response.headers.contentType = ContentType.html;
    await request.response.addStream(r);
    await request.response.close();
  }
}

/// Writes [value] as the JSON response of [request].
Future<void> sendJson(HttpRequest request, Object? value, {int status = 200}) async {
  request.response.statusCode = status;
  request.response.headers.contentType = ContentType.json;
  request.response.write(jsonEncode(value));
}

/// The JSON body of [request].
Future<Object?> readJson(HttpRequest request) async => jsonDecode(await utf8.decoder.bind(request).join());
