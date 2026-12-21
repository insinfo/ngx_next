// Port of angular-cli/packages/angular/ssr/test/utils/validation_spec.ts (22.3.0).
library;

import 'dart:convert';

import 'package:ngx_next/src/common/util/console.dart';
import 'package:ngx_next/src/ssr/fetch.dart';
import 'package:ngx_next/src/ssr/validation.dart';
import 'package:test/test.dart';

Request req(String url, [Map<String, String> headers = const {}]) => Request(url, headers: Headers(headers));

Matcher throwsMessage(Object message) => throwsA(isA<FormatException>()
    .having((e) => e.message, 'message', message is RegExp ? matches(message) : equals(message)));

void main() {
  final warnings = <String>[];
  setUp(() {
    warnings.clear();
    consoleSink = (level, message) => warnings.add(message);
  });

  group('getFirstHeaderValue', () {
    test('values', () {
      expect(getFirstHeaderValue('value1, value2'), 'value1');
      expect(getFirstHeaderValue('value1'), 'value1');
      expect(getFirstHeaderValue(['value1', 'value2']), 'value1');
      expect(getFirstHeaderValue(null), isNull);
      expect(getFirstHeaderValue(''), '');
    });
  });

  group('parseForwardedHeader', () {
    test('should return an empty object for null or empty string', () {
      expect(parseForwardedHeader(null), isEmpty);
      expect(parseForwardedHeader(''), isEmpty);
    });
    test('should parse simple parameters correctly, case-insensitively, with whitespace', () {
      const expected = {'host': 'example.com', 'proto': 'https'};
      expect(parseForwardedHeader('host=example.com;proto=https'), expected);
      expect(parseForwardedHeader('Host=example.com;PROTO=https'), expected);
      expect(parseForwardedHeader('  host  =  example.com  ;  proto  =  https  '), expected);
      expect(parseForwardedHeader('host="example.com";proto="https"'), expected);
    });
    test('quoted strings: escaped characters, semicolons and commas', () {
      expect(parseForwardedHeader(r'host="example.com\"escaped\"";proto=https'),
          {'host': 'example.com"escaped"', 'proto': 'https'});
      expect(parseForwardedHeader('host="example.com;with;semicolons";proto=https'),
          {'host': 'example.com;with;semicolons', 'proto': 'https'});
      expect(parseForwardedHeader('host="example.com,with,commas";proto=https'),
          {'host': 'example.com,with,commas', 'proto': 'https'});
    });
    test('should only parse the first (leftmost) element in a comma-separated list', () {
      expect(parseForwardedHeader('host=example.com;proto=https, for=192.0.2.60;proto=http'),
          {'host': 'example.com', 'proto': 'https'});
    });
    test('parameters without values, empty values, spaces in values and names', () {
      expect(parseForwardedHeader('host; proto=https'), {'proto': 'https'});
      expect(parseForwardedHeader('host=; proto=https'), {'host': '', 'proto': 'https'});
      expect(parseForwardedHeader('host=example.com extra; proto=https'), {'host': 'example.com', 'proto': 'https'});
      expect(parseForwardedHeader('ho st=value; proto=https'), {'st': 'value', 'proto': 'https'});
    });
  });

  group('normalizeTrustProxyHeaders', () {
    test('values', () {
      expect(normalizeTrustProxyHeaders(null), isEmpty);
      expect(normalizeTrustProxyHeaders(false), isEmpty);
      expect(normalizeTrustProxyHeaders(true), {'*'});
      expect(normalizeTrustProxyHeaders(['X-Forwarded-Host', 'X-Forwarded-Proto']), {'x-forwarded-host', 'x-forwarded-proto'});
      expect(normalizeTrustProxyHeaders(['Forwarded']), {'forwarded'});
    });
    test('errors', () {
      Matcher error(String m) => throwsA(isA<ArgumentError>().having((e) => e.message, 'message', m));
      expect(() => normalizeTrustProxyHeaders(['*']), error('"*" is not allowed as a value for the "trustProxyHeaders" option.'));
      expect(() => normalizeTrustProxyHeaders(['X-Forwarded-Host', '*']),
          error('"*" is not allowed as a value for the "trustProxyHeaders" option.'));
      for (final h in ['invalid-header', 'x-forward-host']) {
        expect(() => normalizeTrustProxyHeaders([h]),
            error('"$h" is not a valid proxy header. Trusted proxy headers must be "forwarded" or start with "x-forwarded-".'));
      }
    });
  });

  group('validateUrl', () {
    final allowedHosts = {'example.com', '*.google.com'};
    test('allowed, wildcard and subdomain hostnames', () {
      validateUrl(Uri.parse('http://example.com'), allowedHosts);
      validateUrl(Uri.parse('http://foo.google.com'), allowedHosts);
      validateUrl(Uri.parse('http://sub.foo.google.com'), allowedHosts);
    });
    test('should throw for disallowed hostname, and not match the base domain for a wildcard', () {
      expect(() => validateUrl(Uri.parse('http://evil.com'), allowedHosts),
          throwsMessage(RegExp('URL with hostname "evil.com" is not allowed')));
      expect(() => validateUrl(Uri.parse('http://google.com'), allowedHosts),
          throwsMessage(RegExp('URL with hostname "google.com" is not allowed')));
    });
    test('should pass for all hostnames when "*" is used', () {
      for (final host in ['example.com', 'google.com', 'evil.com']) {
        validateUrl(Uri.parse('http://$host'), {'*'});
      }
    });
  });

  group('validateRequest', () {
    final allowedHosts = {'example.com'};
    test('should pass for valid requests', () {
      validateRequest(req('http://example.com', {'x-forwarded-port': '443', 'x-forwarded-proto': 'https'}), allowedHosts, false);
      validateRequest(req('http://evil.com'), allowedHosts, true);
      validateRequest(req('http://example.com', {'x-forwarded-proto': 'HTTP'}), allowedHosts, false);
      validateRequest(req('http://example.com', {'forwarded': 'host=example.com;proto=https'}), allowedHosts, false);
    });
    test('should throw if URL hostname is invalid', () {
      expect(() => validateRequest(req('http://evil.com'), allowedHosts, false),
          throwsMessage(RegExp('URL with hostname "evil.com" is not allowed')));
    });
    test('invalid x-forwarded-port and x-forwarded-proto', () {
      expect(() => validateRequest(req('http://example.com', {'x-forwarded-port': 'abc'}), allowedHosts, false),
          throwsMessage('Header "x-forwarded-port" must be a numeric value.'));
      expect(() => validateRequest(req('http://example.com', {'x-forwarded-proto': 'ftp'}), allowedHosts, false),
          throwsMessage('Header "x-forwarded-proto" must be either "http" or "https".'));
    });
    test('host headers with characters that are not allowed', () {
      for (final (name, value) in [
        ('host', 'example.com/bad'),
        ('host', 'example.com?query=1'),
        ('x-forwarded-host', 'example.com/bad'),
      ]) {
        expect(() => validateRequest(req('http://example.com', {name: value}), allowedHosts, false),
            throwsMessage('Header "$name" with value "$value" contains characters that are not allowed.'));
      }
    });
    test('the forwarded header', () {
      expect(() => validateRequest(req('http://example.com', {'forwarded': 'host="example.com/bad"'}), allowedHosts, false),
          throwsMessage('Header "Forwarded "host"" with value "example.com/bad" contains characters that are not allowed.'));
      expect(() => validateRequest(req('http://example.com', {'forwarded': 'host=evil.com'}), allowedHosts, false),
          throwsMessage('Header "Forwarded "host"" with value "evil.com" is not allowed.'));
      expect(() => validateRequest(req('http://example.com', {'forwarded': 'proto=ftp'}), allowedHosts, false),
          throwsMessage('Header "forwarded" proto parameter must be either "http" or "https".'));
    });
    test('should throw error if x-forwarded-prefix is invalid', () {
      const inputs = [
        '//evil', r'\\evil', r'/\evil', r'\/evil', r'\evil', '/./', '/../', '/foo/./bar', '/foo/../bar', '/.', '/..', //
        './', '../', r'.\', r'..\', r'/foo/.\bar', r'/foo/..\bar', '.', '..', 'https://attacker.com', '%2f%2f', '%5C',
        'http://localhost', 'foo',
      ];
      for (final prefix in inputs) {
        expect(() => validateRequest(req('https://example.com', {'x-forwarded-prefix': prefix}), allowedHosts, false),
            throwsMessage('Header "x-forwarded-prefix" is invalid. It must start with a "/" and contain '
                'only alphanumeric characters, hyphens, and underscores, separated by single slashes.'),
            reason: prefix);
      }
    });
    test('should validate x-forwarded-prefix with valid usage', () {
      for (final prefix in ['/foo', '/foo/baz', '/v1', '/app_name', '/', '/my-app']) {
        validateRequest(req('https://example.com', {'x-forwarded-prefix': prefix}), allowedHosts, false);
      }
    });
  });

  group('sanitizeRequestHeaders', () {
    final base = {'host': 'example.com', 'x-forwarded-host': 'evil.com', 'x-forwarded-proto': 'https'};
    test('should scrub unallowed proxy headers by default and with false', () {
      for (final trust in [null, false]) {
        final secured = sanitizeRequestHeaders(req('http://example.com', base), normalizeTrustProxyHeaders(trust));
        expect(secured.headers.get('host'), 'example.com');
        expect(secured.headers.has('x-forwarded-host'), isFalse);
        expect(secured.headers.has('x-forwarded-proto'), isFalse);
      }
      expect(warnings.first, startsWith('Received "x-forwarded-host" header but "trustProxyHeaders" was not set up to allow it.'));
    });
    test('should only retain allowed proxy headers when explicitly provided', () {
      final secured = sanitizeRequestHeaders(
          req('http://example.com', {...base, 'x-forwarded-host': 'proxy.com'}), normalizeTrustProxyHeaders(['x-forwarded-host']));
      expect(secured.headers.get('host'), 'example.com');
      expect(secured.headers.get('x-forwarded-host'), 'proxy.com');
      expect(secured.headers.has('x-forwarded-proto'), isFalse);
    });
    test('should retain all proxy headers when trustProxyHeaders is true', () {
      final secured = sanitizeRequestHeaders(
          req('http://example.com', {...base, 'x-forwarded-host': 'proxy.com', 'x-forwarded-email': 'user@example.com'}),
          normalizeTrustProxyHeaders(true));
      expect(secured.headers.get('x-forwarded-host'), 'proxy.com');
      expect(secured.headers.get('x-forwarded-proto'), 'https');
      expect(secured.headers.get('x-forwarded-email'), 'user@example.com');
    });
    test('should not clone the request if no proxy headers need to be removed', () {
      final r = req('http://example.com', {'accept': 'application/json'});
      final secured = sanitizeRequestHeaders(r, normalizeTrustProxyHeaders(false));
      expect(identical(secured, r), isTrue);
    });
    test('the forwarded header', () {
      final scrubbed = sanitizeRequestHeaders(
          req('http://example.com', {'host': 'example.com', 'forwarded': 'host=evil.com;proto=https'}), normalizeTrustProxyHeaders(null));
      expect(scrubbed.headers.has('forwarded'), isFalse);
      final kept = sanitizeRequestHeaders(req('http://example.com', {'host': 'example.com', 'forwarded': 'host=proxy.com;proto=https'}),
          normalizeTrustProxyHeaders(['forwarded']));
      expect(kept.headers.get('forwarded'), 'host=proxy.com;proto=https');
    });
    test('should transfer the request body and preserve the abort signal when removing unallowed headers', () async {
      final controller = AbortController();
      final r = Request('http://example.com',
          method: 'POST',
          body: Stream.value(utf8.encode('test body')),
          signal: controller.signal,
          headers: Headers({'host': 'example.com', 'x-forwarded-host': 'evil.com'}));
      final secured = sanitizeRequestHeaders(r, normalizeTrustProxyHeaders(null));
      controller.abort();
      expect(secured.signal.aborted, isTrue);
      expect(await secured.text(), 'test body');
    });
  });
}
