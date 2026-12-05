// Port of angular/packages/common/http/test/request_spec.ts (plus
// context_spec.ts and response_spec.ts).
import 'dart:typed_data';

import 'package:ngx_next/http.dart';
import 'package:test/test.dart';

const _testUrl = 'https://angular.io/';
const _testString = "I'm a body!";

void main() {
  group('HttpRequest constructor', () {
    test('initializes url', () => expect(HttpRequest<Object?>('', _testUrl).url, _testUrl));

    test("doesn't require a body for body-less methods", () {
      for (final m in ['GET', 'HEAD', 'JSONP', 'OPTIONS']) {
        final req = HttpRequest<Object?>(m, _testUrl);
        expect(req.method, m);
        expect(req.body, isNull);
      }
    });

    test('accepts a string request method (upper-cased)', () {
      expect(HttpRequest<Object?>('TEST', _testUrl).method, 'TEST');
      expect(HttpRequest<Object?>('post', _testUrl).method, 'POST');
    });

    test('accepts string and object bodies', () {
      expect(HttpRequest<Object?>('POST', _testUrl, body: _testString).body, _testString);
      expect(HttpRequest<Object?>('POST', _testUrl, body: {'data': _testString}).body, {'data': _testString});
    });

    test('creates default headers and uses provided ones', () {
      expect(HttpRequest<Object?>('GET', _testUrl).headers, isA<HttpHeaders>());
      final headers = HttpHeaders();
      expect(HttpRequest<Object?>('GET', _testUrl, headers: headers).headers, same(headers));
      final context = HttpContext();
      expect(HttpRequest<Object?>('GET', _testUrl, context: context).context, same(context));
    });

    test('defaults to json', () {
      expect(HttpRequest<Object?>('GET', _testUrl).responseType, same(HttpResponseType.json));
    });

    test('sets fetch options', () {
      final req = HttpRequest<Object?>('GET', '/test',
          keepalive: true,
          priority: HttpRequestPriority.high,
          cache: HttpRequestCache.onlyIfCached,
          timeout: 5000,
          credentials: HttpRequestCredentials.sameOrigin,
          integrity: 'sha256-...',
          referrer: 'about:client',
          referrerPolicy: HttpReferrerPolicy.noReferrer,
          reportUploadProgress: true,
          reportDownloadProgress: true);
      expect(req.keepalive, isTrue);
      expect(req.priority!.value, 'high');
      expect(req.cache!.value, 'only-if-cached');
      expect(req.timeout, 5000);
      expect(req.credentials!.value, 'same-origin');
      expect(req.integrity, 'sha256-...');
      expect(req.referrer, 'about:client');
      expect(req.referrerPolicy!.value, 'no-referrer');
      expect(req.reportUploadProgress, isTrue);
      expect(req.reportDownloadProgress, isTrue);
      expect(HttpRequest<Object?>('GET', '/test', referrer: '').referrer, '');
    });

    test('rejects a non-positive timeout', () {
      expect(() => HttpRequest<Object?>('GET', '/test', timeout: 0), throwsA(isA<RuntimeError>()));
    });
  });

  group('clone() copies the request', () {
    final headers = HttpHeaders({'Test': 'Test header'});
    final context = HttpContext();
    final req = HttpRequest<Object?>('POST', _testUrl,
        body: 'test body',
        headers: headers,
        context: context,
        reportProgress: true,
        reportUploadProgress: true,
        reportDownloadProgress: true,
        responseType: HttpResponseType.text,
        withCredentials: true,
        transferCache: const HttpTransferCacheRequestOptions(),
        keepalive: true,
        cache: HttpRequestCache.onlyIfCached,
        priority: HttpRequestPriority.high,
        timeout: 1000,
        credentials: HttpRequestCredentials.sameOrigin,
        referrer: 'about:client',
        integrity: 'sha256-...',
        referrerPolicy: HttpReferrerPolicy.noReferrer);

    test('in the base case', () {
      final clone = req.clone<Object?>();
      expect(clone.method, 'POST');
      expect(clone.responseType, same(HttpResponseType.text));
      expect(clone.url, _testUrl);
      expect(clone.headers, same(headers));
      expect(clone.headers.get('Test'), 'Test header');
      expect(clone.context, same(context));
      expect(clone.reportProgress, isTrue);
      expect(clone.reportUploadProgress, isTrue);
      expect(clone.reportDownloadProgress, isTrue);
      expect(clone.withCredentials, isTrue);
      expect(clone.transferCache!.enabled, isTrue);
      expect(clone.keepalive, isTrue);
      expect(clone.cache, HttpRequestCache.onlyIfCached);
      expect(clone.priority, HttpRequestPriority.high);
      expect(clone.timeout, 1000);
      expect(clone.credentials, HttpRequestCredentials.sameOrigin);
      expect(clone.referrer, 'about:client');
      expect(clone.integrity, 'sha256-...');
      expect(clone.referrerPolicy, HttpReferrerPolicy.noReferrer);
      expect(clone.body, 'test body');
    });

    test('and updates fields', () {
      expect(req.clone<Object?>(url: '/changed').url, '/changed');
      expect(req.clone<Object?>(method: 'put').method, 'PUT');
      expect(req.clone<Object?>(body: 'changed body').body, 'changed body');
      expect(req.clone<Object?>(body: null).body, isNull);
      final newContext = HttpContext();
      expect(req.clone<Object?>(context: newContext).context, same(newContext));
      final split = req.clone<Object?>(reportUploadProgress: false, reportDownloadProgress: false);
      expect(split.reportUploadProgress, isFalse);
      expect(split.reportDownloadProgress, isFalse);
      expect(split.reportProgress, isTrue);
      expect(
          req.clone<Object?>(transferCache: HttpTransferCacheRequestOptions.disabled).transferCache!.enabled, isFalse);
      expect(req.clone<Object?>(keepalive: false).keepalive, isFalse);
      expect(req.clone<Object?>(timeout: 5000).timeout, 5000);
      expect(req.clone<Object?>(cache: HttpRequestCache.defaultCache).cache!.value, 'default');
      expect(req.clone<Object?>(priority: HttpRequestPriority.low).priority, HttpRequestPriority.low);
      expect(req.clone<Object?>(credentials: HttpRequestCredentials.omit).credentials, HttpRequestCredentials.omit);
      expect(req.clone<Object?>(referrer: 'https://example.com').referrer, 'https://example.com');
      expect(HttpRequest<Object?>('GET', '/test', referrer: '').clone<Object?>().referrer, '');
      expect(req.clone<Object?>(referrer: '').referrer, '');
      expect(req.clone<Object?>(integrity: 'sha512-...').integrity, 'sha512-...');
      expect(req.clone<Object?>(referrerPolicy: HttpReferrerPolicy.origin).referrerPolicy, HttpReferrerPolicy.origin);
    });

    test('and sets headers via setHeaders', () {
      final clone = req.clone<Object?>(setHeaders: {'X-A': 'a', 'Test': 'changed'});
      expect(clone.headers.get('x-a'), 'a');
      expect(clone.headers.get('test'), 'changed');
      expect(req.headers.get('test'), 'Test header');
    });
  });

  group('content type detection', () {
    final baseReq = HttpRequest<Object?>('POST', '/test');
    test('handles a null body', () => expect(baseReq.detectContentTypeHeader(), isNull));
    test("doesn't associate a content type with bytes", () {
      expect(baseReq.clone<Object?>(body: Uint8List(4)).detectContentTypeHeader(), isNull);
      expect(baseReq.clone<Object?>(body: Uint8List(4).buffer).detectContentTypeHeader(), isNull);
    });
    test('handles strings as text', () {
      expect(baseReq.clone<Object?>(body: 'hello world').detectContentTypeHeader(), 'text/plain');
    });
    test('handles arrays, numbers, objects and booleans as json', () {
      for (final body in <Object>[
        ['a', 'b'],
        314159,
        {'data': 'test data'},
        true
      ]) {
        expect(baseReq.clone<Object?>(body: body).detectContentTypeHeader(), 'application/json');
      }
    });
    test('uses the type of blobs and multipart for form data', () {
      expect(baseReq.clone<Object?>(body: HttpBlob(Uint8List(1), type: 'image/png')).detectContentTypeHeader(),
          'image/png');
      expect(baseReq.clone<Object?>(body: HttpBlob(Uint8List(1))).detectContentTypeHeader(), isNull);
      expect(baseReq.clone<Object?>(body: HttpFormData()).detectContentTypeHeader(), isNull);
    });
  });

  group('body serialization', () {
    final baseReq = HttpRequest<Object?>('POST', '/test');
    test('handles a null body', () => expect(baseReq.serializeBody(), isNull));
    test('passes bytes and strings through', () {
      final bytes = Uint8List(4);
      expect(baseReq.clone<Object?>(body: bytes).serializeBody(), same(bytes));
      expect(baseReq.clone<Object?>(body: 'hello world').serializeBody(), 'hello world');
    });
    test('serializes arrays, numbers and objects as json', () {
      expect(baseReq.clone<Object?>(body: ['a', 'b']).serializeBody(), '["a","b"]');
      expect(baseReq.clone<Object?>(body: 314159).serializeBody(), '314159');
      expect(baseReq.clone<Object?>(body: 1.0).serializeBody(), '1');
      expect(baseReq.clone<Object?>(body: {'data': 'test data'}).serializeBody(), '{"data":"test data"}');
    });
    test('serializes parameters as urlencoded', () {
      final params = HttpParams().append('first', 'value').append('second', 'other');
      final withParams = baseReq.clone<Object?>(body: params);
      expect(withParams.serializeBody(), 'first=value&second=other');
      expect(withParams.detectContentTypeHeader(), 'application/x-www-form-urlencoded;charset=UTF-8');
    });
  });

  group('parameter handling', () {
    final baseReq = HttpRequest<Object?>('GET', '/test');
    final params = HttpParams(fromString: 'test=true');
    test('appends parameters to a base URL', () {
      expect(baseReq.clone<Object?>(params: params).urlWithParams, '/test?test=true');
    });
    test('appends parameters to a URL with an empty query string', () {
      expect(baseReq.clone<Object?>(params: params, url: '/test?').urlWithParams, '/test?test=true');
    });
    test('appends parameters to a URL with a query string', () {
      expect(baseReq.clone<Object?>(params: params, url: '/test?other=false').urlWithParams,
          '/test?other=false&test=true');
    });
    test('sets parameters via setParams', () {
      expect(baseReq.clone<Object?>(setParams: {'test': 'false'}).urlWithParams, '/test?test=false');
    });
    test('appends parameters before a fragment', () {
      expect(
          baseReq
              .clone<Object?>(params: HttpParams(fromString: 'auth_token=secret'), url: '/api/data/123#bypass')
              .urlWithParams,
          '/api/data/123?auth_token=secret#bypass');
      expect(baseReq.clone<Object?>(params: params, url: '/test#fragment').urlWithParams, '/test?test=true#fragment');
      expect(baseReq.clone<Object?>(params: params, url: '/test?other=false#fragment').urlWithParams,
          '/test?other=false&test=true#fragment');
      expect(baseReq.clone<Object?>(params: params, url: '/test#frag1#frag2').urlWithParams,
          '/test?test=true#frag1#frag2');
    });
  });

  group('HttpContext', () {
    final isEnabled = HttpContextToken<bool>(() => false);
    final retries = HttpContextToken<int>(() => 0);

    test('returns the default value when unset and stores it', () {
      final context = HttpContext();
      expect(context.get(isEnabled), isFalse);
      expect(context.has(isEnabled), isTrue);
    });

    test('sets, deletes and lists tokens', () {
      final context = HttpContext().set(isEnabled, true).set(retries, 3);
      expect(context.get(isEnabled), isTrue);
      expect(context.get(retries), 3);
      expect(context.keys().toList(), [isEnabled, retries]);
      context.delete(retries);
      expect(context.has(retries), isFalse);
      expect(context.get(retries), 0);
    });
  });

  group('HttpResponse', () {
    test('has sensible defaults', () {
      final resp = HttpResponse<Object?>();
      expect(resp.status, 200);
      expect(resp.statusText, 'OK');
      expect(resp.ok, isTrue);
      expect(resp.url, isNull);
      expect(resp.body, isNull);
      expect(resp.headers, isA<HttpHeaders>());
    });

    test('ok reflects the status', () {
      expect(HttpResponse<Object?>(status: 299).ok, isTrue);
      expect(HttpResponse<Object?>(status: 300).ok, isFalse);
      expect(HttpResponse<Object?>(status: 199).ok, isFalse);
    });

    test('clone() keeps and replaces fields', () {
      final resp = HttpResponse<String>(body: 'b', status: 201, statusText: 'Created', url: '/x');
      final clone = resp.clone<String>();
      expect(clone.body, 'b');
      expect(clone.status, 201);
      expect(clone.statusText, 'Created');
      expect(clone.url, '/x');
      expect(resp.clone<String>(body: 'c').body, 'c');
      expect(resp.clone<String>(status: 202).status, 202);
    });

    test('HttpErrorResponse formats its message', () {
      final ok = HttpErrorResponse(status: 500, statusText: 'Server Error', url: '/api');
      expect(ok.ok, isFalse);
      expect(ok.message, 'Http failure response for /api: 500 Server Error');
      final parse = HttpErrorResponse(status: 200, statusText: 'OK', url: '/api');
      expect(parse.message, 'Http failure during parsing for /api');
      expect(HttpErrorResponse().message, 'Http failure response for (unknown url): undefined undefined');
    });
  });
}
