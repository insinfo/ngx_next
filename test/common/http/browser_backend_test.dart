// The browser backends (fetch, XMLHttpRequest, JSONP) against a CORS server
// running in the VM. Run with `dart test -p chrome test/common/http`.
@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:ngx_next/browser.dart' show BrowserDomAdapter;
import 'package:ngx_next/core.dart';
import 'package:ngx_next/http.dart';
import 'package:ngx_next/http_browser.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import 'test_util.dart';

class _Tracing extends TracingService {
  int propagated = 0;
  int ran = 0;

  @override
  TracingSnapshot snapshot(TracingSnapshot? linkedSnapshot) => throw UnsupportedError('snapshot');

  @override
  void Function(E) propagate<E>(void Function(E event) fn) {
    propagated++;
    return (event) {
      ran++;
      fn(event);
    };
  }
}

void main() {
  late String base;

  setUpAll(() async {
    final channel = spawnHybridUri('browser_test_server.dart');
    // Numbers cross the hybrid channel as JSON (a double under dart2wasm).
    final port = (await channel.stream.first)! as num;
    base = 'http://127.0.0.1:${port.toInt()}';
  });

  test('XHR listeners run in the tracing context of the request', () async {
    final tracing = _Tracing();
    final injector = createInjector([
      provideHttpClient([withXhr()]),
      ValueProvider(TRACING_SERVICE, tracing),
    ]);
    final http = injector.get<HttpClient>(HttpClient);
    expect(await http.get('$base/text', responseType: HttpResponseType.text).first, 'plain text');
    expect(tracing.propagated, greaterThan(0));
    expect(tracing.ran, 1, reason: 'the load listener');
  });

  for (final kind in ['fetch', 'xhr']) {
    group('$kind backend', () {
      late HttpClient http;
      late EnvironmentInjector injector;

      setUp(() {
        injector = createInjector([
          provideHttpClient(kind == 'xhr' ? [withXhr()] : [])
        ]);
        http = injector.get<HttpClient>(HttpClient);
      });

      test('uses the $kind backend', () {
        expect(injector.get<HttpBackend>(HttpBackend), kind == 'xhr' ? isA<HttpXhrBackend>() : isA<FetchBackend>());
      });

      test('GET JSON with exposed headers', () async {
        final res = await http.getResponse<Map<String, Object?>>('$base/json').first;
        expect(res.body, {'hello': 'world'});
        expect(res.status, 200);
        expect(res.headers.get('x-custom'), 'custom-value');
        expect(res.url, '$base/json');
      });

      test('text, arrayBuffer and blob responses', () async {
        expect(await http.get('$base/text', responseType: HttpResponseType.text).first, 'plain text');
        expect(await http.get('$base/bytes', responseType: HttpResponseType.arrayBuffer).first, [1, 2, 3, 4]);
        final blob = await http.get('$base/bytes', responseType: HttpResponseType.blob).first;
        expect(blob, isA<JsHttpBlob>());
        expect(blob.size, 4);
        expect(await blob.bytes(), [1, 2, 3, 4]);
        expect((await blob.toJSBlob()).size, 4);
      });

      test('POST JSON, form data and native bodies', () async {
        final json = await http.post<Map<String, Object?>>('$base/echo', {'a': 1}).first;
        expect(json['contentType'], 'application/json');
        expect(json['body'], '{"a":1}');

        final form = await http
            .post<Map<String, Object?>>(
                '$base/echo',
                HttpFormData()
                  ..append('field', 'value')
                  ..appendBlob('file', HttpBlob(Uint8List.fromList([104, 105]), type: 'text/plain'), 'a.txt'))
            .first;
        expect(form['contentType'], startsWith('multipart/form-data; boundary='));
        expect(form['body'], contains('name="field"\r\n\r\nvalue'));
        expect(form['body'], contains('filename="a.txt"\r\nContent-Type: text/plain\r\n\r\nhi'));

        final native = web.URLSearchParams()..append('x', 'y z');
        final params = await http.post<Map<String, Object?>>('$base/echo', native).first;
        // Like Angular, a native URLSearchParams body is typed as JSON
        // (`typeof body === 'object'`); the body itself is form-encoded.
        expect(params['contentType'], 'application/json');
        expect(params['body'], 'x=y+z');

        final bytes = await http.put<Map<String, Object?>>('$base/echo', Uint8List(10)).first;
        expect(bytes['length'], 10);
      });

      test('error responses', () async {
        final error = await http.get<Object?>('$base/error').first.then<Object?>((_) => null, onError: (Object e) => e);
        expect(error, isA<HttpErrorResponse>().having((e) => e.status, 'status', 404));
        expect((error! as HttpErrorResponse).error, {'message': 'missing'});
      });

      test('download progress', () async {
        final events = await http
            .getEvents('$base/chunked', responseType: HttpResponseType.text, reportDownloadProgress: true)
            .toList();
        expect(events.first, isA<HttpSentEvent>());
        expect(events.whereType<HttpHeaderResponse>(), isNotEmpty);
        expect(events.whereType<HttpDownloadProgressEvent>(), isNotEmpty);
        expect((events.last as HttpResponse<String>).body, 'first,second');
      });

      test('timeouts', () async {
        final error = await http
            .get<Object?>('$base/slow', timeout: 50)
            .first
            .then<Object?>((_) => null, onError: (Object e) => e);
        expect(error, isA<HttpErrorResponse>().having((e) => e.error, 'error', isA<TimeoutException>()));
      });

      test('cancelling aborts the request', () async {
        final events = <HttpEvent<Object?>>[];
        final sub = http.getEvents<Object?>('$base/slow').listen(events.add);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await sub.cancel();
        await Future<void>.delayed(const Duration(milliseconds: 600));
        expect(events.whereType<HttpResponse<Object?>>(), isEmpty);
      });

      test('network errors have status 0', () async {
        final error =
            await http.get<Object?>('http://127.0.0.1:1/').first.then<Object?>((_) => null, onError: (Object e) => e);
        expect(error, isA<HttpErrorResponse>().having((e) => e.status, 'status', 0));
      });
    });
  }

  test('xhr upload progress', () async {
    final http = createInjector([
      provideHttpClient([withXhr()])
    ]).get<HttpClient>(HttpClient);
    final events =
        await http.postEvents<Object?>('$base/echo', Uint8List(256 * 1024), reportUploadProgress: true).toList();
    expect(events.whereType<HttpUploadProgressEvent>(), isNotEmpty);
  });

  test('fetch rejects upload progress', () async {
    final http = createInjector([provideHttpClient()]).get<HttpClient>(HttpClient);
    final error = await http
        .post<Object?>('$base/echo', 'x', reportUploadProgress: true)
        .first
        .then<Object?>((_) => null, onError: (Object e) => e);
    // Like Angular, the RuntimeError is wrapped in an HttpErrorResponse.
    expect('${(error! as HttpErrorResponse).error}', contains('NG02824'));
  });

  test('JSONP requests', () async {
    final http = createInjector([
      provideHttpClient([withJsonpSupport()])
    ]).get<HttpClient>(HttpClient);
    expect(await http.jsonp<Object?>('$base/jsonp', 'callback').first, {'jsonp': true});
  });

  test('XSRF tokens are read from document.cookie for same-origin requests', () async {
    web.document.cookie = 'XSRF-TOKEN=abc';
    final seen = <String?>[];
    final http = createInjector([
      ValueProvider(DomAdapter, BrowserDomAdapter()),
      provideHttpClient([
        withInterceptors([
          (req, next) {
            seen.add(req.headers.get('X-XSRF-TOKEN'));
            return Stream.value(HttpResponse<Object?>(body: 'ok'));
          },
        ]),
      ]),
    ]).get<HttpClient>(HttpClient);
    await http.post<Object?>('/same-origin', 1).first;
    await http.post<Object?>('$base/cross-origin', 1).first;
    expect(seen, ['abc', null]);
  });

  test('HttpBlob converts to and from DOM blobs', () async {
    final jsBlob = web.Blob(
        <JSAny>[
          Uint8List.fromList([1, 2]).toJS
        ].toJS,
        web.BlobPropertyBag(type: 'x/y'));
    final blob = JsHttpBlob(jsBlob);
    expect(blob.type, 'x/y');
    expect(await blob.bytes(), [1, 2]);
    expect((await HttpBlob(Uint8List(3)).toJSBlob()).size, 3);
  });
}
