// Components of the host directive specs (port of angular/packages/core/test/
// acceptance/host_directives_spec.ts and create_component_spec.ts).
import 'package:ngx_next/core.dart';

final List<String> logs = [];
const token = InjectionToken<String>('token');
const otherToken = InjectionToken<String>('otherToken');

// ----- application order

@Directive(host: {'class': 'leaf', 'id': 'leaf-id'}, providers: [ValueProvider(token, 'leaf value')])
class Chain13 {
  Chain13() {
    logs.add('Chain1 - level 3 ${inject<String>(token)}');
  }
}

@Directive(hostDirectives: [Chain13])
class Chain12 {
  Chain12() {
    logs.add('Chain1 - level 2');
  }
}

@Directive(hostDirectives: [Chain12])
class Chain1 {
  Chain1() {
    logs.add('Chain1 - level 1');
  }
}

@Directive(host: {'class': 'middle', 'id': 'middle-id'}, providers: [ValueProvider(token, 'middle value')])
class Chain2 {
  Chain2() {
    logs.add('Chain2');
  }
}

@Component(
  selector: 'my-comp',
  host: {'class': 'host', 'id': 'host-id'},
  template: '',
  hostDirectives: [Chain1, Chain2],
  providers: [ValueProvider(token, 'host value')],
)
class ChainComp {
  ChainComp() {
    logs.add('ChainComp');
  }
}

@Directive()
class SelectorMatchedHostDir {
  SelectorMatchedHostDir() {
    logs.add('SelectorMatchedHostDir');
  }
}

@Directive(selector: '[selector-matched-dir]', hostDirectives: [SelectorMatchedHostDir])
class SelectorMatchedDir {
  SelectorMatchedDir() {
    logs.add('SelectorMatchedDir');
  }
}

@Component(
    selector: 'chain-app',
    imports: [ChainComp, SelectorMatchedDir],
    template: '<my-comp selector-matched-dir></my-comp>')
class ChainApp {}

@Directive()
class HostGrandparent {
  HostGrandparent() {
    logs.add('HostGrandparent');
  }
}

@Directive(hostDirectives: [HostGrandparent], host: {'data-base': 'grandparent', '[title]': 'title'})
class Grandparent {
  String title = 'inherited';
}

@Directive()
class HostParent {
  HostParent() {
    logs.add('HostParent');
  }
}

@Directive(hostDirectives: [HostParent])
class Parent extends Grandparent {}

@Directive()
class HostOwn {
  HostOwn() {
    logs.add('HostOwn');
  }
}

@Directive(selector: '[inheriting]', hostDirectives: [HostOwn, HostParent])
class Inheriting extends Parent {
  Inheriting() {
    logs.add('Inheriting');
  }
}

@Component(selector: 'inheriting-app', imports: [Inheriting], template: '<div inheriting></div>')
class InheritingApp {}

// ----- hooks

abstract class LogsHooks implements OnChanges, OnInit, AfterViewInit {
  String get name;

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) =>
      changes.forEach((k, c) => logs.add('$name - $k: ${c.currentValue}'));

  @override
  void ngOnInit() => logs.add('$name - ngOnInit');

  @override
  void ngAfterViewInit() => logs.add('$name - ngAfterViewInit');
}

@Directive()
class HookHostDir extends LogsHooks {
  @Input()
  Object? value;
  @override
  String get name => 'HookHostDir';
}

@Component(
  selector: 'hook-comp',
  template: '',
  hostDirectives: [
    HostDirective(HookHostDir, inputs: ['value: some'])
  ],
)
class HookComp extends LogsHooks {
  @Input()
  Object? some;
  @override
  String get name => 'HookComp';
}

@Directive(selector: '[hook-dir]')
class HookDir extends LogsHooks {
  @Input()
  Object? some;
  @override
  String get name => 'HookDir';
}

@Component(
    selector: 'hook-app', imports: [HookComp, HookDir], template: '<hook-comp hook-dir [some]="value()"></hook-comp>')
class HookApp {
  final value = signal('hello');
}

// ----- host bindings

@Directive(host: {'host-dir-attr': 'true', '[class.a]': 'true', '[title]': "'host-dir'", '(click)': 'onClick()'})
class BindingHostDir {
  void onClick() => logs.add('BindingHostDir');
}

@Component(
  selector: 'binding-comp',
  template: '',
  host: {'[class.b]': 'true', '[title]': "'comp'", '(click)': 'onClick()'},
  hostDirectives: [BindingHostDir],
)
class BindingComp {
  void onClick() => logs.add('BindingComp');
}

@Component(selector: 'binding-app', imports: [BindingComp], template: '<binding-comp></binding-comp>')
class BindingApp {}

// ----- dependency injection

@Directive()
class InjectsHostDir {
  final InjectsHost host = inject<InjectsHost>(InjectsHost);
}

@Directive(selector: '[injects-host]', hostDirectives: [InjectsHostDir])
class InjectsHost {}

@Directive()
class InjectsCompDir {
  final InjectsComp host = inject<InjectsComp>(InjectsComp);
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
}

@Component(selector: 'injects-comp', template: '', hostDirectives: [InjectsCompDir])
class InjectsComp {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
}

@Component(
  selector: 'injects-app',
  imports: [InjectsHost, InjectsComp],
  template: '<div injects-host></div><injects-comp></injects-comp>',
)
class InjectsApp {
  final dir = viewChild<InjectsHostDir>(InjectsHostDir);
  final host = viewChild<InjectsHost>(InjectsHost);
  final compDir = viewChild<InjectsCompDir>(InjectsCompDir);
  final comp = viewChild<InjectsComp>(InjectsComp);
}

@Directive()
class CyclicHostDir {
  final CyclicComp host = inject<CyclicComp>(CyclicComp);
}

@Component(selector: 'cyclic-comp', template: '', hostDirectives: [CyclicHostDir])
class CyclicComp {
  final CyclicHostDir dir = inject<CyclicHostDir>(CyclicHostDir);
}

@Component(selector: 'cyclic-app', imports: [CyclicComp], template: '<cyclic-comp></cyclic-comp>')
class CyclicApp {}

@Directive(providers: [ValueProvider(token, 'host dir'), ValueProvider(otherToken, 'other')])
class ProvidingHostDir {
  final String tokenValue = inject<String>(token);
  final String? viewValue = inject<String?>(viewToken, optional: true);
}

const viewToken = InjectionToken<String>('viewToken');

@Component(
  selector: 'providing-comp',
  template: '',
  hostDirectives: [ProvidingHostDir],
  providers: [ValueProvider(token, 'comp')],
  viewProviders: [ValueProvider(viewToken, 'view')],
)
class ProvidingComp {
  final ProvidingHostDir dir = inject<ProvidingHostDir>(ProvidingHostDir);
  final String tokenValue = inject<String>(token);
  final String other = inject<String>(otherToken);
  final String? viewValue = inject<String?>(viewToken, optional: true);
}

@Component(selector: 'providing-app', imports: [ProvidingComp], template: '<providing-comp></providing-comp>')
class ProvidingApp {
  final comp = viewChild<ProvidingComp>(ProvidingComp);
}

// ----- inputs and outputs

@Directive(exportAs: 'ioHostDir')
class IoHostDir {
  @Input()
  String color = '';
  @Input('publicSize')
  String size = '';
  final label = input<String>('');
  final opened = output<String>();
  final closed = output<String>(alias: 'publicClosed');
  final hidden = output<String>();
}

@Directive(
  selector: '[io-dir]',
  hostDirectives: [
    HostDirective(IoHostDir,
        inputs: ['color', 'publicSize: dirSize', 'label: dirLabel'], outputs: ['opened', 'publicClosed: dirClosed'])
  ],
)
class IoDir {
  @Input()
  String color = '';
}

@Component(
  selector: 'io-app',
  imports: [IoDir],
  template: '<div io-dir #ref="ioHostDir" [color]="color" dirSize="big" [dirLabel]="label()" '
      '(opened)="log(\'opened\', \$event)" (dirClosed)="log(\'closed\', \$event)"></div>{{ ref.color }}',
)
class IoApp {
  String color = 'red';
  final label = signal('one');
  final hostDir = viewChild<IoHostDir>(IoHostDir);
  final dir = viewChild<IoDir>(IoDir);
  void log(String name, Object? value) => logs.add('$name $value');
}

// ----- de-duplication

@Directive(selector: '[dup]')
class Dup {
  static int created = 0;
  Dup() {
    created++;
  }
  @Input()
  String value = '';
  @Input()
  String other = '';
}

@Directive(hostDirectives: [
  HostDirective(Dup, inputs: ['value'])
])
class DupChain {}

@Directive(selector: '[twice]', hostDirectives: [
  DupChain,
  HostDirective(Dup, inputs: ['value', 'other'])
])
class DupTwice {}

@Directive(selector: '[dup]', hostDirectives: [Dup])
class DupSelector {}

@Component(
  selector: 'dup-app',
  imports: [Dup, DupTwice, DupSelector],
  template: '<div twice [value]="\'v\'" [other]="\'o\'"></div><div dup [value]="\'v\'" [other]="\'o\'"></div>',
)
class DupApp {
  final dups = viewChildren<Dup>(Dup);
}

// ----- components created outside a template

@Directive()
class RootHostDir implements OnChanges {
  @Input()
  Object? value;
  final changed = output<Object?>();
  final List<SimpleChange> changes = [];

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) => this.changes.addAll(changes.values);
}

@Directive(selector: '[attached]', hostDirectives: [
  HostDirective(RootHostDir, inputs: ['value: attachedValue'], outputs: ['changed'])
])
class AttachedDir implements OnDestroy {
  @Input()
  Object? value;
  final changed = output<Object?>();

  @override
  void ngOnDestroy() => logs.add('AttachedDir destroyed');
}

@Directive(host: {'data-root': 'host-dir', '[title]': "'host-dir'"})
class RootInputDir implements OnInit {
  RootInputDir() {
    logs.add('RootInputDir');
  }
  @Input()
  Object? value;

  @override
  void ngOnInit() => logs.add('RootInputDir init');
}

@Component(
  selector: 'root-comp.some-class[data-kind=root]',
  template: '{{ value() }}|{{ plain }}|{{ two() }}',
  changeDetection: ChangeDetectionStrategy.onPush,
  host: {'[title]': "'comp'"},
  hostDirectives: [
    HostDirective(RootInputDir, inputs: ['value: aliased'])
  ],
)
class RootComp implements OnInit {
  RootComp() {
    logs.add('RootComp');
  }
  final value = input<Object?>(null);
  final aliased = input<Object?>(null);
  @Input()
  Object? plain;
  final two = model<String>('');
  final event = output<int>();

  @override
  void ngOnInit() => logs.add('RootComp init');
}

@Component(selector: 'projecting-comp', template: '<ng-content></ng-content>|<ng-content select="x"></ng-content>')
class ProjectingComp {
  final String? tokenValue = inject<String?>(token, optional: true);
}

@Component(selector: 'vcr-host', template: '')
class VcrHost {
  final ViewContainerRef vcr = inject<ViewContainerRef>(ViewContainerRef);
}

@Directive(selector: '[nested]')
class NestedDir extends LogsHooks implements AfterContentInit {
  @Input()
  String nested = '';
  @override
  String get name => nested;

  @override
  void ngAfterContentInit() => logs.add('$name - ngAfterContentInit');
}

@Component(
  selector: 'nested-app',
  imports: [NestedDir, HookComp],
  template: '<div nested="a"><ng-container nested="b"><hook-comp nested="c"></hook-comp></ng-container></div>'
      '<div nested="d"></div>',
)
class NestedApp {}
