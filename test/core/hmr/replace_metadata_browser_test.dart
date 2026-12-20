// Port of the shadow DOM case of
// angular/packages/core/test/acceptance/hmr_spec.ts (see
// replace_metadata_test.dart for the others).
@TestOn('browser')
library;

import 'package:ngx_next/core.dart';
import 'package:ngx_next/runtime.dart' show replaceMetadata;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import 'replace_metadata_browser_test.ngx.dart';

const eager = ChangeDetectionStrategy.eager;

@Component(
    selector: 'child-cmp',
    template: 'Changed <strong>{{ state }}</strong>!',
    styles: ['strong {background: pink;}'],
    encapsulation: ViewEncapsulation.shadowDom,
    changeDetection: eager)
class Shadow2 {
  int state = 0;
}

@Component(
    selector: 'child-cmp',
    template: 'Hello <strong>{{ state }}</strong>',
    styles: ['strong {color: red;}'],
    encapsulation: ViewEncapsulation.shadowDom,
    changeDetection: eager)
class Shadow extends Shadow2 {}

@Component(template: '<child-cmp (click)="clicks = clicks + 1"/>', imports: [Shadow], changeDetection: eager)
class ShadowHost {
  int clicks = 0;
}

@Component(selector: 'child-cmp', template: 'Changed')
class Unshadowed2 {}

@Component(selector: 'child-cmp', template: 'Shadow', encapsulation: ViewEncapsulation.shadowDom)
class Unshadowed extends Unshadowed2 {}

@Component(template: '<child-cmp/>', imports: [Unshadowed])
class UnshadowedHost {}

@Component(selector: 'child-cmp', template: 'Shadow', encapsulation: ViewEncapsulation.shadowDom)
class Shadowed2 {}

@Component(selector: 'child-cmp', template: 'No shadow')
class Shadowed extends Shadowed2 {}

@Component(template: '<child-cmp/>', imports: [Shadowed])
class ShadowedHost {}

void main() {
  registerTestBedHooks(setUp, tearDown);

  web.Element hostOf(ComponentFixture<Object?> fixture) =>
      (fixture.nativeElement as web.Element).querySelector('child-cmp')!;

  String htmlOf(web.ShadowRoot root) {
    final out = StringBuffer();
    for (web.Node? node = root.firstChild; node != null; node = node.nextSibling) {
      if (node.nodeType == web.Node.TEXT_NODE) out.write(node.textContent);
      if (node.nodeType == web.Node.ELEMENT_NODE) {
        out.write('<${node.nodeName.toLowerCase()}>${node.textContent}</${node.nodeName.toLowerCase()}>');
      }
    }
    return '$out';
  }

  test('should replace a component using shadow DOM encapsulation', () {
    final fixture = TestBed.createComponent(ShadowHostNgDef)..detectChanges();
    final host = hostOf(fixture);
    final root = host.shadowRoot!;
    expect(htmlOf(root), '<style>strong {color: red;}</style>Hello <strong>0</strong>');
    final strong = root.querySelector('strong')!;

    expect(replaceMetadata(ShadowNgDef, Shadow2NgDef), isTrue);
    fixture.detectChanges();
    // Unlike Angular, which clones the host, its node is kept with its
    // shadow root.
    expect(hostOf(fixture) == host, isTrue);
    expect(htmlOf(host.shadowRoot!), '<style>strong {background: pink;}</style>Changed <strong>0</strong>!');
    expect(host.shadowRoot!.querySelector('strong') == strong, isFalse);
    expect(host.childNodes.length, 0);
    (host as web.HTMLElement).click();
    expect(fixture.componentInstance.clicks, 1);
  });

  test('cannot remove a shadow root', () {
    final fixture = TestBed.createComponent(UnshadowedHostNgDef)..detectChanges();
    expect(replaceMetadata(UnshadowedNgDef, Unshadowed2NgDef), isFalse);
    fixture.detectChanges();
    expect(htmlOf(hostOf(fixture).shadowRoot!), 'Shadow');
    // Nothing was changed: not for new instances either.
    final other = TestBed.createComponent(UnshadowedHostNgDef)..detectChanges();
    expect(htmlOf(hostOf(other).shadowRoot!), 'Shadow');
  });

  test('can add a shadow root', () {
    final fixture = TestBed.createComponent(ShadowedHostNgDef)..detectChanges();
    expect(hostOf(fixture).textContent, 'No shadow');
    expect(replaceMetadata(ShadowedNgDef, Shadowed2NgDef), isTrue);
    expect(hostOf(fixture).textContent, '');
    expect(htmlOf(hostOf(fixture).shadowRoot!), 'Shadow');
  });
}
