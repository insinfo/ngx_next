// Port of ngrouter 4.0.0-dev.3 `test/on_route_resolved_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/router/LICENSE.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/compat/ngrouter/testing.dart';
import 'package:ngx_next/testing.dart';

import 'ng_test_bed.dart';
import 'package:ngx_next/src/compat/core/component_factory.dart';
import 'package:test/test.dart';

// ingore: uri_has_not_been_generated
import 'on_route_resolved_test.ngx.dart' as ng;

void main() {
  registerTestBedHooks(setUp, tearDown);
  group('Router.onRouteResolved', () {
    test('fires on navigation', () async {
      final testBed = NgTestBed<TestComponent>(ng.TestComponentNgDef);
      final testFixture = await testBed.create();
      final router = testFixture.assertOnlyInstance.router;
      await expectLater(
        navigate(router, '/destination'),
        emitsInOrder([
          '#RouterState {/destination} popstate:false',
          NavigationResult.success,
        ]),
      );
    });

    test("doesn't fire when navigation is prohibited", () async {
      final testBed = NgTestBed<TestComponent>(ng.TestComponentNgDef).addProviders(const [ValueProvider(canNavigateToken, false)]);
      final testFixture = await testBed.create();
      final router = testFixture.assertOnlyInstance.router;
      await expectLater(
        navigate(router, '/destination'),
        emits(NavigationResult.blockedByGuard),
      );
    });

    test('fires when deactivation is prohibited', () async {
      final testBed = NgTestBed<TestComponent>(ng.TestComponentNgDef).addProviders(const [ValueProvider(canDeactivateToken, false)]);
      final testFixture = await testBed.create();
      final router = testFixture.assertOnlyInstance.router;
      await expectLater(
        navigate(router, '/destination'),
        emitsInOrder([
          '#RouterState {/destination} popstate:false',
          NavigationResult.blockedByGuard,
        ]),
      );
    });

    test('fires on popstate', () async {
      final testBed = NgTestBed<TestComponent>(ng.TestComponentNgDef);
      final testFixture = await testBed.create();
      final router = testFixture.assertOnlyInstance.router;
      final locationStrategy = testFixture.assertOnlyInstance.locationStrategy;
      await expectLater(
        popState(router, locationStrategy, '/destination'),
        emits('#RouterState {/destination} popstate:true'),
      );
    });

    test('fires only once on redirect', () async {
      final testBed = NgTestBed<TestComponent>(ng.TestComponentNgDef);
      final testFixture = await testBed.create();
      final router = testFixture.assertOnlyInstance.router;
      await expectLater(
        navigate(router, '/redirection'),
        emitsInOrder([
          '#RouterState {/destination} popstate:false',
          NavigationResult.success,
        ]),
      );
    });
  });
}

Stream<String> onRouteResolved(Router router) => router.onRouteResolved
    .map((state) => '$state popstate:${state.fromPopState}');

Stream<dynamic> navigate(Router router, String path) => mergeStreams([
      onRouteResolved(router),
      router.navigate(path).asStream(),
    ]);

Stream<String> popState(
    Router router, LocationStrategy locationStrategy, String url) {
  final stream = onRouteResolved(router);
  (locationStrategy as MockLocationStrategy).simulatePopState(url);
  return stream;
}

const canDeactivateToken = InjectionToken<bool>('canDeactivateToken');
const canNavigateToken = InjectionToken<bool>('canNavigateToken');

@Component(
  selector: 'home',
  template: '',
)
class HomeComponent implements CanDeactivate, CanNavigate {
  final bool _canDeactivate;
  final bool _canNavigate;

  HomeComponent(
    @Optional() @Inject(canDeactivateToken) bool? canDeactivate,
    @Optional() @Inject(canNavigateToken) bool? canNavigate,
  )   : _canDeactivate = canDeactivate ?? true,
        _canNavigate = canNavigate ?? true;

  @override
  Future<bool> canDeactivate(_, __) => Future.value(_canDeactivate);

  @override
  Future<bool> canNavigate() => Future.value(_canNavigate);
}

@Component(
  selector: 'destination',
  template: '',
)
class DestinationComponent {}

@Component(
  selector: 'test',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
  providers: [routerProvidersTest],
)
class TestComponent {
  final Router router;
  final LocationStrategy locationStrategy;
  final List<RouteDefinition> routes = [
    RouteDefinition(
      path: 'home',
      component: const ComponentFactory<HomeComponent>(ng.HomeComponentNgDef),
      useAsDefault: true,
    ),
    RouteDefinition(
      path: 'destination',
      component: const ComponentFactory<DestinationComponent>(ng.DestinationComponentNgDef),
    ),
    RouteDefinition.redirect(
      path: 'redirection',
      redirectTo: 'destination',
    ),
  ];

  TestComponent(this.router, this.locationStrategy);
}
