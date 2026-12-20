// Port of angular/packages/core/test/change_detection_scheduler_spec.ts
// (zoneless part; the one with zones is in ../zone/).
import 'dart:async';

import 'package:ngx_next/animations_browser.dart' show provideNoopAnimations;
import 'package:ngx_next/common.dart' show AsyncPipe;
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'zoneless_test.ngx.dart';

const eager = ChangeDetectionStrategy.eager;

@Component(template: '{{ value() }}')
class ReadsSignal {
  final WritableSignal<String> value = signal('initial');
}

@Component(template: '<div (click)="update()">{{ value }}</div>', host: {'(focus)': 'update()'}, changeDetection: eager)
class ReadsField {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  @Input()
  String value = 'initial';
  void update() => value = 'new';
}

@Component(template: '{{ value | async }}', imports: [AsyncPipe])
class ReadsAsync {
  final Stream<String> value = values.stream;
}

late StreamController<String> values;

@Component(template: "<ng-template #ref>{{ 'binding' }}</ng-template>")
class WithTemplate implements DoCheck {
  static int checks = 0, renders = 0;
  WithTemplate() {
    afterEveryRender(() => renders++);
  }
  @ViewChild('ref')
  late TemplateRef<Object?> template;
  @ViewChild('ref', read: ViewContainerRef)
  late ViewContainerRef container;
  @override
  void ngDoCheck() => checks++;
}

@Component(selector: 'dynamic-cmp', template: "{{ 'binding' }}")
class Dynamic {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
}

@Component(template: '', changeDetection: eager)
class CountsChecks implements OnInit, DoCheck {
  static int inits = 0, checks = 0;
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  @override
  void ngOnInit() => inits++;
  @override
  void ngDoCheck() => checks++;
}

@Component(template: '{{ value() }}{{ maybeThrow() }}')
class MayThrow {
  static bool throws = false;
  final WritableSignal<String> value = signal('initial');
  String maybeThrow() => throws ? throw StateError('e') : '';
}

@Component(template: '<ng-template #template><div>{{ thing }}</div></ng-template>', changeDetection: eager)
class Declares {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  @ViewChild('template')
  late TemplateRef<Object?> template;
  String thing = 'initial';
}

@Component(template: '')
class ContainerHost {
  final ViewContainerRef vcr = inject<ViewContainerRef>(ViewContainerRef);
}

class RethrowingHandler extends ErrorHandler {
  @override
  void handleError(Object error, [StackTrace? stackTrace]) => Error.throwWithStackTrace(error, stackTrace!);
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  setUp(() {
    TestBed.configureTestingModule(
        providers: [provideZonelessChangeDetection(), const ValueProvider(PLATFORM_ID, 'browser')]);
    WithTemplate.checks = WithTemplate.renders = CountsChecks.inits = CountsChecks.checks = 0;
    MayThrow.throws = false;
    values = StreamController<String>.broadcast(sync: true);
  });

  Future<ComponentFixture<C>> create<C>(ComponentDef<C> def) async {
    final fixture = TestBed.createComponent(def);
    await fixture.whenStable();
    return fixture;
  }

  String text(ComponentFixture<Object?> fixture) => textContentOf(fixture.nativeElement);
  EnvironmentInjector environment() => TestBed.inject<EnvironmentInjector>(EnvironmentInjector);
  ApplicationRef app() => TestBed.inject<ApplicationRef>(ApplicationRef);

  /// The application is not stable until it shows [expected].
  Future<void> expectScheduled(ComponentFixture<Object?> fixture, String expected) async {
    expect(fixture.isStable(), isFalse);
    await fixture.whenStable();
    expect(text(fixture), expected);
    expect(fixture.isStable(), isTrue);
  }

  group('the scheduler is notified', () {
    test('by signals', () async {
      final fixture = await create(ReadsSignalNgDef);
      expect(text(fixture), 'initial');
      fixture.componentInstance.value.set('new');
      await expectScheduled(fixture, 'new');
    });

    for (final (what, notify) in <(String, void Function(ComponentFixture<ReadsField>))>[
      ('markForCheck', (fixture) => (fixture.componentInstance..value = 'new').cdr.markForCheck()),
      ('setInput', (fixture) => fixture.componentRef.setInput('value', 'new')),
      (
        'a listener of the template',
        (fixture) => dispatchEvent(querySelectorAll(fixture.nativeElement, 'div').single, 'click')
      ),
      ('a listener of the host', (fixture) => dispatchEvent(fixture.nativeElement, 'focus')),
    ]) {
      test('by $what', () async {
        final fixture = await create(ReadsFieldNgDef);
        expect(text(fixture), 'initial');
        notify(fixture);
        await expectScheduled(fixture, 'new');
      });
    }

    test('by the async pipe', () async {
      final fixture = await create(ReadsAsyncNgDef);
      values.add('new');
      await expectScheduled(fixture, 'new');
      await values.close();
    });

    test('by the creation and the insertion of views', () async {
      final fixture = await create(WithTemplateNgDef);
      final c = fixture.componentInstance;
      c.container.createEmbeddedView(c.template, null);
      await expectScheduled(fixture, 'binding');
      c.container.insert(createComponent(DynamicNgDef, environmentInjector: environment()).hostView);
      await expectScheduled(fixture, 'bindingbinding');
    });

    for (final animations in [false, true]) {
      test('by the destruction of views ${animations ? 'with' : 'without'} animations', () async {
        if (animations) TestBed.configureTestingModule(providers: [provideNoopAnimations()]);
        final fixture = await create(WithTemplateNgDef);
        final container = fixture.componentInstance.container;
        for (final destroy in <void Function(ComponentRef<Object?>)>[(_) => container.remove(), (ref) => ref.destroy()]) {
          final ref = createComponent(DynamicNgDef, environmentInjector: environment());
          container.insert(ref.hostView);
          await expectScheduled(fixture, 'binding');
          final (checks, renders) = (WithTemplate.checks, WithTemplate.renders);
          destroy(ref);
          // The render hooks run without checking the components.
          await expectScheduled(fixture, '');
          expect((WithTemplate.checks, WithTemplate.renders), (checks, renders + 1));
        }
      });

      test('by the views of the application ${animations ? 'with' : 'without'} animations', () async {
        if (animations) TestBed.configureTestingModule(providers: [provideNoopAnimations()]);
        final body = SElement('div');
        ComponentRef<Dynamic> attach() {
          final ref = createComponent(DynamicNgDef, environmentInjector: environment());
          body.appendChild(ref.location.nativeElement as SElement);
          app().attachView(ref.hostView);
          return ref;
        }

        final ref = attach();
        expect(body.textContent, '');
        await app().whenStable();
        expect(body.textContent, 'binding');
        app().detachView(ref.hostView);
        expect(app().isStable, isFalse);
        await app().whenStable();
        expect(body.children, isEmpty);
        body.appendChild(ref.location.nativeElement as SElement);
        app().attachView(ref.hostView);
        expect(app().isStable, isFalse);
        await app().whenStable();
        ref.instance.cdr.markForCheck();
        ref.destroy();
        await app().whenStable();
        expect(app().isStable, isTrue);
        expect(body.children, isEmpty);
      });
    }

    test('when the application becomes stable', () async {
      final fixture = await create(ReadsSignalNgDef);
      fixture.componentInstance.value.set('new');
      await app().whenStable().then((_) => fixture.componentInstance.value.set('newer'));
      await expectScheduled(fixture, 'newer');
    });

    test('by new render hooks, without checking the components', () async {
      await create(CountsChecksNgDef);
      expect(CountsChecks.checks, 1);
      final called = Completer<void>();
      TestBed.runInInjectionContext(() => afterNextRender(called.complete));
      await called.future;
      expect(CountsChecks.checks, 1);
    });
  });

  test('change detection recovers from errors rethrown by the ErrorHandler', () async {
    TestBed.configureTestingModule(
        rethrowApplicationErrors: false, providers: [FactoryProvider(ErrorHandler, RethrowingHandler.new)]);
    final errors = <Object>[];
    late ComponentFixture<MayThrow> fixture;
    await runZonedGuarded(() async {
      fixture = await create(MayThrowNgDef);
      fixture.componentInstance.value.set('new');
      MayThrow.throws = true;
      await fixture.whenStable();
      expect(text(fixture), 'initial');
      MayThrow.throws = false;
      fixture.componentInstance.value.set('newer');
      await fixture.whenStable();
      expect(text(fixture), 'newer');
    }, (e, _) => errors.add(e));
    expect(errors, everyElement(isStateError));
  });

  for (final inHost in [true, false]) {
    test('a view attached to ${inHost ? 'a component of ' : ''}the application follows its declaration', () async {
      final fixture = TestBed.createComponent(DeclaresNgDef);
      final host = createComponent(ContainerHostNgDef, environmentInjector: environment());
      app().attachView(host.hostView);
      await fixture.whenStable();
      final c = fixture.componentInstance;
      final view = c.template.createEmbeddedView(null);
      inHost ? host.instance.vcr.insert(view) : app().attachView(view);
      await fixture.whenStable();
      expect(textContentOf(view.rootNodes.first), 'initial');
      c
        ..thing = 'new'
        ..cdr.markForCheck();
      await fixture.whenStable();
      expect(textContentOf(view.rootNodes.first), 'new');
    });
  }

  test('a manual tick replaces the scheduled one', () async {
    var runs = 0;
    TestBed.runInInjectionContext(() => afterEveryRender(() => runs++));
    final fixture = await create(CountsChecksNgDef);
    expect(runs, 1);
    fixture.componentInstance.cdr.markForCheck();
    app().tick();
    await fixture.whenStable();
    expect(runs, 2);
  });

  test('the scheduler runs in the fakeAsync zone', () {
    fakeAsync(() {
      for (final flushTimers in <void Function()>[tick, flush]) {
        CountsChecks.inits = 0;
        final fixture = TestBed.createComponent(CountsChecksNgDef);
        expect(CountsChecks.inits, 0);
        flushTimers();
        expect(CountsChecks.inits, 1);
        CountsChecks.checks = 0;
        fixture.componentInstance.cdr.markForCheck();
        expect(CountsChecks.checks, 0);
        flushTimers();
        expect(CountsChecks.checks, 1);
      }
    })();
  });
}
