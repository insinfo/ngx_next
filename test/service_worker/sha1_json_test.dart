// SHA-1 (hand-written, package:crypto is not a dependency) and the
// `JSON.stringify` port used to hash manifests like Angular.
import 'package:ngx_next/src/service_worker/js_json.dart';
import 'package:ngx_next/src/service_worker/sha1.dart';
import 'package:test/test.dart';

void main() {
  group('sha1', () {
    test('matches the FIPS 180 test vectors', () {
      expect(sha1(''), 'da39a3ee5e6b4b0d3255bfef95601890afd80709');
      expect(sha1('abc'), 'a9993e364706816aba3e25717850c26c9cd0d89d');
      expect(sha1('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'),
          '84983e441c3bd26ebaae4aa1f95129e5e54670f1');
      expect(sha1('a' * 1000000), '34aa973cd4c4daa4f61eeb2bdbad27316534016f');
    });

    test('handles every padding boundary', () {
      // Lengths around the 56/64-byte block boundaries.
      expect(sha1('a' * 55), 'c1c8bbdc22796e28c0e15163d20899b65621d65a');
      expect(sha1('a' * 56), 'c2db330f6083854c99d4b5bfb6e8f29f201be699');
      expect(sha1('a' * 64), '0098ba824b5c16427bd7a1122a5a442a25ec644d');
    });

    test('sha1Binary hashes bytes', () {
      expect(sha1Binary([0x61, 0x62, 0x63]), 'a9993e364706816aba3e25717850c26c9cd0d89d');
      expect(sha1Binary([0xff, 0x00]), sha1Binary([255, 0]));
    });

    test('sha1 of a string uses the low byte of each code unit, like Angular', () {
      // Angular's `sha1(str)` hashes `str.charCodeAt(i) & 0xff`.
      expect(sha1('\u0161'), sha1Binary([0x61]));
    });
  });

  group('jsJsonStringify', () {
    test('formats numbers like JavaScript', () {
      expect(jsJsonStringify(1), '1');
      expect(jsJsonStringify(1.0), '1');
      expect(jsJsonStringify(1.5), '1.5');
      expect(jsJsonStringify(-0.0), '0');
      expect(jsJsonStringify(1e21), '1e+21');
      expect(jsJsonStringify(1e-7), '1e-7');
      expect(jsJsonStringify(123456789012345680000.0), '123456789012345680000');
      expect(jsJsonStringify(0.1), '0.1');
      expect(jsJsonStringify(0.000001), '0.000001');
      expect(jsJsonStringify(1.5e-7), '1.5e-7');
      expect(jsJsonStringify(-2.5e300), '-2.5e+300');
      expect(jsJsonStringify(100.0), '100');
      expect(jsJsonStringify(123.456), '123.456');
      expect(jsJsonStringify(9007199254740993), '9007199254740992');
      expect(jsJsonStringify(double.nan), 'null');
      expect(jsJsonStringify(double.infinity), 'null');
    });

    test('escapes strings like JavaScript', () {
      expect(jsJsonStringify('a"b\\c'), r'"a\"b\\c"');
      expect(jsJsonStringify('\n\t\b\f\r'), r'"\n\t\b\f\r"');
      expect(jsJsonStringify(String.fromCharCode(1)), r'"\u0001"');
      expect(jsJsonStringify('\u2028/<'), '"\u2028/<"');
      // Lone surrogates are escaped (well-formed JSON.stringify).
      expect(jsJsonStringify(String.fromCharCode(0xd800)), r'"\ud800"');
    });

    test('indents like JSON.stringify(value, null, 2)', () {
      expect(jsJsonStringify({'a': [], 'b': {}, 'c': [1, {'d': null}]}, indent: '  '),
          '{\n  "a": [],\n  "b": {},\n  "c": [\n    1,\n    {\n      "d": null\n    }\n  ]\n}');
      expect(jsJsonStringify({'a': true, 'b': 'x'}), '{"a":true,"b":"x"}');
    });
  });
}
