// Port of angular/packages/core/test/acceptance/host_directives_spec.ts.
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);
  setUp(logs.clear);

  Object? query(ComponentFixture<Object?> f, String selector) => f.debugElement.query(By.css(selector))!.nativeElement;
  String? attr(ComponentFixture<Object?> f, String selector, String name) =>
      f.debugElement.query(By.css(selector))!.attributes[name];

  test('applies a chain of host directives', () {
    final fixture = TestBed.createComponent(ChainAppNgDef)..detectChanges();
    expect(logs, [
      'Chain1 - level 3 host value',
      'Chain1 - level 2',
      'Chain1 - level 1',
      'Chain2',
      'ChainComp',
      'SelectorMatchedHostDir',
      'SelectorMatchedDir',
    ]);
    expect(query(fixture, 'my-comp'), isNotNull);
    expect(attr(fixture, 'my-comp', 'id'), 'host-id');
    expect(attr(fixture, 'my-comp', 'class')!.split(' '), containsAll(['leaf', 'middle', 'host']));
  });

  test('applies inherited host directives once, before the own ones', () {
    final fixture = TestBed.createComponent(InheritingAppNgDef)..detectChanges();
    expect(logs, ['HostGrandparent', 'HostParent', 'HostOwn', 'Inheriting']);
    // `host:` of an annotated superclass is inherited too.
    expect(attr(fixture, 'div', 'data-base'), 'grandparent');
    expect(fixture.debugElement.query(By.css('div'))!.properties['title'], 'inherited');
  });

  test('runs the hooks of the host directives, the component, then the other directives', () {
    final fixture = TestBed.createComponent(HookAppNgDef)..detectChanges();
    expect(logs, [
      'HookHostDir - value: hello',
      'HookHostDir - ngOnInit',
      'HookComp - some: hello',
      'HookComp - ngOnInit',
      'HookDir - some: hello',
      'HookDir - ngOnInit',
      'HookHostDir - ngAfterViewInit',
      'HookComp - ngAfterViewInit',
      'HookDir - ngAfterViewInit',
    ]);
    logs.clear();
    fixture.componentInstance.value.set('changed');
    fixture.detectChanges();
    expect(logs, ['HookHostDir - value: changed', 'HookComp - some: changed', 'HookDir - some: changed']);
  });

  test('runs content and view hooks from the content of an element to the element', () {
    TestBed.createComponent(NestedAppNgDef).detectChanges();
    expect([
      for (final l in logs)
        if (l.endsWith('ngAfterContentInit')) l[0]
    ], [
      'c',
      'b',
      'a',
      'd'
    ]);
    expect([
      for (final l in logs)
        if (l.endsWith('ngAfterViewInit')) l.split(' ').first
    ], [
      'HookHostDir',
      'HookComp',
      'c',
      'b',
      'a',
      'd'
    ]);
  });

  test('applies the host bindings of the host directives, which the host overrides', () {
    final fixture = TestBed.createComponent(BindingAppNgDef)..detectChanges();
    final host = fixture.debugElement.query(By.css('binding-comp'))!;
    expect(host.attributes['host-dir-attr'], 'true');
    expect(host.classes.keys, containsAll(['a', 'b']));
    expect(host.properties['title'], 'comp');
    host.triggerEventHandler('click');
    expect(logs, ['BindingHostDir', 'BindingComp']);
  });

  group('dependency injection', () {
    test('host directives can inject their host', () {
      final app = (TestBed.createComponent(InjectsAppNgDef)..detectChanges()).componentInstance;
      expect(app.dir()!.host, same(app.host()));
      expect(app.compDir()!.host, same(app.comp()));
      expect(app.compDir()!.cdr, same(app.comp()!.cdr));
    });

    test('reports a circular dependency', () {
      expect(() => TestBed.createComponent(CyclicAppNgDef), throwsA(predicate((e) => '$e'.contains('NG0200'))));
    });

    test('the host overrides the tokens of its host directives, which do not see its view providers', () {
      final comp = (TestBed.createComponent(ProvidingAppNgDef)..detectChanges()).componentInstance.comp()!;
      expect((comp.tokenValue, comp.dir.tokenValue, comp.other), ('comp', 'comp', 'other'));
      expect((comp.viewValue, comp.dir.viewValue), ('view', null));
    });
  });

  test('exposes inputs and outputs, optionally renamed', () {
    final fixture = TestBed.createComponent(IoAppNgDef)..detectChanges();
    final hostDir = fixture.componentInstance.hostDir()!;
    expect((hostDir.color, hostDir.size, hostDir.label()), ('red', 'big', 'one'));
    expect(fixture.componentInstance.dir()!.color, 'red');
    expect(fixture.debugElement.nativeElement.toString(), isNotNull);
    fixture.componentInstance.label.set('two');
    fixture.detectChanges();
    expect(hostDir.label(), 'two');
    hostDir.opened.emit('a');
    hostDir.closed.emit('b');
    hostDir.hidden.emit('c');
    expect(logs, ['opened a', 'closed b']);
  });

  test('applies a directive once, exposing what all its hosts expose', () {
    Dup.created = 0;
    final fixture = TestBed.createComponent(DupAppNgDef)..detectChanges();
    expect(Dup.created, 2);
    expect([for (final d in fixture.componentInstance.dups()) '${d.value}${d.other}'], ['vo', 'vo']);
  });

  group('root component', () {
    test('creates its host directives before it and runs their hooks', () {
      final fixture = TestBed.createComponent(RootCompNgDef)..detectChanges();
      expect(logs, ['RootInputDir', 'RootComp', 'RootInputDir init', 'RootComp init']);
      expect(fixture.debugElement.attributes['data-root'], 'host-dir');
      expect(fixture.debugElement.properties['title'], 'comp');
    });

    test('setInput sets the component and its host directives', () {
      final ref = TestBed.createComponent(RootCompNgDef).componentRef;
      ref.setInput('aliased', 1);
      expect(ref.instance.aliased(), 1);
      expect(ref.injector.get<RootInputDir>(RootInputDir).value, 1);
    });

    test('can inject and be injected', () {
      final ref = TestBed.createComponent(InjectsCompNgDef).componentRef;
      expect(ref.injector.get<InjectsCompDir>(InjectsCompDir).host, same(ref.instance));
    });
  });
}
