// Moving and removing views whose root nodes include the anchors of other
// containers: the nodes of the nested containers' views move with them
// (Angular's `collectNativeNodes` walks root container TNodes).
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

String html(ComponentFixture<Object?> fixture, String id) =>
    outerHtmlOf(querySelector(fixture.nativeElement, '#$id')!).replaceAll('<!---->', '');

void main() {
  registerTestBedHooks(setUp, tearDown);

  test('removing a view removes the views of the containers at its root', () async {
    final fixture = TestBed.createComponent(NestedBlocksNgDef);
    await fixture.whenStable();
    expect(html(fixture, 'if'), '<div id="if">A <b>B</b><i>1</i><i>2</i></div>');
    expect(html(fixture, 'switch'), '<div id="switch"><b>S</b></div>');

    fixture.componentInstance.outer.set(false);
    await fixture.whenStable();
    expect(html(fixture, 'if'), '<div id="if"></div>');
    expect(html(fixture, 'switch'), '<div id="switch"></div>');

    // Re-inserted views bring their nested views back in order.
    fixture.componentInstance.outer.set(true);
    await fixture.whenStable();
    expect(html(fixture, 'if'), '<div id="if">A <b>B</b><i>1</i><i>2</i></div>');
    fixture.componentInstance.inner.set(false);
    fixture.componentInstance.items.set([2, 3]);
    await fixture.whenStable();
    expect(html(fixture, 'if'), '<div id="if">A <i>2</i><i>3</i></div>');
  });

  test('removing a view removes the views of a ViewContainerRef at its root', () async {
    final fixture = TestBed.createComponent(RootVcrNgDef);
    await fixture.whenStable();
    fixture.componentInstance.vc!.createComponent(LeafNgDef);
    await fixture.whenStable();
    expect(html(fixture, 'vcr'), '<div id="vcr"><leaf-cmp><u>leaf</u></leaf-cmp><p>after</p></div>');

    fixture.componentInstance.show.set(false);
    await fixture.whenStable();
    expect(html(fixture, 'vcr'), '<div id="vcr"></div>');
  });
}
