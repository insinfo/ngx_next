// Port of angular/packages/common/test/cookie_spec.ts.
import 'package:ngx_next/src/common/cookie.dart';
import 'package:test/test.dart';

void main() {
  group('cookies', () {
    test('parses cookies', () {
      const cookie = 'other-cookie=false; xsrf-token=token-value; is_awesome=true; ffo=true;';
      expect(parseCookieValue(cookie, 'xsrf-token'), 'token-value');
    });

    test('handles encoded keys', () => expect(parseCookieValue('whitespace%20token=token-value', 'whitespace token'), 'token-value'));

    test('handles encoded values', () {
      expect(parseCookieValue('token=whitespace%20', 'token'), 'whitespace ');
      expect(parseCookieValue('token=whitespace%0A', 'token'), 'whitespace\n');
    });

    test('sets cookie values to an empty string when missing', () => expect(parseCookieValue('key', 'key'), ''));

    test('returns null when the cookie is not set', () => expect(parseCookieValue('a=b', 'c'), isNull));

    test('strips surrounding DQUOTE characters', () {
      expect(parseCookieValue('k="v"', 'k'), 'v');
      expect(parseCookieValue('k=%22v%22', 'k'), 'v');
      expect(parseCookieValue('k="', 'k'), '"');
    });

    test('keeps the raw value for malformed encodings', () {
      expect(parseCookieValue('k=%ZZ', 'k'), '%ZZ');
      expect(parseCookieValue('k=%FF', 'k'), '%FF');
    });
  });
}
