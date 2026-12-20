// Port of angular/packages/core/test/acceptance/renderer_factory_spec.ts (the
// animation renderer is tested in test/animations).
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/hydration/delegating_renderer.dart';
import 'package:ngx_next/src/core/render/renderer.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'renderer_factory_test.ngx.dart';

final List<String> log = [];
RendererType? lastType;

class LoggingRenderer extends DelegatingRenderer {
  LoggingRenderer(super.delegate, [this.name]);

  /// The component this renderer was created for.
  final String? name;

  @override
  Renderer createRenderer(Object? hostElement, RendererType? type) {
    final renderer = delegate.createRenderer(hostElement, type);
    if (type == null) return LoggingRenderer(renderer);
    lastType = type;
    log.add('create');
    return LoggingRenderer(renderer, '${(type as ComponentDef<Object?>).type}');
  }

  @override
  void begin() => log.add('begin');
  @override
  void end() => log.add('end');
  @override
  void destroy() {
    if (name != null) log.add('destroy $name');
    delegate.destroy();
  }
}

/// Creates elements that are not DOM nodes.
class CustomRenderer extends DelegatingRenderer {
  CustomRenderer(super.delegate);
  @override
  Renderer createRenderer(Object? hostElement, RendererType? type) =>
      CustomRenderer(delegate.createRenderer(hostElement, type));
  @override
  Object createElement(String name, [String? namespace]) => CustomElement(name);
  @override
  void appendChild(Object parent, Object newChild) {}
}

class CustomElement {
  CustomElement(this.name);
  final String name;
}

@Component(selector: 'some-component', changeDetection: ChangeDetectionStrategy.eager, template: 'foo')
class SomeComponent implements OnInit, DoCheck {
  @override
  void ngOnInit() => log.add('init');
  @override
  void ngDoCheck() => log.add('check');
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: 'With error')
class Throwing implements OnInit {
  @override
  void ngOnInit() => throw StateError('threw');
}

@Component(template: '...', styles: ['.some-css-class { color: red; }'], changeDetection: ChangeDetectionStrategy.eager, encapsulation: ViewEncapsulation.shadowDom)
class Styled {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<div><span></span></div>')
class Plain {}

@Component(selector: 'basic-comp', changeDetection: ChangeDetectionStrategy.eager, template: 'comp(<ng-content></ng-content>)')
class Basic {}

@Component(template: '''
<basic-comp *ngIf="visible">A</basic-comp><basic-comp *ngIf="visible">B</basic-comp><i *ngIf="visible">C</i>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf, Basic])
class WithComponents {
  bool visible = true;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  void use(Renderer Function(Renderer platform) create) {
    log.clear();
    lastType = null;
    TestBed.configureTestingModule(
        providers: [FactoryProvider(Renderer, () => create(inject<Renderer>(PLATFORM_RENDERER)))]);
  }

  test('a check is between the begin and the end of the renderer', () {
    use(LoggingRenderer.new);
    final fixture = TestBed.createComponent(SomeComponentNgDef);
    expect(log, contains('create'));
    log.clear();
    fixture.componentRef.changeDetectorRef.detectChanges();
    expect(log, ['begin', 'init', 'check', 'end']);
    log.clear();
    fixture.componentRef.changeDetectorRef.detectChanges();
    expect(log, ['begin', 'check', 'end']);
  });

  test('a check that throws ends too', () {
    use(LoggingRenderer.new);
    final fixture = TestBed.createComponent(ThrowingNgDef);
    log.clear();
    expect(fixture.componentRef.changeDetectorRef.detectChanges, throwsStateError);
    expect(log, ['begin', 'end']);
  });

  test('the factory gets the styles of the component', () {
    use(LoggingRenderer.new);
    TestBed.createComponent(StyledNgDef);
    expect(lastType!.encapsulation, ViewEncapsulation.shadowDom);
    expect(lastType!.styles.single.replaceAll(RegExp(r'[\s;]'), ''), '.some-css-class{color:red}');
  });

  test('renderers are destroyed with the components, not with embedded views', () {
    use(LoggingRenderer.new);
    final fixture = TestBed.createComponent(WithComponentsNgDef)..detectChanges();
    final root = fixture.nativeElement as SElement;
    expect(root.textContent.trim(), 'comp(A)comp(B)C');
    log.clear();
    fixture.componentInstance.visible = false;
    fixture.detectChanges();
    expect(root.textContent.trim(), '');
    expect(log.where((l) => l.startsWith('destroy')), ['destroy Basic', 'destroy Basic']);
  });

  test('may create elements that are not DOM nodes', () {
    use(CustomRenderer.new);
    expect(() => TestBed.createComponent(PlainNgDef).detectChanges(), returnsNormally);
  });
}
