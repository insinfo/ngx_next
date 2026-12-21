// Ports of the specs of the Node adapter of @angular/ssr
// (angular-cli/packages/angular/ssr/node/test, 22.3.0) to the dart:io
// adapter: request_spec.ts (createRequestUrl), request_http1_spec.ts
// (createWebRequestFromNodeRequest) and response_http1_spec.ts
// (writeResponseToNodeResponse), with a real HttpServer and raw sockets.
//
// Not ported: the cases of Express's `originalUrl` (dart:io has no such
// request property), of an empty or missing request target (dart:io does
// not receive such requests), of an `IncomingMessage` already aborted
// (dart:io has no such state) and the HTTP/2 specs (dart:io serves
// HTTP/1.1).
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/ssr/fetch.dart';
import 'package:ngx_next/src/ssr/io.dart';
import 'package:ngx_next/src/ssr/io_connections.dart';
import 'package:ngx_next/src/ssr/validation.dart';
import 'package:test/test.dart';

late HttpServer server;
late StreamIterator<HttpRequest> requests;

/// Sends [raw] (an HTTP/1.1 request) on a new connection: the socket.
Future<Socket> sendRaw(String raw) async {
  final socket = await Socket.connect(InternetAddress.loopbackIPv4, server.port);
  socket.add(utf8.encode(raw));
  await socket.flush();
  return socket;
}

/// The next request of the server.
Future<HttpRequest> nextRequest() async {
  if (!await requests.moveNext()) throw StateError('The server is closed.');
  return requests.current;
}

/// The request [raw], as the server receives it; its response is closed
/// unless [keepOpen].
Future<HttpRequest> receive(String raw, {bool keepOpen = false}) async {
  final socket = await sendRaw(raw);
  final request = await nextRequest();
  addTearDown(socket.destroy);
  if (!keepOpen) unawaited(request.response.close().catchError((Object _) {}));
  return request;
}

String get_(String path, {Map<String, String> headers = const {'host': 'localhost:8080'}}) =>
    'GET $path HTTP/1.1\r\n${[for (final e in headers.entries) '${e.key}: ${e.value}\r\n'].join()}\r\n';

void main() {
  setUpAll(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    requests = StreamIterator(server);
  });
  tearDownAll(() => server.close(force: true));

  group('createRequestUrl', () {
    Future<String> requestUrl(String path, Map<String, String> headers,
        {Set<String> trusted = const {}, bool secure = false}) async {
      final request = await receive(get_(path, headers: headers));
      return createRequestUrl(request, trusted, secure: secure).toString();
    }

    test('should create a http URL with hostname and port from the host header', () async {
      expect(await requestUrl('/test', {'host': 'localhost:8080'}), 'http://localhost:8080/test');
    });

    test('should create a https URL when the socket is encrypted', () async {
      expect(await requestUrl('/test', {'host': 'example.com'}, secure: true), 'https://example.com/test');
    });

    test('should preserve query parameters in the URL path', () async {
      expect(await requestUrl('/test?a=1', {'host': 'example.com'}, secure: true), 'https://example.com/test?a=1');
    });

    test('should treat a protocol-relative value in "url" as part of the path', () async {
      expect(await requestUrl('//example.com/test', {'host': 'localhost:8080'}), 'http://localhost:8080//example.com/test');
    });

    test('should prioritize "x-forwarded-host" and "x-forwarded-proto" headers', () async {
      expect(
          await requestUrl(
              '/test', {'host': 'localhost:8080', 'x-forwarded-host': 'example.com', 'x-forwarded-proto': 'https'},
              trusted: normalizeTrustProxyHeaders(true)),
          'https://example.com/test');
    });

    test('should use "x-forwarded-port" header for the port', () async {
      expect(
          await requestUrl(
              '/test',
              {
                'host': 'localhost:8080',
                'x-forwarded-host': 'example.com',
                'x-forwarded-proto': 'https',
                'x-forwarded-port': '8443',
              },
              trusted: normalizeTrustProxyHeaders(true)),
          'https://example.com:8443/test');
    });

    test('should prioritize "forwarded" header over standard and x-forwarded headers', () async {
      expect(
          await requestUrl(
              '/test',
              {
                'host': 'localhost:8080',
                'x-forwarded-host': 'other.com',
                'x-forwarded-proto': 'http',
                'forwarded': 'host=example.com;proto=https',
              },
              trusted: normalizeTrustProxyHeaders(true)),
          'https://example.com/test');
    });

    test('should parse forwarded parameters correctly (including quoted values)', () async {
      expect(
          await requestUrl('/test', {'host': 'localhost:8080', 'forwarded': 'host="example.com:8443";proto="https"'},
              trusted: normalizeTrustProxyHeaders(true)),
          'https://example.com:8443/test');
    });

    test('should not treat parameters inside quoted values as top-level parameters in "forwarded" header', () async {
      expect(
          await requestUrl('/test', {'host': 'localhost:8080', 'forwarded': 'for="192.0.2.60;host=evil.com";proto=https'},
              trusted: normalizeTrustProxyHeaders(true)),
          'https://localhost:8080/test');
    });

    test('should ignore "forwarded" header when it is not trusted', () async {
      expect(
          await requestUrl('/test', {'host': 'localhost:8080', 'forwarded': 'host=example.com;proto=https'},
              trusted: normalizeTrustProxyHeaders(false)),
          'http://localhost:8080/test');
    });

    test('should ignore "x-forwarded-*" headers when they are not trusted (unlike HttpRequest.requestedUri)', () async {
      final request = await receive(get_('/test',
          headers: {'host': 'localhost:8080', 'x-forwarded-host': 'evil.com', 'x-forwarded-proto': 'https'}));
      expect(createRequestUrl(request, normalizeTrustProxyHeaders(false)).toString(), 'http://localhost:8080/test');
    });
  });

  group('createWebRequestFromHttpRequest (HTTP/1.1)', () {
    String host() => 'localhost:${server.port}';

    group('GET handling', () {
      test('should correctly handle a basic GET request', () async {
        final request = createWebRequestFromHttpRequest(await receive(get_('/basic-get', headers: {'host': host()})));
        expect(request.method, 'GET');
        expect(request.url.toString(), 'http://${host()}/basic-get');
      });

      test('should correctly handle GET request with query parameters', () async {
        final request =
            createWebRequestFromHttpRequest(await receive(get_('/search?query=hello&page=2', headers: {'host': host()})));
        expect(request.method, 'GET');
        expect(request.url.toString(), 'http://${host()}/search?query=hello&page=2');
      });

      test('should correctly handle GET request with custom headers', () async {
        final request = createWebRequestFromHttpRequest(await receive(get_('/with-headers',
            headers: {'host': host(), 'X-Custom-Header1': 'value1', 'X-Custom-Header2': 'value2'})));
        expect(request.method, 'GET');
        expect(request.url.toString(), 'http://${host()}/with-headers');
        expect(request.headers.get('x-custom-header1'), 'value1');
        expect(request.headers.get('x-custom-header2'), 'value2');
      });

      test('should correctly handle the referer header', () async {
        const referer = 'http://test-referer-site.com/page';
        final httpRequest = await receive(get_('/with-referer', headers: {'host': host(), 'referer': referer}));
        expect(httpRequest.headers.value('referer'), referer);
        final request = createWebRequestFromHttpRequest(httpRequest);
        expect(request.headers.get('referer'), referer);
        expect(request.referrer, referer);
      });

      test('should handle an invalid referer header gracefully', () async {
        const invalidReferer = '/invalid-referer';
        final httpRequest =
            await receive(get_('/with-invalid-referer', headers: {'host': host(), 'referer': invalidReferer}));
        expect(httpRequest.headers.value('referer'), invalidReferer);
        final request = createWebRequestFromHttpRequest(httpRequest);
        expect(request.headers.get('referer'), invalidReferer);
        expect(request.referrer, 'about:client');
      });
    });

    group('POST handling', () {
      String post(String path, String contentType, String data) =>
          'POST $path HTTP/1.1\r\nhost: ${host()}\r\ncontent-type: $contentType\r\n'
          'content-length: ${utf8.encode(data).length}\r\n\r\n$data';

      test('should handle POST request with JSON body and correct response', () async {
        final postData = jsonEncode({'message': 'Hello from POST'});
        final request =
            createWebRequestFromHttpRequest(await receive(post('/post-json', 'application/json', postData), keepOpen: true));
        expect(request.method, 'POST');
        expect(request.url.toString(), 'http://${host()}/post-json');
        expect(request.headers.get('content-type'), 'application/json');
        expect(await request.json(), {'message': 'Hello from POST'});
      });

      test('should handle POST request with empty text body', () async {
        final request =
            createWebRequestFromHttpRequest(await receive(post('/post-text', 'text/plain', ''), keepOpen: true));
        expect(request.method, 'POST');
        expect(request.url.toString(), 'http://${host()}/post-text');
        expect(request.headers.get('content-type'), 'text/plain');
        expect(await request.text(), '');
      });
    });

    group('abort handling', () {
      test('should abort the web request signal when the client closes the connection (AngularServerSocket)',
          () async {
        final tracked = HttpServer.listenOn(await AngularServerSocket.bind(InternetAddress.loopbackIPv4, 0));
        addTearDown(() => tracked.close(force: true));
        final trackedRequests = StreamIterator(tracked);
        final socket = await Socket.connect(InternetAddress.loopbackIPv4, tracked.port);
        socket.add(utf8.encode('GET /abort HTTP/1.1\r\nhost: localhost\r\n\r\n'));
        await socket.flush();
        expect(await trackedRequests.moveNext(), isTrue);
        final request = createWebRequestFromHttpRequest(trackedRequests.current);
        expect(request.signal.aborted, isFalse);
        final aborted = Completer<void>();
        request.signal.addListener(aborted.complete);
        // The client goes away while the request is handled.
        socket.destroy();
        await aborted.future.timeout(const Duration(seconds: 10));
        expect(request.signal.aborted, isTrue);
      });

      test('should not abort the web request signal when the response is written (AngularServerSocket)', () async {
        final tracked = HttpServer.listenOn(await AngularServerSocket.bind(InternetAddress.loopbackIPv4, 0));
        addTearDown(() => tracked.close(force: true));
        final trackedRequests = StreamIterator(tracked);
        final client = HttpClient();
        addTearDown(() => client.close(force: true));
        final clientResponse = (await client.get('127.0.0.1', tracked.port, '/done')).close();
        expect(await trackedRequests.moveNext(), isTrue);
        final httpRequest = trackedRequests.current;
        final request = createWebRequestFromHttpRequest(httpRequest);
        await writeResponseToHttpResponse(Response('done'), httpRequest.response);
        expect(await (await clientResponse).transform(utf8.decoder).join(), 'done');
        client.close(force: true);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(request.signal.aborted, isFalse);
      });

      test('a POST body is read through AngularServerSocket', () async {
        final tracked = HttpServer.listenOn(await AngularServerSocket.bind(InternetAddress.loopbackIPv4, 0));
        addTearDown(() => tracked.close(force: true));
        final trackedRequests = StreamIterator(tracked);
        final client = HttpClient();
        addTearDown(() => client.close(force: true));
        final large = 'x' * (1024 * 1024);
        final clientRequest = await client.post('127.0.0.1', tracked.port, '/post');
        clientRequest.write(large);
        final clientResponse = clientRequest.close();
        expect(await trackedRequests.moveNext(), isTrue);
        final httpRequest = trackedRequests.current;
        final request = createWebRequestFromHttpRequest(httpRequest);
        expect((await request.text()).length, large.length);
        await writeResponseToHttpResponse(Response('ok'), httpRequest.response);
        expect((await clientResponse).statusCode, 200);
      });
    });
  });

  group('writeResponseToHttpResponse (HTTP/1.1)', () {
    /// Writes [response] for a request of a client: the response the client
    /// reads (status, headers, body; a null body when there is none).
    Future<({HttpClientResponse response, String? body})> simulateResponse(Response response) async {
      final serverSide = nextRequest().then((request) => writeResponseToHttpResponse(response, request.response));
      final client = HttpClient();
      try {
        final clientRequest = await client.get('localhost', server.port, '/');
        final clientResponse = await clientRequest.close();
        final bytes = await clientResponse.fold<List<int>>([], (all, chunk) => all..addAll(chunk));
        await serverSide;
        return (response: clientResponse, body: bytes.isEmpty ? null : utf8.decode(bytes));
      } finally {
        client.close(force: true);
      }
    }

    test('should write status, headers, and body to the HttpResponse', () async {
      final (:response, :body) = await simulateResponse(Response(
          'Hello, world!',
          ResponseOptions(
              status: 201, headers: Headers({'Content-Type': 'text/plain', 'X-Custom-Header': 'custom-value'}))));
      expect(response.statusCode, 201);
      expect(response.headers.value('content-type'), 'text/plain');
      expect(response.headers.value('x-custom-header'), 'custom-value');
      expect(body, 'Hello, world!');
    });

    test('should handle empty body', () async {
      final (:response, :body) = await simulateResponse(Response(null, const ResponseOptions(status: 204)));
      expect(response.statusCode, 204);
      expect(body, isNull);
    });

    test('should handle JSON content types', () async {
      final jsonData = jsonEncode({'message': 'Hello JSON'});
      final (:response, :body) = await simulateResponse(
          Response(jsonData, ResponseOptions(headers: Headers({'Content-Type': 'application/json'}))));
      expect(response.statusCode, 200);
      expect(body, jsonData);
    });

    test('should set cookies on the HttpResponse', () async {
      const cookieValue = ['myCookie=myValue; Path=/; HttpOnly', 'anotherCookie=anotherValue; Path=/test'];
      final headers = Headers();
      for (final v in cookieValue) {
        headers.append('set-cookie', v);
      }
      final (:response, body: _) = await simulateResponse(Response(null, ResponseOptions(headers: headers)));
      expect(response.headers['set-cookie'], cookieValue);
    });

    test('should end the response with "Internal server error." when the body fails', () async {
      final body = StreamController<List<int>>();
      body
        ..add(utf8.encode('partial '))
        ..addError(StateError('render failed'))
        ..close();
      final (:response, body: text) = await simulateResponse(Response(body.stream));
      expect(response.statusCode, 200);
      expect(text, 'partial Internal server error.');
    });

    test('should resolve and cancel reader when client disconnects while response is backpressured', () async {
      var readerCancelled = false;
      // 4 MB chunks, for back pressure.
      final largeChunk = List<int>.filled(1024 * 1024 * 4, 0x78);
      final controller = StreamController<List<int>>(onCancel: () => readerCancelled = true);
      controller
        ..add(largeChunk)
        ..add(largeChunk);

      final socket = await sendRaw('GET / HTTP/1.1\r\nhost: localhost\r\n\r\n');
      final request = await nextRequest();
      final writeFuture = writeResponseToHttpResponse(Response(controller.stream), request.response);
      // The client reads the first data, then goes away.
      await socket.first;
      socket.destroy();
      await writeFuture.timeout(const Duration(seconds: 10));
      expect(readerCancelled, isTrue);
    });
  });
}
