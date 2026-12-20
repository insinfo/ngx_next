// Port of angular/packages/core/test/acceptance/attributes_spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'attributes_test.ngx.dart';

@Component(template: '<div id="test" xlink:href="bar" title="Hello"></div>')
class StaticAttributes {}

@Component(template: '''
<a [id]="id" [attr.href]="url" [title]="'hello'" [attr.tabindex]="'-1'"></a>
<button attr.id="my-{{ id }}-button" [attr.title]="title" attr.tabindex="{{ 1 + 3 + 7 }}">
  <span attr.title="span-{{ title }}" id="custom-span" [attr.tabindex]="-1"></span>
</button>
''')
class BoundAttributes {
  final String url = 'https://angular.io/robots.txt';
  final String id = 'custom';
  final String title = 'hello';
}

@Component(template: '<a [attr.href]="url()"></a><img [attr.src]="safe">')
class SanitizedAttributes {
  final DomSanitizer sanitizer = inject<DomSanitizer>(DomSanitizer);
  final WritableSignal<Object> url = signal('javascript:true');
  late final SafeUrl safe = sanitizer.bypassSecurityTrustUrl('javascript:true');
}

@Component(template: '<img [attr.src]="src()"><video [attr.src]="src()"></video>')
class SourceAttributes {
  final WritableSignal<String?> src = signal(null);
}

@Component(template: '''
<div attr.title="a{{ a }}b{{ b }}c{{ c }}d{{ d }}e{{ e }}f{{ f }}g{{ g }}h{{ h }}i{{ i }}j"></div>
<div attr.title="a{{ a }}b{{ b }}c{{ c }}d{{ d }}e{{ e }}f{{ f }}g{{ g }}h{{ h }}i"></div>
<div attr.title="a{{ a }}b{{ b }}c{{ c }}d{{ d }}e{{ e }}f{{ f }}g{{ g }}h"></div>
<div attr.title="a{{ a }}b{{ b }}c{{ c }}d{{ d }}e{{ e }}f{{ f }}g"></div>
<div attr.title="a{{ a }}b{{ b }}c{{ c }}d{{ d }}e{{ e }}f"></div>
<div attr.title="a{{ a }}b{{ b }}c{{ c }}d{{ d }}e"></div>
<div attr.title="a{{ a }}b{{ b }}c{{ c }}d"></div>
<div attr.title="a{{ a }}b{{ b }}c"></div>
<div attr.title="a{{ a }}b"></div>
<div attr.title="{{ a }}"></div>
''')
class InterpolatedAttributes {
  final int a = 1, b = 2, c = 3, d = 4, e = 5, f = 6, g = 7, h = 8, i = 9;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();
  List<SElement> all(ComponentFixture<Object?> fixture, String selector) =>
      [for (final e in querySelectorAll(fixture.nativeElement, selector)) e as SElement];

  test('static attributes, namespaced ones included', () {
    final div = all(create(StaticAttributesNgDef), 'div').single;
    expect([for (final n in ['id', 'xlink:href', 'title']) div.getAttribute(n)], ['test', 'bar', 'Hello']);
  });

  test('bound and interpolated attributes, next to properties', () {
    final fixture = create(BoundAttributesNgDef);
    List<String?> read(String selector, List<String> names) =>
        [for (final n in names) all(fixture, selector).single.getAttribute(n)];
    expect(read('a', ['id', 'href', 'title', 'tabindex']), ['custom', 'https://angular.io/robots.txt', 'hello', '-1']);
    expect(read('button', ['id', 'title', 'tabindex']), ['my-custom-button', 'hello', '11']);
    expect(read('span', ['id', 'title', 'tabindex']), ['custom-span', 'span-hello', '-1']);
  });

  test('are sanitized, unless the value is trusted', () {
    final fixture = create(SanitizedAttributesNgDef);
    final a = all(fixture, 'a').single;
    expect(a.getAttribute('href'), 'unsafe:javascript:true');
    final c = fixture.componentInstance;
    c.url.set(c.sanitizer.bypassSecurityTrustUrl('javascript:alert("this is fine")'));
    fixture.detectChanges();
    expect(a.getAttribute('href'), 'javascript:alert("this is fine")');
    expect(all(fixture, 'img').single.getAttribute('src'), 'javascript:true');
  });

  test('[attr.src] is absent while null', () {
    final fixture = create(SourceAttributesNgDef);
    final elements = [...all(fixture, 'img'), ...all(fixture, 'video')];
    List<String?> read() => [for (final e in elements) e.getAttribute('src')];
    expect(read(), [null, null]);
    for (final src in ['https://example.com/test.png', null, 'https://example.com/updated.png']) {
      fixture.componentInstance.src.set(src);
      fixture.detectChanges();
      expect(read(), [src, src]);
    }
  });

  test('interpolations of every size', () {
    expect([for (final e in all(create(InterpolatedAttributesNgDef), 'div')) e.getAttribute('title')], [
      'a1b2c3d4e5f6g7h8i9j',
      'a1b2c3d4e5f6g7h8i',
      'a1b2c3d4e5f6g7h',
      'a1b2c3d4e5f6g',
      'a1b2c3d4e5f',
      'a1b2c3d4e',
      'a1b2c3d',
      'a1b2c',
      'a1b',
      '1',
    ]);
  });
}
