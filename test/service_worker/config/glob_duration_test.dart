// Unit tests of the glob and duration helpers of the config generator
// (covered indirectly by Angular's generator_spec.ts).
import 'package:ngx_next/src/service_worker/config/duration.dart';
import 'package:ngx_next/src/service_worker/config/glob.dart';
import 'package:test/test.dart';

void main() {
  group('globToRegex', () {
    test('converts `**`, `*` and `?`', () {
      expect(globToRegex('/**/*.js'), r'\/(?:.+\/)?[^/]*\.js');
      expect(globToRegex('/assets/**'), r'\/assets\/.*');
      expect(globToRegex('/a?c.txt'), r'\/a[^/]c\.txt');
      expect(globToRegex('/a+b'), r'\/a\+b');
    });

    test('keeps `?` literal for URLs', () {
      expect(globToRegex('/some/url?with+escaped+chars', literalQuestionMark: true),
          r'\/some\/url\?with\+escaped\+chars');
    });

    test('produces regular expressions that match like the glob', () {
      final re = RegExp('^${globToRegex('/**/*.js')}\$');
      expect(re.hasMatch('/main.js'), isTrue);
      expect(re.hasMatch('/a/b/main.js'), isTrue);
      expect(re.hasMatch('/main.css'), isFalse);
      expect(re.hasMatch('/mainxjs'), isFalse);
    });
  });

  group('parseDurationToMs', () {
    test('parses each unit and combinations', () {
      expect(parseDurationToMs('3d'), 259200000);
      expect(parseDurationToMs('1h'), 3600000);
      expect(parseDurationToMs('1m'), 60000);
      expect(parseDurationToMs('10s'), 10000);
      expect(parseDurationToMs('500u'), 500);
      expect(parseDurationToMs('3d12h'), 302400000);
      expect(parseDurationToMs('1h30m5s1u'), 5405001);
    });

    test('ignores trailing digits without a unit, as Angular', () {
      expect(parseDurationToMs('1m30'), 60000);
      expect(parseDurationToMs(''), 0);
    });

    test('throws on unknown units', () {
      expect(() => parseDurationToMs('1w'), throwsFormatException);
      expect(() => parseDurationToMs('1hx'), throwsFormatException);
    });
  });
}
