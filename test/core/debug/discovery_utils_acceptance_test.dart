// Port of angular/packages/core/test/acceptance/discover_utils_spec.ts.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/debug/debug_registry.dart' show debugContextOf;
import 'package:ngx_next/src/core/debug/discovery_utils.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SComment, SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'discovery_utils_acceptance_test.ngx.dart';

const InjectionToken<String> name = InjectionToken<String>('name');
final List<Object> children = [], directives = [], log = [];

@Component(selector: 'child-cmp', template: '<p></p>', providers: [ValueProvider(name, 'Child')])
class Child {
  Child() {
    children.add(this);
  }
}

@Directive(selector: '[dirA]', exportAs: 'dirA')
class DirectiveA {
  DirectiveA() {
    directives.add(this);
  }
  @Input('a')
  int b = 2;
  @Output('c')
  final EventEmitter<Object?> d = EventEmitter<Object?>();
}

@Component(template: r'''
<span (click)="add($event)" *ngIf="spanVisible">{{ text }}</span>
<div dirA #div #foo="dirA"></div>
<child-cmp></child-cmp>
<child-cmp dirA #child></child-cmp>
<child-cmp dirA *ngIf="childVisible"></child-cmp>
<ng-container><p></p></ng-container>
<b *ngIf="visible">Bold</b>
''', imports: [NgIf, Child, DirectiveA], changeDetection: ChangeDetectionStrategy.eager)
class MyApp {
  String text = 'INIT';
  bool spanVisible = true, childVisible = true, visible = true;
  @Input('a')
  int b = 2;
  @Output('c')
  final EventEmitter<Object?> d = EventEmitter<Object?>();
  void add(Object event) => log.add(event);
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  late ComponentFixture<MyApp> fixture;
  late MyApp app;
  late SElement root, span, div;
  late List<SElement> child, p;

  setUp(() {
    children.clear();
    directives.clear();
    log.clear();
    TestBed.configureTestingModule(providers: [const ValueProvider(name, 'Module')]);
    fixture = TestBed.createComponent(MyAppNgDef)..detectChanges();
    app = fixture.componentInstance;
    root = fixture.nativeElement as SElement;
    List<SElement> all(String selector) => querySelectorAll(root, selector).cast<SElement>().toList();
    span = all('span').single;
    div = all('div').single;
    child = all('child-cmp');
    p = all('p');
  });

  void destroyNodes() {
    app
      ..spanVisible = false
      ..childVisible = false;
    fixture.detectChanges();
  }

  test('getComponent', () {
    expect([span, div, p[0]].map(getComponent), everyElement(isNull));
    expect(getComponent(root), same(app));
    expect(child.map(getComponent), children);
    destroyNodes();
    expect(getComponent(span), isNull);
    expect(getComponent(child[2]), same(children[2]));
  });

  test('getContext', () {
    expect(getContext(child[0]), same(app));
    expect((getContext(child[2])! as NgIfContext).$implicit, isTrue);
    expect(getContext(p[0]), same(children[0]));
    expect(getContext(span), isNotNull);
    destroyNodes();
    expect(getContext(span), isNull);
  });

  test('getHostElement', () {
    expect([for (final i in [app, children[0], children[1], directives[0], directives[1]]) getHostElement(i)],
        [root, child[0], child[1], div, child[1]]);
    expect(getHostElement(Object()), isNull);
  });

  test('getInjector', () {
    String nameOf(Object target) => getInjector(target).get<String>(name);
    expect([root, app, directives[0]].map(nameOf), everyElement('Module'));
    expect([child[0], p[0], children[0], children[1], directives[1]].map(nameOf), everyElement('Child'));
    expect(getInjector(root).get<MyApp>(MyApp), same(app));
    destroyNodes();
    expect(getInjector(span), isNotNull);
  });

  test('getDirectives', () {
    expect([root, span, child[0], SElement('div')].map(getDirectives), everyElement(isEmpty));
    expect(getDirectives(div), [directives[0]]);
    expect(getDirectives(child[1]), [directives[1]]);
    destroyNodes();
    expect(getDirectives(span), isEmpty);
  });

  test('getOwningComponent', () {
    expect([root, app].map(getOwningComponent), everyElement(isNull));
    expect([...child, ...children, span, div, ...directives].map(getOwningComponent), everyElement(same(app)));
    expect(p.take(3).map(getOwningComponent), children);
    destroyNodes();
    expect(getOwningComponent(span), isNull);
  });

  test('getLocalRefs', () {
    expect([root, app, span, child[0]].map(getLocalRefs), everyElement(isEmpty));
    for (final target in [div, directives[0]]) {
      expect(getLocalRefs(target), {'div': anything, 'foo': directives[0]});
    }
    for (final target in [child[1], directives[1]]) {
      expect(getLocalRefs(target), {'child': children[1]});
    }
    destroyNodes();
    expect(getLocalRefs(span), isEmpty);
  });

  test('getRootComponents', () {
    for (final target in [app, children[0], children[1], ...directives, child[0], child[1], div, p[0], span]) {
      expect(getRootComponents(target), [app]);
    }
    destroyNodes();
    expect(getRootComponents(span), isEmpty);
  });

  test('getListeners', () {
    expect([root, child[0]].map(getListeners), everyElement(isEmpty));
    final listener = getListeners(span).single;
    expect((listener.name, listener.element, listener.useCapture, listener.type), ('click', span, false, 'dom'));
    dispatchEvent(span, 'click');
    expect(log, hasLength(1));
    destroyNodes();
    expect(getListeners(span), isEmpty);
  });

  test('the nodes of templates and containers have a context', () {
    final comments = root.children.whereType<SComment>();
    expect(comments, isNotEmpty);
    expect(comments.first, predicate((c) => debugContextOf(c as Object) != null));
  });

  test('getDirectiveMetadata', () {
    final component = getDirectiveMetadata(app)!;
    expect([component.inputs, component.outputs, component.onPush, component.encapsulation], [
      {'a': 'b'},
      {'c': 'd'},
      false,
      ViewEncapsulation.none
    ]);
    final directive = getDirectiveMetadata(getDirectives(div).single)!;
    expect([directive.inputs, directive.outputs], [
      {'a': 'b'},
      {'c': 'd'}
    ]);
    expect(getDirectiveMetadata(null), isNull);
  });
}
