// Port of angular/packages/core/test/acceptance/query_spec.ts.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/debug/debug.dart' show debugNodeAdapter;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'query_test.ngx.dart';

const colorToken = InjectionToken<String>('color');

abstract class SuperType {}

@Directive(selector: '[text]', exportAs: 'text')
class Text {
  @Input()
  String? text;
}

@Directive(selector: '[child]', exportAs: 'child')
class Child {}

@Directive(selector: '[other]')
class Other {}

@Directive(selector: '[colored]', providers: [ValueProvider(colorToken, 'red')])
class Colored {}

@Directive(selector: '[sub]', providers: [ExistingProvider(SuperType, Sub)])
class Sub extends SuperType {}

@Directive(selector: '[token]', providers: [ExistingProvider('Token', TokenDir)])
class TokenDir {}

@Directive(selector: '[nullText]', providers: [ValueProvider(Text, null)])
class NullText {}

@Component(selector: 'multi-cmp', template: '', changeDetection: ChangeDetectionStrategy.eager, providers: [ExistingProvider(SuperType, MultiCmp, multi: true)])
class MultiCmp {}

@Directive(selector: '[content]', exportAs: 'content')
class Content implements AfterContentInit {
  @ContentChildren('foo', descendants: true)
  late QueryList<ElementRef<Object>> deep;
  @ContentChildren('foo')
  late QueryList<ElementRef<Object>> shallow;
  @ContentChild('foo', descendants: false)
  ElementRef<Object>? shallowOne;
  @ContentChild('foo')
  ElementRef<Object>? deepOne;
  @ContentChildren(Text, descendants: true)
  late QueryList<Text> texts;
  @ContentChildren(Text)
  late QueryList<Text> shallowTexts;

  int atInit = -1;
  @override
  void ngAfterContentInit() => atInit = shallow.length;
}

@Directive(selector: '[vc]', exportAs: 'vc')
class Vc {
  final ViewContainerRef ref = inject<ViewContainerRef>(ViewContainerRef);
}

// ----- what a query reads -----

@Component(template: '''
<div #foo #bar id="a" child other></div>
<ng-container #box></ng-container>
<ng-template #tpl><b></b></ng-template>
<div #exported="child" child></div>
<multi-cmp #cmp></multi-cmp>
<p colored></p>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Child, Other, MultiCmp, Colored])
class Reads {
  @ViewChildren('foo')
  late QueryList<Object?> foo;
  @ViewChildren('foo, bar')
  late QueryList<Object?> fooBar;
  @ViewChildren('foo', read: Child)
  late QueryList<Object?> refAsDirective;
  @ViewChildren('foo', read: Text)
  late QueryList<Object?> refAsMissing;
  @ViewChildren('foo', read: ViewContainerRef)
  late QueryList<Object?> refAsContainer;
  @ViewChildren(Child, read: ElementRef)
  late QueryList<Object?> directiveAsElement;
  @ViewChildren(Child, read: Other)
  late QueryList<Object?> directiveAsDirective;
  @ViewChildren(Text, read: Child)
  late QueryList<Object?> readMatchesOnly;
  @ViewChildren('box')
  late QueryList<Object?> box;
  @ViewChildren('tpl')
  late QueryList<Object?> tpl;
  @ViewChildren('tpl', read: ElementRef)
  late QueryList<Object?> tplAsElement;
  @ViewChildren('tpl', read: ViewContainerRef)
  late QueryList<Object?> tplAsContainer;
  @ViewChildren(TemplateRef)
  late QueryList<Object?> templates;
  @ViewChildren(TemplateRef, read: ElementRef)
  late QueryList<Object?> templatesAsElements;
  @ViewChildren('exported')
  late QueryList<Object?> exported;
  @ViewChildren('exported', read: ElementRef)
  late QueryList<Object?> exportedAsElement;
  @ViewChildren('cmp')
  late QueryList<Object?> component;
  @ViewChildren(colorToken)
  late QueryList<Object?> tokens;
  @ViewChild(colorToken)
  Object? token;
  @ViewChild(Colored, read: colorToken)
  Object? directiveAsToken;
}

// ----- providers -----

@Component(template: '''
<ng-template [ngIf]="true"><ng-template [ngIf]="true"><div sub></div></ng-template></ng-template>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf, Sub])
class ProvidedInEmbedded {
  @ViewChildren(SuperType)
  late QueryList<SuperType> results;
}

@Component(template: '''
<ng-template [ngIf]="true"><multi-cmp></multi-cmp></ng-template>
<multi-cmp></multi-cmp>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf, MultiCmp])
class MultiProvided {
  @ViewChildren(SuperType)
  late QueryList<Object?> results;
}

@Component(template: '''
@if (true) {<div nullText></div>}
<div text="a"></div>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Text, NullText])
class NullProvided {
  @ViewChildren(Text)
  late QueryList<Object?> results;
}

@Component(template: '<div token></div>', changeDetection: ChangeDetectionStrategy.eager, imports: [TokenDir])
class StringToken {
  @ViewChild('Token')
  Object? one;
  @ViewChildren('Token')
  late QueryList<Object?> all;
}

@Component(template: '<div token #Token></div>', changeDetection: ChangeDetectionStrategy.eager, imports: [TokenDir])
class StringTokenAndRef {
  @ViewChild('Token')
  Object? one;
  @ViewChild('Token', read: 'Token')
  Object? read;
  @ViewChildren('Token')
  late QueryList<Object?> all;
}

@Component(selector: 'token-content', changeDetection: ChangeDetectionStrategy.eager, template: '<ng-content />')
class TokenContent {
  @ContentChild('Token')
  Object? one;
  @ContentChild('Token', read: 'Token')
  Object? read;
  @ContentChildren('Token')
  late QueryList<Object?> all;
}

@Component(template: '''
<token-content><div token></div></token-content>
<token-content><div token #Token></div></token-content>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [TokenDir, TokenContent])
class StringTokenContent {
  @ViewChildren(TokenContent)
  late QueryList<TokenContent> contents;
}

// ----- content -----

@Component(template: '''
<div content #self="content" #foo>
  <span #foo text="A"></span>
  <div text="B"><span #foo text="C"><i text="D"></i></span></div>
  <span text="E"></span>
</div>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Content, Text])
class ContentOrder {
  @ViewChild('self', static: true)
  late Content content;
}

@Component(template: '''
<div content #outer="content">
  <span #foo></span>
  <div content #inner="content" #foo><span #foo></span></div>
</div>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Content])
class NestedContent {
  @ViewChild('outer')
  late Content outer;
  @ViewChild('inner')
  late Content inner;
}

@Component(template: '''
<div content>
  <ng-container><ng-container text="1"><ng-container text="2"><b #foo text="3"></b></ng-container></ng-container></ng-container>
</div>
<ng-container text="0"><ng-container content><ng-container><b text="4"></b></ng-container></ng-container></ng-container>
<div content><ng-container *ngIf="show()"><b #foo text="5"></b></ng-container></div>
<div content>@if (show()) {<b #foo text="6"></b>}</div>
@for (item of [1, 2]; track item) {<div content><span #foo></span></div>}
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Content, Text, NgIf])
class Containers {
  final show = signal(true);
  @ViewChildren(Content)
  late QueryList<Content> contents;
}

// ----- views -----

@Component(template: '''
<ng-template #tpl1 let-id><div #foo id="a{{ id }}"></div></ng-template>
<div #foo id="middle"></div>
<ng-template #tpl2 let-id><div #foo id="b{{ id }}"></div></ng-template>
<ng-template vc #vc1="vc"></ng-template>
<ng-template vc #vc2="vc"></ng-template>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Vc])
class Templates {
  @ViewChild('tpl1')
  late TemplateRef<Object?> tpl1;
  @ViewChild('tpl2')
  late TemplateRef<Object?> tpl2;
  @ViewChild('vc1')
  late Vc vc1;
  @ViewChild('vc2')
  late Vc vc2;
  @ViewChildren('foo')
  late QueryList<ElementRef<Object>> foos;
}

@Component(template: '''
<ng-template #tpl><span #foo id="tpl"></span></ng-template>
<ng-template [ngTemplateOutlet]="show() ? tpl : null"></ng-template>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgTemplateOutlet])
class Outlet {
  final show = signal(false);
  @ViewChildren('foo')
  late QueryList<ElementRef<Object>> foos;
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
<b #foo></b>
@if (showing()) {<p>@if (inner()) {<b #foo></b>}</p>}
''')
class Changes {
  final showing = signal(true);
  final inner = signal(true);
  @ViewChildren('foo')
  late QueryList<ElementRef<Object>> foos;
}

@Component(selector: 'tpl-host', template: '<ng-container [ngTemplateOutlet]="template" />', changeDetection: ChangeDetectionStrategy.eager, imports: [NgTemplateOutlet])
class TemplateHost {
  @Input()
  TemplateRef<Object?>? template;
}

@Component(template: '<tpl-host [template]="tpl" /><ng-template #tpl><b #foo></b></ng-template>', changeDetection: ChangeDetectionStrategy.eager, imports: [TemplateHost])
class InsertedInChild {
  @ViewChild('foo')
  ElementRef<Object>? foo;
}

// ----- static queries and inheritance -----

@Component(template: '<b #first text="s"></b><i #second text="{{ text }}"></i>', changeDetection: ChangeDetectionStrategy.eager, imports: [Text])
class StaticQueries implements OnInit {
  @ViewChild('first', read: Text, static: true)
  late Text first;
  Text? dynamicSecond;
  int writes = 0;
  @ViewChild('second', read: Text)
  set second(Text? value) {
    dynamicSecond = value;
    writes++;
  }

  String text = 'x';
  Text? atInit;
  @override
  void ngOnInit() => atInit = first;
}

class Undecorated {
  @ViewChild('foo')
  ElementRef<Object>? foo;
  @ViewChildren('foo')
  late QueryList<ElementRef<Object>> foos;
  @ContentChildren(Text)
  late QueryList<Text> content;
}

class Middle extends Undecorated {}

@Component(selector: 'inherits-queries', changeDetection: ChangeDetectionStrategy.eager, template: '<b #foo></b><i #foo></i>')
class InheritsQueries extends Middle {}

@Component(template: '<inherits-queries><b text="a"></b><b text="b"></b></inherits-queries>', changeDetection: ChangeDetectionStrategy.eager, imports: [InheritsQueries, Text])
class UsesInherited {
  @ViewChild(InheritsQueries)
  late InheritsQueries child;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  C create<C>(ComponentDef<C> def) => (TestBed.createComponent(def)..detectChanges()).componentInstance;
  String? idOf(ElementRef<Object> ref) => attributeOf(ref.nativeElement, 'id');
  List<String?> textsOf(Iterable<Text> texts) => [for (final t in texts) t.text];

  group('what a query reads', () {
    final element = isA<ElementRef<Object>>();
    late Reads c;
    setUp(() => c = create(ReadsNgDef));

    test('a local reference', () {
      expect(c.foo, [element]);
      expect(idOf(c.foo.first! as ElementRef<Object>), 'a');
      expect(c.fooBar, [element, element]);
      expect(c.refAsDirective, [isA<Child>()]);
      expect(c.refAsMissing, isEmpty);
      expect(c.refAsContainer, [isA<ViewContainerRef>()]);
      expect(c.exported, [isA<Child>()]);
      expect(c.exportedAsElement, [element]);
      expect(c.component, [isA<MultiCmp>()]);
    });

    test('a directive', () {
      expect(c.directiveAsElement, [element, element]);
      expect(c.directiveAsDirective, [isA<Other>()]);
      expect(c.readMatchesOnly, isEmpty);
    });

    test('containers and templates', () {
      expect(c.box, [element]);
      expect(debugNodeAdapter.nodeType((c.box.first! as ElementRef<Object>).nativeElement), 8);
      expect(c.tpl, [isA<TemplateRef<Object?>>()]);
      expect(c.tplAsElement, [element]);
      expect(debugNodeAdapter.nodeType((c.tplAsElement.first! as ElementRef<Object>).nativeElement), 8);
      expect(c.tplAsContainer, [isA<ViewContainerRef>()]);
      expect(c.templates, [isA<TemplateRef<Object?>>()]);
      expect(c.templatesAsElements, [element]);
    });

    test('an injection token', () {
      expect(c.tokens, ['red']);
      expect(c.token, 'red');
      expect(c.directiveAsToken, 'red');
    });
  });

  group('providers', () {
    test('a super type, in an embedded view',
        () => expect(create(ProvidedInEmbeddedNgDef).results, [isA<Sub>()]));
    test('multi providers are flattened',
        () => expect(create(MultiProvidedNgDef).results, [isA<MultiCmp>(), isA<MultiCmp>()]));
    test('null values are results', () => expect(create(NullProvidedNgDef).results, [isNull, isA<Text>()]));

    test('string tokens', () {
      final c = create(StringTokenNgDef);
      expect(c.one, isA<TokenDir>());
      expect(c.all, [isA<TokenDir>()]);
    });

    test('local references precede string tokens', () {
      final c = create(StringTokenAndRefNgDef);
      expect(c.one, isA<ElementRef<Object>>());
      expect(c.read, isA<TokenDir>());
      expect(c.all, [isA<ElementRef<Object>>(), isA<TokenDir>()]);
    });

    test('string tokens in content queries', () {
      final [token, both] = [...create(StringTokenContentNgDef).contents];
      expect(token.one, isA<TokenDir>());
      expect(token.all, [isA<TokenDir>()]);
      expect(both.one, isA<ElementRef<Object>>());
      expect(both.read, isA<TokenDir>());
      expect(both.all, [isA<ElementRef<Object>>(), isA<TokenDir>()]);
    });
  });

  group('content queries', () {
    test('match from top to bottom, without the host', () {
      final content = create(ContentOrderNgDef).content;
      expect(textsOf(content.texts), ['A', 'B', 'C', 'D', 'E']);
      expect(textsOf(content.shallowTexts), ['A', 'B', 'E']);
      expect(content.deep.length, 2);
      expect(content.shallow.length, 1);
    });

    test('report to each nested query', () {
      final NestedContent(:outer, :inner) = create(NestedContentNgDef);
      expect((outer.deep.length, outer.shallow.length), (3, 2));
      expect((inner.deep.length, inner.shallow.length), (1, 1));
    });

    test('cross ng-container and blocks', () async {
      final fixture = TestBed.createComponent(ContainersNgDef)..detectChanges();
      final contents = [...fixture.componentInstance.contents];
      expect([for (final c in contents.take(4)) textsOf(c.shallowTexts)], [
        ['1', '2', '3'],
        ['4'],
        ['5'],
        ['6'],
      ]);
      expect([for (final c in contents) c.shallow.length], [1, 0, 1, 1, 1, 1]);
      expect([for (final c in contents) c.atInit], [1, 0, 1, 1, 1, 1]);
      expect([for (final c in contents) c.shallowOne != null], [true, false, true, true, true, true]);
      fixture.componentInstance.show.set(false);
      await fixture.whenStable();
      expect([for (final c in contents) c.shallow.length], [1, 0, 0, 0, 1, 1]);
      expect(contents[2].deepOne, isNull);
    });
  });

  group('views', () {
    test('templates inserted in a container are reported where they are declared', () {
      final fixture = TestBed.createComponent(TemplatesNgDef)..detectChanges();
      final c = fixture.componentInstance;
      List<String?> ids() {
        fixture.detectChanges();
        return [for (final f in c.foos) idOf(f)];
      }

      void insert(Vc vc, TemplateRef<Object?> tpl, Object id, int index) =>
          vc.ref.createEmbeddedView(tpl, {r'$implicit': id}, index: index);
      expect(ids(), ['middle']);
      insert(c.vc1, c.tpl1, 0, 0);
      insert(c.vc1, c.tpl2, 1, 1);
      expect(ids(), ['a0', 'middle', 'b1']);
      insert(c.vc1, c.tpl1, 1, 1);
      expect(ids(), ['a0', 'a1', 'middle', 'b1']);
      insert(c.vc2, c.tpl1, 2, 0);
      expect(ids(), ['a0', 'a1', 'a2', 'middle', 'b1']);
      c.vc1.ref.move(c.vc1.ref.get(1)!, 0);
      // The views are reported where the template is, in insertion order.
      expect(ids(), ['a0', 'a2', 'a1', 'middle', 'b1']);
      c.vc1.ref.clear();
      expect(ids(), ['a2', 'middle']);
    });

    test('a view moved to its own index does not notify', () {
      final fixture = TestBed.createComponent(TemplatesNgDef)..detectChanges();
      final c = fixture.componentInstance;
      var changes = 0;
      c.foos.changes.listen((_) => changes++);
      final view = c.vc1.ref.createEmbeddedView(c.tpl1, {r'$implicit': 0});
      fixture.detectChanges();
      expect(changes, 1);
      c.vc1.ref.move(view, 0);
      fixture.detectChanges();
      expect(changes, 1);
      expect(c.foos.length, 2);
    });

    test('views inserted by a lifecycle hook', () async {
      final fixture = TestBed.createComponent(OutletNgDef);
      await fixture.whenStable();
      final c = fixture.componentInstance;
      expect(c.foos, isEmpty);
      c.show.set(true);
      await fixture.whenStable();
      expect([for (final f in c.foos) idOf(f)], ['tpl']);
      c.show.set(false);
      await fixture.whenStable();
      expect(c.foos, isEmpty);
    });

    test('changes fire only when the results change', () async {
      final fixture = TestBed.createComponent(ChangesNgDef);
      await fixture.whenStable();
      final c = fixture.componentInstance;
      var changes = 0;
      c.foos.changes.listen((_) => changes++);
      c.inner.set(false);
      await fixture.whenStable();
      expect((changes, c.foos.length), (1, 1));
      for (final showing in [false, true]) {
        c.showing.set(showing);
        await fixture.whenStable();
        expect((changes, c.foos.length), (1, 1));
      }
    });

    test('a template inserted in a child component', () => expect(create(InsertedInChildNgDef).foo, isNotNull));

    test('the query lists are destroyed with the view', () {
      final fixture = TestBed.createComponent(TemplatesNgDef)..detectChanges();
      var done = false;
      fixture.componentInstance.foos.changes.listen(null, onDone: () => done = true);
      fixture.destroy();
      return pumpEventQueue().then((_) => expect(done, isTrue));
    });
  });

  test('static queries are set once, before OnInit', () {
    final fixture = TestBed.createComponent(StaticQueriesNgDef)..detectChanges();
    final c = fixture.componentInstance;
    expect(c.atInit, same(c.first));
    expect(c.first.text, 's');
    expect(c.dynamicSecond!.text, 'x');
    expect(c.writes, 1);
  });

  test('queries inherited from undecorated classes', () {
    final child = create(UsesInheritedNgDef).child;
    expect(child.foo, isNotNull);
    expect(child.foos.length, 2);
    expect(textsOf(child.content), ['a', 'b']);
  });
}
