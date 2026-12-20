// Browser-only tests of the sanitization layer: Angular's
// html_sanitizer_spec.ts branches that need a real browser (DOMParser
// strategy, DOM clobbering detection, the null-body fallback, inert parsing)
// and the Trusted Types backend. Also cross-checks the DOMParser strategy and
// the pure-Dart (server) strategy on the shared corpus, in the same browser.
//
// Run with `dart test -p chrome test/core/sanitization/browser_sanitization_test.dart`.
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:ngx_next/src/common/util/console.dart';
import 'package:ngx_next/src/core/application_ref.dart' show DOCUMENT;
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/sanitization/bypass.dart';
import 'package:ngx_next/src/core/sanitization/dom_sanitizer.dart';
import 'package:ngx_next/src/core/sanitization/dom_security_schema.dart';
import 'package:ngx_next/src/core/sanitization/html5_inert_body.dart';
import 'package:ngx_next/src/core/sanitization/html_sanitizer.dart';
import 'package:ngx_next/src/core/sanitization/sanitization.dart';
import 'package:ngx_next/src/core/sanitization/trusted_types.dart';
import 'package:ngx_next/src/core/view/bindings.dart' show setAttributeValue;
import 'package:ngx_next/src/platform/browser/dom_renderer.dart';
import 'package:ngx_next/src/platform/browser/dom_sanitizer_impl.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import 'sanitization_corpus.dart';

/// Simulates `DOMParser.parseFromString()` returning a null body
/// (https://github.com/angular/angular/issues/39834).
class _NullBodyDomParserHelper extends DOMParserHelper {
  _NullBodyDomParserHelper(super.inertDocumentHelper);
  int fallbacks = 0;

  @override
  web.Node? getInertBodyElement(String html) {
    // Same fallback path as DOMParserHelper when `body` is null.
    fallbacks++;
    return InertDocumentHelper(web.document).getInertBodyElement('<body><remove></remove>$html');
  }
}

void main() {
  late BrowserInertBodyHelper helper;
  late List<String> logMsgs;
  late void Function(String, String) originalSink;

  setUp(() {
    helper = createBrowserInertBodyHelper(web.document);
    logMsgs = [];
    originalSink = consoleSink;
    consoleSink = (level, msg) {
      if (level == 'warn') logMsgs.add(msg);
    };
  });
  tearDown(() => consoleSink = originalSink);

  String sanitize(String html) => sanitizeHtmlInternal(helper, html).toString();

  group('browser inert body', () {
    test('uses the DOMParser strategy', () {
      expect(isDOMParserAvailable(), isTrue);
      expect(helper, isA<DOMParserHelper>());
    });

    test('sanitizes like Angular', () {
      expect(sanitize('<div alt="x"><p>a</p>b<b>c<a alt="more">d</a></b>e</div>'),
          '<div alt="x"><p>a</p>b<b>c<a alt="more">d</a></b>e</div>');
      expect(sanitize('<svg><p><style><img src="</style><img src=x onerror=alert(1)//">'), '<p><img src="x"></p>');
      expect(logMsgs.join('\n'), contains('sanitizing HTML stripped some content'));
    });

    test('should not allow JavaScript execution when creating inert document', () {
      final window = web.window as JSObject;
      expect(sanitize('<svg><g onload="window.xxx = 100"></g></svg>'), '');
      expect(window.has('xxx'), isFalse);
      sanitize('<img src=x onerror="window.xxx = 1">');
      expect(window.has('xxx'), isFalse);
    });

    test('should sanitize the content when `nextSibling` or `firstChild` were clobbered', () {
      // In a real browser, sanitization code recognizes that clobbering happened and throws.
      const errorMsg = 'Action failed because the element is clobbered: ';
      expect(() => sanitize('<input name="nextSibling" form="a">A<form id="a"></form>'),
          throwsA(predicate((Object e) => e.toString().contains('$errorMsg<input name="nextSibling" form="a">'))));
      expect(() => sanitize('<object form="a" id="firstChild"></object>B<form id="a"></form>'),
          throwsA(predicate((Object e) => e.toString().contains('$errorMsg<object form="a" id="firstChild"></object>'))));
      expect(() => sanitize('<form><b>C</b><input name="firstChild"></form>'),
          throwsA(predicate((Object e) => e.toString().contains('$errorMsg<input name="firstChild">'))));
    });

    test('should properly sanitize the content when `nodeName` is clobbered', () {
      expect(sanitize('<form><input name=nodeName></form>text'), 'text');
    });

    test('should not enter an infinite loop on clobbered elements', () {
      for (final input in [
        '<form><input name="parentNode" /></form>',
        '<form><input name="nextSibling" /></form>',
        '<form><div><div><input name="nextSibling" /></div></div></form>',
        '<input name="nextSibling" form="a"><form id="a"></form>',
      ]) {
        try {
          sanitize(input);
        } on Object {
          // depending on the browser, we might get an exception
        }
      }
    });

    test('should work even if DOMParser returns a null body', () {
      final nullBody = _NullBodyDomParserHelper(InertDocumentHelper(web.document));
      // The fallback parses the prefixed HTML in a <template>, where `<body>` is ignored and the
      // `<remove>` sentinel is kept (and then stripped by the sanitizer), exactly as in Angular.
      expect(sanitizeHtmlInternal(nullBody, 'Hello, World').toString(), 'Hello, World');
      expect(nullBody.fallbacks, greaterThan(0));
    });

    test('the inert template document strategy', () {
      final template = InertDocumentHelper(web.document);
      expect(sanitizeHtmlInternal(template, '<p>a<p>b').toString(), '<p>a</p><p>b</p>');
      expect(sanitizeHtmlInternal(template, '<script>x</script><b>y</b>').toString(), '<b>y</b>');
    });

    test('clears each inert tree', () {
      final body = helper.getInertBodyElement('<p>x</p>')!;
      expect(helper.getInnerHtml(body), '<p>x</p>');
      helper.clearInertBodyElement(body);
      expect(body.firstChild, isNull);
    });
  });

  group('DOMParser and pure-Dart strategies agree on the corpus', () {
    const html5 = Html5InertBodyHelper();
    sanitizationCorpus.forEach((input, expected) {
      test(input, () {
        final browser = sanitizeHtmlInternal(helper, input).toString();
        final dart = sanitizeHtmlInternal(html5, input).toString();
        expect(dart, browser);
        expect(browser, expected);
      });
    });
  });

  group('platform providers', () {
    test('provideBrowserSanitization wires DomSanitizer and the environment', () {
      final injector = Injector.create(providers: [
        ValueProvider(DOCUMENT, web.document),
        ...provideBrowserSanitization(),
      ]);
      final env = SanitizationEnvironment.fromInjector(injector);
      expect(env.inertBodyHelper, isA<BrowserInertBodyHelper>());
      expect(sanitizeHtml('<b onclick="x">y</b>', env).toString(), '<b>y</b>');
      final svc = injector.get<DomSanitizer>(DomSanitizer);
      expect(svc.sanitize(SecurityContext.HTML, '<i>z</i><script></script>'), '<i>z</i>');
    });

    test('BrowserSanitizationDomAdapter resolves #host elements', () {
      const env = SanitizationEnvironment(domAdapter: BrowserSanitizationDomAdapter());
      final iframe = web.document.createElement('iframe');
      expect(() => sanitizeUrlOrResourceUrl('https://x', env, '#host', 'src', element: iframe),
          throwsA(predicate((Object e) => e.toString().startsWith('NG0904'))));
      final svgA = web.document.createElementNS('http://www.w3.org/2000/svg', 'a');
      expect(sanitizeUrlOrResourceUrl('javascript:x', env, '#host', 'href', element: svgA), 'unsafe:javascript:x');
    });
  });

  group('Trusted Types', () {
    tearDown(debugResetTrustedTypes);

    test('feature detection: strings without support, TrustedHTML with it', () {
      installBrowserTrustedTypes();
      final supported = (web.window as JSObject).has('trustedTypes');
      final html = trustedHTMLFromString('<b>x</b>');
      if (supported) {
        expect(html, isNot(isA<String>()));
        expect((web.window.trustedTypes).isHTML(html as JSAny), isTrue);
      } else {
        expect(html, '<b>x</b>');
      }
      expect(trustedHTMLFromStringBypass('<i>').toString(), '<i>');
      expect(sanitizeHtml(bypassSanitizationTrustHtml('<s>'), const SanitizationEnvironment()).toString(), '<s>');
    });

    test('an attribute gets the object, and other values as strings', () {
      installBrowserTrustedTypes();
      final renderer = DomRenderer();
      final element = web.document.createElement('iframe');
      // What the browser sees, which rejects a string when it enforces them.
      final seen = <(String, JSAny)>[];
      (element as JSObject)['setAttribute'] = ((JSString name, JSAny value) {
        seen.add((name.toDart, value));
      }).toJS;
      final html = trustedHTMLFromString('<b>x</b>');
      setAttributeValue(renderer, element, 'srcdoc', html);
      setAttributeValue(renderer, element, 'width', 10);
      setAttributeValue(renderer, element, 'title', Uri(path: 'a'));
      expect([for (final (name, _) in seen) name], ['srcdoc', 'width', 'title']);
      if (html is! String) expect((web.window.trustedTypes).isHTML(seen.first.$2), isTrue);
      expect([for (final (_, value) in seen.skip(1)) (value as JSString).toDart], ['10', 'a']);

      final script = web.document.createElementNS('http://www.w3.org/2000/svg', 'script');
      setAttributeValue(renderer, script, 'href', trustedScriptURLFromString('/a.js'), 'xlink');
      expect(script.getAttributeNS('http://www.w3.org/1999/xlink', 'href'), '/a.js');
    });
  });
}
