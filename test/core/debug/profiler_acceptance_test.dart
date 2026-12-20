// Port of angular/packages/core/test/acceptance/profiler_spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/debug/profiler.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'profiler_acceptance_test.ngx.dart';

const eager = ChangeDetectionStrategy.eager;

Object thrown() => throw StateError('Simulated error');

@Component(template: '<button (click)="onClick()"></button>', changeDetection: eager)
class WithButton {
  static bool fails = false;
  int clicks = 0;
  void onClick() {
    clicks++;
    if (fails) thrown();
  }
}

@Component(template: '{{ fail() }}', changeDetection: eager)
class FailingTemplate {
  Object fail() => thrown();
}

@Component(selector: 'child', template: '')
class WithOutput {
  @Output()
  final EventEmitter<int> childEvent = EventEmitter<int>();
}

@Component(template: '<child (childEvent)="onEvent()"></child>', imports: [WithOutput], changeDetection: eager)
class ListensToOutput {
  @ViewChild(WithOutput)
  late WithOutput child;
  void onEvent() {}
}

@Injectable()
class Service implements OnDestroy {
  @override
  void ngOnDestroy() {}
}

@Component(selector: 'my-comp', template: '{{ prop }}', providers: [Service], changeDetection: eager)
class AllHooks
    implements
        OnInit,
        AfterViewInit,
        AfterViewChecked,
        AfterContentInit,
        AfterContentChecked,
        OnChanges,
        DoCheck,
        OnDestroy {
  AllHooks(this.service);
  final Service service;
  @Input()
  int prop = 1;
  @override
  void ngOnInit() {}
  @override
  void ngDoCheck() {}
  @override
  void ngOnDestroy() {}
  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {}
  @override
  void ngAfterViewInit() {}
  @override
  void ngAfterViewChecked() {}
  @override
  void ngAfterContentInit() {}
  @override
  void ngAfterContentChecked() {}
}

@Component(template: '<my-comp [prop]="prop()"></my-comp>', imports: [AllHooks], changeDetection: eager)
class HooksParent {
  final WritableSignal<int> prop = signal(1);
  @ViewChild(AllHooks)
  late AllHooks child;
}

@Component(template: '', changeDetection: eager)
class FailingOnInit implements OnInit {
  @override
  void ngOnInit() => thrown();
}

@Component(template: '', changeDetection: eager)
class Empty {}

@Component(selector: 'my-child', template: '', changeDetection: eager)
class FailingConstructor {
  FailingConstructor() {
    thrown();
  }
}

@Component(template: '<my-child />', imports: [FailingConstructor], changeDetection: eager)
class ParentOfFailingConstructor {}

@Component(selector: 'my-child', template: '{{ fail() }}', changeDetection: eager)
class FailingChild {
  Object fail() => thrown();
}

@Component(template: '<my-child />', imports: [FailingChild], changeDetection: eager)
class ParentOfFailingChild {}

@Component(template: '', host: {'[id]': 'id()'}, changeDetection: eager)
class WithHostBinding {
  static bool fails = false;
  Object id() => fails ? thrown() : 'someId';
}

@Component(template: '{{ illegalTick() }}', changeDetection: eager)
class RecursiveTick {
  String illegalTick() {
    TestBed.tick();
    return '';
  }
}

@Component(template: '', changeDetection: eager)
class AfterRender {
  final AfterRenderRef ref = afterEveryRender(() {});
}

@Component(template: '@defer (on immediate) { nothing to see here... }', changeDetection: eager)
class WithDefer {}

void main() {
  registerTestBedHooks(setUp, tearDown);

  final calls = <(ProfilerEvent, Object?, Object?)>[];
  List<String> events() => [for (final (event, _, _) in calls) event.name];
  List<String> names(List<ProfilerEvent> events) => [for (final event in events) event.name];

  setUp(() {
    TestBed.configureTestingModule(
        providers: [provideZoneChangeDetection(), const ValueProvider(PLATFORM_ID, 'browser')]);
    WithButton.fails = WithHostBinding.fails = false;
    calls.clear();
    setProfiler((event, instance, fn) => calls.add((event, instance, fn)));
  });
  tearDown(() => setProfiler(null));

  /// The [start] and [end] events were emitted for [instance].
  void expectPair(ProfilerEvent start, ProfilerEvent end, {Object? instance, String? fn}) {
    for (final event in [start, end]) {
      expect(
          calls.where((c) =>
              c.$1 == event && (instance == null || identical(c.$2, instance)) && (fn == null || c.$3 == fn)),
          isNotEmpty,
          reason: '${event.name} $fn');
    }
  }

  void expectHook(Object instance, String hook) =>
      expectPair(ProfilerEvent.lifecycleHookStart, ProfilerEvent.lifecycleHookEnd, instance: instance, fn: hook);

  test('creation and change detection', () {
    final fixture = TestBed.createComponent(WithButtonNgDef);
    final c = fixture.componentInstance;
    expectPair(ProfilerEvent.templateCreateStart, ProfilerEvent.templateCreateEnd, instance: c);
    fixture.detectChanges();
    expectPair(ProfilerEvent.templateUpdateStart, ProfilerEvent.templateUpdateEnd, instance: c);
  });

  test('a template that throws', () {
    final fixture = TestBed.createComponent(FailingTemplateNgDef);
    expect(fixture.detectChanges, throwsStateError);
    final c = fixture.componentInstance;
    expectPair(ProfilerEvent.templateCreateStart, ProfilerEvent.templateCreateEnd, instance: c);
    expectPair(ProfilerEvent.templateUpdateStart, ProfilerEvent.templateUpdateEnd, instance: c);
  });

  for (final fails in [false, true]) {
    test('event handlers${fails ? ' that throw' : ''}', () {
      WithButton.fails = fails;
      final handler = _Errors();
      TestBed.configureTestingModule(
          rethrowApplicationErrors: false, providers: [ValueProvider(ErrorHandler, handler)]);
      final fixture = TestBed.createComponent(WithButtonNgDef);
      final c = fixture.componentInstance;
      dispatchEvent(querySelectorAll(fixture.nativeElement, 'button').single, 'click');
      expect((c.clicks, handler.errors.length), (1, fails ? 1 : 0));
      expectPair(ProfilerEvent.outputStart, ProfilerEvent.outputEnd, instance: c);
    });
  }

  test('output handlers', () {
    final fixture = TestBed.createComponent(ListensToOutputNgDef)..detectChanges();
    fixture.componentInstance.child.childEvent.emit(1);
    expectPair(ProfilerEvent.outputStart, ProfilerEvent.outputEnd, instance: fixture.componentInstance);
  });

  test('lifecycle hooks, those of element services included', () {
    final fixture = TestBed.createComponent(HooksParentNgDef)..detectChanges();
    final child = fixture.componentInstance.child;
    for (final hook in [
      'ngOnInit',
      'ngDoCheck',
      'ngAfterViewInit',
      'ngAfterViewChecked',
      'ngAfterContentInit',
      'ngAfterContentChecked',
    ]) {
      expectHook(child, hook);
    }
    calls.clear();
    fixture.componentInstance.prop.set(2);
    fixture.detectChanges();
    expectHook(child, 'ngOnChanges');
    fixture.destroy();
    expectHook(child, 'ngOnDestroy');
    expectHook(child.service, 'ngOnDestroy');
  });

  test('a lifecycle hook that throws', () {
    final fixture = TestBed.createComponent(FailingOnInitNgDef);
    expect(fixture.detectChanges, throwsStateError);
    expectHook(fixture.componentInstance, 'ngOnInit');
  });

  group('entry points', () {
    test('component creation and change detection', () {
      final fixture = TestBed.createComponent(EmptyNgDef);
      expect(events(), names([
        ProfilerEvent.dynamicComponentStart,
        ProfilerEvent.componentStart,
        ProfilerEvent.templateCreateStart,
        ProfilerEvent.templateCreateEnd,
        ProfilerEvent.componentEnd,
        ProfilerEvent.dynamicComponentEnd,
        ProfilerEvent.changeDetectionStart,
        ProfilerEvent.changeDetectionSyncStart,
        ProfilerEvent.changeDetectionSyncEnd,
        ProfilerEvent.changeDetectionEnd,
      ]));
      calls.clear();
      fixture.detectChanges(false);
      expectPair(ProfilerEvent.templateUpdateStart, ProfilerEvent.templateUpdateEnd);
    });

    test('the creation of a child that throws', () {
      expect(() => TestBed.createComponent(ParentOfFailingConstructorNgDef), throwsStateError);
      expectPair(ProfilerEvent.componentStart, ProfilerEvent.componentEnd);
      expectPair(ProfilerEvent.dynamicComponentStart, ProfilerEvent.dynamicComponentEnd);
    });

    test('the change detection of a child that throws', () {
      TestBed.createComponent(ParentOfFailingChildNgDef);
      calls.clear();
      expect(TestBed.tick, throwsStateError);
      expect(events(), names([
        ProfilerEvent.changeDetectionStart,
        ProfilerEvent.changeDetectionSyncStart,
        ProfilerEvent.componentStart,
        ProfilerEvent.templateUpdateStart,
        ProfilerEvent.templateUpdateEnd,
        ProfilerEvent.componentStart,
        ProfilerEvent.templateUpdateStart,
        ProfilerEvent.templateUpdateEnd,
        ProfilerEvent.componentEnd,
        ProfilerEvent.componentEnd,
        ProfilerEvent.changeDetectionSyncEnd,
        ProfilerEvent.changeDetectionEnd,
      ]));
    });

    for (final fails in [false, true]) {
      test('host bindings${fails ? ' that throw' : ''}', () {
        WithHostBinding.fails = fails;
        final fixture = TestBed.createComponent(WithHostBindingNgDef);
        void check() => fixture.detectChanges(false);
        fails ? expect(check, throwsStateError) : check();
        expectPair(ProfilerEvent.hostBindingsUpdateStart, ProfilerEvent.hostBindingsUpdateEnd);
      });
    }

    test('a recursive tick', () {
      TestBed.createComponent(RecursiveTickNgDef);
      calls.clear();
      expect(TestBed.tick, throwsStateError);
      expect(events(), names([
        ProfilerEvent.changeDetectionStart,
        ProfilerEvent.changeDetectionSyncStart,
        ProfilerEvent.componentStart,
        ProfilerEvent.templateUpdateStart,
        ProfilerEvent.changeDetectionStart,
        ProfilerEvent.changeDetectionEnd,
        ProfilerEvent.templateUpdateEnd,
        ProfilerEvent.componentEnd,
        ProfilerEvent.changeDetectionSyncEnd,
        ProfilerEvent.changeDetectionEnd,
      ]));
    });

    test('after render hooks', () {
      TestBed.createComponent(AfterRenderNgDef).detectChanges();
      expectPair(ProfilerEvent.afterRenderHooksStart, ProfilerEvent.afterRenderHooksEnd);
    });

    test('the states of a defer block', () {
      TestBed.createComponent(WithDeferNgDef).detectChanges();
      expectPair(ProfilerEvent.deferBlockStateStart, ProfilerEvent.deferBlockStateEnd);
    });
  });

  group('setProfiler', () {
    late List<String> log;
    Profiler named(String name) => (event, _, __) => log.add('$name: ${event.index}');
    setUp(() {
      log = [];
      setProfiler(null);
    });

    test('adds and removes several profilers', () {
      final removeFirst = setProfiler(named('P1'));
      final removeSecond = setProfiler(named('P2'));
      profiler(ProfilerEvent.templateCreateStart);
      expect(log, ['P1: 0', 'P2: 0']);
      removeFirst();
      profiler(ProfilerEvent.templateCreateEnd);
      expect(log, ['P1: 0', 'P2: 0', 'P2: 1']);
      removeSecond();
      profiler(ProfilerEvent.templateCreateStart);
      expect(log, hasLength(3));
    });

    test('adds and removes the same profiler once', () {
      final first = named('P1');
      final remove = setProfiler(first), removeAgain = setProfiler(first);
      profiler(ProfilerEvent.templateCreateStart);
      expect(log, ['P1: 0']);
      remove();
      profiler(ProfilerEvent.templateCreateStart);
      expect(log, ['P1: 0']);
      remove();
      removeAgain();
    });

    test('removes all the profilers when given null', () {
      setProfiler(named('P1'));
      setProfiler(named('P2'));
      setProfiler(null);
      profiler(ProfilerEvent.templateCreateEnd);
      expect(log, isEmpty);
    });
  });
}

class _Errors extends ErrorHandler {
  final List<Object> errors = [];
  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors.add(error);
}
