// Port of the error boundary specs of
// angular/packages/router/test/directives/router_outlet.spec.ts. The specs
// with resources belong to `withRouterResources`, which is not ported yet.
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';
import 'package:ngx_next/router_testing.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/src/router/router_library.dart' show resetMissingErrorBoundariesWarning;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);
  setUp(() {
    Spec.reset();
    resetMissingErrorBoundariesWarning();
  });

  void configure(List<Route> routes, {List<RouterFeature>? features, List<Object> providers = const []}) =>
      TestBed.configureTestingModule(providers: [
        ...providers,
        provideRouter(routes, features ?? [withErrorBoundaries()]),
      ]);

  String text(RouterTestingHarness harness) => (harness.routeNativeElement! as SElement).textContent;

  Future<RouterTestingHarness> open(String url) async {
    final harness = await RouterTestingHarness.create();
    await harness.navigateByUrl<Object?>(url);
    await harness.fixture.whenStable();
    return harness;
  }

  Future<String> openInBoundary(String url) async {
    final fixture = TestBed.createComponent(BoundaryCmpNgDef);
    await fixture.whenStable();
    await TestBed.inject<Router>(Router).navigateByUrl(url);
    await fixture.whenStable();
    return (fixture.nativeElement as SElement).textContent;
  }

  group('errorComponent', () {
    test('is rendered with the error when the component throws in ngOnInit', () async {
      Spec.onInit = () => Exception('Rendering Failed');
      configure([Route(path: 'test', component: FlakyCmpNgDef, errorComponent: ErrorCmpNgDef)]);
      expect(text(await open('/test')), 'Error caught: Exception: Rendering Failed');
    });

    test('is rendered when the constructor of the component throws', () async {
      Spec.onCreate = () => Exception('Creation Failure');
      configure([Route(path: 'test', component: FlakyCmpNgDef, errorComponent: ErrorCmpNgDef)]);
      expect(text(await open('/test')), 'Error caught: Exception: Creation Failure');
    });

    test('does not need an error input', () async {
      Spec.onInit = () => Exception('x');
      configure([Route(path: 'test', component: FlakyCmpNgDef, errorComponent: StaticErrorCmpNgDef)]);
      expect(text(await open('/test')), 'Static Fallback');
    });

    test('is rendered without the error when the type of its input does not accept it', () async {
      configure([Route(path: 'test', component: FlakyCmpNgDef, errorComponent: TypedErrorCmpNgDef)]);
      Spec.onInit = () => const FormatException('bad');
      final harness = await open('/test');
      expect(text(harness), 'Typed error: bad');
      Spec.onInit = () => Exception('other');
      await harness.navigateByUrl<Object?>('/test?again=1');
      await TestBed.inject<Router>(Router)
          .navigateByUrl('/test?again=2', const NavigationBehaviorOptions(onSameUrlNavigation: OnSameUrlNavigation.reload));
      await harness.fixture.whenStable();
      expect(text(harness), 'Typed error: ');
    });

    test('defaults to defaultErrorComponent', () async {
      Spec.onInit = () => Exception('Unhandled');
      configure([
        Route(path: 'test', component: FlakyCmpNgDef)
      ], features: [
        withErrorBoundaries(ErrorBoundaryOptions(defaultErrorComponent: ErrorCmpNgDef)),
      ]);
      expect(text(await open('/test')), 'Error caught: Exception: Unhandled');
    });

    test('can inject the RouterOutlet', () async {
      Spec.onInit = () => Exception('Initial Failure');
      configure([Route(path: 'test', component: FlakyCmpNgDef, errorComponent: OutletErrorCmpNgDef)]);
      expect(text(await open('/test')), 'Failed: Exception: Initial Failure');
      expect(Spec.outlet!.component, same(Spec.errorComponent));
    });

    test('gets the caught error rather than route params, data and resolvers named error', () async {
      Spec.onInit = () => Exception('Real');
      configure([
        Route(
          path: 'items/:id/:error',
          component: FlakyCmpNgDef,
          errorComponent: CollidingErrorCmpNgDef,
          data: {'error': 'static', 'title': 'My Title'},
          resolve: {'error': (ActivatedRouteSnapshot _, RouterStateSnapshot __) => 'resolved'},
        )
      ], features: [
        withErrorBoundaries(),
        withComponentInputBinding(),
      ]);
      expect(text(await open('/items/999/param?error=query')), 'Exception: Real|999|My Title');
    });

    test('runs the canDeactivate guards with the error component', () async {
      var allow = false;
      final components = <Object?>[];
      Spec.onInit = () => Exception('Crash');
      configure([
        Route(path: 'home', component: DestinationCmpNgDef),
        Route(path: 'editor', component: FlakyCmpNgDef, errorComponent: StaticErrorCmpNgDef, canDeactivate: [
          (Object? component, ActivatedRouteSnapshot _, RouterStateSnapshot __, RouterStateSnapshot ___) {
            components.add(component);
            return allow;
          }
        ]),
      ]);
      final harness = await open('/editor');
      final router = TestBed.inject<Router>(Router);
      expect(await router.navigateByUrl('/home'), false);
      expect(components, [isA<StaticErrorCmp>()]);
      expect(text(harness), 'Static Fallback');
      allow = true;
      expect(await router.navigateByUrl('/home'), true);
      expect(components, hasLength(2));
      await harness.fixture.whenStable();
      expect(text(harness), 'Destination Reached');
    });

    test('is replaced when navigating to the same route with other parameters', () async {
      configure([
        Route(path: 'product/:id', component: FlakyCmpNgDef, errorComponent: StaticErrorCmpNgDef)
      ], features: [
        withErrorBoundaries(),
        withComponentInputBinding(),
      ]);
      Spec.onCreate = () => Exception('Crash on 1');
      final harness = await open('/product/1');
      expect((text(harness), Spec.created), ('Static Fallback', 1));
      Spec.onCreate = null;
      await harness.navigateByUrl<Object?>('/product/2');
      expect((text(harness), Spec.created), ('Primary Content', 2));
      // Without an error the component is reused.
      await harness.navigateByUrl<Object?>('/product/3');
      expect((text(harness), Spec.created), ('Primary Content', 2));
    });

    test('is not emitted by the outputs of the outlet', () async {
      Spec.onCreate = () => Exception('Crash');
      configure([
        Route(path: 'product/:id', component: FlakyCmpNgDef, errorComponent: StaticErrorCmpNgDef),
        Route(path: 'other', component: DestinationCmpNgDef),
      ]);
      final fixture = TestBed.createComponent(EventsCmpNgDef)..detectChanges();
      final router = TestBed.inject<Router>(Router);
      await router.navigateByUrl('/product/1');
      fixture.detectChanges();
      expect((fixture.nativeElement as SElement).textContent, 'Static Fallback');
      expect(fixture.componentInstance.activated, isEmpty);
      await router.navigateByUrl('/other');
      fixture.detectChanges();
      expect(fixture.componentInstance.deactivated, isEmpty);
      expect(fixture.componentInstance.activated, [isA<DestinationCmp>()]);
    });

    for (final (phase, set) in [
      ('constructor', () => Spec.onCreate = () => Exception('Child Failed')),
      ('ngOnInit', () => Spec.onInit = () => Exception('Child Failed')),
    ]) {
      test('of the parent route replaces the parent when a child without one throws in $phase', () async {
        set();
        var onErrorCalls = 0;
        configure([
          Route(path: 'parent', component: ParentCmpNgDef, errorComponent: ErrorCmpNgDef, children: [
            Route(path: 'child', component: FlakyCmpNgDef),
          ]),
        ], features: [
          withErrorBoundaries(ErrorBoundaryOptions(onError: (_, __) => onErrorCalls++)),
        ]);
        expect(text(await open('/parent/child')), 'Error caught: Exception: Child Failed');
        expect(onErrorCalls, 1);
      });
    }
  });

  group('RedirectCommand', () {
    for (final (phase, set) in [
      ('constructor', (Object Function() f) => Spec.onCreate = f),
      ('ngOnInit', (Object Function() f) => Spec.onInit = f),
    ]) {
      test('thrown in $phase triggers a navigation', () async {
        set(() => RedirectCommand(inject<Router>(Router).parseUrl('/destination')));
        if (phase == 'ngOnInit') {
          Spec.onInit = () => RedirectCommand(TestBed.inject<Router>(Router).parseUrl('/destination'));
        }
        configure([
          Route(path: 'source', component: FlakyCmpNgDef),
          Route(path: 'destination', component: DestinationCmpNgDef),
        ]);
        expect(text(await open('/source')), 'Destination Reached');
        expect(TestBed.inject<Router>(Router).url, '/destination');
      });
    }

    test('thrown in a nested outlet navigates once', () async {
      Spec.onInit = () => RedirectCommand(TestBed.inject<Router>(Router).parseUrl('/destination'));
      configure([
        Route(path: 'parent', component: ParentCmpNgDef, children: [Route(path: 'child', component: FlakyCmpNgDef)]),
        Route(path: 'destination', component: DestinationCmpNgDef),
      ]);
      final starts = <String>[];
      TestBed.inject<Router>(Router).events.listen((e) {
        if (e is NavigationStart) starts.add(e.url);
      });
      expect(text(await open('/parent/child')), 'Destination Reached');
      expect(starts.where((u) => u == '/destination'), hasLength(1));
    });

    test('navigates every time the same instance is thrown', () async {
      configure([
        Route(path: 'home', component: StaticErrorCmpNgDef),
        Route(path: 'throwing', component: FlakyCmpNgDef),
        Route(path: 'destination', component: DestinationCmpNgDef),
      ]);
      final router = TestBed.inject<Router>(Router);
      final redirect = RedirectCommand(router.parseUrl('/destination'));
      Spec.onCreate = () => redirect;
      final harness = await open('/throwing');
      expect(router.url, '/destination');
      await harness.navigateByUrl<Object?>('/home');
      expect(router.url, '/home');
      await harness.navigateByUrl<Object?>('/throwing');
      await harness.fixture.whenStable();
      expect((router.url, text(harness)), ('/destination', 'Destination Reached'));
    });
  });

  group('template boundaries', () {
    test('get the error when the route has no errorComponent, without onError', () async {
      var onErrorCalls = 0;
      Spec.onInit = () => Exception('Uncaught Route Error');
      configure([
        Route(path: 'test', component: FlakyCmpNgDef)
      ], features: [
        withErrorBoundaries(ErrorBoundaryOptions(onError: (_, __) => onErrorCalls++)),
      ]);
      expect(await openInBoundary('/test'),
          allOf(contains('Boundary Layout'), contains('Caught by template boundary: Exception: Uncaught Route Error')));
      expect(onErrorCalls, 0);
    });

    test('get the errors of the errorComponent', () async {
      Spec.onInit = () => Exception('Primary Failed');
      configure([Route(path: 'test', component: FlakyCmpNgDef, errorComponent: BuggyErrorCmpNgDef)]);
      expect(await openInBoundary('/test'), contains('Caught by template boundary: Exception: ErrorComponent Crash'));
    });

    test('of the parent component go before its errorComponent', () async {
      Spec.onInit = () => Exception('Child Failed');
      configure([
        Route(path: 'parent', component: BoundaryCmpNgDef, errorComponent: ErrorCmpNgDef, children: [
          Route(path: 'child', component: FlakyCmpNgDef),
        ]),
      ]);
      final content = text(await open('/parent/child'));
      expect(content, contains('Boundary Layout'));
      expect(content, contains('Caught by template boundary: Exception: Child Failed'));
      expect(content, isNot(contains('Error caught')));
    });

    test('of the child keep the layout of the parent', () async {
      configure([
        Route(path: 'parent', component: ParentCmpNgDef, errorComponent: ErrorCmpNgDef, children: [
          Route(path: 'child', component: ChildWithBoundaryCmpNgDef),
        ]),
      ]);
      final content = text(await open('/parent/child'));
      expect(content, contains('Caught locally: Exception: Widget Crash'));
      expect(content, allOf(contains('Child Content'), contains('Parent Layout')));
      expect(content, isNot(contains('Error caught')));
    });
  });

  test('onError runs in the root injection context', () async {
    const token = InjectionToken<String>('token');
    final calls = <(Object, Type?, String)>[];
    Spec.onInit = () => Exception('Telemetry');
    configure([
      Route(path: 'test', component: FlakyCmpNgDef, errorComponent: ErrorCmpNgDef, providers: [
        const ValueProvider(token, 'route'),
      ]),
    ], features: [
      withErrorBoundaries(ErrorBoundaryOptions(
          onError: (error, details) => calls.add((error, details?.declarationType, inject<String>(token))))),
    ], providers: [
      const ValueProvider(token, 'root'),
    ]);
    await open('/test');
    expect(calls, hasLength(1));
    expect(calls.single.$1.toString(), 'Exception: Telemetry');
    expect(calls.single.$3, 'root');
  });

  group('without withErrorBoundaries', () {
    test('errors are not caught', () async {
      final errors = <Object>[];
      Spec.onInit = () => Exception('Uncaught');
      TestBed.configureTestingModule(rethrowApplicationErrors: false, providers: [
        ValueProvider(ErrorHandler, _CollectingErrorHandler(errors)),
        provideRouter([Route(path: 'test', component: FlakyCmpNgDef, errorComponent: ErrorCmpNgDef)]),
      ]);
      final harness = await open('/test');
      expect(errors.map((e) => '$e'), contains('Exception: Uncaught'));
      expect(text(harness), isNot(contains('Error caught')));
    });

    test('warns once about an errorComponent', () async {
      configure([
        Route(path: 'one', component: DestinationCmpNgDef, errorComponent: ErrorCmpNgDef),
        Route(path: 'two', component: DestinationCmpNgDef, errorComponent: ErrorCmpNgDef),
      ], features: const []);
      final printed = <String>[];
      await runZoned(() async {
        final harness = await RouterTestingHarness.create();
        await harness.navigateByUrl<Object?>('/one');
        await harness.navigateByUrl<Object?>('/two');
      }, zoneSpecification: ZoneSpecification(print: (_, __, ___, line) => printed.add(line)));
      expect(printed.where((l) => l.contains("'withErrorBoundaries()'")), hasLength(1));
    });
  });
}

class _CollectingErrorHandler extends ErrorHandler {
  const _CollectingErrorHandler(this.errors);
  final List<Object> errors;

  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors.add(error);
}
