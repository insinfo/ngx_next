// Port of angular/packages/core/test/sanitization/html_sanitizer_spec.ts,
// run on the VM against the pure-Dart (server) inert-body strategy.
//
// Angular's expectations are the browser (DOMParser) outputs, so passing them
// here is the cross-check that the server strategy sanitizes exactly like a
// browser. Where Angular's spec has a Domino-specific branch ("PlatformServer
// output"), the browser expectation is used instead and the difference is
// noted: ngx_next's server parser follows the WHATWG algorithm like browsers.
@TestOn('vm')
library;

import 'package:ngx_next/src/common/util/console.dart';
import 'package:ngx_next/src/core/sanitization/html5/dom.dart';
import 'package:ngx_next/src/core/sanitization/html5_inert_body.dart';
import 'package:ngx_next/src/core/sanitization/html_sanitizer.dart';
import 'package:ngx_next/src/core/sanitization/inert_body.dart';
import 'package:test/test.dart';

import 'sanitization_corpus.dart';

const Html5InertBodyHelper _helper = Html5InertBodyHelper();

String sanitizeHtml(String unsafeHtmlInput) => sanitizeHtmlInternal(_helper, unsafeHtmlInput).toString();

/// Records the inert roots created by the helper, to check that each tree is
/// cleared before the next parse (Angular spies on DOMParser for this).
class _RecordingHelper extends Html5InertBodyHelper {
  final List<HtmlNode> inertRoots = [];
  final List<int> populatedAtParse = [];

  int countPopulated() => inertRoots.where((r) => (r as HtmlParentNode).firstChild != null).length;

  @override
  HtmlNode? getInertBodyElement(String html) {
    populatedAtParse.add(countPopulated());
    final body = super.getInertBodyElement(html);
    if (body != null) inertRoots.add(body);
    return body;
  }
}

/// A helper whose serialization changes on every parse, like an mXSS vector
/// that browsers keep re-writing.
class _UnstableHelper extends _RecordingHelper {
  int _n = 0;

  @override
  String getInnerHtml(HtmlNode element) => '${super.getInnerHtml(element)}<i>${_n++}</i>';
}

class _NullBodyHelper extends Html5InertBodyHelper {
  @override
  HtmlNode? getInertBodyElement(String html) => null;
}

void main() {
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

  group('HTML sanitizer', () {
    test('serializes nested structures', () {
      expect(sanitizeHtml('<div alt="x"><p>a</p>b<b>c<a alt="more">d</a></b>e</div>'),
          '<div alt="x"><p>a</p>b<b>c<a alt="more">d</a></b>e</div>');
      expect(logMsgs, isEmpty);
    });

    test('serializes self closing elements', () {
      expect(sanitizeHtml('<p>Hello <br> World</p>'), '<p>Hello <br> World</p>');
    });

    test('supports namespaced elements', () {
      expect(sanitizeHtml('a<my:hr/><my:div>b</my:div>c'), 'abc');
    });

    test('supports namespaced attributes', () {
      expect(sanitizeHtml('<a xlink:href="something">t</a>'), '<a xlink:href="something">t</a>');
      expect(sanitizeHtml('<a xlink:evil="something">t</a>'), '<a>t</a>');
      expect(sanitizeHtml('<a xlink:href="javascript:foo()">t</a>'), '<a xlink:href="unsafe:javascript:foo()">t</a>');
    });

    test('supports HTML5 elements', () {
      expect(sanitizeHtml('<main><summary>Works</summary></main>'), '<main><summary>Works</summary></main>');
    });

    test('supports ARIA attributes', () {
      expect(sanitizeHtml('<h1 role="presentation" aria-haspopup="true">Test</h1>'),
          '<h1 role="presentation" aria-haspopup="true">Test</h1>');
      expect(sanitizeHtml('<i aria-label="Info">Info</i>'), '<i aria-label="Info">Info</i>');
      expect(sanitizeHtml('<img src="pteranodon.jpg" aria-details="details">'),
          '<img src="pteranodon.jpg" aria-details="details">');
    });

    test('ignores srcset attributes', () {
      // Modern browsers can handle `srcset` safely without any additional sanitization.
      expect(sanitizeHtml('<img srcset="/foo.png 400px, javascript:evil() 23px">'),
          '<img srcset="/foo.png 400px, javascript:evil() 23px">');

      // Verify that complex `srcset` with URLs that contain commas are retained as is.
      const content = '<img src="https://localhost/h_450,w_450/logo.jpg" '
          'srcset="https://localhost/h_450,w_450/logo.jpg 450w, https://localhost/h_300,w_300/logo.jpg 300w">';
      expect(sanitizeHtml(content), content);
    });

    test('supports sanitizing plain text', () {
      expect(sanitizeHtml('Hello, World'), 'Hello, World');
    });

    test('ignores non-element, non-attribute nodes', () {
      expect(sanitizeHtml('<!-- comments? -->no.'), 'no.');
      expect(sanitizeHtml('<?pi nodes?>no.'), 'no.');
      expect(logMsgs.join('\n'), matches(RegExp('sanitizing HTML stripped some content')));
    });

    test('supports sanitizing escaped entities', () {
      expect(sanitizeHtml('&#128640;'), '&#128640;');
      expect(logMsgs, isEmpty);
    });

    test('does not warn when just re-encoding text', () {
      expect(sanitizeHtml('<p>Hell\u00f6 W\u00f6rld</p>'), '<p>Hell&#246; W&#246;rld</p>');
      expect(logMsgs, isEmpty);
    });

    test('escapes entities', () {
      expect(sanitizeHtml('<p>Hello &lt; World</p>'), '<p>Hello &lt; World</p>');
      expect(sanitizeHtml('<p>Hello < World</p>'), '<p>Hello &lt; World</p>');
      expect(sanitizeHtml('<p alt="% &amp; &quot; !">Hello</p>'),
          '<p alt="% &amp; &#34; !">Hello</p>'); // NB: quote encoded as ASCII &#34;.
    });

    group('should strip dangerous elements (but potentially traverse their content)', () {
      const dangerousTags = ['form', 'object', 'textarea', 'button', 'option', 'select'];
      for (final tag in dangerousTags) {
        test(tag, () {
          expect(sanitizeHtml('<$tag>evil!</$tag>'), 'evil!');
        });
      }

      const dangerousSelfClosingTags = ['base', 'basefont', 'embed', 'frameset', 'input', 'link', 'param'];
      for (final tag in dangerousSelfClosingTags) {
        test(tag, () {
          expect(sanitizeHtml('before<$tag>After'), 'beforeAfter');
        });
      }

      const dangerousSkipContentTags = ['script', 'style', 'template'];
      for (final tag in dangerousSkipContentTags) {
        test(tag, () {
          expect(sanitizeHtml('<$tag>evil!</$tag>'), '');
        });
      }

      test('frame', () {
        // `<frame>` is special, because different browsers treat it differently (e.g. remove it
        // altogether). We just verify that (one way or another), there is no `<frame>` element
        // after sanitization.
        expect(sanitizeHtml('<frame>evil!</frame>'), isNot(contains('<frame>')));
      });
    });

    group('should strip dangerous attributes', () {
      const dangerousAttrs = ['id', 'name', 'style'];
      for (final attr in dangerousAttrs) {
        test(attr, () {
          expect(sanitizeHtml('<a $attr="x">evil!</a>'), '<a>evil!</a>');
        });
      }
    });

    test('ignores content of script elements', () {
      expect(sanitizeHtml('<script>var foo="<p>bar</p>"</script>'), '');
      expect(sanitizeHtml('<script>var foo="<p>bar</p>"</script><div>hi</div>'), '<div>hi</div>');
      expect(sanitizeHtml('<style><!-- something-->hi</style>'), '');
    });

    test('ignores content of style elements', () {
      expect(sanitizeHtml('<style><!-- foobar --></style><div>hi</div>'), '<div>hi</div>');
      expect(sanitizeHtml('<style><!-- foobar --></style>'), '');
      expect(sanitizeHtml('<style><!-- something-->hi</style>'), '');
      expect(logMsgs.join('\n'), matches(RegExp('sanitizing HTML stripped some content')));
    });

    test('should strip unclosed iframe tag', () {
      expect(sanitizeHtml('<iframe>'), '');
      // The browser (and so ngx_next) output; Angular also accepts IE's double escaping.
      expect(sanitizeHtml('<iframe><iframe>'), '&lt;iframe&gt;');
      expect(sanitizeHtml('<iframe><script>evil();</script>'), '&lt;script&gt;evil();&lt;/script&gt;');
    });

    test('should ignore extraneous body tags', () {
      expect(sanitizeHtml('</body>'), '');
      expect(sanitizeHtml('foo</body>bar'), 'foobar');
      expect(sanitizeHtml('foo<body>bar'), 'foobar');
      expect(sanitizeHtml('fo<body>ob</body>ar'), 'foobar');
    });

    test('should not enter an infinite loop on clobbered elements', () {
      sanitizeHtml('<form><input name="parentNode" /></form>');
      sanitizeHtml('<form><input name="nextSibling" /></form>');
      sanitizeHtml('<form><div><div><input name="nextSibling" /></div></div></form>');
      sanitizeHtml('<input name="nextSibling" form="a"><form id="a"></form>');
    });

    test('should properly sanitize the content when `nodeName` is clobbered', () {
      expect(sanitizeHtml('<form><input name=nodeName></form>text'), 'text');
    });

    test('should sanitize the content when `nextSibling` or `firstChild` were clobbered', () {
      // Like Angular on Domino, the inert tree has no named properties, so it cannot be clobbered
      // and the content is simply sanitized (in a real browser the clobbering is detected and an
      // error is thrown instead; see the browser tests).
      expect(sanitizeHtml('<input name="nextSibling" form="a">A<form id="a"></form>'), 'A');
      expect(sanitizeHtml('<object form="a" id="firstChild"></object>B<form id="a"></form>'), 'B');
      expect(sanitizeHtml('<form><b>C</b><input name="firstChild"></form>'), '<b>C</b>');
    });

    // See
    // https://github.com/cure53/DOMPurify/blob/a992d3a75031cb8bb032e5ea8399ba972bdf9a65/src/purify.js#L439-L449
    test('should not allow JavaScript execution when creating inert document', () {
      expect(sanitizeHtml('<svg><g onload="window.xxx = 100"></g></svg>'), '');
    });

    // See https://github.com/cure53/DOMPurify/releases/tag/0.6.7
    test('should not allow JavaScript hidden in badly formed HTML to get through sanitization (Firefox bug)', () {
      // Angular expects '<p></p>' from Domino; ngx_next's server parser matches the browser.
      expect(sanitizeHtml('<svg><p><style><img src="</style><img src=x onerror=alert(1)//">'), '<p><img src="x"></p>');
    });

    test('should prevent mXSS attacks', () {
      // In Chrome Canary 62, the ideographic space character is kept as a stringified HTML entity
      expect(sanitizeHtml('<a href="&#x3000;javascript:alert(1)">CLICKME</a>'),
          matches(RegExp(r'<a href="unsafe:(&#12288;)?javascript:alert\(1\)">CLICKME</a>')));
    });

    test('should clear each inert tree before parsing the next one', () {
      final helper = _RecordingHelper();
      // The input is parsed three times, because its serialization differs from it.
      expect(sanitizeHtmlInternal(helper, '<p>a<p>b'), '<p>a</p><p>b</p>');
      expect(helper.populatedAtParse, [0, 0, 0]);
      expect(helper.countPopulated(), 0);
    });

    group('should prevent reverse tabnabbing via `rel` and `target`', () {
      test('strips `opener` from `rel` attribute when it is the sole token', () {
        expect(sanitizeHtml('<a href="https://attacker.example" target="_blank" rel="opener">Click me</a>'),
            '<a href="https://attacker.example" target="_blank">Click me</a>');
        expect(logMsgs.join('\n'), matches(RegExp('sanitizing HTML stripped some content')));
      });

      test('strips `opener` case-insensitively across ASCII whitespace while preserving other `rel` tokens', () {
        expect(sanitizeHtml('<a href="https://attacker.example" target="_blank" rel="nofollow\tOPENER\nugc">Click me</a>'),
            '<a href="https://attacker.example" target="_blank" rel="nofollow ugc">Click me</a>');
        expect(sanitizeHtml('<a href="https://attacker.example" target="_blank" rel="opener OPENER">Click me</a>'),
            '<a href="https://attacker.example" target="_blank">Click me</a>');
        expect(logMsgs.join('\n'), matches(RegExp('sanitizing HTML stripped some content')));
      });

      test('strips `opener` even when `target` is absent (e.g. `<base target="_blank">`) and on `<area>`', () {
        expect(sanitizeHtml('<a href="https://attacker.example" rel="opener">x</a>'),
            '<a href="https://attacker.example">x</a>');
        expect(sanitizeHtml('<map><area href="https://attacker.example" target="_blank" rel="opener"></map>'),
            '<map><area href="https://attacker.example" target="_blank"></map>');
      });

      test('leaves safe `rel` values and safe `target` values intact without warning', () {
        expect(sanitizeHtml('<a href="https://angular.dev" target="_blank" rel="noopener noreferrer">Docs</a>'),
            '<a href="https://angular.dev" target="_blank" rel="noopener noreferrer">Docs</a>');
        expect(sanitizeHtml('<a href="https://angular.dev" target="_blank">Docs</a>'),
            '<a href="https://angular.dev" target="_blank">Docs</a>');
        expect(sanitizeHtml('<a href="https://angular.dev" target="_BLANK">Docs</a>'),
            '<a href="https://angular.dev" target="_BLANK">Docs</a>');
        expect(sanitizeHtml('<a href="https://angular.dev" target="_self">Docs</a>'),
            '<a href="https://angular.dev" target="_self">Docs</a>');
        expect(sanitizeHtml('<a href="https://angular.dev" target="_parent">Docs</a>'),
            '<a href="https://angular.dev" target="_parent">Docs</a>');
        expect(sanitizeHtml('<a href="https://angular.dev" target="_top">Docs</a>'),
            '<a href="https://angular.dev" target="_top">Docs</a>');
        expect(sanitizeHtml('<a href="https://angular.dev" target="">Docs</a>'),
            '<a href="https://angular.dev" target="">Docs</a>');
        expect(sanitizeHtml('<a href="https://angular.dev" rel="myopener">Docs</a>'),
            '<a href="https://angular.dev" rel="myopener">Docs</a>');
        expect(logMsgs, isEmpty);
      });

      test('enforces `noopener` on `<a>` and `<area>` with custom named `target` values without warning', () {
        expect(sanitizeHtml('<a href="https://attacker.example" target="custom_tab">x</a>'),
            '<a href="https://attacker.example" target="custom_tab" rel="noopener">x</a>');
        expect(sanitizeHtml('<a href="https://attacker.example" target=" _blank">x</a>'),
            '<a href="https://attacker.example" target=" _blank" rel="noopener">x</a>');
        expect(sanitizeHtml('<a href="https://attacker.example" target="_blank ">x</a>'),
            '<a href="https://attacker.example" target="_blank " rel="noopener">x</a>');
        expect(sanitizeHtml('<a rel="nofollow" href="https://attacker.example" target="custom_tab">x</a>'),
            '<a rel="nofollow noopener" href="https://attacker.example" target="custom_tab">x</a>');
        expect(sanitizeHtml('<a rel="mynoopener" href="https://attacker.example" target="custom_tab">x</a>'),
            '<a rel="mynoopener noopener" href="https://attacker.example" target="custom_tab">x</a>');
        expect(sanitizeHtml('<a rel="" href="https://attacker.example" target="custom_tab">x</a>'),
            '<a rel="noopener" href="https://attacker.example" target="custom_tab">x</a>');
        expect(sanitizeHtml('<map><area href="https://attacker.example" target="custom_tab"></map>'),
            '<map><area href="https://attacker.example" target="custom_tab" rel="noopener"></map>');
        // Already protected via `noreferrer` or `noopener`
        expect(sanitizeHtml('<a href="https://angular.dev" target="custom_tab" rel="noreferrer">x</a>'),
            '<a href="https://angular.dev" target="custom_tab" rel="noreferrer">x</a>');
        expect(sanitizeHtml('<a href="https://angular.dev" target="custom_tab" rel="noopener">x</a>'),
            '<a href="https://angular.dev" target="custom_tab" rel="noopener">x</a>');
        expect(sanitizeHtml('<a href="https://angular.dev" target="custom_tab" rel="NOOPENER">x</a>'),
            '<a href="https://angular.dev" target="custom_tab" rel="NOOPENER">x</a>');
        expect(logMsgs, isEmpty);
      });

      test('strips `opener` and ensures `noopener` on custom named `target` values with warning', () {
        expect(sanitizeHtml('<a href="https://attacker.example" target="custom_tab" rel="opener">x</a>'),
            '<a href="https://attacker.example" target="custom_tab" rel="noopener">x</a>');
        expect(sanitizeHtml('<a href="https://attacker.example" target="custom_tab" rel="opener noopener">x</a>'),
            '<a href="https://attacker.example" target="custom_tab" rel="noopener">x</a>');
        expect(sanitizeHtml('<a href="https://attacker.example" target="custom_tab" rel="noreferrer opener">x</a>'),
            '<a href="https://attacker.example" target="custom_tab" rel="noreferrer">x</a>');
        expect(logMsgs.join('\n'), matches(RegExp('sanitizing HTML stripped some content')));
      });

      test('does not fold non-ASCII characters into ASCII tokens', () {
        // U+212A KELVIN SIGN must not match `k`, and U+00A0 is not HTML whitespace.
        expect(sanitizeHtml('<a href="h" target="_blan\u212A">x</a>'),
            '<a href="h" target="_blan&#8490;" rel="noopener">x</a>');
        expect(sanitizeHtml('<a href="h" target="t" rel="x&#160;noopener">x</a>'),
            '<a href="h" target="t" rel="x&#160;noopener noopener">x</a>');
      });
    });

    test('throws when the inert body cannot be created', () {
      expect(() => sanitizeHtmlInternal(_NullBodyHelper(), 'x'), throwsA(anything));
    });
  });

  group('encodeEntities', () {
    test('matches the regex chain of Angular', () {
      expect(encodeEntities('a&b<c>d"e'), 'a&amp;b&lt;c&gt;d&#34;e');
      expect(encodeEntities('\u{1F680}'), '&#128640;');
      // Lone surrogates are encoded as their code unit.
      expect(encodeEntities('\uD83D'), '&#55357;');
      expect(encodeEntities('\uDE80x'), '&#56960;x');
      expect(encodeEntities('\t\n\r\u0000\u007F'), '&#9;&#10;&#13;&#0;&#127;');
      expect(encodeEntities(' !#|~'), ' !#|~');
      expect(encodeEntities('plain'), 'plain');
    });
  });

  group('server strategy cross-checks against browser (DOMParser) behaviour', () {
    // Each expected value is what Chrome/Firefox produce for `_sanitizeHtml(document, input)`
    // (WHATWG parsing in a DOMParser document: quirks mode, scripting disabled).
    final cases = sanitizationCorpus;
    cases.forEach((input, expected) {
      test(input, () => expect(sanitizeHtml(input), expected));
    });

    test('mXSS: input that does not stabilize after 5 parses throws', () {
      final helper = _UnstableHelper();
      expect(
          () => sanitizeHtmlInternal(helper, '<p>x</p>'),
          throwsA(predicate((Object e) =>
              e.toString() == 'Failed to sanitize html because the input is unstable')));
      // 1 initial parse + 5 re-parses, and every tree was cleared.
      expect(helper.inertRoots.length, 6);
      expect(helper.countPopulated(), 0);
    });

    test('mXSS: nested forms stabilize (the re-parse drops the inner form)', () {
      expect(sanitizeHtml('<form><div></form><form><b>x</b>'), '<div><b>x</b></div>');
    });

    test('does not leak inert nodes between calls', () {
      final helper = _RecordingHelper();
      for (var i = 0; i < 3; i++) {
        sanitizeHtmlInternal(helper, '<div><p>$i</div>');
      }
      expect(helper.countPopulated(), 0);
    });

    test('the inert body is the <body> element of a quirks-mode document', () {
      final body = _helper.getInertBodyElement('<p>x') as HtmlElement;
      expect(body.localName, 'body');
      expect(_helper.getInnerHtml(body), '<p>x</p>');
      expect(_helper.nodeType(body.firstChild!), InertNodeType.element);
    });
  });
}
