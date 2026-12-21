// The static files of a dart:io server (StaticFiles), the port of
// serve-static and send, with a real HttpServer.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/ssr/io_static.dart';
import 'package:test/test.dart';

late Directory dir;
late HttpServer server;
StaticFiles files = StaticFiles('.');
final List<String> fallthroughs = [];

Future<HttpClientResponse> request(String path, {String method = 'GET', Map<String, String> headers = const {}}) async {
  final client = HttpClient();
  addTearDown(() => client.close(force: true));
  final r = await client.open(method, '127.0.0.1', server.port, path);
  r.followRedirects = false;
  headers.forEach(r.headers.set);
  return r.close();
}

Future<String> body(HttpClientResponse response) => response.transform(utf8.decoder).join();

void main() {
  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('ngx_static_');
    File('${dir.path}/main.js').writeAsStringSync('console.log(1);');
    File('${dir.path}/.secret').writeAsStringSync('secret');
    Directory('${dir.path}/media').createSync();
    File('${dir.path}/media/index.html').writeAsStringSync('<p>media</p>');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      if (await files.handle(r)) return;
      fallthroughs.add(r.uri.toString());
      r.response.statusCode = 299;
      await r.response.close();
    });
  });
  tearDownAll(() async {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  });
  setUp(() {
    fallthroughs.clear();
    files = StaticFiles(dir.path, maxAge: const Duration(days: 365), index: null, redirect: false);
  });

  test('serves a file with its headers (express.static of server.ts)', () async {
    final response = await request('/main.js');
    expect(response.statusCode, 200);
    expect(await body(response), 'console.log(1);');
    expect(response.headers.value('content-type'), 'text/javascript; charset=utf-8');
    expect(response.headers.value('cache-control'), 'public, max-age=31536000');
    expect(response.headers.value('accept-ranges'), 'bytes');
    expect(response.headers.value('etag'), startsWith('W/"f-'));
    expect(response.headers.value('last-modified'), isNotNull);
    expect(response.headers.contentLength, 15);
  });

  test('HEAD: the headers only', () async {
    final response = await request('/main.js', method: 'HEAD');
    expect(response.statusCode, 200);
    expect(response.headers.contentLength, 15);
    expect(await body(response), '');
  });

  test('304 when the client has the file', () async {
    final first = await request('/main.js');
    await body(first);
    final etag = first.headers.value('etag')!;
    final byTag = await request('/main.js', headers: {'if-none-match': etag});
    expect(byTag.statusCode, 304);
    expect(await body(byTag), '');
    final byDate = await request('/main.js', headers: {'if-modified-since': first.headers.value('last-modified')!});
    expect(byDate.statusCode, 304);
    await body(byDate);
    final noCache = await request('/main.js', headers: {'if-none-match': etag, 'cache-control': 'no-cache'});
    expect(noCache.statusCode, 200);
    await body(noCache);
  });

  test('412 when If-Match does not match', () async {
    final response = await request('/main.js', headers: {'if-match': '"other"'});
    expect(response.statusCode, 412);
    await body(response);
  });

  test('ranges: 206, and 416 when unsatisfiable', () async {
    final partial = await request('/main.js', headers: {'range': 'bytes=0-6'});
    expect(partial.statusCode, 206);
    expect(partial.headers.value('content-range'), 'bytes 0-6/15');
    expect(await body(partial), 'console');
    final suffix = await request('/main.js', headers: {'range': 'bytes=-3'});
    expect(await body(suffix), '1);');
    final unsatisfiable = await request('/main.js', headers: {'range': 'bytes=100-200'});
    expect(unsatisfiable.statusCode, 416);
    expect(unsatisfiable.headers.value('content-range'), 'bytes */15');
    await body(unsatisfiable);
  });

  test('leaves to the server: missing files, dot files, `..`, directories, other methods', () async {
    for (final (path, method) in [
      ('/missing.js', 'GET'),
      ('/.secret', 'GET'),
      ('/media/..%2Fmain.js', 'GET'),
      ('/media', 'GET'),
      ('/media/', 'GET'),
      ('/main.js', 'POST'),
      ('/%E0%A4%A', 'GET'),
    ]) {
      final response = await request(path, method: method);
      expect(response.statusCode, 299, reason: '$method $path');
      await body(response);
    }
    expect(fallthroughs, hasLength(7));
  });

  test('index and redirect (the defaults of express.static)', () async {
    files = StaticFiles(dir.path);
    final redirected = await request('/media');
    expect(redirected.statusCode, 301);
    expect(redirected.headers.value('location'), '/media/');
    await body(redirected);
    final index = await request('/media/');
    expect(index.statusCode, 200);
    expect(await body(index), '<p>media</p>');
  });

  test('errors without fallthrough', () async {
    files = StaticFiles(dir.path, fallthrough: false);
    final missing = await request('/missing.js');
    expect(missing.statusCode, 404);
    await body(missing);
    final post = await request('/main.js', method: 'POST');
    expect(post.statusCode, 405);
    expect(post.headers.value('allow'), 'GET, HEAD');
    await body(post);
    final traversal = await request('/media/..%2Fmain.js');
    expect(traversal.statusCode, 403);
    await body(traversal);
  });
}
