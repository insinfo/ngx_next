// Port of angular/packages/core/test/acceptance/di_spec.ts (the injection of
// directives, and the options of the lookups). What depends on NgModules is
// left out; `HostAttributeToken` replaces `@Attribute`.
//
// The `Probe` classes evaluate [probe] when they are created, so that one
// template serves several lookups.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'di_test.ngx.dart';

final List<String> log = [];

/// Evaluated in the injection context of the [ProbeDir] and [ProbeComp].
Object? Function() probe = () => null;

@Directive(selector: '[probe]', exportAs: 'probe')
class ProbeDir {
  final Injector injector = inject<Injector>(Injector);
  final Object? value = probe();
}

@Component(selector: 'probe-comp', template: '...', changeDetection: ChangeDetectionStrategy.eager, providers: [ValueProvider('token', 'CHILD')])
class ProbeComp {
  final Injector injector = inject<Injector>(Injector);
  final Object? value = probe();
}

// ----- directive injection -------------------------------------------------

@Directive(selector: '[dirB]', exportAs: 'dirB')
class DirB {
  DirB() {
    log.add(value);
    number = ++count;
  }
  static int count = 0;
  late final int number;
  @Input()
  String value = 'DirB';
}

@Directive(selector: '[dirA]', exportAs: 'dirA')
class DirA {
  DirA(this.dirB) {
    log.add('DirA (dep: ${dirB.value})');
  }
  final DirB dirB;
  final ViewContainerRef vcr = inject<ViewContainerRef>(ViewContainerRef);
  String value = 'DirA';
}

@Directive(selector: '[dirC]', exportAs: 'dirC')
class DirC {
  DirC(this.dirA, this.dirB) {
    log.add('DirC (deps: ${dirA.value} and ${dirB.value})');
  }
  final DirA dirA;
  final DirB dirB;
  String get value => dirA.value + dirB.value;
}

@Component(selector: 'needs-c', changeDetection: ChangeDetectionStrategy.eager, template: '')
class NeedsC {
  NeedsC(DirC dirC) {
    log.add('Comp (dep: ${dirC.value})');
  }
}

@Component(
    template: '<div dirB value="outer"><p dirA><span dirB dirC #dir="dirC">{{ dir.value }}</span></p></div>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [DirA, DirB, DirC])
class IntraView {}

@Component(template: '<needs-c dirC dirA dirB></needs-c>', changeDetection: ChangeDetectionStrategy.eager, imports: [NeedsC, DirA, DirB, DirC])
class DependencyOrder {}

@Component(template: '<p dirB></p><p dirA></p>', changeDetection: ChangeDetectionStrategy.eager, imports: [DirA, DirB])
class SiblingDeps {}

@Component(template: '<p dirA dirB *ngFor="let i of array"></p>', changeDetection: ChangeDetectionStrategy.eager, imports: [DirA, DirB, NgFor])
class InLoop {
  final List<int> array = [1, 2, 3];
}

@Directive(selector: '[mixedDeps]')
class MixedDeps {
  MixedDeps(DirB dirB, MixedApp app) {
    log.add('Mixed (deps: ${dirB.value} and ${app.value})');
  }
}

@Component(template: '<p mixedDeps dirB></p>', changeDetection: ChangeDetectionStrategy.eager, imports: [MixedDeps, DirB])
class MixedApp {
  String value = 'App';
}

@Component(selector: 'peer-comp', template: '<p dirA #dir="dirA" dirB>{{ dir.dirB.number }}</p>', changeDetection: ChangeDetectionStrategy.eager, imports: [DirA, DirB])
class PeerComp {}

@Component(template: '<peer-comp dirB></peer-comp>', changeDetection: ChangeDetectionStrategy.eager, imports: [PeerComp, DirB])
class PeerApp {}

@Component(selector: 'uses-host', template: '<p dirA #dir="dirA">{{ dir.dirB.value }}</p>', changeDetection: ChangeDetectionStrategy.eager, imports: [DirA])
class UsesHost {}

@Component(
    template: '<uses-host dirB></uses-host><uses-host dirB></uses-host>', changeDetection: ChangeDetectionStrategy.eager, imports: [UsesHost, DirB])
class OnHosts {}

@Component(template: '''
<div dirB>
  <ng-container *ngIf="showing()"><ng-container *ngIf="showing()"><p dirA #dir="dirA">{{ dir.dirB.value }}</p>
  </ng-container></ng-container>
</div>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [DirA, DirB, NgIf])
class InEmbeddedViews {
  final WritableSignal<bool> showing = signal(false);
}

@Directive(selector: '[inserts]')
class Inserts {
  final ViewContainerRef vcr = inject<ViewContainerRef>(ViewContainerRef);
  @Input()
  TemplateRef<Object?>? inserts;
  void create() => vcr.createEmbeddedView(inserts!, const <String, Object?>{});
}

@Component(template: '''
<div dirB value="declaration"><ng-template #foo><p dirA #dir="dirA">{{ dir.dirB.value }}</p></ng-template></div>
<div dirB value="insertion"><i [inserts]="foo"></i></div>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [DirA, DirB, Inserts])
class Transplanted {
  @ViewChild(Inserts)
  late Inserts inserts;
}

@Component(selector: 'projector', changeDetection: ChangeDetectionStrategy.eager, template: '<ng-content></ng-content>')
class Projector {}

@Component(template: '''
<projector><div dirB><ng-container #origin></ng-container><ng-container #withDir dirA></ng-container></div></projector>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Projector, DirA, DirB])
class ProjectedParent {
  @ViewChild('origin', read: ViewContainerRef, static: true)
  late ViewContainerRef origin;
  @ViewChild('withDir', read: ViewContainerRef, static: true)
  late ViewContainerRef withDir;
}

@Directive(selector: '[injectsItself]')
class InjectsItself {
  InjectsItself(InjectsItself _);
}

@Component(template: '<p injectsItself></p>', changeDetection: ChangeDetectionStrategy.eager, imports: [InjectsItself])
class SelfInjection {}

// ----- lookups of a component and of directives ----------------------------

@Component(template: '<probe-comp></probe-comp>', imports: [ProbeComp], changeDetection: ChangeDetectionStrategy.eager, providers: [ValueProvider('token', 'PARENT')])
class ParentOfProbe {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  final ElementRef<Object> element = inject<ElementRef<Object>>(ElementRef);
  @ViewChild(ProbeComp)
  ProbeComp? child;
}

@Component(
    template: '<div parent><probe-comp *ngIf="true"></probe-comp></div>',
    imports: [ProbeComp, NgIf, ParentDir],
    changeDetection: ChangeDetectionStrategy.eager,
    providers: [ValueProvider('token', 'PARENT')])
class ParentOfEmbeddedProbe {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  @ViewChild(ProbeComp)
  ProbeComp? child;
}

@Directive(selector: '[parent]')
class ParentDir {
  final ElementRef<Object> element = inject<ElementRef<Object>>(ElementRef);
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
}

@Component(template: '<div parent>parent <span probe>child</span></div>', changeDetection: ChangeDetectionStrategy.eager, imports: [ParentDir, ProbeDir])
class NestedDirs {
  @ViewChild(ParentDir)
  late ParentDir parent;
  @ViewChild(ProbeDir)
  late ProbeDir child;
}

@Component(template: '<ng-template probe></ng-template>', changeDetection: ChangeDetectionStrategy.eager, imports: [ProbeDir])
class OnTemplate {
  @ViewChild(ProbeDir)
  late ProbeDir child;
}

@Component(selector: '[inTemplate]', template: '<ng-template probe></ng-template>', changeDetection: ChangeDetectionStrategy.eager, imports: [ProbeDir])
class InTemplateComp {}

@Component(template: '<p probe></p>', changeDetection: ChangeDetectionStrategy.eager, imports: [ProbeDir])
class OnElement {
  @ViewChild(ProbeDir)
  late ProbeDir child;
}

@Component(template: '<p dirB></p><p probe></p>', changeDetection: ChangeDetectionStrategy.eager, imports: [ProbeDir, DirB])
class NextToDirB {
  @ViewChild(ProbeDir)
  late ProbeDir child;
}

@Component(template: '<div dirB><p probe></p></div>', changeDetection: ChangeDetectionStrategy.eager, imports: [ProbeDir, DirB])
class BelowDirB {
  @ViewChild(ProbeDir)
  late ProbeDir child;
}

@Component(template: '<div dirB><p *ngIf="showing()" probe></p></div>', changeDetection: ChangeDetectionStrategy.eager, imports: [ProbeDir, DirB, NgIf])
class EmbeddedBelowDirB {
  final WritableSignal<bool> showing = signal(false);
  @ViewChild(DirB)
  late DirB dirB;
  @ViewChild(ProbeDir)
  ProbeDir? child;
}

// ----- providers and viewProviders -----------------------------------------

@Component(
    selector: 'view-providing',
    template: '{{ blah }}|{{ foo }}|{{ bar }}',
    providers: [ValueProvider('Blah', 'Blah as Provider')],
    changeDetection: ChangeDetectionStrategy.eager,
    viewProviders: [ValueProvider('Foo', 'Foo as ViewProvider'), ValueProvider('Bar', 'Bar as ViewProvider')])
class ViewProviding {
  final String blah = inject<String>('Blah');
  final String foo = inject<String>('Foo');
  final Object? bar = probe();
}

@Component(
    selector: 'providing-parent',
    template: '<ng-content></ng-content>',
    providers: [ValueProvider('Bar', 'Bar as Provider')],
    changeDetection: ChangeDetectionStrategy.eager,
    viewProviders: [ValueProvider('Bar', 'Bar as ViewProvider')])
class ProvidingParent {}

@Component(
    selector: 'view-providing-parent',
    template: '<ng-content></ng-content>',
    changeDetection: ChangeDetectionStrategy.eager,
    viewProviders: [ValueProvider('Bar', 'Bar as ViewProvider')])
class ViewProvidingParent {}

@Component(
    template: '<providing-parent><view-providing></view-providing></providing-parent>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [ProvidingParent, ViewProviding])
class ProvidedParentApp {}

@Component(
    template: '<view-providing-parent><view-providing></view-providing></view-providing-parent>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [ViewProvidingParent, ViewProviding])
class ViewProvidedParentApp {}

// ----- host ----------------------------------------------------------------

@Component(
    selector: 'host-views',
    template: '<p probe></p>',
    imports: [ProbeDir],
    changeDetection: ChangeDetectionStrategy.eager,
    viewProviders: [ValueProvider(String, 'Foo')])
class HostWithViewProviders {
  @ViewChild(ProbeDir)
  late ProbeDir child;
}

@Component(
    selector: 'host-providers', template: '<p probe></p>', imports: [ProbeDir], changeDetection: ChangeDetectionStrategy.eager, providers: [ValueProvider(String, 'Foo')])
class HostWithProviders {}

@Component(
    selector: 'host-embedded', template: '<ng-container *ngIf="showing()"><p probe></p></ng-container>', changeDetection: ChangeDetectionStrategy.eager, imports: [
  ProbeDir,
  NgIf
])
class HostWithEmbedded {
  final WritableSignal<bool> showing = signal(false);
}

@Component(template: '<host-views></host-views>', changeDetection: ChangeDetectionStrategy.eager, imports: [HostWithViewProviders])
class HostViewsApp {
  @ViewChild(HostWithViewProviders)
  late HostWithViewProviders comp;
}

@Component(template: '<host-providers dirB></host-providers>', changeDetection: ChangeDetectionStrategy.eager, imports: [HostWithProviders, DirB])
class HostProvidersApp {}

@Component(template: '<host-embedded dirB></host-embedded>', changeDetection: ChangeDetectionStrategy.eager, imports: [HostWithEmbedded, DirB])
class HostEmbeddedApp {
  @ViewChild(HostWithEmbedded)
  late HostWithEmbedded comp;
}

class ControlContainer {}

@Directive(selector: '[group]', providers: [ExistingProvider(ControlContainer, GroupDir)])
class GroupDir extends ControlContainer {}

@Component(
    selector: 'control-comp',
    template: '<input probe>',
    imports: [ProbeDir],
    changeDetection: ChangeDetectionStrategy.eager,
    viewProviders: [ExistingProvider(ControlContainer, GroupDir)])
class ControlComp {
  @ViewChild(ProbeDir)
  late ProbeDir control;
}

@Component(template: '<div group><control-comp></control-comp></div>', changeDetection: ChangeDetectionStrategy.eager, imports: [GroupDir, ControlComp])
class GroupApp {
  @ViewChild(GroupDir)
  late GroupDir group;
  @ViewChild(ControlComp)
  late ControlComp comp;
}

// ----- standalone injectors ------------------------------------------------

class TestA {
  TestA(this.injector);
  final String injector;
}

class TestB {
  TestB(this.a);
  final TestA? a;
}

TestA componentA() => TestA('component');

TestB createTestB() {
  final parent = Injector.create(providers: [FactoryProvider(TestA, () => TestA('standalone'))], name: 'TestA');
  return Injector.create(
      providers: [FactoryProvider(TestB, () => TestB(inject<TestA>(TestA)))], parent: parent, name: 'TestB').get(TestB);
}

TestB createOptionalTestB() => Injector.create(
    providers: [FactoryProvider(TestB, () => TestB(inject<TestA?>(TestA, optional: true)))],
    name: 'TestB').get(TestB);

@Component(
    template: '', changeDetection: ChangeDetectionStrategy.eager, providers: [FactoryProvider(TestA, componentA), FactoryProvider(TestB, createTestB)])
class StandaloneInjector {
  final TestB testB = inject<TestB>(TestB);
}

@Component(
    template: '', changeDetection: ChangeDetectionStrategy.eager, providers: [FactoryProvider(TestA, componentA), FactoryProvider(TestB, createOptionalTestB)])
class StandaloneOptionalInjector {
  final TestB testB = inject<TestB>(TestB);
}

// ----- special tokens ------------------------------------------------------

@Directive(selector: '[special]')
class Special {
  final Injector injector = inject<Injector>(Injector);
  final ElementRef<Object> element = inject<ElementRef<Object>>(ElementRef);
  final ViewContainerRef vcr = inject<ViewContainerRef>(ViewContainerRef);
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  final TemplateRef<Object?>? template = inject<TemplateRef<Object?>?>(TemplateRef, optional: true);
}

@Component(selector: 'special-comp', changeDetection: ChangeDetectionStrategy.eager, template: '<ng-content></ng-content>')
class SpecialComp {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
}

@Pipe('cdrPipe')
class CdrPipe implements PipeTransform {
  static ChangeDetectorRef? last;
  CdrPipe() {
    last = inject<ChangeDetectorRef>(ChangeDetectorRef);
  }
  Object? transform(Object? value) => value;
}

@Component(template: '''
<div special></div>
<ng-template special></ng-template>
<ng-container special></ng-container>
<special-comp special><i special></i></special-comp>
<ng-container *ngIf="showing"><b special *ngIf="showing"></b></ng-container>
<ng-template><u special></u></ng-template>
<s *ngIf="showing | cdrPipe"></s>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Special, SpecialComp, NgIf, CdrPipe])
class SpecialApp {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  final bool showing = true;
  @ViewChildren(Special)
  late QueryList<Special> all;
  @ViewChild(SpecialComp)
  late SpecialComp comp;
}

@Component(template: '<ng-template><p probe></p></ng-template>', changeDetection: ChangeDetectionStrategy.eager, imports: [ProbeDir])
class ProbeInTemplate {
  @ViewChild(TemplateRef, static: true)
  late TemplateRef<Object?> template;
  final ViewContainerRef vcr = inject<ViewContainerRef>(ViewContainerRef);
  final ViewContainerRef vcr2 = inject<ViewContainerRef>(ViewContainerRef);
  @ViewChild(ProbeDir)
  ProbeDir? child;
}

// ----- existing providers --------------------------------------------------

const InjectionToken<Object> aliasToken = InjectionToken<Object>('token');
const InjectionToken<Object> missingToken = InjectionToken<Object>('existing');

@Component(
    template: '<p probe></p>', imports: [ProbeDir], changeDetection: ChangeDetectionStrategy.eager, providers: [ExistingProvider(aliasToken, missingToken)])
class AliasesMissing {
  @ViewChild(ProbeDir)
  late ProbeDir child;
}

// ----- injectors of embedded views -----------------------------------------

const InjectionToken<String> greeting = InjectionToken<String>('greeting');

@Directive(selector: '[triggerFor]')
class MenuTrigger {
  final ViewContainerRef _vcr = inject<ViewContainerRef>(ViewContainerRef);
  @Input()
  TemplateRef<Object?>? triggerFor;
  void open(Injector? injector, [TemplateRef<Object?>? template]) =>
      _vcr.createEmbeddedView((template ?? triggerFor)!, const <String, Object?>{}, injector: injector);
}

@Directive(selector: '[menu]')
class Menu {
  final String? value = inject<String?>(greeting, optional: true);
  final String? self = inject<String?>(greeting, self: true, optional: true);
  final String? host = inject<String?>(greeting, host: true, optional: true);
  final ElementRef<Object> element = inject<ElementRef<Object>>(ElementRef);
}

@Component(
    template: '<i [triggerFor]="menu"></i><ng-template #menu><p menu></p></ng-template>', changeDetection: ChangeDetectionStrategy.eager, imports: [MenuTrigger, Menu])
class MenuApp {
  @ViewChild(MenuTrigger)
  late MenuTrigger trigger;
  @ViewChild(Menu)
  Menu? menu;
}

@Component(
    selector: 'providing-menu',
    template: '<i [triggerFor]="menu"></i><ng-template #menu><p menu></p></ng-template>',
    imports: [MenuTrigger, Menu],
    changeDetection: ChangeDetectionStrategy.eager,
    providers: [ValueProvider(greeting, 'parent')])
class ProvidingMenuApp {
  @ViewChild(MenuTrigger)
  late MenuTrigger trigger;
  @ViewChild(Menu)
  Menu? menu;
}

@Component(selector: 'menu-parent', template: '<i [triggerFor]="menu"></i><ng-template #menu><p menu></p></ng-template>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [MenuTrigger, Menu])
class MenuParent {
  @ViewChild(MenuTrigger)
  late MenuTrigger trigger;
  @ViewChild(Menu)
  Menu? menu;
}

@Component(template: '<menu-parent></menu-parent>', imports: [MenuParent], changeDetection: ChangeDetectionStrategy.eager, providers: [ValueProvider(greeting, 'grandparent')])
class MenuGrandParent {
  @ViewChild(MenuParent)
  late MenuParent parent;
}

@Component(template: '''
<i [triggerFor]="outer" #outerTrigger></i>
<ng-template #outer>
  <i [triggerFor]="middle" #middleTrigger></i>
  <ng-template #middle>
    <i [triggerFor]="inner" #innerTrigger></i>
    <ng-template #inner><p menu></p></ng-template>
  </ng-template>
</ng-template>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [MenuTrigger, Menu])
class NestedMenus {
  @ViewChild('outerTrigger', read: MenuTrigger)
  late MenuTrigger outer;
  @ViewChild('middleTrigger', read: MenuTrigger)
  late MenuTrigger middle;
  @ViewChild('innerTrigger', read: MenuTrigger)
  late MenuTrigger inner;
  @ViewChild(Menu)
  Menu? menu;
}

@Component(
    template: '<i [triggerFor]="t"></i><ng-template #t><providing-menu></providing-menu></ng-template>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [MenuTrigger, ProvidingMenuApp])
class WrapperApp {
  @ViewChild(MenuTrigger)
  late MenuTrigger trigger;
  @ViewChild(ProvidingMenuApp)
  late ProvidingMenuApp wrapper;
}

@Component(selector: 'menu-child', template: '<p menu></p>', changeDetection: ChangeDetectionStrategy.eager, imports: [Menu])
class MenuChild {
  @ViewChild(Menu)
  late Menu menu;
}

@Component(
    selector: 'view-menu-child',
    template: '<p menu></p>',
    imports: [Menu],
    changeDetection: ChangeDetectionStrategy.eager,
    viewProviders: [ValueProvider(greeting, 'child-view')])
class ViewMenuChild {
  @ViewChild(Menu)
  late Menu menu;
}

@Component(template: '''
<i [triggerFor]="t"></i><ng-template #t><menu-child></menu-child><view-menu-child></view-menu-child></ng-template>
''', imports: [MenuTrigger, MenuChild, ViewMenuChild], changeDetection: ChangeDetectionStrategy.eager, providers: [ValueProvider(greeting, 'outer')])
class MenuChildrenApp {
  @ViewChild(MenuTrigger)
  late MenuTrigger trigger;
  @ViewChild(MenuChild)
  late MenuChild child;
  @ViewChild(ViewMenuChild)
  late ViewMenuChild viewChild;
}

@Directive(selector: '[provideToken]', providers: [ValueProvider(greeting, 'directive')])
class ProvideToken {}

@Component(template: '''
<i [triggerFor]="inside" #insideTrigger></i>
<ng-template #inside><section provideToken><b><p menu></p></b></section></ng-template>
<section provideToken><i [triggerFor]="outside" #outsideTrigger></i>
<ng-template #outside><p menu></p></ng-template></section>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [MenuTrigger, Menu, ProvideToken])
class Precedence {
  @ViewChild('insideTrigger', read: MenuTrigger)
  late MenuTrigger inside;
  @ViewChild('outsideTrigger', read: MenuTrigger)
  late MenuTrigger outside;
  @ViewChildren(Menu)
  late QueryList<Menu> menus;
}

@Component(template: '''
<ng-template #declared><p menu></p></ng-template><section provideToken><i [triggerFor]="declared"></i></section>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [MenuTrigger, Menu, ProvideToken])
class InsertedElsewhere {
  @ViewChild(MenuTrigger)
  late MenuTrigger trigger;
  @ViewChild(Menu)
  Menu? menu;
}

// ----- cycles --------------------------------------------------------------

class CycleA {
  CycleA(CycleB _);
}

class CycleB {
  CycleB(CycleC _);
}

class CycleC {
  CycleC(CycleA _);
}

const List<Object> _noProviders = [];

void main() {
  registerTestBedHooks(setUp, tearDown);
  setUp(() {
    log.clear();
    DirB.count = 0;
    probe = () => null;
  });

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();
  String text(ComponentFixture<Object?> fixture, String selector) => [
        for (final e in querySelectorAll(fixture.nativeElement, selector)) (e as SElement).textContent.trim()
      ].join(',');
  Matcher throwsMessage(String message) => throwsA(predicate((e) => '$e'.contains(message), 'contains $message'));

  group('directives are injected', () {
    test('from the elements of the view', () => expect(text(create(IntraViewNgDef), 'span'), 'DirADirB'));

    test('in the order of their dependencies, before the component', () {
      create(DependencyOrderNgDef);
      expect(log, ['DirB', 'DirA (dep: DirB)', 'DirC (deps: DirA and DirB)', 'Comp (dep: DirADirB)']);
    });

    test('from the environment when no element has them', () {
      expect(() => create(SiblingDepsNgDef), throwsMessage('NG0201: No provider found for `DirB`'));
      log.clear();
      TestBed.resetTestingModule();
      TestBed.configureTestingModule(providers: [FactoryProvider(DirB, () => DirB()..value = 'module')]);
      create(SiblingDepsNgDef);
      expect(log, contains('DirA (dep: module)'));
    });

    test('in a loop', () {
      create(InLoopNgDef);
      expect(log, [for (var i = 0; i < 3; i++) ...['DirB', 'DirA (dep: DirB)']]);
    });

    test('with the component of the template', () {
      create(MixedAppNgDef);
      expect(log, ['DirB', 'Mixed (deps: DirB and App)']);
    });

    test('from the element rather than from its parents', () => expect(text(create(PeerAppNgDef), 'p'), '2'));

    test('from the host elements of components', () => expect(text(create(OnHostsNgDef), 'p'), 'DirB,DirB'));

    test('in embedded views', () {
      final fixture = create(InEmbeddedViewsNgDef);
      fixture.componentInstance.showing.set(true);
      fixture.detectChanges();
      expect(text(fixture, 'p'), 'DirB');
    });

    test('where the template is declared, not where it is inserted', () {
      final fixture = create(TransplantedNgDef);
      fixture.componentInstance.inserts.create();
      fixture.detectChanges();
      expect(text(fixture, 'p'), 'declaration');
    });

    test('in components created in a container of a projected element', () {
      final c = TestBed.createComponent(ProjectedParentNgDef).componentInstance;
      probe = () => [inject<DirB?>(DirB, optional: true) != null, inject<DirA?>(DirA, optional: true) != null];
      expect(c.origin.createComponent(ProbeCompNgDef).instance.value, [true, false]);
      // The component is a sibling of the container, not its child.
      expect(c.withDir.createComponent(ProbeCompNgDef).instance.value, [true, false]);
    });

    test('but not in themselves', () {
      expect(
          () => create(SelfInjectionNgDef),
          throwsMessage('NG0200: Circular dependency detected for `InjectsItself`. '
              'Path: InjectsItself -> InjectsItself.'));
    });
  });

  test('a standalone injector does not see the element injector creating it', () {
    expect(create(StandaloneInjectorNgDef).componentInstance.testB.a!.injector, 'standalone');
    TestBed.resetTestingModule();
    TestBed.configureTestingModule(providers: [FactoryProvider(TestA, () => TestA('module'))]);
    expect(create(StandaloneOptionalInjectorNgDef).componentInstance.testB.a, isNull);
  });

  group('optional', () {
    test('gives null', () {
      probe = () => inject<DirB?>(DirB, optional: true);
      expect(create(OnElementNgDef).componentInstance.child.value, isNull);
      expect(create(NextToDirBNgDef).componentInstance.child.value, isNull);
      probe = () => inject<DirB?>(DirB, optional: true, self: true);
      expect(create(BelowDirBNgDef).componentInstance.child.value, isNull);
      const missing = InjectionToken<String>('non-existing');
      probe = () => inject<Injector>(Injector).get<String?>(missing, optional: true, host: true) ?? 'default';
      expect(create(OnElementNgDef).componentInstance.child.value, 'default');
    });

    test('is required otherwise', () {
      probe = () => inject<DirB>(DirB);
      expect(() => create(OnElementNgDef), throwsMessage('NG0201: No provider found for `DirB`'));
      expect(() => create(NextToDirBNgDef), throwsMessage('NG0201: No provider found for `DirB`'));
    });
  });

  test('self looks in the element only', () {
    probe = () => inject<DirB>(DirB, self: true);
    expect(() => create(BelowDirBNgDef), throwsMessage('NG0201: No provider for DirB found in NodeInjector'));
  });

  group('skipSelf', () {
    test('of providers and of Injector', () {
      probe = () => [
            inject<String>('token'),
            inject<String>('token', skipSelf: true),
            inject<Injector>(Injector).get<String>('token', skipSelf: true),
            inject<Injector>(Injector, skipSelf: true).get<String>('token'),
          ];
      const expected = ['CHILD', 'PARENT', 'PARENT', 'PARENT'];
      expect(create(ParentOfProbeNgDef).componentInstance.child!.value, expected);
      expect(create(ParentOfEmbeddedProbeNgDef).componentInstance.child!.value, expected);
      TestBed.resetTestingModule();
      TestBed.configureTestingModule(providers: [const ValueProvider('token', 'MODULE')]);
      expect(create(ProbeCompNgDef).componentInstance.value, ['CHILD', 'MODULE', 'MODULE', 'MODULE']);
    });

    test('of Injector, up to the host', () {
      probe = () => inject<Injector>(Injector, skipSelf: true, host: true);
      for (final def in <ComponentDef<Object?>>[ProbeCompNgDef, ParentOfProbeNgDef]) {
        expect(() => create(def), throwsMessage('NG0201: No provider for Injector found in NodeInjector'));
      }
      probe = () => inject<Injector?>(Injector, skipSelf: true, host: true, optional: true);
      expect(create(ParentOfProbeNgDef).componentInstance.child!.value, isNull);
    });

    test('of ElementRef', () {
      probe = () => inject<ElementRef<Object>>(ElementRef, skipSelf: true).nativeElement;
      final parent = create(ParentOfProbeNgDef).componentInstance;
      expect(parent.child!.value, same(parent.element.nativeElement));
      final nested = create(NestedDirsNgDef).componentInstance;
      expect(nested.child.value, same(nested.parent.element.nativeElement));
      final embedded = create(ParentOfEmbeddedProbeNgDef);
      expect((embedded.componentInstance.child!.value! as SElement).tagName, 'div');
      // Without a parent, the lookup goes on in the environment.
      TestBed.resetTestingModule();
      TestBed.configureTestingModule(providers: [const ValueProvider(ElementRef, ElementRef<Object>('MODULE'))]);
      expect(create(ProbeCompNgDef).componentInstance.value, 'MODULE');
    });

    test('of ViewContainerRef', () {
      for (final host in [false, true]) {
        probe = () => inject<ViewContainerRef>(ViewContainerRef, skipSelf: true, host: host).element.nativeElement;
        final nested = create(NestedDirsNgDef).componentInstance;
        expect(nested.child.value, same(nested.parent.element.nativeElement));
      }
      probe = () => inject<ViewContainerRef>(ViewContainerRef, skipSelf: true).element.nativeElement;
      expect((create(ParentOfEmbeddedProbeNgDef).componentInstance.child!.value! as SElement).tagName, 'div');
      expect(() => create(ProbeCompNgDef), throwsMessage('NG0201: No provider found for `ViewContainerRef`'));
    });

    test('of ChangeDetectorRef', () {
      probe = () => inject<ChangeDetectorRef>(ChangeDetectorRef, skipSelf: true);
      final nested = create(NestedDirsNgDef).componentInstance;
      expect(nested.child.value, nested.parent.cdr);
      final parent = create(ParentOfProbeNgDef).componentInstance;
      expect(parent.child!.value, parent.cdr);
      expect(() => create(ProbeCompNgDef), throwsMessage('NG0201: No provider found for `ChangeDetectorRef`'));
    });

    test('of TemplateRef', () {
      probe = () => inject<TemplateRef<Object?>>(TemplateRef, skipSelf: true);
      expect(() => create(OnTemplateNgDef), throwsMessage('NG0201: No provider for TemplateRef found'));
      for (final host in [false, true]) {
        probe = () => inject<TemplateRef<Object?>?>(TemplateRef, skipSelf: true, optional: true, host: host);
        expect(create(OnTemplateNgDef).componentInstance.child.value, isNull);
      }
    });

    test('skips the view providers of the parents', () {
      probe = () => inject<String>('Bar');
      expect(text(create(ProvidedParentAppNgDef), 'view-providing'),
          'Blah as Provider|Foo as ViewProvider|Bar as ViewProvider');
      probe = () => inject<String>('Bar', skipSelf: true);
      expect(text(create(ProvidedParentAppNgDef), 'view-providing'),
          'Blah as Provider|Foo as ViewProvider|Bar as Provider');
      expect(() => create(ViewProvidedParentAppNgDef), throwsMessage('NG0201: No provider found for `Bar`'));
      probe = () => inject<String?>('Bar', skipSelf: true, optional: true);
      expect(text(create(ViewProvidedParentAppNgDef), 'view-providing'), 'Blah as Provider|Foo as ViewProvider|');
    });
  });

  group('host', () {
    test('finds the view providers of the host only', () {
      probe = () => [inject<String>(String, host: true), inject<Injector>(Injector).get<String>(String, host: true)];
      expect(create(HostViewsAppNgDef).componentInstance.comp.child.value, ['Foo', 'Foo']);
      expect(() => create(HostProvidersAppNgDef), throwsMessage('NG0201: No provider for String found in NodeInjector'));
    });

    test('does not find the directives of the host', () {
      probe = () => inject<DirB>(DirB, host: true);
      final message = throwsMessage('NG0201: No provider for DirB found in NodeInjector');
      expect(() => create(HostProvidersAppNgDef), message);
      final fixture = create(HostEmbeddedAppNgDef);
      fixture.componentInstance.comp.showing.set(true);
      expect(fixture.detectChanges, message);
    });

    test('crosses embedded views', () {
      probe = () => inject<DirB>(DirB, host: true);
      final fixture = create(EmbeddedBelowDirBNgDef);
      fixture.componentInstance.showing.set(true);
      fixture.detectChanges();
      expect(fixture.componentInstance.child!.value, same(fixture.componentInstance.dirB));
    });

    test('does not find the components above the host', () {
      probe = () => inject<HostProvidersApp>(HostProvidersApp, host: true);
      expect(() => create(HostProvidersAppNgDef),
          throwsMessage('NG0201: No provider for HostProvidersApp found in NodeInjector'));
    });

    test('finds the view providers of the component with skipSelf', () {
      probe = () => inject<ControlContainer>(ControlContainer, host: true, skipSelf: true);
      final c = create(GroupAppNgDef).componentInstance;
      expect(c.comp.control.value, same(c.group));
    });

    test('and self, both optional', () {
      probe = () => [
            inject<DirB?>(DirB, self: true, optional: true),
            inject<Injector>(Injector).get<DirB?>(DirB, self: true, optional: true),
            inject<DirB?>(DirB, host: true, optional: true),
            inject<Injector>(Injector).get<DirB?>(DirB, host: true, optional: true),
          ];
      expect(create(OnElementNgDef).componentInstance.child.value, [null, null, null, null]);
    });
  });

  group('special tokens', () {
    test('belong to the element', () {
      final app = create(SpecialAppNgDef).componentInstance;
      expect(app.all, hasLength(6));
      for (final s in app.all) {
        expect(s.injector.get<ElementRef<Object>>(ElementRef).nativeElement, same(s.element.nativeElement));
        expect(s.injector.get<Injector>(Injector).get<Special>(Special), same(s));
        expect(s.vcr.element.nativeElement, same(s.element.nativeElement));
      }
      expect([for (final s in app.all) s.template != null], [false, true, false, false, false, false]);
    });

    test('ChangeDetectorRef is the one of the component, of the template otherwise', () {
      final app = create(SpecialAppNgDef).componentInstance;
      // On the host of a component it is the one of the component.
      expect([for (final s in app.all) s.cdr == app.comp.cdr], [false, false, false, true, false, false]);
      expect(app.all.first.cdr, app.cdr);
      expect(app.comp.cdr, isNot(app.cdr));
      expect(CdrPipe.last, app.cdr);
    });

    test('TemplateRef is not the one of the template around the element', () {
      probe = () => inject<TemplateRef<Object?>?>(TemplateRef, optional: true);
      final fixture = create(ProbeInTemplateNgDef);
      final c = fixture.componentInstance;
      c.vcr.createEmbeddedView(c.template, const <String, Object?>{});
      fixture.detectChanges();
      expect(c.child!.value, isNull);
      probe = () => inject<TemplateRef<Object?>>(TemplateRef);
      expect(() => c.vcr.createEmbeddedView(c.template, const <String, Object?>{}),
          throwsMessage('NG0201: No provider for TemplateRef found'));
    });

    test('the instances of ViewContainerRef share their state', () {
      final c = create(ProbeInTemplateNgDef).componentInstance;
      c.vcr.createEmbeddedView(c.template, const <String, Object?>{});
      expect([c.vcr.length, c.vcr2.length], [1, 1]);
      expect(c.vcr2.get(0), c.vcr.get(0));
      c.vcr2.remove(0);
      expect([c.vcr.length, c.vcr.get(0)], [0, null]);
    });
  });

  group('runInInjectionContext', () {
    const token = InjectionToken<String>('TOKEN', providedIn: 'root', factory: _fromRoot);
    late EnvironmentInjector environment;
    setUp(() => environment = TestBed.inject<EnvironmentInjector>(EnvironmentInjector));

    test('is reentrant, and restores the context', () {
      final child = createEnvironmentInjector([const ValueProvider(token, 'from child')], environment);
      expect(
          runInInjectionContext(environment,
              () => [inject<String>(token), runInInjectionContext(child, () => inject<String>(token)), inject<String>(token)]),
          ['from root', 'from child', 'from root']);
      expect(runInInjectionContext(environment, () => inject<Injector>(Injector)), environment.get<Injector>(Injector));
      expect(() => runInInjectionContext(environment, () => throw StateError('crashes!')), throwsStateError);
      expect(() => inject<String?>(token, optional: true), throwsMessage('NG0203'));
    });

    test('does not work with a destroyed injector', () {
      final injector = createEnvironmentInjector(_noProviders, environment)..destroy();
      expect(() => runInInjectionContext(injector, () {}), throwsMessage('NG0205'));
    });

    test('in a component', () {
      probe = () {
        final env = inject<EnvironmentInjector>(EnvironmentInjector);
        final node = inject<Injector>(Injector);
        ViewContainerRef? vcr() => inject<ViewContainerRef?>(ViewContainerRef, optional: true);
        return [
          runInInjectionContext(env, vcr) == null,
          runInInjectionContext(node, vcr) == null,
          runInInjectionContext(env, () => inject<String?>('token', optional: true)),
          runInInjectionContext(node, () => inject<String?>('token', optional: true)),
        ];
      };
      expect(create(ProbeCompNgDef).componentInstance.value, [true, false, null, 'CHILD']);
    });

    test('skipSelf and self in an environment injector', () {
      final parent = createEnvironmentInjector([const ValueProvider('t', 'parent')], environment);
      final child = createEnvironmentInjector([const ValueProvider('t', 'child')], parent);
      expect([child.get<String>('t'), child.get<String>('t', skipSelf: true)], ['child', 'parent']);
      final empty = createEnvironmentInjector(_noProviders, parent);
      expect(empty.get<String?>('t', self: true, optional: true), isNull);
      expect(() => empty.get<String>('t', self: true), throwsMessage('NG0201'));
    });
  });

  test('a missing existing provider is optional when its alias is', () {
    probe = () => inject<Object?>(aliasToken, optional: true);
    expect(create(AliasesMissingNgDef).componentInstance.child.value, isNull);
    probe = () => inject<Object>(aliasToken);
    expect(() => create(AliasesMissingNgDef), throwsMessage('NG0201: No provider found for `InjectionToken existing'));
    TestBed.resetTestingModule();
    TestBed.configureTestingModule(providers: [const ExistingProvider(aliasToken, missingToken)]);
    expect(() => create(OnElementNgDef), throwsMessage('NG0201: No provider found for `InjectionToken existing'));
    probe = () => inject<Object?>(aliasToken, optional: true);
    expect(create(OnElementNgDef).componentInstance.child.value, isNull);
  });

  group('the injector of an embedded view', () {
    final hello = Injector.create(providers: [const ValueProvider(greeting, 'injector')]);
    final empty = Injector.create(providers: const []);

    Menu menuOf(ComponentFixture<Object?> fixture, MenuTrigger trigger, Injector? injector, Menu? Function() menu) {
      trigger.open(injector);
      fixture.detectChanges();
      return menu()!;
    }

    test('provides tokens to the view, also to host lookups', () {
      final fixture = create(MenuAppNgDef);
      final c = fixture.componentInstance;
      final menu = menuOf(fixture, c.trigger, hello, () => c.menu);
      expect([menu.value, menu.self, menu.host], ['injector', null, 'injector']);
      expect((menu.element.nativeElement as SElement).tagName, 'p');
    });

    test('comes before the elements around the template', () {
      final fixture = create(ProvidingMenuAppNgDef);
      final c = fixture.componentInstance;
      expect(menuOf(fixture, c.trigger, hello, () => c.menu).value, 'injector');
      final other = create(ProvidingMenuAppNgDef);
      expect(menuOf(other, other.componentInstance.trigger, empty, () => other.componentInstance.menu).value, 'parent');
      final grand = create(MenuGrandParentNgDef);
      final parent = grand.componentInstance.parent;
      expect(menuOf(grand, parent.trigger, empty, () => parent.menu).value, 'grandparent');
      final grandHello = create(MenuGrandParentNgDef);
      final parentHello = grandHello.componentInstance.parent;
      expect(menuOf(grandHello, parentHello.trigger, hello, () => parentHello.menu).value, 'injector');
    });

    test('comes before the environment', () {
      TestBed.configureTestingModule(providers: [const ValueProvider(greeting, 'module')]);
      final fixture = create(MenuAppNgDef);
      expect(menuOf(fixture, fixture.componentInstance.trigger, empty, () => fixture.componentInstance.menu).value,
          'module');
      final other = create(MenuAppNgDef);
      expect(menuOf(other, other.componentInstance.trigger, hello, () => other.componentInstance.menu).value, 'injector');
    });

    test('is inherited by the views of nested templates', () {
      final fixture = create(NestedMenusNgDef);
      final c = fixture.componentInstance;
      c.outer.open(hello);
      fixture.detectChanges();
      c.middle.open(empty);
      fixture.detectChanges();
      expect(menuOf(fixture, c.inner, null, () => c.menu).value, 'injector');
    });

    test('comes after the elements of the view', () {
      final wrapper = create(WrapperAppNgDef);
      wrapper.componentInstance.trigger.open(hello);
      wrapper.detectChanges();
      final inner = wrapper.componentInstance.wrapper;
      expect(menuOf(wrapper, inner.trigger, null, () => inner.menu).value, 'parent');

      final fixture = create(PrecedenceNgDef);
      final c = fixture.componentInstance;
      c.inside.open(hello);
      c.outside.open(hello);
      fixture.detectChanges();
      expect([for (final m in c.menus) m.value], ['directive', 'injector']);
    });

    test('does not change what the host of a component sees', () {
      final fixture = create(MenuChildrenAppNgDef);
      final c = fixture.componentInstance;
      c.trigger.open(Injector.create(providers: const [], parent: fixture.debugElement.injector));
      fixture.detectChanges();
      expect([c.child.menu.host, c.child.menu.value], [null, 'outer']);
      expect([c.viewChild.menu.host, c.viewChild.menu.value], ['child-view', 'child-view']);
    });

    test('is used through TemplateRef, and not the place of insertion', () {
      final c = create(ProbeInTemplateNgDef).componentInstance;
      Object? value;
      probe = () => value = inject<String>(greeting);
      c.template.createEmbeddedView(const <String, Object?>{}, hello);
      expect(value, 'injector');
      final fixture = create(InsertedElsewhereNgDef);
      final inserted = fixture.componentInstance;
      expect(menuOf(fixture, inserted.trigger, null, () => inserted.menu).value, isNull);
    });
  });

  test('the cycles of an environment injector give their path', () {
    final injector = createEnvironmentInjector([
      FactoryProvider(CycleA, () => CycleA(inject<CycleB>(CycleB))),
      FactoryProvider(CycleB, () => CycleB(inject<CycleC>(CycleC))),
      FactoryProvider(CycleC, () => CycleC(inject<Injector>(Injector).get<CycleA>(CycleA))),
      const ExistingProvider('missing', 'other'),
    ], TestBed.inject<EnvironmentInjector>(EnvironmentInjector), 'Cycles');
    expect(
        () => injector.get<CycleA>(CycleA),
        throwsMessage('NG0200: Circular dependency detected for `CycleA`. Source: Cycles. '
            'Path: CycleA -> CycleB -> CycleC -> CycleA.'));
    expect(() => injector.get<Object>('missing'),
        throwsMessage('NG0201: No provider found for `other`. Source: Cycles. Path: missing -> other.'));
  });
}

String _fromRoot() => 'from root';
