// Content projected into an `<ng-content>` that is rendered after the
// content (inside `@if` / `ngIf`): the views of the projected templates and
// blocks, created while the slot was not rendered, are projected with their
// anchors (Angular's `applyProjectionRecursive` walks projected LContainers).
@TestOn('vm')
library;

import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'projection_test.ngx.dart';

@Component(selector: 'lazy-block', changeDetection: ChangeDetectionStrategy.eager, template: '<div class="body">@if (open) {<ng-content></ng-content>}</div>')
class LazyBlock {
  bool open = false;
}

@Component(
  selector: 'lazy-template',
  template: '<div class="body"><span><ng-template [ngIf]="open"><ng-content></ng-content></ng-template></span></div>',
  changeDetection: ChangeDetectionStrategy.eager,
  imports: [NgIf],
)
class LazyTemplate {
  bool open = false;
}

@Component(
  selector: 'lazy-user',
  template: '''
    <lazy-block #block><b *ngIf="show">a</b>@if (show) {<u>b</u>}<i>c</i></lazy-block>
    <lazy-template #tpl><b *ngIf="show">a</b>@if (show) {<u>b</u>}<i>c</i></lazy-template>
  ''',
  changeDetection: ChangeDetectionStrategy.eager,
  imports: [NgIf, LazyBlock, LazyTemplate],
)
class LazyUser {
  bool show = true;
  @ViewChild('block')
  LazyBlock? block;
  @ViewChild('tpl')
  LazyTemplate? tpl;
}

@Component(
  selector: 'not-span',
  changeDetection: ChangeDetectionStrategy.eager,
  template: 'a[<ng-content select=":not(span)"></ng-content>]b[<ng-content select="span"></ng-content>]',
)
class NotSpan {}

@Component(
  selector: 'not-span-user',
  template: '<not-span>text <span>span</span>{{ bound }}@if (show) {<i>1</i>2}<b>b</b></not-span>'
      '<not-span i18n>text <span>span</span>{{ bound }}{n, plural, other {icu}}<b>b</b></not-span>',
  changeDetection: ChangeDetectionStrategy.eager,
  imports: [NotSpan],
)
class NotSpanUser {
  String bound = 'bound';
  bool show = true;
  int n = 2;
}

void main() {
  String body(ComponentFixture<Object?> f, String host) => textContentOf(querySelector(f.nativeElement, '$host .body')!);

  test('text nodes, ICUs and blocks match selectors made of :not()', () {
    final f = TestBed.createComponent(NotSpanUserNgDef)..detectChanges();
    expect(textContentOf(f.nativeElement), 'a[text bound12b]b[span]a[text boundicub]b[span]');
  });

  test('projects the views of projected containers into a later rendered ng-content', () {
    final f = TestBed.createComponent(LazyUserNgDef)..detectChanges();
    expect(body(f, 'lazy-block'), '');
    final c = f.componentInstance;
    c.block!.open = true;
    c.tpl!.open = true;
    f.detectChanges();
    expect(body(f, 'lazy-block'), 'abc');
    expect(body(f, 'lazy-template'), 'abc');

    // Views created and removed once projected.
    c.show = false;
    f.detectChanges();
    expect(body(f, 'lazy-block'), 'c');
    expect(body(f, 'lazy-template'), 'c');
    c.show = true;
    f.detectChanges();
    expect(body(f, 'lazy-block'), 'abc');

    // Hidden and shown again.
    c.block!.open = false;
    f.detectChanges();
    expect(body(f, 'lazy-block'), '');
    c.block!.open = true;
    f.detectChanges();
    expect(body(f, 'lazy-block'), 'abc');
  });
}
