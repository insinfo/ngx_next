@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/paths.dart';
import 'package:ngx_next/src/cli/project_config.dart';
import 'package:ngx_next/src/cli/serve/dev_server.dart';
import 'package:ngx_next/src/cli/serve/proxy.dart';
import 'package:ngx_next/src/cli/serve/self_signed.dart';
import 'package:test/test.dart';

import 'serve_test_utils.dart';

ProxyRule rule(String context, [Map<String, Object?> options = const {}]) =>
    parseProxyConfig({
      context: {'target': 'http://localhost:3000', ...options},
    }).single;

void main() {
  group('contexts', () {
    void check(String context, {List<String> yes = const [], List<String> no = const []}) {
      final r = rule(context);
      for (final url in yes) {
        expect(r.matches(Uri.parse(url)), isTrue, reason: '$context $url');
      }
      for (final url in no) {
        expect(r.matches(Uri.parse(url)), isFalse, reason: '$context $url');
      }
    }

    test('a plain key is a prefix', () {
      check('/api', yes: ['/api', '/api/x', '/apis', '/api?x=1'], no: ['/', '/x/api']);
    });

    test('a key starting with ^ is a regular expression on the path and query', () {
      check(r'^/api/\d+\?v=2$', yes: ['/api/12?v=2'], no: ['/api/12', '/api/x?v=2']);
    });

    test('globs', () {
      check('/api/**', yes: ['/api', '/api/', '/api/a/b?q=/x/y', '/api/a'], no: ['/apis', '/api/.git/a', '/x']);
      check('/api/*', yes: ['/api/a', '/api/a?q=b/c'], no: ['/api', '/api/a/b', '/api/.env']);
      check('/**/*.json', yes: ['/a.json', '/a/b/c.json'], no: ['/a.js']);
      check('/{api,auth}/**', yes: ['/api/x', '/auth'], no: ['/other/x']);
      check('/v[12]/?', yes: ['/v1/a', '/v2/b'], no: ['/v3/a', '/v1/ab']);
      check('/v[!1]/a', yes: ['/v2/a'], no: ['/v1/a']);
      check('!/app/**', yes: ['/api'], no: ['/app/x']);
    });
  });

  group('target URL', () {
    String target(Map<String, Object?> options, String url) => '${rule('/', options).targetOf(Uri.parse(url))}';

    test('keeps the path and the query', () {
      expect(target({}, '/api/a%20b?x=%2F&y'), 'http://localhost:3000/api/a%20b?x=%2F&y');
      expect(target({'target': 'https://example.com'}, '/a'), 'https://example.com/a');
      expect(target({'target': 'ws://example.com:81'}, '/a'), 'http://example.com:81/a');
    });

    test('prepends the path of the target', () {
      expect(target({'target': 'http://h/base/'}, '/a?b'), 'http://h/base/a?b');
      expect(target({'target': 'http://h/base', 'prependPath': false}, '/a'), 'http://h/a');
      expect(target({'target': 'http://h/base?k=1', 'ignorePath': true}, '/a'), 'http://h/base?k=1');
    });

    test('pathRewrite replaces the first pattern that matches', () {
      final options = {
        'pathRewrite': {r'^/old/(\w+)': r'/new/$1/$&', '^/api': '', 'x': 'y'},
      };
      expect(target(options, '/old/a/b'), 'http://localhost:3000/new/a//old/a/b');
      expect(target(options, '/api/x'), 'http://localhost:3000/x');
      expect(target(options, '/api'), 'http://localhost:3000/');
      expect(target(options, '/x/x'), 'http://localhost:3000/y/x');
    });
  });

  group('configuration', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('ngx_proxy_'));
    tearDown(() => dir.deleteSync(recursive: true));

    List<ProxyRule> load(String source, {String name = 'proxy.conf.json'}) {
      final file = File('${dir.path}/$name')..writeAsStringSync(source);
      return loadProxyConfig(file.path);
    }

    test('an object, with comments, trailing commas and the URL shorthand', () {
      final rules = load('''
{
  // Comment with "quotes", and a comma,
  "/a": "http://localhost:1//x", /* block
  comment */
  "/b": {"target": {"host": "h", "port": 2, "protocol": "https:"}, "secure": false,},
}
''');
      expect([for (final r in rules) (r.context, '${r.target}', r.secure)],
          [('/a', 'http://localhost:1//x', true), ('/b', 'https://h:2', false)]);
    });

    test('a list with contexts', () {
      final rules = load('[{"context": ["/a", "/b"], "target": "http://x", "ws": true}, {"context": "/c", "target": "wss://y"}]');
      expect([for (final r in rules) (r.context, r.ws)], [('/a', true), ('/b', true), ('/c', true)]);
    });

    test('errors', () {
      Matcher fails(String text) => throwsA(isA<FormatException>().having((e) => e.message, 'message', contains(text)));
      expect(() => load('{"/a": '), fails('contains parse errors'));
      expect(() => load('{}', name: 'proxy.conf.js'), fails('JavaScript files are not supported'));
      expect(() => loadProxyConfig('${dir.path}/none.json'), fails('does not exist'));
      expect(() => load('3'), fails('expected an object or a list'));
      expect(() => load('[{"target": "http://x"}]'), fails('needs a "context"'));
      expect(() => load('{"/a": {}}'), fails('"/a" needs a "target"'));
      expect(() => load('{"/a": "localhost:3000"}'), fails('invalid target "localhost:3000"'));
      expect(() => load('{"/a": {"target": "http://x", "changeOrign": true}}'), fails('unknown option "changeOrign"'));
      expect(() => load('{"/a": {"target": "http://x", "ws": 1}}'), fails('"ws" must be a boolean'));
      expect(() => load('{"^(": "http://x"}'), fails('invalid pattern'));
    });

    test('stripJsonComments keeps offsets and strings', () {
      const source = '{"a": "// no, /* */ \\" //",\n/* x,\n y */ "b": [1, 2, ], // end\n}';
      final stripped = stripJsonComments(source);
      expect(stripped.length, source.length);
      expect('\n'.allMatches(stripped).length, '\n'.allMatches(source).length);
      expect(jsonDecode(stripped), {
        'a': '// no, /* */ " //',
        'b': [1, 2],
      });
    });

    test('ngx.json has the options of serve', () {
      File('${dir.path}/ngx.json').writeAsStringSync(jsonEncode({
        'serve': {'port': 5000, 'proxyConfig': 'proxy.json'},
        'configurations': {
          'secure': {
            'serve': {'ssl': true, 'port': 5001},
          },
          'bad': {
            'serve': {'prot': 1},
          },
        },
      }));
      final plain = loadServeSettings(dir.path, configurations: ['development']);
      expect((plain.port, plain.proxyConfig, plain.ssl), (5000, 'proxy.json', null));
      final secure = loadServeSettings(dir.path, configurations: ['secure']);
      expect((secure.port, secure.proxyConfig, secure.ssl), (5001, 'proxy.json', true));
      expect(() => loadServeSettings(dir.path, configurations: ['bad']), throwsFormatException);
      expect(loadStyleOptions(dir.path).minify, isFalse);
    });
  });

  group('dev server', () {
    late Directory dir;
    late HttpServer backend;
    late DevServer server;
    late Uri url;
    late HttpClient client;

    Future<void> start(Map<String, Object?> Function(int port) config, {SecurityContext? tls}) async {
      dir = createTempProject();
      client = HttpClient();
      backend = await HttpServer.bind('127.0.0.1', 0);
      backend.listen((request) async {
        final response = request.response;
        switch (request.uri.path) {
          case '/api/ws':
            final socket = await WebSocketTransformer.upgrade(request);
            socket.listen((m) => socket.add('echo $m'), onDone: socket.close);
            return;
          case '/api/stream':
            response.headers.contentType = ContentType('text', 'event-stream');
            response.bufferOutput = false;
            response.write('data: 1\n\n');
            await response.flush();
            return; // Stays open.
          case '/api/redirect':
            response.statusCode = 302;
            response.headers.set('location', 'http://127.0.0.1:${backend.port}/next?a=1');
          case '/api/cookies':
            response.headers
              ..add('set-cookie', 'a=1; Domain=back.end; Path=/api')
              ..add('set-cookie', 'b=2; Domain=other; Path=/');
          case '/api/gzip':
            response.headers
              ..set('content-encoding', 'gzip')
              ..set('content-type', 'text/plain');
            response.add(gzip.encode(utf8.encode('zipped')));
          default:
            final body = await utf8.decodeStream(request);
            final headers = <String, Object?>{};
            request.headers.forEach((name, values) => headers[name] = values.join(','));
            response.headers.contentType = ContentType.json;
            response.statusCode = request.uri.path.endsWith('/missing') ? 404 : 200;
            response.write(jsonEncode(
                {'method': request.method, 'url': '${request.uri}', 'body': body, 'headers': headers}));
        }
        await response.close();
      });
      server = DevServer(
        config: ServeConfig(
            root: dir.path,
            webDir: normalizePath('${dir.path}/web'),
            entry: normalizePath('${dir.path}/web/main.dart'),
            host: '127.0.0.1',
            port: 0,
            securityContext: tls),
        buildStep: FakeBuildStep(),
        compiler: FakeCompiler(),
        logger: const ServeLogger(quiet: true),
        watch: false,
        proxy: DevProxy(parseProxyConfig(config(backend.port))),
      );
      url = await server.start();
    }

    tearDown(() async {
      client.close(force: true);
      await server.close();
      await backend.close(force: true);
      dir.deleteSync(recursive: true);
    });

    Future<(int, HttpHeaders, String)> request(String path,
        {String method = 'GET', Map<String, String> headers = const {}, String? body}) async {
      final out = await client.openUrl(method, url.resolve(path));
      out.followRedirects = false;
      headers.forEach(out.headers.set);
      if (body != null) out.write(body);
      final response = await out.close();
      return (response.statusCode, response.headers, await utf8.decodeStream(response));
    }

    test('forwards the method, the URL, the headers and the body', () async {
      await start((port) => {'/api': 'http://127.0.0.1:$port'});
      final (status, headers, body) = await request('/api/items?x=1&y=a%20b',
          method: 'POST', headers: {'x-custom': 'v', 'content-type': 'text/plain', 'user-agent': 'test'}, body: 'hello');
      expect(status, 200);
      expect(headers.contentType?.mimeType, 'application/json');
      final json = jsonDecode(body) as Map;
      expect((json['method'], json['url'], json['body']), ('POST', '/api/items?x=1&y=a%20b', 'hello'));
      final sent = json['headers'] as Map;
      expect((sent['x-custom'], sent['user-agent'], sent['host']), ('v', 'test', '127.0.0.1:${url.port}'));
      expect(sent, isNot(contains('x-forwarded-for')));
      expect((await request('/api/missing')).$1, 404);
      // Everything else is served from web/.
      expect((await request('/styles.css')).$3, 'body { color: red; }\n');
      expect((await request('/todos', headers: htmlAccept)).$3, contains('<app-root>'));
    });

    test('changeOrigin, headers, auth and xfwd', () async {
      await start((port) => {
            '/api': {
              'target': 'http://127.0.0.1:$port',
              'changeOrigin': true,
              'headers': {'X-Extra': 'e'},
              'auth': 'user:pass',
              'xfwd': true,
            },
          });
      final sent = (jsonDecode((await request('/api')).$3) as Map)['headers'] as Map;
      expect(sent['host'], '127.0.0.1:${backend.port}');
      expect(sent['x-extra'], 'e');
      expect(sent['authorization'], 'Basic ${base64Encode(utf8.encode('user:pass'))}');
      expect(sent['x-forwarded-for'], '127.0.0.1');
      expect(sent['x-forwarded-proto'], 'http');
      expect(sent['x-forwarded-host'], '127.0.0.1:${url.port}');
    });

    test('rewrites redirects and cookies', () async {
      await start((port) => {
            '/api': {
              'target': 'http://127.0.0.1:$port',
              'autoRewrite': true,
              'cookieDomainRewrite': {'back.end': 'localhost', '*': ''},
              'cookiePathRewrite': {'/api': '/'},
            },
          });
      final (status, headers, _) = await request('/api/redirect');
      expect((status, headers.value('location')), (302, '${url.resolve('/next?a=1')}'));
      expect((await request('/api/cookies')).$2['set-cookie'], ['a=1; Domain=localhost; Path=/', 'b=2; Path=/']);
    });

    test('keeps compressed answers', () async {
      await start((port) => {'/api': 'http://127.0.0.1:$port'});
      final (_, headers, body) = await request('/api/gzip');
      expect(body, 'zipped');
      expect(headers.value('content-encoding'), 'gzip');
    });

    test('does not buffer event streams', () async {
      await start((port) => {'/api': 'http://127.0.0.1:$port'});
      final response = await (await client.getUrl(url.resolve('/api/stream'))).close();
      expect(await utf8.decoder.bind(response).first, 'data: 1\n\n');
    });

    test('forwards WebSockets when asked to', () async {
      await start((port) => {
            '/live': {
              'target': 'http://127.0.0.1:$port',
              'ws': true,
              'pathRewrite': {'^/live': '/api'},
            },
            '/api': 'http://127.0.0.1:$port',
          });
      final socket = await WebSocket.connect('ws://127.0.0.1:${url.port}/live/ws');
      final messages = StreamIterator<Object?>(socket);
      socket.add('1');
      await messages.moveNext();
      expect(messages.current, 'echo 1');
      socket.add('x' * 200000);
      await messages.moveNext();
      expect((messages.current! as String).length, 200005);
      await socket.close();
      expect(await messages.moveNext(), isFalse);
      await expectLater(WebSocket.connect('ws://127.0.0.1:${url.port}/api/ws'), throwsA(isA<WebSocketException>()));
    });

    test('answers 502 when the target cannot be reached', () async {
      final free = await ServerSocket.bind('127.0.0.1', 0);
      final port = free.port;
      await free.close();
      await start((_) => {'/api': 'http://127.0.0.1:$port'});
      expect((await request('/api')).$1, 502);
      expect((await request('/styles.css')).$1, 200);
    });

    test('serves HTTPS with a self-signed certificate', () async {
      final certificates = Directory.systemTemp.createTempSync('ngx_ssl_');
      addTearDown(() => certificates.deleteSync(recursive: true));
      final files = selfSignedCertificate(certificates.path, ['127.0.0.1']);
      await start((port) => {
            '/api': {'target': 'http://127.0.0.1:$port', 'xfwd': true},
          },
          tls: SecurityContext()
            ..useCertificateChain(files.certificate)
            ..usePrivateKey(files.key));
      expect(url.scheme, 'https');
      // A client that trusts it verifies the signature and the host name.
      client = HttpClient(context: SecurityContext()..setTrustedCertificates(files.certificate));
      expect((await request('/styles.css')).$1, 200);
      final sent = (jsonDecode((await request('/api')).$3) as Map)['headers'] as Map;
      expect(sent['x-forwarded-proto'], 'https');
      // Other clients do not accept it.
      final other = HttpClient();
      await expectLater(other.getUrl(url), throwsA(isA<HandshakeException>()));
      other.close(force: true);
    });
  });

  group('self-signed certificates', () {
    test('sha256', () {
      String hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
      expect(hex(sha256(const [])), 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
      expect(hex(sha256(utf8.encode('abc'))), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
      expect(hex(sha256(utf8.encode('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'))),
          '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1');
    });

    test('are cached until they expire or the hosts change', () {
      final dir = Directory.systemTemp.createTempSync('ngx_ssl_');
      addTearDown(() => dir.deleteSync(recursive: true));
      String read(CertificateFiles f) => File(f.certificate).readAsStringSync();
      final now = DateTime.utc(2026, 1, 1);
      final first = read(selfSignedCertificate(dir.path, ['a.test'], now: now));
      expect(read(selfSignedCertificate(dir.path, ['a.test'], now: now.add(const Duration(days: 20)))), first);
      final second = read(selfSignedCertificate(dir.path, ['b.test'], now: now));
      expect(second, isNot(first));
      expect(read(selfSignedCertificate(dir.path, ['b.test'], now: now.add(const Duration(days: 29, hours: 12)))),
          isNot(second));
      if (!Platform.isWindows) {
        expect(File(joinPath(dir.path, 'key.pem')).statSync().mode & 0x1ff, 0x180);
      }
    });
  });
}
