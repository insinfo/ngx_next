// The dart:io backend (server/VM) against a loopback HttpServer.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/view/change_detection_scheduler.dart' show PendingTasksInternal;
import 'package:ngx_next/http.dart';
import 'package:ngx_next/http_server.dart';
import 'package:test/test.dart';

import 'test_util.dart';

late io.HttpServer server;
late String base;
final List<io.HttpRequest> received = [];
final Map<String, List<int>> receivedBodies = {};

Future<void> handle(io.HttpRequest request) async {
  received.add(request);
  final body = await request.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
  receivedBodies[request.uri.path] = body;
  final res = request.response;
  switch (request.uri.path) {
    case '/json':
      res.headers.contentType = io.ContentType.json;
      res.headers.add('x-multi', 'a');
      res.headers.add('x-multi', 'b');
      res.write(jsonEncode({'hello': 'world', 'query': request.uri.query}));
    case '/text':
      res.headers.contentType = io.ContentType.text;
      res.write('plain text');
    case '/bytes':
      res.headers.contentType = io.ContentType.binary;
      res.add([1, 2, 3, 4]);
    case '/echo':
      res.headers.contentType = io.ContentType.json;
      res.write(jsonEncode({
        'method': request.method,
        'contentType': request.headers.value('content-type'),
        'accept': request.headers.value('accept'),
        'custom': request.headers.value('x-custom'),
        'body': utf8.decode(body, allowMalformed: true),
      }));
    case '/error':
      res.statusCode = 404;
      res.reasonPhrase = 'Not Found';
      res.headers.contentType = io.ContentType.json;
      res.write(jsonEncode({'message': 'missing'}));
    case '/no-content':
      res.statusCode = 204;
    case '/bad-json':
      res.headers.contentType = io.ContentType.json;
      res.write('{not json');
    case '/xssi':
      res.headers.contentType = io.ContentType.json;
      res.write(")]}',\n{\"safe\":true}");
    case '/cookies':
      res.headers.add('set-cookie', 'a=1');
      res.headers.add('set-cookie', 'b=2');
      res.write('ok');
    case '/large':
      res.headers.contentType = io.ContentType.text;
      res.headers.contentLength = 100000;
      res.add(List<int>.filled(100000, 65));
    case '/chunked':
      res.headers.contentType = io.ContentType.text;
      res.bufferOutput = false;
      res.write('first,');
      await res.flush();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      res.write('second');
    case '/slow':
      await Future<void>.delayed(const Duration(milliseconds: 500));
      res.write('late');
    case '/redirect':
      res.redirect(Uri.parse('/text'));
      return;
    default:
      res.statusCode = 500;
  }
  await res.close();
}

void main() {
  setUpAll(() async {
    server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen(handle);
  });

  tearDownAll(() async {
    await server.close(force: true);
    closeSharedIoHttpClient(force: true);
  });

  late HttpClient http;

  setUp(() {
    received.clear();
    final injector = createInjector([provideHttpClient()], platformId: 'server');
    expect(injector.get<HttpBackend>(HttpBackend), isA<IoHttpBackend>());
    http = injector.get<HttpClient>(HttpClient);
  });

  group('integrity', () {
    Stream<HttpEvent<String>> events(String path, String integrity) => http.requestEvents<String>('GET', '$base$path',
        responseType: HttpResponseType.text, reportProgress: true, integrity: integrity);

    test('a body that matches is delivered after it is verified', () async {
      final all = await events('/text', 'sha384-f+9NgLo3cbqe604Gr5djDToaH+XqxzUuSmrUJHroQsDS5PtE3ZJGd3U4FERdO6yx').toList();
      expect(all.map((e) => e.type), [
        HttpEventType.sent,
        HttpEventType.responseHeader,
        HttpEventType.downloadProgress,
        HttpEventType.response,
      ]);
      expect((all[2] as HttpDownloadProgressEvent).partialText, 'plain text');
      expect((all.last as HttpResponse<String>).body, 'plain text');
    });

    test('another body is a network error, whatever the status', () async {
      for (final path in ['/text', '/error']) {
        final seen = <HttpEventType>[];
        await expectLater(
          events(path, 'sha256-2SmKENGwc1g33EvYXaxkGw887yekfl1TpU8vP1svz/o=').map((e) => seen.add(e.type)),
          emitsThrough(emitsError(isA<HttpErrorResponse>()
              .having((e) => e.status, 'status', 0)
              .having((e) => '${e.error}', 'error', contains('integrity')))),
        );
        expect(seen, [HttpEventType.sent]);
      }
    });
  });

  test('GET JSON with params, headers and status', () async {
    final res =
        await http.getResponse<Map<String, Object?>>('$base/json', params: HttpParams(fromObject: {'q': 'a b'})).first;
    expect(res.status, 200);
    expect(res.statusText, 'OK');
    expect(res.ok, isTrue);
    expect(res.body, {'hello': 'world', 'query': 'q=a%20b'});
    expect(res.headers.get('content-type'), startsWith('application/json'));
    expect(res.headers.get('x-multi'), 'a, b');
    expect(res.url, '$base/json?q=a%20b');
    expect(received.single.headers.value('accept'), 'application/json, text/plain, */*');
  });

  test('text, arrayBuffer and blob responses', () async {
    expect(await http.get('$base/text', responseType: HttpResponseType.text).first, 'plain text');
    expect(await http.get('$base/bytes', responseType: HttpResponseType.arrayBuffer).first, [1, 2, 3, 4]);
    final blob = await http.get('$base/bytes', responseType: HttpResponseType.blob).first;
    expect(blob.type, 'application/octet-stream');
    expect(await blob.bytes(), [1, 2, 3, 4]);
  });

  test('POST serializes JSON, text and params bodies with content types', () async {
    final json = (await http
        .post<Map<String, Object?>>('$base/echo', {'a': 1}, headers: HttpHeaders({'X-Custom': 'yes'}))
        .first);
    expect(json['method'], 'POST');
    expect(json['contentType'], 'application/json');
    expect(json['custom'], 'yes');
    expect(json['body'], '{"a":1}');

    final text = await http.put<Map<String, Object?>>('$base/echo', 'hello').first;
    expect(text['method'], 'PUT');
    expect(text['contentType'], startsWith('text/plain'));
    expect(text['body'], 'hello');

    final form = await http.patch<Map<String, Object?>>('$base/echo', HttpParams(fromObject: {'x': 'y z'})).first;
    expect(form['contentType'], 'application/x-www-form-urlencoded;charset=UTF-8');
    expect(form['body'], 'x=y%20z');

    final bytes = await http.post<Map<String, Object?>>('$base/echo', Uint8List.fromList(utf8.encode('raw'))).first;
    expect(bytes['contentType'], isNull);
    expect(bytes['body'], 'raw');
  });

  test('POST multipart form data', () async {
    final form = HttpFormData()
      ..append('field', 'value')
      ..appendBlob('file', HttpBlob(Uint8List.fromList(utf8.encode('content')), type: 'text/plain'), 'a.txt');
    final echo = await http.post<Map<String, Object?>>('$base/echo', form).first;
    expect(echo['contentType'], startsWith('multipart/form-data; boundary='));
    final body = echo['body']! as String;
    expect(body, contains('Content-Disposition: form-data; name="field"\r\n\r\nvalue\r\n'));
    expect(
        body,
        contains(
            'Content-Disposition: form-data; name="file"; filename="a.txt"\r\nContent-Type: text/plain\r\n\r\ncontent\r\n'));
  });

  test('error statuses produce an HttpErrorResponse with the parsed body', () async {
    final error = await http.get<Object?>('$base/error').first.then<Object?>((_) => null, onError: (Object e) => e);
    expect(error, isA<HttpErrorResponse>());
    final e = error! as HttpErrorResponse;
    expect(e.status, 404);
    expect(e.statusText, 'Not Found');
    expect(e.error, {'message': 'missing'});
    expect(e.message, 'Http failure response for $base/error: 404 Not Found');
  });

  test('204 has a null body; XSSI prefixes are stripped', () async {
    final res = await http.getResponse<Object?>('$base/no-content').first;
    expect(res.status, 204);
    expect(res.body, isNull);
    expect(await http.get<Object?>('$base/xssi').first, {'safe': true});
  });

  test('invalid JSON produces a parse error', () async {
    final error = await http.get<Object?>('$base/bad-json').first.then<Object?>((_) => null, onError: (Object e) => e);
    final e = error! as HttpErrorResponse;
    expect(e.status, 200);
    expect(e.ok, isFalse);
    // Like Angular's fetch backend, the error is the JSON parser's error.
    expect(e.error, isA<FormatException>());
    expect(e.message, startsWith('Http failure during parsing'));
  });

  test('set-cookie headers are kept separate', () async {
    final res = await http.getResponse('$base/cookies', responseType: HttpResponseType.text).first;
    expect(res.headers.getAll('set-cookie'), ['a=1', 'b=2']);
  });

  test('events: Sent, header response, download progress with partial text, response', () async {
    final events = await http
        .getEvents('$base/chunked', responseType: HttpResponseType.text, reportDownloadProgress: true)
        .toList();
    expect(events.first, isA<HttpSentEvent>());
    expect(events[1], isA<HttpHeaderResponse>());
    final progress = events.whereType<HttpDownloadProgressEvent>().toList();
    expect(progress, isNotEmpty);
    expect(progress.first.partialText, 'first,');
    expect(progress.last.partialText, 'first,second');
    expect(progress.last.loaded, 12);
    expect((events.last as HttpResponse<String>).body, 'first,second');
  });

  test('upload progress events', () async {
    final payload = Uint8List(200 * 1024);
    final events = await http
        .postEvents('$base/text', payload, reportUploadProgress: true, responseType: HttpResponseType.text)
        .toList();
    expect(receivedBodies['/text']!.length, payload.length);
    final uploads = events.whereType<HttpUploadProgressEvent>().toList();
    expect(uploads.length, greaterThan(1));
    expect(uploads.last.loaded, payload.length);
    expect(uploads.last.total, payload.length);
    expect(events.last, isA<HttpResponse<Object?>>());
  });

  test('timeouts produce a TimeoutException error', () async {
    final error =
        await http.get<Object?>('$base/slow', timeout: 50).first.then<Object?>((_) => null, onError: (Object e) => e);
    expect(error, isA<HttpErrorResponse>().having((e) => e.error, 'error', isA<TimeoutException>()));
  });

  test('cancelling the subscription aborts the request', () async {
    final events = <HttpEvent<Object?>>[];
    final sub = http.getEvents<Object?>('$base/slow').listen(events.add);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await sub.cancel();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(events.whereType<HttpResponse<Object?>>(), isEmpty);
  });

  test('redirect modes', () async {
    final followed = await http.getResponse('$base/redirect', responseType: HttpResponseType.text).first;
    expect(followed.body, 'plain text');
    expect(followed.redirected, isTrue);
    expect(followed.url, '$base/text');

    final manual = await http
        .getResponse('$base/redirect', responseType: HttpResponseType.text, redirect: HttpRequestRedirect.manual)
        .first
        .then<Object?>((r) => r, onError: (Object e) => e);
    expect(manual, isA<HttpErrorResponse>().having((e) => e.status, 'status', 302));

    final error = await http
        .get('$base/redirect', responseType: HttpResponseType.text, redirect: HttpRequestRedirect.error)
        .first
        .then<Object?>((r) => r, onError: (Object e) => e);
    expect(error, isA<HttpErrorResponse>().having((e) => e.status, 'status', 0));
  });

  test('responses larger than HTTP_FETCH_MAX_RESPONSE_SIZE are rejected', () async {
    final injector = createInjector([provideHttpClient(), const ValueProvider(HTTP_FETCH_MAX_RESPONSE_SIZE, 1000)],
        platformId: 'server');
    final error = await injector
        .get<HttpClient>(HttpClient)
        .get('$base/large', responseType: HttpResponseType.text)
        .first
        .then<Object?>((r) => r, onError: (Object e) => e);
    expect(error, isA<HttpErrorResponse>());
    expect('${(error! as HttpErrorResponse).error}', contains('NG02825'));
    // The server default (1 MB) accepts it.
    expect((await http.get('$base/large', responseType: HttpResponseType.text).first).length, 100000);
  });

  test('relative URLs fail outside of server rendering', () async {
    final error = await http.get<Object?>('/json').first.then<Object?>((r) => r, onError: (Object e) => e);
    expect(error, isA<HttpErrorResponse>().having((e) => e.status, 'status', 0));
  });

  test('network errors produce a status 0 HttpErrorResponse', () async {
    final closed = await io.ServerSocket.bind(io.InternetAddress.loopbackIPv4, 0);
    final port = closed.port;
    await closed.close();
    final error =
        await http.get<Object?>('http://127.0.0.1:$port/').first.then<Object?>((r) => r, onError: (Object e) => e);
    expect(error, isA<HttpErrorResponse>().having((e) => e.status, 'status', 0));
    expect((error! as HttpErrorResponse).statusText, 'Unknown Error');
    // Angular formats the raw (undefined) status text in the message.
    expect((error as HttpErrorResponse).message, 'Http failure response for http://127.0.0.1:$port/: 0 undefined');
  });

  test('requests are pending tasks until they complete', () async {
    final tasks = PendingTasksInternal();
    final injector = createInjector([provideHttpClient(), ValueProvider(PendingTasksInternal, tasks)], platformId: 'server');
    final done = injector.get<HttpClient>(HttpClient).get('$base/text', responseType: HttpResponseType.text).first;
    expect(tasks.hasPendingTasks, isTrue);
    await done;
    await tasks.whenStable();
  });

  group('resolveUrl', () {
    final origin = Uri.parse('http://localhost/base/');
    test('resolves relative URLs against the origin', () {
      expect(resolveUrl('/api/x', origin).toString(), 'http://localhost/api/x');
      expect(resolveUrl('api/x', origin).toString(), 'http://localhost/base/api/x');
      expect(resolveUrl(null, origin), origin);
      expect(resolveUrl('https://other.com/a', origin).toString(), 'https://other.com/a');
    });

    test('rejects protocol-relative URLs unless allowed', () {
      expect(
          () => resolveUrl('//evil.com/x', origin), throwsA(isA<RuntimeError>().having((e) => e.code, 'code', 5702)));
      expect(resolveUrl('//cdn.com/x', origin, allowProtocolRelative: true).toString(), 'http://cdn.com/x');
    });

    test('rejects suspicious origin changes', () {
      expect(() => resolveUrl(r'/\evil.com', origin, allowProtocolRelative: false), throwsA(isA<RuntimeError>()));
      expect(() => resolveUrl('https://other.com/', origin, allowOriginChange: false), throwsA(isA<RuntimeError>()));
      // `http:path` stays on the origin (WHATWG resolves it relatively).
      expect(resolveUrl('http:evil.com', origin).toString(), 'http://localhost/base/evil.com');
    });
  });
}
