// Port of ngrouter 4.0.0-dev.3 `test/navigation_queue_test.dart`.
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

import 'navigation_queue_test.ngx.dart' as ng;

const firstToken = InjectionToken<Future<void>>('first');
const secondToken = InjectionToken<Future<void>>('second');
const thirdToken = InjectionToken<Future<void>>('third');

void main() {
  registerTestBedHooks(setUp, tearDown);
  test('navigation should complete in requested order', () async {
    // These are used to delay route activation guards.
    final firstCompleter = Completer<void>();
    final secondCompleter = Completer<void>();
    final thirdCompleter = Completer<void>();

    final testBed = NgTestBed<TestComponent>(ng.TestComponentNgDef).addProviders([
      ValueProvider(firstToken, firstCompleter.future),
      ValueProvider(secondToken, secondCompleter.future),
      ValueProvider(thirdToken, thirdCompleter.future),
    ]);

    final testFixture = await testBed.create();
    final router = testFixture.assertOnlyInstance.router;
    final requests = router.onRouteActivated.map((state) => state.path);

    unawaited(router.navigate('/first'));
    unawaited(router.navigate('/second'));
    unawaited(router.navigate('/third'));

    // Expect navigation to complete in order requested.
    expect(requests, emitsInOrder(['/first', '/second', '/third']));

    // Allow activation in reverse order. It's necessary to complete these
    // activations in multiple events loops, to ensure the activation guards
    // are checked incrementally as each activation is allowed. If all
    // activations are permitted in the same event loop, the pending awaited
    // activation guards will execute in the original order.
    thirdCompleter.complete();
    unawaited(Future(secondCompleter.complete));
    unawaited(Future(firstCompleter.complete));
  });
}

@Component(
  selector: 'test',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [
    RouterOutlet,
  ],
  providers: [
    routerProvidersTest,
  ],
)
class TestComponent {
  final Router router;
  final List<RouteDefinition> routes = [
    RouteDefinition(
      path: '/first',
      component: const ComponentFactory<FirstComponent>(ng.FirstComponentNgDef),
    ),
    RouteDefinition(
      path: '/second',
      component: const ComponentFactory<SecondComponent>(ng.SecondComponentNgDef),
    ),
    RouteDefinition(
      path: '/third',
      component: const ComponentFactory<ThirdComponent>(ng.ThirdComponentNgDef),
    ),
    RouteDefinition(
      path: '/',
      component: const ComponentFactory<DefaultComponent>(ng.DefaultComponentNgDef),
      useAsDefault: true,
    ),
  ];

  TestComponent(this.router);
}

@Component(selector: 'default', template: 'Default')
class DefaultComponent {}

abstract class DelayedActivation implements CanActivate {
  final Future<void> _future;

  DelayedActivation(this._future);

  @override
  Future<bool> canActivate(_, __) => _future.then((_) => true);
}

@Component(selector: 'first', template: 'First')
class FirstComponent extends DelayedActivation {
  FirstComponent(@Inject(firstToken) super.future);
}

@Component(selector: 'second', template: 'Second')
class SecondComponent extends DelayedActivation {
  SecondComponent(@Inject(secondToken) super.future);
}

@Component(selector: 'third', template: 'Third')
class ThirdComponent extends DelayedActivation {
  ThirdComponent(@Inject(thirdToken) super.future);
}
