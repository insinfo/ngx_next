// Ported from angular/packages/compiler/test/i18n/digest_spec.ts

import 'package:ngx_next/src/compiler/i18n/digest.dart';
import 'package:ngx_next/src/compiler/i18n/i18n_ast.dart' as i18n;
import 'package:test/test.dart';

void main() {
  group('digest', () {
    group('digest', () {
      test("must return the ID if it's explicit", () {
        final message = i18n.Message(<i18n.Node>[], {}, {}, '', '', 'i');
        expect(digest(message), 'i');
      });
    });

    group('sha1', () {
      test('should work on empty strings', () {
        expect(sha1(''), 'da39a3ee5e6b4b0d3255bfef95601890afd80709');
      });

      test('should returns the sha1 of "hello world"', () {
        expect(sha1('abc'), 'a9993e364706816aba3e25717850c26c9cd0d89d');
      });

      test('should returns the sha1 of unicode strings', () {
        expect(sha1('你好，世界'), '3becb03b015ed48050611c8d7afe4b88f70d5a20');
      });

      test('should support arbitrary string size', () {
        // node.js reference code:
        //
        // var crypto = require('crypto');
        //
        // function sha1(string) {
        //   var shasum = crypto.createHash('sha1');
        //   shasum.update(string, 'utf8');
        //   return shasum.digest('hex', 'utf8');
        // }
        //
        // var prefix = `你好，世界`;
        // var result = sha1(prefix);
        // for (var size = prefix.length; size < 5000; size += 101) {
        //   result = prefix + sha1(result);
        //   while (result.length < size) {
        //     result += result;
        //   }
        //   result = result.slice(-size);
        // }
        //
        // console.log(sha1(result));
        const prefix = '你好，世界';
        var result = sha1(prefix);
        for (var size = prefix.length; size < 5000; size += 101) {
          result = prefix + sha1(result);
          while (result.length < size) {
            result += result;
          }
          result = result.substring(result.length - size);
        }
        expect(sha1(result), '24c2dae5c1ac6f604dbe670a60290d7ce6320b45');
      });
    });

    group('decimal fingerprint', () {
      test('should work on well known inputs w/o meaning', () {
        const fixtures = <String, String>{
          '  Spaced  Out  ': '3976450302996657536',
          'Last Name': '4407559560004943843',
          'First Name': '6028371114637047813',
          'View': '2509141182388535183',
          'START_BOLDNUMEND_BOLD of START_BOLDmillionsEND_BOLD': '29997634073898638',
          "The customer's credit card was authorized for AMOUNT and passed all risk checks.":
              '6836487644149622036',
          'Hello world!': '3022994926184248873',
          'Jalape\u00f1o': '8054366208386598941',
          'The set of SET_NAME is {XXX, ...}.': '135956960462609535',
          'NAME took a trip to DESTINATION.': '768490705511913603',
          'by AUTHOR (YEAR)': '7036633296476174078',
          '': '4416290763660062288',
        };

        fixtures.forEach((msg, id) {
          expect(computeMsgId(msg, ''), id);
        });
      });

      test('should work on well known inputs with meaning', () {
        const fixtures = <String, List<String>>{
          '7790835225175622807': ['Last Name', 'Gmail UI'],
          '1809086297585054940': ['First Name', 'Gmail UI'],
          '3993998469942805487': ['View', 'Gmail UI'],
        };

        fixtures.forEach((id, input) {
          expect(computeMsgId(input[0], input[1]), id);
        });
      });

      test('should support arbitrary string size', () {
        const prefix = '你好，世界';
        var result = computeMsgId(prefix, '');
        for (var size = prefix.length; size < 5000; size += 101) {
          result = prefix + computeMsgId(result, '');
          while (result.length < size) {
            result += result;
          }
          result = result.substring(result.length - size);
        }
        expect(computeMsgId(result, ''), '2122606631351252558');
      });
    });

    // ngx addition: the 64-bit fingerprint itself (TS returns a bigint).
    group('fingerprint', () {
      test('should combine both 32-bit hashes into the 64-bit value', () {
        // computeMsgId keeps the low 63 bits of the fingerprint when there is no meaning.
        final fp = fingerprint('Hello world!');
        expect((fp & ((BigInt.one << 63) - BigInt.one)).toString(), '3022994926184248873');
        expect(fp.bitLength <= 64, isTrue);
      });
    });
  });
}
