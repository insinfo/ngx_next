// Ported from angular/packages/compiler/test/schema/trusted_types_sinks_spec.ts

import 'package:ngx_next/src/compiler/schema/trusted_types_sinks.dart';
import 'package:test/test.dart';

void main() {
  group('isTrustedTypesSink', () {
    test('should classify Trusted Types sinks', () {
      expect(isTrustedTypesSink('iframe', 'srcdoc'), isTrue);
      expect(isTrustedTypesSink('p', 'innerHTML'), isTrue);
      expect(isTrustedTypesSink('embed', 'src'), isTrue);
      expect(isTrustedTypesSink('iframe', 'src'), isTrue);
      expect(isTrustedTypesSink('a', 'href'), isFalse);
      expect(isTrustedTypesSink('base', 'href'), isFalse);
      expect(isTrustedTypesSink('div', 'style'), isFalse);
    });

    test('should classify Trusted Types sinks case insensitive', () {
      expect(isTrustedTypesSink('p', 'iNnErHtMl'), isTrue);
      expect(isTrustedTypesSink('p', 'formaction'), isFalse);
      expect(isTrustedTypesSink('p', 'formAction'), isFalse);
    });

    test('should classify attributes as Trusted Types sinks', () {
      expect(isTrustedTypesSink('p', 'innerHtml'), isTrue);
      expect(isTrustedTypesSink('p', 'formaction'), isFalse);
    });
  });
}
