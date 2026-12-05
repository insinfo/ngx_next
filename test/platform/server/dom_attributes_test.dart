import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/html_document.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';
import 'package:test/test.dart';

void main() {
  test('HTML element attribute names are ASCII-lowercased', () {
    final a = SElement('a')..setAttribute('routerLink', '/home');
    expect(a.attributes.keys, ['routerlink']);
    expect(a.getAttribute('routerLink'), '/home');
    expect(a.getAttribute('ROUTERLINK'), '/home');
    expect(a.hasAttribute('RouterLink'), isTrue);
    expect(a.outerHtml, '<a routerlink="/home"></a>');
    a.removeAttribute('routerLINK');
    expect(a.attributes, isEmpty);
    // Only ASCII letters are lowered.
    expect(asciiLowerCase('data-ÄB'), 'data-Äb');
  });

  test('foreign elements keep the case of attribute names', () {
    final svg = SElement('svg', 'svg')..setAttribute('viewBox', '0 0 1 1');
    expect(svg.attributes.keys, ['viewBox']);
    expect(svg.getAttribute('viewbox'), isNull);
  });

  test('attribute selectors match HTML elements case-insensitively', () {
    final doc = parseDocument('<html><head></head><body><a routerLink="/x">x</a><svg viewBox="0"></svg></body></html>');
    expect(doc.querySelector('[routerLink]'), isNotNull);
    expect(doc.querySelector('[routerlink="/x"]'), isNotNull);
    expect(doc.body.outerHtml, contains('<a routerlink="/x">'));
  });

  test('the renderer lowercases on HTML elements only', () {
    final r = ServerRenderer(SDocument());
    final div = r.createElement('div') as SElement;
    r.setAttribute(div, 'ariaLabel', 'x');
    expect(div.attributes.keys, ['arialabel']);
  });
}
