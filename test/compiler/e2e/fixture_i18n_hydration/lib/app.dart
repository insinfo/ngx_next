// Components of the i18n hydration scenarios (the `i18n` group of
// platform-server/test/full_app_hydration_spec.ts).
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';

import 'app.ngx.dart';

@Component(selector: 'app-root', changeDetection: ChangeDetectionStrategy.eager, template: '<div i18n>Hi!</div>')
class Simple {}

@Component(selector: 'app-root', imports: [NgIf], changeDetection: ChangeDetectionStrategy.eager, template: '<main><div *ngIf="true" i18n>Hi!</div></main>')
class InEmbeddedView {}

@Component(selector: 'app-root', changeDetection: ChangeDetectionStrategy.eager, template: '<ng-container i18n>Hi!</ng-container>')
class OnContainer {}

@Component(selector: 'app-root', imports: [NgIf], changeDetection: ChangeDetectionStrategy.eager, template: '<ng-container *ngIf="true" i18n>Hi!</ng-container>')
class OnStructuralContainer {}

@Component(selector: 'app-root', changeDetection: ChangeDetectionStrategy.eager, template: '<div i18n>Some <strong>strong</strong> content</div>')
class DroppedPlaceholder {}

@Component(
    selector: 'app-content',
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<ng-content select="span"></ng-content><ng-content select="div"></ng-content>')
class SpanThenDiv {}

@Component(
    selector: 'app-root',
    imports: [SpanThenDiv],
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<div i18n><app-content><div>one</div><span>two</span></app-content></div>')
class ProjectedContent {}

@Component(selector: 'app-content', changeDetection: ChangeDetectionStrategy.eager, template: "@if (shown) {<ng-content />}Content outside of 'if'.")
class NeverProjects {
  final shown = false;
}

@Component(
    selector: 'app-root',
    imports: [NeverProjects],
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<app-content><div i18n>Hello!</div><ng-container i18n>Hello again!</ng-container>'
        '<p i18n>{count, plural, other {Hello {{ count }}}}</p></app-content>')
class NotProjected {
  int count = 0;
}

@Component(
    selector: 'app-content',
    changeDetection: ChangeDetectionStrategy.eager,
    template: 'Start <ng-content select="div" /> Middle <ng-content select="span" /> End')
class Interleaves {}

@Component(
    selector: 'app-root',
    imports: [Interleaves],
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<app-content i18n><span>Span</span> Middle Start Middle End <div>Div</div></app-content>')
class Interleaved {}

@Component(
    selector: 'app-content',
    changeDetection: ChangeDetectionStrategy.eager,
    template: 'Start <ng-content select=":not(span)" /> Middle <ng-content select="span" /> End')
class AllButSpan {}

@Component(
    selector: 'app-root',
    imports: [AllButSpan],
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<app-content i18n> Inner Start <span>Span</span> '
        '{count, plural, other {Hello <span>World</span>!}} Inner End </app-content>')
class Disjoint {
  int count = 0;
}

@Component(selector: 'app-content-outer', imports: [AllButSpan], changeDetection: ChangeDetectionStrategy.eager, template: '<app-content><ng-content /></app-content>')
class Outer {}

@Component(
    selector: 'app-root',
    imports: [Outer],
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<app-content-outer i18n> Outer Start <span>Span</span> '
        '{count, plural, other {Hello <span>World</span>!}} Outer End </app-content-outer>')
class NestedProjection {
  int count = 0;
}

@Component(selector: 'app-content', changeDetection: ChangeDetectionStrategy.eager, template: '<span i18n>Start <ng-content /> End</span>')
class HostsProjected {}

@Component(
    selector: 'app-root', imports: [HostsProjected], changeDetection: ChangeDetectionStrategy.eager, template: '<div><app-content>Middle</app-content></div>')
class HostingProjected {}

@Component(selector: 'app-content', changeDetection: ChangeDetectionStrategy.eager, template: '<ng-content />')
class ProjectsAll {}

@Component(
    selector: 'app-root',
    imports: [ProjectsAll],
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<app-content i18n> Start <span>Middle</span> End </app-content>')
class MultipleElements {}

@Component(selector: 'app-content', changeDetection: ChangeDetectionStrategy.eager, template: 'Start <ng-content select="span" /> End')
class OnlySpan {}

@Component(
    selector: 'app-root',
    imports: [OnlySpan],
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<app-content i18n> Middle Start <span>Middle</span> '
        '{count, plural, other {Dropped {{ count }}}} Middle End </app-content>')
class DisconnectedByProjection {
  int count = 0;
}

@Component(selector: 'dynamic-cmp', changeDetection: ChangeDetectionStrategy.eager, template: 'DynamicComponent content')
class Dynamic {}

@Component(selector: 'app-root', changeDetection: ChangeDetectionStrategy.eager, template: '<div i18n><div #target>one</div><span>two</span></div>')
class ContainerAnchor implements AfterViewInit {
  @ViewChild('target', read: ViewContainerRef)
  ViewContainerRef? vcr;

  @override
  void ngAfterViewInit() => vcr!.createComponent(DynamicNgDef).changeDetectorRef.detectChanges();
}

@Component(selector: 'app-root', changeDetection: ChangeDetectionStrategy.eager, template: '<div i18n><div>one</div><span>two</span></div>')
class Reordered {}

@Component(selector: 'app-root', changeDetection: ChangeDetectionStrategy.eager, template: '<div i18n>Some {count, plural, other {normal}} content</div>')
class AdditionalElements {
  int count = 0;
}

@Component(selector: 'app-root', changeDetection: ChangeDetectionStrategy.eager, template: '<div i18n>Hello <strong>World</strong>!</div>')
class RemovedElements {}

@Component(
    selector: 'app-root',
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<div i18n>{isServer, select, true {This is a <b>SERVER-ONLY</b> content} '
        'false {This is a CLIENT-ONLY content}}</div>')
class DifferentCase {
  final String isServer = '${isPlatformServer(inject<String>(PLATFORM_ID))}';
}

@Component(
    selector: 'app-root',
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<div i18n>{{ first }} {first, plural, =1 {item} other {items}}, '
        '{{ second }} {second, plural, =1 {item} other {items}}</div>')
class SimpleIcus {
  int first = 0;
  int second = 1;
}

@Component(
    selector: 'nested-cmp',
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<div i18n>{first, select, 1 {one-{second, select, 1 {one} 2 {two}}} '
        '2 {two-<b>{second, select, 1 {one} 2 {two}}</b>!}}</div>')
class NestedIcuCmp {
  @Input()
  Object? first;
  @Input()
  Object? second;
}

@Component(
    selector: 'app-root',
    imports: [NestedIcuCmp],
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<nested-cmp first="1" second="1" /><nested-cmp first="1" second="2" />'
        '<nested-cmp first="2" second="1" /><nested-cmp first="2" second="2" /><nested-cmp first="2" second="3" />')
class NestedIcus {}

@Component(
    selector: 'count-cmp',
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<div i18n>{count, plural, =1 {one item} other {{{ count }} items}}</div>')
class CountCmp {
  @Input()
  int count = 0;
}

@Component(
    selector: 'app-root',
    imports: [CountCmp],
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<count-cmp [count]="21" /><count-cmp [count]="19" /><count-cmp [count]="1" />')
class SharedData {}

@Component(
    selector: 'app-root',
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<ng-container i18n> Container #1 </ng-container><ng-container i18n> Container #2 </ng-container>')
class Containers {}

@Component(
    selector: 'app-root',
    imports: [NgFor],
    changeDetection: ChangeDetectionStrategy.eager,
    template: '<ol i18n><li *ngFor="let item of items">{{ item }}</li></ol>')
class WithNgFor {
  final items = [1, 2, 3];
}

@Component(
    selector: 'app-root', changeDetection: ChangeDetectionStrategy.eager, template: '<ol i18n>@for (item of items; track \$index) {<li>{{ item }}</li>}</ol>')
class WithFor {
  final items = [1, 2, 3];
}

@Component(selector: 'app-root', imports: [ProjectsAll], changeDetection: ChangeDetectionStrategy.eager, template: '<app-content i18n ngSkipHydration> Some <strong>strong</strong> '
    '{count, plural, other {items}} </app-content><p i18n>after</p>')
class SkippedWithI18n {
  int count = 2;
}

/// ICUs at the root of embedded views and of a component, next to each other,
/// with attributes, empty cases and empty interpolations.
@Component(
  selector: 'app-root',
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<ng-container i18n>{n, plural, =0 {} =1 {<b title="t{{ n }}">one</b>} other {{{ n }} <i>many</i>}}'
      '{kind, select, a {A{{ empty }}} other {Z}}</ng-container>'
      '<ul>@for (row of rows; track row) {<ng-container i18n>{row, plural, =1 {<li>first</li>} other {<li>row {{ row }}</li>}}'
      '</ng-container>}</ul>'
      '<p i18n>{{ empty }}<em>x{{ empty }}</em>{{ empty }}</p>',
)
class Live {
  int n = 1;
  String kind = 'a';
  String empty = '';
  List<int> rows = [1, 2, 3];
}
