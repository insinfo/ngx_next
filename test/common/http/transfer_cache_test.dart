// Port of angular/packages/common/http/test/transfer_cache_spec.ts.
import 'dart:convert';
import 'dart:typed_data';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/http.dart';
import 'package:ngx_next/http_testing.dart';
import 'package:ngx_next/src/common/http/sha256.dart';
import 'package:ngx_next/src/common/http/transfer_cache.dart' show CACHE_OPTIONS, TransferCacheConfig;
import 'package:test/test.dart';

import 'test_util.dart';

const _body = 'b';
const _headers = 'h';
const _status = 's';
const _statusText = 'st';
const _reqUrl = 'u';
const _responseType = 'rt';

late EnvironmentInjector injector;
late HttpClient client;
late HttpTestingController backend;
late TransferState transferState;

void configure({
  String platformId = 'server',
  HttpTransferCacheOptions options = const HttpTransferCacheOptions(),
  Map<String, String>? originMap,
  TransferState? state,
}) {
  transferState = state ?? TransferState();
  injector = createInjector([
    ValueProvider(TransferState, transferState),
    withHttpTransferCache(options),
    provideHttpClient(),
    provideHttpClientTesting(),
    if (originMap != null) ValueProvider(HTTP_TRANSFER_CACHE_ORIGIN_MAP, originMap),
  ], platformId: platformId);
  client = injector.get<HttpClient>(HttpClient);
  backend = injector.get<HttpTestingController>(HttpTestingController);
}

/// What the bootstrap listener does once the application is stable.
void appBecameStable() => injector.get<TransferCacheConfig>(CACHE_OPTIONS).isCacheActive = false;

Future<HttpResponse<Object?>> request(
  String url, {
  String method = 'GET',
  Object? body,
  HttpHeaders? headers,
  HttpParams? params,
  HttpTransferCacheRequestOptions? transferCache,
  HttpRequestCredentials? credentials,
  HttpRequestCache? cache,
  bool withCredentials = false,
  HttpResponseType<Object?>? responseType,
}) =>
    client
        .requestResponse<Object?>(method, url,
            body: body,
            headers: headers,
            params: params,
            transferCache: transferCache,
            credentials: credentials,
            cache: cache,
            withCredentials: withCredentials,
            responseType: responseType)
        .first;

Future<HttpResponse<Object?>> makeRequestAndExpectOne(
  String url,
  Object? responseBody, {
  String method = 'GET',
  Object? body,
  HttpHeaders? headers,
  HttpHeaders? responseHeaders,
  HttpParams? params,
  HttpTransferCacheRequestOptions? transferCache,
  HttpRequestCredentials? credentials,
  HttpRequestCache? cache,
  bool withCredentials = false,
  HttpResponseType<Object?>? responseType,
}) async {
  final response = request(url,
      method: method,
      body: body,
      headers: headers,
      params: params,
      transferCache: transferCache,
      credentials: credentials,
      cache: cache,
      withCredentials: withCredentials,
      responseType: responseType);
  await Future<void>.delayed(Duration.zero);
  backend.expectOne(params == null ? url : '$url?$params').flush(responseBody, headers: responseHeaders ?? headers);
  return response;
}

Future<HttpResponse<Object?>> makeRequestAndExpectNone(
  String url, {
  String method = 'GET',
  Object? body,
  HttpHeaders? headers,
  HttpTransferCacheRequestOptions? transferCache,
}) async {
  final response = request(url, method: method, body: body, headers: headers, transferCache: transferCache);
  await Future<void>.delayed(Duration.zero);
  backend.expectNone(url);
  return response;
}

void main() {
  group('generateHash', () {
    test('generates standard SHA-256 hashes', () {
      final cases = {
        '': 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
        'hello': '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824',
        'angular': 'a39f899adb17e2b43435d9759f925d89b0226cfbe1b5b231336ef716e6f99d23',
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789':
            '540363d1071a002997290cd8f4a2bdf3acd0355ffad3b3f25f52aad6ebad936a',
        'Angular \u{1F680}': '043f3e39eaee0ff7deee573e4247050d39a5b3d2b551aa4c727a614f97e32154',
        'a' * 55: '9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318',
        'a' * 56: 'b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a',
        'a' * 63: '7d3e74a05d7db15bce4ad9ec0658ea98e3f06eeecf16b4c6fff2da457ddc2f34',
        'a' * 64: 'ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb',
        'a' * 65: '635361c48bb9eab14198e76ea8ab7f1a41685d6ad62aa9146d301d4f17eb0ae0',
        'a' * 1000: '41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3',
      };
      cases.forEach((input, expected) => expect(generateHash(input), expected, reason: input));
    });
  });

  group('withHttpTransferCache', () {
    setUp(configure);

    test('stores HTTP calls in cache when the application is not stable', () async {
      await makeRequestAndExpectOne('/test', 'foo');
      final key = StateKey<Object?>(transferState.store.keys.first);
      expect((transferState.get(key, null)! as Map)[_body], 'foo');
    });

    test('caches arraybuffer responses', () async {
      final testData = Uint8List.fromList([1, 2, 3, 4, 5]);
      final first =
          await makeRequestAndExpectOne('/test-arraybuffer', testData, responseType: HttpResponseType.arrayBuffer);
      expect(first.body, testData);
      final stored = transferState.store.values.first! as Map;
      expect(stored[_body], base64Encode(testData));
      expect(stored[_responseType], 'arraybuffer');
      // The cache key includes the response type: a json request is a miss.
      await makeRequestAndExpectOne('/test-arraybuffer', 'json');
    });

    test('serves cached arraybuffer and blob responses with the right type', () async {
      final testData = Uint8List.fromList([9, 8, 7]);
      await makeRequestAndExpectOne('/bytes', testData, responseType: HttpResponseType.arrayBuffer);
      final cached = await request('/bytes', responseType: HttpResponseType.arrayBuffer);
      backend.expectNone('/bytes');
      expect(cached.body, isA<Uint8List>());
      expect(cached.body, testData);

      await makeRequestAndExpectOne('/blob', HttpBlob(testData), responseType: HttpResponseType.blob);
      final cachedBlob = await request('/blob', responseType: HttpResponseType.blob);
      backend.expectNone('/blob');
      expect(await (cachedBlob.body! as HttpBlob).bytes(), testData);
    });

    test('stops storing HTTP calls after the application becomes stable', () async {
      await makeRequestAndExpectOne('/test-1', 'foo');
      await makeRequestAndExpectOne('/test-2', 'buzz');
      appBecameStable();
      await makeRequestAndExpectOne('/test-3', 'bar');
      expect(jsonDecode(transferState.toJson()), {
        'd501aa2d57b63a95df74e3b0558782b71b077974e968ed303cd30b27e4b70702': {
          _body: 'foo',
          _headers: <String, Object?>{},
          _status: 200,
          _statusText: 'OK',
          _reqUrl: '/test-1',
          _responseType: 'json',
        },
        'ceddc6689dc1f2fc3a0b8c364b6e00a79b99a149f27e84da87cec03d44c150c8': {
          _body: 'buzz',
          _headers: <String, Object?>{},
          _status: 200,
          _statusText: 'OK',
          _reqUrl: '/test-2',
          _responseType: 'json',
        },
      });
    });

    test('uses calls from cache when present and the application is not stable', () async {
      await makeRequestAndExpectOne('/test-1', 'foo');
      final cached = await makeRequestAndExpectNone('/test-1');
      expect(cached.body, 'foo');
      expect(cached.url, '/test-1');
    });

    test('does not use calls from cache once the application is stable', () async {
      await makeRequestAndExpectOne('/test-1', 'foo');
      appBecameStable();
      await makeRequestAndExpectOne('/test-1', 'foo');
    });

    test('differentiates calls with different parameters', () async {
      await makeRequestAndExpectOne('/test-1?foo=1', 'foo');
      await makeRequestAndExpectOne('/test-1', 'foo');
      await makeRequestAndExpectOne('/test-1?foo=2', 'buzz');
      expect((await makeRequestAndExpectNone('/test-1?foo=1')).body, 'foo');
    });

    test('differentiates repeated parameters from scalar comma parameters', () async {
      final scalar =
          await makeRequestAndExpectOne('/test-params', 'scalar', params: HttpParams().set('role', 'user,admin'));
      final repeated = await makeRequestAndExpectOne('/test-params', 'repeated',
          params: HttpParams().append('role', 'user').append('role', 'admin'));
      final cached = request('/test-params', params: HttpParams().append('role', 'user').append('role', 'admin'));
      await Future<void>.delayed(Duration.zero);
      backend.expectNone('/test-params?role=user&role=admin');
      expect(scalar.body, 'scalar');
      expect(repeated.body, 'repeated');
      expect((await cached).body, 'repeated');
    });

    test('param order does not matter for the key', () async {
      await makeRequestAndExpectOne('/p', 'x', params: HttpParams().set('a', '1').set('b', '2'));
      final cached = request('/p', params: HttpParams().set('b', '2').set('a', '1'));
      await Future<void>.delayed(Duration.zero);
      backend.expectNone('/p?b=2&a=1');
      expect((await cached).body, 'x');
    });

    test('skips the cache when specified', () async {
      await makeRequestAndExpectOne('/test-1?foo=1', 'foo', transferCache: HttpTransferCacheRequestOptions.disabled);
      await makeRequestAndExpectOne('/test-1?foo=1', 'foo');
      await makeRequestAndExpectNone('/test-1?foo=1');
    });

    test('does not cache POST requests by default', () async {
      await makeRequestAndExpectOne('/test-1?foo=1', 'post-body', method: 'POST');
      await makeRequestAndExpectOne('/test-1?foo=1', 'body2', method: 'POST');
      final response = await makeRequestAndExpectOne('/test-1?foo=1', 'body2', method: 'POST');
      expect(response.body, 'body2');
    });

    test('caches POST with the transferCache option', () async {
      await makeRequestAndExpectOne('/test-1', 'r',
          method: 'POST', body: 'foo', transferCache: const HttpTransferCacheRequestOptions());
      await makeRequestAndExpectNone('/test-1',
          method: 'POST', body: 'foo', transferCache: const HttpTransferCacheRequestOptions());
      await makeRequestAndExpectOne('/test-1', 'r',
          method: 'POST', body: 'bar', transferCache: const HttpTransferCacheRequestOptions());
    });

    test('differentiates POST requests with an ambiguous url/body boundary', () async {
      const opt = HttpTransferCacheRequestOptions();
      await makeRequestAndExpectOne('/items/a', 'r', method: 'POST', body: 'b|c', transferCache: opt);
      await makeRequestAndExpectNone('/items/a', method: 'POST', body: 'b|c', transferCache: opt);
      await makeRequestAndExpectOne('/items/a|b', 'r', method: 'POST', body: 'c', transferCache: opt);
    });

    test('caches POST with differing bodies in object and HttpParams form', () async {
      const opt = HttpTransferCacheRequestOptions();
      await makeRequestAndExpectOne('/test-1', 'r', method: 'POST', body: {'foo': true}, transferCache: opt);
      await makeRequestAndExpectNone('/test-1', method: 'POST', body: {'foo': true}, transferCache: opt);
      await makeRequestAndExpectOne('/test-1', 'r', method: 'POST', body: {'foo': false}, transferCache: opt);
      await makeRequestAndExpectOne('/test-2', 'r',
          method: 'POST', body: HttpParams(fromString: 'foo=1&a=2'), transferCache: opt);
      // Like Angular, `HttpParams` bodies are keyed by their serialization
      // (only native `URLSearchParams` bodies are sorted).
      await makeRequestAndExpectNone('/test-2',
          method: 'POST', body: HttpParams(fromString: 'foo=1&a=2'), transferCache: opt);
      await makeRequestAndExpectOne('/test-2', 'r',
          method: 'POST', body: HttpParams(fromString: 'foo=2'), transferCache: opt);
    });

    test('does not cache headers by default', () async {
      await makeRequestAndExpectOne('/test-1?foo=1', 'foo',
          headers: HttpHeaders({'foo': 'foo', 'bar': 'bar'}), transferCache: const HttpTransferCacheRequestOptions());
      final response = await makeRequestAndExpectNone('/test-1?foo=1');
      expect(response.headers.keys(), isEmpty);
    });

    test('caches the included headers (case insensitive)', () async {
      const opt = HttpTransferCacheRequestOptions(includeHeaders: ['foo', 'baz']);
      await makeRequestAndExpectOne('/test-1?foo=1', 'foo',
          headers: HttpHeaders({'foo': 'foo', 'bar': 'bar', 'BAZ': 'baz'}), transferCache: opt);
      final response = await makeRequestAndExpectNone('/test-1?foo=1', transferCache: opt);
      expect(response.headers.keys().length, 2);
      expect(response.headers.get('foo'), 'foo');
      expect(response.headers.get('baz'), 'baz');
    });

    test('does not cache requests with authorization headers or credentials', () async {
      for (final h in ['Authorization', 'Proxy-Authorization', 'Cookie']) {
        await makeRequestAndExpectOne('/auth', 'x', headers: HttpHeaders({h: 'secret'}));
        await makeRequestAndExpectOne('/auth', 'x', headers: HttpHeaders({h: 'secret'}));
      }
      await makeRequestAndExpectOne('/cred', 'x', withCredentials: true);
      await makeRequestAndExpectOne('/cred', 'x', withCredentials: true);
      for (final c in [HttpRequestCredentials.include, HttpRequestCredentials.sameOrigin]) {
        await makeRequestAndExpectOne('/cred-${c.name}', 'x', credentials: c);
        await makeRequestAndExpectOne('/cred-${c.name}', 'x', credentials: c);
      }
      await makeRequestAndExpectOne('/omit', 'x', credentials: HttpRequestCredentials.omit);
      await makeRequestAndExpectNone('/omit');
    });

    test('does not cache non-cacheable responses', () async {
      for (final h in <Map<String, Object>>[
        {'Cache-Control': 'no-store'},
        {'Cache-Control': 'private'},
        {'Set-Cookie': 'a=b'},
        {'Cache-Control': 'max-age=0, no-store'},
        {'Cache-Control': 'public, PRIVATE'},
        {'Cache-Control': 'NO-STORE'},
      ]) {
        final url = '/r${h.values.first}';
        await makeRequestAndExpectOne(url, 'x', responseHeaders: HttpHeaders(h));
        await makeRequestAndExpectOne(url, 'x');
      }
    });

    test('caches cacheable responses', () async {
      for (final h in <Map<String, Object>>[
        {'Cache-Control': 'public'},
        {'Cache-Control': 'max-age=3600'},
        {},
      ]) {
        final url = '/c${h.isEmpty ? '' : h.values.first}';
        await makeRequestAndExpectOne(url, 'x', responseHeaders: HttpHeaders(h));
        await makeRequestAndExpectNone(url);
      }
    });

    test('does not cache requests forbidding caching', () async {
      await makeRequestAndExpectOne('/q1', 'x', headers: HttpHeaders({'Cache-Control': 'no-store'}));
      await makeRequestAndExpectOne('/q1', 'x', headers: HttpHeaders({'Cache-Control': 'no-store'}));
      await makeRequestAndExpectOne('/q2', 'x', headers: HttpHeaders({'Cache-Control': 'no-cache'}));
      await makeRequestAndExpectOne('/q2', 'x', headers: HttpHeaders({'Cache-Control': 'no-cache'}));
      await makeRequestAndExpectOne('/q3', 'x',
          headers: HttpHeaders({'Cache-Control': 'max-age=0'}).append('Cache-Control', 'no-store'));
      await makeRequestAndExpectOne('/q3', 'x',
          headers: HttpHeaders({'Cache-Control': 'max-age=0'}).append('Cache-Control', 'no-store'));
      await makeRequestAndExpectOne('/q4', 'x', cache: HttpRequestCache.noStore);
      await makeRequestAndExpectOne('/q4', 'x', cache: HttpRequestCache.noStore);
      await makeRequestAndExpectOne('/q5', 'x', cache: HttpRequestCache.noCache);
      await makeRequestAndExpectOne('/q5', 'x', cache: HttpRequestCache.noCache);
      await makeRequestAndExpectOne('/q6', 'x', headers: HttpHeaders({'Cache-Control': 'max-age=60'}));
      final cached = request('/q6', headers: HttpHeaders({'Cache-Control': 'max-age=60'}));
      await Future<void>.delayed(Duration.zero);
      backend.expectNone('/q6');
      expect((await cached).body, 'x');
    });
  });

  group('caching in the browser', () {
    test('skips storing in the transfer cache', () async {
      configure(platformId: 'browser');
      await makeRequestAndExpectOne('/test-1?foo=1', 'foo');
      await makeRequestAndExpectOne('/test-1?foo=1', 'foo');
      expect(transferState.isEmpty, isTrue);
    });

    test('uses responses transferred from the server', () async {
      configure();
      await makeRequestAndExpectOne('/test-1', 'from server', responseHeaders: HttpHeaders({'x': 'y'}));
      final serialized = transferState.toJson();
      final clientState = TransferState()..store.addAll((jsonDecode(serialized) as Map).cast<String, Object?>());
      configure(platformId: 'browser', state: clientState);
      final cached = await makeRequestAndExpectNone('/test-1');
      expect(cached.body, 'from server');
      appBecameStable();
      await makeRequestAndExpectOne('/test-1', 'fresh');
    });
  });

  group('caching with global settings', () {
    test('filter decides what is cached', () async {
      configure(options: HttpTransferCacheOptions(filter: (req) => req.url.contains('include')));
      await makeRequestAndExpectOne('/include', 'x');
      await makeRequestAndExpectNone('/include');
      await makeRequestAndExpectOne('/exclude', 'x');
      await makeRequestAndExpectOne('/exclude', 'x');
    });

    test('includePostRequests, includeHeaders and auth headers', () async {
      configure(
          options: const HttpTransferCacheOptions(
              includePostRequests: true, includeHeaders: ['foo'], includeRequestsWithAuthHeaders: true));
      await makeRequestAndExpectOne('/post', 'x', method: 'POST', body: 'b');
      await makeRequestAndExpectNone('/post', method: 'POST', body: 'b');
      await makeRequestAndExpectOne('/h', 'x', headers: HttpHeaders({'foo': 'foo', 'bar': 'bar'}));
      final withHeaders = await makeRequestAndExpectNone('/h');
      expect(withHeaders.headers.keys(), ['foo']);
      await makeRequestAndExpectOne('/h2', 'x',
          headers: HttpHeaders({'foo': 'foo', 'bar': 'bar'}),
          transferCache: const HttpTransferCacheRequestOptions(includeHeaders: []));
      expect((await makeRequestAndExpectNone('/h2')).headers.keys(), isEmpty);
      await makeRequestAndExpectOne('/auth', 'x', headers: HttpHeaders({'Authorization': 'a'}));
      await makeRequestAndExpectNone('/auth', headers: HttpHeaders({'Authorization': 'a'}));
      // Credentials still disable caching.
      await makeRequestAndExpectOne('/cred', 'x', withCredentials: true);
      await makeRequestAndExpectOne('/cred', 'x', withCredentials: true);
    });

    test('includeRequestsWithCredentials and includeNonCacheableRequests', () async {
      configure(
          options:
              const HttpTransferCacheOptions(includeRequestsWithCredentials: true, includeNonCacheableRequests: true));
      await makeRequestAndExpectOne('/cred', 'x', withCredentials: true);
      final cred = request('/cred', withCredentials: true);
      await Future<void>.delayed(Duration.zero);
      backend.expectNone('/cred');
      await cred;
      await makeRequestAndExpectOne('/ns', 'x', responseHeaders: HttpHeaders({'Cache-Control': 'no-store'}));
      await makeRequestAndExpectNone('/ns');
      await makeRequestAndExpectOne('/mode', 'x', cache: HttpRequestCache.noStore);
      final mode = request('/mode', cache: HttpRequestCache.noStore);
      await Future<void>.delayed(Duration.zero);
      backend.expectNone('/mode');
      await mode;
    });
  });

  group('caching with public origins', () {
    test('caches with the public origin', () async {
      configure(originMap: {'http://internal-domain.com:1234': 'https://external-domain.net:443'});
      await makeRequestAndExpectOne('http://internal-domain.com:1234/test-1?foo=1', 'foo');
      final cached = await makeRequestAndExpectNone('https://external-domain.net:443/test-1?foo=1');
      expect(cached.url, 'https://external-domain.net:443/test-1?foo=1');
    });

    test('caches normally when there is no mapping for the origin', () async {
      configure(originMap: {'http://internal-domain.com:1234': 'https://external-domain.net:443'});
      await makeRequestAndExpectOne('https://other.internal-domain.com:1234/test-1?foo=1', 'foo');
      await makeRequestAndExpectNone('https://other.internal-domain.com:1234/test-1?foo=1');
    });

    test('throws when the origin map has extra paths', () async {
      configure(originMap: {'http://internal-domain.com:1234': 'https://external-domain.net:443/path'});
      await expectLater(
          request('http://internal-domain.com:1234/path/test-1'),
          throwsA(predicate(
              (e) => '$e'.contains('NG02804: Angular detected a URL with a path segment in the value provided for the '
                  '`HTTP_TRANSFER_CACHE_ORIGIN_MAP` token: https://external-domain.net:443/path. '
                  'The map should only contain origins without any other segments.'))));
    });
  });
}
