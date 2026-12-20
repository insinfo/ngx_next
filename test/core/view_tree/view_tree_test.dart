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

  // The destroy order of lifecycle_spec.ts ('should call all hooks in correct
  // order').
  group('ngOnDestroy', () {
    List<String> destroyOrder(int template) {
      final fixture = TestBed.createComponent(DestroyOrderNgDef);
      fixture.componentInstance.show.set(template);
      fixture.detectChanges();
      destroyed.clear();
      fixture.componentInstance.show.set(0);
      fixture.detectChanges();
      final order = List.of(destroyed);
      destroyed.clear();
      fixture.destroy();
      expect(destroyed, isEmpty);
      return order;
    }

    test('runs after the views of all the components of the view are destroyed', () {
      expect(destroyOrder(1), ['child of parent1', 'child of parent2', 'parent1', 'parent2']);
    });

    test('runs for the projected content before the component', () {
      expect(destroyOrder(2),
          ['child of parent1', 'child of parent2', 'projected1', 'parent1', 'projected2', 'parent2']);
    });

    test('runs for the views of containers and components in the order of the nodes', () {
      expect(destroyOrder(4), ['child of first', 'in block', 'child of last', 'first', 'last']);
    });

    test('runs for the providers of an element before its content', () {
      expect(destroyOrder(5), [
        'service',
        'content',
        'provider component',
        'service',
        'other service',
        'inner',
        'services directive',
      ]);
    });

    test('runs for the providers of a component created outside a template before it', () {
      final fixture = TestBed.createComponent(DestroyProviderNgDef)..detectChanges();
      destroyed.clear();
      fixture.destroy();
      expect(destroyed, ['service', 'provider component']);
    });

    test('runs for the content of an element before its directives', () {
      expect(destroyOrder(3), [
        'child of plain',
        'inner',
        'both',
        'directive',
        'outer',
        'projected',
        'inside',
        'container',
      ]);
    });
  });
}
