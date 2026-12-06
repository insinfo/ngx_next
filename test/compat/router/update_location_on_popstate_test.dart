// Port of ngrouter 4.0.0-dev.3 `test/update_location_on_popstate_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/router/LICENSE.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/compat/ngrouter/testing.dart';
import 'package:ngx_next/testing.dart';

import 'ng_test_bed.dart';
import 'package:ngx_next/src/compat/core/component_factory.dart';
import 'package:test/test.dart';

import 'update_location_on_popstate_test.ngx.dart' as ng;

void main() {
  registerTestBedHooks(setUp, tearDown);
  late Location location;
  late MockLocationStrategy locationStrategy;
  late NgTestFixture<AppComponent> testFixture;

  setUp(() async {
    final testBed =
        NgTestBed<AppComponent>(ng.AppComponentNgDef, providers: testModule);
    testFixture = await testBed.create(beforeComponentCreated: (injector) {
      location = injector.get(Location);
      locationStrategy =
          injector.get(LocationStrategy) as MockLocationStrategy;
    });
  });

  test('redirect triggered by "popstate" should update location', () async {
    await testFixture.update((_) {
      locationStrategy.simulatePopState('/redirect-from');
    });

    expect(location.path(), '/redirect-to');
  });

  test(
      'redirect to current location triggered by "popstate" should update '
      'location', () async {
    await testFixture.update((_) {
      locationStrategy.simulatePopState('/redirect-to');
    });

    expect(location.path(), '/redirect-to');

    await testFixture.update((_) {
      locationStrategy.simulatePopState('/redirect-from');
    });

    expect(location.path(), '/redirect-to');
  });

  test('router hook triggered by "popstate" should update location', () async {
    await testFixture.update((_) {
      locationStrategy.simulatePopState('/rewrite-from');
    });

    expect(location.path(), '/rewrite-to');
  });
}

const testModule = [
  ...routerProvidersTest,
  ClassProvider(RouterHook, TestRouterHook.new),
];

@Component(
  selector: 'app',
  imports: [RouterOutlet],
  template: '''
    <router-outlet [routes]="routes"></router-outlet>
  ''',
)
class AppComponent {
  final routes = [
    RouteDefinition(
      path: '',
      component: const ComponentFactory<RouteComponent>(ng.RouteComponentNgDef),
    ),
    RouteDefinition.redirect(
      path: '/redirect-from',
      redirectTo: '/redirect-to',
    ),
    RouteDefinition(
      path: '/redirect-to',
      component: const ComponentFactory<RouteComponent>(ng.RouteComponentNgDef),
    ),
    RouteDefinition(
      path: '/rewrite-to',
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
  @override
  Future<String> navigationPath(String path, NavigationParams params) =>
      Future.value(path == '/rewrite-from' ? 'rewrite-to' : path);
}
