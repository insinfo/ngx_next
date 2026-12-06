// Port of ngrouter 4.0.0-dev.3 `test/regression/empty_active_link_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/router/LICENSE.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/compat/ngrouter/testing.dart';
import 'package:ngx_next/testing.dart';

import '../ng_test_bed.dart';
import 'package:ngx_next/src/compat/core/component_factory.dart';
import 'package:test/test.dart';

import 'empty_active_link_test.ngx.dart' as ng;


void main() {
  registerTestBedHooks(setUp, tearDown);
  test('router link with empty path should be marked active', () async {
    final testBed = NgTestBed<AppComponent>(ng.AppComponentNgDef)
        .addProviders(routerProvidersTest);
    final testFixture = await testBed.create();
    final anchor = querySelector(testFixture.rootElement, 'a')!;
    expect(classesOf(anchor), contains(testFixture.assertOnlyInstance.activeClassName));
  });
}

@Component(
  selector: 'index',
  template: '',
)
class IndexComponent {}

@Component(
  selector: 'app',
  template: ''''
    <a [routerLink]="indexPath" [routerLinkActive]="activeClassName"></a>
    <router-outlet [routes]="routes"></router-outlet>
  ''',
  imports: [
    RouterLink,
    RouterLinkActive,
    RouterOutlet,
  ],
)
class AppComponent {
  // ngx_next: templates read instance members only (AngularDart's also
  // resolved the static members of the component class).
  final activeClassName = 'active';
  final indexPath = '/';
  late final routes = [
    RouteDefinition(
        path: indexPath, component: const ComponentFactory<IndexComponent>(ng.IndexComponentNgDef)),
  ];
}
