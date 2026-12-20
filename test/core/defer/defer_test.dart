// Port of angular/packages/core/test/acceptance/defer_spec.ts with compiled
// components. The schedulers and the listeners of the browser have their own
// tests (schedulers_test.dart, platform_triggers_browser_test.dart).
//
// The loading state of a block belongs to the template declaring it, as in
// Angular: each test has its components.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';
import 'package:ngx_next/src/core/defer/defer.dart' show DEFER_BLOCK_DEPENDENCY_INTERCEPTOR, DeferBlockDependencyInterceptor, DependencyResolverFn;
import 'package:ngx_next/src/core/defer/triggers.dart' show ForwardingDeferTriggers;
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'defer_test.ngx.dart';

@Component(selector: 'lazy-cmp', changeDetection: ChangeDetectionStrategy.eager, template: 'Hi!')
class LazyCmp {}

@Component(selector: 'nested-cmp', changeDetection: ChangeDetectionStrategy.eager, template: 'Rendering {{ block }} block.')
class NestedCmp {
  @Input()
  String block = '';
}

@Component(selector: 'on-push-cmp', template: '{{ foo }}', changeDetection: ChangeDetectionStrategy.onPush)
class OnPushCmp {
  String foo = 'bar';
}

/// The conditions of the blocks of the components below.
abstract class Conditions {
  bool visible = false, prefetch = false, inViewport = false;
}

// ----- states -----

@Component(template: '''
@defer (when visible) { <lazy-cmp /> } @loading { Loading... } @placeholder { Placeholder! } @error { Failed }
''', changeDetection: ChangeDetectionStrategy.eager, imports: [LazyCmp])
class AllStates extends Conditions {}

@Component(template: '<p>Outside</p>@defer (when visible) { <lazy-cmp /> }', changeDetection: ChangeDetectionStrategy.eager, imports: [LazyCmp])
class OnlyMain extends Conditions {}

@Pipe('same')
class SamePipe {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  Object? transform(Object? value) => value;
}

@Component(
    template: '@defer (when visible | same; prefetch when visible | same) { Hello }', changeDetection: ChangeDetectionStrategy.eager, imports: [SamePipe])
class WithPipe extends Conditions {}

final List<String> log = [];

@Directive(selector: '[dirA]')
class DirA {
  DirA(@Attribute('mode') String? mode) {
    log.add('A.$mode');
  }
}

@Directive(selector: '[dirB]')
class DirB {
  DirB(@Attribute('mode') String? mode) {
    log.add('B.$mode');
  }
}

@Component(template: '''
@defer (when visible) { <div mode="defer" dirA dirB></div> }
<div mode="eager" dirA dirB></div>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [DirB, DirA])
class DependencyOrder extends Conditions {}

@Component(
    template: '@defer (on immediate) { <on-push-cmp /> }',
    imports: [OnPushCmp],
    changeDetection: ChangeDetectionStrategy.onPush)
class OnPushHost {}

@Component(
    template: '@defer (when visible) { <on-push-cmp /> } @placeholder { <lazy-cmp /> }',
    imports: [OnPushCmp, LazyCmp],
    changeDetection: ChangeDetectionStrategy.onPush)
class OnPushBlocks extends Conditions {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  void show() {
    visible = true;
    cdr.detectChanges();
  }
}

@Component(template: '''
@defer (on immediate) { <nested-cmp block="primary" /> } @placeholder { Placeholder } @loading { Loading }
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NestedCmp])
class Immediate {}

@Component(template: '''
@defer (when visible) { <nested-cmp [block]="'primary'" />
} @loading { <nested-cmp [block]="'loading'" />
} @placeholder { <nested-cmp [block]="'placeholder'" />
} @error { <nested-cmp [block]="'error'" /> }
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NestedCmp])
class ComponentsInBlocks extends Conditions {
  @ViewChildren(NestedCmp)
  late QueryList<NestedCmp> cmps;
}

@Component(template: '''
@defer (when visible) { <nested-cmp [block]="'primary'" />
} @loading { Loading } @placeholder { Placeholder } @error { <nested-cmp [block]="'error'" /> }
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NestedCmp])
class FailingWithError extends Conditions {
  @ViewChildren(NestedCmp)
  late QueryList<NestedCmp> cmps;
}

@Component(template: '@defer (when visible) { <lazy-cmp /> } @loading { Loading } @placeholder { Placeholder }', changeDetection: ChangeDetectionStrategy.eager, imports: [LazyCmp])
class FailingWithoutError extends Conditions {}

@Component(selector: 'cmp-with-error', changeDetection: ChangeDetectionStrategy.eager, template: 'CmpWithError')
class CmpWithError {
  CmpWithError() {
    throw StateError('CmpWithError produced an error');
  }
}

@Component(template: '''
@defer (when visible) { <cmp-with-error /> } @loading { Loading } @error { Error } @placeholder { Placeholder }
''', changeDetection: ChangeDetectionStrategy.eager, imports: [CmpWithError])
class WithThrowingComponent extends Conditions {}

// ----- timing: `t` is the trigger, `p` the prefetch one -----

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
@defer (when visible; prefetch when prefetch) { Main } @loading (after 100ms; minimum 150ms) { Loading
} @placeholder (minimum 100ms) { Placeholder } @error { Error }
''')
class MinimumAndAfter extends Conditions {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (when visible) { Main } @placeholder (minimum 100ms) { Placeholder }')
class PlaceholderMinimum1 extends Conditions {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (when visible) { Main } @placeholder (minimum 100ms) { Placeholder }')
class PlaceholderMinimum2 extends Conditions {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (when visible; prefetch when prefetch) { Main } @placeholder (minimum 100ms) { Placeholder }')
class PlaceholderPrefetched extends Conditions {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (when visible) { Main } @loading (minimum 100ms) { Loading }')
class LoadingMinimum extends Conditions {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (when visible) { Main } @loading (after 100ms; minimum 150ms) { Loading }')
class LoadingAfterMinimum extends Conditions {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (when visible; prefetch when prefetch) { Main } @loading (minimum 100ms) { Loading }')
class LoadingPrefetched extends Conditions {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (on timer(200ms); prefetch on timer(100ms)) { Main } @placeholder { Placeholder }')
class TimerAndPrefetch extends Conditions {}

// ----- projection and nesting -----

@Component(selector: 'cmp-a', changeDetection: ChangeDetectionStrategy.eager, template: 'CmpA')
class CmpA {}

@Component(selector: 'projecting-cmp', template: '''
@defer (when visible) { <nested-cmp block="primary" /><ng-content /> } @placeholder { Placeholder! }
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NestedCmp])
class Projecting {
  @Input()
  bool visible = false;
}

@Component(template: '''
<projecting-cmp [visible]="visible">Projected content.<b>Including tags</b><cmp-a />
@defer (when inViewport) { <lazy-cmp /> } @placeholder { Projected placeholder. }</projecting-cmp>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Projecting, CmpA, LazyCmp])
class ProjectedBlocks extends Conditions {}

@Component(template: '''
@defer (when visible) { <cmp-a />@defer (when inViewport) { <lazy-cmp /> } @placeholder { Nested placeholder. }
} @placeholder { Placeholder }
''', changeDetection: ChangeDetectionStrategy.eager, imports: [CmpA, LazyCmp])
class NestedBlocks extends Conditions {}

@Component(template: '@defer (on immediate) { <cmp-a />@defer (on immediate) { <cmp-a /> } }', changeDetection: ChangeDetectionStrategy.eager, imports: [CmpA])
class SameDependency {}

// ----- prefetch -----

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (when visible; prefetch when prefetch) { Main } @error { Failed } @placeholder { Placeholder }')
class Prefetched extends Conditions {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (when visible; prefetch when prefetch) { Main } @error { Failed } @placeholder { Placeholder }')
class PrefetchFailing extends Conditions {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (when visible; prefetch when visible) { Main } @placeholder { Placeholder }')
class PrefetchedTogether extends Conditions {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (when visible; prefetch on immediate) { Main } @placeholder { Placeholder }')
class PrefetchImmediate extends Conditions {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (when visible; prefetch on idle) { Main } @placeholder { Placeholder }')
class PrefetchIdle extends Conditions {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
@for (item of items; track item) { @defer (when visible; prefetch on idle(3000)) { [{{ item }}] } @placeholder { ({{ item }}) } }
''')
class PrefetchIdleTimeout extends Conditions {
  List<String> items = ['a', 'b', 'c'];
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
@for (item of items; track item) { @defer (on idle; prefetch on idle) { [{{ item }}] } @placeholder { ({{ item }}) } }
''')
class IdleInLoop {
  List<String> items = ['a', 'b', 'c'];
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
@for (item of items; track item) { @defer (on idle) { [{{ item }}] } @placeholder { ({{ item }}) } }
@for (item of items; track item) { @defer (on idle(200)) { [{{ item }}] } @placeholder { ({{ item }}) } }
''')
class MixedIdle {
  List<String> items = ['a', 'b'];
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
@defer (on idle; prefetch on idle) { Primary @defer (on idle) { nested } @placeholder { nested placeholder }
} @placeholder { Root placeholder }
''')
class NestedIdle {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (when visible; on idle; prefetch on idle) { Hello }')
class IdleCleared extends Conditions {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (on idle) { Main } @error { Failed }')
class IdleCancelled {}

@Component(template: '@defer (on idle) { <cmp-a /> } @if (showB()) { @defer (on idle) { <lazy-cmp /> } }', changeDetection: ChangeDetectionStrategy.eager, imports: [CmpA, LazyCmp])
class IdleWhileIdle {
  final WritableSignal<bool> showB = signal(false);
}

// ----- trigger resolution -----

@Component(selector: 'button-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '<button></button>')
class ButtonCmp {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (on interaction(t)) { Main } @placeholder { Placeholder } <div><p><button #t></button></p></div>')
class TriggerOutside {}

@Component(template: '@defer (on interaction(t)) { Main } @placeholder { Placeholder } <div><button-cmp #t /></div>', changeDetection: ChangeDetectionStrategy.eager, imports: [ButtonCmp])
class TriggerComponentOutside {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '<button #t><div>@defer (on interaction(t)) { Main } @placeholder { Placeholder }</div></button>')
class TriggerOnParent {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
@if (cond) { <button #t></button> @if (cond) { @if (cond) { @defer (on interaction(t)) { Main } @placeholder { Placeholder } } } }
''')
class TriggerInParentView {
  bool cond = true;
}

@Component(template: '''
@if (cond) { <button-cmp #t /> @if (cond) { @if (cond) { @defer (on interaction(t)) { Main } @placeholder { Placeholder } } } }
''', changeDetection: ChangeDetectionStrategy.eager, imports: [ButtonCmp])
class TriggerComponentInParentView {
  bool cond = true;
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (on interaction(t)) { Main } @placeholder { Placeholder <div><p><button #t></button></p></div> }')
class TriggerInPlaceholder {}

@Component(template: '@defer (on interaction(t)) { Main } @placeholder { Placeholder <div><button-cmp #t /></div> }', changeDetection: ChangeDetectionStrategy.eager, imports: [ButtonCmp])
class TriggerComponentInPlaceholder {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (on interaction) { Main } @placeholder { <button>Placeholder</button> }')
class ImplicitTrigger {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (on interaction(t)) { Main } @placeholder { Placeholder } <div #t><p><button></button></p></div>')
class TriggerChild {}

// ----- listeners of the triggers: every DOM trigger goes the same way -----

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
@if (renderBlock()) { @defer (on interaction(t)) { A } @defer (on hover(t)) { B } @defer (on viewport(t)) { C } }
<button #t></button>
''')
class BlockInView {
  final WritableSignal<bool> renderBlock = signal(true);
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
@if (renderBlock()) { @defer (on interaction(t)) { A } @defer (on hover(t)) { B } @defer (on viewport(t)) { C }
<button #t></button> }
''')
class TriggerInView {
  final WritableSignal<bool> renderBlock = signal(true);
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
@defer (on interaction(t)) { A1 } @placeholder { P1 } @defer (on interaction(t)) { A2 } @placeholder { P2 }
@defer (on hover(t)) { B1 } @placeholder { P3 } @defer (on viewport(t)) { C1 } @placeholder { P4 }
<button #t></button>
''')
class SameTrigger {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
@defer (when never; prefetch on interaction(t)) { A } <button #t></button>
@defer (when never; prefetch on hover(t)) { B } @defer (when never; prefetch on viewport(t)) { C }
@defer (when never; prefetch on interaction) { D } @placeholder { <i></i> }
''')
class PrefetchOnDom {
  bool never = false;
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@for (item of items; track item) { @defer (on viewport) {d{{ item }} } @placeholder {<button>p{{ item }} </button>} }')
class ViewportLoop {
  List<int> items = [1, 2, 3, 4];
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (on interaction(t)) { Main } @placeholder { <div>placeholder</div> } <button #t></button>')
class AttachedInteraction {}

// ----- timers -----

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
@for (item of items; track item) { @defer (on timer(500ms)) { [{{ item }}] } @placeholder { ({{ item }}) } }
''')
class TimerLoop {
  List<String> items = ['a', 'b', 'c', 'd'];
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
@defer (on timer(100ms)) { primary[top] @defer (on timer(100ms)) { primary[nested] } @placeholder { placeholder[nested] }
} @placeholder { placeholder[top] }
''')
class NestedTimers {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '@defer (when visible; on timer(200ms); prefetch on timer(100ms)) { Hello }')
class TimersCleared extends Conditions {}

// ----- DI -----

const InjectionToken<String> tokenA = InjectionToken<String>('A');
const InjectionToken<String> tokenB = InjectionToken<String>('B');

@Component(selector: 'parent-cmp', template: '<ng-content />', changeDetection: ChangeDetectionStrategy.eager, providers: [ValueProvider(tokenA, 'A.Parent')])
class ParentCmp {}

@Component(selector: 'child-cmp', changeDetection: ChangeDetectionStrategy.eager, template: 'A: {{ a }} | B: {{ b }}')
class ChildCmp {
  final String? a = inject<String?>(tokenA, optional: true);
  final String? b = inject<String?>(tokenB, optional: true);
}

@Component(
    template: '<parent-cmp>@defer (when true) {<child-cmp />}</parent-cmp>',
    imports: [ParentCmp, ChildCmp],
    changeDetection: ChangeDetectionStrategy.eager,
    providers: [ValueProvider(tokenB, 'B.Root')])
class TokensOfParents {}

@Component(template: '@defer (on immediate) {<child-cmp />}', changeDetection: ChangeDetectionStrategy.eager, imports: [ChildCmp])
class Dialog {}

@Component(template: '<div #container></div>', changeDetection: ChangeDetectionStrategy.eager, providers: [ValueProvider(tokenA, 'A.Root')])
class OpensDialog {
  final Injector injector = inject<Injector>(Injector);
  final EnvironmentInjector environmentInjector = inject<EnvironmentInjector>(EnvironmentInjector);
  final ApplicationRef app = inject<ApplicationRef>(ApplicationRef);
  @ViewChild('container', read: ElementRef)
  late ElementRef<Object> container;

  void open() {
    final ref = createComponent(DialogNgDef,
        hostElement: container.nativeElement, elementInjector: injector, environmentInjector: environmentInjector);
    app.attachView(ref.hostView);
    ref.changeDetectorRef.detectChanges();
  }
}

@Component(selector: 'route-name', changeDetection: ChangeDetectionStrategy.eager, template: 'child:{{ route.snapshot.data["name"] }}')
class RouteName {
  final ActivatedRoute route = inject<ActivatedRoute>(ActivatedRoute);
}

@Component(selector: 'deferred-route', template: '@defer (on immediate) {<route-name />}<router-outlet />', changeDetection: ChangeDetectionStrategy.eager, imports: [RouteName, RouterOutlet])
class DeferredRoute {}

@Component(template: '<router-outlet />', changeDetection: ChangeDetectionStrategy.eager, imports: [RouterOutlet])
class RouterApp {}

// ----- helpers -----

/// Loads dependencies in [time], or fails with [error].
class Loads implements DeferBlockDependencyInterceptor {
  int count = 0;
  int time = 0;
  Object? error;

  @override
  DependencyResolverFn? intercept(DependencyResolverFn? dependencyFn) => () {
        count++;
        final error = this.error;
        return [
          Future<Object?>.delayed(Duration(milliseconds: time), () => error == null ? null : throw error),
          ...?dependencyFn?.call(),
        ];
      };

  @override
  void setInterceptor(DependencyResolverFn? Function(DependencyResolverFn?) interceptorFn) {}
}

class RecordingIdle implements IdleService {
  final Map<int, void Function([IdleDeadline?])> pending = {};
  final Map<int, int?> timeouts = {};
  int requested = 0, cancelled = 0;

  @override
  int requestOnIdle(void Function([IdleDeadline? deadline]) callback, {int? timeout}) {
    expect(timeouts.values, isNot(contains(timeout)), reason: 'one request for each timeout');
    final id = ++requested;
    pending[id] = callback;
    timeouts[id] = timeout;
    return id;
  }

  @override
  void cancelOnIdle(int id) {
    cancelled++;
    pending.remove(id);
    timeouts.remove(id);
  }

  void run([bool Function(int? timeout)? where]) {
    final ids = [for (final id in pending.keys) if (where == null || where(timeouts[id])) id];
    for (final id in ids) {
      timeouts.remove(id);
      pending.remove(id)!();
    }
  }
}

/// Counts the listeners of the triggers, and replaces the viewport.
class CountingTriggers extends ForwardingDeferTriggers {
  CountingTriggers() : super(DeferTriggers.platform());

  final Map<String, int> active = {'interaction': 0, 'hover': 0, 'viewport': 0};
  final List<(Object, void Function())> _viewport = [];

  void Function() _count(String name, void Function() remove) {
    active[name] = active[name]! + 1;
    return () {
      active[name] = active[name]! - 1;
      remove();
    };
  }

  @override
  void Function() onInteraction(Object element, void Function() callback, Renderer renderer) =>
      _count('interaction', super.onInteraction(element, callback, renderer));
  @override
  void Function() onHover(Object element, void Function() callback, Renderer renderer) =>
      _count('hover', super.onHover(element, callback, renderer));
  @override
  void Function() onViewport(Object element, void Function() callback, Map<String, Object?>? options) {
    final entry = (element, callback);
    _viewport.add(entry);
    return _count('viewport', () => _viewport.remove(entry));
  }

  void enterViewport(Object element) {
    for (final (e, callback) in List.of(_viewport)) {
      if (identical(e, element)) callback();
    }
  }
}

class RecordingErrors extends ErrorHandler {
  final List<String> errors = [];
  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors.add('$error');
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  late Loads loads;
  late RecordingErrors errors;
  setUp(() {
    loads = Loads();
    errors = RecordingErrors();
    TestBed.configureTestingModule(providers: [
      const ValueProvider(PLATFORM_ID, 'browser'),
      ValueProvider(DEFER_BLOCK_DEPENDENCY_INTERCEPTOR, loads),
    ]);
  });
  void recordErrors() =>
      TestBed.configureTestingModule(rethrowApplicationErrors: false, providers: [ValueProvider(ErrorHandler, errors)]);

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();
  String text(ComponentFixture<Object?> fixture) =>
      (fixture.nativeElement as SElement).textContent.replaceAll(RegExp(r'\s+'), ' ').trim();
  String html(ComponentFixture<Object?> fixture) => outerHtmlOf(fixture.nativeElement);
  Object find(ComponentFixture<Object?> fixture, String selector) =>
      querySelectorAll(fixture.nativeElement, selector).first;

  Future<void> loaded(ComponentFixture<Object?> fixture) async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    fixture.detectChanges();
  }

  void show(ComponentFixture<Conditions> fixture) {
    fixture.componentInstance.visible = true;
    fixture.detectChanges();
  }

  group('states', () {
    test('placeholder, loading and loaded', () async {
      final fixture = create(AllStatesNgDef);
      expect(text(fixture), 'Placeholder!');
      show(fixture);
      expect(text(fixture), 'Loading...');
      await loaded(fixture);
      expect(html(fixture), contains('<lazy-cmp>Hi!</lazy-cmp>'));
    });

    test('only the main block', () async {
      final fixture = create(OnlyMainNgDef);
      show(fixture);
      expect(text(fixture), 'Outside');
      await loaded(fixture);
      expect(html(fixture), contains('<lazy-cmp>Hi!</lazy-cmp>'));
    });

    test('conditions with pipes injecting the ChangeDetectorRef', () async {
      final fixture = create(WithPipeNgDef);
      expect(text(fixture), '');
      show(fixture);
      await loaded(fixture);
      expect(text(fixture), 'Hello');
    });

    test('directives are created in the order of eager ones', () async {
      log.clear();
      final fixture = TestBed.createComponent(DependencyOrderNgDef);
      show(fixture);
      await loaded(fixture);
      List<String> of(String mode) => [for (final l in log) if (l.endsWith('.$mode')) l[0]];
      expect(of('defer'), of('eager'));
      expect(of('defer'), hasLength(2));
    });

    test('OnPush components, in and around blocks', () async {
      final host = create(OnPushHostNgDef);
      await loaded(host);
      expect(html(host), contains('<on-push-cmp>bar</on-push-cmp>'));
      final blocks = create(OnPushBlocksNgDef);
      expect(html(blocks), contains('<lazy-cmp>Hi!</lazy-cmp>'));
      blocks.componentInstance.show();
      await loaded(blocks);
      expect(html(blocks), contains('<on-push-cmp>bar</on-push-cmp>'));
    });

    test('on immediate', () async {
      final fixture = create(ImmediateNgDef);
      expect((text(fixture), loads.count), ('Loading', 1));
      await loaded(fixture);
      expect((text(fixture), loads.count), ('Rendering primary block.', 1));
    });

    test('directives are matched and queried in each block', () async {
      final fixture = create(ComponentsInBlocksNgDef);
      void expectBlock(String name) {
        expect(text(fixture), 'Rendering $name block.');
        expect([for (final c in fixture.componentInstance.cmps) c.block], [name]);
      }

      expectBlock('placeholder');
      show(fixture);
      expectBlock('loading');
      await loaded(fixture);
      expectBlock('primary');
    });
  });

  group('errors', () {
    test('a failed loading renders @error', () async {
      recordErrors();
      loads.error = 'failed';
      final fixture = create(FailingWithErrorNgDef);
      expect(text(fixture), 'Placeholder');
      show(fixture);
      expect(text(fixture), 'Loading');
      await loaded(fixture);
      expect(text(fixture), 'Rendering error block.');
      expect([for (final c in fixture.componentInstance.cmps) c.block], ['error']);
      expect(errors.errors, isEmpty);
    });

    test('a failed loading without @error is reported, with its reason', () async {
      recordErrors();
      loads.error = 'Failed to load module X';
      final fixture = create(FailingWithoutErrorNgDef);
      show(fixture);
      await loaded(fixture);
      expect(
          errors.errors.single,
          allOf(contains('NG0750'), contains("(used in the 'FailingWithoutError' component template)"),
              contains('Failed to load module X')));
    });

    test('the errors of a loaded component do not render @error', () async {
      recordErrors();
      final fixture = create(WithThrowingComponentNgDef);
      show(fixture);
      await loaded(fixture);
      expect(errors.errors.single, contains('CmpWithError produced an error'));
      expect(text(fixture), '');
    });
  });

  group('minimum and after', () {
    /// Triggers the block (or its prefetch) with a [loading] time.
    (int, Object) trigger(int at, int loading, {bool prefetch = false}) => (at, (loading, prefetch));

    void timeline(String name, ComponentDef<Conditions> def, List<(int, Object)> steps) {
      test(name, fakeAsync(() {
        final fixture = create(def);
        var now = 0;
        for (final (at, step) in steps) {
          // The timers of the blocks run at most once a frame.
          final wait = at - now;
          if (wait > 0) tick(wait);
          now = at;
          fixture.detectChanges();
          if (step is (int, bool)) {
            final (loading, prefetch) = step;
            loads.time = loading;
            prefetch ? fixture.componentInstance.prefetch = true : fixture.componentInstance.visible = true;
            fixture.detectChanges();
          } else {
            expect(text(fixture), step, reason: '${at}ms');
          }
        }
      }));
    }

    timeline('of both blocks', MinimumAndAfterNgDef, [
      (50, 'Placeholder'), trigger(100, 170), (150, 'Placeholder'), (250, 'Loading'), (300, 'Loading'), (450, 'Main'), //
    ]);
    timeline('placeholder: triggered at once', PlaceholderMinimum1NgDef, [
      trigger(0, 40), (90, 'Placeholder'), (120, 'Main'), //
    ]);
    timeline('placeholder: triggered later', PlaceholderMinimum2NgDef, [
      (0, 'Placeholder'), trigger(50, 20), (90, 'Placeholder'), (120, 'Main'), //
    ]);
    timeline('placeholder: prefetched', PlaceholderPrefetchedNgDef, [
      (0, 'Placeholder'), trigger(20, 20, prefetch: true), (150, 'Placeholder'), trigger(200, 0), (225, 'Main'), //
    ]);
    timeline('loading minimum', LoadingMinimumNgDef, [trigger(0, 20), (95, 'Loading'), (120, 'Main')]);
    timeline('loading after and minimum', LoadingAfterMinimumNgDef, [
      trigger(0, 150), (50, ''), (120, 'Loading'), (150, 'Loading'), (200, 'Loading'), (300, 'Main'), //
    ]);
    timeline('loading: skipped when prefetched', LoadingPrefetchedNgDef, [
      trigger(0, 50, prefetch: true), (50, ''), (75, ''), trigger(100, 0), (125, 'Main'), //
    ]);
    timeline('prefetched and rendered by timers', TimerAndPrefetchNgDef, [
      (50, 'Placeholder'), (150, 'Placeholder'), (250, 'Main'), //
    ]);
  });

  group('content', () {
    test('may be projected into blocks, and have blocks', () async {
      final fixture = create(ProjectedBlocksNgDef);
      expect(text(fixture), 'Placeholder!');
      show(fixture);
      await loaded(fixture);
      expect(html(fixture), allOf(contains('Projected content.<b>Including tags</b><cmp-a>CmpA</cmp-a>')));
      expect(text(fixture), contains('Projected placeholder.'));
      fixture.componentInstance.inViewport = true;
      fixture.detectChanges();
      await loaded(fixture);
      expect(html(fixture), contains('<lazy-cmp>Hi!</lazy-cmp>'));
    });

    test('blocks may be nested', () async {
      final fixture = create(NestedBlocksNgDef);
      show(fixture);
      await loaded(fixture);
      expect(text(fixture), 'CmpA Nested placeholder.');
      fixture.componentInstance.inViewport = true;
      fixture.detectChanges();
      await loaded(fixture);
      expect(text(fixture), 'CmpAHi!');
    });

    test('nested blocks may load the same dependency', () async {
      final fixture = create(SameDependencyNgDef);
      await loaded(fixture);
      await loaded(fixture);
      expect(text(fixture), 'CmpACmpA');
    });
  });

  group('prefetch', () {
    late RecordingIdle idle;
    setUp(() {
      idle = RecordingIdle();
      TestBed.configureTestingModule(providers: [ValueProvider(IDLE_SERVICE, idle)]);
    });

    Future<void> prefetchThenShow(ComponentFixture<Conditions> fixture, void Function() prefetch, String expected) async {
      expect((text(fixture), loads.count), ('Placeholder', 0));
      prefetch();
      await loaded(fixture);
      expect((text(fixture), loads.count), ('Placeholder', 1));
      show(fixture);
      await loaded(fixture);
      expect((text(fixture), loads.count), (expected, 1));
    }

    test('loads without rendering', () async {
      final fixture = create(PrefetchedNgDef);
      await prefetchThenShow(fixture, () {
        fixture.componentInstance.prefetch = true;
        fixture.detectChanges();
      }, 'Main');
    });

    test('that fails renders @error later', () async {
      loads.error = 'failed';
      final fixture = create(PrefetchFailingNgDef);
      await prefetchThenShow(fixture, () {
        fixture.componentInstance.prefetch = true;
        fixture.detectChanges();
      }, 'Failed');
    });

    test('together with the trigger loads once', () async {
      final fixture = create(PrefetchedTogetherNgDef);
      show(fixture);
      await loaded(fixture);
      expect((text(fixture), loads.count), ('Main', 1));
    });

    test('on immediate', () async {
      final fixture = create(PrefetchImmediateNgDef);
      expect((text(fixture), loads.count), ('Placeholder', 1));
      await loaded(fixture);
      show(fixture);
      await loaded(fixture);
      expect((text(fixture), loads.count), ('Main', 1));
    });

    test('on idle', () async {
      await prefetchThenShow(create(PrefetchIdleNgDef), idle.run, 'Main');
    });

    test('on idle with a timeout, once for the blocks of a loop', () async {
      final fixture = create(PrefetchIdleTimeoutNgDef);
      expect(idle.timeouts.values, [3000]);
      idle.run();
      await loaded(fixture);
      expect((text(fixture), loads.count), ('(a) (b) (c)', 1));
      // The dependencies are loaded: nothing to prefetch.
      fixture.componentInstance.items = ['d', 'e'];
      fixture.changeDetectorRef.markForCheck();
      fixture.detectChanges();
      expect(idle.requested, 1);
      show(fixture);
      await loaded(fixture);
      expect((text(fixture), loads.count), ('[d] [e]', 1));
    });
  });

  group('on idle', () {
    late RecordingIdle idle;
    setUp(() {
      idle = RecordingIdle();
      TestBed.configureTestingModule(providers: [ValueProvider(IDLE_SERVICE, idle)]);
    });

    test('makes a request for the blocks of a loop, with their prefetch', () async {
      final fixture = create(IdleInLoopNgDef);
      expect((text(fixture), idle.requested, loads.count), ('(a) (b) (c)', 1, 0));
      idle.run();
      expect(loads.count, 1);
      await loaded(fixture);
      expect((text(fixture), loads.count), ('[a] [b] [c]', 1));
    });

    test('makes a request for each timeout', () async {
      final fixture = create(MixedIdleNgDef);
      expect(idle.timeouts.values, unorderedEquals([null, 200]));
      idle.run((timeout) => timeout == 200);
      await loaded(fixture);
      expect(text(fixture), '(a) (b) [a] [b]');
      idle.run();
      await loaded(fixture);
      expect(text(fixture), '[a] [b] [a] [b]');
    });

    test('blocks inside blocks wait for another one', () async {
      final fixture = create(NestedIdleNgDef);
      idle.run();
      await loaded(fixture);
      expect((text(fixture), loads.count), ('Primary nested placeholder', 1));
      idle.run();
      await loaded(fixture);
      expect((text(fixture), loads.count), ('Primary nested', 2));
    });

    test('is cancelled when another trigger fires', () {
      final fixture = create(IdleClearedNgDef);
      expect((idle.requested, idle.cancelled), (1, 0));
      show(fixture);
      expect((idle.requested, idle.cancelled), (1, 1));
    });

    test('loading may end after the application is destroyed', () async {
      loads.error = 'failed';
      create(IdleCancelledNgDef);
      idle.run();
      expect(loads.count, 1);
      TestBed.resetTestingModule();
      await Future<void>.delayed(const Duration(milliseconds: 5));
    });

    test('renders without another change detection', () async {
      final fixture = TestBed.createComponent(IdleInLoopNgDef)..autoDetectChanges();
      idle.run();
      await fixture.whenStable();
      expect(text(fixture), '[a] [b] [c]');
    });

    test('requests made in an idle callback are cancelled with their views', () {
      final fixture = TestBed.createComponent(IdleWhileIdleNgDef)..autoDetectChanges();
      expect(idle.pending, hasLength(1));
      fixture.componentInstance.showB.set(true);
      idle.run();
      expect(idle.pending, hasLength(1));
      fixture.destroy();
      expect(idle.pending, isEmpty);
    });
  });

  group('on interaction resolves a trigger', () {
    for (final (name, def, selector) in <(String, ComponentDef<Object>, String)>[
      ('outside the block', TriggerOutsideNgDef, 'button'),
      ('that is a component outside the block', TriggerComponentOutsideNgDef, 'button'),
      ('around the block', TriggerOnParentNgDef, 'button'),
      ('in a parent embedded view', TriggerInParentViewNgDef, 'button'),
      ('that is a component in a parent embedded view', TriggerComponentInParentViewNgDef, 'button'),
      ('in the placeholder', TriggerInPlaceholderNgDef, 'button'),
      ('that is a component in the placeholder', TriggerComponentInPlaceholderNgDef, 'button'),
      ('that is the only element of the placeholder', ImplicitTriggerNgDef, 'button'),
      ('whose child is clicked', TriggerChildNgDef, 'button'),
    ]) {
      test(name, () async {
        final fixture = create(def);
        expect(text(fixture), 'Placeholder');
        dispatchEvent(find(fixture, selector), 'click');
        await loaded(fixture);
        expect(text(fixture), 'Main');
      });
    }
  });

  group('DOM triggers', () {
    late CountingTriggers triggers;
    setUp(() {
      triggers = CountingTriggers();
      TestBed.configureTestingModule(providers: [ValueProvider(DeferTriggers, triggers)]);
    });
    const none = {'interaction': 0, 'hover': 0, 'viewport': 0};
    const one = {'interaction': 1, 'hover': 1, 'viewport': 1};

    test('stop listening when their block is triggered', () async {
      final fixture = create(BlockInViewNgDef);
      final button = find(fixture, 'button');
      expect(triggers.active, one);
      dispatchEvent(button, 'keydown');
      expect(triggers.active, {...one, 'interaction': 0});
      dispatchEvent(button, 'focusin');
      expect(triggers.active, {...none, 'viewport': 1});
      triggers.enterViewport(button);
      expect(triggers.active, none);
      await loaded(fixture);
      expect(text(fixture), 'A B C');
    });

    test('stop listening with the view of the block or of the trigger', () {
      for (final def in <ComponentDef<Object>>[BlockInViewNgDef, TriggerInViewNgDef]) {
        // The blocks of the first definition are loaded by the test above.
        final fixture = create(def);
        final c = fixture.componentInstance;
        expect(triggers.active, one);
        c is BlockInView ? c.renderBlock.set(false) : (c as TriggerInView).renderBlock.set(false);
        fixture.detectChanges();
        expect(triggers.active, none);
      }
    });

    test('several blocks may have the same trigger', () async {
      final fixture = create(SameTriggerNgDef);
      final button = find(fixture, 'button');
      expect(text(fixture), 'P1 P2 P3 P4');
      dispatchEvent(button, 'click');
      await loaded(fixture);
      expect(text(fixture), 'A1 A2 P3 P4');
      dispatchEvent(button, 'mouseenter');
      triggers.enterViewport(button);
      await loaded(fixture);
      expect(text(fixture), 'A1 A2 B1 C1');
      expect(triggers.active, none);
    });

    test('prefetch', () async {
      final fixture = create(PrefetchOnDomNgDef);
      final button = find(fixture, 'button');
      expect(loads.count, 0);
      dispatchEvent(button, 'click');
      expect(loads.count, 1);
      dispatchEvent(button, 'mouseover');
      expect(loads.count, 2);
      triggers.enterViewport(button);
      expect(loads.count, 3);
      dispatchEvent(find(fixture, 'i'), 'keydown');
      expect(loads.count, 4);
      await loaded(fixture);
      expect(text(fixture), '');
      expect(triggers.active, none);
    });

    test('in a loop load the block in the viewport', () async {
      final fixture = create(ViewportLoopNgDef);
      final buttons = querySelectorAll(fixture.nativeElement, 'button');
      for (final (i, expected) in ['d1 p2 p3 p4', 'd1 d2 p3 p4', 'd1 d2 d3 p4', 'd1 d2 d3 d4'].indexed) {
        triggers.enterViewport(buttons[i]);
        await loaded(fixture);
        expect(text(fixture), expected);
      }
    });

    test('are not added when the states are rendered manually', () {
      TestBed.configureTestingModule(deferBlockBehavior: DeferBlockBehavior.manual);
      create(BlockInViewNgDef);
      expect(triggers.active, none);
    });

    test('remove the placeholder of a view attached to the application, in the zone', () async {
      TestBed.configureTestingModule(providers: [provideZoneChangeDetection()]);
      final app = TestBed.inject<ApplicationRef>(ApplicationRef);
      final zone = TestBed.inject<NgZone>(NgZone);
      final ref = zone.run(() => createComponent(AttachedInteractionNgDef,
          environmentInjector: TestBed.inject<EnvironmentInjector>(EnvironmentInjector)));
      zone.run(() => app.attachView(ref.hostView));
      final host = ref.location.nativeElement;
      expect(outerHtmlOf(host), contains('<div>placeholder</div>'));
      dispatchEvent(querySelectorAll(host, 'button').single, 'click');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(outerHtmlOf(host), allOf(contains('Main'), isNot(contains('placeholder'))));
      ref.destroy();
    });
  });

  group('on timer', () {
    test('loads once for the blocks of a loop', fakeAsync(() {
      final fixture = create(TimerLoopNgDef);
      tick(490);
      fixture.detectChanges();
      expect((text(fixture), loads.count), ('(a) (b) (c) (d)', 0));
      tick(20);
      fixture.detectChanges();
      expect((text(fixture), loads.count), ('[a] [b] [c] [d]', 1));
      fixture.componentInstance.items = ['a', 'b'];
      fixture.changeDetectorRef.markForCheck();
      fixture.detectChanges();
      expect((text(fixture), loads.count), ('[a] [b]', 1));
    }));

    test('of a nested block starts when it is rendered', fakeAsync(() {
      final fixture = create(NestedTimersNgDef);
      expect(text(fixture), 'placeholder[top]');
      tick(110);
      fixture.detectChanges();
      expect(text(fixture), 'primary[top] placeholder[nested]');
      tick(110);
      fixture.detectChanges();
      expect(text(fixture), 'primary[top] primary[nested]');
    }));

    test('is cancelled when another trigger fires', fakeAsync(() {
      final fixture = create(TimersClearedNgDef);
      show(fixture);
      // `fakeAsync` fails with pending timers; only the loading is pending.
      tick(1);
      fixture.detectChanges();
      expect(text(fixture), 'Hello');
    }, flush: false));
  });

  group('DI', () {
    test('components in blocks get the tokens of the parents', () async {
      final fixture = create(TokensOfParentsNgDef);
      await loaded(fixture);
      expect(html(fixture), contains('<child-cmp>A: A.Parent | B: B.Root</child-cmp>'));
    });

    test('and those of the injector of a component created dynamically', () async {
      final fixture = create(OpensDialogNgDef);
      fixture.componentInstance.open();
      await loaded(fixture);
      TestBed.inject<ApplicationRef>(ApplicationRef).tick();
      expect(html(fixture), contains('<child-cmp>A: A.Root | B: </child-cmp>'));
    });

    test('components in blocks get the route of their outlet', () async {
      TestBed.configureTestingModule(providers: [
        provideRouter([
          Route(path: 'a', component: DeferredRouteNgDef, data: {'name': 'parent'}, children: [
            Route(path: 'b', component: DeferredRouteNgDef, data: {'name': 'nested'}),
          ]),
        ]),
      ]);
      final fixture = create(RouterAppNgDef);
      await TestBed.inject<Router>(Router).navigateByUrl('/a/b');
      fixture.detectChanges();
      await loaded(fixture);
      await loaded(fixture);
      expect(text(fixture), 'child:parentchild:nested');
    });
  });
}
