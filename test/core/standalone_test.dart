// Port of angular/packages/core/test/acceptance/standalone_spec.ts, without
// its NgModules. The unknown elements it warns about are errors of the
// compiler (NG8001, see semantic_checks_test.dart).
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'standalone_test.ngx.dart';

@Component(
    selector: 'tree-cmp',
    template: '({{ level }})<ng-template [ngIf]="level > 0"><tree-cmp [level]="level - 1"></tree-cmp></ng-template>',
    imports: [NgIf, TreeCmp])
class TreeCmp {
  @Input()
  int level = 0;
}

@Component(template: '<tree-cmp [level]="3"></tree-cmp>', imports: [TreeCmp])
class TreeApp {}

@Component(selector: 'cmp-a', template: '<ng-template [ngIf]="false"><cmp-c></cmp-c></ng-template>A', imports: [NgIf, CmpC])
class CmpA {}

@Component(selector: 'cmp-b', template: '(<cmp-a></cmp-a>)B', imports: [CmpA])
class CmpB {}

@Component(selector: 'cmp-c', template: '(<cmp-b></cmp-b>)C', imports: [CmpB])
class CmpC {}

class Service {
  Service([this.value = 'Service']);
  final String value;
}

@Component(selector: 'inner-cmp', template: 'Inner({{ service.value }})')
class InnerCmp {
  final Service service = inject<Service>(Service);
}

@Component(template: '<ng-template #insert></ng-template>')
class InsertApp {
  final Injector injector = inject<Injector>(Injector);
  final EnvironmentInjector environmentInjector = inject<EnvironmentInjector>(EnvironmentInjector);
  @ViewChild('insert', read: ViewContainerRef)
  late ViewContainerRef container;
}

@Directive(selector: '[red]', host: {'[attr.red]': 'true'})
class RedDirective {}

@Pipe('blue')
class BluePipe implements PipeTransform {
  String transform(String value) => 'blue';
}

const List<Object> directiveAndPipe = [RedDirective, BluePipe];

@Component(template: "<div red>{{ '' | blue }}</div>", imports: [
  [
    RedDirective,
    [BluePipe]
  ]
])
class NestedImports {}

@Component(template: "<div red>{{ '' | blue }}</div>", imports: [directiveAndPipe])
class ConstantImports {}

@Component(selector: 'test-red', template: 'red(<ng-content></ng-content>)')
class RedComponent {}

@Component(selector: 'test-blue', template: 'blue(<ng-content></ng-content>)')
class BlueComponent {}

const List<Object> blueA = [BlueComponent], blueB = [BlueComponent];

@Component(
    template: '<test-red><test-blue>orange</test-blue></test-red>',
    imports: [RedComponent, RedComponent, blueA, blueB])
class DuplicateImports {}

void main() {
  registerTestBedHooks(setUp, tearDown);

  SElement render(ComponentDef<Object> def) =>
      (TestBed.createComponent(def)..detectChanges()).nativeElement as SElement;

  test('a component may render itself', () {
    expect(render(TreeAppNgDef).textContent, '(3)(2)(1)(0)');
  });

  test('components may import each other', () {
    expect(render(CmpCNgDef).textContent, '((A)B)C');
  });

  group('a component inserted dynamically', () {
    String insert({required bool withInjector}) {
      TestBed.configureTestingModule(providers: [ClassProvider(Service, () => Service())]);
      final fixture = TestBed.createComponent(InsertAppNgDef)..detectChanges();
      final app = fixture.componentInstance;
      app.container.createComponent(InnerCmpNgDef,
          injector: withInjector
              ? Injector.create(providers: [ValueProvider(Service, Service('node'))], parent: app.injector)
              : null,
          environmentInjector:
              createEnvironmentInjector([ValueProvider(Service, Service('environment'))], app.environmentInjector));
      fixture.detectChanges();
      return (fixture.nativeElement as SElement).textContent;
    }

    test('asks its injector before its environment', () {
      expect(insert(withInjector: true), 'Inner(node)');
    });

    test('asks its environment', () {
      expect(insert(withInjector: false), 'Inner(environment)');
    });
  });

  test('imports may be nested lists and constants', () {
    for (final def in <ComponentDef<Object>>[NestedImportsNgDef, ConstantImportsNgDef]) {
      expect(outerHtmlOf(render(def)), contains('<div red="true">blue</div>'));
    }
  });

  test('imports may repeat a component', () {
    expect(outerHtmlOf(render(DuplicateImportsNgDef)),
        contains('<test-red>red(<test-blue>blue(orange)</test-blue>)</test-red>'));
  });
}
