// Port of angular/packages/common/http/test/client_spec.ts.
import 'dart:typed_data';

import 'package:ngx_next/http.dart';
import 'package:ngx_next/http_testing.dart';
import 'package:test/test.dart';

import 'test_util.dart';

void main() {
  late HttpClient client;
  late HttpTestingController backend;

  setUp(() {
    final s = setUpHttpTesting();
    client = s.client;
    backend = s.backend;
  });

  tearDown(() => backend.verify());

  group('makes a basic request', () {
    test('for JSON data', () async {
      final res = client.get<Object?>('/test').first;
      backend.expectOne('/test').flush({'data': 'hello world'});
      expect(((await res)! as Map)['data'], 'hello world');
    });

    test('typed JSON bodies are cast', () async {
      final res = client.get<Map<String, Object?>>('/test').first;
      backend.expectOne('/test').flush({'data': 'hello world'});
      expect((await res)['data'], 'hello world');
    });

    test('flushing with a boolean value', () async {
      final res = client.get<Object?>('/test').first;
      backend.expectOne('/test').flush(true);
      expect(await res, isTrue);
    });

    test('for text data', () async {
      final res = client.get('/test', responseType: HttpResponseType.text).first;
      backend.expectOne('/test').flush('hello world');
      final String text = await res;
      expect(text, 'hello world');
    });

    test('with headers', () async {
      final res = client.get<Object?>('/test', headers: HttpHeaders({'X-Option': 'true'})).first;
      final req = backend.expectOne('/test');
      expect(req.request.headers.get('X-Option'), 'true');
      req.flush(<String, Object?>{});
      await res;
    });

    test('with params of every kind', () async {
      final cases = <Map<String, Object>, String>{
        {'test': 'true'}: '/test?test=true',
        {
          'test': ['a', 'b']
        }: '/test?test=a&test=b',
        {'test': 2}: '/test?test=2',
        {
          'test': [2, 3]
        }: '/test?test=2&test=3',
        {'test': true}: '/test?test=true',
        {
          'test': [true, false]
        }: '/test?test=true&test=false',
        {
          'test': [true, 'a', 2]
        }: '/test?test=true&test=a&test=2',
      };
      for (final entry in cases.entries) {
        final res = client.get<Object?>('/test', params: HttpParams(fromObject: entry.key)).first;
        backend.expectOne(entry.value).flush(<String, Object?>{});
        await res;
      }
    });

    test('for an arraybuffer', () async {
      final body = Uint8List.fromList([1, 2, 3]);
      final res = client.get('/test', responseType: HttpResponseType.arrayBuffer).first;
      backend.expectOne('/test').flush(body);
      final Uint8List bytes = await res;
      expect(bytes, same(body));
    });

    test('for a blob', () async {
      final body = HttpBlob(Uint8List.fromList([1, 2, 3]), type: 'application/octet-stream');
      final res = client.get('/test', responseType: HttpResponseType.blob).first;
      backend.expectOne('/test').flush(body);
      final HttpBlob blob = await res;
      expect(blob, same(body));
      expect(await blob.bytes(), [1, 2, 3]);
    });

    test('that returns a response', () async {
      final res = client.getResponse('/test', responseType: HttpResponseType.text).first;
      backend.expectOne('/test').flush('hello world');
      final HttpResponse<String> response = await res;
      expect(response.body, 'hello world');
      expect(response.status, 200);
    });

    test('that returns a stream of events', () async {
      final events = client.getEvents<Object?>('/test').toList();
      backend.expectOne('/test').flush({'data': 'hello world'});
      final list = await events;
      expect(list.length, 2);
      expect(list[0].type, HttpEventType.sent);
      expect(list[1].type, HttpEventType.response);
      expect(list[1], isA<HttpResponse<Object?>>());
    });

    test('with progress events enabled', () async {
      final res = client.get<Object?>('/test', reportProgress: true).first;
      final req = backend.expectOne('/test');
      expect(req.request.reportProgress, isTrue);
      req.flush(<String, Object?>{});
      await res;
    });

    test('with split progress events enabled', () async {
      final res = client.post<Object?>('/test', 'body', reportUploadProgress: true, reportDownloadProgress: true).first;
      final req = backend.expectOne('/test');
      expect(req.request.reportUploadProgress, isTrue);
      expect(req.request.reportDownloadProgress, isTrue);
      req.flush(<String, Object?>{});
      await res;
    });

    test('progress events are delivered through events streams', () async {
      final events = client.getEvents<Object?>('/test', reportProgress: true).toList();
      final req = backend.expectOne('/test');
      req.event(const HttpDownloadProgressEvent(loaded: 5, total: 10));
      req.flush('done');
      final list = await events;
      expect(list.map((e) => e.type), [HttpEventType.sent, HttpEventType.downloadProgress, HttpEventType.response]);
      expect((list[1] as HttpDownloadProgressEvent).loaded, 5);
    });
  });

  group('makes a POST request', () {
    test('with text data', () async {
      final res = client.postResponse('/test', 'text body', responseType: HttpResponseType.text).first;
      backend.expectOne('/test').flush('hello world');
      final r = await res;
      expect(r.ok, isTrue);
      expect(r.status, HttpStatusCode.ok);
    });

    test('with json data', () async {
      final body = {'data': 'json body'};
      final res = client.postResponse('/test', body, responseType: HttpResponseType.text).first;
      final testReq = backend.expectOne('/test');
      expect(testReq.request.body, same(body));
      testReq.flush('hello world');
      expect((await res).status, HttpStatusCode.ok);
    });

    test('validates all fetch API options are properly handled', () async {
      final res = client
          .post<Object?>('/test', <String, Object?>{},
              credentials: HttpRequestCredentials.include,
              cache: HttpRequestCache.forceCache,
              priority: HttpRequestPriority.high,
              mode: HttpRequestMode.cors,
              redirect: HttpRequestRedirect.follow,
              referrer: 'www.example.com',
              referrerPolicy: HttpReferrerPolicy.noReferrer,
              integrity: 'sha256-abc',
              timeout: 1000,
              keepalive: true,
              withCredentials: true)
          .first;
      final testReq = backend.expectOne('/test');
      final r = testReq.request;
      expect(r.credentials!.value, 'include');
      expect(r.cache!.value, 'force-cache');
      expect(r.priority!.value, 'high');
      expect(r.mode!.value, 'cors');
      expect(r.redirect!.value, 'follow');
      expect(r.referrer, 'www.example.com');
      expect(r.referrerPolicy!.value, 'no-referrer');
      expect(r.integrity, 'sha256-abc');
      expect(r.timeout, 1000);
      expect(r.keepalive, isTrue);
      expect(r.withCredentials, isTrue);
      expect(r.body, <String, Object?>{});
      testReq.flush(<String, Object?>{});
      expect(await res, <String, Object?>{});
    });

    test('with falsy json bodies and bytes', () async {
      for (final body in <Object>[false, 0, Uint8List(3)]) {
        final res = client.postResponse('/test', body, responseType: HttpResponseType.text).first;
        final testReq = backend.expectOne('/test');
        expect(testReq.request.body, same(body));
        testReq.flush('hello world');
        expect((await res).ok, isTrue);
      }
    });
  });

  group('makes QUERY, PUT, PATCH, HEAD, OPTIONS and DELETE requests', () {
    test('query with a body', () async {
      final res = client.queryResponse('/test', {'q': 1}, responseType: HttpResponseType.text).first;
      final testReq = backend.expectOne(const RequestMatch(method: 'QUERY', url: '/test'));
      expect(testReq.request.body, {'q': 1});
      testReq.flush('hello world');
      expect((await res).status, 200);
    });

    test('put and patch', () async {
      final put = client.put<Object?>('/test', 'x').first;
      backend.expectOne(const RequestMatch(method: 'put', url: '/test')).flush('ok');
      expect(await put, 'ok');
      final patch = client.patch<Object?>('/test', 'x').first;
      backend.expectOne(const RequestMatch(method: 'PATCH')).flush('ok');
      expect(await patch, 'ok');
    });

    test('head and options', () async {
      final head = client.headResponse<Object?>('/test').first;
      backend.expectOne(const RequestMatch(method: 'HEAD')).flush(null);
      expect((await head).status, 204);
      final options = client.options<Object?>('/test').first;
      backend.expectOne(const RequestMatch(method: 'OPTIONS')).flush('opts');
      expect(await options, 'opts');
    });

    test('delete with and without body', () async {
      final withBody = client.deleteResponse('/test', body: 'b', responseType: HttpResponseType.text).first;
      var testReq = backend.expectOne('/test');
      expect(testReq.request.body, 'b');
      testReq.flush('hello world');
      expect((await withBody).status, 200);
      final without = client.deleteResponse('/test', responseType: HttpResponseType.text).first;
      testReq = backend.expectOne('/test');
      expect(testReq.request.body, isNull);
      testReq.flush('hello world');
      expect((await without).ok, isTrue);
    });

    test('generic request', () async {
      final res = client.request<Object?>('CUSTOM', '/test', body: 1).first;
      final req = backend.expectOne((HttpRequest<Object?> r) => r.method == 'CUSTOM');
      expect(req.request.body, 1);
      req.flush('ok');
      expect(await res, 'ok');
    });

    test('send() returns the raw events of an HttpRequest', () async {
      final events = client.send(HttpRequest<Object?>('GET', '/raw')).toList();
      backend.expectOne('/raw').flush('ok');
      expect((await events).last, isA<HttpResponse<Object?>>());
    });
  });

  test('makes a JSONP request with properly set method and callback', () async {
    // Like Angular's spec, the JSONP request reaches the testing backend
    // (no `withJsonpSupport()` interceptor).
    final res = client.jsonp<Object?>('/test', 'myCallback').first;
    backend.expectOne(const RequestMatch(method: 'JSONP', url: '/test?myCallback=JSONP_CALLBACK')).flush('hello world');
    expect(await res, 'hello world');
  });

  test('makes a request for an error response with a JSON body', () async {
    final res = client.get<Object?>('/test').first;
    backend
        .expectOne('/test')
        .flush({'data': 'hello world'}, status: HttpStatusCode.internalServerError, statusText: 'Server error');
    final error = await res.then<Object?>((_) => null, onError: (Object e) => e);
    expect(error, isA<HttpErrorResponse>());
    final e = error! as HttpErrorResponse;
    expect((e.error! as Map)['data'], 'hello world');
    expect(e.status, 500);
    expect(e.statusText, 'Server error');
  });

  test('TestRequest.error produces an HttpErrorResponse', () async {
    final res = client.get<Object?>('/test').first;
    backend.expectOne('/test').error(StateError('network'), status: 0, statusText: 'Unknown Error');
    await expectLater(res, throwsA(isA<HttpErrorResponse>().having((e) => e.error, 'error', isA<StateError>())));
  });

  test('throws for a request with an invalid header value', () {
    client.request<Object?>('GET', '/test', headers: HttpHeaders({'foo': Object()})).listen(null, onError: (_) {});
    expect(() => backend.expectOne('/test').request.headers.has('random-header'),
        throwsA(predicate((e) => '$e'.contains('Unexpected value of the `foo` header provided.'))));
  });

  group('cold stream semantics', () {
    test('nothing is sent until listened, and each listen sends again', () async {
      final stream = client.get<Object?>('/cold');
      backend.expectNone('/cold');
      final a = stream.first;
      final b = stream.first;
      final reqs = backend.match('/cold');
      expect(reqs.length, 2);
      for (final r in reqs) {
        r.flush('x');
      }
      expect(await a, 'x');
      expect(await b, 'x');
    });

    test('cancelling the subscription cancels the request', () async {
      final sub = client.get<Object?>('/cancel').listen(null);
      final req = backend.expectOne('/cancel');
      expect(req.cancelled, isFalse);
      await sub.cancel();
      expect(req.cancelled, isTrue);
      expect(() => req.flush('x'), throwsStateError);
    });

    test('verify() reports open requests and can ignore cancelled ones', () async {
      final sub = client.get<Object?>('/open').listen(null);
      expect(() => backend.verify(),
          throwsA(predicate((e) => '$e'.contains('Expected no open requests, found 1: GET /open'))));
      await sub.cancel();
      backend.verify(ignoreCancelled: true);
      backend.match('/open');
    });

    test('expectOne describes the open requests', () {
      client.get<Object?>('/a').listen(null, onError: (_) {});
      expect(
          () => backend.expectOne('/b'),
          throwsA(predicate((e) => '$e'.contains(
              'Expected one matching request for criteria "Match URL: /b", found none. Requests received are: GET /a.'))));
      backend.match('/a');
    });
  });

  test('a body of the wrong type is rejected for text responses', () async {
    final res = client.get('/test', responseType: HttpResponseType.text).first;
    expect(() => backend.expectOne('/test').flush(Uint8List(1)), throwsStateError);
    res.ignore();
  });

  test('the HttpClient is provided in the injector', () {
    final injector = createInjector([provideHttpClient()]);
    expect(injector.get<HttpClient>(HttpClient), isA<HttpClient>());
    expect(injector.get<HttpHandler>(HttpHandler), isA<HttpInterceptorHandler>());
  });
}
