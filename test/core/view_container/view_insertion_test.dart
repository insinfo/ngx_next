// Port of angular/packages/core/test/acceptance/view_insertion_spec.ts,
// template_ref_spec.ts and exports_spec.ts.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SComment, SElement, SNode, SText;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'view_insertion_test.ngx.dart';

// ----- view_insertion_spec.ts -----

int created = 0;

@Component(selector: 'increment-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '<span>created{{ counter }}</span>')
class Increment {
  final int counter = created++;
}

@Component(selector: 'projecting-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '''
<ng-template #projection><ng-content></ng-content></ng-template>
<div #container></div>''')
class Projecting {
  @ViewChild('container', read: ViewContainerRef)
  late ViewContainerRef container;
  @ViewChild('projection')
  late TemplateRef<Object?> projection;
}

@Component(template: '''
<ng-template #simple><increment-cmp></increment-cmp></ng-template>
<ng-template #empty></ng-template>
<ng-template #nested><div class="dynamic" *ngIf="true">test</div></ng-template>
<div #container></div>
<projecting-cmp>test</projecting-cmp>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Increment, NgIf, Projecting])
class Inserting {
  @ViewChild('container', read: ViewContainerRef, static: true)
  late ViewContainerRef container;
  @ViewChild('simple', static: true)
  late TemplateRef<Object?> simple;
  @ViewChild('empty', static: true)
  late TemplateRef<Object?> empty;
  @ViewChild('nested', static: true)
  late TemplateRef<Object?> nested;
  @ViewChild(Projecting)
  late Projecting projecting;
}

@Directive(selector: '[before]')
class Before {
  final TemplateRef<Object?> template = inject<TemplateRef<Object?>>(TemplateRef);
}

@Component(template: '''
<ng-template #insert>insert</ng-template>
<ng-template before>|before</ng-template>
<ng-template before><span>|before</span></ng-template>
<ng-template before><ng-container><ng-container>|before</ng-container></ng-container></ng-template>
<ng-template before><ng-container></ng-container>|before</ng-template>
<ng-template before><ng-container i18n>{minutes, plural, =0 {just now} =1 {one minute ago} other {|before}}</ng-container></ng-template>
<ng-template before><ng-template [ngIf]="true">|before</ng-template></ng-template>
<ng-template before><ng-template [ngIf]="true"></ng-template>|before</ng-template>
<ng-template before><ng-content></ng-content>|before</ng-template>
<ng-template before>
  <ng-template [ngIf]="true"><ng-container><ng-container><ng-template [ngIf]="true">|before</ng-template></ng-container></ng-container></ng-template>
</ng-template>
<ng-template before>@if (true) {|before}</ng-template>
<ng-template before>@for (x of ['|bef', 'ore']; track x) {{{ x }}}</ng-template>
<ng-template before><ng-container [ngTemplateOutlet]="after">|before</ng-container><ng-template #after>|after</ng-template></ng-template>
<ng-template before><div [ngTemplateOutlet]="after">|before</div><ng-template #after>|after</ng-template></ng-template>
<div id="container"><ng-template #container></ng-template></div>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Before, NgIf, NgTemplateOutlet])
class BeforeViews {
  int minutes = 10;
  @ViewChild('insert')
  late TemplateRef<Object?> insert;
  @ViewChildren(Before)
  late QueryList<Before> templates;
  @ViewChild('container', read: ViewContainerRef)
  late ViewContainerRef container;
  final ViewContainerRef own = inject<ViewContainerRef>(ViewContainerRef);
}

@Component(selector: 'dynamic-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '|before')
class Dynamic {}

@Component(selector: 'with-content', changeDetection: ChangeDetectionStrategy.eager, template: '''
<ng-template #insert>insert</ng-template>
<ng-template #before><ng-content></ng-content></ng-template>
<div><ng-template #container></ng-template></div>''')
class WithContent {
  @ViewChild('insert')
  late TemplateRef<Object?> insert;
  @ViewChild('before')
  late TemplateRef<Object?> before;
  @ViewChild('container', read: ViewContainerRef)
  late ViewContainerRef container;
}

@Component(
    template: '<with-content>|before</with-content>'
        '<with-content><ng-template [ngIf]="true">|before</ng-template></with-content>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [NgIf, WithContent])
class ProjectedBefore {
  @ViewChildren(WithContent)
  late QueryList<WithContent> components;
}

@Component(template: '''
<p><b>start|</b><ng-container [ngTemplateOutlet]="show() ? tpl : null"></ng-container><ng-container [ngTemplateOutlet]="tpl"></ng-container><b>|end</b></p>
<ng-template #tpl>test</ng-template>
<i>start|<ng-container #container></ng-container>|end</i>
<ng-template #item let-parameter="parameter">{{ parameter }},</ng-template>
<u><ng-container *ngFor="let parameter of items()" [ngTemplateOutlet]="item"
  [ngTemplateOutletContext]="{parameter: parameter}"></ng-container></u>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgFor, NgTemplateOutlet])
class Outlets {
  final show = signal(false);
  final items = signal([1]);
  @ViewChild('container', read: ViewContainerRef, static: true)
  late ViewContainerRef container;
  @ViewChild('tpl', static: true)
  late TemplateRef<Object?> tpl;
}

// ----- errors in creation mode -----

bool fail = true;

@Directive(selector: '[failInConstructor]')
class FailInConstructor {
  FailInConstructor() {
    if (fail) throw StateError('in a constructor');
  }
}

@Directive(selector: '[failInInput]')
class FailInInput {
  @Input()
  set failInInput(String value) => fail ? throw StateError('in an input') : null;
}

@Directive(selector: '[plain]')
class Plain {}

@Component(template: '<div failInConstructor>OK</div>', changeDetection: ChangeDetectionStrategy.eager, imports: [FailInConstructor])
class ConstructorError {}

@Component(template: '<div failInInput="static">OK</div>', changeDetection: ChangeDetectionStrategy.eager, imports: [FailInInput])
class InputError {}

@Component(template: '<div plain>OK</div>', changeDetection: ChangeDetectionStrategy.eager, imports: [Plain])
class QueryError {
  Plain? found;
  @ViewChild(Plain, static: true)
  set directive(Plain value) {
    if (fail) throw StateError('in a query');
    found = value;
  }
}

// ----- template_ref_spec.ts -----

@Component(selector: 'menu-content', changeDetection: ChangeDetectionStrategy.eager, template: '<ng-template>Header<ng-content></ng-content></ng-template>')
class MenuContent {
  @ViewChild(TemplateRef, static: true)
  late TemplateRef<Object?> template;
}

@Component(template: '''
<ng-template before><div></div>some text<span></span></ng-template>
<ng-template before></ng-template>
<ng-template before><ng-template [ngIf]="true">text|</ng-template>SUFFIX</ng-template>
<ng-template #text>text</ng-template>
<ng-template before><div [ngTemplateOutlet]="text"></div>SUFFIX</ng-template>
<ng-template before><ng-container [ngTemplateOutlet]="text"></ng-container>SUFFIX</ng-template>
<ng-template before><ng-content></ng-content><ng-content select="foo"></ng-content></ng-template>
<ng-template before>@for (x of [1, 2]; track x) {{{ x }}}</ng-template>
<ng-template before><ng-container i18n>Updated {minutes, select, other {ago}}</ng-container></ng-template>
<menu-content><button>1</button><button>2</button><ng-template [ngIf]="true"><button>3</button></ng-template></menu-content>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Before, MenuContent, NgIf, NgTemplateOutlet])
class RootNodes {
  int minutes = 1;
  @ViewChildren(Before)
  late QueryList<Before> templates;
  @ViewChild(MenuContent)
  late MenuContent menu;
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
<ng-template #t let-name="name"><button (click)="log.add(name)">{{ name }}</button></ng-template>
<ng-container #container></ng-container>''')
class Contexts {
  final log = <Object?>[];
  @ViewChild('t', static: true)
  late TemplateRef<Object?> template;
  @ViewChild('container', read: ViewContainerRef, static: true)
  late ViewContainerRef container;
}

// ----- exports_spec.ts -----

@Component(selector: 'comp-to-ref', changeDetection: ChangeDetectionStrategy.eager, template: '')
class ToReference {
  final String name = 'Nancy';
}

@Directive(selector: '[dir]', exportAs: 'dir')
class Dir {
  final String name = 'Drew';
}

@Directive(selector: '[dirWithInput]')
class DirWithInput {
  @Input('dirWithInput')
  ToReference? comp;
}

@Directive(selector: '[dir-on-change]', exportAs: 'dirOnChange', host: {'[title]': 'name'})
class DirOnChange implements OnChanges, OnInit, DoCheck {
  @Input('in')
  Object? input;
  String name = 'Drew';
  @override
  void ngOnChanges(Map<String, SimpleChange> changes) => name += '!';
  @override
  void ngOnInit() => name += '?';
  @override
  void ngDoCheck() => name += '@';
}

@Component(template: '''
<p>{{ myComp.name }} {{ myDir.name }} {{ byTag.id }}</p>
<p [title]="byTag.id" [attr.aria-label]="byTag.id" [class.red]="myDir.name == 'Drew'" [dirWithInput]="myComp"></p>
<comp-to-ref #myComp></comp-to-ref><div dir #myDir="dir"></div><i id="one" #byTag></i>
<p>{{ myComp.name }} {{ myDir.name }} {{ byTag.id }}</p><p [dirWithInput]="myComp"></p>
<b dir-on-change #changing="dirOnChange" [in]="true"></b><p>{{ changing.name }}</p>
@if (true) {<u id="two" #inner></u>@if (true) {<p>{{ byTag.id }} - {{ inner.id }}</p>}}
''', changeDetection: ChangeDetectionStrategy.eager, imports: [ToReference, Dir, DirWithInput, DirOnChange])
class Exports {
  @ViewChildren(DirWithInput)
  late QueryList<DirWithInput> inputs;
  @ViewChild(ToReference)
  late ToReference component;
}

@Component(template: '{{ myDir.name }}<b dir-on-change #myDir="dirOnChange" [in]="true"></b>', changeDetection: ChangeDetectionStrategy.eager, imports: [DirOnChange])
class BackwardReference {}

@Component(
    template: '<b dir-on-change #myDir="dirOnChange" [in]="true" [id]="myDir.name"></b>', changeDetection: ChangeDetectionStrategy.eager, imports: [DirOnChange])
class SameNodeReference {}

void main() {
  registerTestBedHooks(setUp, tearDown);

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();
  String text(ComponentFixture<Object?> fixture, [String? selector]) =>
      textContentOf(selector == null ? fixture.nativeElement : querySelector(fixture.nativeElement, selector)!).trim();
  List<Object> all(ComponentFixture<Object?> fixture, String selector) =>
      querySelectorAll(fixture.nativeElement, selector);

  group('views inserted at the front, in the middle and at the end', () {
    List<EmbeddedViewRef<Object?>> insert(ViewContainerRef container, TemplateRef<Object?> template) {
      final b = container.createEmbeddedView(template, null);
      final a = container.createEmbeddedView(template, null, index: 0);
      final d = container.createEmbeddedView(template, null);
      final c = container.createEmbeddedView(template, null, index: 2);
      expect([for (final v in [a, b, c, d]) container.indexOf(v)], [0, 1, 2, 3]);
      return [a, b, c, d];
    }

    test('of an element', () {
      created = 0;
      final fixture = create(InsertingNgDef);
      insert(fixture.componentInstance.container, fixture.componentInstance.simple);
      fixture.detectChanges();
      expect(text(fixture), startsWith('created1created0created3created2'));
    });

    test('empty', () {
      final fixture = create(InsertingNgDef);
      insert(fixture.componentInstance.container, fixture.componentInstance.empty);
      fixture.detectChanges();
    });

    test('of a structural directive', () {
      final fixture = create(InsertingNgDef);
      insert(fixture.componentInstance.container, fixture.componentInstance.nested);
      fixture.detectChanges();
      expect(all(fixture, 'div.dynamic'), hasLength(4));
    });

    test('of projected content, which is in one place', () {
      final fixture = create(InsertingNgDef);
      final c = fixture.componentInstance.projecting;
      insert(c.container, c.projection);
      fixture.detectChanges();
      expect(text(fixture, 'projecting-cmp'), 'test');
    });
  });

  group('a view inserted before another one', () {
    test('whatever its first root node is', () {
      final fixture = create(BeforeViewsNgDef);
      final c = fixture.componentInstance;
      final texts = <String>[];
      for (final Before(:template) in c.templates) {
        c.container
          ..insert(template.createEmbeddedView(null)..detectChanges(), 0)
          ..createEmbeddedView(c.insert, null, index: 0);
        fixture.detectChanges();
        texts.add(text(fixture, '#container').replaceAll(' ', ''));
        c.container.clear();
      }
      expect(texts, [
        for (var i = 0; i < 11; i++) 'insert|before',
        'insert|before|after',
        'insert|before|after',
      ]);
      expect(text(fixture, '#container'), '');
    });

    test('being the one of a component', () {
      final fixture = create(BeforeViewsNgDef);
      final c = fixture.componentInstance;
      final before = c.own.createComponent(DynamicNgDef).hostView..detectChanges();
      c.container
        ..insert(before, 0)
        ..createEmbeddedView(c.insert, null, index: 0);
      fixture.detectChanges();
      expect(text(fixture, '#container'), 'insert|before');
      expect(c.own.length, 0);
    });

    test('with projected nodes', () {
      final fixture = create(ProjectedBeforeNgDef);
      for (final c in fixture.componentInstance.components) {
        c.container
          ..insert(c.before.createEmbeddedView(null)..detectChanges(), 0)
          ..createEmbeddedView(c.insert, null, index: 0);
      }
      fixture.detectChanges();
      expect([for (final e in all(fixture, 'with-content')) textContentOf(e).trim()], ['insert|before', 'insert|before']);
    });

    test('in and around ng-container', () {
      final fixture = create(OutletsNgDef);
      final c = fixture.componentInstance;
      expect([text(fixture, 'p'), text(fixture, 'i'), text(fixture, 'u')], ['start|test|end', 'start||end', '1,']);
      c.show.set(true);
      c.items.set([2, 1]);
      c.container
        ..createComponent(DynamicNgDef)
        ..createEmbeddedView(c.tpl, null, index: 0);
      fixture.detectChanges();
      expect([text(fixture, 'p'), text(fixture, 'i'), text(fixture, 'u')],
          ['start|testtest|end', 'start|test|before|end', '2,1,']);
    });
  });

  group('errors in creation mode', () {
    for (final (message, def) in [
      ('in a constructor', ConstructorErrorNgDef),
      ('in an input', InputErrorNgDef),
      ('in a query', QueryErrorNgDef),
    ]) {
      test('$message are reported every time, and leave the template usable', () {
        fail = true;
        final throwsIt = throwsA(isA<StateError>().having((e) => e.message, 'message', message));
        expect(() => create<Object>(def), throwsIt);
        expect(() => create<Object>(def), throwsIt);
        fail = false;
        final fixture = create<Object>(def);
        expect(text(fixture), 'OK');
        if (fixture.componentInstance case final QueryError c) expect(c.found, isNotNull);
      });
    }
  });

  group('TemplateRef', () {
    String describe(Object node) => switch (node as SNode) {
          final SElement e => e.tagName.toLowerCase(),
          final SText t => '"${t.data.trim()}"',
          SComment() => '#',
          _ => '$node',
        };

    test('rootNodes are the native ones, including those of the nested views', () {
      final c = create(RootNodesNgDef).componentInstance;
      final nodes = [
        for (final Before(:template) in c.templates)
          (template.createEmbeddedView(null)..detectChanges()).rootNodes.map(describe).join(' ')
      ];
      expect(nodes, [
        'div "some text" span',
        '',
        '"text|" # "SUFFIX"',
        'div "text" # "SUFFIX"',
        '"text" # "SUFFIX"',
        '',
        '"1" "2" #',
        '"Updated" "ago" # #',
      ]);
      final menu = c.menu.template.createEmbeddedView(null)..detectChanges();
      expect([for (final n in menu.rootNodes) if (n is! SComment) textContentOf(n)], ['Header', '1', '2', '3']);
    });

    test('the context can be mutated and replaced', () {
      final fixture = create(ContextsNgDef);
      final c = fixture.componentInstance;
      final context = {'name': 'Frodo'};
      final view = c.template.createEmbeddedView(context);
      c.container.insert(view);
      void click() => dispatchEvent(all(fixture, 'button').single, 'click');
      String shown() {
        fixture.changeDetectorRef.markForCheck();
        fixture.detectChanges();
        click();
        return text(fixture);
      }

      expect(shown(), 'Frodo');
      context['name'] = 'Bilbo';
      expect(shown(), 'Bilbo');
      // ignore: deprecated_member_use_from_same_package
      view.context = {'name': 'Sam'};
      expect(shown(), 'Sam');
      expect(c.log, ['Frodo', 'Bilbo', 'Sam']);
    });
  });

  group('references', () {
    test('to elements, components and directives, before and after them', () {
      final fixture = create(ExportsNgDef);
      final c = fixture.componentInstance;
      final [before, bound, after, _, changed, nested] = all(fixture, 'p');
      expect([before, after].map(textContentOf), everyElement('Nancy Drew one'));
      expect(outerHtmlOf(bound), contains('title="one"'));
      expect(outerHtmlOf(bound), contains('aria-label="one"'));
      expect(outerHtmlOf(bound), contains('class="red"'));
      expect([for (final d in c.inputs) d.comp], [c.component, c.component]);
      expect(textContentOf(changed), 'Drew!?@');
      expect(outerHtmlOf(querySelector(fixture.nativeElement, 'b')!), contains('title="Drew!?@"'));
      expect(textContentOf(nested), 'one - two');
    });

    test('changed by the hooks after they are read', () {
      final throwsIt = throwsA(isA<Object>().having((e) => '$e', 'message', contains('NG0100')));
      expect(() => create(BackwardReferenceNgDef), throwsIt);
      expect(() => create(SameNodeReferenceNgDef), throwsIt);
    });
  });
}
