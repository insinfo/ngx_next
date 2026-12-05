// Port of angular/packages/service-worker/worker/test/localhost_spec.ts.
import 'package:ngx_next/src/service_worker/worker/driver.dart';
import 'package:test/test.dart';

void main() {
  group('isLocalhost', () {
    test('should return true for localhost HTTP URLs', () {
      expect(isLocalhost('http://localhost'), true);
      expect(isLocalhost('http://localhost/'), true);
      expect(isLocalhost('http://localhost:8080'), true);
      expect(isLocalhost('http://localhost:8080/'), true);
      expect(isLocalhost('http://localhost:3000/app'), true);
    });

    test('should return true for localhost HTTPS URLs', () {
      expect(isLocalhost('https://localhost'), true);
      expect(isLocalhost('https://localhost/'), true);
      expect(isLocalhost('https://localhost:8080'), true);
      expect(isLocalhost('https://localhost:8080/'), true);
      expect(isLocalhost('https://localhost:3000/app'), true);
    });

    test('should return true for IPv6 localhost URLs', () {
      expect(isLocalhost('http://[::1]'), true);
      expect(isLocalhost('http://[::1]/'), true);
      expect(isLocalhost('http://[::1]:8080'), true);
      expect(isLocalhost('https://[::1]:8080/'), true);
      expect(isLocalhost('[::1]:3000/path'), true);
    });

    test('should return true for IPv4 localhost (127.x.x.x) URLs', () {
      expect(isLocalhost('http://127.0.0.1'), true);
      expect(isLocalhost('http://127.0.0.1/'), true);
      expect(isLocalhost('http://127.0.0.1:8080'), true);
      expect(isLocalhost('https://127.0.0.1:3000/app'), true);
      expect(isLocalhost('http://127.1.2.3:8080'), true);
      expect(isLocalhost('127.0.0.1:5000/test'), true);
    });

    test('should return true for URLs without protocol', () {
      expect(isLocalhost('localhost'), true);
      expect(isLocalhost('localhost:8080'), true);
      expect(isLocalhost('localhost/path'), true);
      expect(isLocalhost('127.0.0.1'), true);
      expect(isLocalhost('[::1]:8080'), true);
    });

    test('should return false for non-localhost URLs', () {
      expect(isLocalhost('http://example.com'), false);
      expect(isLocalhost('https://angular.dev'), false);
      expect(isLocalhost('http://192.168.1.1'), false);
      expect(isLocalhost('https://10.0.0.1:8080'), false);
      expect(isLocalhost('http://google.com'), false);
    });

    test('should return false for localhost-like domains that are not actual localhost', () {
      expect(isLocalhost('http://mylocalhost.com'), false);
      expect(isLocalhost('https://sub.localhost.domain.com'), false);
      expect(isLocalhost('https://notlocalhost.com'), false);
      expect(isLocalhost('http://localhost.example.com'), false);
      expect(isLocalhost('fake-localhost.net'), false);
    });

    test('should return false for malformed URLs', () {
      expect(isLocalhost(''), false);
      expect(isLocalhost('not-a-url'), false);
      expect(isLocalhost('http://'), false);
    });

    test('should handle edge cases correctly', () {
      expect(isLocalhost('localhost/'), true);
      expect(isLocalhost('localhost:80/'), true);
      expect(isLocalhost('127.0.0.1/'), true);
      expect(isLocalhost('[::1]/'), true);
      expect(isLocalhost('http://localhost/very/long/path'), true);
      expect(isLocalhost('https://127.0.0.1:443/api/endpoint'), true);
    });

    test('should properly handle word boundaries for localhost', () {
      expect(isLocalhost('http://mylocalhost.com'), false);
      expect(isLocalhost('https://sublocalhost.org'), false);
      expect(isLocalhost('notlocalhost.net'), false);

      expect(isLocalhost('http://localhost'), true);
      expect(isLocalhost('localhost:3000'), true);
    });
  });
}
