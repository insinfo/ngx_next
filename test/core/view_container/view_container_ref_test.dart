// Port of angular/packages/core/test/acceptance/view_container_ref_spec.ts.
import 'dart:math';

import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/debug/debug.dart' show debugNodeAdapter;
import 'package:ngx_next/src/platform/server/dom.dart' show SElement, SNode, SText;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'view_container_ref_test.ngx.dart';

@Directive(selector: '[vcref]', exportAs: 'vcref')
class Vc {
  final ViewContainerRef ref = inject<ViewContainerRef>(ViewContainerRef);
  final ElementRef<Object> element = inject<ElementRef<Object>>(ElementRef);
  @Input()
  TemplateRef<Object?>? tpl;

  EmbeddedViewRef<Object?> create([Object? value, int? index]) =>
      ref.createEmbeddedView(tpl!, {r'$implicit': value}, index: index);
}

@Directive(selector: '[constructorDir]')
class ConstructorDir {
  ConstructorDir() {
    inject<ViewContainerRef>(ViewContainerRef)
        .createEmbeddedView(inject<TemplateRef<Object?>>(TemplateRef), const <String, Object?>{});
  }
}

@Directive(selector: '[structDir]')
class StructDir {
  final ViewContainerRef _container = inject<ViewContainerRef>(ViewContainerRef);
  final TemplateRef<Object?> _template = inject<TemplateRef<Object?>>(TemplateRef);
  void create() => _container.createEmbeddedView(_template, const <String, Object?>{});
  void destroy() => _container.clear();
}

@Component(template: '<ng-template #t let-v>{{ v }}</ng-template><p vcref [tpl]="t"></p>', changeDetection: ChangeDetectionStrategy.eager, imports: [Vc])
class Inserting {
  @ViewChild(Vc, static: true)
  late Vc vc;
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
<b><ng-template #a>A</ng-template><ng-template #b>B</ng-template></b>
<i>1<ng-template #c1></ng-template>2<ng-template #c2></ng-template>3</i>
''')
class Containers {
  @ViewChild('a', static: true)
  late TemplateRef<Object?> a;
  @ViewChild('b', static: true)
  late TemplateRef<Object?> b;
  @ViewChild('a', static: true, read: ViewContainerRef)
  late ViewContainerRef atA;
  @ViewChild('b', static: true, read: ViewContainerRef)
  late ViewContainerRef atB;
  @ViewChild('c1', static: true, read: ViewContainerRef)
  late ViewContainerRef c1;
  @ViewChild('c2', static: true, read: ViewContainerRef)
  late ViewContainerRef c2;
}

@Component(template: '<div>before<ng-template constructorDir><span #foo>|middle|</span></ng-template>after</div>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [ConstructorDir])
class InConstructor {
  @ViewChild('foo')
  ElementRef<Object>? foo;
}

@Component(template: '<ng-template constructorDir #foo><span #foo></span></ng-template>', changeDetection: ChangeDetectionStrategy.eager, imports: [ConstructorDir])
class InConstructorWithQuery {
  @ViewChild('foo')
  Object? foo;
}

@Component(template: '<ng-container vcref></ng-container>', changeDetection: ChangeDetectionStrategy.eager, imports: [Vc])
class OnContainer {
  @ViewChild(Vc, static: true)
  late Vc vc;
}

@Component(selector: 'hello-cmp', changeDetection: ChangeDetectionStrategy.eager, template: 'hello')
class Hello {}

@Component(selector: 'div.a[title="x"][plain]:not(b)', changeDetection: ChangeDetectionStrategy.eager, template: '')
class WithSelector {
  int checks = 0;
  void ngDoCheck() => checks++;
}

@Component(selector: 'two-slots', changeDetection: ChangeDetectionStrategy.eager, template: '<ng-content></ng-content><hr><ng-content></ng-content>')
class TwoSlots {}

@Component(selector: 're-projector', template: '<two-slots><ng-content></ng-content></two-slots>', changeDetection: ChangeDetectionStrategy.eager, imports: [TwoSlots])
class Reprojector {}

// ----- the order of the checks -----

@Component(template: '<ng-template #t let-v>{{ log(v) }}</ng-template><ng-container #at></ng-container>',
    changeDetection: ChangeDetectionStrategy.eager)
class CheckOrder {
  @ViewChild('t', static: true)
  late TemplateRef<Object?> template;
  @ViewChild('at', static: true, read: ViewContainerRef)
  late ViewContainerRef container;
  final List<Object?> checked = [];

  Object? log(Object? value) {
    checked.add(value);
    return value;
  }
}

// ----- destroying cleans the DOM -----

@Component(template: '''
<section><ng-template structDir>
  <u></u><ng-container><u></u><ng-container><b>Foo</b></ng-container><u></u></ng-container><u></u>
</ng-template></section>
<ng-template #foo><span>Foo</span></ng-template>
<section><ng-template structDir><u></u><ng-container [ngTemplateOutlet]="foo"></ng-container><u></u></ng-template></section>
<section><ng-template structDir><u></u><div [ngTemplateOutlet]="foo"><i></i></div><u></u></ng-template></section>
<section><ng-template structDir><u></u><ng-template [ngTemplateOutlet]="foo"></ng-template><u></u></ng-template></section>
<section><ng-template structDir>
  <u></u><ng-container><u></u><div [ngTemplateOutlet]="foo"></div><u></u></ng-container><u></u>
</ng-template></section>
<section><ng-template structDir>
  <ng-container i18n><u></u><div [ngTemplateOutlet]="foo"><i></i></div><u></u></ng-container>
</ng-template></section>
<section><ng-template structDir i18n><u></u><div [ngTemplateOutlet]="foo"><i></i></div><u></u></ng-template></section>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [StructDir, NgTemplateOutlet])
class DestroyCases {
  @ViewChildren(StructDir)
  late QueryList<StructDir> dirs;
}

// ----- views removing other views -----

@Component(template: '''
<div *ngIf="visible" [template]="parent">host</div>
<ng-template #parent><div [template]="child">parent</div></ng-template>
<ng-template #child>child</ng-template>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf, TemplateDir])
class Dependant {
  final ViewContainerRef container = inject<ViewContainerRef>(ViewContainerRef);
  bool visible = true;
}

@Directive(selector: '[template]')
class TemplateDir implements OnInit, OnDestroy {
  final Dependant host = inject<Dependant>(Dependant);
  @Input()
  late TemplateRef<Object?> template;
  late EmbeddedViewRef<Object?> ref;

  @override
  void ngOnInit() {
    ref = host.container.createEmbeddedView(template, const <String, Object?>{})..detectChanges();
  }

  @override
  void ngOnDestroy() => host.container.remove(host.container.indexOf(ref));
}

// ----- declaration and insertion points -----

@Component(selector: 'loop-cmp', template: '<ng-template ngFor [ngForOf]="items" [ngForTemplate]="tpl"></ng-template>', changeDetection: ChangeDetectionStrategy.eager, imports: [NgFor])
class Loop {
  @Input()
  TemplateRef<Object?>? tpl;
  @Input()
  Object? rows;
  List<Object?> get items => rows! as List<Object?>;
  String name = 'Loop';
}

typedef Row = ({String value, List<String> data});

@Component(template: '''
<ng-template #rowTemplate let-row>
  <ng-template #cellTemplate let-cell><div>{{ cell }} - {{ row.value }} - {{ name }}</div></ng-template>
  <loop-cmp [tpl]="cellTemplate" [rows]="row.data"></loop-cmp>
</ng-template>
<loop-cmp [tpl]="rowTemplate" [rows]="rows"></loop-cmp>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Loop])
class NestedLoops {
  String name = 'Parent';
  List<Row> rows = [
    (value: 'one', data: ['1', '2']),
    (value: 'two', data: ['3', '4']),
  ];
}

@Component(template: '''
<p><ng-container *ngFor="let item of items">|{{ item }}|</ng-container></p>
<p><ng-container><ng-container *ngFor="let item of items">|{{ item }}|</ng-container></ng-container></p>
<p><ng-container *ngFor="let item of items"><ng-container>|{{ item }}|</ng-container></ng-container></p>
<p><ng-container><ng-container *ngFor="let item of items"><ng-container>|{{ item }}|</ng-container></ng-container></ng-container></p>
<p><ng-container *ngFor="let item of items">{count, select, other {|{{ item }}|}}</ng-container></p>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgFor])
class ContainerRoots {
  List<String> items = ['one', 'two', 'three'];
  int count = 0;
}

// ----- projection -----

@Component(selector: 'child-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '<div><ng-content></ng-content></div>')
class Child {}

@Component(selector: 'child-view', template: '(<ng-content *ngIf="show"></ng-content>)', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf])
class ChildView {
  bool show = true;
}

@Component(
    selector: 'child-select',
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<p class="a"><ng-content select="header"></ng-content></p><p class="b"><ng-content></ng-content></p>')
class ChildSelect {}

@Component(template: '''
<ng-template #foo><span>{{ name }}</span></ng-template>
<child-cmp><header vcref [tpl]="foo">x</header></child-cmp>
<child-view>1<header vcref [tpl]="foo">x</header>2</child-view>
<child-select><header vcref [tpl]="foo">x</header></child-select>
<child-select><footer vcref [tpl]="foo">x</footer></child-select>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Child, ChildView, ChildSelect, Vc])
class Projecting {
  String name = 'bar';
  @ViewChildren(Vc)
  late QueryList<Vc> containers;
}

@Component(selector: 'root-cmp', template: '<ng-template [ngIf]="show"><ng-content></ng-content></ng-template>', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf])
class RootProjection {
  @Input()
  bool show = true;
}

@Component(template: '<root-cmp [show]="show"><ng-content></ng-content><div></div></root-cmp>', changeDetection: ChangeDetectionStrategy.eager, imports: [RootProjection])
class EmptyReprojection {
  bool show = true;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();
  String text(ComponentFixture<Object?> fixture, [String? selector]) =>
      textContentOf(selector == null ? fixture.nativeElement : querySelector(fixture.nativeElement, selector)!).trim();
  List<String> htmls(ComponentFixture<Object?> fixture, String selector) => [
        for (final e in querySelectorAll(fixture.nativeElement, selector))
          outerHtmlOf(e).replaceAll(RegExp('<!--.*?-->| vcref=""'), '')
      ];

  late ComponentFixture<Inserting> fixture;
  late Vc vc;
  String shown() {
    fixture.detectChanges();
    return text(fixture);
  }

  void insertAll(String values) {
    fixture = create(InsertingNgDef);
    vc = fixture.componentInstance.vc;
    values.split('').forEach(vc.create);
  }

  group('views', () {
    test('an index past the end or negative throws', () {
      insertAll('ABC');
      final view = vc.ref.get(0)!;
      for (final index in [-1, 42]) {
        expect(() => vc.ref.move(view, index), throwsRangeError);
        expect(() => vc.ref.insert(view, index), throwsRangeError);
        expect(() => vc.ref.detach(index), throwsRangeError);
        expect(() => vc.ref.remove(index), throwsRangeError);
        expect(() => vc.create('D', index), throwsRangeError);
        expect(vc.ref.get(index), isNull);
      }
      expect(shown(), 'ABC');
    });

    test('insert moves the attached ones', () {
      insertAll('012');
      final view = vc.ref.get(0)!;
      vc.ref.insert(view, 0);
      expect(shown(), '012');
      vc.ref.insert(view, 2);
      expect(shown(), '120');
      vc.ref.insert(vc.ref.get(0)!);
      expect(shown(), '201');
      fixture.destroy();
    });

    test('move keeps the nodes, and inserts the detached ones', () {
      insertAll('ABC');
      fixture.detectChanges();
      final view = vc.ref.get(0)! as EmbeddedViewRef<Object?>;
      final node = view.rootNodes.single as SText;
      node.data = '*';
      vc.ref.move(view, 2);
      expect(shown(), 'BC*');
      vc.ref.move(view, 1);
      expect(shown(), 'B*C');
      vc.ref.detach(1);
      expect(shown(), 'BC');
      expect(vc.ref.indexOf(view), -1);
      vc.ref.move(view, 0);
      expect(shown(), '*BC');
    });

    test('detach and remove', () {
      insertAll('ABCDE');
      final [a, _, _, d, e] = [for (var i = 0; i < 5; i++) vc.ref.get(i)!];
      vc.ref.detach(3);
      vc.ref.detach(0);
      expect(shown(), 'BCE');
      vc.ref.detach();
      expect(shown(), 'BC');
      expect([a.destroyed, d.destroyed, e.destroyed], [false, false, false]);
      final [b, c] = [vc.ref.get(0)!, vc.ref.get(1)!];
      vc.ref.remove(0);
      expect(shown(), 'C');
      vc.ref.remove();
      expect(shown(), '');
      expect([b.destroyed, c.destroyed], [true, true]);
      vc.ref.remove();
      expect(vc.ref.detach(), isNull);
      a.destroy();
    });

    test('destroyed ones cannot be inserted', () {
      insertAll('AB');
      final [a, b] = [vc.ref.get(0)!, vc.ref.get(1)!];
      vc.ref.remove();
      expect(() => vc.ref.insert(b), throwsA(isA<RuntimeError>().having((e) => e.code, 'code', 922)));
      a.destroy();
      expect(vc.ref.length, 0);
      expect(() => vc.ref.move(a, 0), throwsA(isA<RuntimeError>().having((e) => e.code, 'code', 923)));
    });

    test('change detection checks the inserted ones, in their order', () {
      final fixture = create(CheckOrderNgDef);
      final cmp = fixture.componentInstance;
      final container = cmp.container;
      final random = Random(7);
      // The values of the views of the container and of the detached ones.
      final inserted = <int>[];
      final detached = <int, ViewRef>{};
      var next = 0;
      void check(String operation) {
        cmp.checked.clear();
        fixture.changeDetectorRef.markForCheck();
        fixture.detectChanges(false);
        expect(cmp.checked, inserted, reason: operation);
      }

      check('empty');
      for (var step = 0; step < 300; step++) {
        final length = inserted.length;
        final operation = random.nextInt(step % 100 == 99 ? 1 : 7);
        switch (operation) {
          case 0 when step % 100 == 99:
            container.clear();
            inserted.clear();
          case 0 || 1:
            final index = random.nextInt(length + 1);
            container.createEmbeddedView(cmp.template, {r'$implicit': next}, index: index);
            inserted.insert(index, next++);
          case 2:
            container.createEmbeddedView(cmp.template, {r'$implicit': next});
            inserted.add(next++);
          case 3 when length > 0:
            final from = random.nextInt(length), to = random.nextInt(length);
            container.move(container.get(from)!, to);
            inserted.insert(to, inserted.removeAt(from));
          case 4 when length > 0:
            final index = random.nextInt(length);
            detached[inserted.removeAt(index)] = container.detach(index)!;
          case 5 when length > 0:
            final index = random.nextInt(length);
            container.remove(index);
            inserted.removeAt(index);
          case 6 when detached.isNotEmpty:
            final value = detached.keys.first;
            final index = random.nextInt(length + 1);
            container.insert(detached.remove(value)!, index);
            inserted.insert(index, value);
        }
        check('step $step, operation $operation');
      }
      expect(next, greaterThan(50));
    });

    test('inserted in another container', () {
      final fixture = create(ContainersNgDef);
      final c = fixture.componentInstance;
      final view = c.c1.createEmbeddedView(c.a, const <String, Object?>{});
      expect(text(fixture, 'i'), '1A23');
      c.c2.insert(view);
      expect(text(fixture, 'i'), '12A3');
      expect((c.c1.indexOf(view), c.c2.indexOf(view)), (-1, 0));
      c.atB.createEmbeddedView(c.b, const <String, Object?>{});
      expect(text(fixture, 'b'), 'B');
      c.atA.createEmbeddedView(c.a, const <String, Object?>{});
      expect(text(fixture, 'b'), 'AB');
    });

    test('created in the constructor of a directive', () {
      final fixture = TestBed.createComponent(InConstructorNgDef);
      expect(text(fixture), 'before|middle|after');
      fixture.detectChanges();
      expect(fixture.componentInstance.foo!.nativeElement, same(querySelector(fixture.nativeElement, 'span')));
      expect(create(InConstructorWithQueryNgDef).componentInstance.foo, isA<TemplateRef<Object?>>());
    });

    test('removed by the destruction of others', () {
      final fixture = create(DependantNgDef);
      final c = fixture.componentInstance;
      expect(c.container.length, 2);
      c.visible = false;
      fixture.changeDetectorRef.markForCheck();
      fixture.detectChanges();
      expect(c.container.length, 0);
    });

    test('destroying them cleans the DOM', () {
      final fixture = create(DestroyCasesNgDef);
      final initial = outerHtmlOf(fixture.nativeElement);
      final dirs = [...fixture.componentInstance.dirs];
      for (final d in dirs) {
        d.create();
      }
      fixture.detectChanges();
      expect([for (final s in querySelectorAll(fixture.nativeElement, 'section')) textContentOf(s).trim()],
          everyElement('Foo'));
      expect(dirs, hasLength(7));
      for (final d in dirs) {
        d.destroy();
      }
      fixture.detectChanges();
      expect(outerHtmlOf(fixture.nativeElement), initial);
    });
  });

  test('the comment of an ng-container is the insertion point', () {
    final fixture = create(OnContainerNgDef);
    final Vc(:ref, :element) = fixture.componentInstance.vc;
    expect(debugNodeAdapter.nodeType(element.nativeElement), 8);
    expect(debugNodeAdapter.childNodes(fixture.nativeElement), hasLength(1));
    final parent = SElement('div')..appendChild(element.nativeElement as SNode);
    final component = ref.createComponent(HelloNgDef);
    fixture.detectChanges();
    expect(parent.textContent, 'hello');
    expect(parent.children, hasLength(2));
    expect(parent.children.last, same(element.nativeElement));
    component.destroy();
    expect(parent.children, hasLength(1));
  });

  group('createComponent', () {
    test('the host element has the attributes and classes of the selector', () {
      insertAll('');
      final ref = vc.ref.createComponent(WithSelectorNgDef);
      expect(outerHtmlOf(ref.location.nativeElement), '<div class="a" title="x" plain=""></div>');
    });

    test('projects nodes', () {
      insertAll('');
      SText node(String text) => SText(text);
      vc.ref.createComponent(TwoSlotsNgDef, projectableNodes: [
        [node('1'), node('2')],
        [node('3'), node('4')],
      ]);
      vc.ref.createComponent(ReprojectorNgDef, projectableNodes: [
        [SElement('div')..appendChild(node('x'))],
      ]);
      fixture.detectChanges();
      expect(htmls(fixture, 'two-slots'), [
        '<two-slots>12<hr>34</two-slots>',
        '<two-slots><hr><div>x</div></two-slots>',
      ]);
    });

    test('a detached one can be destroyed, more than once', () {
      insertAll('');
      final ref = vc.ref.createComponent(HelloNgDef);
      expect(vc.ref.indexOf(ref.hostView), 0);
      vc.ref.detach(0);
      ref
        ..destroy()
        ..destroy();
      expect(shown(), '');
    });

    test('its host view can be moved', () {
      insertAll('AB');
      final ref = vc.ref.createComponent(HelloNgDef);
      vc.ref.move(ref.hostView, 0);
      expect(shown(), 'helloAB');
      vc.ref.insert(ref.hostView, 1);
      expect(shown(), 'AhelloB');
    });
  });

  group('declaration and insertion points', () {
    test('nested loops', () {
      final fixture = create(NestedLoopsNgDef);
      final divs = [for (final d in querySelectorAll(fixture.nativeElement, 'loop-cmp loop-cmp div')) textContentOf(d)];
      expect(divs, ['1 - one - Parent', '2 - one - Parent', '3 - two - Parent', '4 - two - Parent']);
      fixture.componentInstance
        ..rows = [
          (value: 'three', data: ['5', '6']),
          (value: 'four', data: ['7']),
        ]
        ..name = 'New';
      fixture.changeDetectorRef.markForCheck();
      fixture.detectChanges();
      expect([for (final d in querySelectorAll(fixture.nativeElement, 'loop-cmp loop-cmp div')) textContentOf(d)],
          ['5 - three - New', '6 - three - New', '7 - four - New']);
    });

    test('ng-container and ICU expressions as template roots', () {
      final fixture = create(ContainerRootsNgDef);
      final items = fixture.componentInstance.items;
      for (final change in [
        () {},
        () => items.insert(0, 'zero'),
        () => items.add('four'),
        () => items.insert(3, 'two point five'),
        () => items.removeAt(1),
      ]) {
        change();
        fixture.changeDetectorRef.markForCheck();
        fixture.detectChanges();
        expect([for (final p in querySelectorAll(fixture.nativeElement, 'p')) textContentOf(p)],
            List.filled(5, [for (final item in items) '|$item|'].join()));
      }
    });
  });

  group('projection', () {
    test('the views go along with the host of the container', () {
      final fixture = create(ProjectingNgDef);
      for (final c in [...fixture.componentInstance.containers]) {
        c.create();
      }
      fixture.detectChanges();
      expect(htmls(fixture, 'child-cmp, child-view, child-select'), [
        '<child-cmp><div><header>x</header><span>bar</span></div></child-cmp>',
        '<child-view>(1<header>x</header><span>bar</span>2)</child-view>',
        '<child-select><p class="a"><header>x</header><span>bar</span></p><p class="b"></p></child-select>',
        '<child-select><p class="a"></p><p class="b"><footer>x</footer><span>bar</span></p></child-select>',
      ]);
    });

    test('an empty slot projected at the root of a view', () {
      final fixture = create(EmptyReprojectionNgDef);
      expect(querySelectorAll(fixture.nativeElement, 'div'), hasLength(1));
      fixture.componentInstance.show = false;
      fixture.changeDetectorRef.markForCheck();
      fixture.detectChanges();
      expect(querySelectorAll(fixture.nativeElement, 'div'), isEmpty);
    });
  });
}
