// Direct tests of parseHtmlDocument / parseHtmlFragment and the node model
// they build (lib/src/core/sanitization/html5/{parser,tokenizer,dom}.dart),
// covering the shapes the sanitizer's inert-body strategy relies on.
import 'package:ngx_next/src/core/sanitization/html5/dom.dart';
import 'package:ngx_next/src/core/sanitization/html5/parser.dart';
import 'package:ngx_next/src/core/sanitization/html5/serializer.dart';
import 'package:test/test.dart';

HtmlElement body(String html, {bool scriptingEnabled = false}) =>
    parseHtmlDocument(html, scriptingEnabled: scriptingEnabled).body!;

void main() {
  group('inert body shape', () {
    test("'<body><remove></remove>' + html puts <remove> first in body", () {
      const html = '<p>a</p><script>alert(1)</script><img src=x onerror=y>text';
      final b = body('<body><remove></remove>$html');
      final remove = b.firstChild! as HtmlElement;
      expect(remove.localName, 'remove');
      expect(remove.namespaceUri, HtmlNamespace.html);
      expect(remove.firstChild, isNull);
      expect(remove.nextSibling, isA<HtmlElement>().having((e) => e.localName, 'localName', 'p'));
      expect(serializeHtmlChildren(b), '<remove></remove>$html'.replaceFirst('src=x onerror=y', 'src="x" onerror="y"'));
    });

    test('head-only content still ends up in body after <remove>', () {
      final b = body('<body><remove></remove><meta charset=x><title>t</title><style>s</style>');
      expect([for (var n = b.firstChild; n != null; n = n.nextSibling) n.nodeName],
          ['REMOVE', 'META', 'TITLE', 'STYLE']);
    });

    test('document structure', () {
      final doc = parseHtmlDocument('x');
      expect(doc.documentElement!.localName, 'html');
      expect(doc.documentElement!.firstChild!.nodeName, 'HEAD');
      expect(doc.body!.nodeName, 'BODY');
      expect((doc.body!.firstChild! as HtmlText).data, 'x');
    });

    test('frameset document has a frameset as body', () {
      final doc = parseHtmlDocument('<frameset><frame></frameset>');
      expect(doc.body!.nodeName, 'FRAMESET');
    });
  });

  group('nodeName', () {
    test('upper-case for HTML elements', () {
      final b = body('<div><Span></Span><custom-el></custom-el></div>');
      final div = b.firstChild! as HtmlElement;
      expect(div.nodeName, 'DIV');
      expect(div.localName, 'div');
      expect(div.firstChild!.nodeName, 'SPAN');
      expect(div.lastChild!.nodeName, 'CUSTOM-EL');
    });

    test('as-is for SVG, with the case-adjusted local name', () {
      final svg = body('<svg><foreignobject></foreignobject><clippath/></svg>').firstChild! as HtmlElement;
      expect(svg.nodeName, 'svg');
      expect(svg.namespaceUri, HtmlNamespace.svg);
      final fo = svg.firstChild! as HtmlElement;
      expect(fo.nodeName, 'foreignObject');
      expect(fo.localName, 'foreignObject');
      expect(fo.namespaceUri, HtmlNamespace.svg);
      expect(svg.lastChild!.nodeName, 'clipPath');
    });

    test('MathML', () {
      final math = body('<math><mi>x</mi></math>').firstChild! as HtmlElement;
      expect(math.nodeName, 'math');
      expect(math.namespaceUri, HtmlNamespace.mathml);
      expect(math.firstChild!.nodeName, 'mi');
    });

    test('HTML inside foreignObject is HTML', () {
      final svg = body('<svg><foreignObject><p>x</p></foreignObject></svg>').firstChild! as HtmlElement;
      final fo = svg.firstChild! as HtmlElement;
      final p = fo.firstChild! as HtmlElement;
      expect(p.nodeName, 'P');
      expect(p.namespaceUri, HtmlNamespace.html);
    });

    test('other node names', () {
      final doc = parseHtmlDocument('<!DOCTYPE html><!--c-->x');
      expect(doc.nodeName, '#document');
      expect(doc.firstChild!.nodeName, 'html');
      expect(doc.firstChild!.nextSibling!.nodeName, '#comment');
      expect(doc.body!.firstChild!.nodeName, '#text');
    });
  });

  group('attributes', () {
    test('xlink:href on SVG is namespaced', () {
      final svg = body('<svg><use xlink:href="#a"/></svg>').firstChild! as HtmlElement;
      final use = svg.firstChild! as HtmlElement;
      final a = use.attributes.single;
      expect(a.name, 'xlink:href');
      expect(a.prefix, 'xlink');
      expect(a.localName, 'href');
      expect(a.namespaceUri, HtmlNamespace.xlink);
      expect(a.value, '#a');
    });

    test('xlink:href on HTML is a plain attribute', () {
      final link = body('<a xlink:href="#a">x</a>').firstChild! as HtmlElement;
      final a = link.attributes.single;
      expect(a.name, 'xlink:href');
      expect(a.prefix, isNull);
      expect(a.localName, 'xlink:href');
      expect(a.namespaceUri, isNull);
      expect(link.getAttribute('XLINK:HREF'), '#a');
    });

    test('xml/xmlns attributes on foreign elements', () {
      final svg = body('<svg xml:lang="en" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="x"></svg>').firstChild!
          as HtmlElement;
      expect([for (final a in svg.attributes) (a.prefix, a.localName, a.namespaceUri)], [
        ('xml', 'lang', HtmlNamespace.xml),
        (null, 'xmlns', HtmlNamespace.xmlns),
        ('xmlns', 'xlink', HtmlNamespace.xmlns),
      ]);
    });

    test('names are lower-cased and duplicates dropped (first wins)', () {
      final p = body('<p ID=a id=b OnClick=c>').firstChild! as HtmlElement;
      expect([for (final a in p.attributes) '${a.name}=${a.value}'], ['id=a', 'onclick=c']);
    });

    test('SVG attribute case adjustment', () {
      final svg = body('<svg VIEWBOX="0 0 1 1" preserveaspectratio=none></svg>').firstChild! as HtmlElement;
      expect([for (final a in svg.attributes) a.name], ['viewBox', 'preserveAspectRatio']);
    });
  });

  group('tokenizer details', () {
    test('CRLF and CR are normalised to LF', () {
      expect((body('a\r\nb\rc').firstChild! as HtmlText).data, 'a\nb\nc');
    });

    test('NUL is dropped in body text and replaced in attributes', () {
      expect((body('a\u{0}b').firstChild! as HtmlText).data, 'ab');
      expect((body('<p title="a\u{0}b">').firstChild! as HtmlElement).getAttribute('title'), 'a\u{FFFD}b');
    });

    test('named character references', () {
      expect((body('&amp;&lt;&copy;&notin;&ngsp;').firstChild! as HtmlText).data, '&<\u{A9}\u{2209}&ngsp;');
      // Legacy (semicolon-less) names match the longest prefix in text...
      expect((body('&notit; &ampx').firstChild! as HtmlText).data, '\u{AC}it; &x');
      // ...but not in attribute values when followed by `=` or alphanumerics.
      final a = body('<a href="?x=1&copy=2&amp;y&notit;">').firstChild! as HtmlElement;
      expect(a.getAttribute('href'), '?x=1&copy=2&y&notit;');
    });

    test('numeric character references', () {
      expect((body('&#x41;&#66;&#x80;&#0;&#xD800;&#x110000;').firstChild! as HtmlText).data,
          'AB\u{20AC}\u{FFFD}\u{FFFD}\u{FFFD}');
    });
  });

  group('scripting flag', () {
    test('defaults to false: noscript content is parsed as markup', () {
      final noscript = body('<body><noscript><p>x</p></noscript>').firstChild! as HtmlElement;
      expect(noscript.firstChild, isA<HtmlElement>());
    });

    test('true: noscript content is raw text', () {
      final noscript = body('<body><noscript><p>x</p></noscript>', scriptingEnabled: true).firstChild! as HtmlElement;
      expect((noscript.firstChild! as HtmlText).data, '<p>x</p>');
    });
  });

  group('document mode', () {
    test('no DOCTYPE is quirks', () {
      expect(parseHtmlDocument('<p>').mode, HtmlQuirksMode.quirks);
    });

    test('<!DOCTYPE html> is no-quirks', () {
      expect(parseHtmlDocument('<!DOCTYPE html>').mode, HtmlQuirksMode.noQuirks);
    });

    test('limited quirks', () {
      expect(
        parseHtmlDocument('<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN" "x">').mode,
        HtmlQuirksMode.limitedQuirks,
      );
    });

    test('quirks mode: <table> does not close an open <p>', () {
      expect(serializeHtmlChildren(body('<p><table></table>')), '<p><table></table></p>');
      expect(serializeHtmlChildren(body('<!DOCTYPE html><p><table></table>')), '<p></p><table></table>');
    });
  });

  group('template', () {
    test('contents live in templateContent', () {
      final t = body('<body><template><tr><td>a</td></tr></template>').firstChild! as HtmlElement;
      expect(t.firstChild, isNull);
      final tr = t.templateContent!.firstChild! as HtmlElement;
      expect(tr.localName, 'tr');
      expect(tr.firstChild!.nodeName, 'TD');
    });
  });

  group('parseHtmlFragment', () {
    test('div context', () {
      final f = parseHtmlFragment('<p>a<b>b</p>c', HtmlElement('div'));
      expect(f.nodeName, '#document-fragment');
      expect(serializeHtmlChildren(f), '<p>a<b>b</b></p><b>c</b>');
    });

    test('table contexts', () {
      expect(serializeHtmlChildren(parseHtmlFragment('<td>x', HtmlElement('tr'))), '<td>x</td>');
      expect(serializeHtmlChildren(parseHtmlFragment('<tr><td>x', HtmlElement('tbody'))), '<tr><td>x</td></tr>');
    });

    test('raw text contexts', () {
      expect((parseHtmlFragment('<b>x</b>', HtmlElement('textarea')).firstChild! as HtmlText).data, '<b>x</b>');
      expect((parseHtmlFragment('<b>&amp;</b>', HtmlElement('style')).firstChild! as HtmlText).data, '<b>&amp;</b>');
    });

    test('foreign context', () {
      final f = parseHtmlFragment('<path/><p>x', HtmlElement('svg', HtmlNamespace.svg));
      final path = f.firstChild! as HtmlElement;
      expect(path.namespaceUri, HtmlNamespace.svg);
      expect(path.nextSibling!.nodeName, 'P');
    });
  });

  group('robustness', () {
    test('deeply nested input', () {
      const depth = 5000;
      final html = '${'<div>' * depth}x';
      final b = body(html);
      HtmlParentNode n = b;
      var levels = 0;
      for (var c = n.firstChild; c is HtmlElement; c = n.firstChild) {
        n = c;
        levels++;
      }
      expect(levels, depth);
      expect(serializeHtmlChildren(b), '$html${'</div>' * depth}');
    });

    test('long text is a single text node', () {
      final text = 'a&amp;' * 20000;
      final b = body(text);
      expect(b.firstChild, same(b.lastChild));
      expect((b.firstChild! as HtmlText).data, 'a&' * 20000);
    });

    test('adoption agency with many misnested formatting elements', () {
      final html = '${'<b>' * 50}<p>${'</b>' * 50}x';
      expect(() => body(html), returnsNormally);
    });
  });
}
