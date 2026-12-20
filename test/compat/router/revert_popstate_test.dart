// Port of ngrouter 4.0.0-dev.3 `test/revert_popstate_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/router/LICENSE.
@TestOn('browser')
library;

import 'package:ngx_next/core.dart';
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/src/common/location/platform_location.dart' as core;
import 'package:ngx_next/src/common/location/browser_platform_location.dart' as core;
import 'package:ngx_next/testing.dart';

import 'ng_test_bed.dart';
import 'package:ngx_next/src/compat/core/component_factory.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import 'revert_popstate_test.ngx.dart' as ng;

void main() {
  registerTestBedHooks(setUp, tearDown);
  late Location location;
  late NgTestFixture<TestComponent> testFixture;
  late Router router;
  late TestRouterHook routerHook;

  setUp(() async {
    routerHook = TestRouterHook();
    final testBed = NgTestBed<TestComponent>(ng.TestComponentNgDef,
        providers: [
          ValueProvider(RouterHook, routerHook),
          // The history of the browser: TestBed has a fake one.
          ClassProvider(core.PlatformLocation, core.BrowserPlatformLocation.new),
          ...testModule,
        ]);
    testFixture = await testBed.create(beforeComponentCreated: (injector) {
      location = injector.get(Location)..replaceState('/a');
      router = injector.get(Router);
    });
  });

  // When a navigation triggered by a popstate event is prevented, updating the
  // browser location to match the active route should preserve the previous
  // browser history (rather than overwriting it).
  test('preventing back should preserve previous history', () async {
    // Navigate from /a -> /b.
    var result = await router.navigate('/b');
    expect(result, NavigationResult.success);

    // Navigate from /b -> /c.
    result = await router.navigate('/c');
    expect(result, NavigationResult.success);

    // The `popstate` event triggered by `History.back()` is not guaranteed to
    // occur before the future returned by `NgTestFixture.update()` has
    // resolved. In order to be sure we're testing the correct state, we listen
    // for the next `popstate` event and use a completer to signal that it has
    // occured.
    var nextPopState = web.EventStreamProviders.popStateEvent.forTarget(web.window).first;
    // Prevent navigation on back button.
    await testFixture.update((_) {
      routerHook.canLeave = false;
      location.back();
    });
    // In rare cases, not waiting for this `popstate` event causes the
    // subsequent code to execute first.
    await nextPopState;

    // Location should not have changed.
    expect(location.path(), '/c');

    nextPopState = web.EventStreamProviders.popStateEvent.forTarget(web.window).first;
    // Allow navigation on back button.
    await testFixture.update((_) {
      routerHook.canLeave = true;
      location.back();
    });
    await nextPopState;

    // Location should now be the correct previous history location.
    expect(location.path(), '/b');
  });
}

const testModule = [
  ...routerProviders,
  ValueProvider(appBaseHref, '/'),
];

@Component(
  selector: 'test',
  imports: [RouterOutlet],
  template: '''
    <router-outlet [routes]="routes"></router-outlet>
  ''',
)
class TestComponent {
  final routes = [
    RouteDefinition(
      path: '/a',
      component: const ComponentFactory<RouteComponent>(ng.RouteComponentNgDef),
    ),
    RouteDefinition(
      path: '/b',
      component: const ComponentFactory<RouteComponent>(ng.RouteComponentNgDef),
    ),
    RouteDefinition(
      path: '/c',
      component: const ComponentFactory<RouteComponent>(ng.RouteComponentNgDef),
    ),
  ];
}

@Component(
  selector: 'route',
  template: '',
)
class RouteComponent {}

class TestRouterHook extends RouterHook {
  var canLeave = true;

  @override
  Future<bool> canDeactivate(_, __, ___) => Future.value(canLeave);
}
