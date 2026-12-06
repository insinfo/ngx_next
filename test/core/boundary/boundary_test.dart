// Port of angular/packages/core/test/render3/error_boundary_spec.ts (error
// interception by `onError` and `@boundary` blocks), plus ngx specs of
// listener errors, boundaries in `@for` and the scope of the blocks.
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

/// `@defer` triggers fire with browser semantics (the server platform never
/// triggers them).
const browser = ValueProvider(PLATFORM_ID, 'browser');

/// Records the errors instead of printing them.
class RecordingErrorHandler extends ErrorHandler {
  final errors = <Object>[];
  final viewErrors = <(Object, ErrorDetails)>[];

  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors.add(error);

  @override
  void onViewError(Object error, ErrorDetails details) => viewErrors.add((error, details));
}

/// Handles the errors with [handleError] only (Angular's handlers without
/// `onViewError`).
class HandleErrorOnly extends ErrorHandler {
  HandleErrorOnly(this.onError);
  final void Function(Object error) onError;

  @override
  void handleError(Object error, [StackTrace? stackTrace]) => onError(error);
}

/// Writes the errors to a signal.
class SignalWritingErrorHandler extends ErrorHandler {
  final errors = signal(<Object>[]);

  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors.update((list) => [...list, error]);
}

/// The text of [fixture], whitespace collapsed.
String text(ComponentFixture<Object?> fixture) =>
    textContentOf(fixture.nativeElement).replaceAll(RegExp(r'\s+'), ' ').trim();

/// Port of `waitFor` (@angular/private/testing): retries [check] until it
/// passes, running timers and microtasks in between.
Future<void> waitFor(void Function() check, {Duration timeout = const Duration(seconds: 2)}) async {
  final deadline = DateTime.now().add(timeout);
  while (true) {
    try {
      check();
      return;
    } catch (_) {
      if (DateTime.now().isAfter(deadline)) rethrow;
    }
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

void click(ComponentFixture<Object?> fixture, String selector) =>
    dispatchEvent(querySelector(fixture.nativeElement, selector)!, 'click');

void main() {
  registerTestBedHooks(setUp, tearDown);

  /// A quiet application error handler (Angular's default one logs the
  /// errors caught by boundaries to the console).
  late RecordingErrorHandler handler;
  setUp(() {
    handler = RecordingErrorHandler();
    TestBed.configureTestingModule(providers: [browser, ValueProvider(ErrorHandler, handler)]);
  });

  group('Error Boundary Runtime Interception', () {
    test('should intercept errors using createComponent onError', () async {
      Object? interceptedError;
      final fixture = TestBed.createComponent(VcHostNgDef);
      await fixture.whenStable();

      final envInjector = TestBed.inject<EnvironmentInjector>(EnvironmentInjector);
      fixture.componentInstance.vc.createComponent(ThrowingComponentNgDef,
          environmentInjector: envInjector, onError: (e, _) => interceptedError = e);

      // `createComponent` doesn't run CD by default.
      expect(() => fixture.detectChanges(), returnsNormally);
      expect(interceptedError, isA<TestError>());
      expect('$interceptedError', 'Component Error');
    });

    test('should intercept errors using createEmbeddedView onError', () async {
      Object? interceptedError;
      final fixture = TestBed.createComponent(TemplateVcHostNgDef);
      await fixture.whenStable();

      final host = fixture.componentInstance;
      host.vc.createEmbeddedView(host.tpl, null, onError: (e, _) => interceptedError = e);

      expect(() => fixture.detectChanges(), returnsNormally);
      expect(interceptedError, isA<TestError>());
      expect('$interceptedError', 'Template Error');
    });

    test('should intercept errors thrown during component creation (e.g. ngOnInit)', () async {
      Object? interceptedError;
      final fixture = TestBed.createComponent(VcHostNgDef);
      await fixture.whenStable();

      final envInjector = TestBed.inject<EnvironmentInjector>(EnvironmentInjector);
      fixture.componentInstance.vc.createComponent(ThrowingInitComponentNgDef,
          environmentInjector: envInjector, onError: (e, _) => interceptedError = e);

      expect(() => fixture.detectChanges(), returnsNormally);
      expect('$interceptedError', 'Init Error');
    });

    test('should NOT intercept errors thrown during component constructor via createComponent', () async {
      Object? interceptedError;
      final fixture = TestBed.createComponent(VcHostNgDef);
      await fixture.whenStable();

      final envInjector = TestBed.inject<EnvironmentInjector>(EnvironmentInjector);
      expect(
        () => fixture.componentInstance.vc.createComponent(ThrowingConstructorComponentNgDef,
            environmentInjector: envInjector, onError: (e, _) => interceptedError = e),
        throwsA(isA<TestError>().having((e) => e.message, 'message', 'Constructor Error')),
      );
      expect(interceptedError, isNull);
    });

    test('should propagate errors thrown by an onError handler up the tree', () async {
      Object? topError;
      final fixture = TestBed.createComponent(VcHostNgDef);
      await fixture.whenStable();

      final middleRef = fixture.componentInstance.vc.createComponent(VcHostNgDef, onError: (e, _) => topError = e);
      await fixture.whenStable();

      middleRef.instance.vc.createComponent(ThrowChildNgDef, onError: (e, _) => throw TestError('Secondary Error'));

      expect(() => fixture.detectChanges(), returnsNormally);
      expect(topError, isA<TestError>());
      expect('$topError', 'Secondary Error');
    });

    test('should wrap non-Error exceptions in ErrorBoundaryWrappedError when used programmatically via '
        'createComponent', () async {
      Object? capturedError;
      final fixture = TestBed.createComponent(VcHostNgDef);
      await fixture.whenStable();

      fixture.componentInstance.vc.createComponent(ThrowingStringComponentNgDef, onError: (e, _) => capturedError = e);

      expect(() => fixture.detectChanges(), returnsNormally);
      expect(capturedError, isA<ErrorBoundaryWrappedError>());
      final wrapped = capturedError! as ErrorBoundaryWrappedError;
      expect(wrapped.message,
          contains("Error boundary caught an error that's not an Error instance: This is a string error"));
      expect(wrapped.cause, 'This is a string error');
    });

    test('should populate ErrorDetails correctly when caught by programmatic onError', () async {
      ErrorDetails? capturedDetails;
      final fixture = TestBed.createComponent(VcHostNgDef);
      await fixture.whenStable();

      void onErrorHandler(Object e, ErrorDetails details) => capturedDetails = details;
      fixture.componentInstance.vc.createComponent(ThrowingComponentNgDef, onError: onErrorHandler);

      expect(() => fixture.detectChanges(), returnsNormally);
      expect(capturedDetails, isNotNull);
      expect(capturedDetails!.declarationInstance, isA<ThrowingComponent>());
      expect(capturedDetails!.declarationType, ThrowingComponent);
      expect(capturedDetails!.caughtBy, same(onErrorHandler));
      expect(capturedDetails!.boundary, isNull);
      expect(capturedDetails!.stackTrace, isNotNull);
    });

    test('should catch errors from lazily loaded components', () async {
      TestBed.configureTestingModule(deferBlockBehavior: DeferBlockBehavior.manual);
      final fixture = TestBed.createComponent(AppDeferTestNgDef);
      await fixture.whenStable();

      fixture.componentInstance.isVisible.set(true);
      await fixture.whenStable();

      final deferBlocks = await fixture.getDeferBlocks();
      await deferBlocks[0].render(DeferBlockState.complete);

      expect(text(fixture), contains('Fallback: Child Error'));
    });

    test('does not support catching errors from projected content', () {
      final fixture = TestBed.createComponent(ProjectedAppNgDef);
      expect(() => fixture.detectChanges(), throwsA(isA<TestError>()));
    });

    test('should catch errors from projected content when the boundary wraps the receiving component', () async {
      final fixture = TestBed.createComponent(WrapsReceivingAppNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Fallback: Projected Error'));
      expect(querySelectorAll(fixture.nativeElement, 'plain-wrapper'), isEmpty);
    });

    test('should support nested boundaries and fallback cascading', () async {
      final fixture = TestBed.createComponent(NestedHostNgDef);
      await fixture.whenStable();

      // Trigger the inner component to throw.
      fixture.componentInstance.show.set(true);
      await fixture.whenStable();

      // The inner boundary catches it.
      expect(text(fixture), contains('Inner Fallback'));
      expect(text(fixture), isNot(contains('Outer Fallback')));

      // The inner boundary's error block now throws, the outer one catches it.
      fixture.componentInstance.shouldInnerThrow.set(true);
      await fixture.whenStable();

      expect(text(fixture), contains('Outer Fallback'));
      expect(text(fixture), isNot(contains('Inner Fallback')));
    });

    test('should catch errors from dynamically inserted components (ViewContainerRef)', () async {
      final fixture = TestBed.createComponent(VcrBoundaryHostNgDef);
      await fixture.whenStable();

      fixture.componentInstance.vcr!.createComponent(DynamicThrowComponentNgDef);
      await fixture.whenStable();

      expect(text(fixture), contains('Fallback'));
    });

    test('should catch errors thrown during @for loop evaluation', () async {
      final fixture = TestBed.createComponent(ForHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('1'));

      fixture.componentInstance.items.set([1, 2, 3]);
      await fixture.whenStable();
      expect(text(fixture), contains('Fallback'));
    });
  });

  group('@boundary runtime instructions', () {
    test('should intercept errors thrown during component constructor', () async {
      final fixture = TestBed.createComponent(CtorHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Error: Ctor Error'));
      expect(text(fixture), isNot(contains('Main Content')));
    });

    test('should intercept errors during the update phase (lifecycle hook)', () async {
      final fixture = TestBed.createComponent(HookHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Main Content'));

      fixture.componentInstance.triggerError.set(true);
      await fixture.whenStable();
      expect(text(fixture), contains('Error: Hook Error'));
    });

    test('should intercept errors during the update phase (template binding)', () async {
      final fixture = TestBed.createComponent(BindingHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Main Content'));

      fixture.componentInstance.doThrow.set(true);
      await fixture.whenStable();
      expect(text(fixture), contains('Error: Binding Error'));
    });

    test('should intercept errors from child view created during update', () async {
      final fixture = TestBed.createComponent(ChildViewHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Main Content'));

      fixture.componentInstance.showChild.set(true);
      await fixture.whenStable();
      expect(text(fixture), contains('Error: Ctor Error'));
    });

    test('should not intercept errors originating from the error block', () async {
      Object? topError;
      TestBed.configureTestingModule(
        providers: [ValueProvider(ErrorHandler, HandleErrorOnly((e) => topError = e))],
        rethrowApplicationErrors: false,
      );
      final fixture = TestBed.createComponent(ErrorBlockThrowsHostNgDef);
      await fixture.whenStable();

      fixture.componentInstance.doThrow.set(true);
      await fixture.whenStable();

      expect(topError, isNotNull);
      expect('$topError', 'Secondary Error');
    });

    test('should support reset() mechanics in @error block', () async {
      capturedReset = null;
      final fixture = TestBed.createComponent(ResetHostNgDef);
      await fixture.whenStable();

      // Initially in the error state.
      expect(text(fixture), contains('Error Content'));
      expect(capturedReset, isNotNull);

      // Fix the state that caused the error, then reset (tearable).
      fixture.componentInstance.doThrow.set(false);
      capturedReset!();

      // Change detection triggered by markViewForRefresh.
      await fixture.whenStable();
      expect(text(fixture), contains('Main Content'));
    });

    test('should support full aliasing in @error block via compiler', () async {
      final fixture = TestBed.createComponent(AliasResetHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Error: Binding Error'));

      fixture.componentInstance.doThrow.set(false);
      click(fixture, 'button');
      await fixture.whenStable();
      expect(text(fixture), contains('Main Content'));
    });

    test(r'should support calling referencing $reset', () async {
      TestBed.configureTestingModule(rethrowApplicationErrors: false);
      final fixture = TestBed.createComponent(ImplicitResetHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Error: Binding Error'));

      fixture.componentInstance.doThrow.set(false);
      click(fixture, 'button');
      await fixture.whenStable();
      expect(text(fixture), contains('Main Content'));
    });

    test(r'should support referencing $error directly', () async {
      final fixture = TestBed.createComponent(DirectErrorHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Error: Binding Error'));
    });

    test(r'should support tearing $reset and calling it asynchronously', () async {
      capturedReset = null;
      final fixture = TestBed.createComponent(ResetHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Error Content'));

      fixture.componentInstance.doThrow.set(false);
      final reset = capturedReset!;
      Timer.run(reset);

      await Future<void>.delayed(const Duration(milliseconds: 10));
      await fixture.whenStable();
      expect(text(fixture), contains('Main Content'));
    });

    test('should support multiple @error blocks with when conditions', () async {
      final fixture = TestBed.createComponent(MultipleErrorHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Chart Error: Chart Failed'));

      // Reset to clear the error, with the state fixed.
      click(fixture, '#reset-chart');
      fixture.componentInstance.doThrow.set(false);
      await fixture.whenStable();
      expect(text(fixture), contains('Main Content'));

      // Another error type selects the unconditional block.
      fixture.componentInstance.errorToThrow = TestError('Generic Failed');
      fixture.componentInstance.doThrow.set(true);
      await fixture.whenStable();
      expect(text(fixture), contains('Generic Error: Generic Failed'));
    });

    test('should fall through and rethrow if no @error block matches', () {
      final fixture = TestBed.createComponent(FallThroughHostNgDef);
      expect(
        () => fixture.detectChanges(),
        throwsA(isA<BoundaryError>()
            .having((e) => e.message, 'message', contains('Unhandled error in @boundary fell through'))
            .having((e) => '${e.cause}', 'cause', 'Generic Failed')),
      );
    });

    test('should intercept errors thrown inside an effect', () async {
      final fixture = TestBed.createComponent(EffectHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Error: Effect Error'));
    });

    test('should intercept errors thrown inside an effect on a subsequent targeted update when no template is dirty',
        () async {
      targetedEffectThrows.set(false);
      final fixture = TestBed.createComponent(TargetedEffectHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Main Content'));

      targetedEffectThrows.set(true);
      await fixture.whenStable();
      expect(text(fixture), contains('Error: Targeted Effect Error'));
      expect(text(fixture), isNot(contains('Main Content')));
      targetedEffectThrows.set(false);
    });

    test('should invoke onError outside of a reactive context', () async {
      Object? interceptedError;
      final fixture = TestBed.createComponent(VcHostNgDef);
      await fixture.whenStable();

      final ref = fixture.componentInstance.vc.createComponent(ThrowingComponentNgDef, onError: (e, _) {
        interceptedError = e;
        // Creating an effect inside onError does not throw NG0602.
        final effectRef = effect((_) {}, manualCleanup: true);
        effectRef.destroy();
      });
      expect(ref, isNotNull);
      await fixture.whenStable();
      expect('$interceptedError', 'Component Error');
    });

    test('should continue traversing healthy dirty children when a view effect error is caught by onError', () async {
      parentEffectThrows.set(false);
      healthyChildText.set('initial');
      Object? interceptedError;
      final fixture = TestBed.createComponent(VcHostNgDef);
      await fixture.whenStable();

      fixture.componentInstance.vc.createComponent(ParentWithEffectNgDef, onError: (e, _) => interceptedError = e);
      await fixture.whenStable();
      expect(textContentOf(fixture.nativeElement), 'initial');

      parentEffectThrows.set(true);
      healthyChildText.set('updated');
      await fixture.whenStable();
      expect('$interceptedError', 'Parent Effect Error');
      expect(textContentOf(fixture.nativeElement), 'updated');
      parentEffectThrows.set(false);
    });

    test('should populate ErrorDetails correctly when caught by @boundary and handled by ErrorHandler.onViewError',
        () async {
      final fixture = TestBed.createComponent(OnViewErrorHostNgDef);
      await fixture.whenStable();

      expect(handler.viewErrors, hasLength(1));
      final (error, details) = handler.viewErrors.single;
      expect('$error', 'Test Error');
      expect(details.declarationInstance, isA<Throwing>());
      expect(details.declarationType, Throwing);
      expect(details.boundary, isNotNull);
      expect(details.boundary!.type, OnViewErrorHost);
      expect(details.boundary!.reset, isA<void Function()>());
      expect(handler.errors, isEmpty);
      expect(text(fixture), 'Fallback');
    });

    test('should allow signal writes in ErrorHandler and view queries when a view inside @boundary throws', () async {
      final signalHandler = SignalWritingErrorHandler();
      TestBed.configureTestingModule(providers: [ValueProvider(ErrorHandler, signalHandler)]);
      final fixture = TestBed.createComponent(SignalWritingAppNgDef);
      await fixture.whenStable();

      // The error was caught and the @error block rendered.
      expect(text(fixture), contains('original'));
      // The handler wrote to its signal.
      expect(signalHandler.errors(), hasLength(1));
      expect('${signalHandler.errors()[0]}', 'original');
      expect(fixture.componentInstance.anchor(), isNotNull);
    });

    test(r'should catch constructor errors from @defer (on immediate) and support $reset()', () async {
      widgetShouldThrow = true;
      final fixture = TestBed.createComponent(OuterImmediateNgDef);
      await waitFor(() => expect(text(fixture), contains('Widget unavailable: Widget initialization failed')));
      expect(querySelector(fixture.nativeElement, '#retry'), isNotNull);

      // Retry while still throwing (synchronous defer render: the
      // dependencies are already loaded).
      click(fixture, '#retry');
      await fixture.whenStable();
      expect(text(fixture), contains('Widget unavailable: Widget initialization failed'));
      expect(querySelector(fixture.nativeElement, '#retry'), isNotNull);

      // Retry after fixing the failure condition.
      widgetShouldThrow = false;
      click(fixture, '#retry');
      await fixture.whenStable();
      expect(text(fixture), contains('Widget ready'));
      expect(querySelector(fixture.nativeElement, '.fallback'), isNull);
    });

    test('should catch constructor errors from @defer (when condition)', () async {
      final fixture = TestBed.createComponent(DeferWhenHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Placeholder'));

      fixture.componentInstance.show.set(true);
      await waitFor(() => expect(text(fixture), contains('Fallback: Deferred widget failed')));
      expect(text(fixture), isNot(contains('Placeholder')));
    });

    test('should catch constructor errors from @defer @placeholder block and abort sibling creation', () async {
      siblingCreated = false;
      final fixture = TestBed.createComponent(PlaceholderThrowsHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Fallback: Placeholder failed'));
      expect(siblingCreated, isFalse);
    });

    test('should abort refreshView when @defer (when) throws synchronously during update', () async {
      updateSiblingInitialized = false;
      final fixture = TestBed.createComponent(WhenPlaceholderThrowsHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Fallback: When placeholder failed'));
      expect(updateSiblingInitialized, isFalse);
    });

    test('should invoke ErrorHandler.onViewError with boundary details for constructor errors inside @defer',
        () async {
      final fixture = TestBed.createComponent(DeferOnViewErrorHostNgDef);
      await waitFor(() => expect(text(fixture), contains('Fallback: Deferred ctor error')));
      final (error, details) = handler.viewErrors.single;
      expect('$error', 'Deferred ctor error');
      expect(details.boundary?.type, DeferOnViewErrorHost);
      expect(details.boundary?.reset, isNotNull);
    });

    test('should catch constructor errors from @defer in the nearest nested @boundary', () async {
      final fixture = TestBed.createComponent(NestedDeferHostNgDef);
      await waitFor(() => expect(text(fixture), contains('Inner fallback: Nested defer failure')));
      expect(text(fixture), isNot(contains('Outer fallback')));
    });

    test('should catch constructor errors from @defer when rendered via DeferBlockBehavior.Manual', () async {
      TestBed.configureTestingModule(deferBlockBehavior: DeferBlockBehavior.manual);
      final fixture = TestBed.createComponent(ManualDeferHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Placeholder'));

      final [deferBlock] = await fixture.getDeferBlocks();
      await deferBlock.render(DeferBlockState.complete);
      await fixture.whenStable();
      expect(text(fixture), contains('Fallback: Manual defer failure'));
    });

    test('should intercept constructor errors from @defer using programmatic createComponent onError', () async {
      Object? interceptedError;
      final fixture = TestBed.createComponent(VcHostNgDef);
      await fixture.whenStable();

      fixture.componentInstance.vc.createComponent(DeferHostNgDef, onError: (e, _) => interceptedError = e);
      await waitFor(() => expect(interceptedError, isA<TestError>()));
      expect('$interceptedError', 'Programmatic defer failure');
    });
  });

  group('ngx', () {
    test('listener errors go to the ErrorHandler, not to the boundary', () async {
      TestBed.configureTestingModule(rethrowApplicationErrors: false);
      final fixture = TestBed.createComponent(ListenerHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), contains('Main Content'));

      click(fixture, '#boom');
      await fixture.whenStable();
      expect(handler.errors.map((e) => '$e'), ['Listener Error']);
      expect(handler.viewErrors, isEmpty);
      expect(text(fixture), contains('Main Content'));
      expect(text(fixture), isNot(contains('Fallback')));
    });

    test('each @boundary instance in an @for has its own state', () async {
      final fixture = TestBed.createComponent(BoundaryInForHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), 'ok 1 failed 2 ok 3');

      // A reset retries one instance only.
      fixture.componentInstance.failing.set({3});
      await fixture.whenStable();
      expect(text(fixture), 'ok 1 failed 2 failed 3');

      fixture.componentInstance.items.set([1, 3, 4]);
      await fixture.whenStable();
      expect(text(fixture), 'ok 1 failed 3 ok 4');
    });

    test(r'@let, references and nested control flow in the blocks; $reset retries', () async {
      final fixture = TestBed.createComponent(ScopedHostNgDef);
      await fixture.whenStable();
      expect(text(fixture), 'v');

      fixture.componentInstance.fail.set(true);
      await fixture.whenStable();
      expect(text(fixture), 'scoped');

      fixture.componentInstance.show.set(false);
      await fixture.whenStable();
      expect(text(fixture), '');

      fixture.componentInstance.show.set(true);
      await fixture.whenStable();
      fixture.componentInstance.fail.set(false);
      click(fixture, 'i');
      await fixture.whenStable();
      expect(text(fixture), 'v');
    });

    test('detectChanges renders the @error block of an update error in the same call', () async {
      final fixture = TestBed.createComponent(BindingHostNgDef);
      fixture.detectChanges();
      expect(text(fixture), 'Main Content');
      fixture.componentInstance.doThrow.set(true);
      fixture.detectChanges();
      expect(text(fixture), 'Error: Binding Error');
    });
  });
}
