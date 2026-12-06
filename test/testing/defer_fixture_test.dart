// Port of angular/packages/core/test/defer_fixture_spec.ts, plus fakeAsync
// specs of `@defer` timing (`minimum` / `after`) in playthrough mode.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

/// `@defer` triggers fire with browser semantics (the server platform never
/// triggers them).
const browser = [ValueProvider(PLATFORM_ID, 'browser')];

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('DeferFixture', () {
    test('should start in manual behavior mode', () async {
      TestBed.configureTestingModule(
        providers: browser,
        deferBlockBehavior: DeferBlockBehavior.manual,
        teardown: const ModuleTeardownOptions(destroyAfterEach: true),
      );
      final componentFixture = TestBed.createComponent(DeferImmediateNgDef);
      await componentFixture.whenStable();
      expect(querySelectorAll(componentFixture.nativeElement, '.more'), isEmpty);
    });

    test('should defer load immediately on playthrough', () async {
      TestBed.configureTestingModule(providers: browser);
      final componentFixture = TestBed.createComponent(DeferWhenNgDef);
      final el = componentFixture.nativeElement;
      componentFixture.detectChanges();
      expect(querySelectorAll(el, '.more'), isEmpty);

      componentFixture.componentInstance.shouldLoad = true;
      componentFixture.detectChanges();
      await componentFixture.whenStable(); // Loading of the dependencies.
      expect(querySelector(el, '.more'), isNotNull);
    });

    test('should not defer load immediately when set to manual', () async {
      TestBed.configureTestingModule(providers: browser, deferBlockBehavior: DeferBlockBehavior.manual);
      final componentFixture = TestBed.createComponent(DeferWhenNgDef);
      final el = componentFixture.nativeElement;
      componentFixture.detectChanges();
      expect(querySelectorAll(el, '.more'), isEmpty);

      componentFixture.componentInstance.shouldLoad = true;
      componentFixture.detectChanges();
      await componentFixture.whenStable();
      expect(querySelectorAll(el, '.more'), isEmpty);
    });

    test('should render a completed defer state', () async {
      TestBed.configureTestingModule(providers: browser, deferBlockBehavior: DeferBlockBehavior.manual);
      final componentFixture = TestBed.createComponent(DeferImmediateNgDef);
      componentFixture.detectChanges();
      final deferBlock = (await componentFixture.getDeferBlocks())[0];
      await deferBlock.render(DeferBlockState.complete);
      expect(querySelector(componentFixture.nativeElement, '.more'), isNotNull);
      expect(deferBlock.state, DeferBlockState.complete);
    });

    test('should not wait forever if application is unstable for a long time', () async {
      TestBed.configureTestingModule(providers: browser, deferBlockBehavior: DeferBlockBehavior.manual);
      final componentFixture = TestBed.createComponent(DeferUnstableNgDef);
      componentFixture.detectChanges();
      final deferBlock = (await componentFixture.getDeferBlocks())[0];
      await deferBlock.render(DeferBlockState.complete);
      expect(querySelector(componentFixture.nativeElement, '.more'), isNotNull);
      expect(componentFixture.isStable(), isFalse);
    });

    test('should work with templates that have local refs', () async {
      TestBed.configureTestingModule(providers: browser, deferBlockBehavior: DeferBlockBehavior.manual);
      final componentFixture = TestBed.createComponent(DeferWithLocalRefsNgDef);
      componentFixture.detectChanges();
      final deferBlock = (await componentFixture.getDeferBlocks())[0];
      await deferBlock.render(DeferBlockState.complete);
      expect(querySelector(componentFixture.nativeElement, '.more'), isNotNull);
    });

    test('should render a placeholder defer state', () async {
      TestBed.configureTestingModule(providers: browser, deferBlockBehavior: DeferBlockBehavior.manual);
      final componentFixture = TestBed.createComponent(DeferPlaceholderNgDef);
      componentFixture.detectChanges();
      final deferBlock = (await componentFixture.getDeferBlocks())[0];
      final el = componentFixture.nativeElement;
      await deferBlock.render(DeferBlockState.placeholder);
      expect(querySelectorAll(el, '.more'), isEmpty);
      final phContent = querySelector(el, '.ph');
      expect(phContent, isNotNull);
      expect(textContentOf(phContent!), 'This is placeholder content');
    });

    test('should render a loading defer state', () async {
      TestBed.configureTestingModule(providers: browser, deferBlockBehavior: DeferBlockBehavior.manual);
      final componentFixture = TestBed.createComponent(DeferLoadingNgDef);
      componentFixture.detectChanges();
      final deferBlock = (await componentFixture.getDeferBlocks())[0];
      final el = componentFixture.nativeElement;
      await deferBlock.render(DeferBlockState.loading);
      expect(querySelectorAll(el, '.more'), isEmpty);
      final loadingContent = querySelector(el, '.loading');
      expect(loadingContent, isNotNull);
      expect(textContentOf(loadingContent!), 'Loading...');
    });

    test('should render an error defer state', () async {
      TestBed.configureTestingModule(providers: browser, deferBlockBehavior: DeferBlockBehavior.manual);
      final componentFixture = TestBed.createComponent(DeferErrorNgDef);
      componentFixture.detectChanges();
      final deferBlock = (await componentFixture.getDeferBlocks())[0];
      final el = componentFixture.nativeElement;
      await deferBlock.render(DeferBlockState.error);
      expect(querySelectorAll(el, '.more'), isEmpty);
      final errContent = querySelector(el, '.error');
      expect(errContent, isNotNull);
      expect(textContentOf(errContent!), 'Flagrant Error!');
    });

    test('should throw when rendering a template that does not exist', () async {
      TestBed.configureTestingModule(providers: browser, deferBlockBehavior: DeferBlockBehavior.manual);
      final componentFixture = TestBed.createComponent(DeferImmediateNgDef);
      componentFixture.detectChanges();
      final deferBlock = (await componentFixture.getDeferBlocks())[0];
      await expectLater(
          deferBlock.render(DeferBlockState.placeholder),
          throwsA(isA<StateError>().having(
              (e) => e.message,
              'message',
              'Tried to render this defer block in the `Placeholder` state, but there was no '
                  '@placeholder block defined in a template.')));
    });

    test('should transition between states when `after` and `minimum` are used', () async {
      TestBed.configureTestingModule(providers: browser, deferBlockBehavior: DeferBlockBehavior.manual);
      final componentFixture = TestBed.createComponent(DeferTimingNgDef);
      componentFixture.detectChanges();
      final deferBlock = (await componentFixture.getDeferBlocks())[0];

      await deferBlock.render(DeferBlockState.placeholder);
      expect(outerHtmlOf(componentFixture.nativeElement), contains('Placeholder'));

      await deferBlock.render(DeferBlockState.loading);
      expect(outerHtmlOf(componentFixture.nativeElement), contains('Loading'));

      await deferBlock.render(DeferBlockState.complete);
      expect(outerHtmlOf(componentFixture.nativeElement), contains('Main'));
    });

    test('should get child defer blocks', () async {
      TestBed.configureTestingModule(providers: browser);
      final componentFixture = TestBed.createComponent(NestedDeferNgDef);
      componentFixture.detectChanges();
      final deferBlock = (await componentFixture.getDeferBlocks())[0];
      await deferBlock.render(DeferBlockState.complete);
      final fixtures = await deferBlock.getDeferBlocks();
      expect(fixtures.length, 1);
    });

    test('should resolve defer blocks in components that inject ViewContainerRef',
        skip: 'TODO(core): root components cannot inject ViewContainerRef yet (their host element has no '
            'declaring view when the instance is created).', () async {
      TestBed.configureTestingModule(deferBlockBehavior: DeferBlockBehavior.manual);
      final fixture = TestBed.createComponent(DeferWithViewContainerRefNgDef);
      fixture.detectChanges();
      final deferBlocks = await fixture.getDeferBlocks();
      expect(deferBlocks.length, 1);
      expect(fixture.componentInstance.viewContainerRef, isNotNull);
    });
  });

  group('@defer timing with fakeAsync', () {
    test('playthrough: timer trigger, placeholder minimum and loading minimum', fakeAsync(() {
      TestBed.configureTestingModule(providers: browser);
      final fixture = TestBed.createComponent(DeferTimerNgDef);
      fixture.detectChanges();
      String text() => textContentOf(fixture.nativeElement).trim();
      expect(text(), 'waiting');

      tick(99);
      expect(text(), 'waiting');
      // The timer fires at 100ms, after the placeholder's 50ms minimum:
      // @loading renders and stays for its 30ms minimum, although the
      // dependencies load in a microtask.
      tick(1);
      expect(text(), 'loading');
      tick(29);
      expect(text(), 'loading');
      tick(1);
      expect(text(), 'done');
    }));

    test('loading `after` skips @loading when the dependencies load fast', fakeAsync(() {
      TestBed.configureTestingModule(providers: browser);
      final fixture = TestBed.createComponent(DeferTimingNgDef);
      fixture.detectChanges();
      flushMicrotasks();
      expect(textContentOf(fixture.nativeElement).trim(), 'Main content');
    }));
  });
}
