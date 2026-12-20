// Port of angular/packages/core/test/acceptance/{view_ref,internal}_spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/debug/discovery_utils.dart' show getClosestComponentName;
import 'package:ngx_next/src/platform/server/dom.dart' show SDocument, SElement, SNode;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'view_ref_test.ngx.dart';

@Component(selector: 'dynamic-cpt', template: '<section><div class="target"></div></section>')
class DynamicComponent {
  final ViewContainerRef vcr = inject<ViewContainerRef>(ViewContainerRef);
}

@Component(template: '<ng-template>Hello</ng-template>')
class ViewRefApp {
  final ViewContainerRef vcr = inject<ViewContainerRef>(ViewContainerRef);
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  @ViewChild(TemplateRef)
  late TemplateRef<Object?> template;
}

@Directive(selector: 'dir')
class Dir {}

@Component(selector: 'comp', template: '<section><dir class="target"></dir></section>', imports: [Dir])
class Comp {}

@Component(template: '<p class="own"></p><comp></comp>', imports: [Comp])
class CompApp {}

@Component(template: '@for (current of [1]; track \$index) { <comp></comp> }', imports: [Comp])
class RepeatedApp {}

void main() {
  registerTestBedHooks(setUp, tearDown);
  // Render hooks only run in the browser.
  setUp(() => TestBed.configureTestingModule(providers: [const ValueProvider(PLATFORM_ID, 'browser')]));

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();
  ComponentRef<DynamicComponent> createDynamic() => createComponent(DynamicComponentNgDef,
      environmentInjector: TestBed.inject<EnvironmentInjector>(EnvironmentInjector));
  Object find(Object root, String selector) => querySelectorAll(root, selector).first;

  group('ViewRef', () {
    test('its nodes are removed from the DOM when it is detached from the application', () {
      final app = TestBed.inject<ApplicationRef>(ApplicationRef);
      final body = (TestBed.inject<Object>(DOCUMENT) as SDocument).body;
      final ref = createDynamic();
      app.attachView(ref.hostView);
      final host = ref.location.nativeElement as SNode;
      body.appendChild(host);
      app.tick();
      expect(body.children, contains(host));
      app.detachView(ref.hostView);
      expect(body.children, isNot(contains(host)));
    });

    test('render hooks run after it is removed from the DOM', () async {
      final fixture = create(ViewRefAppNgDef);
      final app = TestBed.inject<ApplicationRef>(ApplicationRef);
      final c = fixture.componentInstance;
      final body = (TestBed.inject<Object>(DOCUMENT) as SDocument).body;
      final ref = createDynamic();
      app.attachView(ref.hostView);
      c.vcr.createEmbeddedView(c.template, null);
      await app.whenStable();
      var renders = 0;
      afterEveryRender(() => renders++, injector: app.injector);
      await app.whenStable();
      final before = renders;
      c.vcr.clear();
      await app.whenStable();
      expect(renders, before + 1);
      body.appendChild(ref.location.nativeElement as SNode);
      app.detachView(ref.hostView);
      await app.whenStable();
      expect(renders, before + 2);
    });

    test('runs its onDestroy callbacks', () {
      final fixture = create(ViewRefAppNgDef);
      var called = 0;
      (fixture.componentInstance.cdr as ViewRef).onDestroy(() => called++);
      fixture.destroy();
      expect(called, 1);
    });

    test('is removed from its container when destroyed', () {
      final c = create(ViewRefAppNgDef).componentInstance;
      final view = c.template.createEmbeddedView(null);
      final container = c.vcr.createComponent(DynamicComponentNgDef).instance.vcr..insert(view);
      expect(container.length, 1);
      view.destroy();
      expect(container.length, 0);
    });

    test('is destroyed with the view of its container', () {
      final c = create(ViewRefAppNgDef).componentInstance;
      final view = c.template.createEmbeddedView(null);
      final ref = c.vcr.createComponent(DynamicComponentNgDef);
      ref.instance.vcr.insert(view);
      expect(view.destroyed, isFalse);
      ref.hostView.destroy();
      expect(view.destroyed, isTrue);
    });
  });

  group('getClosestComponentName', () {
    test('of the nodes of components', () {
      final root = create(CompAppNgDef).nativeElement;
      expect([for (final n in [root, find(root, '.own'), find(root, 'comp'), find(root, '.target')]) getClosestComponentName(n)],
          ['CompApp', 'CompApp', 'Comp', 'Comp']);
      final repeated = create(RepeatedAppNgDef).nativeElement;
      expect([for (final s in ['comp', '.target']) getClosestComponentName(find(repeated, s))], ['Comp', 'Comp']);
    });

    test('of the nodes of dynamic components', () {
      final fixture = create(ViewRefAppNgDef);
      final refs = [fixture.componentInstance.vcr.createComponent(DynamicComponentNgDef), createDynamic()];
      for (final ref in refs) {
        ref.changeDetectorRef.detectChanges();
        final host = ref.location.nativeElement;
        expect([getClosestComponentName(host), getClosestComponentName(find(host, '.target'))],
            ['DynamicComponent', 'DynamicComponent']);
        ref.destroy();
      }
    });

    test('is null outside components, and may skip some', () {
      create(CompAppNgDef);
      expect(getClosestComponentName((TestBed.inject<Object>(DOCUMENT) as SDocument).body), isNull);
      final target = find(create(CompAppNgDef).nativeElement, '.target');
      expect(getClosestComponentName(target, (e, name) => (e as SElement).tagName != 'comp'), 'CompApp');
      expect(getClosestComponentName(target, (e, name) => false), isNull);
    });
  });
}
