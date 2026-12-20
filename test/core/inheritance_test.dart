// Port of angular/packages/core/test/acceptance/inherit_definition_feature_spec.ts.
//
// Angular's spec repeats the same cases for each kind of inheritance; here
// the superclasses of every kind declare all the members, and one table
// checks the subclasses.
import 'package:ngx_next/animations.dart';
import 'package:ngx_next/animations_browser.dart' show provideNoopAnimations;
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'inheritance_test.ngx.dart';

final List<String> fired = [];

@Directive(selector: '[childDir]')
class ChildDir {}

/// The members that the superclasses of all the kinds declare.
abstract class Hooks
    implements OnInit, DoCheck, AfterContentInit, AfterContentChecked, AfterViewInit, AfterViewChecked, OnDestroy {
  @override
  void ngOnInit() => fired.add('super init');
  @override
  void ngDoCheck() => fired.add('super do check');
  @override
  void ngAfterContentInit() => fired.add('super after content init');
  @override
  void ngAfterContentChecked() => fired.add('super after content checked');
  @override
  void ngAfterViewInit() => fired.add('super after view init');
  @override
  void ngAfterViewChecked() => fired.add('super after view checked');
  @override
  void ngOnDestroy() => fired.add('super destroy');
}

class BareSuper extends Hooks {
  @Input()
  String foo = '';
  @Input()
  String baz = '';
  @Output()
  final EventEmitter<String> fooChange = EventEmitter<String>();
  @HostBinding('style.color')
  String color = 'red';
  @HostBinding('title')
  String get boundTitle => '$superTitle!!!';
  @Input()
  String superTitle = '';
  @ContentChildren(ChildDir)
  late QueryList<ChildDir> customDirs;
}

@Directive(selector: '[superDir]')
class SuperDirective extends Hooks {
  @Input()
  String foo = '';
  @Input()
  String baz = '';
  @Output()
  final EventEmitter<String> fooChange = EventEmitter<String>();
  @HostBinding('style.color')
  String color = 'red';
  @HostBinding('title')
  String get boundTitle => '$superTitle!!!';
  @Input()
  String superTitle = '';
  @ContentChildren(ChildDir)
  late QueryList<ChildDir> customDirs;
}

@Component(selector: 'super-comp', changeDetection: ChangeDetectionStrategy.eager, template: '<p>super</p>')
class SuperComponent extends Hooks {
  @Input()
  String foo = '';
  @Input()
  String baz = '';
  @Output()
  final EventEmitter<String> fooChange = EventEmitter<String>();
  @HostBinding('style.color')
  String color = 'red';
  @HostBinding('title')
  String get boundTitle => '$superTitle!!!';
  @Input()
  String superTitle = '';
  @ContentChildren(ChildDir)
  late QueryList<ChildDir> customDirs;
}

class BareOfDirective extends SuperDirective {
  @Input()
  String bar = '';
  @Output()
  final EventEmitter<String> barChange = EventEmitter<String>();
  @HostBinding('style.backgroundColor')
  String bg = 'black';
  @HostBinding('accessKey')
  String get boundAccessKey => '$superAccessKey???';
  @Input()
  String superAccessKey = '';
}

class BareOfComponent extends SuperComponent {
  @Input()
  String bar = '';
  @Output()
  final EventEmitter<String> barChange = EventEmitter<String>();
  @HostBinding('style.backgroundColor')
  String bg = 'black';
  @HostBinding('accessKey')
  String get boundAccessKey => '$superAccessKey???';
  @Input()
  String superAccessKey = '';
}

@Directive(selector: '[ofBare]')
class DirOfBare extends BareSuper {
  @override
  @Input()
  String baz = '';
  @Input()
  String qux = '';
  @override
  void ngOnInit() {
    fired.add('sub init');
    fooChange.emit('test1');
  }
}

@Directive(selector: '[ofDirective]')
class DirOfDirective extends SuperDirective {
  @override
  @Input()
  String baz = '';
  @Input()
  String qux = '';
  @override
  void ngOnInit() {
    fired.add('sub init');
    fooChange.emit('test1');
  }
}

@Directive(selector: '[ofBareOfDirective]')
class DirOfBareOfDirective extends BareOfDirective {
  @override
  @Input()
  String baz = '';
  @Input()
  String qux = '';
  @override
  void ngOnInit() {
    fired.add('sub init');
    fooChange.emit('test1');
    barChange.emit('test2');
  }
}

@Component(selector: 'of-bare', changeDetection: ChangeDetectionStrategy.eager, template: '<ul><ng-content></ng-content></ul>')
class CompOfBare extends BareSuper {
  @override
  @Input()
  String baz = '';
  @Input()
  String qux = '';
  @override
  void ngOnInit() {
    fired.add('sub init');
    fooChange.emit('test1');
  }
}

@Component(selector: 'of-directive', changeDetection: ChangeDetectionStrategy.eager, template: '<ul><ng-content></ng-content></ul>')
class CompOfDirective extends SuperDirective {
  @override
  @Input()
  String baz = '';
  @Input()
  String qux = '';
  @override
  void ngOnInit() {
    fired.add('sub init');
    fooChange.emit('test1');
  }
}

@Component(selector: 'of-bare-of-directive', changeDetection: ChangeDetectionStrategy.eager, template: '<ul><ng-content></ng-content></ul>')
class CompOfBareOfDirective extends BareOfDirective {
  @override
  @Input()
  String baz = '';
  @Input()
  String qux = '';
  @override
  void ngOnInit() {
    fired.add('sub init');
    fooChange.emit('test1');
    barChange.emit('test2');
  }
}

@Component(selector: 'of-component', changeDetection: ChangeDetectionStrategy.eager, template: '<ul><ng-content></ng-content></ul>')
class CompOfComponent extends SuperComponent {
  @override
  @Input()
  String baz = '';
  @Input()
  String qux = '';
  @override
  void ngOnInit() {
    fired.add('sub init');
    fooChange.emit('test1');
  }
}

@Component(selector: 'of-bare-of-component', changeDetection: ChangeDetectionStrategy.eager, template: '<ul><ng-content></ng-content></ul>')
class CompOfBareOfComponent extends BareOfComponent {
  @override
  @Input()
  String baz = '';
  @Input()
  String qux = '';
  @override
  void ngOnInit() {
    fired.add('sub init');
    fooChange.emit('test1');
    barChange.emit('test2');
  }
}

/// The shown subclass and what its outputs emitted.
abstract class Shows {
  final WritableSignal<bool> showing = signal(true);
  String foo = '';
  String bar = '';
}

@Component(template: r'''
<p ofBare *ngIf="showing()" [foo]="'a'" [baz]="'c'" [qux]="'d'" superTitle="test1" (fooChange)="foo = $event"
  ><i childDir></i><i childDir></i></p>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf, ChildDir, DirOfBare])
class ShowsDirOfBare extends Shows {
  @ViewChild(DirOfBare)
  DirOfBare? sub;
}

@Component(template: r'''
<p ofDirective *ngIf="showing()" [foo]="'a'" [baz]="'c'" [qux]="'d'" superTitle="test1" (fooChange)="foo = $event"
  ><i childDir></i><i childDir></i></p>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf, ChildDir, DirOfDirective])
class ShowsDirOfDirective extends Shows {
  @ViewChild(DirOfDirective)
  DirOfDirective? sub;
}

@Component(template: r'''
<p ofBareOfDirective *ngIf="showing()" [foo]="'a'" [bar]="'b'" [baz]="'c'" [qux]="'d'" superTitle="test1"
    superAccessKey="test2" (fooChange)="foo = $event" (barChange)="bar = $event"
  ><i childDir></i><i childDir></i></p>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf, ChildDir, DirOfBareOfDirective])
class ShowsDirOfBareOfDirective extends Shows {
  @ViewChild(DirOfBareOfDirective)
  DirOfBareOfDirective? sub;
}

@Component(template: r'''
<of-bare *ngIf="showing()" [foo]="'a'" [baz]="'c'" [qux]="'d'" superTitle="test1" (fooChange)="foo = $event"
  ><i childDir></i><i childDir></i></of-bare>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf, ChildDir, CompOfBare])
class ShowsCompOfBare extends Shows {
  @ViewChild(CompOfBare)
  CompOfBare? sub;
}

@Component(template: r'''
<of-directive *ngIf="showing()" [foo]="'a'" [baz]="'c'" [qux]="'d'" superTitle="test1" (fooChange)="foo = $event"
  ><i childDir></i><i childDir></i></of-directive>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf, ChildDir, CompOfDirective])
class ShowsCompOfDirective extends Shows {
  @ViewChild(CompOfDirective)
  CompOfDirective? sub;
}

@Component(template: r'''
<of-bare-of-directive *ngIf="showing()" [foo]="'a'" [bar]="'b'" [baz]="'c'" [qux]="'d'" superTitle="test1"
    superAccessKey="test2" (fooChange)="foo = $event" (barChange)="bar = $event"
  ><i childDir></i><i childDir></i></of-bare-of-directive>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf, ChildDir, CompOfBareOfDirective])
class ShowsCompOfBareOfDirective extends Shows {
  @ViewChild(CompOfBareOfDirective)
  CompOfBareOfDirective? sub;
}

@Component(template: r'''
<of-component *ngIf="showing()" [foo]="'a'" [baz]="'c'" [qux]="'d'" superTitle="test1" (fooChange)="foo = $event"
  ><i childDir></i><i childDir></i></of-component>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf, ChildDir, CompOfComponent])
class ShowsCompOfComponent extends Shows {
  @ViewChild(CompOfComponent)
  CompOfComponent? sub;
}

@Component(template: r'''
<of-bare-of-component *ngIf="showing()" [foo]="'a'" [bar]="'b'" [baz]="'c'" [qux]="'d'" superTitle="test1"
    superAccessKey="test2" (fooChange)="foo = $event" (barChange)="bar = $event"
  ><i childDir></i><i childDir></i></of-bare-of-component>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf, ChildDir, CompOfBareOfComponent])
class ShowsCompOfBareOfComponent extends Shows {
  @ViewChild(CompOfBareOfComponent)
  CompOfBareOfComponent? sub;
}

// ----- view queries --------------------------------------------------------

class BareWithViewQuery {
  @ViewChildren(ChildDir)
  late QueryList<ChildDir> customDirs;
}

@Component(selector: 'super-view-query', changeDetection: ChangeDetectionStrategy.eager, template: '<p>super</p>')
class CompWithViewQuery {
  @ViewChildren(ChildDir)
  late QueryList<ChildDir> customDirs;
}

class BareOfViewQuery extends CompWithViewQuery {}

@Component(
    template: '<ul><li childDir *ngFor="let item of items">{{ item }}</li></ul>', changeDetection: ChangeDetectionStrategy.eager, imports: [NgFor, ChildDir])
class ViewQueryOfBare extends BareWithViewQuery {
  final List<int> items = [1, 2, 3, 4, 5];
}

@Component(
    template: '<ul><li childDir *ngFor="let item of items">{{ item }}</li></ul>', changeDetection: ChangeDetectionStrategy.eager, imports: [NgFor, ChildDir])
class ViewQueryOfComponent extends CompWithViewQuery {
  final List<int> items = [1, 2, 3, 4, 5];
}

@Component(
    template: '<ul><li childDir *ngFor="let item of items">{{ item }}</li></ul>', changeDetection: ChangeDetectionStrategy.eager, imports: [NgFor, ChildDir])
class ViewQueryOfBareOfComponent extends BareOfViewQuery {
  final List<int> items = [1, 2, 3, 4, 5];
}

// ----- several subclasses --------------------------------------------------

final List<String> log = [];

@Directive(selector: '[baseStyles]')
class BaseStyles {
  @HostBinding('style.background-color')
  String get backgroundColor {
    log.add('Base.backgroundColor');
    return 'white';
  }
}

@Directive(selector: '[superStyles]')
class SuperStyles extends BaseStyles {
  @HostBinding('style.color')
  String get color {
    log.add('Super.color');
    return 'blue';
  }
}

@Directive(selector: '[subDir1]')
class Sub1 extends SuperStyles {
  @HostBinding('style.height')
  String get height {
    log.add('Sub1.height');
    return '200px';
  }
}

@Directive(selector: '[subDir2]')
class Sub2 extends SuperStyles {
  @HostBinding('style.width')
  String get width {
    log.add('Sub2.width');
    return '100px';
  }
}

@Component(template: '<div subDir1 subDir2></div>', changeDetection: ChangeDetectionStrategy.eager, imports: [Sub1, Sub2])
class TwoSubclasses {}

// ----- ngOnChanges ---------------------------------------------------------

abstract class ChangesBase {
  @Input()
  Object? inputBase;
  Object? get input;
}

abstract class UndecoratedChanges extends ChangesBase implements OnChanges {
  int changes = 0;
  @override
  void ngOnChanges(Map<String, SimpleChange> changes) => this.changes++;
}

@Component(selector: 'changes-comp', changeDetection: ChangeDetectionStrategy.eager, template: '')
class ChangesComp extends UndecoratedChanges {
  @override
  @Input()
  Object? input;
}

@Directive(selector: '[changesDir]')
class ChangesSuperDir implements OnChanges {
  @Input()
  String someInput = '';
  int changes = 0;
  @override
  void ngOnChanges(Map<String, SimpleChange> changes) => this.changes++;
}

@Directive(selector: '[changesSub]')
class ChangesSubDir extends ChangesSuperDir {}

@Component(
    template: '<changes-comp [input]="value"></changes-comp><p changesSub [someInput]="value"></p>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [ChangesComp, ChangesSubDir])
class ChangesApp {
  @ViewChild(ChangesComp)
  late ChangesComp comp;
  @ViewChild(ChangesSubDir)
  late ChangesSubDir dir;
  String value = 'hello';
}

// ----- input transforms ----------------------------------------------------

String transformed(Object? v) => '$v-transformed';

@Directive()
class TransformBase {
  @Input(null, false, transformed)
  String someInput = '';
  @Input('publicName', false, transformed)
  String fieldName = '';
}

@Directive(selector: '[redeclared]', inputs: ['someInput'])
class RedeclaredInput extends TransformBase {}

@Directive(selector: '[inherited]')
class InheritedInput extends TransformBase {}

@Component(
    template: '<p redeclared someInput="newValue"></p><p inherited publicName="newValue"></p>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [RedeclaredInput, InheritedInput])
class TransformApp {
  @ViewChild(RedeclaredInput)
  late RedeclaredInput redeclared;
  @ViewChild(InheritedInput)
  late InheritedInput inherited;
}

// ----- listeners -----------------------------------------------------------

@Component(selector: 'app-base', changeDetection: ChangeDetectionStrategy.eager, template: 'base')
class BaseListener {
  @HostListener('click')
  void clicked() => log.add('Base.clicked');
}

@Component(selector: 'app-child', changeDetection: ChangeDetectionStrategy.eager, template: 'child')
class ChildListener extends BaseListener {
  @HostListener('focus')
  void focused() {}
  @override
  void clicked() => log.add('Child.clicked');
}

@Component(selector: 'app-grand-child', changeDetection: ChangeDetectionStrategy.eager, template: 'grand-child')
class GrandChildListener extends ChildListener {
  @HostListener('blur')
  void blurred() {}
  @override
  void clicked() => log.add('GrandChild.clicked');
}

@Component(
    template: '<app-base></app-base><app-child></app-child><app-grand-child></app-grand-child>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [BaseListener, ChildListener, GrandChildListener])
class ListenersApp {}

// ----- animations ----------------------------------------------------------

@Component(selector: 'super-animated', template: '...', host: {
  '[@animation1]': 'colorExp',
  '[@animation2]': 'opacityExp'
}, changeDetection: ChangeDetectionStrategy.eager, animations: [
  trigger('animation1', [
    state('color', style({'color': 'red'}))
  ]),
  trigger('animation2', [
    state('opacity', style({'opacity': '0.5'}))
  ]),
])
class SuperAnimated {
  String colorExp = 'color';
  String opacityExp = 'opacity';
}

class IntermediateAnimated extends SuperAnimated {
  @Input()
  String bar = '';
}

@Component(selector: 'composed-animations', template: '<div>my-comp</div>', host: {
  '[@animation1]': 'colorExp',
  '[@animation3]': 'bgExp'
}, changeDetection: ChangeDetectionStrategy.eager, animations: [
  trigger('animation1', [
    state('color', style({'color': 'blue'}))
  ]),
  trigger('animation3', [
    state('bg', style({'backgroundColor': 'green'}))
  ]),
])
class ComposedAnimations extends IntermediateAnimated {
  String bgExp = 'bg';
}

@Component(selector: 'only-triggers', template: '...', changeDetection: ChangeDetectionStrategy.eager, animations: [
  trigger('animation1', [
    state('color', style({'color': 'red'}))
  ])
])
class OnlyTriggers {}

@Directive()
abstract class AbstractAnimated extends OnlyTriggers {
  @Input()
  String bar = '';
}

@Component(selector: 'inherited-animations', template: '<div>my-comp</div>', changeDetection: ChangeDetectionStrategy.eager, host: {'[@animation1]': 'colorExp'})
class InheritedAnimations extends AbstractAnimated {
  String colorExp = 'color';
}

@Component(
    template: '<composed-animations></composed-animations><inherited-animations></inherited-animations>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [ComposedAnimations, InheritedAnimations])
class AnimationsApp {}

void main() {
  registerTestBedHooks(setUp, tearDown);
  setUp(() {
    fired.clear();
    log.clear();
  });

  SElement one(ComponentFixture<Object?> fixture, String selector) =>
      querySelectorAll(fixture.nativeElement, selector).first as SElement;

  <String, (ComponentDef<Shows>, String, {bool bare})>{
    'a directive of a bare class': (ShowsDirOfBareNgDef, 'p', bare: false),
    'a directive of a directive': (ShowsDirOfDirectiveNgDef, 'p', bare: false),
    'a directive of a bare class of a directive': (ShowsDirOfBareOfDirectiveNgDef, 'p', bare: true),
    'a component of a bare class': (ShowsCompOfBareNgDef, 'of-bare', bare: false),
    'a component of a directive': (ShowsCompOfDirectiveNgDef, 'of-directive', bare: false),
    'a component of a bare class of a directive': (
      ShowsCompOfBareOfDirectiveNgDef,
      'of-bare-of-directive',
      bare: true
    ),
    'a component of a component': (ShowsCompOfComponentNgDef, 'of-component', bare: false),
    'a component of a bare class of a component': (
      ShowsCompOfBareOfComponentNgDef,
      'of-bare-of-component',
      bare: true
    ),
  }.forEach((name, c) {
    test('$name inherits hooks, inputs, outputs, host bindings and content queries', () {
      final (def, selector, :bare) = c;
      final fixture = TestBed.createComponent(def)..detectChanges(false);
      final app = fixture.componentInstance;
      expect(fired, [
        'sub init',
        'super do check',
        'super after content init',
        'super after content checked',
        'super after view init',
        'super after view checked',
      ]);
      final dynamic sub = (app as dynamic).sub;
      expect([sub.foo, sub.baz, sub.qux, app.foo], ['a', 'c', 'd', 'test1']);
      expect((sub.customDirs as QueryList<ChildDir>).length, 2);
      final host = one(fixture, selector);
      expect(host.getAttribute('title'), 'test1!!!');
      expect(host.getAttribute('style'), contains('color: red'));
      if (bare) {
        expect([sub.bar, app.bar, host.getAttribute('accesskey')], ['b', 'test2', 'test2???']);
        expect(host.getAttribute('style'), contains('background-color: black'));
      }
      fired.clear();
      app.showing.set(false);
      fixture.detectChanges();
      expect(fired, ['super destroy']);
    });
  });

  test('view queries are inherited', () {
    final ofBare = TestBed.createComponent(ViewQueryOfBareNgDef)..detectChanges();
    expect(ofBare.componentInstance.customDirs.length, 5);
    final ofComponent = TestBed.createComponent(ViewQueryOfComponentNgDef)..detectChanges();
    expect(ofComponent.componentInstance.customDirs.length, 5);
    final ofBareOfComponent = TestBed.createComponent(ViewQueryOfBareOfComponentNgDef)..detectChanges();
    expect(ofBareOfComponent.componentInstance.customDirs.length, 5);
  });

  test('several subclasses run the host bindings of their superclasses once each', () {
    TestBed.createComponent(TwoSubclassesNgDef).detectChanges(false);
    expect(log, [
      'Base.backgroundColor', 'Super.color', 'Sub1.height', //
      'Base.backgroundColor', 'Super.color', 'Sub2.width',
    ]);
  });

  test('ngOnChanges is inherited', () {
    final fixture = TestBed.createComponent(ChangesAppNgDef)..detectChanges();
    final c = fixture.componentInstance;
    expect([c.comp.changes, c.dir.changes], [1, 1]);
    c.value = 'bye';
    fixture.detectChanges();
    expect([c.comp.changes, c.dir.changes], [2, 2]);
  });

  test('input transforms are inherited unless the input is declared again', () {
    final c = (TestBed.createComponent(TransformAppNgDef)..detectChanges()).componentInstance;
    expect([c.redeclared.someInput, c.inherited.fieldName], ['newValue', 'newValue-transformed']);
  });

  test('host listeners are inherited once', () {
    final fixture = TestBed.createComponent(ListenersAppNgDef)..detectChanges();
    for (final selector in ['app-base', 'app-child', 'app-grand-child']) {
      dispatchEvent(one(fixture, selector), 'click');
    }
    expect(log, ['Base.clicked', 'Child.clicked', 'GrandChild.clicked']);
  });

  test('animations are inherited and composed', () {
    TestBed.configureTestingModule(providers: [ValueProvider(PLATFORM_ID, 'browser'), provideNoopAnimations()]);
    final fixture = TestBed.createComponent(AnimationsAppNgDef)..detectChanges();
    final composed = one(fixture, 'composed-animations').getAttribute('style');
    expect(composed, allOf(contains('color: blue'), contains('opacity: 0.5'), contains('background-color: green')));
    expect(one(fixture, 'inherited-animations').getAttribute('style'), contains('color: red'));
  });
}
