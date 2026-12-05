// Tests of the HTML fragment serialization algorithm
// (https://html.spec.whatwg.org/multipage/parsing.html#serialising-html-fragments)
// in lib/src/core/sanitization/html5/serializer.dart.
import 'package:ngx_next/src/core/sanitization/html5/dom.dart';
import 'package:ngx_next/src/core/sanitization/html5/parser.dart';
import 'package:ngx_next/src/core/sanitization/html5/serializer.dart';
import 'package:test/test.dart';

/// `body.innerHTML` after parsing [html] as the body of a document.
String bodyHtml(String html, {bool scriptingEnabled = false}) {
  final doc = parseHtmlDocument('<!DOCTYPE html><body>$html', scriptingEnabled: scriptingEnabled);
  return serializeHtmlChildren(doc.body!, scriptingEnabled: scriptingEnabled);
}

void main() {
  group('round trip', () {
    for (final html in [
      '<p class="a">x &amp; y</p>',
      '<div><span>a</span><b>b</b></div>text',
      '<ul><li>1</li><li>2</li></ul>',
      '<table><tbody><tr><td>c</td></tr></tbody></table>',
      '<a href="https://example.com/?a=1&amp;b=2">l</a>',
      '<!--comment--><p></p>',
      '<select><option value="1">one</option></select>',
    ]) {
      test(html, () => expect(bodyHtml(html), html));
    }

    test('is stable after normalisation', () {
      const input = '<p>a<p>b<table><td>c</table><b><i>d</b>e</i>';
      final once = bodyHtml(input);
      expect(once, '<p>a</p><p>b</p><table><tbody><tr><td>c</td></tr></tbody></table><b><i>d</i></b><i>e</i>');
      expect(bodyHtml(once), once);
    });

    test('whole document', () {
      final doc = parseHtmlDocument('<!DOCTYPE html><!--c--><title>t</title><p>x');
      expect(
        serializeHtmlChildren(doc),
        '<!DOCTYPE html><!--c--><html><head><title>t</title></head><body><p>x</p></body></html>',
      );
      expect(serializeHtmlNode(doc), serializeHtmlChildren(doc));
    });
  });

  group('text escaping', () {
    test('escapes &, <, > and U+00A0 but not quotes', () {
      expect(bodyHtml('a&lt;b&gt;c&amp;d&nbsp;e"f\'g'), 'a&lt;b&gt;c&amp;d&nbsp;e"f\'g');
    });

    test('decoded character references are re-escaped', () {
      expect(bodyHtml('&#60;script&#62;'), '&lt;script&gt;');
    });
  });

  group('attribute escaping', () {
    test('escapes < and > (current spec, unlike parse5 8)', () {
      expect(bodyHtml('<p title="<img src=x onerror=alert(1)>">'),
          '<p title="&lt;img src=x onerror=alert(1)&gt;"></p>');
    });

    test('escapes &, " and U+00A0 but not \'', () {
      expect(bodyHtml('<p title=\'a&amp;b"c&nbsp;d\'>'), '<p title="a&amp;b&quot;c&nbsp;d"></p>');
      expect(bodyHtml('<p title="it\'s">'), '<p title="it\'s"></p>');
    });

    test('attribute without value serializes as empty string', () {
      expect(bodyHtml('<input disabled>'), '<input disabled="">');
    });

    test('preserves attribute order', () {
      expect(bodyHtml('<p z="1" a="2" m="3">'), '<p z="1" a="2" m="3"></p>');
    });
  });

  group('raw text elements', () {
    for (final tag in ['style', 'script', 'xmp', 'iframe', 'noembed', 'noframes']) {
      test('<$tag> children are not escaped', () {
        expect(bodyHtml('<$tag>a<b>&amp;</$tag>'), '<$tag>a<b>&amp;</$tag>');
      });
    }

    test('<plaintext> children are not escaped', () {
      // Nothing ends PLAINTEXT: the end tag is text too.
      expect(bodyHtml('<plaintext>a<b>&amp;</plaintext>'), '<plaintext>a<b>&amp;</plaintext></plaintext>');
    });

    test('<textarea> and <title> (RCDATA) children are escaped', () {
      expect(bodyHtml('<textarea><b>&amp;</textarea>'), '<textarea>&lt;b&gt;&amp;</textarea>');
      expect(bodyHtml('<title><b></title>'), '<title>&lt;b&gt;</title>');
    });

    test('raw text is only raw inside HTML elements', () {
      expect(bodyHtml('<svg><style>a&lt;b</style></svg>'), '<svg><style>a&lt;b</style></svg>');
    });
  });

  group('noscript', () {
    test('scripting disabled: parsed as markup, text escaped', () {
      expect(bodyHtml('<noscript><b>x</b>&lt;i&gt;</noscript>'), '<noscript><b>x</b>&lt;i&gt;</noscript>');
    });

    test('scripting enabled: raw text, not escaped', () {
      expect(bodyHtml('<noscript><b>x</b></noscript>', scriptingEnabled: true), '<noscript><b>x</b></noscript>');
    });

    test('serializer flag alone controls escaping of noscript text', () {
      final doc = parseHtmlDocument('<body><noscript>&lt;b&gt;</noscript>');
      expect(serializeHtmlChildren(doc.body!), '<noscript>&lt;b&gt;</noscript>');
      expect(serializeHtmlChildren(doc.body!, scriptingEnabled: true), '<noscript><b></noscript>');
    });
  });

  group('template', () {
    test('serializes the template contents', () {
      expect(bodyHtml('<template><p>x</p></template>'), '<template><p>x</p></template>');
      expect(bodyHtml('<template><td>y</td></template>'), '<template><td>y</td></template>');
    });

    test('innerHTML of a template is its contents', () {
      final doc = parseHtmlDocument('<body><template><b>x</b></template>');
      final template = doc.body!.firstChild! as HtmlElement;
      expect(template.firstChild, isNull);
      expect(serializeHtmlChildren(template), '<b>x</b>');
      expect(serializeHtmlNode(template), '<template><b>x</b></template>');
    });

    test('nested templates', () {
      const html = '<template><template><i>a</i></template>b</template>';
      expect(bodyHtml(html), html);
    });
  });

  group('void elements', () {
    test('have no end tag', () {
      expect(bodyHtml('<br><img src="x"><input type="text"><hr><wbr>'),
          '<br><img src="x"><input type="text"><hr><wbr>');
    });

    test('self-closing flag is not serialized', () {
      expect(bodyHtml('<br/><img src="x" />'), '<br><img src="x">');
    });

    test('innerHTML of a void element is empty', () {
      final br = HtmlElement('br')..appendChild(HtmlText('x'));
      expect(serializeHtmlChildren(br), '');
      expect(serializeHtmlNode(br), '<br>');
    });

    test('foreign elements with void names get an end tag', () {
      // (`img` would break out of foreign content; `input`/`link` do not.)
      expect(bodyHtml('<svg><input/><link/></svg>'), '<svg><input></input><link></link></svg>');
    });
  });

  group('foreign content', () {
    test('adjusted SVG tag and attribute names', () {
      expect(bodyHtml('<svg viewbox="0 0 1 1"><foreignobject><p>x</p></foreignobject><lineargradient/></svg>'),
          '<svg viewBox="0 0 1 1"><foreignObject><p>x</p></foreignObject><linearGradient></linearGradient></svg>');
    });

    test('namespaced attributes use their spec prefixes', () {
      const html = '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" '
          'xml:lang="en"><use xlink:href="#a"></use></svg>';
      expect(bodyHtml(html), html);
    });

    test('xlink:href on an HTML element is a plain attribute', () {
      expect(bodyHtml('<a xlink:href="#a">x</a>'), '<a xlink:href="#a">x</a>');
    });

    test('MathML', () {
      expect(bodyHtml('<math definitionurl="u"><mi>x</mi></math>'), '<math definitionURL="u"><mi>x</mi></math>');
    });
  });

  group('nodes', () {
    test('serializeHtmlNode of leaves', () {
      expect(serializeHtmlNode(HtmlText('a<b')), 'a&lt;b');
      expect(serializeHtmlNode(HtmlComment('c')), '<!--c-->');
      expect(serializeHtmlNode(HtmlDocumentType('html', '', '')), '<!DOCTYPE html>');
    });

    test('fragment', () {
      final fragment = parseHtmlFragment('<td>a</td><td>b', HtmlElement('tr'));
      expect(serializeHtmlChildren(fragment), '<td>a</td><td>b</td>');
      expect(serializeHtmlNode(fragment), '<td>a</td><td>b</td>');
    });

    test('deep trees do not overflow the stack', () {
      const depth = 100000;
      var root = HtmlElement('div');
      final top = root;
      for (var i = 0; i < depth; i++) {
        final child = HtmlElement('div');
        root.appendChild(child);
        root = child;
      }
      root.appendChild(HtmlText('x'));
      final html = serializeHtmlChildren(top);
      expect(html.length, depth * '<div></div>'.length + 1);
      expect(html.substring(depth * 5 - 5, depth * 5 + 7), '<div>x</div>');
    });
  });
}
