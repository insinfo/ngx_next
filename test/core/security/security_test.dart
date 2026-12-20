// Port of angular/packages/core/test/acceptance/security_spec.ts.
//
// The sanitizers themselves are tested by test/core/sanitization.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'security_test.ngx.dart';

const iframeUrl = 'https://angular.io/assets/images/logos/angular/angular.png';
const url = 'http://server/asset';
const unsafeUrl = 'javascript:custom-data';
const unsafeHtml = '<script>evil</script><p>safe</p>';
const sanitizedHtml = '<p>safe</p>';

@Component(template: '<div><span *ngIf="value"></span><div></div></div>', imports: [NgIf])
class XssInComment {
  static String xss = '';
  final String value = xss;
}

// ----- static attributes of an <iframe> ------------------------------------

@Component(template: '''
<iframe src="https://angular.io/assets/images/logos/angular/angular.png" sandbox="" allow="" allowFullscreen=""
    referrerPolicy="no-referrer" csp="" fetchPriority="" credentialless=""></iframe>
<iframe srcdoc="Hi!" SANDBOX="" ALLOW="" ALLOWFULLSCREEN="" REFERRERPOLICY="" CSP="" FETCHPRIORITY=""
    CREDENTIALLESS=""></iframe>
<iframe *ngIf="visible" src="https://angular.io" sandbox=""></iframe>
<iframe src="https://angular.io" sandbox srcdoc="Hi!"></iframe>
<iframe src="https://angular.io" i18n-sandbox sandbox=""></iframe>
''', imports: [NgIf])
class StaticAttributes {
  final bool visible = true;
}

// ----- bound attributes of an <iframe> -------------------------------------

@Component(template: '<iframe src="https://angular.io" [sandbox]="\'\'"></iframe>')
class BoundSandbox {}

@Component(template: '<iframe srcdoc="Hi" [allow]="\'\'"></iframe>')
class BoundAllow {}

@Component(template: '<iframe src="https://angular.io" [allowFullscreen]="\'\'"></iframe>')
class BoundAllowFullscreen {}

@Component(template: '<section><iframe src="https://angular.io" [referrerPolicy]="\'no-referrer\'"></iframe></section>')
class BoundReferrerPolicy {}

@Component(template: '<iframe src="https://angular.io" [attr.csp]="\'\'"></iframe>')
class BoundCsp {}

@Component(template: '<iframe src="https://angular.io" [attr.fetchPriority]="null"></iframe>')
class BoundNull {}

@Component(template: '<iframe srcdoc="Hi" [attr.CREDENTIALLESS]="\'\'"></iframe>')
class BoundUpperCase {}

@Component(template: '<iframe src="https://angular.io" i18n-sandbox sandbox="allow-forms {{ extra }}"></iframe>')
class BoundTranslation {
  final String extra = 'allow-scripts allow-same-origin';
}

@Component(template: '<section i18n><iframe src="https://angular.io" [sandbox]="\'\'"></iframe></section>')
class BoundInTranslation {}

@Component(template: '<iframe i18n src="https://angular.io" [sandbox]="\'\'"></iframe>')
class BoundOnTranslated {}

@Directive(selector: '[dir]', host: {'[attr.SANDBOX]': "''"})
class BindsSandbox {}

@Component(template: '<IFRAME dir src="https://angular.io"></IFRAME>', imports: [BindsSandbox])
class BoundByDirective {}

@Component(template: '''
<ng-container #container></ng-container>
<ng-template #template><iframe src="https://angular.io" [sandbox]="''"></iframe></ng-template>
''')
class BoundInTemplate {
  @ViewChild('container', read: ViewContainerRef, static: true)
  late ViewContainerRef container;
  @ViewChild('template', static: true)
  late TemplateRef<Object?> template;
}

@Component(template: '<iframe sandbox="allow-forms" [src]="src()"></iframe><iframe sandbox="" [srcdoc]="doc()"></iframe>')
class ChangingSource {
  final DomSanitizer sanitizer = inject<DomSanitizer>(DomSanitizer);
  late final WritableSignal<Object> src = signal(sanitizer.bypassSecurityTrustResourceUrl(iframeUrl));
  late final WritableSignal<Object> doc = signal(sanitizer.bypassSecurityTrustHtml('<b>1</b>'));
}

// ----- static attributes set by directives ---------------------------------

@Directive(selector: '[both]', host: {'src': 'https://angular.io/assets/images/logos/angular/angular.png', 'sandbox': ''})
class SetsBoth {}

@Directive(selector: '[setSrc]', host: {'src': 'https://angular.io/assets/images/logos/angular/angular.png'})
class SetsSrc {}

@Directive(selector: '[setSandbox]', host: {'sandbox': ''})
class SetsSandbox {}

@Directive(selector: '[sandboxWithSrc]', hostDirectives: [SetsSrc], host: {'sandbox': ''})
class SandboxWithSrc {}

@Directive(selector: '[srcWithSandbox]', hostDirectives: [SetsSandbox], host: {'src': 'https://angular.io/assets/images/logos/angular/angular.png'})
class SrcWithSandbox {}

@Component(template: '''
<iframe both></iframe>
<iframe sandbox setSrc></iframe>
<iframe setSrc sandbox></iframe>
<iframe src="https://angular.io/assets/images/logos/angular/angular.png" setSandbox></iframe>
<iframe setSandbox src="https://angular.io/assets/images/logos/angular/angular.png"></iframe>
<iframe setSrc setSandbox></iframe>
<iframe sandboxWithSrc></iframe>
<iframe srcWithSandbox></iframe>
<img both>
''', imports: [SetsBoth, SetsSrc, SetsSandbox, SandboxWithSrc, SrcWithSandbox])
class StaticByDirectives {}

// ----- SVG and innerHTML ---------------------------------------------------

@Component(template: '<svg><animate [attr.attributeName]="attr"></animate></svg>')
class BoundAttributeName {
  final String attr = 'href';
}

@Directive(selector: '[dir]', host: {'[attr.attributeName]': "'href'"})
class BindsAttributeName {}

@Component(template: '<svg><animate dir></animate></svg>', imports: [BindsAttributeName])
class AttributeNameByDirective {}

@Component(template: '<div [innerHTML]="html"></div>')
class InnerHtml {
  final String html = '<div action="abc"></div><a href="https://attacker.example" target="_blank" rel="opener">Blank</a>'
      '<a href="https://attacker.example" target="evil_win">Named</a>';
}

@Component(template: '''
<svg>
  <a id="href" [attr.href]="url"></a>
  <a id="xlink" [attr.xlink:href]="url"></a>
  <a id="static" href="javascript:alert(1)"></a>
  <a id="static-xlink" xlink:href="javascript:alert(2)"></a>
</svg>
''')
class SvgLinks {
  final String url = 'javascript:alert(1)';
}

@Component(template: '<svg><script src="https://bad.com/script.js"></script></svg>')
class SvgScript {}

@Component(template: '''
<xhtml:div xmlns:xhtml="http://www.w3.org/1999/xhtml"><script [textContent]="evil"></script><span>safe</span></xhtml:div>
<foo:div xmlns:foo="urn:example"><script [textContent]="evil"></script><span>custom safe</span></foo:div>
''')
class NamespacedScripts {
  final String evil = 'evil';
}

// ----- host bindings -------------------------------------------------------

@Component(selector: 'dynamic-host', template: '')
class DynamicHost {}

@Component(selector: ':not(iframe)', template: '')
class NotIframeHost {}

@Component(selector: 'iframe', template: '')
class IframeHost {}

/// The value bound by the carrier directives.
String carried = '';

@Directive(selector: '[carrier]', host: {'[attr.data]': 'val'})
class DataCarrier {
  final String val = carried;
}

@Directive(selector: '[carrier]', host: {'[attr.href]': 'val'})
class HrefCarrier {
  final String val = carried;
}

@Directive(selector: '[carrier]', host: {'[attr.xlink:href]': 'val'})
class XlinkCarrier {
  final String val = carried;
}

@Directive(selector: '[carrier]', host: {'[attr.srcdoc]': 'val'})
class SrcdocCarrier {
  @Input()
  String val = carried;
}

@Directive(selector: '[carrier]', host: {'[attr.src]': 'val'})
class SrcCarrier {
  @Input()
  String val = carried;
}

@Directive(selector: '[carrier]', host: {'[attr.action]': 'val'})
class ActionCarrier {
  final String val = carried;
}

@Directive(selector: '[carrier]', host: {'[attr.sandbox]': 'val'})
class SandboxCarrier {
  final String val = carried;
}

@Directive(selector: '[carrier]', host: {'[attr.attributeName]': 'val'})
class AttributeNameCarrier {
  final String val = carried;
}

@Directive(selector: 'safe-srcdoc-host', host: {'[attr.srcdoc]': 'srcdoc'})
class SafeSrcdocHost {
  final String srcdoc = unsafeHtml;
}

@Directive(selector: '[srcdocHostCarrier]', hostDirectives: [SafeSrcdocHost])
class SrcdocHostCarrier {}

@Directive(selector: '[derivedSrcdoc]')
class DerivedSrcdoc extends SafeSrcdocHost {}

@Component(
    template: '<iframe srcdocHostCarrier></iframe><iframe derivedSrcdoc></iframe>',
    imports: [SrcdocHostCarrier, DerivedSrcdoc])
class SrcdocApp {}

@Component(template: '')
class VcrHost {
  final ViewContainerRef vcr = inject<ViewContainerRef>(ViewContainerRef);
}

// ----- component hosts -----------------------------------------------------

@Component(selector: 'script', template: '')
class ScriptHost {}

void main() {
  registerTestBedHooks(setUp, tearDown);

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();
  List<SElement> all(ComponentFixture<Object?> fixture, String selector) =>
      [for (final e in querySelectorAll(fixture.nativeElement, selector)) e as SElement];
  Matcher throwsMessage(String message) => throwsA(predicate((e) => '$e'.contains(message), 'contains $message'));

  group('comment node text escaping', () {
    for (final value in ['>', '-->', '--!>', '<!-- -->']) {
      test(value, () {
        XssInComment.xss = '$value<script>"evil"</script>';
        expect(outerHtmlOf(create(XssInCommentNgDef).nativeElement), isNot(contains('--><script')));
      });
    }
  });

  group('<iframe>', () {
    test('security-sensitive static attributes', () {
      final fixture = create(StaticAttributesNgDef);
      final iframes = all(fixture, 'iframe');
      expect(iframes, hasLength(5));
      expect([iframes[0].getAttribute('src'), iframes[0].getAttribute('referrerpolicy')], [iframeUrl, 'no-referrer']);
      for (final i in iframes) {
        expect(i.getAttribute('sandbox'), '');
      }
    });

    <String, (ComponentDef<Object?>, String)>{
      'sandbox': (BoundSandboxNgDef, 'sandbox'),
      'allow': (BoundAllowNgDef, 'allow'),
      'allowFullscreen': (BoundAllowFullscreenNgDef, 'allowFullscreen'),
      'referrerPolicy': (BoundReferrerPolicyNgDef, 'referrerPolicy'),
      'attr.csp': (BoundCspNgDef, 'csp'),
      'attr.fetchPriority bound to null': (BoundNullNgDef, 'fetchPriority'),
      'attr.CREDENTIALLESS': (BoundUpperCaseNgDef, 'CREDENTIALLESS'),
      'a translated attribute': (BoundTranslationNgDef, 'sandbox'),
      'an attribute in a translated element': (BoundInTranslationNgDef, 'sandbox'),
      'an attribute of a translated iframe': (BoundOnTranslatedNgDef, 'sandbox'),
      'a host binding': (BoundByDirectiveNgDef, 'SANDBOX'),
    }.forEach((name, c) {
      test('rejects a binding of $name', () {
        final fixture = TestBed.createComponent(c.$1);
        expect(fixture.detectChanges, throwsMessage('NG0910: Angular has detected that the `${c.$2}` was applied'));
        expect(all(fixture, 'iframe'), isEmpty);
      });
    });

    test('rejects a binding of a view created later', () {
      final fixture = create(BoundInTemplateNgDef);
      final c = fixture.componentInstance;
      expect(() {
        c.container.createEmbeddedView(c.template, const <String, Object?>{});
        fixture.detectChanges();
      }, throwsMessage('NG0910'));
      expect(all(fixture, 'iframe'), isEmpty);
    });

    test('src and srcdoc can change after the sandbox is set', () {
      final fixture = create(ChangingSourceNgDef);
      final c = fixture.componentInstance;
      c.src.set(c.sanitizer.bypassSecurityTrustResourceUrl('https://angular.io/about'));
      c.doc.set(c.sanitizer.bypassSecurityTrustHtml('<b>2</b>'));
      fixture.detectChanges();
      final iframes = all(fixture, 'iframe');
      expect([iframes[0].getAttribute('src'), iframes[1].getAttribute('srcdoc')], ['https://angular.io/about', '<b>2</b>']);
    });

    test('static attributes of directives, in any order', () {
      final fixture = create(StaticByDirectivesNgDef);
      final elements = all(fixture, 'iframe, img');
      expect(elements, hasLength(9));
      for (final e in elements) {
        expect([e.getAttribute('src'), e.getAttribute('sandbox')], [iframeUrl, '']);
      }
    });
  });

  test('attributeName of an SVG animation cannot be bound', () {
    const message = 'NG0910: Angular has detected that the `attributeName` was applied as a binding to the <animate>';
    expect(() => create(BoundAttributeNameNgDef), throwsMessage(message));
    expect(() => create(AttributeNameByDirectiveNgDef), throwsMessage(message));
  });

  test('innerHTML drops risky attributes and protects from reverse tabnabbing', () {
    final fixture = create(InnerHtmlNgDef);
    expect(outerHtmlOf(fixture.nativeElement), isNot(contains('action')));
    final html = outerHtmlOf(fixture.nativeElement);
    expect(html, contains('<a href="https://attacker.example" target="_blank">Blank</a>'));
    expect(html, contains(RegExp('<a (?=[^>]*target="evil_win")(?=[^>]*rel="noopener")[^>]*>Named</a>')));
  });

  group('host bindings are sanitized for the host element', () {
    void check(DirectiveDef<Object?> carrier, String tag, String attribute, String value, Object expected,
        {String? namespace, ComponentDef<Object?>? component}) {
      carried = value;
      final renderer = TestBed.inject<Renderer>(Renderer);
      final host = renderer.createElement(tag, namespace) as SElement;
      void attach() {
        final ref = createComponent<Object?>(component ?? DynamicHostNgDef,
            hostElement: host,
            environmentInjector: TestBed.inject<EnvironmentInjector>(EnvironmentInjector),
            directives: [carrier]);
        ref.changeDetectorRef.detectChanges();
      }

      if (expected is Matcher) {
        expect(attach, expected);
      } else {
        attach();
        expect(host.getAttribute(attribute), expected, reason: '<$tag $attribute>');
      }
    }

    final resourceUrlError = throwsMessage('NG0904: unsafe value used in a resource URL context');

    test('attributes that are not a sink of the element', () {
      check(DataCarrierNgDef, 'div', 'data', url, url);
      check(DataCarrierNgDef, 'div', 'data', unsafeUrl, unsafeUrl);
      check(HrefCarrierNgDef, 'rect', 'href', unsafeUrl, unsafeUrl, namespace: 'svg');
      check(SrcdocCarrierNgDef, 'div', 'srcdoc', unsafeHtml, unsafeHtml);
      check(ActionCarrierNgDef, 'div', 'action', url, url);
      check(ActionCarrierNgDef, 'div', 'action', unsafeUrl, unsafeUrl);
    });

    test('URLs', () {
      check(HrefCarrierNgDef, 'a', 'href', unsafeUrl, 'unsafe:$unsafeUrl', namespace: 'svg');
      check(XlinkCarrierNgDef, 'a', 'xlink:href', unsafeUrl, 'unsafe:$unsafeUrl', namespace: 'svg');
      check(HrefCarrierNgDef, 'mi', 'href', unsafeUrl, 'unsafe:$unsafeUrl', namespace: 'math');
      check(HrefCarrierNgDef, 'base', 'href', unsafeUrl, 'unsafe:$unsafeUrl', namespace: 'math');
      check(ActionCarrierNgDef, 'form', 'action', url, url);
      check(ActionCarrierNgDef, 'form', 'action', unsafeUrl, 'unsafe:$unsafeUrl');
    });

    test('resource URLs', () {
      check(DataCarrierNgDef, 'object', 'data', url, resourceUrlError);
      check(DataCarrierNgDef, 'object', 'data', unsafeUrl, resourceUrlError);
      check(SrcCarrierNgDef, 'iframe', 'src', url, resourceUrlError);
    });

    test('attributes that cannot be bound', () {
      check(SandboxCarrierNgDef, 'iframe', 'sandbox', '', throwsMessage('NG0910: Angular has detected that the `sandbox`'));
      check(AttributeNameCarrierNgDef, 'animate', 'attributeName', 'href',
          throwsMessage('NG0910: Angular has detected that the `attributeName` was applied as a binding to the <animate>'),
          namespace: 'svg');
    });

    test('HTML, whatever the selector of the component', () {
      check(SrcdocCarrierNgDef, 'iframe', 'srcdoc', unsafeHtml, sanitizedHtml, component: NotIframeHostNgDef);
    });

    test('of the directives of a component created in a container', () {
      final fixture = TestBed.createComponent(VcrHostNgDef);
      final vcr = fixture.componentInstance.vcr;
      final ref = vcr.createComponent(IframeHostNgDef, directives: [
        DirectiveWithBindings(SrcdocCarrierNgDef, [inputBinding('val', () => unsafeHtml)])
      ]);
      fixture.detectChanges();
      expect((ref.location.nativeElement as SElement).getAttribute('srcdoc'), sanitizedHtml);
      vcr.createComponent(IframeHostNgDef, directives: [
        DirectiveWithBindings(SrcCarrierNgDef, [inputBinding('val', () => url)])
      ]);
      expect(fixture.detectChanges, resourceUrlError);
    });

    test('of host directives and superclasses', () {
      expect([for (final i in all(create(SrcdocAppNgDef), 'iframe')) i.getAttribute('srcdoc')],
          [sanitizedHtml, sanitizedHtml]);
    });
  });

  group('a <script> cannot host a component', () {
    final rejected = throwsMessage('NG0905: "<script>" tag is not allowed as a component host element');

    test('by the selector of the component', () {
      expect(
          () => createComponent(ScriptHostNgDef,
              environmentInjector: TestBed.inject<EnvironmentInjector>(EnvironmentInjector)),
          rejected);
    });

    test('by the host element', () {
      final environmentInjector = TestBed.inject<EnvironmentInjector>(EnvironmentInjector);
      for (final host in [
        SElement('script'),
        SElement('script', 'svg'),
        SElement('x:script', 'http://www.w3.org/2000/svg')
      ]) {
        expect(() => createComponent(DynamicHostNgDef, environmentInjector: environmentInjector, hostElement: host),
            rejected);
      }
    });
  });

  test('<script> elements of templates are removed', () {
    expect(all(create(SvgScriptNgDef), 'script'), isEmpty);
    final fixture = create(NamespacedScriptsNgDef);
    expect(all(fixture, 'script'), isEmpty);
    expect([for (final s in all(fixture, 'span')) s.textContent], ['safe', 'custom safe']);
  });

  test('links of SVG: bindings are sanitized, static attributes are not', () {
    final fixture = create(SvgLinksNgDef);
    String? attr(String id, String name) => all(fixture, 'a').firstWhere((e) => e.getAttribute('id') == id).getAttribute(name);
    expect(attr('href', 'href'), 'unsafe:javascript:alert(1)');
    expect(attr('xlink', 'xlink:href'), 'unsafe:javascript:alert(1)');
    expect(attr('static', 'href'), 'javascript:alert(1)');
    expect(attr('static-xlink', 'xlink:href'), 'javascript:alert(2)');
  });
}
