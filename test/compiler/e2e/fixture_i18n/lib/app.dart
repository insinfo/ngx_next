import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/common/directives/ng_if.dart';
import 'package:ngx_next/src/common/pipes/case_conversion_pipes.dart';

/// Renders its template once (the `tplRef` directive of Angular's i18n spec).
@Directive(selector: '[tplRef]')
class TplRef {
  TplRef() {
    inject<ViewContainerRef>(ViewContainerRef).createEmbeddedView(inject<TemplateRef<Object?>>(TemplateRef), null);
  }
}

@Component(selector: 'child-cmp', template: '<p><ng-content></ng-content></p>')
class Child {}

@Component(
  selector: 'slots-cmp',
  template: '<header><ng-content select="b"></ng-content></header><main><ng-content></ng-content></main>',
)
class Slots {}

@Component(
  selector: 'plural-app',
  template: '''{count(), plural,
  =0 {no email}
  =one {one email}
  =few {a few emails}
  =other {lots of emails}
}''',
)
class PluralApp {
  final count = signal(0);
}

@Component(
  selector: 'app-root',
  imports: [NgIf, TplRef, Child, Slots, UpperCasePipe],
  template: '''
<section id="text"><div i18n>text</div></section>
<section id="interpolation"><div i18n>Hello {{ name() }}!</div></section>
<section id="pipes"><div i18n>{{ name() | uppercase }} - {{ missing()?.length }}</div></section>
<section id="elements"><div i18n>Hello <span>world</span> and <div>universe</div>!</div></section>
<section id="removing"><div i18n>Hello <b>my</b><span>world</span></div><div>!</div></section>
<section id="moving"><div i18n>Hi <span>world</span> and <div>universe</div>!</div></section>
<section id="directive"><div i18n>Content: <div *ngIf="visible()">before<span>middle</span>after</div>!</div></section>
<section id="multiple"><a i18n>trad {{ name() }}</a> hello <b i18n i18n-title title="start {{ count() }} middle {{ name() }} end"><span>trad</span><div></div><p></p></b></section>
<section id="container"><ng-container i18n>text</ng-container></section>
<section id="template"><ng-template i18n tplRef>Hello {{ name() }}</ng-template></section>
<section id="if"><div i18n>Content: @if (count() === 0) {before<span>zero</span>after} @else if (count() === 1) {before<div>one</div>after} @else {before<button>otherwise</button>after}!</div></section>
<section id="switch"><div i18n>Content: @switch (count()) {@case (0) {before<span>zero</span>after}@case (1) {before<div>one</div>after}@default {before<button>otherwise</button>after}}</div></section>
<section id="boundary"><div i18n>Content: @boundary {before<span>{{ check() }}</span>after} @error {before<b>failed</b>after}!</div></section>
<section id="for"><div i18n>Content: @for (item of items(); track item) {before<span>middle</span>after}@empty {before<div>empty</div>after}!</div></section>
<section id="defer"><div i18n>Content: @defer (when loaded()) {before<span>middle</span>after} @placeholder {before<div>placeholder</div>after}!</div></section>
<section id="icu-root">{count(), select, 10 {ten} 20 {twenty} other {other}}</section>
<section id="icu-multiple"><div i18n>{count(), plural,
  =0 {no <b>emails</b>!}
  =1 {one <i>email</i>}
  other {{{count()}} <span title="{{name()}}">emails</span>}
} - {name(), select,
  other {({{name()}})}
}</div></section>
<section id="icu-nested"><div i18n>{count(), plural,
  =0 {zero}
  other {{{count()}} {animal(), select,
    cat {cats}
    dog {dogs}
    other {animals}
  }!}
}</div></section>
<section id="icu-if"><div i18n><span *ngIf="visible()">{name(), select, other {({{name()}})}}</span></div></section>
<section id="attrs"><img i18n-title title="Hello" i18n-alt alt="a {{ name() }} b"></section>
<section id="projection"><child-cmp i18n>Hello <b>{{ name() }}</b>!</child-cmp></section>
<section id="slots"><slots-cmp i18n>Text <b>bold</b> <i>italic</i></slots-cmp></section>
<section id="icu-for"><ul i18n>@for (item of items(); track \$index) {<li>{item, plural, =1 {<b>one</b>} =2 {<i>two</i>}},</li>}</ul></section>
<section id="icu-no-other"><div i18n="@@idA">{count(), select, 1 {one (select)} 2 {two (select)}}</div> - <div i18n="@@idB">{count(), plural, =1 {one (plural)} =2 {two (plural)}}</div></section>
<section id="icu-attrs"><div i18n>{count(), plural, =1 {<a href="https://x.dev/" title="t {{ name() }}">link</a>} other {<span class="c" label="l" onclick="evil()">{{ name() }}</span>}}</div></section>
<section id="empty"><div i18n>Will be <b>empty</b></div></section>
''',
)
class App {
  final name = signal('Angular');
  final count = signal(0);
  final visible = signal(true);
  final loaded = signal(false);
  final items = signal(<int>[1, 2, 3]);
  final animal = signal('fish');
  final missing = signal<String?>(null);

  String check() {
    if (count() == 1) throw StateError('one');
    return 'ok';
  }
}
