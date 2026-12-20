// Port of angular/packages/core/test/acceptance/view_container_ref_spec.ts:
// lifecycle hooks, host bindings, namespaces and change detection of the
// views created in containers.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'view_container_hooks_test.ngx.dart';

const eager = ChangeDetectionStrategy.eager;

final List<String> log = [];

@Directive(selector: '[vcref]')
class Vc {
  final ViewContainerRef ref = inject<ViewContainerRef>(ViewContainerRef);
  @Input()
  TemplateRef<Object?>? tpl;
}

@Component(selector: 'hooks', template: '{{ name }}', changeDetection: eager)
class Hooks
    implements
        OnChanges,
        OnInit,
        DoCheck,
        AfterContentInit,
        AfterContentChecked,
        AfterViewInit,
        AfterViewChecked,
        OnDestroy {
  @Input()
  String? name;
  @override
  void ngOnChanges(Map<String, SimpleChange> changes) => log.add('onChanges-$name');
  @override
  void ngOnInit() => log.add('onInit-$name');
  @override
  void ngDoCheck() => log.add('doCheck-$name');
  @override
  void ngAfterContentInit() => log.add('afterContentInit-$name');
  @override
  void ngAfterContentChecked() => log.add('afterContentChecked-$name');
  @override
  void ngAfterViewInit() => log.add('afterViewInit-$name');
  @override
  void ngAfterViewChecked() => log.add('afterViewChecked-$name');
  @override
  void ngOnDestroy() => log.add('onDestroy-$name');
}

@Component(template: '''
<ng-template #foo><hooks [name]="'C'"></hooks></ng-template>
<hooks vcref [tpl]="foo" [name]="'A'"></hooks>
<hooks [name]="'B'"></hooks>
''', imports: [Hooks, Vc], changeDetection: eager)
class HooksParent {
  @ViewChild(Vc)
  late Vc vc;
}

@Component(selector: 'host-bindings', host: {'id': 'attribute', '[title]': 'title'}, template: '', changeDetection: eager)
class HostBindings {
  String title = 'initial';
}

@Component(template: '<ng-template vcref></ng-template>', imports: [Vc], changeDetection: eager)
class HostBindingsParent {
  @ViewChild(Vc, static: true)
  late Vc vc;
}

@Component(selector: 'svg[some-attr]', template: '<svg><g></g></svg>')
class SvgHost {}

@Component(selector: 'MATH[some-attr]', template: '<math><mi></mi></math>')
class MathHost {}

@Component(selector: 'g[dynamic-group]', template: '<svg:text>SVG content</svg:text>')
class SvgGroup {}

@Component(selector: 'div[dynamic-html]', template: 'HTML content')
class Html {}

@Component(template: '''
<ng-container #top></ng-container>
<svg><ng-container #inSvg></ng-container><foreignObject><p #inForeignObject></p></foreignObject></svg>
''')
class Namespaces {
  @ViewChild('top', read: ViewContainerRef)
  late ViewContainerRef top;
  @ViewChild('inSvg', read: ViewContainerRef)
  late ViewContainerRef inSvg;
  @ViewChild('inForeignObject', read: ViewContainerRef)
  late ViewContainerRef inForeignObject;
}

@Component(template: '<div>Some content</div><svg></svg>')
class EndsWithSvg {
  final ViewContainerRef vcr = inject<ViewContainerRef>(ViewContainerRef);
}

@Component(template: '', changeDetection: eager)
class CountsChecks implements DoCheck {
  int checks = 0;
  @override
  void ngDoCheck() => checks++;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('the hooks of the views run in order', () {
    const checksOfParent = [
      'afterContentChecked-A',
      'afterContentChecked-B',
      'afterViewChecked-A',
      'afterViewChecked-B',
    ];
    List<String> checks([List<String> ofView = const []]) => ['doCheck-A', 'doCheck-B', ...ofView, ...checksOfParent];
    List<String> checked(String name) => ['doCheck-$name', 'afterContentChecked-$name', 'afterViewChecked-$name'];

    late ComponentFixture<HooksParent> fixture;
    late ViewContainerRef vcr;
    List<String> check() {
      log.clear();
      fixture.detectChanges();
      return List.of(log);
    }

    String html() => querySelectorAll(fixture.nativeElement, 'hooks').map(outerHtmlOf).join();

    setUp(() {
      fixture = TestBed.createComponent(HooksParentNgDef);
      expect(check(), [
        for (final name in ['A', 'B']) ...['onChanges-$name', 'onInit-$name', 'doCheck-$name'],
        for (final name in ['A', 'B']) ...['afterContentInit-$name', 'afterContentChecked-$name'],
        for (final name in ['A', 'B']) ...['afterViewInit-$name', 'afterViewChecked-$name'],
      ]);
      expect(check(), checks());
      vcr = fixture.componentInstance.vc.ref;
      log.clear();
    });

    /// The checks of the view of [name] once created, detached, inserted
    /// again and removed.
    void expectChecksOf(String name) {
      expect(check(), checks(checked(name)));
      final view = vcr.detach(0)!;
      expect(check(), checks());
      vcr.insert(view);
      expect(check(), checks(checked(name)));
      log.clear();
      vcr.remove(0);
      expect(log, ['onDestroy-$name']);
      expect(check(), checks());
    }

    test('with createEmbeddedView', () {
      vcr.createEmbeddedView(fixture.componentInstance.vc.tpl!, null);
      expect(html(), '<hooks vcref="">A</hooks><hooks></hooks><hooks>B</hooks>');
      expect(log, isEmpty);
      expect(
          check(),
          checks([
            'onChanges-C',
            'onInit-C',
            'doCheck-C',
            'afterContentInit-C',
            'afterContentChecked-C',
            'afterViewInit-C',
            'afterViewChecked-C',
          ]));
      expect(html(), '<hooks vcref="">A</hooks><hooks>C</hooks><hooks>B</hooks>');
      expectChecksOf('C');
    });

    test('with createComponent', () {
      final ref = vcr.createComponent(HooksNgDef);
      expect(html(), '<hooks vcref="">A</hooks><hooks></hooks><hooks>B</hooks>');
      expect(log, isEmpty);
      ref.instance.name = 'D';
      expect(
          check(),
          checks([
            'onInit-D',
            'doCheck-D',
            'afterContentInit-D',
            'afterContentChecked-D',
            'afterViewInit-D',
            'afterViewChecked-D',
          ]));
      expect(html(), '<hooks vcref="">A</hooks><hooks>D</hooks><hooks>B</hooks>');
      expectChecksOf('D');
    });
  });

  test('the host bindings of a dynamic component are updated', () {
    final fixture = TestBed.createComponent(HostBindingsParentNgDef)..detectChanges();
    final ref = fixture.componentInstance.vc.ref.createComponent(HostBindingsNgDef);
    for (final title in ['initial', 'changed']) {
      ref.instance.title = title;
      fixture.detectChanges();
      expect(outerHtmlOf(ref.location.nativeElement), '<host-bindings id="attribute" title="$title"></host-bindings>');
    }
  });

  group('the namespace of a dynamic host element', () {
    late Namespaces containers;
    setUp(() => containers = (TestBed.createComponent(NamespacesNgDef)..detectChanges()).componentInstance);
    (String, String?) create(ViewContainerRef vcr, ComponentDef<Object?> def) {
      final element = vcr.createComponent(def).location.nativeElement as SElement;
      return (element.tagName, element.namespace);
    }

    test('depends on its name', () {
      expect(create(containers.top, SvgHostNgDef), ('svg', 'svg'));
      expect(create(containers.top, MathHostNgDef), ('math', 'math'));
      expect(create(containers.top, HtmlNgDef), ('div', null));
    });

    test('is the one of the insertion point', () {
      expect(create(containers.inSvg, SvgGroupNgDef), ('g', 'svg'));
      expect(create(containers.inForeignObject, HtmlNgDef), ('div', null));
    });

    test('is not the one of the previous element', () {
      final vcr = TestBed.createComponent(EndsWithSvgNgDef).componentInstance.vcr;
      expect(create(vcr, HtmlNgDef), ('div', null));
    });
  });

  test('the ChangeDetectorRef of a ComponentRef checks its host view', () {
    final fixture = TestBed.createComponent(HostBindingsParentNgDef);
    final ref = fixture.componentInstance.vc.ref.createComponent(CountsChecksNgDef);
    expect(ref.instance.checks, 0);
    ref.changeDetectorRef.detectChanges();
    expect(ref.instance.checks, 1);
    fixture.changeDetectorRef.detectChanges();
    expect(ref.instance.checks, 2);
    // The one of its injector only checks the content of the component.
    ref.injector.get<ChangeDetectorRef>(ChangeDetectorRef).detectChanges();
    expect(ref.instance.checks, 2);
  });
}
