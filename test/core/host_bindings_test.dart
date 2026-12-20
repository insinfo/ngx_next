// Port of angular/packages/core/test/acceptance/host_binding_spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'host_bindings_test.ngx.dart';

@Component(template: '...', host: {'class': 'root', 'style': 'color: red'}, changeDetection: ChangeDetectionStrategy.eager, providers: [Service])
class RootCmp {
  final Service service = inject<Service>(Service);
  @HostBinding('style')
  Object? styles = <String, Object?>{};
  @HostBinding('class')
  Object? classes = <String, Object?>{};
  @HostBinding()
  String title = 'my-title';
}

@Injectable()
class Service {}

@Component(template: '...', changeDetection: ChangeDetectionStrategy.eager, host: {'class': 'foo bar'})
class ParentCmp {
  @HostBinding('style.width')
  String width1 = '100px';
  @HostBinding('style.height')
  String height1 = '100px';
  @HostBinding('style.opacity')
  String opacity1 = '0.5';
}

@Component(selector: 'child-cmp', template: '...', changeDetection: ChangeDetectionStrategy.eager, host: {'class': 'foo baz'})
class ChildCmp extends ParentCmp {
  @HostBinding('style.width')
  String width2 = '200px';
  @HostBinding('style.height')
  String height2 = '200px';
}

@Directive(selector: '[parentDir]')
class ParentDir {
  @HostBinding('style.width')
  String get width1 => '100px';
  @HostBinding('style.height')
  String get height1 => '100px';
  @HostBinding('style.color')
  String get color1 => 'red';
}

@Directive(selector: '[childDir]')
class ChildDir extends ParentDir {
  @HostBinding('style.width')
  String get width2 => '200px';
  @HostBinding('style.height')
  String get height2 => '200px';
}

@Directive(selector: '[siblingDir]')
class SiblingDir {
  @HostBinding('style.width')
  String get width3 => '300px';
  @HostBinding('style.height')
  String get height3 => '300px';
  @HostBinding('style.opacity')
  String get opacity3 => '0.5';
  @HostBinding('style.color')
  String get color3 => 'blue';
}

@Component(template: '''
<child-cmp></child-cmp>
<div childDir siblingDir></div>
<ng-container [class.foo]="true" [style.color]="'red'" [class]="'x'" classDir>...</ng-container>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [ChildCmp, SiblingDir, ChildDir, ClassDir])
class Styles {}

@Directive(selector: '[classDir]')
class ClassDir {
  @HostBinding('class.other')
  bool other = true;
}

@Directive(selector: '[idDir]')
class IdDir {
  @HostBinding()
  String id = 'foo';
}

@Directive(selector: '[nameDir]')
class NameDir {
  @HostBinding('className')
  String name = 'foo';
}

@Directive(selector: '[plain]')
class Plain {}

@Component(selector: 'init-hook', changeDetection: ChangeDetectionStrategy.eager, template: '')
class InitHook implements OnInit, OnChanges, DoCheck, AfterContentInit {
  @Input()
  String inputValue = '';
  String changes = '', init = '', check = '', content = '';
  @override
  void ngOnChanges(Map<String, SimpleChange> _) => changes = 'changes';
  @override
  void ngOnInit() => init = 'init';
  @override
  void ngDoCheck() => check = 'check';
  @override
  void ngAfterContentInit() => content = 'content';
  @HostBinding('title')
  String get value => '$inputValue-$changes-$init-$check-$content';
}

@Directive(selector: 'input[disabledDir]')
class DisabledDir {
  @Input()
  bool disabled = false;
  @HostBinding('disabled')
  bool hostDisabled = false;
}

@Component(selector: 'names-cmp', template: '', changeDetection: ChangeDetectionStrategy.eager, host: {
  '[id]': "['red', id]",
  '[title]': "[title, 'other']",
  '[dir]': 'dir',
  '[aria-label]': 'title',
  '[attr.x]': "condition ? ['red', id] : 'green'",
})
class NamesCmp {
  @Input()
  List<String> names = [];
  String id = 'blue', title = 'mine', dir = 'ltr';
  bool condition = true;
}

@Directive(selector: '[literalDir]', host: {'[attr.y]': "[y, 'literal']", '(click)': 'clicks = clicks + 1'})
class LiteralDir {
  String y = 'my';
  int clicks = 0;
}

@Directive(selector: '[dir1]', host: {'style': 'color: red; width: 1px', 'id': 'dir1', 'lang': 'dir1', 'role': 'listbox'})
class Dir1 {}

@Directive(selector: '[dir2]', host: {'id': 'dir2', 'lang': 'dir2'})
class Dir2 {}

@Component(selector: 'count-cmp', template: '<ng-content/>', changeDetection: ChangeDetectionStrategy.eager, host: {'[id]': 'foos.length'})
class CountCmp {
  @ContentChildren('foo')
  late QueryList<Object?> foos;
}

@Component(selector: 'width-cmp', template: '', changeDetection: ChangeDetectionStrategy.eager, host: {'[style.width.px]': 'width'})
class WidthCmp {
  final ViewContainerRef container = inject<ViewContainerRef>(ViewContainerRef);
  int width = 2;
}

@Directive(selector: '[edge]', host: {'[class.a]': 'true', '[class.b]': 'false'})
class Edge {
  @HostBinding('class.c')
  bool isC = false;
}

@Component(template: '''
<span nameDir></span><i plain idDir></i><i idDir></i>
@for (row of rows; track row) {<b idDir></b>}
<init-hook [inputValue]="value"></init-hook>
<input disabledDir [disabled]="disabled">
<names-cmp literalDir [names]="['Nancy', value, 'Ned']"></names-cmp>
<u dir1 dir2 id="tmpl" style="color: blue"></u>
<count-cmp><div #foo></div><div #foo></div></count-cmp>
<width-cmp></width-cmp><em edge></em>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [
  NameDir, Plain, IdDir, InitHook, DisabledDir, NamesCmp, LiteralDir, Dir1, Dir2, CountCmp, WidthCmp, Edge, //
])
class App {
  List<int> rows = [];
  String value = 'input';
  bool disabled = true;
  @ViewChild(NameDir)
  late NameDir nameDir;
  @ViewChildren(IdDir)
  late QueryList<IdDir> ids;
  @ViewChild(DisabledDir)
  late DisabledDir disabledDir;
  @ViewChild(NamesCmp)
  late NamesCmp names;
  @ViewChild(LiteralDir)
  late LiteralDir literal;
  @ViewChild(WidthCmp)
  late WidthCmp width;
  @ViewChild(Edge)
  late Edge edge;
}

@Directive(selector: '[unsafeHref]', host: {'[attr.href]': 'value'})
class UnsafeHref {
  Object? value;
}

@Directive(selector: '[unsafeHtml]', host: {'[innerHTML]': 'value'})
class UnsafeHtml {
  Object? value;
}

@Component(template: '<a unsafeHref></a><b unsafeHtml></b>', changeDetection: ChangeDetectionStrategy.eager, imports: [UnsafeHref, UnsafeHtml])
class Unsafe {
  @ViewChild(UnsafeHref)
  late UnsafeHref href;
  @ViewChild(UnsafeHtml)
  late UnsafeHtml html;
}

@Directive(selector: '[staticAttr]', host: {'static': 'attr'})
class StaticAttr {}

@Directive(selector: '[dynamicAttr]', host: {'[attr.dynamic]': '"dynamic"'})
class DynamicAttr {}

@Component(template: '<ng-container staticAttr dynamicAttr></ng-container>', changeDetection: ChangeDetectionStrategy.eager, imports: [StaticAttr, DynamicAttr])
class OnContainer {}

@Component(template: '<ng-template staticAttr dynamicAttr></ng-template>', changeDetection: ChangeDetectionStrategy.eager, imports: [StaticAttr, DynamicAttr])
class OnTemplate {}

@Component(template: '<ng-container staticAttr/><ng-template staticAttr/>', changeDetection: ChangeDetectionStrategy.eager, imports: [StaticAttr])
class StaticOnContainer {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: 'leaf')
class Leaf {}

// Detecting the changes of another view between two bindings of a view.
@Component(selector: 'inner-parent', template: '<div #slot></div><p>{{ prop }}</p><p>{{ prop2 }}</p>', changeDetection: ChangeDetectionStrategy.eager, host: {
  '[style.color]': 'color',
})
class InnerParent implements AfterViewInit {
  String color = 'red';
  String _prop = '';
  ComponentRef<Leaf>? child;
  @ViewChild('slot', read: ViewContainerRef)
  late ViewContainerRef container;
  @Input()
  set prop(String value) {
    _prop = value;
    child?.changeDetectorRef.detectChanges();
  }

  String get prop => _prop;
  @Input()
  int prop2 = 0;
  @override
  void ngAfterViewInit() => child = container.createComponent(LeafNgDef);
}

@Component(template: '<inner-parent [prop]="prop" [prop2]="prop2"></inner-parent>', changeDetection: ChangeDetectionStrategy.eager, imports: [InnerParent])
class OuterParent {
  String prop = 'a';
  int prop2 = 1;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();
  SElement one(ComponentFixture<Object?> fixture, String selector) =>
      querySelectorAll(fixture.nativeElement, selector).first as SElement;
  Set<String> classes(Object element) => {...?(element as SElement).getAttribute('class')?.split(' ')};

  test('the host bindings of a root component', () {
    final fixture = create(RootCmpNgDef);
    final c = fixture.componentInstance;
    final host = fixture.nativeElement as SElement;
    expect([classes(host), host.getAttribute('title'), host.getAttribute('style')], [
      {'root'},
      'my-title',
      'color: red;'
    ]);
    for (final (width, name) in [('100px', 'foo'), ('200px', 'bar')]) {
      c
        ..styles = {'width': width}
        ..classes = name
        ..title = name;
      fixture.detectChanges();
      expect([classes(host), host.getAttribute('title')], [
        {'root', name},
        name
      ]);
      expect(host.getAttribute('style'), allOf(contains('color: red'), contains('width: $width')));
    }
  });

  test('styles and classes of superclasses and siblings', () {
    final fixture = create(StylesNgDef);
    final child = one(fixture, 'child-cmp');
    expect(classes(child), {'foo', 'bar', 'baz'});
    expect(child.getAttribute('style')!.split(';').map((s) => s.trim()).where((s) => s.isNotEmpty),
        unorderedEquals(['width: 200px', 'height: 200px', 'opacity: 0.5']));
    expect(one(fixture, 'div').getAttribute('style')!.split(';').map((s) => s.trim()).where((s) => s.isNotEmpty),
        unorderedEquals(['width: 200px', 'height: 200px', 'color: red', 'opacity: 0.5']));
  });

  test('host bindings of directives and components', () {
    final fixture = create(AppNgDef);
    final c = fixture.componentInstance;
    String? attr(String selector, String name) => one(fixture, selector).getAttribute(name);

    expect(attr('span', 'class'), 'foo');
    expect([for (final i in querySelectorAll(fixture.nativeElement, 'i')) (i as SElement).getAttribute('id')],
        ['foo', 'foo']);
    expect(attr('init-hook', 'title'), 'input-changes-init-check-content');
    expect([c.disabledDir.disabled, attr('input', 'disabled')], [true, null]);
    final names = c.names.names;
    expect(names, ['Nancy', 'input', 'Ned']);
    expect([for (final n in ['id', 'title', 'dir', 'x', 'y', 'aria-label']) attr('names-cmp', n)],
        ['[red, blue]', '[mine, other]', 'ltr', '[red, blue]', '[my, literal]', 'mine']);
    expect([for (final n in ['id', 'lang', 'role', 'style']) attr('u', n)],
        ['tmpl', 'dir2', 'listbox', 'color: blue; width: 1px;']);
    expect(attr('count-cmp', 'id'), '2');
    expect(attr('width-cmp', 'style'), 'width: 2px;');
    expect(attr('em', 'class'), 'a');

    c
      ..rows = [1, 2, 3]
      ..nameDir.name = 'bar'
      ..ids.first.id = 'bar'
      ..value = 'input2'
      ..disabled = false
      ..disabledDir.hostDisabled = true
      ..names.id = 'green'
      ..names.title = 'TITLE'
      ..names.condition = false
      ..literal.y = 'your'
      ..width.width = 5
      ..edge.isC = true;
    fixture.detectChanges();
    expect(attr('span', 'class'), 'bar');
    expect([for (final i in querySelectorAll(fixture.nativeElement, 'i, b')) (i as SElement).getAttribute('id')],
        ['bar', 'foo', 'foo', 'foo', 'foo']);
    expect(attr('init-hook', 'title'), 'input2-changes-init-check-content');
    expect([c.disabledDir.disabled, attr('input', 'disabled')], [false, '']);
    expect([for (final n in ['id', 'title', 'dir', 'x', 'y', 'aria-label']) attr('names-cmp', n)],
        ['[red, green]', '[TITLE, other]', 'ltr', 'green', '[your, literal]', 'TITLE']);
    expect(attr('width-cmp', 'style'), 'width: 5px;');
    expect(classes(one(fixture, 'em')), {'a', 'c'});
    dispatchEvent(one(fixture, 'names-cmp'), 'click');
    expect(c.literal.clicks, 1);
  });

  test('sanitization', () {
    final fixture = create(UnsafeNgDef);
    final c = fixture.componentInstance;
    final sanitizer = TestBed.inject<DomSanitizer>(DomSanitizer);
    const url = 'javascript:alert(1)', html = '<img src="javascript:alert(3)">';
    c.href.value = url;
    c.html.value = html;
    fixture.detectChanges();
    expect(one(fixture, 'a').getAttribute('href'), 'unsafe:$url');
    expect(outerHtmlOf(one(fixture, 'b')), '<b unsafehtml=""><img src="unsafe:javascript:alert(3)"></b>');
    c.href.value = sanitizer.bypassSecurityTrustUrl(url);
    c.html.value = sanitizer.bypassSecurityTrustHtml(html);
    fixture.detectChanges();
    expect(one(fixture, 'a').getAttribute('href'), url);
    expect(outerHtmlOf(one(fixture, 'b')), contains(html));
    c.href.value = sanitizer.bypassSecurityTrustStyle(url);
    expect(fixture.detectChanges, throwsA(predicate((e) => '$e'.contains('Required a safe URL, got a Style'))));
    c.href.value = null;
  });

  test('bindings on a container are rejected', () {
    for (final def in <ComponentDef<Object?>>[OnContainerNgDef, OnTemplateNgDef]) {
      expect(
          () => create(def),
          throwsA(predicate((e) => '$e'.contains('Attempted to set attribute `dynamic` on a container node. '
              'Host bindings are not valid on ng-container or ng-template.'))));
    }
  });

  test('static attributes on a container are ignored', () {
    expect(outerHtmlOf(create(StaticOnContainerNgDef).nativeElement), isNot(contains('static')));
  });

  test('changes detected in the middle of another view', () {
    final fixture = create(OuterParentNgDef);
    fixture.componentInstance
      ..prop = 'b'
      ..prop2 = 2;
    fixture.detectChanges();
    expect(
        [for (final p in querySelectorAll(fixture.nativeElement, 'p')) (p as SElement).textContent], ['b', '2']);
  });
}
