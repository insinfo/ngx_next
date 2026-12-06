// Content of components with ShadowDom encapsulation. In Angular, the
// content nodes of such a component are inserted into its host element
// (`getParentRElement` / `getInsertInFrontOfRNode` only skip the insertion
// for Emulated and None components), so native `<slot>`s of its shadow root
// distribute them, and `<ng-content>` moves the matching ones into the
// shadow tree. The e2e showcase app found the difference: ngx_next dropped
// the content of a ShadowDom component that had no `<ng-content>`.
//
// Known bug (skipped by default, see dart_test.yaml): the view generator
// (`_projectContent` in lib/src/compiler/codegen/view_generator.dart) puts
// unprojected content under a `_DetachedParent` whatever the component's
// encapsulation; for ShadowDom and ExperimentalIsolatedShadowDom components
// it should append it to the host element.
@Tags(['known-bug'])
library;
import 'package:ngx_next/core.dart';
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
}
