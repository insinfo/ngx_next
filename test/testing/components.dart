// Components of the TestBed / ComponentFixture / DeferBlockFixture specs
// (ported from angular/packages/core/test/test_bed_spec.ts,
// component_fixture_spec.ts and defer_fixture_spec.ts). Compiled by
// `dart run bin/ngx.dart build` into components.ngx.dart.
import 'dart:async';

import 'package:ngx_next/common.dart' show NgTemplateOutlet;
import 'package:ngx_next/core.dart';
import 'package:ngx_next/http.dart';

const nameToken = InjectionToken<String>('name');
const multiToken = InjectionToken<List<Object?>>('multiToken');
const singleToken = InjectionToken<String>('singleToken');

@Injectable()
class SimpleService implements OnDestroy {
  static int ngOnDestroyCalls = 0;
  int id = 1;

  @override
  void ngOnDestroy() => ngOnDestroyCalls++;
}

/// A replacement of [SimpleService] (`overrideProvider` tests).
class FakeSimpleService implements SimpleService {
  @override
  int id = 2;

  @override
  void ngOnDestroy() {}
}

// --- test_bed_spec.ts -------------------------------------------------------

@Component(selector: 'greeting-cmp', changeDetection: ChangeDetectionStrategy.eager, template: 'Hello {{ name }}')
class GreetingCmp {
  GreetingCmp(@Inject(nameToken) @Optional() String? name, @Optional() SimpleService? service)
      : name = name ?? 'nobody!';
  String name;
}

@Component(selector: 'hello-world', imports: [GreetingCmp], changeDetection: ChangeDetectionStrategy.eager, template: '<greeting-cmp></greeting-cmp>')
class HelloWorld {}

@Component(
  selector: 'cmp-with-providers',
  imports: [HelloWorld],
  template: '<hello-world></hello-world>',
  changeDetection: ChangeDetectionStrategy.eager,
  providers: [SimpleService, ValueProvider(nameToken, 'from Component')],
)
class CmpWithProviders {}

@Component(selector: 'simple-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '<b>simple</b>')
class SimpleCmp {}

@Directive(selector: '[hostBindingDir]', host: {'[id]': 'id'})
class HostBindingDir {
  String id = 'one';
}

@Component(
  selector: 'component-with-prop-bindings',
  imports: [HostBindingDir],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
    <div hostBindingDir [title]="title" [attr.aria-label]="label"></div>
    <p title="( {{ label }} - {{ title }} )" [attr.aria-label]="label" id="[ {{ label }} ] [ {{ title }} ]"></p>
  ''',
)
class ComponentWithPropBindings {
  String title = 'some title';
  String label = 'some label';
}

@Component(selector: 'my-test-comp[foo]', changeDetection: ChangeDetectionStrategy.eager, template: '')
class TagSelectorComp {}

@Component(selector: '[foo]', changeDetection: ChangeDetectionStrategy.eager, template: '')
class AttributeSelectorComp {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '')
class NoSelectorComp {}

@Component(selector: 'my-test-comp', changeDetection: ChangeDetectionStrategy.eager, template: '')
class PlainTagComp {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '{{ state() }}')
class Thing1 {
  final state = signal(1);
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '')
class MultiTokenComp {
  final List<Object?> values = inject<List<Object?>>(multiToken);
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '')
class ThrowsOnDestroyComp implements OnDestroy {
  @override
  void ngOnDestroy() => throw StateError('oh no');
}

@Injectable(providedIn: null)
class ThrowsOnDestroyService implements OnDestroy {
  @override
  void ngOnDestroy() => throw StateError('oh no');
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '')
class UsesThrowingService {
  UsesThrowingService(ThrowsOnDestroyService service);
}

@Component(template: '<span>Hello</span>', changeDetection: ChangeDetectionStrategy.eager, styles: ['span { color: hotpink; }'])
class StyledComp1 {}

@Component(template: '<div>Hello</div>', changeDetection: ChangeDetectionStrategy.eager, styles: ['div { color: red; }'])
class StyledComp2 {}

/// `should not trigger change detection for ComponentA while calling
/// TestBed.createComponent for ComponentB`.
@Component(selector: 'comp-a', changeDetection: ChangeDetectionStrategy.eager, template: '{{ log() }}')
class CountingComp {
  static int checks = 0;
  String log() {
    checks++;
    return '';
  }
}

@Component(selector: 'comp-b', changeDetection: ChangeDetectionStrategy.eager, template: 'B')
class OtherComp {}

// --- component_fixture_spec.ts ----------------------------------------------

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<span>Original {{ simpleBinding }}</span>')
class SimpleComp {
  String simpleBinding = 'Simple';
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: 'MyIf(@if (showMore()) {<span>More</span>})')
class MyIfComp {
  final showMore = signal(false);
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<span (click)="click()">{{ text }}</span>')
class AutoDetectComp {
  String text = '1';
  void click() => text += '1';
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<span (click)="click()">{{ text }}</span>')
class AsyncComp {
  String text = '1';
  void click() => Timer(Duration.zero, () => text += '1');
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<span (click)="click()">{{ text }}</span>')
class AsyncFutureComp {
  String text = '1';
  void click() => Future<void>.value().then((_) => text += '1');
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '')
class InitThrows implements OnInit {
  @override
  void ngOnInit() => throw StateError('init failed');
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '')
class Blank {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<button (click)="doThrow()">a</button>')
class Throwing {
  void doThrow() => throw StateError('thrown');
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '{{ thing }}')
class ChangesAfterViewChecked implements AfterViewChecked {
  int thing = 1;
  @override
  void ngAfterViewChecked() => ++thing;
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '{{ thing() }}')
class SignalThing {
  final thing = signal(1);
}

@Component(selector: 'deferred-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '<div>Deferred Component</div>')
class DeferredCmp {}

@Component(selector: 'second-deferred-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '<div class="more">More Deferred Component</div>')
class SecondDeferredComp {}

@Component(
  imports: [DeferredCmp, SecondDeferredComp],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''<div>
    @defer (on immediate) { <deferred-cmp /> }
    @defer (on idle) { <second-deferred-cmp /> }
  </div>''',
)
class TwoDeferBlocks {}

// --- defer_fixture_spec.ts ---------------------------------------------------

@Component(
  selector: 'defer-comp',
  imports: [SecondDeferredComp],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<div>@defer (on immediate) { <second-deferred-cmp /> }</div>',
)
class DeferImmediate {}

@Component(
  selector: 'defer-when',
  imports: [SecondDeferredComp],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<div>@defer (when shouldLoad) { <second-deferred-cmp /> }</div>',
)
class DeferWhen {
  bool shouldLoad = false;
}

@Component(
  selector: 'defer-unstable',
  imports: [SecondDeferredComp],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<div>@defer (on immediate) { <second-deferred-cmp /> }</div>',
)
class DeferUnstable {
  DeferUnstable() {
    // Adds a task and never removes it: the application stays unstable.
    inject<PendingTasks>(PendingTasks).add();
  }
}

@Component(
  selector: 'defer-local-refs',
  imports: [SecondDeferredComp],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<ng-template #template>Hello</ng-template><div>@defer (on immediate) { <second-deferred-cmp /> }</div>',
)
class DeferWithLocalRefs {}

@Component(
  selector: 'defer-placeholder',
  imports: [SecondDeferredComp],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<div>@defer (on immediate) { <second-deferred-cmp /> } '
      '@placeholder { <span class="ph">This is placeholder content</span> }</div>',
)
class DeferPlaceholder {}

@Component(
  selector: 'defer-loading',
  imports: [SecondDeferredComp],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<div>@defer (on immediate) { <second-deferred-cmp /> } '
      '@loading { <span class="loading">Loading...</span> } w</div>',
)
class DeferLoading {}

@Component(
  selector: 'defer-error',
  imports: [SecondDeferredComp],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<div>@defer (on immediate) { <second-deferred-cmp /> } '
      '@error { <span class="error">Flagrant Error!</span> }</div>',
)
class DeferError {}

@Component(
  selector: 'defer-timing',
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<div>@defer (on immediate) { Main content } @loading (after 1s) { Loading } '
      '@placeholder (minimum 2s) { Placeholder }</div>',
)
class DeferTiming {}

@Component(
  selector: 'deferred-with-defer',
  imports: [SecondDeferredComp],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<div>@defer (on immediate) { <second-deferred-cmp /> }</div>',
)
class DeferredWithDefer {}

@Component(
  selector: 'nested-defer',
  imports: [DeferredWithDefer],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<div>@defer (on immediate) { <deferred-with-defer /> }</div>',
)
class NestedDefer {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer {Hello}')
class DeferWithViewContainerRef {
  final ViewContainerRef viewContainerRef = inject<ViewContainerRef>(ViewContainerRef);
}

/// fakeAsync + `minimum` / `after` timing in playthrough mode.
@Component(
  selector: 'defer-timer',
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<p>@defer (on timer(100ms)) { done } @placeholder (minimum 50ms) { waiting } '
      '@loading (minimum 30ms) { loading }</p>',
)
class DeferTimer {}

// --- ngx-specific ------------------------------------------------------------

@Component(
  selector: 'event-cmp',
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<button id="b" (click)="clicks = clicks + 1">{{ clicks }}</button>
<input id="i" (keyup.enter)="entered = entered + 1" (input)="value = \$event.target!.value">
<div id="outer" (click)="outerClicks = outerClicks + 1"><span id="inner">x</span></div>
''',
)
class EventCmp {
  int clicks = 0;
  int entered = 0;
  int outerClicks = 0;
  String value = '';
}

@Component(
  selector: 'debug-cmp',
  imports: [GreetingCmp, HostBindingDir],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<ul class="list main" style="color: red; width: 10px">
  @for (item of items; track item) { <li [class.odd]="\$odd" title="{{ item }}">{{ item }}</li> }
</ul>
<greeting-cmp hostBindingDir></greeting-cmp>
''',
)
class DebugCmp {
  final items = <String>['a', 'b', 'c'];
}

@Component(selector: 'timer-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '{{ text }}')
class TimerCmp {
  String text = 'start';
  final ChangeDetectorRef _cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);

  void later(int ms) {
    Future<void>.delayed(Duration(milliseconds: ms), () {
      text = 'after $ms';
      _cdr.markForCheck();
    });
  }
}

/// Loads its text through [HttpClient] (interplay with `http_testing`).
@Component(selector: 'http-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '{{ user() }}')
class HttpCmp {
  final user = signal('loading');

  HttpCmp() {
    inject<HttpClient>(HttpClient)
        .get<Object?>('/api/user')
        .listen((body) => user.set((body as Map<String, Object?>)['name'] as String));
  }
}

/// `DebugElement.references`.
@Directive(selector: '[named]', exportAs: 'named')
class NamedDir {
  final name = input('');
}

@Component(
  selector: 'references-cmp',
  imports: [NamedDir, SimpleChildCmp, NgTemplateOutlet],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
    <p #plain #alice="named" named [name]="plain.hashCode != 0 ? 'Alice' : ''">x</p>
    <references-child #child />
    <ng-container #container named #bob="named">y</ng-container>
    <ng-template #template let-item><b #inner>{{ item }}</b></ng-template>
    <ng-container [ngTemplateOutlet]="template" [ngTemplateOutletContext]="context" />
    <i>none</i>
  ''',
)
class ReferencesCmp {
  final context = {r'$implicit': 1};
}

@Component(selector: 'references-child', changeDetection: ChangeDetectionStrategy.eager, template: 'child')
class SimpleChildCmp {}
