// Tests for angular/packages/core/src/sanitization/bypass.ts (exercised by
// Angular's sanitization_spec.ts and dom_sanitization_service_spec.ts).
library;

import 'package:ngx_next/src/core/sanitization/bypass.dart';
import 'package:ngx_next/src/core/sanitization/sanitization_errors.dart';
import 'package:test/test.dart';

class _FakeSafeHtml implements SafeHtml {
  @override
  String toString() => '<script>';
}

void main() {
  group('bypass', () {
    final values = <BypassType, SafeValue>{
      BypassType.html: bypassSanitizationTrustHtml('h'),
      BypassType.style: bypassSanitizationTrustStyle('s'),
      BypassType.script: bypassSanitizationTrustScript('j'),
      BypassType.url: bypassSanitizationTrustUrl('u'),
      BypassType.resourceUrl: bypassSanitizationTrustResourceUrl('r'),
    };

    test('creates values of each type', () {
      expect(values[BypassType.html], isA<SafeHtml>());
      expect(values[BypassType.style], isA<SafeStyle>());
      expect(values[BypassType.script], isA<SafeScript>());
      expect(values[BypassType.url], isA<SafeUrl>());
      expect(values[BypassType.resourceUrl], isA<SafeResourceUrl>());
      values.forEach((type, value) => expect(getSanitizationBypassType(value), type));
    });

    test('type names match Angular', () {
      expect(BypassType.values.map((t) => '$t'), ['URL', 'HTML', 'ResourceURL', 'Script', 'Style']);
    });

    test('unwrapSafeValue', () {
      expect(unwrapSafeValue(values[BypassType.html]), 'h');
      expect(unwrapSafeValue('plain'), 'plain');
      expect(unwrapSafeValue(null), isNull);
      final other = Object();
      expect(unwrapSafeValue(other), same(other));
    });

    test('toString warns about [property]=binding', () {
      expect(values[BypassType.html].toString(),
          'SafeValue must use [property]=binding: h (see $xssSecurityUrl)');
    });

    test('allowSanitizationBypassAndThrow', () {
      for (final expected in BypassType.values) {
        // Plain values are not trusted, and never throw.
        expect(allowSanitizationBypassAndThrow('x', expected), isFalse);
        expect(allowSanitizationBypassAndThrow(null, expected), isFalse);
        values.forEach((actual, value) {
          if (actual == expected || (actual == BypassType.resourceUrl && expected == BypassType.url)) {
            expect(allowSanitizationBypassAndThrow(value, expected), isTrue, reason: '$actual in $expected');
          } else {
            expect(
                () => allowSanitizationBypassAndThrow(value, expected),
                throwsA(predicate((Object e) =>
                    e.toString() == 'Required a safe $expected, got a $actual (see $xssSecurityUrl)')),
                reason: '$actual in $expected');
          }
        });
      }
    });

    test('objects merely implementing the marker interfaces are not trusted', () {
      expect(allowSanitizationBypassAndThrow(_FakeSafeHtml(), BypassType.html), isFalse);
      expect(getSanitizationBypassType(_FakeSafeHtml()), isNull);
    });
  });
}
