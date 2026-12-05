// Port of angular/packages/platform-browser/test/security/dom_sanitization_service_spec.ts,
// extended to every security context of DomSanitizerImpl.sanitize.
@TestOn('vm')
library;

import 'package:ngx_next/src/common/util/console.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/sanitization/dom_sanitizer.dart';
import 'package:ngx_next/src/core/sanitization/dom_security_schema.dart';
import 'package:ngx_next/src/core/sanitization/sanitization_errors.dart';
import 'package:ngx_next/src/platform/server/inert_html.dart';
import 'package:test/test.dart';

Matcher throwsCode(int code, String message) => throwsA(predicate(
    (Object e) => e is RuntimeError && e.code == code && e.toString().startsWith(message), 'RuntimeError $code'));

void main() {
  late DomSanitizer svc;
  late void Function(String, String) originalSink;

  setUp(() {
    originalSink = consoleSink;
    consoleSink = (level, message) {};
    final injector = Injector.create(providers: provideServerSanitization());
    svc = runInInjectionContext(injector, () => inject<DomSanitizer>(DomSanitizer));
  });
  tearDown(() => consoleSink = originalSink);

  group('DOM Sanitization Service', () {
    test('accepts resource URL values for resource contexts', () {
      final resourceUrl = svc.bypassSecurityTrustResourceUrl('http://hello/world');
      expect(svc.sanitize(SecurityContext.URL, resourceUrl), 'http://hello/world');
    });

    test('returns null for null', () {
      for (final ctx in SecurityContext.values) {
        expect(svc.sanitize(ctx, null), isNull);
      }
    });

    test('NONE passes values through', () {
      expect(svc.sanitize(SecurityContext.NONE, '<script>'), '<script>');
      expect(svc.sanitize(SecurityContext.NONE, 1.5), '1.5');
      expect(svc.sanitize(SecurityContext.NONE, 2.0), '2');
    });

    test('HTML', () {
      expect(svc.sanitize(SecurityContext.HTML, '<b onclick="x">y</b><script>z</script>'), '<b>y</b>');
      expect(svc.sanitize(SecurityContext.HTML, svc.bypassSecurityTrustHtml('<script>z</script>')), '<script>z</script>');
      expect(() => svc.sanitize(SecurityContext.HTML, svc.bypassSecurityTrustUrl('x')), throwsA(anything));
    });

    test('STYLE', () {
      expect(svc.sanitize(SecurityContext.STYLE, 'color: red'), 'color: red');
      expect(svc.sanitize(SecurityContext.STYLE, svc.bypassSecurityTrustStyle('x')), 'x');
    });

    test('SCRIPT', () {
      expect(() => svc.sanitize(SecurityContext.SCRIPT, 'alert(1)'),
          throwsCode(5200, 'NG05200: unsafe value used in a script context'));
      expect(svc.sanitize(SecurityContext.SCRIPT, svc.bypassSecurityTrustScript('alert(1)')), 'alert(1)');
    });

    test('URL', () {
      expect(svc.sanitize(SecurityContext.URL, 'javascript:x'), 'unsafe:javascript:x');
      expect(svc.sanitize(SecurityContext.URL, 'https://x'), 'https://x');
      expect(svc.sanitize(SecurityContext.URL, svc.bypassSecurityTrustUrl('javascript:x')), 'javascript:x');
    });

    test('RESOURCE_URL', () {
      expect(
          () => svc.sanitize(SecurityContext.RESOURCE_URL, 'https://x'),
          throwsCode(-5201,
              'NG05201: unsafe value used in a resource URL context (see $xssSecurityUrl). Find more at https://angular.dev/errors/NG05201'));
      expect(svc.sanitize(SecurityContext.RESOURCE_URL, svc.bypassSecurityTrustResourceUrl('https://x')), 'https://x');
    });

    test('unexpected context', () {
      expect(() => svc.sanitize(SecurityContext.ATTRIBUTE_NO_BINDING, 'x'),
          throwsCode(5202, 'NG05202: Unexpected SecurityContext 6 (see $xssSecurityUrl)'));
    });
  });
}
