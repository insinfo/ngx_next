// Port of angular/packages/core/test/sanitization/url_sanitizer_spec.ts.
library;

import 'package:ngx_next/src/common/util/console.dart';
import 'package:ngx_next/src/core/sanitization/url_sanitizer.dart';
import 'package:test/test.dart';

void main() {
  group('URL sanitizer', () {
    late List<String> logMsgs;
    late void Function(String, String) originalSink;

    setUp(() {
      logMsgs = [];
      originalSink = consoleSink;
      consoleSink = (level, msg) {
        if (level == 'warn') logMsgs.add(msg);
      };
    });

    tearDown(() {
      consoleSink = originalSink;
    });

    test('reports unsafe URLs', () {
      expect(sanitizeUrlInternal('javascript:evil()'), 'unsafe:javascript:evil()');
      expect(logMsgs.join('\n'), matches(RegExp('sanitizing unsafe URL value')));
    });

    group('valid URLs', () {
      const validUrls = [
        '',
        'http://abc',
        'HTTP://abc',
        'https://abc',
        'HTTPS://abc',
        'ftp://abc',
        'FTP://abc',
        'mailto:me@example.com',
        'MAILTO:me@example.com',
        'tel:123-123-1234',
        'TEL:123-123-1234',
        '#anchor',
        '/page1.md',
        'http://JavaScript/my.js',
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/', // Truncated.
        'data:video/webm;base64,iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/',
        'data:audio/opus;base64,iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/',
        'unknown-scheme:abc',
      ];
      for (final url in validUrls) {
        test('valid $url', () => expect(sanitizeUrlInternal(url), url));
      }
    });

    group('invalid URLs', () {
      final invalidUrls = [
        'javascript:evil()',
        'JavaScript:abc',
        ' javascript:abc',
        ' \n Java\n Script:abc',
        '&#106;&#97;&#118;&#97;&#115;&#99;&#114;&#105;&#112;&#116;&#58;',
        '&#106&#97;&#118;&#97;&#115;&#99;&#114;&#105;&#112;&#116;&#58;',
        '&#106 &#97;&#118;&#97;&#115;&#99;&#114;&#105;&#112;&#116;&#58;',
        '&#0000106&#0000097&#0000118&#0000097&#0000115&#0000099&#0000114&#0000105&#0000112&#0000116&#0000058',
        '&#x6A&#x61&#x76&#x61&#x73&#x63&#x72&#x69&#x70&#x74&#x3A;',
        'jav&#x09;ascript:alert();',
        'jav${String.fromCharCode(0)}ascript:alert();',
      ];
      for (final url in invalidUrls) {
        test('valid $url', () => expect(sanitizeUrlInternal(url), startsWith('unsafe:')));
      }
    });

    test('is ASCII case-insensitive only (JS /i without /u)', () {
      // U+017F LATIN SMALL LETTER LONG S upper-cases to `S` but must not match `s`.
      final longS = String.fromCharCode(0x017F);
      expect(sanitizeUrlInternal('javascript:x'), 'unsafe:javascript:x');
      expect(sanitizeUrlInternal('java${longS}cript:x'), 'unsafe:java${longS}cript:x');
    });
  });
}
