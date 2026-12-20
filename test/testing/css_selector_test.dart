import 'package:ngx_next/src/platform/server/html_document.dart';
import 'package:ngx_next/src/testing/css_selector.dart';
import 'package:test/test.dart';

void main() {
  List<String?> ids(String html, String selector) =>
      [for (final e in serverQuerySelectorAll(parseDocument('<body>$html</body>'), selector)) e.getAttribute('id')];

  test(':has() takes relative selectors', () {
    const html = '<div id="a"><p id="p"><b></b></p></div><div id="b"><i></i></div><span id="s"></span>';
    expect(ids(html, 'div:has(b)'), ['a']);
    expect(ids(html, 'div:has(> b)'), isEmpty);
    expect(ids(html, 'div:has(> p b, > i)'), ['a', 'b']);
    expect(ids(html, 'div:has(+ span)'), ['b']);
    expect(ids(html, 'div:has(~ span)'), ['a', 'b']);
    expect(ids(html, 'div:has(~ div > i)'), ['a']);
    expect(ids(html, 'div:not(:has(p))'), ['b']);
    // The elements on the left of a compound are inside the subject.
    expect(ids('<div id="o"><div id="i"><b></b></div></div>', 'div:has(div b)'), ['o']);
  });

  test('positions from the end', () {
    const html = '<ul><li id="1"></li><li id="2"></li><li id="3"></li></ul><p><i id="i"></i><b id="b"></b><b id="c"></b></p>';
    expect(ids(html, 'li:nth-last-child(1)'), ['3']);
    expect(ids(html, 'li:nth-last-child(odd)'), ['1', '3']);
    expect(ids(html, 'p > :nth-last-of-type(2)'), ['b']);
    expect(ids(html, 'p > :only-of-type'), ['i']);
  });

  test('the state of form controls', () {
    const html = '''
<input id="check" type="checkbox" checked><input id="text" checked required>
<select id="select"><option id="o1" selected></option><optgroup disabled><option id="o2"></option></optgroup></select>
<fieldset id="set" disabled><legend><input id="legend"></legend><input id="inner"><button id="button"></button></fieldset>
<p id="p" disabled></p>''';
    expect(ids(html, ':checked'), ['check', 'o1']);
    expect(ids(html, ':disabled'), [null, 'o2', 'set', 'inner', 'button']);
    expect(ids(html, ':enabled'), ['check', 'text', 'select', 'o1', 'legend']);
    expect(ids(html, ':required'), ['text']);
    expect(ids(html, 'fieldset :optional'), ['legend', 'inner']);
  });

  test('pseudo-classes of the page are not supported', () {
    expect(() => ServerCssSelector.parse('a:hover'), throwsFormatException);
  });
}
