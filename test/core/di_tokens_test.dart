// Port of angular/packages/core/test/acceptance/di_spec.ts (the tokens of the
// host element, the providers seen by the pipes and directives of a node, the
// dependencies of factories, and cycles). `HostAttributeToken` covers the
// `@Attribute` cases; the circular NgModules are left out.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'di_tokens_test.ngx.dart';

// ----- the host element ----------------------------------------------------

@Directive(selector: '[attrs]')
class Attrs {
  String? _read(String name) => inject<String?>(HostAttributeToken(name), optional: true);

  @Input()
  Object? binding;
  @Output()
  final EventEmitter<void> output = EventEmitter<void>();
  late final Map<String, String?> values = {
    for (final n in ['attrs', 'exist', 'svg:exist', 'binding', 'output', 'title', 'class', 'style', 'missing'])
      n: _read(n)
  };
  Attrs() {
    values;
  }
}

@Component(template: '''
<div attrs exist="foo" svg:exist="bar" [binding]="1" (output)="noop()" title="title {{ value }}"
     class="hello there" style="margin: 1px; color: red;"></div>
<ng-template attrs="initial" exist="foo"></ng-template>
<ng-container attrs="initial" exist="foo"></ng-container>
''', imports: [Attrs])
class AttrsApp {
  final String value = 'value';
  void noop() {}
  @ViewChildren(Attrs)
  late QueryList<Attrs> all;
}

@Directive(selector: '[needsAttr]')
class NeedsAttr {
  final String value = inject<String>(const HostAttributeToken('some-attr'));
}

@Component(template: '<div needsAttr other="ignore"></div>', imports: [NeedsAttr])
class MissingAttr {}

@Directive(selector: '[tagName]')
class TagName {
  final String? value = inject<String?>(HOST_TAG_NAME, optional: true);
}

@Component(template: '''
<div tagName></div><span tagName></span><svg tagName></svg><custom-component tagName></custom-component>
<video tagName></video><ng-container tagName></ng-container><ng-template tagName></ng-template>
''', imports: [TagName], schemas: [customElementsSchema])
class TagNames {
  @ViewChildren(TagName)
  late QueryList<TagName> all;
}

@Directive(selector: '[needsTag]')
class NeedsTag {
  final String value = inject<String>(HOST_TAG_NAME);
}

@Component(template: '<ng-container needsTag></ng-container>', imports: [NeedsTag])
class TagOfContainer {}

@Component(template: '<ng-template needsTag></ng-template>', imports: [NeedsTag])
class TagOfTemplate {}

// ----- factories -----------------------------------------------------------

String processedA() {
  final a = inject<String?>('A', host: true, optional: true);
  return a == null ? 'No token A found' : '$a (processed)';
}

@Component(selector: 'factory-comp', template: '{{ token }}', viewProviders: [FactoryProvider('B', processedA)])
class FactoryComp {
  final String token = inject<String>('B');
}

@Component(
    template: '<factory-comp></factory-comp>',
    imports: [FactoryComp],
    viewProviders: [ValueProvider('A', 'A from Root')])
class FactoryRoot {}

@Component(selector: 'intermediate', template: '<factory-comp></factory-comp>', imports: [FactoryComp])
class Intermediate {}

@Component(
    template: '<intermediate></intermediate>',
    imports: [Intermediate],
    viewProviders: [ValueProvider('A', 'A from Root')])
class FarFactoryRoot {}

String japanese() {
  inject<String?>(LOCALE_ID, optional: true, skipSelf: true);
  return 'ja-JP';
}

@Component(template: '...', providers: [FactoryProvider(LOCALE_ID, japanese)])
class LocaleComp {
  final String locale = inject<String>(LOCALE_ID);
  final String outer = inject<String>(LOCALE_ID, skipSelf: true);
}

@Component(template: '...', providers: [ValueProvider('LOCALE_ID_DEP', 'component')])
class LocaleDepComp {
  final String locale = inject<String>(LOCALE_ID);
}

@Directive(selector: '[localeDir]', providers: [ValueProvider(LOCALE_ID, 'ja-JP')])
class LocaleDir {
  final String outer = inject<String>(LOCALE_ID, skipSelf: true);
}

@Component(template: '<p localeDir></p>', imports: [LocaleDir], providers: [ValueProvider(LOCALE_ID, 'en-GB')])
class LocaleDirApp {
  @ViewChild(LocaleDir)
  late LocaleDir dir;
}

// ----- pipes ---------------------------------------------------------------

class Transformer {
  String transform(Object? value) => '$value (transformed)';
}

@Pipe('somePipe')
class SomePipe implements PipeTransform {
  SomePipe(this._service);
  final Transformer _service;
  String transform(Object? value) => _service.transform(value);
}

@Component(template: '''
<div i18n>{count, select, =1 {One} other {Other value is: {{ count | somePipe }}}}</div>
<ng-template #source i18n> {{ count | somePipe }} <span>items</span> </ng-template>
<p><ng-container #target></ng-container></p>
''', imports: [SomePipe])
class I18nPipes {
  final String count = '2';
  @ViewChild('target', read: ViewContainerRef)
  late ViewContainerRef target;
  @ViewChild('source', read: TemplateRef)
  late TemplateRef<Object?> source;
}

// ----- providers of the same node ------------------------------------------

const InjectionToken<String> nodeToken = InjectionToken<String>('token');

@Pipe('token')
class TokenPipe implements PipeTransform {
  final String _token = inject<String>(nodeToken);
  String transform(String value) => value + _token;
}

@Directive(selector: '[tokenDir]')
class TokenDir {
  final String token = inject<String>(nodeToken);
}

@Component(selector: 'providing', template: '{{ value }}', providers: [ValueProvider(nodeToken, 'child')])
class Providing {
  @Input()
  Object? value;
}

@Component(selector: 'view-providing', template: '{{ value }}', viewProviders: [ValueProvider(nodeToken, 'child')])
class ViewProviding {
  @Input()
  Object? value;
}

@Component(
    template: '<providing tokenDir [value]="\'\' | token"></providing>',
    imports: [Providing, TokenPipe, TokenDir],
    providers: [ValueProvider(nodeToken, 'parent')])
class SameNode {
  @ViewChild(TokenDir)
  late TokenDir dir;
}

@Component(
    template: '<view-providing tokenDir [value]="\'\' | token"></view-providing>',
    imports: [ViewProviding, TokenPipe, TokenDir],
    viewProviders: [ValueProvider(nodeToken, 'parent')])
class SameNodeView {
  @ViewChild(TokenDir)
  late TokenDir dir;
}

@Component(template: '')
class InjectsViewRef {
  InjectsViewRef(ViewRef _);
}

// ----- cycles --------------------------------------------------------------

const InjectionToken<Object> cycleA = InjectionToken<Object>('A');
const InjectionToken<Object> cycleB = InjectionToken<Object>('B');

class ServiceA {
  final Object? b = inject<Object>(cycleB);
}

class ServiceB {
  final Object? a = inject<Object>(cycleA);
}

@Component(template: '...')
class CyclicComp {
  final Object? a = inject<Object>(cycleA);
}

@Component(template: '...')
class ReadsLater {
  final Injector injector = inject<Injector>(Injector);
}

@Component(template: '', providers: [
  ClassProvider(cycleA, ServiceA.new),
  ClassProvider(cycleB, ServiceB.new, multi: true),
  ClassProvider(cycleB, ServiceB.new, multi: true),
])
class CyclicProviders {
  final Object? a = inject<Object>(cycleA);
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();
  String text(ComponentFixture<Object?> fixture) => (fixture.nativeElement as SElement).textContent.trim();
  Matcher throwsMessage(String message) => throwsA(predicate((e) => '$e'.contains(message), 'contains $message'));

  group('HostAttributeToken', () {
    test('reads the static attributes of the node', () {
      final [element, template, container] = [
        for (final a in create(AttrsAppNgDef).componentInstance.all) a.values
      ];
      expect(element['exist'], 'foo');
      expect(element['class'], 'hello there');
      expect(element['style'], allOf(matches(r'margin:\s*1px'), matches(r'color:\s*red')));
      for (final values in [template, container]) {
        expect([values['attrs'], values['exist'], values['class']], ['initial', 'foo', null]);
      }
    });

    test('does not read namespaced, bound and missing ones', () {
      final fixture = create(AttrsAppNgDef);
      final values = fixture.componentInstance.all.first.values;
      expect([for (final n in ['svg:exist', 'binding', 'output', 'title', 'missing']) values[n]], everyElement(isNull));
      expect((querySelectorAll(fixture.nativeElement, 'div').single as SElement).getAttribute('title'), 'title value');
    });

    test('is required unless optional', () {
      expect(() => create(MissingAttrNgDef), throwsMessage('No provider for HostAttributeToken some-attr found'));
    });
  });

  test('HOST_TAG_NAME', () {
    expect([for (final t in create(TagNamesNgDef).componentInstance.all) t.value],
        ['div', 'span', 'svg', 'custom-component', 'video', null, null]);
    expect(
        () => create(TagOfContainerNgDef),
        throwsMessage("NG0204: HOST_TAG_NAME was used on an <ng-container> which doesn't have an underlying "
            'element in the DOM. This is invalid, and so the dependency should be marked as optional.'));
    expect(() => create(TagOfTemplateNgDef), throwsMessage('HOST_TAG_NAME was used on an <ng-template>'));
  });

  group('factories', () {
    test('inject up to the host of their component', () {
      expect(text(create(FactoryRootNgDef)), 'A from Root (processed)');
      expect(text(create(FarFactoryRootNgDef)), 'No token A found');
    });

    test('may inject their own token from the parents', () {
      final c = create(LocaleCompNgDef).componentInstance;
      expect([c.locale, c.outer], ['ja-JP', 'en-US']);
      expect(create(LocaleDirAppNgDef).componentInstance.dir.outer, 'en-GB');
    });

    test('of the environment do not see the providers of components', () {
      TestBed.configureTestingModule(providers: [
        FactoryProvider(LOCALE_ID, () => inject<String?>('LOCALE_ID_DEP', optional: true) ?? 'en-GB'),
      ]);
      expect(create(LocaleDepCompNgDef).componentInstance.locale, 'en-GB');
    });
  });

  test('pipes have dependencies in ICUs and i18n blocks', () {
    TestBed.configureTestingModule(providers: [const ClassProvider(Transformer, Transformer.new)]);
    final fixture = create(I18nPipesNgDef);
    expect(text(fixture), contains('Other value is: 2 (transformed)'));
    final c = fixture.componentInstance;
    c.target.createEmbeddedView(c.source, const <String, Object?>{});
    fixture.detectChanges();
    expect((querySelectorAll(fixture.nativeElement, 'p').single as SElement).textContent.trim(),
        '2 (transformed) items');
  });

  test('pipes and directives see the providers of the component on their node, not its view providers', () {
    final fixture = create(SameNodeNgDef);
    expect([text(fixture), fixture.componentInstance.dir.token], ['child', 'child']);
    final view = create(SameNodeViewNgDef);
    expect([text(view), view.componentInstance.dir.token], ['parent', 'parent']);
  });

  test('ViewRef cannot be injected', () {
    expect(() => create(InjectsViewRefNgDef), throwsMessage('NG0201: No provider found for `ViewRef`'));
  });

  group('cycles', () {
    const message = 'NG0200: Circular dependency detected for `InjectionToken A`. Source: DynamicTestModule. '
        'Path: InjectionToken A -> InjectionToken B -> InjectionToken A.';

    test('in the environment', () {
      TestBed.configureTestingModule(
          providers: [const ClassProvider(cycleA, ServiceA.new), const ClassProvider(cycleB, ServiceB.new)]);
      expect(() => create(CyclicCompNgDef), throwsMessage(message));
      final c = create(ReadsLaterNgDef).componentInstance;
      expect(() => c.injector.get<Object>(cycleA), throwsMessage(message));
    });

    test('in multi providers of the environment', () {
      TestBed.configureTestingModule(providers: [
        const ClassProvider(cycleA, ServiceA.new),
        const ClassProvider(cycleB, ServiceB.new, multi: true),
        const ClassProvider(cycleB, ServiceB.new, multi: true),
      ]);
      final c = create(ReadsLaterNgDef).componentInstance;
      expect(() => c.injector.get<Object>(cycleA), throwsMessage(message));
    });

    test('in the providers of a component', () {
      expect(() => create(CyclicProvidersNgDef),
          throwsMessage('NG0200: Circular dependency detected for `InjectionToken A`.'));
    });
  });
}
