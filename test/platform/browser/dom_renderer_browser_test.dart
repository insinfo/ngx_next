// Browser-only tests of the browser renderer's DOM operations, including
// the fast paths taken by dart2js (trusted casts, `'content' in node`) and
// dart2wasm (converted-string cache).
//
// Run with `dart test -p chrome test/platform/browser/dom_renderer_browser_test.dart`
// and `dart test -p chrome -c dart2wasm test/platform/browser/dom_renderer_browser_test.dart`.
@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:ngx_next/src/core/render/renderer.dart';
import 'package:ngx_next/src/platform/browser/dom_renderer.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

/// The same JS object (dart2wasm wraps JS references, so `identical` does
/// not apply; `==` compares them with `===`).
Matcher _same(Object? expected) => predicate((Object? actual) => actual == expected, 'same JS object as $expected');

void main() {
  late DomRenderer r;
  late web.HTMLElement root;

  setUp(() {
    r = DomRenderer();
    root = web.document.createElement('div') as web.HTMLElement;
    web.document.body!.appendChild(root);
  });

  tearDown(() => root.remove());

  group('nodes', () {
    test('appendChild / insertBefore', () {
      final a = r.createElement('span');
      final b = r.createElement('b');
      final t = r.createText('x');
      r.appendChild(root, a);
      r.insertBefore(root, b, a);
      r.appendChild(a, t);
      expect((root.innerHTML as JSString).toDart, '<b></b><span>x</span>');
      expect(r.parentNode(a), _same(root));
      expect(r.nextSibling(b), _same(a));
    });

    test('children of a <template> go into its content', () {
      final template = r.createElement('template') as web.HTMLTemplateElement;
      r.appendChild(root, template);
      final a = r.createElement('i');
      final b = r.createElement('u');
      r.appendChild(template, a);
      r.insertBefore(template, b, a);
      expect(template.childNodes.length, 0);
      expect(template.content.childNodes.length, 2);
      expect(template.content.firstChild, _same(b));
    });

    test('an element with a content property is not a template', () {
      final meta = r.createElement('meta');
      final child = r.createText('x');
      r.appendChild(meta, child);
      expect((meta as web.Node).firstChild, _same(child));
    });

    test('removeChild detaches the node; no-op when detached', () {
      final a = r.createElement('span');
      r.appendChild(root, a);
      r.removeChild(root, a);
      expect(root.childNodes.length, 0);
      expect(r.parentNode(a), isNull);
      r.removeChild(null, a);
      expect(r.parentNode(a), isNull);
    });

    test('createElement with a namespace', () {
      final svg = r.createElement('svg', 'svg') as web.Element;
      expect(svg.namespaceURI, 'http://www.w3.org/2000/svg');
    });
  });

  group('attributes and classes', () {
    test('setAttribute / removeAttribute', () {
      final e = r.createElement('div') as web.Element;
      r.setAttribute(e, 'class', 'a b');
      r.setAttribute(e, 'aria-hidden', 'true');
      expect(e.getAttribute('class'), 'a b');
      expect(e.getAttribute('aria-hidden'), 'true');
      r.removeAttribute(e, 'aria-hidden');
      expect(e.hasAttribute('aria-hidden'), isFalse);
    });

    test('namespaced attributes', () {
      final e = r.createElement('use', 'svg') as web.Element;
      r.setAttribute(e, 'href', '#a', 'xlink');
      expect(e.getAttributeNS('http://www.w3.org/1999/xlink', 'href'), '#a');
      r.removeAttribute(e, 'href', 'xlink');
      expect(e.hasAttributeNS('http://www.w3.org/1999/xlink', 'href'), isFalse);
    });

    test('many distinct values (past the dart2wasm string cache bound)', () {
      final e = r.createElement('div') as web.Element;
      for (var i = 0; i < 3000; i++) {
        r.setAttribute(e, 'data-v', 'value $i');
        expect(e.getAttribute('data-v'), 'value $i');
      }
      r.setAttribute(e, 'data-v', 'value 7');
      expect(e.getAttribute('data-v'), 'value 7');
    });

    test('addClass / removeClass', () {
      final e = r.createElement('div') as web.Element;
      r.addClass(e, 'x');
      r.addClass(e, 'y');
      r.removeClass(e, 'x');
      expect(e.className, 'y');
    });
  });

  group('styles', () {
    test('setStyle / removeStyle', () {
      final e = r.createElement('div') as web.HTMLElement;
      r.setStyle(e, 'background-color', 'red', RendererStyleFlags.dashCase);
      r.setStyle(e, 'color', 'blue');
      expect(e.style.getPropertyValue('background-color'), 'red');
      expect(e.style.getPropertyValue('color'), 'blue');
      r.removeStyle(e, 'background-color', RendererStyleFlags.dashCase);
      expect(e.style.getPropertyValue('background-color'), '');
      expect(e.style.getPropertyValue('color'), 'blue');
    });

    test('important', () {
      final e = r.createElement('div') as web.HTMLElement;
      r.setStyle(e, 'color', 'red', RendererStyleFlags.dashCase | RendererStyleFlags.important);
      expect(e.style.getPropertyPriority('color'), 'important');
    });

    test('removeStyle on an element without a style attribute', () {
      final e = r.createElement('div') as web.HTMLElement;
      r.removeStyle(e, 'color');
      expect(e.hasAttribute('style'), isFalse);
      // A style set through the CSSOM is reflected in the attribute.
      e.style.setProperty('color', 'red');
      r.removeStyle(e, 'color');
      expect(e.style.getPropertyValue('color'), '');
    });
  });

  group('listen', () {
    test('listener options', () {
      final parent = r.createElement('div');
      final child = r.createElement('button');
      r.appendChild(root, parent);
      r.appendChild(parent, child);
      final log = <String>[];
      final offs = [
        r.listen(child, 'click', (_) => log.add('child')),
        r.listen(parent, 'click', (_) => log.add('capture'), const ListenerOptions(capture: true)),
        r.listen(parent, 'click', (_) => log.add('once'), const ListenerOptions(once: true)),
        r.listen(parent, 'click', (e) {
          e.preventDefault();
          log.add('passive ${e.defaultPrevented}');
        }, const ListenerOptions(passive: true)),
      ];
      void click() =>
          (child as web.Element).dispatchEvent(web.Event('click', web.EventInit(bubbles: true, cancelable: true)));
      click();
      expect(log, ['capture', 'child', 'once', 'passive false']);
      log.clear();
      click();
      expect(log, ['capture', 'child', 'passive false']);
      log.clear();
      for (final off in offs) {
        off();
      }
      click();
      expect(log, isEmpty);
    });

    test('event listener and teardown', () {
      final e = r.createElement('button') as web.HTMLElement;
      r.appendChild(root, e);
      var clicks = 0;
      final off = r.listen(e, 'click', (_) => clicks++);
      e.click();
      expect(clicks, 1);
      off();
      e.click();
      expect(clicks, 1);
    });

    test('key events', () {
      final e = r.createElement('input') as web.HTMLElement;
      r.appendChild(root, e);
      final keys = <String>[];
      final off = r.listen(e, 'keydown.enter', (_) => keys.add('enter'));
      e.dispatchEvent(web.KeyboardEvent('keydown', web.KeyboardEventInit(key: 'a')));
      e.dispatchEvent(web.KeyboardEvent('keydown', web.KeyboardEventInit(key: 'Enter')));
      expect(keys, ['enter']);
      off();
      e.dispatchEvent(web.KeyboardEvent('keydown', web.KeyboardEventInit(key: 'Enter')));
      expect(keys, ['enter']);
    });

    test('global targets', () {
      var count = 0;
      final off = r.listen('document', 'ngx-test', (_) => count++);
      web.document.dispatchEvent(web.Event('ngx-test'));
      off();
      web.document.dispatchEvent(web.Event('ngx-test'));
      expect(count, 1);
    });
  });
}
