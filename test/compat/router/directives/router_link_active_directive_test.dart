// Port of ngrouter 4.0.0-dev.3 `test/directives/router_link_active_directive_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/router/LICENSE.
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/compat/ngrouter/testing.dart';
import 'package:ngx_next/testing.dart';

import '../ng_test_bed.dart';
import 'package:test/test.dart';

import 'router_link_active_directive_test.ngx.dart' as ng;

void main() {
  registerTestBedHooks(setUp, tearDown);
  late FakeRouter fakeRouter;
  late List<Provider> providers;

  setUp(() {
    fakeRouter = FakeRouter();
    providers = [
      ClassProvider(LocationStrategy, MockLocationStrategy.new),
      FactoryProvider(Location, () => Location(inject<LocationStrategy>(LocationStrategy))),
      ValueProvider(Router, fakeRouter),
    ];
  });

  test('should add/remove a CSS class as a route is activated', () async {
    final fixture = await NgTestBed<TestRouterLinkActive>(ng.TestRouterLinkActiveNgDef).addProviders(providers).create(beforeChangeDetection: (component) {
      component.link = '/user/bob';
      fakeRouter.current = RouterState('/user/jill', const []);
    });
    final anchor = querySelector(fixture.rootElement, 'a')!;
    expect(classesOf(anchor), isEmpty);
    await fixture.update((_) {
      fakeRouter.current = RouterState('/user/bob', const []);
    });
    expect(classesOf(anchor), contains('active-link'));
  });

  test('should validate queryParams and fragment', () async {
    final fixture = await NgTestBed<TestRouterLinkActive>(ng.TestRouterLinkActiveNgDef).addProviders(providers).create(beforeChangeDetection: (component) {
      component.link = '/user/bob?param=1#frag';
      fakeRouter.current = RouterState('/user/bob', const []);
    });
    final anchor = querySelector(fixture.rootElement, 'a')!;
    expect(classesOf(anchor), isEmpty);
    await fixture.update((_) {
      fakeRouter.current =
          RouterState('/user/bob', const [], queryParameters: {'param': '1'});
    });
    expect(classesOf(anchor), isEmpty);
    await fixture.update((_) {
      fakeRouter.current = RouterState('/user/bob', const [], fragment: 'frag');
    });
    expect(classesOf(anchor), isEmpty);

    await fixture.update((_) {
      fakeRouter.current = RouterState('/user/bob', const [],
          queryParameters: {'param': '1'}, fragment: 'frag');
    });
    expect(classesOf(anchor), contains('active-link'));
  });

  test(
      'should ignore the current urls queryParams and fragment if not '
      'specified in the routerLinks', () async {
    final fixture = await NgTestBed<TestRouterLinkActive>(ng.TestRouterLinkActiveNgDef)
        .addProviders(providers)
        .create(beforeChangeDetection: (component) {
      component.link = '/user/bob';
      fakeRouter.current = RouterState('/user/bob', const [],
          queryParameters: {'param': '1'}, fragment: 'frag');
    });
    final anchor = querySelector(fixture.rootElement, 'a')!;
    expect(classesOf(anchor), contains('active-link'));
  });
}

@Component(
  selector: 'test-router-link-active',
  imports: [
    RouterLink,
    RouterLinkActive,
  ],
  template: r'''
    <a [routerLink]="link" routerLinkActive="active-link">Bob</a>
  ''',
)
class TestRouterLinkActive {
  late String link;
}

class FakeRouter implements Router {
  final _streamController = StreamController<RouterState>.broadcast(sync: true);

  late RouterState _current;

  @override
  RouterState get current => _current;
  set current(RouterState current) {
    _streamController.add(current);
    _current = current;
  }

  @override
  dynamic noSuchMethod(i) => super.noSuchMethod(i);

  @override
  Stream<RouterState> get stream => _streamController.stream;
}
