import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';

import 'app.ngx.dart';
import 'lazy_panel.dart';

/// Whether the application renders as on the server (the client can render
/// different content to test mismatches).
const InjectionToken<bool> serverContent = InjectionToken<bool>('serverContent');

@Component(selector: 'child-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '<b class="child">child {{ name }}</b><ng-content></ng-content>')
class Child {
  @Input()
  String name = '';
}

@Component(
  selector: 'slots-cmp',
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<header><ng-content select="[head]"></ng-content></header>'
      '<main><ng-content></ng-content></main>'
      '<footer><ng-content select="[foot]">no foot</ng-content></footer>',
)
class Slots {}

@Component(selector: 'only-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '<p class="only"><ng-content select="[sel]"></ng-content></p>')
class Only {}

@Component(selector: 'skip-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '<span class="skip">skip {{ n }}</span>')
class Skip {
  @Input()
  int n = 0;
}

/// Uses an i18n block: rendered from scratch in the browser without
/// `withI18nSupport()` (see `fixture_i18n_hydration`).
@Component(selector: 'i18n-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '<p class="i18n" i18n>Hi {{ name }}!</p>')
class I18nCmp {
  String name = 'ngx';
}

@Component(selector: 'dyn-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '<em class="dyn">dyn</em>')
class Dyn {}

/// Creates a component in the view container of its element.
@Directive(selector: '[vcrHost]')
class VcrHost implements OnInit {
  final ViewContainerRef _vcr = inject<ViewContainerRef>(ViewContainerRef);

  @override
  void ngOnInit() => _vcr.createComponent(DynNgDef);
}

/// Renders its template when [show] is true (like `NgIf`).
@Directive(selector: '[xShow]')
class Show {
  final TemplateRef<Object?> _tpl = inject<TemplateRef<Object?>>(TemplateRef);
  final ViewContainerRef _vcr = inject<ViewContainerRef>(ViewContainerRef);
  bool _has = false;

  @Input()
  set xShow(bool show) {
    if (show && !_has) {
      _vcr.createEmbeddedView(_tpl, null);
      _has = true;
    } else if (!show && _has) {
      _vcr.clear();
      _has = false;
    }
  }
}

@Component(
  selector: 'app-root',
  imports: [Child, Slots, Only, Skip, I18nCmp, VcrHost, Show, NgTemplateOutlet],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<h1 id="title" [title]="name">Hello {{ name }}!</h1>
<p id="texts">{{ empty }}<ng-container>{{ a }}</ng-container>x<ng-container>y</ng-container>{{ b }}</p>
<ng-container><span id="in-container">c1</span><i>c2</i></ng-container><span id="after-container">after</span>
<div id="if">@if (flag()) {<span id="if-true">yes</span>} @else {<span id="if-false">no</span>}</div>
<ul id="for">@for (item of items(); track item) {<li>{{ item }}</li>} @empty {<li>none</li>}</ul>
<div id="switch">@switch (mode()) { @case ('a') {<b>A</b>} @case ('b') {<b>B</b>} @default {<b>D</b>} }</div>
<child-cmp id="child" [name]="name"><i id="projected">proj</i></child-cmp>
<slots-cmp id="slots"><span head id="head">H</span><span id="body">B</span>@if (flag()) {<u id="proj-if">u</u>}<i>not projected?</i></slots-cmp>
<only-cmp id="only"><b sel id="sel">sel</b><i id="dropped">dropped</i></only-cmp>
<ng-template #tpl><s id="tpl">tpl</s></ng-template>
<div id="outlet"><ng-container *ngTemplateOutlet="tpl"></ng-container></div>
<div id="show"><p *xShow="flag()" id="shown">shown</p></div>
<skip-cmp ngSkipHydration [n]="3"></skip-cmp>
<i18n-cmp></i18n-cmp>
<div id="vcr" vcrHost></div>
<button id="btn" (click)="clicks = clicks + 1">clicks {{ clicks }}</button>
<section id="nested">@for (row of rows; track row) {<div class="row">@for (c of row; track c) {<span>{{ c }}</span>}</div>}</section>
''',
)
class App {
  App() {
    if (!inject<bool>(serverContent)) {
      flag.set(false);
      items.set(['x']);
      mode.set('b');
    }
  }

  String name = 'ngx';
  String empty = '';
  String a = 'A';
  String b = 'B';
  final flag = signal(true);
  final items = signal(<String>['one', 'two', 'three']);
  final mode = signal('a');
  int clicks = 0;
  final rows = [
    ['1', '2'],
    ['3', '4'],
    ['5'],
  ];
}

@Component(
  selector: 'defer-root',
  imports: [LazyPanel],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<div id="incr">@defer (hydrate on interaction) {<p id="incr-main" (click)="hits = hits + 1">main {{ hits }}</p>} @placeholder {<i>ph</i>}</div>
<div id="incr-when">@defer (hydrate when ready()) {<p id="when-main">when</p>} @placeholder {<i>ph</i>}</div>
<div id="incr-never">@defer (hydrate never) {<p id="never-main">never</p>}</div>
<div id="regular">@defer (on idle) {<p>loaded</p>} @placeholder {<i id="regular-ph">ph</i>}</div>
<div id="incr-lazy">@defer (hydrate on interaction) {<lazy-panel id="lazy-main" [n]="hits"></lazy-panel>} @placeholder {<i>ph</i>}</div>
''',
)
class DeferRoot {
  int hits = 0;
  final ready = signal(false);
}

@Component(
  selector: 'boundary-root',
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<div id="bnd-ok">@boundary {<p id="bnd-main">main {{ check() }}</p>} @error (let e) {<p id="bnd-late">late {{ e }}</p>}</div>
<div id="bnd-fail">@boundary {<p>{{ fail() }}</p>} @error (let e) {<p id="bnd-fallback">fallback {{ e }}</p>}</div>
<p id="bnd-after">after</p>
''',
)
class BoundaryRoot {
  final broken = signal(false);

  String check() {
    if (broken()) throw StateError('broken');
    return 'ok';
  }

  String fail() => throw StateError('always');
}
