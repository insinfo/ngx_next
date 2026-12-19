// Port of angular/packages/router/testing/test/router_testing_harness.spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';
import 'package:ngx_next/router_testing.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  void configure(List<Route> routes, [List<RouterFeature> features = const []]) =>
      TestBed.configureTestingModule(providers: [provideRouter(routes, features)]);

  String text(RouterTestingHarness harness) => (harness.routeNativeElement! as SElement).textContent;

  test('gives null for the activated component when no routes are configured', () async {
    configure([]);
    final harness = await RouterTestingHarness.create('/');
    expect(harness.routeDebugElement, isNull);
    expect(harness.routeNativeElement, isNull);
  });

  test('navigates to routed component', () async {
    configure([Route(path: '', component: HelloCmpNgDef)]);
    final harness = await RouterTestingHarness.create();
    final component = await harness.navigateByUrl<HelloCmp>('/');
    expect(component, isA<HelloCmp>());
    expect(harness.routeDebugElement!.componentInstance, same(component));
    expect(text(harness), contains('hello world'));
  });

  test('navigates with commands only', () async {
    configure([Route(path: 'a', component: HelloCmpNgDef)]);
    final harness = await RouterTestingHarness.create();
    expect(await harness.navigate<Object?>(['/a']), isA<HelloCmp>());
    expect(TestBed.inject<Router>(Router).url, '/a');
  });

  test('navigates with commands, extras and a component type', () async {
    configure([Route(path: 'a', component: HelloCmpNgDef)]);
    final harness = await RouterTestingHarness.create();
    final component = await harness.navigate<HelloCmp>(
        ['/a'], const NavigationExtras(queryParams: {'q': '1'}, fragment: 'frag'));
    expect(component, isA<HelloCmp>());
    expect(TestBed.inject<Router>(Router).url, '/a?q=1#frag');
  });

  test('executes guards on the path', () async {
    var guardCalled = false;
    configure([
      Route(path: '', canActivate: [
        (_, __) {
          guardCalled = true;
          return true;
        }
      ], children: []),
    ]);
    await RouterTestingHarness.create('/');
    expect(guardCalled, isTrue);
  });

  test('gives null if routing throws and errors resolve navigations', () async {
    configure([
      Route(path: 'e', canActivate: [(_, __) => throw StateError('oh no')], children: []),
    ], [
      withRouterConfig(const RouterConfigOptions(resolveNavigationPromiseOnError: true)),
    ]);
    final harness = await RouterTestingHarness.create();
    expect(await harness.navigateByUrl<Object?>('e'), isNull);
  });

  test('can observe param changes on routed component with second navigation', () async {
    configure([Route(path: ':id', component: ParamsCmpNgDef)]);
    final harness = await RouterTestingHarness.create();
    final component = await harness.navigateByUrl<ParamsCmp>('/123');
    expect(component.route, isA<ActivatedRoute>());
    expect(text(harness), contains('123'));
    await harness.navigateByUrl<Object?>('/456');
    expect(text(harness), contains('456'));
  });

  test('throws an error if the routed component instance does not match the one required', () async {
    configure([Route(path: '**', component: HelloCmpNgDef)]);
    final harness = await RouterTestingHarness.create();
    await expectLater(harness.navigateByUrl<OtherCmp>('/123'), throwsStateError);
  });

  test('throws an error if navigation fails but expected a component instance', () async {
    configure([
      Route(path: '**', canActivate: [(_, __) => false], component: HelloCmpNgDef),
    ]);
    final harness = await RouterTestingHarness.create();
    await expectLater(harness.navigateByUrl<HelloCmp>('/123'), throwsStateError);
  });

  test('waits for redirects using router.navigate', () async {
    configure([
      Route(
          path: 'test',
          canActivate: [(_, __) => inject<Router>(Router).navigateByUrl('/redirect')],
          component: HelloCmpNgDef),
      Route(
          path: 'redirect',
          canActivate: [(_, __) => Future.delayed(const Duration(milliseconds: 100), () => true)],
          component: OtherCmpNgDef),
    ]);
    await RouterTestingHarness.create('test');
    expect(TestBed.inject<Router>(Router).url, '/redirect');
  });

  test('is created once per test', () async {
    configure([]);
    await RouterTestingHarness.create();
    await expectLater(RouterTestingHarness.create(), throwsStateError);
  });

  test('gives the data of its root component to the outlet', () async {
    configure([Route(path: '', component: HelloCmpNgDef)]);
    final harness = await RouterTestingHarness.create('/');
    harness.fixture.componentInstance.routerOutletData.set('data');
    harness.detectChanges();
    expect(harness.fixture.componentInstance.outlet()!.routerOutletData(), 'data');
  });
}
