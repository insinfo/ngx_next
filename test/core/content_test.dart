// Port of angular/packages/core/test/acceptance/content_spec.ts.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/localize.dart' show clearTranslations, loadTranslations;
import 'package:ngx_next/src/platform/server/dom.dart' show SElement, SText;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'content_test.ngx.dart';

@Component(selector: 'in-div', template: '<div><ng-content></ng-content></div>')
class InDiv {}

@Component(selector: 'at-root', template: '<ng-content></ng-content>')
class AtRoot {}

@Component(selector: 're-project', template: '<in-div><ng-content></ng-content></in-div>', imports: [InDiv])
class ReProject {}

@Component(selector: 'before-after', template: '(<ng-content></ng-content>)')
class BeforeAfter {}

@Component(selector: 'instances', template: '''
<in-div>
  <before-after><b>A</b><ng-content></ng-content><p>1</p></before-after>
  <before-after><b>B</b><p>2</p></before-after>
</in-div>''', imports: [InDiv, BeforeAfter])
class Instances {}

@Component(selector: 'last-wins', template: '<b><ng-content></ng-content></b><i><ng-content></ng-content></i>')
class LastWins {}

@Component(
    selector: 'for-slots',
    template: '<b *ngFor="let item of [1, 2]; let i = index">({{i}}):<ng-content></ng-content></b>',
    imports: [NgFor])
class ForSlots {}

@Component(selector: 'in-view', template: '(<ng-template [ngIf]="show"><ng-content></ng-content></ng-template>)', imports: [NgIf])
class InView {
  @Input()
  bool show = true;
}

@Component(selector: 'in-view-container', template: '''
<ng-template [ngIf]="show"><ng-container><ng-content></ng-content></ng-container></ng-template>''', imports: [NgIf])
class InViewContainer {
  @Input()
  bool show = true;
}

@Component(selector: 're-in-view', template: '<in-view [show]="show"><ng-content></ng-content></in-view>', imports: [InView])
class ReInView {
  @Input()
  bool show = true;
}

@Component(
    selector: 'select-view',
    template: '<ng-content></ng-content>(<ng-template [ngIf]="show"><ng-content select="div"></ng-content></ng-template>)',
    imports: [NgIf])
class SelectView {
  @Input()
  bool show = true;
}

@Component(selector: 'template-only', template: '<ng-template><ng-content></ng-content></ng-template>')
class TemplateOnly {
  @ViewChild(TemplateRef, static: true)
  late TemplateRef<Object?> template;
}

@Component(template: '''
<s><in-div>content</in-div></s>
<s><at-root>before<div>content</div>after</at-root></s>
<s><re-project><b>Hello</b>World!</re-project></s>
<s><in-div><before-after><b>A</b>B</before-after></in-div></s>
<s><instances>*A*</instances></s><s><instances>*B*</instances></s>
<s><last-wins>content</last-wins></s>
<s><for-slots>content</for-slots></s>
<s><at-root><ng-container><ng-container>content</ng-container></ng-container></at-root></s>
<s><re-project><ng-container><ng-container>content</ng-container></ng-container></re-project></s>
''', imports: [InDiv, AtRoot, ReProject, BeforeAfter, Instances, LastWins, ForSlots])
class Basic {}

@Component(template: '''
<s><in-view [show]="show()"><b>A</b> text</in-view></s>
<s><in-view-container [show]="show()"><b>A</b></in-view-container></s>
<s><in-view [show]="show()"><ng-container><b>A</b></ng-container></in-view></s>
<s><re-in-view [show]="show()"><b>A</b></re-in-view></s>
<s><select-view [show]="show()"><div>A</div><b>B</b></select-view></s>
''', imports: [InView, InViewContainer, ReInView, SelectView])
class Toggled {
  final show = signal(true);
}

@Component(template: '''
<u #target></u><template-only #cmp>Some content</template-only>
<s><at-root><ng-container *ngFor="let item of items(); last as last"><before-after *ngIf="!last">{{ item }}</before-after></ng-container></at-root></s>
''', imports: [TemplateOnly, AtRoot, BeforeAfter, NgFor, NgIf])
class Containers {
  final items = signal([1, 2]);
  @ViewChild('target', read: ViewContainerRef)
  late ViewContainerRef target;
  @ViewChild('cmp')
  late TemplateOnly cmp;
}

@Component(selector: 'detached-cmp', template: '<ng-content></ng-content>')
class Detached {
  Detached() {
    inject<ChangeDetectorRef>(ChangeDetectorRef).detach();
  }
}

@Component(template: '<detached-cmp><p>hello</p></detached-cmp>', imports: [Detached])
class DetachedApp {}

// ----- selectors -----

@Component(
    selector: 'by-attribute',
    template: '1<ng-content select="span[title=toFirst]"></ng-content>2<ng-content select="span[title=toSecond]"></ng-content>')
class ByAttribute {}

@Component(
    selector: 'by-class',
    template: '1<ng-content select="span.toFirst"></ng-content>2<ng-content select="span.toSecond"></ng-content>')
class ByClass {}

@Component(
    selector: 'first-match',
    template: '1<ng-content select="span"></ng-content>2<ng-content select="span.toSecond"></ng-content>')
class FirstMatch {}

@Component(
    selector: 'rest-last', template: '1<ng-content select="span.toFirst"></ng-content>2<ng-content></ng-content>')
class RestLast {}

@Component(
    selector: 'rest-first', template: '1<ng-content></ng-content>2<ng-content select="span.toSecond"></ng-content>')
class RestFirst {}

@Component(
    selector: 'span-child',
    template: '<rest-span><ng-content></ng-content><span>in child</span></rest-span>',
    imports: [RestSpan])
class SpanChild {}

@Component(selector: 'rest-span', template: '<ng-content select="span"></ng-content>|<ng-content></ng-content>')
class RestSpan {}

@Component(
    selector: 'card-cmp',
    template: '<ng-content select="[card-title]"></ng-content>|<ng-content select="[card-content]"></ng-content>')
class Card {}

@Component(
    selector: 'card-with-title',
    template: '<card-cmp><b card-title>Title</b><ng-content card-content></ng-content></card-cmp>',
    imports: [Card])
class CardWithTitle {}

@Component(
    selector: 'card-project-as',
    template: '<card-cmp><b ngProjectAs="[card-title]">Title</b><ng-content ngProjectAs="[card-content]"></ng-content></card-cmp>',
    imports: [Card])
class CardProjectAs {}

@Component(selector: 'only-div', template: '<ng-content select="div"></ng-content>')
class OnlyDiv {}

@Component(selector: 'only-title', template: '<ng-content select="[title]"></ng-content>')
class OnlyTitle {}

@Directive(selector: '[color],[margin]')
class Decorator {
  @Input()
  String? color;
  @Input()
  int? margin;
}

@Component(template: '''
<s><by-attribute><span title="toFirst">a</span><span title="toSecond">b</span></by-attribute></s>
<s><by-class><span class="toFirst">a</span><span class="toSecond">b</span></by-class></s>
<s><by-class><span class="other toFirst">a</span><span class="noise toSecond">b</span></by-class></s>
<s><first-match><span class="toFirst">a</span><span class="toSecond">b</span></first-match></s>
<s><rest-last><span class="toFirst">a</span><span>b</span>c</rest-last></s>
<s><rest-first><span>a</span><span class="toSecond">b</span>c</rest-first></s>
<s><span-child><span>content</span></span-child></s>
<s><card-with-title>content</card-with-title></s>
<s><card-project-as>content</card-project-as></s>
<s><only-div><div ngProjectAs="span">no</div><div>yes</div></only-div></s>
<s><only-title><span [title]="'Some title'">yes</span><span>no</span></only-title></s>
<s><card-cmp><b [color]="'red'" [margin]="10" ngProjectAs="[card-title]">a</b><i xlink:href="x" style="color: blue" ngProjectAs="[card-content]">b</i></card-cmp></s>
<s><card-cmp><b ngProjectAs="[none],[card-title]">no</b></card-cmp></s>
''', imports: [ByAttribute, ByClass, FirstMatch, RestLast, RestFirst, SpanChild, CardWithTitle, CardProjectAs, OnlyDiv, OnlyTitle, Card, Decorator])
class Selectors {}

int created = 0;

@Directive(selector: 'div, [x], .x')
class Counted implements OnDestroy {
  Counted() {
    created++;
  }
  @override
  void ngOnDestroy() => created--;
}

@Component(selector: 'only-x', template: '<ng-content select="[x]"></ng-content>')
class OnlyX {}

@Component(selector: 'only-class', template: '<ng-content select=".x"></ng-content>')
class OnlyClass {}

@Component(selector: 'only-track', template: '<ng-content select="[ngTrackBy]"></ng-content>')
class OnlyTrack {}

@Component(selector: 'foo-slots', template: '''
<ng-content select="foo"></ng-content>|<ng-content select="[foo]"></ng-content>|<ng-content select=".foo"></ng-content>''')
class FooSlots {}

@Component(template: '''
<s><only-div><div x="true" *ngIf="show()">1</div></only-div></s>
<s><only-x><div x="true" *ngIf="show()">2</div></only-x></s>
<s><only-class><div class="x" *ngIf="show()">3</div></only-class></s>
<s><only-x><ng-container x="true">4</ng-container></only-x></s>
<s><only-class><ng-container class="x">5</ng-container></only-class></s>
<s><only-class><p *ngIf="true" class="{{ 'x' }}">no</p></only-class></s>
<s><only-class><p *ngIf="true" id="5" jjj="class" class="{{ 'x' }}" [title]="'x'">no</p></only-class></s>
<s><only-track><p *ngFor="let item of items; trackBy: idOf">{{ item }}</p></only-track></s>
<s><only-track><ng-template ngFor [ngForOf]="items" let-item ngTrackBy="idOf"><p>{{ item }}</p></ng-template></only-track></s>
<s><foo-slots><p *ngIf="show()" ngProjectAs=".foo">c</p><p *ngIf="show()" ngProjectAs="[foo]">b</p><p *ngIf="show()" ngProjectAs="foo">a</p></foo-slots></s>
''', imports: [OnlyDiv, OnlyX, OnlyClass, OnlyTrack, FooSlots, Counted, NgIf, NgFor])
class InlineTemplates {
  final show = signal(true);
  final items = ['one', 'two'];
  Object? idOf(int index, Object? item) => item;
}

// ----- fallback content -----

@Component(
    selector: 'slots-fallback',
    template: '<ng-content select="[one]">One</ng-content>|<ng-content>All</ng-content>|'
        '<ng-content select="[two]">Two</ng-content>|<ng-content select="[three]">Three</ng-content>')
class SlotsFallback {}

@Component(
    selector: 'span-fallback',
    template: '<ng-content>Wildcard</ng-content>|<ng-content select="span">Span</ng-content>')
class SpanFallback {}

@Component(selector: 'state-fallback', template: '<ng-content><button (click)="value.set(value() + 1)">{{ value() }}</button></ng-content>')
class StateFallback {
  final value = signal(0);
}

@Directive(selector: 'fallback-dir')
class FallbackDir extends Counted {
  final DirectiveFallback host = inject<DirectiveFallback>(DirectiveFallback);
}

@Component(selector: 'dir-fallback', template: '<ng-content><fallback-dir /></ng-content>', imports: [FallbackDir])
class DirectiveFallback {
  @ViewChild(FallbackDir)
  FallbackDir? fallback;
}

@Component(selector: 'inner-slots', template: '<ng-content select="[header]">Inner header</ng-content>|<ng-content select="[footer]">Inner footer</ng-content>')
class InnerSlots {}

@Component(selector: 'outer-slots', template: '''
<inner-slots><ng-content select="[outer-header]" header>Outer header</ng-content><ng-content select="[outer-footer]" footer>Outer footer</ng-content></inner-slots>''', imports: [InnerSlots])
class OuterSlots {}

@Component(selector: 'i18n-fallback', template: '<ng-content><span i18n="@@MY_ID">a <b>b</b> c</span></ng-content>')
class I18nFallback {}

@Component(template: '''
<s><slots-fallback><b one>1</b><b three>3</b></slots-fallback></s>
<s><slots-fallback>
  <!-- One -->
  <!-- Two -->
</slots-fallback></s>
<s><span-fallback><div ngProjectAs="span">as span</div></span-fallback></s>
<s><span-fallback>@if (show()) {<span>if</span>}</span-fallback></s>
<s><span-fallback><ng-container /></span-fallback></s>
<s><outer-slots><b outer-header>Header</b></outer-slots></s>
<s><span-fallback>Content</span-fallback><span-fallback /></s>
<s><i18n-fallback /></s>
<state-fallback />
@if (show()) {<dir-fallback />}
<dir-fallback>Hello</dir-fallback>
''', imports: [SlotsFallback, SpanFallback, OuterSlots, I18nFallback, StateFallback, DirectiveFallback])
class Fallbacks {
  final show = signal(false);
  @ViewChildren(DirectiveFallback)
  late QueryList<DirectiveFallback> withDirective;
}

@Component(selector: 'three-slots', template: '<ng-content>One</ng-content>|<ng-content>Two</ng-content>|<ng-content>Three</ng-content>')
class ThreeSlots {}

@Component(selector: 'late-fallback', template: '<ng-container #ref /><ng-template #t><ng-content>Fallback</ng-content></ng-template>')
class LateFallback {
  @ViewChild('t')
  late TemplateRef<Object?> template;
  @ViewChild('ref', read: ViewContainerRef)
  late ViewContainerRef container;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();
  String clean(String html) => html.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
  String innerHtml(Object element) {
    final html = clean(outerHtmlOf(element));
    return html.substring(html.indexOf('>') + 1, html.lastIndexOf('</'));
  }

  /// The content of the component in each `<s>`.
  List<String> contents(ComponentFixture<Object?> fixture) =>
      [for (final s in querySelectorAll(fixture.nativeElement, 's')) innerHtml((s as SElement).children.first)];
  List<String> texts(ComponentFixture<Object?> fixture) =>
      [for (final s in querySelectorAll(fixture.nativeElement, 's')) textContentOf(s).trim()];

  test('nodes are projected', () {
    expect(contents(create(BasicNgDef)), [
      '<div>content</div>',
      'before<div>content</div>after',
      '<in-div><div><b>Hello</b>World!</div></in-div>',
      '<div><before-after>(<b>A</b>B)</before-after></div>',
      for (final c in ['*A*', '*B*'])
        '<in-div><div><before-after>(<b>A</b>$c<p>1</p>)</before-after>'
            '<before-after>(<b>B</b><p>2</p>)</before-after></div></in-div>',
      '<b></b><i>content</i>',
      '<b>(0):</b><b>(1):content</b>',
      'content',
      '<in-div><div>content</div></in-div>',
    ]);
  });

  test('nodes are projected into embedded views', () {
    final fixture = create(ToggledNgDef);
    for (final show in [true, false, true]) {
      fixture.componentInstance.show.set(show);
      fixture.detectChanges();
      expect(contents(fixture), [
        show ? '(<b>A</b> text)' : '()',
        show ? '<b>A</b>' : '',
        show ? '(<b>A</b>)' : '()',
        show ? '<in-view>(<b>A</b>)</in-view>' : '<in-view>()</in-view>',
        show ? '<b>B</b>(<div>A</div>)' : '<b>B</b>()',
      ]);
    }
  });

  test('a template with a slot, and containers inside of projected ones', () {
    final fixture = create(ContainersNgDef);
    final c = fixture.componentInstance;
    expect(texts(fixture), ['(1)']);
    c.items.set([3, 4, 5]);
    c.target.createEmbeddedView(c.cmp.template, null);
    fixture.detectChanges();
    expect(clean(outerHtmlOf(fixture.nativeElement)), contains('<u></u>Some content<template-only></template-only>'));
    expect(texts(fixture), ['(3)(4)']);
    c.items.set([6]);
    fixture.detectChanges();
    expect(texts(fixture), ['']);
  });

  test('a detached component projects its content', () {
    expect(textContentOf(create(DetachedAppNgDef).nativeElement), 'hello');
  });

  test('slots select the nodes', () {
    expect(contents(create(SelectorsNgDef)), [
      '1<span title="toFirst">a</span>2<span title="toSecond">b</span>',
      '1<span class="toFirst">a</span>2<span class="toSecond">b</span>',
      '1<span class="other toFirst">a</span>2<span class="noise toSecond">b</span>',
      '1<span class="toFirst">a</span><span class="toSecond">b</span>2',
      '1<span class="toFirst">a</span>2<span>b</span>c',
      '1<span>a</span>c2<span class="toSecond">b</span>',
      '<rest-span><span>in child</span>|<span>content</span></rest-span>',
      '<card-cmp><b card-title="">Title</b>|content</card-cmp>',
      '<card-cmp><b ngprojectas="[card-title]">Title</b>|content</card-cmp>',
      '<div>yes</div>',
      '<span title="Some title">yes</span>',
      '<b ngprojectas="[card-title]">a</b>|<i xlink:href="x" style="color: blue" ngprojectas="[card-content]">b</i>',
      '|',
    ]);
  });

  test('slots select inline templates and containers', () {
    created = 0;
    final fixture = create(InlineTemplatesNgDef);
    expect(texts(fixture), ['1', '2', '3', '4', '5', '', '', '', 'onetwo', 'a|b|c']);
    expect(created, 5);
    fixture.componentInstance.show.set(false);
    fixture.detectChanges();
    expect(texts(fixture), ['', '', '', '4', '5', '', '', '', 'onetwo', '||']);
    expect(created, 2);
  });

  group('fallback content', () {
    tearDown(clearTranslations);

    test('of the slots without nodes', () {
      loadTranslations({'MY_ID': r'1 {$START_BOLD_TEXT}2{$CLOSE_BOLD_TEXT} 3'});
      created = 0;
      final fixture = create(FallbacksNgDef);
      final c = fixture.componentInstance;
      List<String> expected(String wildcard) => ['1|All|Two|3', 'One|All|Two|Three', 'Wildcard|as span', wildcard, '|Span', 'Header|Outer footer', 'Content|SpanWildcard|Span', '1 2 3'];
      expect(texts(fixture), expected('Wildcard|'));
      expect(created, 0);
      expect(c.withDirective.single.fallback, isNull);
      c.show.set(true);
      fixture.detectChanges();
      expect(texts(fixture), expected('Wildcard|if'));
      expect(created, 1);
      expect(c.withDirective.first.fallback!.host, same(c.withDirective.first));
      c.show.set(false);
      fixture.detectChanges();
      expect(texts(fixture), expected('Wildcard|'));
      expect(created, 0);

      final button = querySelector(fixture.nativeElement, 'button')!;
      expect(textContentOf(button), '0');
      dispatchEvent(button, 'click');
      fixture.detectChanges();
      expect(textContentOf(button), '1');
    });

    test('with projectableNodes', () {
      SElement node() => SElement('p')..appendChild(SText('x'));
      String render(List<List<Object>> nodes) {
        final host = SElement('div');
        final ref = createComponent(ThreeSlotsNgDef,
            hostElement: host,
            environmentInjector: TestBed.inject<EnvironmentInjector>(EnvironmentInjector),
            projectableNodes: nodes)
          ..changeDetectorRef.detectChanges();
        final text = host.textContent;
        ref.destroy();
        return text;
      }

      expect(render([[node()]]), 'x|Two|Three');
      expect(render([[node()], [], [node()]]), 'x|Two|x');
    });

    test('in a template', () {
      final fixture = create(LateFallbackNgDef);
      expect(textContentOf(fixture.nativeElement), '');
      final c = fixture.componentInstance;
      c.container.createEmbeddedView(c.template, null);
      fixture.detectChanges();
      expect(textContentOf(fixture.nativeElement), 'Fallback');
    });
  });
}
