// Port of angular/packages/core/test/acceptance/hmr_spec.ts.
//
// A test cannot compile a class twice: the component in use (`Basic`)
// extends the one declaring the replacement template (`Basic2`), whose view
// works with the instances of the former. Not ported: setComponentScope
// (NgModule).
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/runtime.dart' as ngx;
import 'package:ngx_next/runtime.dart' show replaceAllMetadata, replaceMetadata;
import 'package:ngx_next/src/core/debug/discovery_utils.dart' show getComponent;
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'replace_metadata_test.ngx.dart';

const eager = ChangeDetectionStrategy.eager;
const onPush = ChangeDetectionStrategy.onPush;

final List<String> log = [];

// ----- a basic component -----

@Component(selector: 'child-cmp', template: 'Changed <strong>{{ state }}</strong>!', changeDetection: eager)
class Basic2 {
  int state = 0;
}

@Component(selector: 'child-cmp', template: 'Hello <strong>{{ state }}</strong>', changeDetection: eager)
class Basic extends Basic2 {}

@Component(template: '<child-cmp/>', imports: [Basic], changeDetection: eager)
class BasicRoot {}

@Component(selector: 'sub-cmp', template: 'Sub class')
class BasicSub extends Basic {}

@Component(template: '<child-cmp/>|<sub-cmp/>', imports: [Basic, BasicSub])
class SubRoot {}

// ----- a generic component -----

@Component(selector: 'generic-cmp', template: 'Changed {{ value }}!', changeDetection: eager)
class Generic2<T> {
  @Input()
  T? value;
}

@Component(selector: 'generic-cmp', template: 'Hello {{ value }}', changeDetection: eager)
class Generic<T> extends Generic2<T> {}

// ----- inputs -----

@Component(
    selector: 'child-cmp',
    template: '<p title="extra attr">ChildCmp (hmr)</p><h2>{{ text }}</h2><div>Extra node!</div>')
class Complex2 {
  @Input()
  String text = '[empty]';
}

@Component(selector: 'child-cmp', template: '<span>ChildCmp (orig)</span><h1>{{ text }}</h1>')
class Complex extends Complex2 {}

@Component(template: '''
<i>Unrelated node #1</i>
<child-cmp text="A" />
<u>Unrelated node #2</u>
<child-cmp text="B" />
<b>Unrelated node #3</b>
<main><child-cmp text="C" /></main>
''', imports: [Complex])
class ComplexRoot {}

@Component(selector: 'child-cmp', template: '<main><span>{{ fixed }}</span><strong>{{ value }}</strong></main>')
class Inputs2 {
  @Input()
  String fixed = '0';
  @Input()
  String value = '0';
}

@Component(selector: 'child-cmp', template: '<span>{{ fixed }}</span><strong>{{ value }}</strong>')
class Inputs extends Inputs2 {}

@Component(template: '<child-cmp fixed="1" [value]="value" />', imports: [Inputs], changeDetection: eager)
class InputsRoot {
  String value = '1';
}

@Component(selector: 'child-cmp', template: 'Changed <strong>{{ value }}</strong>!')
class Item2 {
  @Input()
  String value = '[empty]';
}

@Component(selector: 'child-cmp', template: 'Hello <strong>{{ value }}</strong>')
class Item extends Item2 {}

@Component(
    template: '@for (current of items; track current) {<child-cmp [value]="current" /><hr />}',
    imports: [Item],
    changeDetection: eager)
class ItemsRoot {
  List<String> items = ['A', 'B', 'C'];
}

@Component(selector: 'child-cmp', template: 'Hello <i>Bob</i>!')
class WithVcr2 {
  final ViewContainerRef vcr = inject<ViewContainerRef>(ViewContainerRef);
}

@Component(selector: 'child-cmp', template: 'Hello <strong>world</strong>')
class WithVcr extends WithVcr2 {}

@Component(template: '<child-cmp/>', imports: [WithVcr], changeDetection: eager)
class WithVcrRoot {}

// ----- emulated styles -----

@Component(selector: 'child-cmp', template: 'b', styles: [':host {color: blue;}'])
class Styled2 {}

@Component(selector: 'child-cmp', template: 'a', styles: [':host {color: red;}'])
class Styled extends Styled2 {}

@Component(template: '<child-cmp/><child-cmp/>', imports: [Styled])
class StyledRoot {}

// ----- directives and pipes of the template -----

@Directive(selector: '[myDir]', host: {'[attr.data-dir]': '"active"'})
class MyDirective {}

@Directive(selector: '[otherDir]', host: {'[attr.data-other]': '"other"'})
class OtherDirective {}

@Pipe('myPipe')
class MyPipe implements PipeTransform {
  String transform(String value) => value.toUpperCase();
}

@Component(selector: 'app-swap', template: '<div id="box" myDir otherDir>v3</div>')
class Swap3 {}

@Component(
    selector: 'app-swap', imports: [OtherDirective, MyPipe], template: '<div id="box" myDir otherDir>{{ "v2" | myPipe }}</div>')
class Swap2 extends Swap3 {}

@Component(selector: 'app-swap', imports: [MyDirective], template: '<div id="box" myDir otherDir>v1</div>')
class Swap extends Swap2 {}

@Component(
    selector: 'app-tree-2',
    template: '<span class="node">{{ label }}</span>@if (child) {<app-tree [label]="child!" />}',
    imports: [Tree],
    changeDetection: eager)
class Tree2 {
  @Input()
  String label = 'root';
  @Input()
  String? child;
}

@Component(selector: 'app-tree', template: '<span class="node">{{ label }}</span>', changeDetection: eager)
class Tree extends Tree2 {}

// ----- queries -----

@Component(selector: 'q-child', template: '<span>ChildCmp {{ text }}</span>')
class QueryChild {
  @Input()
  String text = '[empty]';
}

@Component(
    selector: 'parent-cmp',
    imports: [QueryChild],
    template: '<q-child text="A"/><q-child text="B"/><q-child text="C"/><q-child text="D"/>')
class Children2 {
  @ViewChildren(QueryChild)
  late QueryList<QueryChild> children;
  final signalChildren = viewChildren<QueryChild>(QueryChild);
}

@Component(selector: 'parent-cmp', imports: [QueryChild], template: '<q-child text="A"/><q-child text="B"/>')
class Children extends Children2 {
  @override
  @ViewChildren(QueryChild)
  late QueryList<QueryChild> children;
  @override
  final signalChildren = viewChildren<QueryChild>(QueryChild);
}

@Component(
    selector: 'parent-cmp', template: '<div><span><strong></strong></span></div><main><span #ref></span></main>')
class Ref2 {
  @ViewChild('ref')
  ElementRef<Object>? ref;
}

@Component(selector: 'parent-cmp', template: '<div><span><strong #ref></strong></span></div>')
class Ref extends Ref2 {
  @override
  @ViewChild('ref')
  ElementRef<Object>? ref;
}

const queryToken = InjectionToken<Object>('token');

@Directive(selector: '[q-a]', providers: [ExistingProvider(queryToken, QueryDirA)])
class QueryDirA {}

@Directive(selector: '[q-b]', providers: [ExistingProvider(queryToken, QueryDirB)])
class QueryDirB {}

@Component(selector: 'parent-cmp', template: '<div #ref></div>')
class Token3 {
  @ViewChild('ref', read: queryToken)
  Object? ref;
}

@Component(selector: 'parent-cmp', imports: [QueryDirB], template: '<section><div #ref q-b></div></section>')
class Token2 extends Token3 {
  @override
  @ViewChild('ref', read: queryToken)
  Object? ref;
}

@Component(selector: 'parent-cmp', imports: [QueryDirA], template: '<div #ref q-a></div>')
class Token extends Token2 {
  @override
  @ViewChild('ref', read: queryToken)
  Object? ref;
}

// ----- content projection -----

@Component(selector: 'parent-cmp', template: '<section><ng-content/></section>')
class Projects2 {}

@Component(selector: 'parent-cmp', template: '<ng-content/>')
class Projects extends Projects2 {}

@Component(
    template: '<parent-cmp><h1>Projected H1</h1><h2>Projected H2</h2>'
        '@if (show) {<h3>Projected H3</h3>}</parent-cmp>',
    imports: [Projects],
    changeDetection: eager)
class ProjectsRoot {
  bool show = false;
}

@Component(selector: 'parent-cmp', template: '<ng-content select="does-not-match"/>')
class Slots3 {}

@Component(
    selector: 'parent-cmp',
    template: '<main><ng-content select="[two]"/></main><section><ng-content select="[one]"/></section>')
class Slots2 extends Slots3 {}

@Component(
    selector: 'parent-cmp',
    template: '<section><ng-content select="[one]"/></section><main><ng-content select="[two]"/></main>')
class Slots extends Slots2 {}

@Component(
    template: '<parent-cmp><div one="1">one</div><div two="2">two</div></parent-cmp>', imports: [Slots])
class SlotsRoot {}

/// The template of [SlotsRoot] compiled again with the selectors of [Slots2]:
/// it still creates the component with its first definition, as the new
/// version of a library does.
final class _RecompiledSlotsRootView extends ngx.ComponentView<SlotsRoot> {
  _RecompiledSlotsRootView(super.ref);

  @override
  void createView() {
    final nr = nodeRenderer;
    final e0 = appendElement(nr, hostElement, 'parent-cmp');
    final cmp = createChildComponent(SlotsNgDef, e0, injector);
    final one = appendElementWithAttributes(nr, null, 'div', const ['one', '1']);
    appendText(nr, one, 'new one');
    final two = appendElementWithAttributes(nr, null, 'div', const ['two', '2']);
    appendText(nr, two, 'new two');
    cmp.renderView([
      [two],
      [one],
    ]);
  }
}

final _recompiledSlotsRootNgDef = ngx.ComponentDef<SlotsRoot>(
  type: SlotsRoot,
  selector: 'ng-component',
  factory: SlotsRootNgDef.factory,
  template: _RecompiledSlotsRootView.new,
  id: SlotsRootNgDef.id,
  encapsulation: SlotsRootNgDef.encapsulation,
  ngxInit: ngxInit,
);

@Component(
    selector: 'parent-cmp', template: '<ng-content select="b"><i>New default</i></ng-content><ng-content/>')
class Default2 {}

@Component(selector: 'parent-cmp', template: '<ng-content select="b"><i>Default</i></ng-content>')
class Default extends Default2 {}

@Component(template: '<parent-cmp><span>Some content</span></parent-cmp>', imports: [Default])
class DefaultRoot {}

// ----- lifecycle hooks -----

@Component(selector: 'child-cmp', template: '')
class HookChild implements OnInit, OnDestroy {
  @Input()
  String text = '[empty]';
  @override
  void ngOnInit() => log.add('ChildCmp $text init');
  @override
  void ngOnDestroy() => log.add('ChildCmp $text destroy');
}

@Component(selector: 'parent-cmp', template: '')
class HookParent3 implements OnInit, OnDestroy {
  @Input()
  String text = '[empty]';
  @override
  void ngOnInit() => log.add('ParentCmp $text init');
  @override
  void ngOnDestroy() => log.add('ParentCmp $text destroy');
}

@Component(
    selector: 'parent-cmp',
    imports: [HookChild],
    template: '<child-cmp text="C"/><child-cmp text="D"/><child-cmp text="E"/>')
class HookParent2 extends HookParent3 {}

@Component(selector: 'parent-cmp', imports: [HookChild], template: '<child-cmp text="A"/><child-cmp text="B"/>')
class HookParent extends HookParent2 {}

@Component(template: '<parent-cmp text="A" /><parent-cmp text="B" />', imports: [HookParent])
class HookRoot {}

@Component(selector: 'child-cmp', template: '', changeDetection: eager)
class CheckedChild implements DoCheck {
  @Input()
  String text = '[empty]';
  @override
  void ngDoCheck() => log.add('ChildCmp $text checked');
}

@Component(
    selector: 'parent-cmp',
    imports: [CheckedChild],
    template: '<child-cmp text="A"/><child-cmp text="B"/>',
    changeDetection: eager)
class CheckedParent3 implements DoCheck {
  @override
  void ngDoCheck() => log.add('ParentCmp checked');
}

@Component(selector: 'parent-cmp', template: '', changeDetection: eager)
class CheckedParent2 extends CheckedParent3 {}

@Component(
    selector: 'parent-cmp', imports: [CheckedChild], template: '<child-cmp text="A"/>', changeDetection: eager)
class CheckedParent extends CheckedParent2 {}

@Component(template: '<parent-cmp />', imports: [CheckedParent], changeDetection: eager)
class CheckedRoot {}

@Component(selector: 'child-cmp', template: 'Changed')
class Changes2 implements OnChanges {
  @Input()
  int value = 0;
  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    final change = changes['value']!;
    log.add('${change.previousValue} - ${change.currentValue} - ${change.firstChange}');
  }
}

@Component(selector: 'child-cmp', template: '')
class Changes extends Changes2 {}

@Component(template: '<child-cmp [value]="value" />', imports: [Changes], changeDetection: eager)
class ChangesRoot {
  int value = 1;
}

// ----- listeners -----

@Component(selector: 'child-cmp', template: '<button></button>')
class Emits3 {
  @Output()
  final EventEmitter<void> changed = EventEmitter<void>();
  void clicked() => changed.emit(null);
}

@Component(selector: 'child-cmp', template: '<button class="replacement" (click)="clicked()"></button>')
class Emits2 extends Emits3 {}

@Component(selector: 'child-cmp', template: '<button (click)="clicked()"></button>')
class Emits extends Emits2 {}

@Component(template: '<child-cmp (changed)="onChange()" />', imports: [Emits])
class EmitsRoot {
  int count = 0;
  void onChange() => count++;
}

final List<bool> inZone = [];

@Component(template: '<button class="foo" (click)="clicked()" zoned></button>', imports: [Zoned])
class Zone2 {
  void clicked() => inZone.add(NgZone.isInAngularZone());
}

@Component(template: '<button (click)="clicked()" zoned></button>', imports: [Zoned])
class ZoneCmp extends Zone2 {}

@Directive(selector: '[zoned]')
class Zoned {
  Zoned() {
    inZone.add(NgZone.isInAngularZone());
  }
}

// ----- directives on the host -----

@Directive(selector: '[dir-a]')
class DirA implements OnDestroy {
  DirA() {
    log.add('DirA init');
  }
  @override
  void ngOnDestroy() => log.add('DirA destroy');
}

@Directive(selector: '[dir-b]')
class DirB implements OnDestroy {
  DirB() {
    log.add('DirB init');
  }
  @override
  void ngOnDestroy() => log.add('DirB destroy');
}

@Component(selector: 'child-cmp', template: 'Hello!')
class WithDirs2 implements OnDestroy {
  WithDirs2() {
    log.add('ChildCmp init');
    inject<DestroyRef>(DestroyRef).onDestroy(() => log.add('ChildCmp destroyRef'));
    inject<DestroyRef>(DestroyRef);
  }
  @override
  void ngOnDestroy() => log.add('ChildCmp destroy');
}

@Component(selector: 'child-cmp', template: '')
class WithDirs extends WithDirs2 {}

@Component(template: '<child-cmp dir-a dir-b />', imports: [WithDirs, DirA, DirB])
class WithDirsRoot {}

@Component(selector: 'child-cmp', template: '', hostDirectives: [DirA, DirB])
class WithHostDirs extends WithDirs2 {}

@Component(template: '<child-cmp/>', imports: [WithHostDirs])
class WithHostDirsRoot {}

// ----- dependency injection -----

const provided = InjectionToken<String>('PROVIDED');
const viewProvided = InjectionToken<String>('VIEW_PROVIDED');

final List<(Object, Object?, String, String)> injected = [];

@Directive(selector: '[inj-a]')
class InjA {
  InjA() {
    injected.add((this, inject(InjCmp), inject(provided), inject(viewProvided)));
  }
}

@Directive(selector: '[inj-b]')
class InjB {
  InjB() {
    injected.add((this, inject(InjCmp), inject(provided), inject(viewProvided)));
  }
}

@Component(selector: 'child-cmp', template: '<div inj-b></div>', imports: [InjB])
class InjCmp2 {}

@Component(
    selector: 'child-cmp',
    template: '<div inj-a></div>',
    imports: [InjA],
    providers: [ValueProvider(provided, 'provided value')],
    viewProviders: [ValueProvider(viewProvided, 'view provided value')])
class InjCmp extends InjCmp2 {}

@Component(template: '<child-cmp/>', imports: [InjCmp])
class InjRoot {}

// ----- host bindings -----

@Component(selector: 'child-cmp', template: 'Changed')
class HostBound2 {
  @Input()
  bool state = false;
  int clicks = 0;
}

@Component(selector: 'child-cmp', template: 'Hello {{ clicks }}', changeDetection: onPush, host: {
  '[attr.bar]': 'state',
  '[class.bar]': 'state',
  '[style.height]': 'state ? "5px" : "20px"',
  '(click)': 'clicks = clicks + 1',
})
class HostBound extends HostBound2 {}

@Component(template: '''
<child-cmp class="static" style="opacity: 0.5;" [state]="state" [attr.foo]="'The state is ' + state.toString()"
  [class.foo]="state" [style.width]="state ? '3px' : '12px'" />''', imports: [HostBound], changeDetection: eager)
class HostBoundRoot {
  bool state = false;
}

// ----- an injected ChangeDetectorRef -----

@Component(selector: 'child-cmp', template: 'Changed {{ state }}', changeDetection: onPush)
class Marks2 {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  int state = 0;
}

@Component(selector: 'child-cmp', template: 'Hello {{ state }}', changeDetection: onPush)
class Marks extends Marks2 {}

@Component(template: '<child-cmp/>', imports: [Marks], changeDetection: eager)
class MarksRoot {}

// ----- i18n -----

@Component(selector: 'child-cmp', template: '<main><section i18n>Hello {{ name }}!</section></main>', changeDetection: eager)
class I18n3 {
  String name = 'Frodo';
}

@Component(selector: 'child-cmp', template: '<strong i18n>goodbye</strong>!', changeDetection: eager)
class I18n2 extends I18n3 {}

@Component(selector: 'child-cmp', template: '<span i18n>Hello {{ name }}!</span>', changeDetection: eager)
class I18n extends I18n2 {}

@Component(template: '<child-cmp/>', imports: [I18n], changeDetection: eager)
class I18nRoot {}

@Component(
    selector: 'child-cmp',
    template: '<main><section i18n>{count, select, 10 {ten} 20 {twenty} other {other}}</section></main>',
    changeDetection: eager)
class Icu2 {
  int count = 10;
}

@Component(
    selector: 'child-cmp',
    template: '<span i18n>{count, select, 10 {ten} 20 {twenty} other {other}}</span>',
    changeDetection: eager)
class Icu extends Icu2 {}

@Component(template: '<child-cmp/>', imports: [Icu], changeDetection: eager)
class IcuRoot {}

@Component(selector: 'child-cmp', template: 'The text is <strong><ng-content/></strong>!')
class I18nSlot2 {}

@Component(selector: 'child-cmp', template: '<ng-content/>')
class I18nSlot extends I18nSlot2 {}

@Component(
    template: '<child-cmp i18n>Hello {{ name }}!</child-cmp>', imports: [I18nSlot], changeDetection: eager)
class I18nSlotRoot {
  String name = 'Frodo';
}

@Component(
    template: '<child-cmp i18n>{count, select, 10 {ten} 20 {twenty} other {other}}</child-cmp>',
    imports: [I18nSlot],
    changeDetection: eager)
class IcuSlotRoot {
  int count = 10;
}

// ----- control flow -----

@Component(selector: 'child-cmp', template: '@if (true) {<div>Replaced</div>}')
class Block2 {}

@Component(selector: 'child-cmp', template: '@if (true) {<div>Initial</div>}')
class Block extends Block2 {}

@Component(template: '<child-cmp/>', imports: [Block])
class BlockRoot {}

// ----- a failing view -----

@Directive(selector: '[throws]')
class ThrowsDir {
  ThrowsDir() {
    throw StateError('cannot create');
  }
}

@Component(selector: 'child-cmp', template: '<div throws></div>', imports: [ThrowsDir])
class Failing2 {}

@Component(selector: 'child-cmp', template: 'ok')
class Failing extends Failing2 {}

@Component(template: '<child-cmp/>', imports: [Failing])
class FailingRoot {}

/// The HTML of [fixture] without comments and the attributes of the view
/// encapsulation.
String htmlOf(ComponentFixture<Object?> fixture) => _html(fixture.nativeElement as SElement);

String _html(SParentNode root) => [for (final child in root.children) child.outerHtml]
    .join()
    .replaceAll(RegExp(r'<!--.*?-->'), '')
    .replaceAll(RegExp(r'\s(_nghost|_ngcontent)-[^=\s>]*(="[^"]*")?'), '')
    .replaceAll('\n', '');

Iterable<SNode> nodesIn(SParentNode root) sync* {
  for (final child in root.children) {
    yield child;
    if (child is SParentNode) yield* nodesIn(child);
  }
}

void main() {
  registerTestBedHooks(setUp, tearDown);
  setUp(() {
    log.clear();
    inZone.clear();
    injected.clear();
  });

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent<C>(def)..detectChanges();

  SElement query(ComponentFixture<Object?> fixture, String selector) =>
      (fixture.nativeElement as SElement).querySelectorAll(selector).first;

  C childOf<C>(ComponentFixture<Object?> fixture, String selector) =>
      getComponent(query(fixture, selector)) as C;

  /// Replaces [current] and checks that only the nodes in the elements
  /// matching [host], except [kept], were created again.
  void replace(ComponentFixture<Object?> fixture, ComponentDef<Object?> current, ComponentDef<Object?> replacement,
      {String host = 'child-cmp', bool Function(SNode node)? kept}) {
    final root = fixture.nativeElement as SElement;
    final before = Set<SNode>.identity()..addAll(nodesIn(root));
    final inside = Set<SNode>.identity();
    for (final element in root.querySelectorAll(host)) {
      inside.addAll(nodesIn(element));
    }
    final outside = before.difference(inside);
    expect(replaceMetadata(current, replacement), isTrue);
    fixture.detectChanges();
    final after = Set<SNode>.identity()..addAll(nodesIn(root));
    expect(after.containsAll(outside), isTrue, reason: 'the nodes outside of the component are kept');
    for (final node in after.difference(outside)) {
      if (kept != null && kept(node)) continue;
      expect(before, isNot(contains(node)), reason: 'a node of the view was not created again');
    }
  }

  test('should recreate a single usage of a basic component', () {
    final fixture = create(BasicRootNgDef);
    expect(htmlOf(fixture), '<child-cmp>Hello <strong>0</strong></child-cmp>');
    final instance = childOf<Basic>(fixture, 'child-cmp')..state = 1;
    fixture.detectChanges();
    expect(htmlOf(fixture), '<child-cmp>Hello <strong>1</strong></child-cmp>');

    replace(fixture, BasicNgDef, Basic2NgDef);
    expect(htmlOf(fixture), '<child-cmp>Changed <strong>1</strong>!</child-cmp>');
    expect(childOf<Basic>(fixture, 'child-cmp'), same(instance));
    instance.state = 2;
    fixture.detectChanges();
    expect(htmlOf(fixture), '<child-cmp>Changed <strong>2</strong>!</child-cmp>');
    // New instances use the replacement too.
    expect(htmlOf(create(BasicRootNgDef)), '<child-cmp>Changed <strong>0</strong>!</child-cmp>');
  });

  test('should replace a component created outside a template', () {
    final fixture = create(BasicNgDef);
    expect(htmlOf(fixture), 'Hello <strong>0</strong>');
    expect(replaceMetadata(BasicNgDef, Basic2NgDef), isTrue);
    expect(htmlOf(fixture), 'Changed <strong>0</strong>!');
    fixture.componentInstance.state = 3;
    fixture.detectChanges();
    expect(htmlOf(fixture), 'Changed <strong>3</strong>!');
    // It is destroyed as a component that was not replaced.
    bool isAttachedOnceDestroyed(ComponentFixture<Object?> fixture) {
      fixture.destroy();
      return (fixture.nativeElement as SElement).parent != null;
    }

    expect(isAttachedOnceDestroyed(fixture), isAttachedOnceDestroyed(create(BasicNgDef)));
  });

  test('should replace a generic component created with type arguments', () {
    final (:factory, :template) = GenericNgTypeCtor<String>();
    final instantiated = GenericNgDef.instantiated(factory: factory, template: template);
    final fixture = create(instantiated);
    expect(htmlOf(fixture), 'Hello ');
    expect(replaceMetadata(GenericNgDef, Generic2NgDef), isTrue);
    expect(htmlOf(fixture), 'Changed !');
    // New instances of the same definition use the replacement too, and keep
    // the type arguments.
    final other = create(instantiated);
    expect(other.componentInstance, isA<Generic<String>>());
    other.componentInstance.value = 'b';
    other.detectChanges();
    expect(htmlOf(other), 'Changed b!');
  });

  test('should recreate multiple usages of a complex component', () {
    final fixture = create(ComplexRootNgDef);
    String usage(String text) => '<child-cmp text="$text"><span>ChildCmp (orig)</span><h1>$text</h1></child-cmp>';
    String replaced(String text) =>
        '<child-cmp text="$text"><p title="extra attr">ChildCmp (hmr)</p><h2>$text</h2><div>Extra node!</div></child-cmp>';
    String html(String Function(String) usage) => '<i>Unrelated node #1</i>${usage('A')}<u>Unrelated node #2</u>'
        '${usage('B')}<b>Unrelated node #3</b><main>${usage('C')}</main>';
    String trimmed() => htmlOf(fixture).replaceAll('> <', '><').trim();
    expect(trimmed(), html(usage));
    replace(fixture, ComplexNgDef, Complex2NgDef);
    expect(trimmed(), html(replaced));
  });

  test('should not recreate sub-classes of a component being replaced', () {
    final fixture = create(SubRootNgDef);
    expect(htmlOf(fixture), '<child-cmp>Hello <strong>0</strong></child-cmp>|<sub-cmp>Sub class</sub-cmp>');
    replace(fixture, BasicNgDef, Basic2NgDef);
    expect(htmlOf(fixture), '<child-cmp>Changed <strong>0</strong>!</child-cmp>|<sub-cmp>Sub class</sub-cmp>');
  });

  group('encapsulation', () {
    // The server renders shadow DOM components with emulated encapsulation:
    // see replace_metadata_browser_test.dart.
    test('should replace the styles', () {
      final fixture = create(StyledRootNgDef);
      List<String> styles() => [
            for (final style in (TestBed.inject<Object>(DOCUMENT) as SDocument).head.querySelectorAll('style'))
              if (style.textContent.contains('color')) style.textContent
          ];
      expect(styles(), [contains('color: red')]);
      replace(fixture, StyledNgDef, Styled2NgDef);
      expect(styles(), [contains('color: blue')]);
      final host = query(fixture, 'child-cmp');
      final attribute = RegExp(r'\[(_nghost-[^\]]*)\]').firstMatch(styles().single)!.group(1)!;
      expect(host.getAttribute(attribute), '');
      fixture.destroy();
      expect(styles(), isEmpty);
    });
  });

  test('should continue binding inputs to a component that is replaced', () {
    final fixture = create(InputsRootNgDef);
    expect(htmlOf(fixture), '<child-cmp fixed="1"><span>1</span><strong>1</strong></child-cmp>');
    fixture.componentInstance.value = '2';
    fixture.detectChanges();
    expect(htmlOf(fixture), '<child-cmp fixed="1"><span>1</span><strong>2</strong></child-cmp>');
    replace(fixture, InputsNgDef, Inputs2NgDef);
    expect(htmlOf(fixture), '<child-cmp fixed="1"><main><span>1</span><strong>2</strong></main></child-cmp>');
    fixture.componentInstance.value = '3';
    fixture.detectChanges();
    expect(htmlOf(fixture), '<child-cmp fixed="1"><main><span>1</span><strong>3</strong></main></child-cmp>');
  });

  test('should recreate a component used inside @for', () {
    final fixture = create(ItemsRootNgDef);
    String html(List<String> items, String Function(String) item) =>
        items.map((i) => '<child-cmp>${item(i)}</child-cmp><hr>').join();
    String replaced(String item) => 'Changed <strong>$item</strong>!';
    expect(htmlOf(fixture), html(['A', 'B', 'C'], (i) => 'Hello <strong>$i</strong>'));
    replace(fixture, ItemNgDef, Item2NgDef);
    expect(htmlOf(fixture), html(['A', 'B', 'C'], replaced));
    fixture.componentInstance.items = ['B', 'A', 'D'];
    fixture.detectChanges();
    expect(htmlOf(fixture), html(['B', 'A', 'D'], replaced));
  });

  test('should be able to replace a component that injects ViewContainerRef', () {
    final fixture = create(WithVcrRootNgDef);
    childOf<WithVcr>(fixture, 'child-cmp').vcr.createComponent(BasicNgDef);
    fixture.detectChanges();
    expect(htmlOf(fixture),
        '<child-cmp>Hello <strong>world</strong></child-cmp><child-cmp>Hello <strong>0</strong></child-cmp>');
    expect(replaceMetadata(WithVcrNgDef, WithVcr2NgDef), isTrue);
    fixture.detectChanges();
    expect(htmlOf(fixture), '<child-cmp>Hello <i>Bob</i>!</child-cmp><child-cmp>Hello <strong>0</strong></child-cmp>');
    // And the one in the container.
    expect(replaceMetadata(BasicNgDef, Basic2NgDef), isTrue);
    fixture.detectChanges();
    expect(
        htmlOf(fixture), '<child-cmp>Hello <i>Bob</i>!</child-cmp><child-cmp>Changed <strong>0</strong>!</child-cmp>');
    childOf<WithVcr>(fixture, 'child-cmp').vcr.clear();
    expect(htmlOf(fixture), '<child-cmp>Hello <i>Bob</i>!</child-cmp>');
  });

  group('dependencies of the template', () {
    test('should swap and clear directives and pipes', () {
      final fixture = create(SwapNgDef);
      expect(query(fixture, '#box').getAttribute('data-dir'), 'active');
      expect(query(fixture, '#box').getAttribute('data-other'), isNull);

      replaceMetadata(SwapNgDef, Swap2NgDef);
      fixture.detectChanges();
      expect(query(fixture, '#box').textContent, 'V2');
      expect(query(fixture, '#box').getAttribute('data-dir'), isNull);
      expect(query(fixture, '#box').getAttribute('data-other'), 'other');

      replaceMetadata(SwapNgDef, Swap3NgDef);
      fixture.detectChanges();
      expect(query(fixture, '#box').textContent, 'v3');
      expect(query(fixture, '#box').getAttribute('data-dir'), isNull);
      expect(query(fixture, '#box').getAttribute('data-other'), isNull);
    });

    test('should render recursive self-reference added in HMR update', () {
      final fixture = TestBed.createComponent(TreeNgDef);
      fixture.componentInstance
        ..label = 'parent'
        ..child = 'nested-child';
      fixture.detectChanges();
      expect(htmlOf(fixture), '<span class="node">parent</span>');
      replaceMetadata(TreeNgDef, Tree2NgDef);
      fixture.detectChanges();
      expect(htmlOf(fixture),
          '<span class="node">parent</span><app-tree><span class="node">nested-child</span></app-tree>');
      // The instances in a replaced view are recreated with it.
      replaceMetadata(TreeNgDef, Tree2NgDef);
      fixture.detectChanges();
      expect(htmlOf(fixture),
          '<span class="node">parent</span><app-tree><span class="node">nested-child</span></app-tree>');
    });
  });

  group('queries', () {
    test('should update ViewChildren query results', () {
      final fixture = create(ChildrenNgDef);
      final initial = fixture.componentInstance.children.toList();
      expect(initial, hasLength(2));
      expect(fixture.componentInstance.signalChildren(), initial);
      replaceMetadata(ChildrenNgDef, Children2NgDef);
      fixture.detectChanges();
      final children = fixture.componentInstance.children.toList();
      expect(children.map((c) => c.text), ['A', 'B', 'C', 'D']);
      expect(children.any(initial.contains), isFalse);
      expect(fixture.componentInstance.signalChildren(), children);
    });

    test('should update ViewChild when the string points to a different element', () {
      final fixture = create(RefNgDef);
      expect((fixture.componentInstance.ref!.nativeElement as SElement).tagName, 'strong');
      replaceMetadata(RefNgDef, Ref2NgDef);
      fixture.detectChanges();
      expect((fixture.componentInstance.ref!.nativeElement as SElement).tagName, 'span');
    });

    test('should update ViewChild when the token points to a different directive, or to none', () {
      final fixture = create(TokenNgDef);
      expect(fixture.componentInstance.ref, isA<QueryDirA>());
      replaceMetadata(TokenNgDef, Token2NgDef);
      fixture.detectChanges();
      expect(fixture.componentInstance.ref, isA<QueryDirB>());
      replaceMetadata(TokenNgDef, Token3NgDef);
      fixture.detectChanges();
      expect(fixture.componentInstance.ref, isNull);
    });
  });

  group('content projection', () {
    test('should work with content projection', () {
      final fixture = create(ProjectsRootNgDef);
      const content = '<h1>Projected H1</h1><h2>Projected H2</h2>';
      expect(htmlOf(fixture), '<parent-cmp>$content</parent-cmp>');
      // The projected nodes belong to the declaring component.
      replace(fixture, ProjectsNgDef, Projects2NgDef,
          host: 'parent-cmp', kept: (n) => n is! SElement || n.tagName != 'section');
      expect(htmlOf(fixture), '<parent-cmp><section>$content</section></parent-cmp>');
      // The containers in the content follow it.
      fixture.componentInstance.show = true;
      fixture.detectChanges();
      expect(htmlOf(fixture), '<parent-cmp><section>$content<h3>Projected H3</h3></section></parent-cmp>');
      replaceMetadata(ProjectsNgDef, Projects2NgDef);
      fixture.detectChanges();
      expect(htmlOf(fixture), '<parent-cmp><section>$content<h3>Projected H3</h3></section></parent-cmp>');
    });

    test('should handle elements moving around into different slots', () {
      final fixture = create(SlotsRootNgDef);
      expect(htmlOf(fixture),
          '<parent-cmp><section><div one="1">one</div></section><main><div two="2">two</div></main></parent-cmp>');
      final one = query(fixture, '[one]');
      replaceMetadata(SlotsNgDef, Slots2NgDef);
      fixture.detectChanges();
      expect(htmlOf(fixture),
          '<parent-cmp><main><div two="2">two</div></main><section><div one="1">one</div></section></parent-cmp>');
      expect(query(fixture, '[one]'), same(one));
      replaceMetadata(SlotsNgDef, Slots3NgDef);
      fixture.detectChanges();
      expect(htmlOf(fixture), '<parent-cmp></parent-cmp>');
      // The content of the slots that were gone is still there.
      replaceMetadata(SlotsNgDef, Slots2NgDef);
      fixture.detectChanges();
      expect(htmlOf(fixture),
          '<parent-cmp><main><div two="2">two</div></main><section><div one="1">one</div></section></parent-cmp>');
      expect(query(fixture, '[one]'), same(one));
    });

    test('should project the content of a parent compiled again with the new selectors', () {
      final fixture = create(SlotsRootNgDef);
      expect(
          replaceAllMetadata([(SlotsRootNgDef, _recompiledSlotsRootNgDef), (SlotsNgDef, Slots2NgDef)]), isTrue);
      fixture.detectChanges();
      const replaced = '<parent-cmp><main><div two="2">new two</div></main>'
          '<section><div one="1">new one</div></section></parent-cmp>';
      expect(htmlOf(fixture), replaced);

      // Another version of the child only: the parent still uses the selectors
      // of the previous one.
      replaceMetadata(SlotsNgDef, SlotsNgDef);
      fixture.detectChanges();
      expect(
          htmlOf(fixture),
          '<parent-cmp><section><div one="1">new one</div></section>'
          '<main><div two="2">new two</div></main></parent-cmp>');

      // An instance created later by the older template of the parent.
      replaceMetadata(SlotsNgDef, Slots2NgDef);
      expect(htmlOf(create(SlotsRootNgDef)), replaced);
    });

    test('should handle default content for ng-content', () {
      final fixture = create(DefaultRootNgDef);
      expect(htmlOf(fixture), '<parent-cmp><i>Default</i></parent-cmp>');
      replaceMetadata(DefaultNgDef, Default2NgDef);
      fixture.detectChanges();
      expect(htmlOf(fixture), '<parent-cmp><i>New default</i></parent-cmp>');
    });
  });

  group('lifecycle hooks', () {
    test('should only invoke the init/destroy hooks inside the content when replacing the template', () {
      final fixture = create(HookRootNgDef);
      expect(log.where((l) => l.startsWith('ParentCmp')), ['ParentCmp A init', 'ParentCmp B init']);
      log.clear();
      replaceMetadata(HookParentNgDef, HookParent2NgDef);
      fixture.detectChanges();
      const replaced = [
        'ChildCmp A destroy',
        'ChildCmp B destroy',
        'ChildCmp C init',
        'ChildCmp D init',
        'ChildCmp E init',
      ];
      expect(log, [...replaced, ...replaced]);
      log.clear();
      replaceMetadata(HookParentNgDef, HookParent3NgDef);
      fixture.detectChanges();
      const destroyed = ['ChildCmp C destroy', 'ChildCmp D destroy', 'ChildCmp E destroy'];
      expect(log, [...destroyed, ...destroyed]);
      log.clear();
      fixture.destroy();
      expect(log, ['ParentCmp A destroy', 'ParentCmp B destroy']);
    });

    test('should invoke checked hooks both on the host and the content being replaced', () {
      final fixture = create(CheckedRootNgDef);
      expect(log, ['ParentCmp checked', 'ChildCmp A checked']);
      log.clear();
      replaceMetadata(CheckedParentNgDef, CheckedParent2NgDef);
      fixture.detectChanges();
      expect(log, ['ParentCmp checked']);
      fixture.detectChanges();
      expect(log, ['ParentCmp checked', 'ParentCmp checked']);
      log.clear();
      replaceMetadata(CheckedParentNgDef, CheckedParent3NgDef);
      const children = ['ChildCmp A checked', 'ChildCmp B checked'];
      fixture.detectChanges();
      expect(log, [...children, 'ParentCmp checked', ...children]);
      fixture.detectChanges();
      expect(log, [...children, 'ParentCmp checked', ...children, 'ParentCmp checked', ...children]);
    });

    test('should dispatch ngOnChanges on a replaced component', () {
      final fixture = create(ChangesRootNgDef);
      void increment() {
        fixture.componentInstance.value++;
        fixture.detectChanges();
      }

      increment();
      expect(log, ['null - 1 - true', '1 - 2 - false']);
      replaceMetadata(ChangesNgDef, Changes2NgDef);
      fixture.detectChanges();
      increment();
      increment();
      replaceMetadata(ChangesNgDef, Changes2NgDef);
      fixture.detectChanges();
      increment();
      expect(log, ['null - 1 - true', '1 - 2 - false', '2 - 3 - false', '3 - 4 - false', '4 - 5 - false']);
    });
  });

  group('event listeners', () {
    test('should continue emitting to output after component has been replaced', () {
      final fixture = create(EmitsRootNgDef);
      dispatchEvent(query(fixture, 'button'), 'click');
      expect(fixture.componentInstance.count, 1);
      replace(fixture, EmitsNgDef, Emits2NgDef);
      dispatchEvent(query(fixture, '.replacement'), 'click');
      expect(fixture.componentInstance.count, 2);
    });

    test('should stop emitting if replaced with an element that no longer has the listener', () {
      final fixture = create(EmitsRootNgDef);
      final button = query(fixture, 'button');
      replace(fixture, EmitsNgDef, Emits3NgDef);
      dispatchEvent(query(fixture, 'button'), 'click');
      dispatchEvent(button, 'click');
      expect(fixture.componentInstance.count, 0);
    });

    test('should bind events inside the NgZone after a replacement', () {
      TestBed.configureTestingModule(providers: [provideZoneChangeDetection()]);
      final fixture = create(ZoneCmpNgDef);
      expect(inZone, [true]);
      replaceMetadata(ZoneCmpNgDef, Zone2NgDef);
      expect(inZone, [true, true]);
      dispatchEvent(query(fixture, '.foo'), 'click');
      expect(inZone, [true, true, true]);
    });
  });

  group('directives', () {
    test('should not destroy template-matched directives on a component being replaced', () {
      final fixture = create(WithDirsRootNgDef);
      expect(log, ['ChildCmp init', 'DirA init', 'DirB init']);
      replaceMetadata(WithDirsNgDef, WithDirs2NgDef);
      fixture.detectChanges();
      expect(log, ['ChildCmp init', 'DirA init', 'DirB init']);
      log.clear();
      fixture.destroy();
      expect(log, ['ChildCmp destroy', 'DirA destroy', 'DirB destroy', 'ChildCmp destroyRef']);
    });

    test('should not destroy host directives on a component being replaced', () {
      final fixture = create(WithHostDirsRootNgDef);
      expect(log, ['DirA init', 'DirB init', 'ChildCmp init']);
      replaceMetadata(WithHostDirsNgDef, WithDirs2NgDef);
      fixture.detectChanges();
      expect(log, ['DirA init', 'DirB init', 'ChildCmp init']);
    });
  });

  test('should inject a replaced component, its providers and view providers', () {
    final fixture = create(InjRootNgDef);
    final instance = childOf<InjCmp>(fixture, 'child-cmp');
    expect(injected, [(isA<InjA>(), same(instance), 'provided value', 'view provided value')].map(_matches));
    replaceMetadata(InjCmpNgDef, InjCmp2NgDef);
    fixture.detectChanges();
    expect(
        injected,
        [
          (isA<InjA>(), same(instance), 'provided value', 'view provided value'),
          (isA<InjB>(), same(instance), 'provided value', 'view provided value'),
        ].map(_matches));
  });

  test('should maintain host bindings and listeners on a replaced component', () {
    final fixture = create(HostBoundRootNgDef);
    final host = query(fixture, 'child-cmp');
    void check(bool state, String text) {
      fixture.componentInstance.state = state;
      fixture.detectChanges();
      expect(host.getAttribute('foo'), 'The state is $state');
      expect(host.getAttribute('bar'), '$state');
      expect(host.getAttribute('class')!.split(' '), unorderedEquals(['static', if (state) ...['foo', 'bar']]));
      expect(host.getAttribute('style'), allOf(contains('opacity: 0.5'), contains(state ? 'width: 3px' : 'width: 12px'),
          contains(state ? 'height: 5px' : 'height: 20px')));
      expect(host.textContent, text);
    }

    check(false, 'Hello 0');
    check(true, 'Hello 0');
    replaceMetadata(HostBoundNgDef, HostBound2NgDef);
    check(true, 'Changed');
    check(false, 'Changed');
    // Back to a template with bindings: the host listener marks its view.
    replaceMetadata(HostBoundNgDef, HostBoundNgDef);
    check(false, 'Hello 0');
    dispatchEvent(host, 'click');
    check(false, 'Hello 1');
    fixture.destroy();
    final clicks = fixture.componentInstance;
    dispatchEvent(host, 'click');
    expect(host.textContent, 'Hello 1');
    expect(clicks.state, isFalse);
  });

  test('the ChangeDetectorRef injected by the component works on the new view', () {
    final fixture = create(MarksRootNgDef);
    final instance = childOf<Marks>(fixture, 'child-cmp');
    replaceMetadata(MarksNgDef, Marks2NgDef);
    replaceMetadata(MarksNgDef, Marks2NgDef);
    instance.state = 1;
    fixture.detectChanges();
    expect(htmlOf(fixture), '<child-cmp>Changed 0</child-cmp>');
    instance.cdr.markForCheck();
    fixture.detectChanges();
    expect(htmlOf(fixture), '<child-cmp>Changed 1</child-cmp>');
    instance.state = 2;
    instance.cdr.detectChanges();
    expect(htmlOf(fixture), '<child-cmp>Changed 2</child-cmp>');
    instance
      ..state = 3
      ..cdr.detach()
      ..cdr.markForCheck();
    fixture.detectChanges();
    expect(htmlOf(fixture), '<child-cmp>Changed 2</child-cmp>');
    instance.cdr.reattach();
    fixture.detectChanges();
    expect(htmlOf(fixture), '<child-cmp>Changed 3</child-cmp>');
  });

  group('i18n', () {
    test('should replace components that use i18n within their template', () {
      final fixture = create(I18nRootNgDef);
      expect(htmlOf(fixture), '<child-cmp><span>Hello Frodo!</span></child-cmp>');
      replace(fixture, I18nNgDef, I18n2NgDef);
      expect(htmlOf(fixture), '<child-cmp><strong>goodbye</strong>!</child-cmp>');
      replace(fixture, I18nNgDef, I18n3NgDef);
      expect(htmlOf(fixture), '<child-cmp><main><section>Hello Frodo!</section></main></child-cmp>');
      childOf<I18n>(fixture, 'child-cmp').name = 'Bilbo';
      fixture.detectChanges();
      expect(htmlOf(fixture), '<child-cmp><main><section>Hello Bilbo!</section></main></child-cmp>');
    });

    test('should replace components that use i18n with ICUs', () {
      final fixture = create(IcuRootNgDef);
      expect(htmlOf(fixture), '<child-cmp><span>ten</span></child-cmp>');
      replace(fixture, IcuNgDef, Icu2NgDef);
      expect(htmlOf(fixture), '<child-cmp><main><section>ten</section></main></child-cmp>');
      childOf<Icu>(fixture, 'child-cmp').count = 20;
      fixture.detectChanges();
      expect(htmlOf(fixture), '<child-cmp><main><section>twenty</section></main></child-cmp>');
    });

    test('should replace components that use i18n with interpolations in their projected content', () {
      final fixture = create(I18nSlotRootNgDef);
      expect(htmlOf(fixture), '<child-cmp>Hello Frodo!</child-cmp>');
      replaceMetadata(I18nSlotNgDef, I18nSlot2NgDef);
      fixture.detectChanges();
      expect(htmlOf(fixture), '<child-cmp>The text is <strong>Hello Frodo!</strong>!</child-cmp>');
      fixture.componentInstance.name = 'Bilbo';
      fixture.detectChanges();
      expect(htmlOf(fixture), '<child-cmp>The text is <strong>Hello Bilbo!</strong>!</child-cmp>');
    });

    test('should replace components that use i18n with ICUs in their projected content', () {
      final fixture = create(IcuSlotRootNgDef);
      expect(htmlOf(fixture), '<child-cmp>ten</child-cmp>');
      replaceMetadata(I18nSlotNgDef, I18nSlot2NgDef);
      fixture.detectChanges();
      expect(htmlOf(fixture), '<child-cmp>The text is <strong>ten</strong>!</child-cmp>');
      fixture.componentInstance.count = 20;
      fixture.detectChanges();
      expect(htmlOf(fixture), '<child-cmp>The text is <strong>twenty</strong>!</child-cmp>');
    });
  });

  test('should remove the nodes left in the host, such as dehydrated views', () {
    final fixture = create(BlockRootNgDef);
    final host = query(fixture, 'child-cmp');
    host.insertBefore(SElement('div')..appendChild(SText('SSR ghost')), host.firstChild);
    expect(htmlOf(fixture), '<child-cmp><div>SSR ghost</div><div>Initial</div></child-cmp>');
    replaceMetadata(BlockNgDef, Block2NgDef);
    fixture.detectChanges();
    expect(htmlOf(fixture), '<child-cmp><div>Replaced</div></child-cmp>');
  });

  test('should rethrow the errors of the new view', () {
    create(FailingRootNgDef);
    expect(() => replaceMetadata(FailingNgDef, Failing2NgDef),
        throwsA(isA<StateError>().having((e) => e.message, 'message', 'cannot create')));
  });
}

/// A matcher of the records of [injected].
Matcher _matches((Object, Object, String, String) expected) => isA<(Object, Object?, String, String)>()
    .having((r) => r.$1, 'directive', expected.$1)
    .having((r) => r.$2, 'component', expected.$2)
    .having((r) => r.$3, 'provider', expected.$3)
    .having((r) => r.$4, 'view provider', expected.$4);
