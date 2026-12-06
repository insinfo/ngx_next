// Content of components with ShadowDom encapsulation. In Angular, the
// content nodes of such a component are inserted into its host element
// (`getParentRElement` / `getInsertInFrontOfRNode` only skip the insertion
// for Emulated and None components), so native `<slot>`s of its shadow root
// distribute them, and `<ng-content>` moves the matching ones into the
// shadow tree. The e2e showcase app found the difference: ngx_next dropped
// the content of a ShadowDom component that had no `<ng-content>`.
//
library;

import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

Object? parentOf(Object node) => (node as dynamic).parent;

void main() {
  tearDown(TestBed.resetTestingModule);

  test('content without <ng-content> stays in the host element (native <slot>)', () {
    final fixture = TestBed.createComponent(ShadowHostNgDef)..detectChanges();
    final root = fixture.nativeElement as dynamic;
    final slotted = root.querySelector('#slotted');
    expect(slotted, isNotNull, reason: '${root.outerHtml}');
    expect(identical(parentOf(slotted as Object), root.querySelector('slot-shadow')), isTrue, reason: '${root.outerHtml}');
  });

  test('content not matched by <ng-content> stays in the host element, matched content is projected', () {
    final fixture = TestBed.createComponent(ShadowHostNgDef)..detectChanges();
    final root = fixture.nativeElement as dynamic;
    final head = root.querySelector('#head');
    expect(head, isNotNull, reason: '${root.outerHtml}');
    expect((parentOf(head as Object) as dynamic).tagName.toString().toLowerCase(), 'header');
    final rest = root.querySelector('#rest');
    expect(rest, isNotNull, reason: '${root.outerHtml}');
    expect(identical(parentOf(rest as Object), root.querySelector('mixed-shadow')), isTrue, reason: '${root.outerHtml}');
  });

  test('emulated components still drop content without a slot', () {
    final fixture = TestBed.createComponent(ShadowHostNgDef)..detectChanges();
    expect((fixture.nativeElement as dynamic).querySelector('#dropped'), isNull);
  });

  group('content of Shadow DOM components', () {
    String tag(Object? node) => (node as dynamic).tagName.toString().toLowerCase();

    test('control flow content is rendered in the host element', () {
      final fixture = TestBed.createComponent(ShadowDynamicHostNgDef)..detectChanges();
      final root = fixture.nativeElement as dynamic;
      expect(root.querySelector('#cond'), isNull);
      fixture.componentInstance.show = true;
      fixture.detectChanges();
      final cond = root.querySelector('#cond');
      expect(cond, isNotNull, reason: '${root.outerHtml}');
      expect(identical(parentOf(cond as Object), root.querySelector('#cf')), isTrue, reason: '${root.outerHtml}');
      fixture.componentInstance.show = false;
      fixture.detectChanges();
      expect(root.querySelector('#cond'), isNull);
    });

    test('re-projected content goes to the host element or to the selecting <ng-content>', () {
      final fixture = TestBed.createComponent(ShadowDynamicHostNgDef)..detectChanges();
      final root = fixture.nativeElement as dynamic;
      final head = root.querySelector('#rhead');
      expect(head, isNotNull, reason: '${root.outerHtml}');
      expect(tag(parentOf(head as Object)), 'header');
      final rest = root.querySelector('#rrest');
      expect(rest, isNotNull, reason: '${root.outerHtml}');
      expect(tag(parentOf(rest as Object)), 'mixed-shadow');
    });

    test('i18n content is rendered in the host element or projected', () {
      final fixture = TestBed.createComponent(ShadowDynamicHostNgDef)..detectChanges();
      final root = fixture.nativeElement as dynamic;
      final b = root.querySelector('#i18n-b');
      expect(b, isNotNull, reason: '${root.outerHtml}');
      expect(identical(parentOf(b as Object), root.querySelector('#i18n-slot')), isTrue, reason: '${root.outerHtml}');
      final head = root.querySelector('#i18n-head');
      expect(head, isNotNull, reason: '${root.outerHtml}');
      expect(tag(parentOf(head as Object)), 'header');
      final rest = root.querySelector('#i18n-rest');
      expect(rest, isNotNull, reason: '${root.outerHtml}');
      expect(identical(parentOf(rest as Object), root.querySelector('#i18n-mixed')), isTrue, reason: '${root.outerHtml}');
    });
  });
}
