// Port of ngrouter 4.0.0-dev.3 `test/router_hook_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/router/LICENSE.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/compat/ngrouter/testing.dart';
import 'package:ngx_next/testing.dart';

import 'ng_test_bed.dart';
import 'package:ngx_next/src/compat/core/component_factory.dart';
import 'package:test/test.dart';

import 'router_hook_test.ngx.dart' as ng;

void main() {
  registerTestBedHooks(setUp, tearDown);
  tearDown(testRouterHook.reset);

  group('RouterHook', () {
    late Router router;

    setUp(() async {
      final testBed =
          NgTestBed<TestAppComponent>(ng.TestAppComponentNgDef)
              .addProviders(createInjector);
      final testFixture = await testBed.create();
      router = testFixture.assertOnlyInstance.router;
    });

    test('canActivate should block navigation', () async {
      testRouterHook.canActivateFn = (_, __, newState) async {
        // Block navigation to '/foo' route.
        return newState.path != TestAppComponent.fooPath;
      };
      final navigationResult = await router.navigate(TestAppComponent.fooPath);
      expect(navigationResult, NavigationResult.blockedByGuard);
    });

    test('canDeactivate should block navigation', () async {
      testRouterHook.canDeactivateFn = (_, oldState, __) async {
        // Block navigation away from index route.
        return oldState.path != TestAppComponent.indexPath;
      };
      final navigationResult = await router.navigate(TestAppComponent.fooPath);
      expect(navigationResult, NavigationResult.blockedByGuard);
    });

    test('canNavigate should block navigation', () async {
      testRouterHook.canNavigateFn = () async {
        // Block navigation.
        return false;
      };
      final navigationResult = await router.navigate(TestAppComponent.fooPath);
      expect(navigationResult, NavigationResult.blockedByGuard);
    });

    test('canReuse should allow reuse', () async {
      testRouterHook.canReuseFn = (_, oldState, ___) async {
        // Reuse component instance of index route.
        return oldState.path == TestAppComponent.indexPath;
      };
      final navigationResult = await router.navigate(TestAppComponent.fooPath);
      expect(navigationResult, NavigationResult.success);
      // The index route instance should have been cached for reuse, rather than
      // destroyed.
      expect(IndexComponent.instanceCount, 1);
    });
  });

  test('can support cyclic dependency with lazy injection', () async {
    final testBed =
        NgTestBed<TestAppComponent>(ng.TestAppComponentNgDef)
            .addProviders(accumulateQueryHookInjector);
    final testFixture = await testBed.create();
    final router = testFixture.assertOnlyInstance.router;
    expect(router.current!.queryParameters, isEmpty);
    var navigationResult = await router.navigate(
        '/foo', NavigationParams(queryParameters: {'a': 'b'}));
    expect(navigationResult, NavigationResult.success);
    expect(router.current!.queryParameters, {'a': 'b'});
    // Router hook should combine new query parameters with existing ones.
    navigationResult = await router.navigate(
        '/foo', NavigationParams(queryParameters: {'x': 'y'}));
    expect(navigationResult, NavigationResult.success);
    expect(router.current!.queryParameters, {'a': 'b', 'x': 'y'});
  });
}

const createInjector = [
  ...routerProvidersTest,
  FactoryProvider(RouterHook, routerHookFactory),
];
final testRouterHook = TestRouterHook();

RouterHook routerHookFactory() => testRouterHook;

@Component(
  selector: 'test-app',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class TestAppComponent {
  static final fooPath = '/foo';
  static final indexPath = '';
  // ngx_next: templates read instance members only (AngularDart's also
  // resolved the static members of the component class).
  final routes = [
    RouteDefinition(path: fooPath, component: const ComponentFactory<FooComponent>(ng.FooComponentNgDef)),
    RouteDefinition(
        path: indexPath, component: const ComponentFactory<IndexComponent>(ng.IndexComponentNgDef)),
  ];
  final Router router;

  TestAppComponent(this.router);
}

@Component(selector: 'foo', template: '')
class FooComponent {}

@Component(selector: 'index', template: '')
class IndexComponent implements OnInit, OnDestroy {
  /// Tracks the number of active or cached instances of this component.
  static var instanceCount = 0;

  @override
  void ngOnInit() {
    ++instanceCount;
  }

  @override
  void ngOnDestroy() {
    --instanceCount;
  }
}

class TestRouterHook extends RouterHook {
  Future<bool> Function(Object, RouterState?, RouterState)? canActivateFn;
  Future<bool> Function(Object, RouterState, RouterState)? canDeactivateFn;
  Future<bool> Function()? canNavigateFn;
  Future<bool> Function(Object, RouterState, RouterState)? canReuseFn;

  @override
  Future<bool> canActivate(
    Object componentInstance,
    RouterState? oldState,
    RouterState newState,
  ) {
    final canActivateFn = this.canActivateFn;
    return canActivateFn != null
        ? canActivateFn(componentInstance, oldState, newState)
        : super.canActivate(componentInstance, oldState, newState);
  }

  @override
  Future<bool> canDeactivate(
    Object componentInstance,
    RouterState oldState,
    RouterState newState,
  ) {
    final canDeactivateFn = this.canDeactivateFn;
    return canDeactivateFn != null
        ? canDeactivateFn(componentInstance, oldState, newState)
        : super.canDeactivate(componentInstance, oldState, newState);
  }

  @override
  Future<bool> canNavigate() {
    final canNavigateFn = this.canNavigateFn;
    return canNavigateFn != null ? canNavigateFn() : super.canNavigate();
  }

  @override
  Future<bool> canReuse(
    Object componentInstance,
    RouterState oldState,
    RouterState newState,
  ) {
    final canReuseFn = this.canReuseFn;
    return canReuseFn != null
        ? canReuseFn(componentInstance, oldState, newState)
        : super.canReuse(componentInstance, oldState, newState);
  }

  void reset() {
    canActivateFn = null;
    canDeactivateFn = null;
    canNavigateFn = null;
    canReuseFn = null;
  }
}

const accumulateQueryHookInjector = [
  ClassProvider(RouterHook, createAccumulateQueryHook),
  ...routerProvidersTest,
];

AccumulateQueryHook createAccumulateQueryHook() => AccumulateQueryHook(inject<Injector>(Injector));

class AccumulateQueryHook extends RouterHook {
  AccumulateQueryHook(this._injector);

  final Injector _injector;

  // Lazily inject `Router` to avoid cyclic dependency.
  late final Router router = _injector.get(Router);

  @override
  Future<NavigationParams> navigationParams(String _, NavigationParams params) {
    return Future.value(NavigationParams(
      queryParameters: {
        ...?router.current?.queryParameters,
        ...params.queryParameters,
      },
    ));
  }
}
