// Ported from angular/packages/compiler/test/style_url_resolver_spec.ts

import 'package:ngx_next/src/compiler/style_url_resolver.dart';
import 'package:test/test.dart';

void main() {
  group('isStyleUrlResolvable', () {
    test('should resolve relative urls', () {
      expect(isStyleUrlResolvable('someUrl.css'), isTrue);
    });

    test('should resolve package: urls', () {
      expect(isStyleUrlResolvable('package:someUrl.css'), isTrue);
    });

    test('should not resolve empty urls', () {
      expect(isStyleUrlResolvable(null), isFalse);
      expect(isStyleUrlResolvable(''), isFalse);
    });

    test('should not resolve urls with other schema', () {
      expect(isStyleUrlResolvable('http://otherurl'), isFalse);
    });

    test('should not resolve urls with absolute paths', () {
      expect(isStyleUrlResolvable('/otherurl'), isFalse);
      expect(isStyleUrlResolvable('//otherurl'), isFalse);
    });
  });
}
