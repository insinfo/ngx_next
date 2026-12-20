// DebugElement / By / event dispatch (the parts of Angular's
// debug_node_spec.ts that do not need overrides), and
// TestBed with `http_testing`. Runs on the server renderer in the VM and on
// the DOM renderer in the browser.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/http.dart';
import 'package:ngx_next/http_testing.dart';
import 'package:ngx_next/src/core/render/renderer.dart' show ElementHandle;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('DebugElement', () {
    late ComponentFixture<DebugCmp> fixture;

    setUp(() {
      fixture = TestBed.createComponent(DebugCmpNgDef);
      fixture.detectChanges();
    });

    test('exposes the host element', () {
      // Like Angular, the component is created on a `<div id="rootN">`
      // unless the tag name is inferred.
      final host = fixture.debugElement;
      expect(host.name, 'div');
      expect(host.nativeElement, fixture.nativeElement);
      expect(host.componentInstance, same(fixture.componentInstance));
      expect(host.parent, isNotNull);
      expect(TestBed.createComponent(DebugCmpNgDef, inferTagName: true).debugElement.name, 'debug-cmp');
    });

    test('lists the template references of a node', () {
      final fixture = TestBed.createComponent(ReferencesCmpNgDef)..detectChanges();
      final root = fixture.debugElement;
      final p = root.query(By.css('p'))!;
      expect(p.references.keys, ['plain', 'alice']);
      expect((p.references['alice']! as NamedDir).name(), 'Alice');
      expect((p.references['plain']! as ElementHandle).textContent, 'x');
      expect(root.query(By.css('references-child'))!.references['child'], isA<SimpleChildCmp>());
      expect(root.query(By.css('b'))!.references.keys, ['inner']);
      expect(root.query(By.css('i'))!.references, isEmpty);
      final anchors = root.queryAllNodes((node) => node.references.isNotEmpty && node is! DebugElement);
      expect([for (final node in anchors) ...node.references.keys], unorderedEquals(['container', 'bob', 'template']));
      expect([for (final node in anchors) node.references['template']].nonNulls.single, isA<TemplateRef<Object?>>());
    });

    test('queries by css with combinators', () {
      final items = fixture.debugElement.queryAll(By.css('ul.list > li'));
      expect(items.map((e) => textContentOf(e.nativeElement)), ['a', 'b', 'c']);
      expect(fixture.debugElement.query(By.css('li:nth-child(2)'))!.attributes['title'], 'b');
      expect(fixture.debugElement.query(By.css('ul li[title="c"]')), isNotNull);
      expect(fixture.debugElement.query(By.css('ol li')), isNull);
      expect(fixture.debugElement.queryAll(By.css('li:not(.odd)')).length, 2);
    });

    test('exposes classes, styles, attributes and properties', () {
      final ul = fixture.debugElement.query(By.css('ul'))!;
      expect(ul.classes, {'list': true, 'main': true});
      expect(ul.styles['color'], 'red');
      expect(ul.styles['width'], '10px');
      final li = fixture.debugElement.queryAll(By.css('li'))[1];
      expect(li.classes['odd'], isTrue);
      expect(li.attributes['title'], 'b');
      expect(li.properties['title'], 'b');
    });

    test('finds components and directives', () {
      final greeting = fixture.debugElement.query(By.directive(GreetingCmp))!;
      expect(greeting.name, 'greeting-cmp');
      expect(greeting.componentInstance, isA<GreetingCmp>());
      expect(greeting.providerTokens, containsAll(<Object>[GreetingCmp, HostBindingDir]));
      expect(greeting.properties['id'], 'one');
      expect(greeting.injector.get<GreetingCmp>(GreetingCmp), same(greeting.componentInstance));
      expect(fixture.debugElement.queryAll(By.directive(HostBindingDir)), [greeting]);
    });

    test('lists the provider tokens of a node', () {
      final cmp = TestBed.createComponent(CmpWithProvidersNgDef);
      expect(cmp.debugElement.providerTokens, containsAll(<Object>[SimpleService, nameToken, CmpWithProviders]));
      expect(cmp.debugElement.queryAll(By.directive(SimpleService)), isEmpty);
      expect(fixture.debugElement.queryAll(By.directive(SimpleService)), isEmpty);
    });

    test('walks child nodes', () {
      final ul = fixture.debugElement.query(By.css('ul'))!;
      expect(ul.children.map((e) => e.name), ['li', 'li', 'li']);
      expect(ul.childNodes.length, greaterThanOrEqualTo(3));
      final texts = fixture.debugElement.queryAllNodes((n) => n is! DebugElement && textContentOf(n.nativeNode).trim() == 'b');
      expect(texts, hasLength(1));
      expect(texts.single.parent!.name, 'li');
      expect(texts.single.componentInstance, same(fixture.componentInstance));
    });

    test('updates with change detection', () {
      fixture.componentInstance.items.add('d');
      // Plain field mutation: nothing notifies the scheduler.
      fixture.detectChanges();
      expect(fixture.debugElement.queryAll(By.css('li')).length, 4);
    });
  });

  group('events', () {
    late ComponentFixture<EventCmp> fixture;

    setUp(() {
      fixture = TestBed.createComponent(EventCmpNgDef);
      fixture.detectChanges();
    });

    test('lists the DOM listeners of an element', () {
      final button = fixture.debugElement.query(By.css('#b'))!;
      expect(button.listeners.map((l) => l.name), ['click']);
      final input = fixture.debugElement.query(By.css('#i'))!;
      expect(input.listeners.map((l) => l.name), containsAll(<String>['keyup.enter', 'input']));
    });

    test('triggerEventHandler calls the listeners', () async {
      final button = fixture.debugElement.query(By.css('#b'))!;
      button.triggerEventHandler('click');
      button.triggerEventHandler('click');
      expect(fixture.componentInstance.clicks, 2);
      await fixture.whenStable();
      expect(textContentOf(button.nativeElement), '2');
    });

    test('triggerEventHandler does not bubble', () {
      fixture.debugElement.query(By.css('#inner'))!.triggerEventHandler('click');
      expect(fixture.componentInstance.outerClicks, 0);
    });

    test('dispatched events bubble to ancestors', () {
      dispatchEvent(querySelector(fixture.nativeElement, '#inner')!, 'click');
      expect(fixture.componentInstance.outerClicks, 1);
      dispatchEvent(querySelector(fixture.nativeElement, '#inner')!, 'click', bubbles: false);
      expect(fixture.componentInstance.outerClicks, 1);
    });

    test('key events filter on the key', () {
      final input = querySelector(fixture.nativeElement, '#i')!;
      dispatchEvent(input, 'keyup', key: 'a');
      expect(fixture.componentInstance.entered, 0);
      dispatchEvent(input, 'keyup', key: 'Enter');
      expect(fixture.componentInstance.entered, 1);
    });

    test('events schedule change detection', () async {
      dispatchEvent(querySelector(fixture.nativeElement, '#b')!, 'click');
      expect(fixture.isStable(), isFalse);
      await fixture.whenStable();
      expect(textContentOf(querySelector(fixture.nativeElement, '#b')!), '1');
    });
  });

  group('http_testing', () {
    setUp(() {
      TestBed.configureTestingModule(providers: [provideHttpClient(), provideHttpClientTesting()]);
    });

    tearDown(() {
      TestBed.inject<HttpTestingController>(HttpTestingController).verify();
    });

    // provideHttpClientTesting() sets REQUESTS_CONTRIBUTE_TO_STABILITY to
    // false (as in Angular): pending test requests do not keep the
    // application unstable.
    test('pending test requests do not affect stability', () async {
      final fixture = TestBed.createComponent(HttpCmpNgDef);
      fixture.detectChanges();
      expect(textContentOf(fixture.nativeElement), 'loading');
      expect(fixture.isStable(), isTrue);
      expect(await fixture.whenStable(), isFalse);

      TestBed.inject<HttpTestingController>(HttpTestingController).expectOne('/api/user').flush({'name': 'Ada'});
      // The signal write schedules change detection.
      expect(fixture.isStable(), isFalse);
      await fixture.whenStable();
      expect(textContentOf(fixture.nativeElement), 'Ada');
    });

    test('requests contribute to stability without http_testing', () async {
      TestBed.overrideProvider(REQUESTS_CONTRIBUTE_TO_STABILITY, useValue: true);
      final fixture = TestBed.createComponent(HttpCmpNgDef);
      fixture.detectChanges();
      expect(fixture.isStable(), isFalse);
      var stable = false;
      fixture.whenStable().then((_) => stable = true);
      await Future<void>.delayed(Duration.zero);
      expect(stable, isFalse);
      TestBed.inject<HttpTestingController>(HttpTestingController).expectOne('/api/user').flush({'name': 'Ada'});
      await Future<void>.delayed(Duration.zero);
      expect(stable, isTrue);
      expect(textContentOf(fixture.nativeElement), 'Ada');
    });

    test('fakeAsync flushes responses', fakeAsync(() {
      final fixture = TestBed.createComponent(HttpCmpNgDef);
      flushMicrotasks();
      TestBed.inject<HttpTestingController>(HttpTestingController).expectOne('/api/user').flush({'name': 'Grace'});
      flushMicrotasks();
      expect(textContentOf(fixture.nativeElement), 'Grace');
    }));
  });
}
