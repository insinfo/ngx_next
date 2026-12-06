// Port of angular/packages/core/test/component_fixture_spec.ts: the
// zoneless specs and the zone specs (`provideZoneChangeDetection()`).
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/view/control_flow.dart' show ComponentHostView;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

/// Records errors instead of printing them.
class RecordingErrorHandler extends ErrorHandler {
  final errors = <Object>[];
  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors.add(error);
}

/// Rethrows the errors it handles.
class ThrowingErrorHandler extends ErrorHandler {
  @override
  void handleError(Object error, [StackTrace? stackTrace]) => throw error;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('ComponentFixture', () {
    test('should auto detect changes if autoDetectChanges is called', () {
      final componentFixture = TestBed.createComponent(AutoDetectCompNgDef);
      componentFixture.autoDetectChanges();
      expect(textContentOf(componentFixture.nativeElement), '1');

      final element = componentFixture.debugElement.children[0];
      dispatchEvent(element.nativeElement, 'click');
      componentFixture.detectChanges();
      expect(textContentOf(componentFixture.nativeElement), '11');
    });

    test('should auto detect changes if ComponentFixtureAutoDetect is provided as true', () async {
      await withModule(const TestModuleMetadata(providers: [ValueProvider(ComponentFixtureAutoDetect, true)]),
          () async {
        final componentFixture = TestBed.createComponent(AutoDetectCompNgDef);
        await componentFixture.whenStable();
        expect(textContentOf(componentFixture.nativeElement), '1');

        final element = componentFixture.debugElement.children[0];
        dispatchEvent(element.nativeElement, 'click');
        expect(componentFixture.isStable(), isFalse);
        await componentFixture.whenStable();
        expect(textContentOf(componentFixture.nativeElement), '11');
      })();
    });

    test('should instantiate a component with valid DOM', () {
      final componentFixture = TestBed.createComponent(SimpleCompNgDef);
      componentFixture.detectChanges();
      expect(textContentOf(componentFixture.nativeElement), 'Original Simple');
    });

    test('should allow changing members of the component', () {
      final componentFixture = TestBed.createComponent(MyIfCompNgDef);
      componentFixture.detectChanges();
      expect(textContentOf(componentFixture.nativeElement), 'MyIf()');

      componentFixture.componentInstance.showMore.set(true);
      componentFixture.detectChanges();
      expect(textContentOf(componentFixture.nativeElement), 'MyIf(More)');
    });

    test('throws errors that happen during detectChanges', () {
      final fixture = TestBed.createComponent(InitThrowsNgDef);
      expect(() => fixture.detectChanges(), throwsStateError);
    });

    test('should not duplicate errors when used with fake async', fakeAsync(() {
      TestBed.configureTestingModule(providers: [ValueProvider(ErrorHandler, ThrowingErrorHandler())]);
      final fix = TestBed.createComponent(ThrowingNgDef);
      try {
        dispatchEvent(querySelector(fix.nativeElement, 'button')!, 'click');
        tick();
        fail('should have thrown');
      } on StateError catch (e) {
        expect(e.message, contains('thrown'));
      }
    }));

    group('errors during ApplicationRef.tick', () {
      /// Attaches a component throwing in ngOnInit to the application.
      void attachThrowingThing() {
        final appRef = TestBed.inject<ApplicationRef>(ApplicationRef);
        final host = TestBed.inject<Renderer>(Renderer).createElement('div');
        final ref = InitThrowsNgDef.create(
          renderer: appRef.renderer,
          hostElement: host,
          parentInjector: TestBed.inject<Injector>(Injector),
          errorHandler: appRef.errorHandler,
          scheduler: appRef.scheduler,
        );
        appRef.attachView(ComponentHostView(ref, null));
        ref.changeDetectorRef.markForCheck();
      }

      test('rejects whenStable future when errors happen during appRef.tick', () async {
        TestBed.configureTestingModule(providers: [ValueProvider(ErrorHandler, RecordingErrorHandler())]);
        final fixture = TestBed.createComponent(BlankNgDef);
        attachThrowingThing();
        await expectLater(fixture.whenStable(), throwsStateError);
      });

      test('can opt-out of rethrowing application errors and rejecting whenStable futures', () async {
        final handler = RecordingErrorHandler();
        TestBed.configureTestingModule(
            rethrowApplicationErrors: false, providers: [ValueProvider(ErrorHandler, handler)]);
        final fixture = TestBed.createComponent(BlankNgDef);
        attachThrowingThing();
        await expectLater(fixture.whenStable(), completes);
        expect(handler.errors, [isStateError]);
      });
    });

    group('defer', () {
      test('should return all defer blocks in the component', () async {
        final componentFixture = TestBed.createComponent(TwoDeferBlocksNgDef);
        final deferBlocks = await componentFixture.getDeferBlocks();
        expect(deferBlocks.length, 2);
      });
    });
  });

  group('ComponentFixture with zoneless', () {
    late RecordingErrorHandler errorHandler;
    setUp(() {
      errorHandler = RecordingErrorHandler();
      TestBed.configureTestingModule(providers: [ValueProvider(ErrorHandler, errorHandler)]);
    });

    test('throws errors that happen during detectChanges', () {
      final fixture = TestBed.createComponent(InitThrowsNgDef);
      expect(() => fixture.detectChanges(), throwsStateError);
    });

    test('rejects whenStable future when errors happen during detectChanges', () async {
      final fixture = TestBed.createComponent(InitThrowsNgDef);
      await expectLater(fixture.whenStable(), throwsStateError);
    });

    test('can disable checkNoChanges', () {
      final fixture = TestBed.createComponent(ChangesAfterViewCheckedNgDef);
      expect(() => fixture.detectChanges(false), returnsNormally);
      // Still throws if checkNoChanges is not disabled.
      expect(
          () => fixture.detectChanges(),
          throwsA(isA<ExpressionChangedAfterItHasBeenCheckedError>()
              .having((e) => '$e', 'message', contains('ExpressionChanged'))));
    });

    test('disallows autoDetect: false', () {
      final fixture = TestBed.createComponent(SignalThingNgDef);
      expect(() => fixture.autoDetectChanges(false), throwsStateError);
    });

    test('renders signal changes automatically', () async {
      final fixture = TestBed.createComponent(SignalThingNgDef);
      await fixture.whenStable();
      expect(textContentOf(fixture.nativeElement), '1');
      fixture.componentInstance.thing.set(2);
      expect(fixture.isStable(), isFalse);
      expect(await fixture.whenStable(), isTrue);
      expect(textContentOf(fixture.nativeElement), '2');
      expect(await fixture.whenStable(), isFalse);
    });

    test('setInput through componentRef schedules change detection', () async {
      final fixture = TestBed.createComponent(GreetingCmpNgDef);
      await fixture.whenStable();
      expect(textContentOf(fixture.nativeElement), 'Hello nobody!');
      fixture.componentInstance.name = 'input';
      fixture.componentRef.changeDetectorRef.markForCheck();
      await fixture.whenStable();
      expect(textContentOf(fixture.nativeElement), 'Hello input');
    });

    test('checkNoChanges reports changed bindings', () {
      final fixture = TestBed.createComponent(SimpleCompNgDef);
      fixture.detectChanges();
      fixture.componentInstance.simpleBinding = 'changed';
      expect(() => fixture.checkNoChanges(), throwsA(isA<ExpressionChangedAfterItHasBeenCheckedError>()));
    });

    test('destroy runs ngOnDestroy once and detaches the fixture', () {
      final fixture = TestBed.createComponent(SimpleCompNgDef);
      fixture.detectChanges();
      var destroyed = 0;
      fixture.componentRef.onDestroy(() => destroyed++);
      fixture.destroy();
      fixture.destroy();
      expect(destroyed, 1);
      expect(() => TestBed.tick(), returnsNormally);
    });

    test('whenStable waits for pending tasks', () async {
      final fixture = TestBed.createComponent(BlankNgDef);
      await fixture.whenStable();
      final tasks = TestBed.inject<PendingTasks>(PendingTasks);
      final done = Completer<void>();
      unawaited(tasks.run(() => done.future));
      expect(fixture.isStable(), isFalse);
      var stable = false;
      unawaited(fixture.whenStable().then((_) => stable = true));
      await Future<void>.delayed(Duration.zero);
      expect(stable, isFalse);
      done.complete();
      await fixture.whenStable();
      await Future<void>.delayed(Duration.zero);
      expect(stable, isTrue);
    });
  });

  group('ComponentFixture with zone change detection', () {
    setUp(() {
      TestBed.configureTestingModule(providers: [provideZoneChangeDetection()]);
    });

    test('should not auto detect changes by default', () async {
      final fixture = TestBed.createComponent(AutoDetectCompNgDef);
      expect(fixture.ngZone, isNotNull);
      expect(textContentOf(fixture.nativeElement), '');
      await fixture.whenStable();
      expect(textContentOf(fixture.nativeElement), '');
      fixture.detectChanges();
      expect(textContentOf(fixture.nativeElement), '1');
    });

    // The listener runs in the zone, which ticks once its microtasks are
    // drained (`onMicrotaskEmpty`). Zone.js drains them when the event task
    // returns, so Angular's spec expects the change synchronously; Dart
    // microtasks run after the current task (see core/zone/ng_zone.dart).
    test('should auto detect changes if autoDetectChanges is called', () async {
      final fixture = TestBed.createComponent(AutoDetectCompNgDef);
      fixture.autoDetectChanges();
      expect(textContentOf(fixture.nativeElement), '1');
      final element = fixture.debugElement.children[0];
      dispatchEvent(element.nativeElement, 'click');
      await fixture.whenStable();
      expect(fixture.isStable(), isTrue);
      expect(textContentOf(fixture.nativeElement), '11');
    });

    test('should auto detect changes if ComponentFixtureAutoDetect is provided as true', () async {
      TestBed.configureTestingModule(providers: [const ValueProvider(ComponentFixtureAutoDetect, true)]);
      final fixture = TestBed.createComponent(AutoDetectCompNgDef);
      fixture.detectChanges();
      expect(textContentOf(fixture.nativeElement), '1');
      dispatchEvent(fixture.debugElement.children[0].nativeElement, 'click');
      await fixture.whenStable();
      expect(textContentOf(fixture.nativeElement), '11');
    });

    test('the zone tick is synchronous inside fakeAsync after flushMicrotasks', fakeAsync(() {
      final fixture = TestBed.createComponent(AutoDetectCompNgDef);
      fixture.autoDetectChanges();
      dispatchEvent(fixture.debugElement.children[0].nativeElement, 'click');
      flushMicrotasks();
      expect(fixture.isStable(), isTrue);
      expect(textContentOf(fixture.nativeElement), '11');
    }));

    test('should signal through whenStable when the fixture is stable (autoDetectChanges)', () async {
      final fixture = TestBed.createComponent(AsyncCompNgDef);
      fixture.autoDetectChanges();
      expect(textContentOf(fixture.nativeElement), '1');
      dispatchEvent(fixture.debugElement.children[0].nativeElement, 'click');
      expect(textContentOf(fixture.nativeElement), '1');
      // The pending timer of the zone keeps the fixture unstable.
      expect(fixture.isStable(), isFalse);
      expect(await fixture.whenStable(), isTrue);
      expect(textContentOf(fixture.nativeElement), '11');
    });

    test('should signal through isStable when the fixture is stable (no autoDetectChanges)', () async {
      final fixture = TestBed.createComponent(AsyncCompNgDef);
      fixture.detectChanges();
      expect(textContentOf(fixture.nativeElement), '1');
      dispatchEvent(fixture.debugElement.children[0].nativeElement, 'click');
      expect(fixture.isStable(), isFalse);
      expect(await fixture.whenStable(), isTrue);
      // Not auto-detecting: the change is rendered by detectChanges only.
      expect(textContentOf(fixture.nativeElement), '1');
      fixture.detectChanges();
      expect(textContentOf(fixture.nativeElement), '11');
    });

    test('should wait for futures scheduled in the zone', () async {
      final fixture = TestBed.createComponent(AsyncFutureCompNgDef);
      fixture.autoDetectChanges();
      dispatchEvent(fixture.debugElement.children[0].nativeElement, 'click');
      await fixture.whenStable();
      expect(textContentOf(fixture.nativeElement), '11');
    });

    test('allows autoDetect: false', () {
      final fixture = TestBed.createComponent(AutoDetectCompNgDef);
      fixture.autoDetectChanges();
      fixture.autoDetectChanges(false);
      expect(textContentOf(fixture.nativeElement), '1');
      dispatchEvent(fixture.debugElement.children[0].nativeElement, 'click');
      expect(textContentOf(fixture.nativeElement), '1');
      fixture.detectChanges();
      expect(textContentOf(fixture.nativeElement), '11');
    });

    test('fakeAsync drives the zone', fakeAsync(() {
      final fixture = TestBed.createComponent(AsyncCompNgDef);
      fixture.autoDetectChanges();
      dispatchEvent(fixture.debugElement.children[0].nativeElement, 'click');
      expect(fixture.isStable(), isFalse);
      tick();
      expect(fixture.isStable(), isTrue);
      expect(textContentOf(fixture.nativeElement), '11');
    }));

    group('No NgZone', () {
      setUp(() {
        TestBed.configureTestingModule(providers: [const ValueProvider(ComponentFixtureNoNgZone, true)]);
      });

      test('has no ngZone and still detects changes', () {
        final fixture = TestBed.createComponent(SimpleCompNgDef);
        expect(fixture.ngZone, isNull);
        fixture.detectChanges();
        expect(textContentOf(fixture.nativeElement), 'Original Simple');
      });
    });
  });
}
