// Port of angular/packages/core/test/acceptance/change_detection_spec.ts.
//
// The components that Angular's spec leaves with the default strategy of its
// compiler (OnPush) name it here. `provideCheckNoChangesConfig` is tested by
// environment/environment_test.dart.
import 'dart:async';

import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement, SNode;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'change_detection_test.ngx.dart';

const onPush = ChangeDetectionStrategy.onPush;

@Directive(selector: '[viewManipulation]', exportAs: 'vm')
class ViewManipulation {
  final TemplateRef<Object?> _template = inject<TemplateRef<Object?>>(TemplateRef);
  final ViewContainerRef vcRef = inject<ViewContainerRef>(ViewContainerRef);
  final ApplicationRef _appRef = inject<ApplicationRef>(ApplicationRef);

  EmbeddedViewRef<Object?> insertIntoVcRef() => vcRef.createEmbeddedView(_template, const <String, Object?>{});

  EmbeddedViewRef<Object?> insertIntoAppRef() {
    final view = _template.createEmbeddedView(const <String, Object?>{});
    _appRef.attachView(view);
    return view;
  }
}

@Component(
    template: "<ng-template #vm=\"vm\" viewManipulation>{{ 'change-detected' }}</ng-template>",
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [ViewManipulation])
class Manipulated {
  @ViewChild(ViewManipulation, static: true)
  late ViewManipulation vm;
}

@Component(template: '', changeDetection: onPush)
class OnPushChecks implements DoCheck {
  final ChangeDetectorRef cdRef = inject<ChangeDetectorRef>(ChangeDetectorRef);
  int checks = 0;
  @override
  void ngDoCheck() => checks++;
}

@Component(template: '', changeDetection: ChangeDetectionStrategy.eager)
class EagerChecks implements DoCheck {
  int checks = 0;
  @override
  void ngDoCheck() => checks++;
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<ng-template #template></ng-template>')
class Container {
  @ViewChild('template', read: ViewContainerRef, static: true)
  late ViewContainerRef vcr;
}

@Component(template: '''
<div>{{ component() }}</div>
<ng-template viewManipulation>{{ embedded() }}</ng-template>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [ViewManipulation])
class Counting {
  @ViewChild(ViewManipulation, static: true)
  late ViewManipulation vm;
  int componentView = 0;
  int embeddedView = 0;
  String component() {
    componentView++;
    return '';
  }

  String embedded() {
    embeddedView++;
    return '';
  }
}

@Component(
    template: '<button (click)="noop()">Trigger change detection</button><div>{{ increment() }}</div>',
    changeDetection: onPush)
class DynamicComp {
  static int counter = 0;
  String increment() {
    counter++;
    return '';
  }

  void noop() {}
}

@Component(
    selector: 'child',
    template: '<ng-container *viewManipulation>{{ data() }}</ng-container>',
    imports: [ViewManipulation],
    changeDetection: onPush)
class SignalChild {
  static final WritableSignal<String> shared = signal('initial');
  final WritableSignal<String> data = shared;
  @ViewChild(ViewManipulation, static: true)
  late ViewManipulation vm;
}

@Component(template: '<child/>', changeDetection: ChangeDetectionStrategy.eager, imports: [SignalChild])
class SignalParent {
  @ViewChild(SignalChild, static: true)
  late SignalChild child;
}

@Component(template: '{{ counter }}|<ng-template #vc></ng-template>', changeDetection: onPush)
class OnPushCounter {
  int counter = 0;
  @ViewChild('vc', read: ViewContainerRef)
  ViewContainerRef? vcRef;
}

@Component(template: 'dynamic|{{ binding }}', changeDetection: onPush)
class DynamicCmpt {
  @Input()
  String binding = 'binding';
}

@Component(selector: 'has-host-binding', template: '..', host: {'[class.x]': 'x'}, changeDetection: onPush)
class HasHostBinding {
  bool x = true;
}

@Component(
    selector: 're-entrant',
    template: '<has-host-binding></has-host-binding>',
    imports: [HasHostBinding],
    changeDetection: onPush)
class ReEntrant {
  final ChangeDetectorRef _cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  int _input = 0;
  int get input => _input;
  @Input()
  set input(int value) {
    _input = value;
    _cdr.detectChanges();
  }
}

@Component(template: '<re-entrant [input]="3"></re-entrant>', imports: [ReEntrant], changeDetection: onPush)
class ReEntrantRoot {}

@Component(
    selector: 'my-comp',
    template: '{{ doCheckCount }} - {{ name }} <button (click)="onClick()"></button>',
    changeDetection: onPush)
class MyComponent implements DoCheck {
  @Input()
  String name = 'Nancy';
  int doCheckCount = 0;
  @override
  void ngDoCheck() => doCheckCount++;
  void onClick() {}
}

@Component(template: '<my-comp [name]="name"></my-comp>', changeDetection: ChangeDetectionStrategy.eager, imports: [MyComponent])
class MyApp {
  @ViewChild(MyComponent)
  late MyComponent comp;
  String name = 'Nancy';
}

@Component(
    template: '<my-comp></my-comp><button id="parent" (click)="noop()"></button>',
    imports: [MyComponent],
    changeDetection: onPush)
class ButtonSibling {
  @ViewChild(MyComponent)
  late MyComponent comp;
  void noop() {}
}

@Component(
    selector: 'button-parent',
    template: '{{ doCheckCount }} - <my-comp></my-comp>',
    imports: [MyComponent],
    changeDetection: onPush)
class ButtonParent implements DoCheck {
  @ViewChild(MyComponent)
  late MyComponent comp;
  int doCheckCount = 0;
  @override
  void ngDoCheck() => doCheckCount++;
}

@Component(template: '<button-parent></button-parent>', changeDetection: ChangeDetectionStrategy.eager, imports: [ButtonParent])
class MyButtonApp {
  @ViewChild(ButtonParent)
  late ButtonParent parent;
}

@Directive(selector: '[emitter]')
class Emitter implements OnInit {
  @Output()
  final EventEmitter<String> event = EventEmitter<String>();
  @override
  void ngOnInit() => Timer.run(() => event.emit('new message'));
}

@Component(
    template: r'{{ message }} <ng-template emitter (event)="message = $event"></ng-template>',
    imports: [Emitter],
    changeDetection: onPush)
class EmitterApp {
  String message = 'initial message';
}

@Component(selector: 'cdr-comp', template: '{{ name }}', changeDetection: onPush)
class CdrComp implements DoCheck {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  int doCheckCount = 0;
  String name = 'Nancy';
  @override
  void ngDoCheck() => doCheckCount++;
}

@Component(selector: 'parent-comp', template: '{{ doCheckCount }} - <cdr-comp></cdr-comp>', changeDetection: ChangeDetectionStrategy.eager, imports: [CdrComp])
class ParentComp implements DoCheck {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  @ViewChild(CdrComp)
  late CdrComp myComp;
  int doCheckCount = 0;
  @override
  void ngDoCheck() => doCheckCount++;
}

@Directive(selector: '[dir]')
class Dir {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
}

@Component(template: '<cdr-comp dir></cdr-comp>', imports: [CdrComp, Dir], changeDetection: onPush)
class DirOnComponent {
  @ViewChild(CdrComp)
  late CdrComp myComp;
  @ViewChild(Dir)
  late Dir dir;
}

@Component(template: '{{ value }}<div dir></div>', changeDetection: ChangeDetectionStrategy.eager, imports: [Dir])
class DirOnElement {
  @ViewChild(Dir)
  late Dir dir;
  String value = '';
}

@Component(template: '{{ name }}<div *ngIf="showing" dir></div>', imports: [NgIf, Dir], changeDetection: onPush)
class DirInEmbedded {
  @ViewChild(Dir)
  late Dir dir;
  bool showing = true;
  String name = 'Amelia';
}

@Component(template: '{{ value }}', changeDetection: onPush)
class DetectsInOnInit implements OnInit {
  final ChangeDetectorRef _cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  int value = 0;
  @override
  void ngOnInit() {
    value++;
    _cdr.detectChanges();
  }
}

@Component(template: '{{ value }}', changeDetection: onPush)
class DetectsInDoCheck implements DoCheck {
  final ChangeDetectorRef _cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  int value = 0;
  @override
  void ngDoCheck() {
    value++;
    _cdr.detectChanges();
  }
}

/// The lifecycle hook where [RecursiveChild] and [MarksInHook] act.
String activeHook = '';

@Component(selector: 'child-comp', template: '{{ inp }}', changeDetection: onPush)
class RecursiveChild implements OnInit, AfterContentInit, AfterViewInit, OnChanges {
  final RecursiveParent _parent = inject<RecursiveParent>(RecursiveParent);
  @Input()
  Object? inp = '';
  int count = 0;
  @override
  void ngOnInit() => _check('OnInit');
  @override
  void ngAfterContentInit() => _check('AfterContentInit');
  @override
  void ngAfterViewInit() => _check('AfterViewInit');
  @override
  void ngOnChanges(Map<String, SimpleChange> changes) => _check('OnChanges');

  void _check(String hook) {
    if (hook != activeHook) return;
    if (++count > 1) throw StateError('ng$hook should be called only once!');
    _parent.cdr.detectChanges();
  }
}

@Component(template: '<child-comp [inp]="true"></child-comp>', imports: [RecursiveChild], changeDetection: onPush)
class RecursiveParent {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
}

@Component(template: '<div *ngIf="visible" #ref>Visible text</div>', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf])
class DetectsInQuery implements AfterViewInit {
  final ChangeDetectorRef _cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  @ViewChildren('ref')
  late QueryList<Object?> ref;
  bool visible = false;
  @override
  void ngAfterViewInit() => ref.changes.listen((_) {
        visible = false;
        _cdr.detectChanges();
      });
}

@Component(selector: 'structural-comp', changeDetection: ChangeDetectionStrategy.eager, template: '{{ value }}')
class StructuralComp {
  final ViewContainerRef _vcr = inject<ViewContainerRef>(ViewContainerRef);
  @Input()
  TemplateRef<Object?>? tmp;
  String value = 'one';
  EmbeddedViewRef<Object?> create() => _vcr.createEmbeddedView(tmp!, {'ctx': this});
}

@Component(
    template: '<ng-template #foo let-ctx="ctx">{{ ctx.value }}</ng-template><structural-comp [tmp]="foo"></structural-comp>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [StructuralComp])
class WithContext {
  @ViewChild(StructuralComp)
  late StructuralComp structuralComp;
}

@Component(
    template: '<ng-template #foo>Template text</ng-template><structural-comp [tmp]="foo"></structural-comp>',
    imports: [StructuralComp],
    changeDetection: onPush)
class WithText {
  @ViewChild(StructuralComp)
  late StructuralComp structuralComp;
}

@Component(selector: 'detached-comp', changeDetection: ChangeDetectionStrategy.eager, template: '{{ value }}')
class DetachedComp implements DoCheck {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  String value = 'one';
  int doCheckCount = 0;
  @override
  void ngDoCheck() => doCheckCount++;
}

@Component(template: '<detached-comp></detached-comp>', changeDetection: ChangeDetectionStrategy.eager, imports: [DetachedComp])
class DetachedApp {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  @ViewChild(DetachedComp)
  late DetachedComp comp;
}

@Component(selector: 'on-push-input', template: '{{ value }}', changeDetection: onPush)
class OnPushInput {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  @Input()
  String value = '';
}

@Component(template: '<on-push-input [value]="value"></on-push-input>', changeDetection: ChangeDetectionStrategy.eager, imports: [OnPushInput])
class OnPushApp {
  @ViewChild(OnPushInput)
  late OnPushInput onPushComp;
  String value = '';
}

@Component(selector: 'on-push-comp', template: '{{ value }}', changeDetection: onPush)
class OnPushComp implements DoCheck {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  String value = 'one';
  int doCheckCount = 0;
  @override
  void ngDoCheck() => doCheckCount++;
}

@Component(template: '{{ value }} - <on-push-comp></on-push-comp>', imports: [OnPushComp], changeDetection: onPush)
class OnPushParent {
  @ViewChild(OnPushComp)
  late OnPushComp comp;
  String value = 'one';
}

@Component(
    template: '{{ value }} - <on-push-comp *ngIf="showing"></on-push-comp>',
    imports: [NgIf, OnPushComp],
    changeDetection: onPush)
class EmbeddedViewParent {
  @ViewChild(OnPushComp)
  late OnPushComp comp;
  String value = 'one';
  bool showing = true;
}

@Component(
    selector: 'insertion',
    template: '<ng-container [ngTemplateOutlet]="template"></ng-container>',
    imports: [NgTemplateOutlet],
    changeDetection: onPush)
class Insertion {
  @Input()
  TemplateRef<Object?>? template;
}

@Component(template: '''
<insertion [template]="ref"></insertion>
<ng-template #ref><span>{{ value | async }}</span></ng-template>
''', imports: [Insertion, AsyncPipe], changeDetection: onPush)
class Declaration {
  final StreamController<String> controller = StreamController<String>.broadcast(sync: true);
  late final Stream<String> value = controller.stream;
}

@Component(selector: 'no-changes-comp', changeDetection: ChangeDetectionStrategy.eager, template: '{{ value }}')
class NoChangesComp implements DoCheck, AfterContentChecked, AfterViewChecked {
  int value = 1;
  int doCheckCount = 0;
  int contentCheckCount = 0;
  int viewCheckCount = 0;
  @override
  void ngDoCheck() => doCheckCount++;
  @override
  void ngAfterContentChecked() => contentCheckCount++;
  @override
  void ngAfterViewChecked() => viewCheckCount++;
}

@Component(template: '{{ value }} - <no-changes-comp></no-changes-comp>', changeDetection: ChangeDetectionStrategy.eager, imports: [NoChangesComp])
class NoChangesApp {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  @ViewChild(NoChangesComp, static: true)
  late NoChangesComp comp;
  int value = 1;
}

@Component(template: '<span *ngIf="showing">{{ showing }}</span>', imports: [NgIf], changeDetection: onPush)
class EmbeddedViewApp {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  bool showing = true;
}

@Component(selector: 'marks-in-hook', template: '<p>{{ text }}</p>', changeDetection: onPush)
class MarksInHook implements OnInit, DoCheck, AfterContentInit, AfterContentChecked, AfterViewInit, AfterViewChecked {
  final ChangeDetectorRef _cdRef = inject<ChangeDetectorRef>(ChangeDetectorRef);
  String text = 'initial';
  void _mark(String hook) {
    if (hook == activeHook) _cdRef.markForCheck();
  }

  @override
  void ngOnInit() => _mark('ngOnInit');
  @override
  void ngDoCheck() => _mark('ngDoCheck');
  @override
  void ngAfterContentInit() => _mark('ngAfterContentInit');
  @override
  void ngAfterContentChecked() => _mark('ngAfterContentChecked');
  @override
  void ngAfterViewInit() => _mark('ngAfterViewInit');
  @override
  void ngAfterViewChecked() => _mark('ngAfterViewChecked');
}

@Component(template: '<marks-in-hook></marks-in-hook>', changeDetection: ChangeDetectionStrategy.eager, imports: [MarksInHook])
class MarksInHookApp {
  @ViewChild(MarksInHook)
  late MarksInHook onPushComp;
}

/// The expressions that change after they were checked.
abstract class Unstable implements AfterViewChecked {
  String a = 'a';
  bool flag = true;
  String text = 'initial';
  String color = 'red';
  Map<String, Object?> styles = {'color': 'red', 'margin': '10px'};
  String styleText = 'color: red';
  String classText = 'a';
  List<String> classList = ['a'];
  @override
  void ngAfterViewChecked() {
    flag = false;
    text = 'changed';
    color = 'green';
    styles = {'color': 'green', 'margin': '20px'};
    styleText = 'color: green';
    classText = 'b';
    classList = ['b'];
  }
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<div [id]="text"></div>')
class UnstableProperty extends Unstable {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<div [attr.id]="text"></div>')
class UnstableAttribute extends Unstable {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<div attr.id="Expressions: {{ a }} and {{ text }}!"></div>')
class UnstableAttributeInterpolation extends Unstable {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<div id="Expressions: {{ a }} and {{ text }}!"></div>')
class UnstablePropertyInterpolation extends Unstable {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: 'Expressions: {{ a }} and {{ text }}!')
class UnstableText extends Unstable {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<div id="Prop interpolation: {{ a }}"></div>Text interpolation: {{ text }}.')
class UnstableTextAfterProperty extends Unstable {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<div [style.color]="color"></div>')
class UnstableStyle extends Unstable {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<div [class.someClass]="flag"></div>')
class UnstableClass extends Unstable {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<div i18n>Expression: {{ text }}</div>')
class UnstableI18n extends Unstable {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<div i18n-title title="Expression: {{ text }}"></div>')
class UnstableI18nProperty extends Unstable {}

@Component(template: '...', changeDetection: ChangeDetectionStrategy.eager, host: {'[id]': 'text'})
class UnstableHostProperty extends Unstable {}

@Component(template: '...', changeDetection: ChangeDetectionStrategy.eager, host: {'[style.color]': 'color'})
class UnstableHostStyle extends Unstable {}

@Component(template: '...', changeDetection: ChangeDetectionStrategy.eager, host: {'[class.someClass]': 'flag'})
class UnstableHostClass extends Unstable {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<div [style]="styleText"></div>')
class UnstableStyleText extends Unstable {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<div [class]="classText"></div>')
class UnstableClassText extends Unstable {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<div [class]="classList"></div>')
class UnstableClassList extends Unstable {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<div [class]="a" [class.someClass]="flag"></div>')
class UnstableClassWithMap extends Unstable {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<div [style]="{margin: 0}" [style.color]="color"></div>')
class UnstableStyleWithMap extends Unstable {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<div [style]="styles"></div>')
class UnstableStyleMap extends Unstable {}

void main() {
  registerTestBedHooks(setUp, tearDown);

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();
  String text(ComponentFixture<Object?> fixture) => (fixture.nativeElement as SElement).textContent.trim();
  Object one(ComponentFixture<Object?> fixture, String selector) =>
      querySelectorAll(fixture.nativeElement, selector).first;
  Matcher throwsMessage(Pattern message) => throwsA(predicate((e) => '$e'.contains(message), 'contains $message'));

  group('embedded views', () {
    test('inserted through ViewContainerRef are checked', () {
      final fixture = TestBed.createComponent(ManipulatedNgDef);
      fixture.componentInstance.vm.insertIntoVcRef();
      fixture.detectChanges();
      expect(text(fixture), 'change-detected');
    });

    test('attached to ApplicationRef are checked', () {
      final fixture = TestBed.createComponent(ManipulatedNgDef);
      final view = fixture.componentInstance.vm.insertIntoAppRef();
      fixture.detectChanges();
      TestBed.inject<ApplicationRef>(ApplicationRef).tick();
      expect((view.rootNodes.first as SNode).textContent, 'change-detected');
    });

    test('of an OnPush component are not checked when they are not dirty', () {
      final fixture = TestBed.createComponent(ContainerNgDef);
      final ref = fixture.componentInstance.vcr.createComponent(OnPushChecksNgDef);
      fixture.detectChanges(false);
      expect(ref.instance.checks, 1);
      fixture.detectChanges(false);
      expect(ref.instance.checks, 1);
      ref.instance.cdRef.markForCheck();
      fixture.detectChanges(false);
      expect(ref.instance.checks, 2);
    });

    test('of an eager component are checked', () {
      final fixture = TestBed.createComponent(ContainerNgDef);
      final ref = fixture.componentInstance.vcr.createComponent(EagerChecksNgDef);
      fixture.detectChanges(false);
      expect(ref.instance.checks, 1);
      fixture.detectChanges(false);
      expect(ref.instance.checks, 2);
    });

    test('are not checked while they are detached', () {
      final fixture = TestBed.createComponent(CountingNgDef);
      final c = fixture.componentInstance;
      final view = c.vm.insertIntoVcRef()..detach();
      fixture.detectChanges();
      expect([c.componentView, c.embeddedView], [2, 0]);
      view.reattach();
      fixture.detectChanges();
      expect([c.componentView, c.embeddedView], [4, 2]);
    });

    test('of a component are not checked while it is detached', () {
      DynamicComp.counter = 0;
      final fixture = TestBed.createComponent(ManipulatedNgDef);
      final ref = fixture.componentInstance.vm.vcRef.createComponent(DynamicCompNgDef);
      final button = one(fixture, 'button');
      fixture.detectChanges();
      expect(DynamicComp.counter, 1);
      void click() {
        dispatchEvent(button, 'click');
        fixture.detectChanges();
      }

      click();
      expect(DynamicComp.counter, 2);
      ref.changeDetectorRef.detach();
      click();
      expect(DynamicComp.counter, 2);
      ref.changeDetectorRef.reattach();
      click();
      expect(DynamicComp.counter, 3);
    });

    test('react to a signal in an OnPush component of an eager one', () async {
      SignalChild.shared.set('initial');
      TestBed.configureTestingModule(providers: [ValueProvider(ComponentFixtureAutoDetect, true)]);
      final fixture = TestBed.createComponent(SignalParentNgDef);
      await fixture.whenStable();
      expect(text(fixture), '');
      fixture.componentInstance.child.vm.insertIntoVcRef();
      await fixture.whenStable();
      expect(text(fixture), 'initial');
      SignalChild.shared.set('new');
      expect(fixture.isStable(), isFalse);
      await fixture.whenStable();
      expect(text(fixture), 'new');
    });
  });

  group('markForCheck', () {
    test('marks the OnPush ancestors of components created dynamically', () {
      final fixture = TestBed.createComponent(OnPushCounterNgDef)..detectChanges(false);
      expect(text(fixture), '0|');
      final ref = fixture.componentInstance.vcRef!.createComponent(DynamicCmptNgDef);
      fixture.detectChanges(false);
      expect(text(fixture), '0|dynamic|binding');
      fixture.componentInstance.counter = 1;
      fixture.detectChanges(false);
      expect(text(fixture), '0|dynamic|binding');
      ref.changeDetectorRef.markForCheck();
      fixture.detectChanges(false);
      expect(text(fixture), '1|dynamic|binding');
      ref.setInput('binding', 'updatedBinding');
      ref.changeDetectorRef
        ..markForCheck()
        ..detach();
      fixture.detectChanges(false);
      expect(text(fixture), '1|dynamic|binding');
      ref.changeDetectorRef.reattach();
      fixture.detectChanges(false);
      expect(text(fixture), '1|dynamic|updatedBinding');
    });

    test('re-entrant change detection', () {
      final fixture = create(ReEntrantRootNgDef);
      expect((one(fixture, 'has-host-binding') as SElement).getAttribute('class'), 'x');
    });
  });

  group('OnPush', () {
    test('components are checked on initialization, then only when dirty', () {
      final fixture = create(MyAppNgDef);
      final c = fixture.componentInstance;
      expect(text(fixture), '1 - Nancy');
      fixture.detectChanges();
      expect([c.comp.doCheckCount, text(fixture)], [2, '1 - Nancy']);
      fixture.detectChanges();
      expect(c.comp.doCheckCount, 3);
    });

    test('components are checked when their inputs change', () {
      final fixture = create(MyAppNgDef);
      final c = fixture.componentInstance..name = 'Bess';
      fixture.detectChanges();
      expect([c.comp.doCheckCount, text(fixture)], [2, '2 - Bess']);
      c.name = 'George';
      fixture.detectChanges();
      expect([c.comp.doCheckCount, text(fixture)], [3, '3 - George']);
      fixture.detectChanges();
      expect([c.comp.doCheckCount, text(fixture)], [4, '3 - George']);
    });

    test('components are checked when their events occur', () {
      final fixture = create(MyAppNgDef);
      final c = fixture.componentInstance;
      dispatchEvent(one(fixture, 'button'), 'click');
      expect([c.comp.doCheckCount, text(fixture)], [1, '1 - Nancy']);
      fixture.detectChanges();
      expect([c.comp.doCheckCount, text(fixture)], [2, '2 - Nancy']);
    });

    test('components are not checked when events of the parent occur', () {
      final fixture = create(ButtonSiblingNgDef);
      dispatchEvent(one(fixture, 'button#parent'), 'click');
      fixture.detectChanges();
      expect([fixture.componentInstance.comp.doCheckCount, text(fixture)], [2, '1 - Nancy']);
    });

    test('parents are checked when events of a child occur', () {
      final fixture = create(MyButtonAppNgDef);
      final parent = fixture.componentInstance.parent;
      List<Object> state() => [parent.doCheckCount, parent.comp.doCheckCount, text(fixture)];
      expect(state(), [1, 1, '1 - 1 - Nancy']);
      fixture.detectChanges();
      expect(state(), [2, 1, '1 - 1 - Nancy']);
      dispatchEvent(one(fixture, 'button'), 'click');
      expect(state(), [2, 1, '1 - 1 - Nancy']);
      fixture.detectChanges();
      expect(state(), [3, 2, '3 - 2 - Nancy']);
    });

    test('parents are checked when a directive on a template emits', () async {
      final fixture = create(EmitterAppNgDef);
      expect(text(fixture), 'initial message');
      await Future<void>.delayed(Duration.zero);
      fixture.detectChanges();
      expect(text(fixture), 'new message');
    });
  });

  group('ChangeDetectorRef.detectChanges', () {
    test('checks the view of the component, OnPush and clean, without its ngDoCheck', () {
      final fixture = create(CdrCompNgDef);
      final c = fixture.componentInstance..name = 'Bess';
      c.cdr.detectChanges();
      expect([text(fixture), c.doCheckCount], ['Bess', 1]);
    });

    test('does not check the parent', () {
      final fixture = create(ParentCompNgDef);
      final c = fixture.componentInstance..doCheckCount = 100;
      c.myComp.cdr.detectChanges();
      expect([c.doCheckCount, text(fixture)], [100, '1 - Nancy']);
    });

    test('checks the children, which are refreshed when they are dirty or eager', () {
      final fixture = create(ParentCompNgDef);
      final c = fixture.componentInstance;
      c.myComp.name = 'Bess';
      c.cdr.detectChanges();
      expect([c.doCheckCount, c.myComp.doCheckCount, text(fixture)], [1, 2, '1 - Nancy']);
      c.cdr.detectChanges();
      expect(c.myComp.doCheckCount, 3);
    });

    test('called by a directive of a component checks the component', () {
      final fixture = create(DirOnComponentNgDef);
      fixture.componentInstance
        ..myComp.name = 'George'
        ..dir.cdr.detectChanges();
      expect(text(fixture), 'George');
    });

    test('called by a directive of an element checks the component of the template', () {
      final fixture = create(DirOnElementNgDef);
      fixture.componentInstance.value = 'Frank';
      fixture.detectChanges();
      expect(text(fixture), 'Frank');
      fixture.componentInstance
        ..value = 'Joe'
        ..dir.cdr.detectChanges();
      expect(text(fixture), 'Joe');
    });

    test('called from an embedded view checks the component of the template', () {
      final fixture = create(DirInEmbeddedNgDef);
      expect(text(fixture), 'Amelia');
      fixture.componentInstance
        ..name = 'Emerson'
        ..dir.cdr.detectChanges();
      expect(text(fixture), 'Emerson');
    });

    test('in ngOnInit and ngDoCheck', () {
      expect(text(create(DetectsInOnInitNgDef)), '1');
      expect(text(create(DetectsInDoCheckNgDef)), '1');
    });

    for (final hook in ['OnInit', 'AfterContentInit', 'AfterViewInit', 'OnChanges']) {
      test('of the parent from ng$hook of a child runs the hook once', () {
        activeHook = hook;
        expect(text(create(RecursiveParentNgDef)), 'true');
      });
    }

    test('while the view queries are processed', () {
      final fixture = create(DetectsInQueryNgDef);
      expect(text(fixture), '');
      fixture.componentInstance.visible = true;
      fixture.detectChanges();
      expect(text(fixture), '');
    });

    test('of an embedded view', () {
      final fixture = create(WithContextNgDef);
      final c = fixture.componentInstance;
      expect(text(fixture), 'one');
      final view = c.structuralComp.create();
      fixture.detectChanges();
      expect(text(fixture), 'oneone');
      c.structuralComp.value = 'two';
      view.detectChanges();
      expect(text(fixture), 'onetwo');
      c.structuralComp.value = 'three';
      fixture.detectChanges();
      expect(text(fixture), 'threethree');
    });

    test('of an embedded view directly after its creation', () {
      final fixture = create(WithTextNgDef);
      fixture.componentInstance.structuralComp.create().detectChanges();
      expect(text(fixture), 'oneTemplate text');
    });
  });

  group('detach', () {
    test('stops the checks until the component is attached again', () {
      final fixture = create(DetachedAppNgDef);
      final comp = fixture.componentInstance.comp;
      comp.cdr.detach();
      comp.value = 'two';
      fixture.detectChanges();
      expect(text(fixture), 'one');
      // The hooks of the component belong to its parent.
      expect(comp.doCheckCount, 2);
      comp.cdr.markForCheck();
      fixture.detectChanges();
      expect(text(fixture), 'one');
      comp.cdr.detectChanges();
      expect(text(fixture), 'two');
      comp
        ..value = 'three'
        ..cdr.reattach();
      fixture.detectChanges();
      expect(text(fixture), 'three');
    });

    test('of the parent stops the checks of its children', () {
      final fixture = create(DetachedAppNgDef);
      final c = fixture.componentInstance;
      c.cdr.detach();
      c.comp.value = 'two';
      fixture.detectChanges();
      expect(text(fixture), 'one');
      c.cdr.reattach();
      fixture.detectChanges();
      expect(text(fixture), 'two');
    });

    test('of OnPush components', () {
      final fixture = create(OnPushAppNgDef);
      final c = fixture.componentInstance..value = 'one';
      fixture.detectChanges();
      expect(text(fixture), 'one');
      c.onPushComp.cdr.detach();
      c.value = 'two';
      fixture.detectChanges();
      expect(text(fixture), 'one');
      c.onPushComp.cdr.reattach();
      fixture.detectChanges();
      expect(text(fixture), 'two');
    });
  });

  group('ChangeDetectorRef.markForCheck', () {
    test('has OnPush components checked by the next change detection', () {
      final fixture = create(OnPushParentNgDef);
      final comp = fixture.componentInstance.comp..value = 'two';
      fixture.detectChanges();
      expect(text(fixture), 'one - one');
      final checks = comp.doCheckCount;
      comp.cdr
        ..markForCheck()
        ..markForCheck();
      expect([comp.doCheckCount, text(fixture)], [checks, 'one - one']);
      fixture.detectChanges();
      expect(text(fixture), 'one - two');
    });

    test('has the OnPush ancestors checked', () {
      final fixture = create(OnPushParentNgDef);
      final c = fixture.componentInstance..value = 'two';
      fixture.detectChanges();
      expect(text(fixture), 'one - one');
      c.comp.cdr.markForCheck();
      fixture.detectChanges();
      expect(text(fixture), 'two - one');
    });

    test('in an embedded view', () {
      final fixture = create(EmbeddedViewParentNgDef);
      final c = fixture.componentInstance;
      expect(text(fixture), 'one - one');
      c.comp.value = 'two';
      fixture.detectChanges();
      expect(text(fixture), 'one - one');
      c.comp.cdr.markForCheck();
      fixture.detectChanges();
      expect(text(fixture), 'one - two');
      c.value = 'two';
      fixture.detectChanges();
      expect(text(fixture), 'one - two');
      c.comp.cdr.markForCheck();
      fixture.detectChanges();
      expect(text(fixture), 'two - two');
    });

    test('by the async pipe of a template inserted elsewhere', () {
      final fixture = create(DeclarationNgDef);
      fixture.componentInstance.controller.add('initial value');
      fixture.detectChanges();
      expect(text(fixture), 'initial value');
      fixture.componentInstance.controller.add('new value');
      fixture.detectChanges();
      expect(text(fixture), 'new value');
    });

    for (final check in [true, false]) {
      for (final hook in ['ngAfterViewInit', 'ngAfterViewChecked', 'ngAfterContentChecked', 'ngDoCheck']) {
        test('in $hook has the component checked again (checkNoChanges: $check)', () {
          activeHook = hook;
          final fixture = TestBed.createComponent(MarksInHookAppNgDef)..detectChanges(check);
          expect(text(fixture), 'initial');
          fixture.componentInstance.onPushComp.text = 'new';
          fixture.detectChanges(check);
          expect(text(fixture), 'new');
        });
      }
      for (final hook in ['ngOnInit', 'ngAfterContentInit']) {
        test('in $hook has no effect (checkNoChanges: $check)', () {
          activeHook = hook;
          final fixture = TestBed.createComponent(MarksInHookAppNgDef)..detectChanges(check);
          expect(text(fixture), 'initial');
          fixture.componentInstance.onPushComp.text = 'new';
          fixture.detectChanges(check);
          expect(text(fixture), 'initial');
        });
      }
    }
  });

  group('checkNoChanges', () {
    test('throws when the bindings were never checked', () {
      expect(() => TestBed.createComponent(NoChangesAppNgDef).componentInstance.cdr.checkNoChanges(),
          throwsMessage(RegExp("Previous value: 'null'. Current value: '1 - '.*Has it been created in a change")));
      expect(() => TestBed.createComponent(EmbeddedViewAppNgDef).componentInstance.cdr.checkNoChanges(),
          throwsMessage(RegExp("Previous value.*: 'null'. Current value: 'true'")));
    });

    test('does not call the lifecycle hooks', () {
      final fixture = create(NoChangesAppNgDef);
      final comp = fixture.componentInstance.comp;
      List<int> counts() => [comp.doCheckCount, comp.contentCheckCount, comp.viewCheckCount];
      expect(counts(), [1, 1, 1]);
      comp.value = 2;
      expect(() => fixture.componentInstance.cdr.checkNoChanges(),
          throwsMessage("Previous value: '1'. Current value: '2'. Expression location: NoChangesComp component"));
      expect(counts(), [1, 1, 1]);
    });
  });

  // Angular names only the part of an interpolation of a text that changed;
  // here it is a single value, as in the interpolation of a property.
  group('NG0100 names the binding', () {
    <String, (ComponentDef<Object?>, String)>{
      'property': (UnstablePropertyNgDef, "value for 'id': 'initial'. Current value: 'changed'"),
      'attribute': (UnstableAttributeNgDef, "value for 'attr.id': 'initial'. Current value: 'changed'"),
      'interpolation of an attribute': (
        UnstableAttributeInterpolationNgDef,
        "value for 'attr.id': 'Expressions: a and initial!'. Current value: 'Expressions: a and changed!'"
      ),
      'interpolation of a property': (
        UnstablePropertyInterpolationNgDef,
        "value for 'id': 'Expressions: a and initial!'. Current value: 'Expressions: a and changed!'"
      ),
      'text': (UnstableTextNgDef, "value: 'Expressions: a and initial!'. Current value: 'Expressions: a and changed!'"),
      'text after a property': (
        UnstableTextAfterPropertyNgDef,
        "value: 'Text interpolation: initial.'. Current value: 'Text interpolation: changed.'"
      ),
      'style': (UnstableStyleNgDef, "value for 'color': 'red'. Current value: 'green'"),
      'class': (UnstableClassNgDef, "value for 'someClass': 'true'. Current value: 'false'"),
      'i18n text': (UnstableI18nNgDef, "value: 'initial'. Current value: 'changed'"),
      'i18n property': (UnstableI18nPropertyNgDef, 'changed'),
      'host property': (UnstableHostPropertyNgDef, "value for 'id': 'initial'. Current value: 'changed'"),
      'host style': (UnstableHostStyleNgDef, "value for 'color': 'red'. Current value: 'green'"),
      'host class': (UnstableHostClassNgDef, "value for 'someClass': 'true'. Current value: 'false'"),
      'style string': (UnstableStyleTextNgDef, "value: 'color: red'. Current value: 'color: green'"),
      'class string': (UnstableClassTextNgDef, "value: 'a'. Current value: 'b'"),
      'class list': (UnstableClassListNgDef, "value: '[a]'. Current value: '[b]'"),
      'class with a map': (UnstableClassWithMapNgDef, "value for 'someClass': 'true'. Current value: 'false'"),
      'style with a map': (UnstableStyleWithMapNgDef, "value for 'color': 'red'. Current value: 'green'"),
    }.forEach((name, c) {
      test(name, () {
        final (def, message) = c;
        expect(() => create(def), throwsMessage(message));
      });
    });

    test('not for a map, whose values are not compared', () => create(UnstableStyleMapNgDef));

    test('and the component of the template', () {
      expect(() => create(UnstablePropertyNgDef),
          throwsMessage("Current value: 'changed'. Expression location: UnstableProperty component."));
    });
  });
}
