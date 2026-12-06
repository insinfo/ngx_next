// Port of angular/packages/common/http/test/xsrf_spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/http.dart';
import 'package:ngx_next/http_testing.dart';
import 'package:ngx_next/common.dart' show PlatformLocation;
import 'package:ngx_next/router.dart' show ServerPlatformLocation;
// Angular's ɵHttpXsrfCookieExtractor is private API.
import 'package:ngx_next/src/common/cookie.dart' show parseCookieValue;
import 'package:ngx_next/src/common/http/xsrf.dart' show HttpXsrfCookieExtractor;
import 'package:test/test.dart';

import 'test_util.dart';

class SampleTokenExtractor implements HttpXsrfTokenExtractor {
  SampleTokenExtractor(this.token);
  final String? token;
  @override
  String? getToken() => token;
}

/// A DomAdapter whose `document.cookie` is [cookie] (Angular's spec fakes
/// `DOCUMENT` with `{cookie: ...}`).
class FakeDomAdapter implements DomAdapter {
  FakeDomAdapter(Map<String, String> cookies) : cookie = [for (final e in cookies.entries) '${e.key}=${e.value}'].join('; ');
  @override
  String cookie;
  @override
  String? getCookie(String name) => parseCookieValue(cookie, name);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('HttpXsrfInterceptor', () {
    late HttpClientTestingBackend backend;
    late HttpXsrfInterceptor interceptor;

    EnvironmentInjector create(String? token) {
      final injector = createInjector([
        ValueProvider(HttpXsrfTokenExtractor, SampleTokenExtractor(token)),
        const ValueProvider(XSRF_HEADER_NAME, 'X-XSRF-TOKEN'),
        const ValueProvider(XSRF_ENABLED, true),
        ValueProvider(PlatformLocation, ServerPlatformLocation(url: 'http://sub.example.com/')),
        const ClassProvider(HttpClientTestingBackend, HttpClientTestingBackend.new),
        const ClassProvider(HttpXsrfInterceptor, HttpXsrfInterceptor.new),
      ]);
      interceptor = injector.get<HttpXsrfInterceptor>(HttpXsrfInterceptor);
      backend = injector.get<HttpClientTestingBackend>(HttpClientTestingBackend);
      return injector;
    }

    setUp(() => create('test'));
    tearDown(() => backend.verify());

    TestRequest send(String method, String url, {HttpHeaders? headers}) {
      interceptor
          .intercept(HttpRequest<Object?>(method, url, body: const <String, Object?>{}, headers: headers), backend)
          .listen(null);
      return backend.expectOne(url);
    }

    test('applies XSRF protection to outgoing requests', () {
      final req = send('POST', '/test');
      expect(req.request.headers.get('X-XSRF-TOKEN'), 'test');
      req.flush(<String, Object?>{});
    });

    test('does not apply XSRF protection to GET, HEAD and QUERY requests', () {
      for (final method in ['GET', 'HEAD', 'QUERY']) {
        final req = send(method, '/test');
        expect(req.request.headers.has('X-XSRF-TOKEN'), isFalse, reason: method);
        req.flush(<String, Object?>{});
      }
    });

    test('does not apply XSRF protection to absolute or protocol-relative cross-origin requests', () {
      for (final url in ['https://example.com/test', '//example.com/test']) {
        final req = send('POST', url);
        expect(req.request.headers.has('X-XSRF-TOKEN'), isFalse, reason: url);
        req.flush(<String, Object?>{});
      }
    });

    test('does not apply XSRF protection when the URL uses backslashes or whitespace and is cross-origin', () {
      const urls = [
        r'/\example.com/test',
        r'\\example.com/test',
        r'http:\\example.com/test',
        ' //example.com/test',
        '\x00//example.com/test',
        '\t//example.com/test',
        '/\n/example.com/test',
        'ht\ttp://example.com/test',
      ];
      for (final url in urls) {
        final req = send('POST', url);
        expect(req.request.headers.has('X-XSRF-TOKEN'), isFalse, reason: url);
        req.flush(<String, Object?>{});
      }
    });

    test('applies XSRF protection to same-origin requests', () {
      for (final url in ['http://sub.example.com/test', '//sub.example.com/test']) {
        final req = send('POST', url);
        expect(req.request.headers.has('X-XSRF-TOKEN'), isTrue, reason: url);
        req.flush(<String, Object?>{});
      }
    });

    test('does not overwrite an existing header', () {
      final req = send('POST', '/test', headers: HttpHeaders().set('X-XSRF-TOKEN', 'blah'));
      expect(req.request.headers.get('X-XSRF-TOKEN'), 'blah');
      req.flush(<String, Object?>{});
    });

    test('does not set the header for a null token', () {
      create(null);
      final req = send('POST', '/test');
      expect(req.request.headers.has('X-XSRF-TOKEN'), isFalse);
      req.flush(<String, Object?>{});
    });
  });

  group('HttpXsrfCookieExtractor', () {
    late FakeDomAdapter dom;
    late HttpXsrfCookieExtractor extractor;

    setUp(() {
      dom = FakeDomAdapter({'XSRF-TOKEN': 'test'});
      final injector = createInjector([ValueProvider(DomAdapter, dom)]);
      extractor = injector.runInContext(HttpXsrfCookieExtractor.new);
    });

    test('parses the cookie from document.cookie', () => expect(extractor.getToken(), 'test'));

    test('does not re-parse if document.cookie has not changed', () {
      expect(extractor.getToken(), 'test');
      expect(extractor.getToken(), 'test');
      expect(extractor.parseCount, 1);
    });

    test('re-parses if document.cookie changes', () {
      expect(extractor.getToken(), 'test');
      dom.cookie = 'XSRF-TOKEN=blah';
      expect(extractor.getToken(), 'blah');
      expect(extractor.parseCount, 2);
    });

    test('extracts the token without quotes when enclosed in DQUOTE characters', () {
      dom.cookie = 'XSRF-TOKEN="quoted-token-value"';
      expect(extractor.getToken(), 'quoted-token-value');
    });

    test('extracts the token without quotes when enclosed in URL-encoded DQUOTE characters (%22)', () {
      dom.cookie = 'XSRF-TOKEN=%22quoted-token-value%22';
      expect(extractor.getToken(), 'quoted-token-value');
    });

    test('extracts the token without crashing when the percent-encoding is malformed', () {
      dom.cookie = 'XSRF-TOKEN=%ZZ';
      expect(extractor.getToken(), '%ZZ');
    });

    test('returns null on the server', () {
      final injector = createInjector([ValueProvider(DomAdapter, dom)], platformId: 'server');
      expect(injector.runInContext(HttpXsrfCookieExtractor.new).getToken(), isNull);
    });

    test('uses a custom cookie name', () {
      dom.cookie = 'other=1; MY-XSRF=custom';
      final injector =
          createInjector([ValueProvider(DomAdapter, dom), const ValueProvider(XSRF_COOKIE_NAME, 'MY-XSRF')]);
      expect(injector.runInContext(HttpXsrfCookieExtractor.new).getToken(), 'custom');
    });
  });

  group('provideHttpClient XSRF configuration', () {
    test('adds the token from the cookie to mutating same-origin requests', () async {
      final s = setUpHttpTesting([
        withXsrfConfiguration(cookieName: 'C', headerName: 'X-C')
      ], [
        ValueProvider(DomAdapter, FakeDomAdapter({'C': 'tok'})),
        ValueProvider(PlatformLocation, ServerPlatformLocation(url: 'http://localhost/')),
      ]);
      final res = s.client.post<Object?>('/api', 1).first;
      final req = s.backend.expectOne('/api');
      expect(req.request.headers.get('X-C'), 'tok');
      req.flush('ok');
      await res;
    });

    test('withNoXsrfProtection disables it', () async {
      final s = setUpHttpTesting([
        withNoXsrfProtection()
      ], [
        ValueProvider(DomAdapter, FakeDomAdapter({'XSRF-TOKEN': 'tok'})),
        ValueProvider(PlatformLocation, ServerPlatformLocation(url: 'http://localhost/')),
      ]);
      final res = s.client.post<Object?>('/api', 1).first;
      final req = s.backend.expectOne('/api');
      expect(req.request.headers.has('X-XSRF-TOKEN'), isFalse);
      req.flush('ok');
      await res;
    });

    test('a contradictory configuration throws', () {
      expect(() => provideHttpClient([withXsrfConfiguration(), withNoXsrfProtection()]), throwsStateError);
    });
  });
}
