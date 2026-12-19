// Port of angular/packages/core/test/acceptance/after_render_hook_spec.ts.
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart' hide tick;
import 'package:test/test.dart';

import 'components.ngx.dart';
import 'util.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  setUp(() {
    log.clear();
    counter.set(0);
    onConstruct = () {};
    onInit = (_) {};
  });

  void configure({bool once = false, List<Object> providers = const []}) =>
      TestBed.configureTestingModule(providers: [browser, ValueProvider(onceToken, once), ...providers]);

  for (final once in [false, true]) {
    group(once ? 'afterNextRender' : 'afterEveryRender', () {
      AfterRenderRef register(void Function() fn,
              {Injector? injector, AfterRenderPhase phase = AfterRenderPhase.mixedReadWrite}) =>
          once
              ? afterNextRender(fn, injector: injector, phase: phase)
              : afterEveryRender(fn, injector: injector, phase: phase);

      test('should run with the correct timing', () {
        configure(once: once);
        final cmp = createAndAttach(ContainerCmpNgDef).instance;
        final dynamicRef = cmp.vcr.createComponent(DynamicCmpNgDef);
        expect((dynamicRef.instance.count, cmp.count), (0, 0));

        dynamicRef.changeDetectorRef.detectChanges();
        expect((dynamicRef.instance.count, cmp.count), (0, 0));
        cmp.cdr.detectChanges();
        expect((dynamicRef.instance.count, cmp.count), (0, 0));

        tick();
        expect((dynamicRef.instance.count, cmp.count), (1, 1));

        cmp.vcr.remove();
        tick();
        expect((dynamicRef.instance.count, cmp.count), (1, once ? 1 : 2));
      });

      test('should run with ComponentFixture.detectChanges', () {
        configure(once: once);
        final fixture = TestBed.createComponent(ContainerCmpNgDef);
        final cmp = fixture.componentInstance;
        final dynamicRef = cmp.vcr.createComponent(DynamicCmpNgDef);
        cmp.cdr.detectChanges();
        expect((dynamicRef.instance.count, cmp.count), (0, 0));
        fixture.detectChanges();
        expect((dynamicRef.instance.count, cmp.count), (1, 1));
        cmp.vcr.remove();
        fixture.detectChanges();
        expect((dynamicRef.instance.count, cmp.count), (1, once ? 1 : 2));
      });

      test('should run all hooks after outer change detection', () {
        configure(once: once);
        createAndAttach(ParentCmpNgDef);
        expect(log, isEmpty);
        tick();
        expect(log, ['pre-cd', 'post-cd', 'child-comp', 'parent-comp']);
      });

      test('should unsubscribe when calling destroy', () {
        configure();
        late AfterRenderRef hook;
        var count = 0;
        onConstruct = () => hook = register(() => count++);
        final ref = createAndAttach(HookCmpNgDef);
        if (!once) {
          tick();
          ref.changeDetectorRef.markForCheck();
          tick();
          expect(count, 2);
        }
        hook.destroy();
        ref.changeDetectorRef.markForCheck();
        tick();
        expect(count, once ? 0 : 2);
      });

      test('should run outside of the Angular zone', () {
        configure(providers: [provideZoneChangeDetection()]);
        final zones = <bool>[];
        onConstruct = () => register(() => zones.add(NgZone.isInAngularZone()));
        createAndAttach(HookCmpNgDef);
        expect(zones, isEmpty);
        TestBed.inject<NgZone>(NgZone).run(() {
          tick();
          expect(zones, [false]);
        });
      });

      test('should propagate errors to the ErrorHandler', () {
        TestBed.configureTestingModule(rethrowApplicationErrors: false, providers: [
          browser,
          ValueProvider(ErrorHandler, CollectingErrorHandler((e) => log.add((e as StateError).message))),
        ]);
        onConstruct = () {
          register(() => log.add('pass 1'));
          register(() => throw StateError('fail 1'));
          register(() => log.add('pass 2'));
          register(() => throw StateError('fail 2'));
        };
        createAndAttach(HookCmpNgDef);
        expect(log, isEmpty);
        tick();
        expect(log, ['pass 1', 'fail 1', 'pass 2', 'fail 2']);
      });

      test('should run callbacks in the correct phase and order', () {
        configure(once: once);
        createAndAttach(PhasesRootNgDef);
        expect(log, isEmpty);
        tick();
        expect(log, [
          'early-read-1',
          'early-read-2',
          'write-1',
          'write-2',
          'mixed-read-write-1',
          'mixed-read-write-2',
          'read-1',
          'read-2',
        ]);
      });

      test('should not run on the server', () {
        TestBed.configureTestingModule(providers: [const ValueProvider(PLATFORM_ID, 'server')]);
        var count = 0;
        onConstruct = () => register(() => count++);
        createAndAttach(HookCmpNgDef);
        tick();
        expect(count, 0);
      });
    });
  }

  test('should run hooks once after tick even if there are multiple root views', () {
    configure();
    onConstruct = () => afterEveryRender(() => log.add('render'));
    for (var i = 0; i < 3; i++) {
      createAndAttach(HookCmpNgDef);
    }
    tick();
    expect(log, hasLength(3));
  });

  test('should schedule callbacks for multiple phases at once', () {
    configure();
    onConstruct = () {
      afterEveryRenderPhases(RenderPhases.earlyRead(() => log.add('early-read-1'))
          .write((_) => log.add('write-1'))
          .mixedReadWrite((_) => log.add('mixed-read-write-1'))
          .read((_) => log.add('read-1')));
      afterEveryRender(() => log.add('mixed-read-write-2'));
    };
    createAndAttach(HookCmpNgDef);
    tick();
    expect(log, ['early-read-1', 'write-1', 'mixed-read-write-1', 'mixed-read-write-2', 'read-1']);
  });

  test('should pass data between phases', () {
    configure();
    onConstruct = () {
      afterEveryRenderPhases(RenderPhases.earlyRead(() => 'earlyRead result').write((results) {
        log.add('results for write: $results');
        return 5;
      }).mixedReadWrite<Object?>((results) {
        log.add('results for mixedReadWrite: ${results + 1}');
        return null;
      }).read((results) => log.add('results for read: $results')));
      // A skipped phase passes the previous result on.
      afterEveryRenderPhases(RenderPhases.earlyRead(() => 'earlyRead 2 result')
          .read((results) => log.add('results for read 2: ${results.length}')));
    };
    final ref = createAndAttach(HookCmpNgDef);
    const expected = [
      'results for write: earlyRead result',
      'results for mixedReadWrite: 6',
      'results for read: null',
      'results for read 2: 18',
    ];
    tick();
    expect(log, expected);
    ref.changeDetectorRef.markForCheck();
    tick();
    expect(log, [...expected, ...expected]);
  });

  test('phases of afterNextRender run once', () {
    configure();
    onConstruct = () => afterNextRenderPhases(
        RenderPhases.write(() => log.add('write')).read((_) => log.add('read')));
    createAndAttach(HookCmpNgDef);
    tick();
    tick();
    expect(log, ['write', 'read']);
  });

  group('throw error inside reactive context', () {
    final throws = throwsA(predicate(
        (e) => '$e'.contains('afterEveryRender() cannot be called from within a reactive context')));

    test('inside template effect', () {
      configure();
      final fixture = TestBed.createComponent(TemplateHookCmpNgDef);
      expect(fixture.detectChanges, throws);
    });

    test('inside computed', () {
      configure();
      final injector = TestBed.inject<EnvironmentInjector>(EnvironmentInjector);
      final value = computed(() {
        afterEveryRender(() {}, injector: injector);
        return 0;
      });
      expect(() => value(), throws);
    });

    test('inside effect', () {
      configure();
      onConstruct = () {
        final injector = inject<Injector>(Injector);
        effect((_) => afterEveryRender(() {}, injector: injector));
      };
      final fixture = TestBed.createComponent(HookCmpNgDef);
      expect(fixture.detectChanges, throws);
    });
  });

  test('should not destroy automatically if manualCleanup is set', () {
    configure();
    ManualCmp.count = 0;
    final ref = createAndAttach(ManualAppNgDef);
    void check() {
      ref.changeDetectorRef.markForCheck();
      tick();
    }

    tick();
    expect(ManualCmp.count, 1);
    ref.instance.shouldShow = false;
    check();
    expect(ManualCmp.count, 2);
    check();
    expect(ManualCmp.count, 3);
    ManualCmp.ref!.destroy();
    check();
    expect(ManualCmp.count, 3);
  });

  test('should not run until views have stabilized', () async {
    configure();
    final app = TestBed.inject<ApplicationRef>(ApplicationRef);
    final reader = createAndAttach(ReaderCmpNgDef);
    createAndAttach(WriterCmpNgDef);
    var text = '';
    afterNextRender(() => text = textContentOf(reader.hostElement), injector: app.injector);
    await app.whenStable();
    expect(text, '1');
  });

  test('should throw if called recursively', () {
    configure();
    final app = TestBed.inject<ApplicationRef>(ApplicationRef);
    onInit = (cmp) => afterNextRender(app.tick, injector: cmp.injector);
    createAndAttach(InitCmpNgDef);
    expect(app.tick, throwsA(predicate((e) => '$e'.contains('ApplicationRef.tick is called recursively'))));
  });

  test('should process inner hook within same tick with CD in between', () {
    configure();
    final ref = createAndAttach(NestedHookCmpNgDef);
    final cmp = ref.instance;
    expect((cmp.outer(), cmp.inner), (0, 0));
    tick();
    expect((cmp.outer(), cmp.inner), (1, 1));
    // In between the outer and inner hook, CD ran for the component.
    expect(textContentOf(ref.hostElement), '1:0');
    tick();
    expect((cmp.outer(), cmp.inner), (1, 1));
  });

  test('should defer view-associated hook until after view is rendered', () {
    configure();
    final ref = createAndAttach(OuterCmpNgDef);
    ref.instance.cdr.detach();
    final app = TestBed.inject<ApplicationRef>(ApplicationRef);
    afterNextRender(() => log.add('env hook'), injector: app.injector);
    tick();
    expect(log, ['env hook']);
    ref.instance.cdr.reattach();
    tick();
    expect(log, ['env hook', 'comp hook']);
  });

  test('allows writing to a signal in afterRender', () {
    configure();
    onInit = (cmp) => afterNextRender(() => cmp.count.set(1), injector: cmp.injector);
    final ref = createAndAttach(InitCmpNgDef);
    tick();
    expect(textContentOf(ref.hostElement), '1|0');
  });

  test('allows updating state and calling markForCheck in afterRender', () async {
    configure();
    onInit = (cmp) => afterNextRender(() {
          cmp.plain = 1;
          cmp.cdr.markForCheck();
        }, injector: cmp.injector);
    final ref = createAndAttach(InitCmpNgDef);
    await TestBed.inject<ApplicationRef>(ApplicationRef).whenStable();
    expect(textContentOf(ref.hostElement), '0|1');
  });

  test('a hook registered outside of change detection schedules a render', () async {
    configure();
    final app = TestBed.inject<ApplicationRef>(ApplicationRef);
    await app.whenStable();
    final ran = Completer<void>();
    afterNextRender(ran.complete, injector: app.injector);
    expect(app.isStable, isFalse);
    await app.whenStable();
    expect(ran.isCompleted, isTrue);
  });

  test('throws error when causing infinite updates', () {
    configure();
    onInit = (cmp) => afterEveryRender(() => cmp.count.update((v) => v + 1), injector: cmp.injector);
    createAndAttach(InitCmpNgDef);
    expect(tick, throwsA(predicate((e) => '$e'.contains('NG0103'))));
  });

  test('a hook registered by an injector created under an element waits for its view', () {
    configure();
    final ref = createAndAttach(OuterCmpNgDef);
    ref.instance.cdr.detach();
    final child = Injector.create(providers: [], parent: ref.injector);
    afterNextRender(() => log.add('child injector'), injector: child);
    tick();
    expect(log, contains('child injector'));
  });
}
