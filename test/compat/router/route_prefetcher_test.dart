// Port of ngrouter 4.0.0-dev.3 `test/route_prefetcher_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/router/LICENSE.
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/compat/ngrouter/testing.dart';
import 'package:ngx_next/testing.dart';

import 'ng_test_bed.dart';
import 'package:ngx_next/src/compat/core/component_factory.dart';
import 'package:test/test.dart';

import 'route_prefetcher_test.ngx.dart' as ng;

void main() {
  registerTestBedHooks(setUp, tearDown);
  late NgTestBed<AppComponent> testBed;

  setUp(() {
    testBed = NgTestBed<AppComponent>(ng.AppComponentNgDef)
        .addProviders(routerProvidersTest);
  });

  test('should call prefetcher before route is initialized', () {
    AppComponent.routes = [
      RouteDefinition.defer(
        path: '/',
        loader: () async => const ComponentFactory<EmptyComponent>(ng.EmptyComponentNgDef),
        prefetcher: expectAsync1((_) {}),
      ),
    ];
    return testBed.create();
  });

  test('should await prefetcher before route is initialized', () async {
    var prefetcherCompleter = Completer<void>();
    var prefetcherWasCalled = false;
    AppComponent.routes = [
      RouteDefinition.defer(
        path: '/',
        loader: () async => const ComponentFactory<EmptyComponent>(ng.EmptyComponentNgDef),
        prefetcher: (_) {
          prefetcherWasCalled = true;
          return prefetcherCompleter.future;
        },
      ),
    ];
    var testFixture = await testBed.create();
    var router = testFixture.assertOnlyInstance.router;
    // Assert that initial navigation is awaiting prefetcher's result.
    expect(prefetcherWasCalled, true);
    expect(router.current, null);
    await testFixture.update(prefetcherCompleter.complete);
    // Assert that initial navigation is now complete.
    expect(
      router.current,
      TypeMatcher<RouterState>().having((s) => s.path, 'path', ''),
    );
  });

  test('should pass partial RouterState to prefetcher', () {
    AppComponent.routes = [
      RouteDefinition(
        path: '/foo/:fooId',
        component: const ComponentFactory<FooComponent>(ng.FooComponentNgDef),
      ),
    ];
    FooComponent.routes = [
      RouteDefinition.defer(
        path: '/bar/:barId',
        loader: () async => const ComponentFactory<BarComponent>(ng.BarComponentNgDef),
        prefetcher: expectAsync1((state) {
          // The prefetcher is called while matching this route, so we only know
          // what routes have matched so far (from the root matching route to
          // this one). So despite the fact that the navigation to
          // '/foo/bar/baz' will succeed in this case, at the time this is
          // invoked, we don't know about the matching nested route for '/baz'.
          expect(state.routes, [
            AppComponent.routes.first,
            FooComponent.routes.first,
          ]);
          expect(state.parameters, {'fooId': '1', 'barId': '2'});
          expect(state.fragment, 'qux',
              skip: 'Not correctly set by MockLocationStrategy (b/122484064)');
          expect(state.queryParameters, {'x': '12'});
        }),
      ),
    ];
    BarComponent.routes = [
      RouteDefinition(
          path: '/baz', component: const ComponentFactory<EmptyComponent>(ng.EmptyComponentNgDef)),
    ];
    return testBed.create(beforeComponentCreated: (injector) {
      injector.get<Location>(Location).go('/foo/1/bar/2/baz?x=12#qux');
    });
  });
}

@Component(
  selector: 'app',
  template: '<router-outlet [routes]="outletRoutes"></router-outlet>',
  imports: [RouterOutlet],
)
class AppComponent {
  static late List<RouteDefinition> routes;
  // ngx_next: templates read instance members only (AngularDart's also
  // resolved the static members of the component class).
  List<RouteDefinition> get outletRoutes => routes;

  final Router router;

  AppComponent(this.router);
}

@Component(
  selector: 'empty',
  template: '',
)
class EmptyComponent {}

@Component(
  selector: 'bar',
  template: '<router-outlet [routes]="outletRoutes"></router-outlet>',
  imports: [RouterOutlet],
)
class BarComponent {
  static late List<RouteDefinition> routes;
  // ngx_next: templates read instance members only (AngularDart's also
  // resolved the static members of the component class).
  List<RouteDefinition> get outletRoutes => routes;
}

@Component(
  selector: 'foo',
  template: '<router-outlet [routes]="outletRoutes"></router-outlet>',
  imports: [RouterOutlet],
)
class FooComponent {
  static late List<RouteDefinition> routes;
  // ngx_next: templates read instance members only (AngularDart's also
  // resolved the static members of the component class).
  List<RouteDefinition> get outletRoutes => routes;
}
