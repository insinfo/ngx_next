// Port of ngrouter 4.0.0-dev.3 `test/regression/hash_location_strategy_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/router/LICENSE.
//
// ngx_next: a recording [FakePlatformLocation] replaces the mockito mock.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/src/compat/core/component_factory.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import '../fake_platform_location.dart';
import '../ng_test_bed.dart';
import 'hash_location_strategy_test.ngx.dart' as ng;

late FakePlatformLocation platformLocation;

void main() {
  registerTestBedHooks(setUp, tearDown);
  setUp(() {
    platformLocation = FakePlatformLocation();
  });

  test('browser location should match clicked href', () async {
    final testBed = NgTestBed<AppComponent>(ng.AppComponentNgDef).addProviders(injectorFactory);
    final testFixture = await testBed.create();
    expect(
        attributeOf(testFixture.assertOnlyInstance.anchor!.nativeElement, 'href'), '#/foo');
    await testFixture.update((c) {
      dispatchEvent(c.anchor!.nativeElement, 'click');
    });
    expect(platformLocation.pushStateCalls.map((c) => c.url), ['#/foo']);
  });
}

PlatformLocation platformLocationFactory() => platformLocation;

const injectorFactory = [
  ...routerProvidersHash,
  FactoryProvider(PlatformLocation, platformLocationFactory),
];

@Component(
  selector: 'app',
  template: '''
    <a #routerLink [routerLink]="fooRoute.toUrl()"></a>
    <router-outlet [routes]="routes"></router-outlet>
  ''',
  imports: [RouterLink, RouterOutlet],
)
class AppComponent {
  // ngx_next: templates read instance members only (AngularDart's also
  // resolved the static members of the component class).
  final fooRoute = RouteDefinition(
    path: '/foo',
    component: const ComponentFactory<FooComponent>(ng.FooComponentNgDef),
  );
  late final routes = [fooRoute];

  @ViewChild('routerLink')
  ElementRef<Object>? anchor;
}

@Component(selector: 'foo', template: '')
class FooComponent {}
