// Port of ngrouter 4.0.0-dev.3 `test/regression/redirect_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/router/LICENSE.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/compat/ngrouter/testing.dart';
import 'package:ngx_next/testing.dart';

import '../ng_test_bed.dart';
import 'package:ngx_next/src/compat/core/component_factory.dart';
import 'package:test/test.dart';

import 'redirect_test.ngx.dart' as ng;

void main() {
  registerTestBedHooks(setUp, tearDown);
  test('redirect should push new state', () async {
    final urlChanges = await redirect();
    expect(urlChanges, ['/to']);
  });

  test('redirect should replace state', () async {
    final params = NavigationParams(replace: true);
    final urlChanges = await redirect(params);
    expect(urlChanges, ['replace: /to']);
  });

  test("redirect shouldn't update URL", () async {
    final params = NavigationParams(updateUrl: false);
    final urlChanges = await redirect(params);
    expect(urlChanges, isEmpty);
  });

  test('redirect on outlet registration should replace URL', () async {
    final testBed = NgTestBed<TestInitialRedirectComponent>(ng.TestInitialRedirectComponentNgDef)
        .addProviders(routerProvidersTest);
    final testFixture = await testBed.create();
    final locationStrategy = testFixture.assertOnlyInstance.locationStrategy;
    expect(locationStrategy.urlChanges, ['replace: /to']);
  });
}

/// Performs a navigation that should be redirected with [params].
///
/// Returns any URL changes that occurred due to navigation.
Future<List<String>> redirect([NavigationParams? params]) async {
  final testBed =
      NgTestBed<TestRedirectComponent>(ng.TestRedirectComponentNgDef)
          .addProviders(routerProvidersTest);
  final testFixture = await testBed.create();
  final urlChanges = testFixture.assertOnlyInstance.locationStrategy.urlChanges;
  final router = testFixture.assertOnlyInstance.router;
  final result = await router.navigate('/from', params);
  expect(result, NavigationResult.success);
  return urlChanges;
}


@Component(selector: 'to', template: '')
class ToComponent {}

@Component(
  selector: 'test',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class TestRedirectComponent {
  // ngx_next: templates read instance members only (AngularDart's also
  // resolved the static members of the component class).
  final routes = [
    RouteDefinition(path: '/to', component: const ComponentFactory<ToComponent>(ng.ToComponentNgDef)),
    RouteDefinition.redirect(path: '/from', redirectTo: '/to'),
  ];

  final MockLocationStrategy locationStrategy;
  final Router router;

  TestRedirectComponent(
    @Inject(LocationStrategy) this.locationStrategy,
    this.router,
  );
}

@Component(
  selector: 'test-initial-redirect',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class TestInitialRedirectComponent {
  // ngx_next: templates read instance members only (AngularDart's also
  // resolved the static members of the component class).
  final routes = [
    RouteDefinition(path: '/to', component: const ComponentFactory<ToComponent>(ng.ToComponentNgDef)),
    RouteDefinition.redirect(path: '/.*', redirectTo: '/to'),
  ];

  final MockLocationStrategy locationStrategy;
  final Router router;

  TestInitialRedirectComponent(
    @Inject(LocationStrategy) this.locationStrategy,
    this.router,
  );
}
