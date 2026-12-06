// Port of ngrouter 4.0.0-dev.3 `test/directives/router_link_directive_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/router/LICENSE.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/compat/ngrouter/testing.dart';
import 'package:ngx_next/testing.dart';

import '../ng_test_bed.dart';
import 'package:test/test.dart';

import 'router_link_directive_test.ngx.dart' as ng;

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

  test('should attempt to navigate to the provided link', () async {
    final fixture = await NgTestBed<TestRouterLink>(ng.TestRouterLinkNgDef).addProviders(providers).create(beforeChangeDetection: (comp) {
      comp.routerLink = '/users/bob';
    });
    final anchor = querySelector(fixture.rootElement, 'a')!;
    expect(_pathname(anchor), '/users/bob');
    expect(fakeRouter.lastNavigatedPath, isNull);
    await fixture.update((_) => dispatchEvent(anchor, 'click'));
    expect(fakeRouter.lastNavigatedPath, '/users/bob');
  });

  test('should attempt to navigate on Enter key press', () async {
    final testBed = NgTestBed<TestRouterLinkKeyPress>(ng.TestRouterLinkKeyPressNgDef).addProviders(providers);
    final testFixture = await testBed.create();
    final div = querySelector(testFixture.rootElement, 'div')!;
    expect(fakeRouter.lastNavigatedPath, isNull);
    await testFixture.update((_) => dispatchEvent(div, 'keypress', key: 'Enter'));
    expect(fakeRouter.lastNavigatedPath, '/foo/bar');
  });

  test('should parse out query params and fragment', () async {
    final fixture = await NgTestBed<TestRouterLink>(ng.TestRouterLinkNgDef).addProviders(providers).create(beforeChangeDetection: (comp) {
      comp.routerLink = '/users/bob?param1=one&param2=2#frag';
    });
    final anchor = querySelector(fixture.rootElement, 'a')!;
    expect(_pathname(anchor), '/users/bob');
    await fixture.update((_) => dispatchEvent(anchor, 'click'));
    expect(fakeRouter.lastNavigatedPath, '/users/bob');
    expect(fakeRouter.lastNavigatedParams?.queryParameters, {
      'param1': 'one',
      'param2': '2',
    });
    expect(fakeRouter.lastNavigatedParams?.fragment, 'frag');
  });

  test('should not use the router when the target is not _self', () async {
    final fixture = await NgTestBed<TestRouterLinkWithTarget>(ng.TestRouterLinkWithTargetNgDef).addProviders(providers).create(beforeChangeDetection: (comp) {
      comp.routerLink = '/users/bob';
    });
    final anchor = querySelector(fixture.rootElement, 'a')!;
    expect(_pathname(anchor), '/users/bob');
    expect(attributeOf(anchor, 'target'), '_parent');
    await fixture.update((_) => dispatchEvent(anchor, 'click'));
    expect(fakeRouter.lastNavigatedPath, isNull);
  });
}

@Component(
  selector: 'test-router-link',
  imports: [
    RouterLink,
  ],
  template: r'''
    <a [routerLink]="routerLink"></a>
  ''',
)
class TestRouterLink {
  late String routerLink;
}

@Component(
  selector: 'test-router-link-keypress',
  template: '<div [routerLink]="routerLink"></div>',
  imports: [RouterLink],
)
class TestRouterLinkKeyPress {
  String routerLink = '/foo/bar';
}

@Component(
  selector: 'test-router-link',
  imports: [
    RouterLink,
  ],
  template: r'''
    <a (click)="onClick($event)" [routerLink]="routerLink" target="_parent"></a>
  ''',
)
class TestRouterLinkWithTarget {
  late String routerLink;

  void onClick(DomEvent event) {
    // Prevent navigating away from test page.
    event.preventDefault();
  }
}

class FakeRouter implements Router {
  String? lastNavigatedPath;
  NavigationParams? lastNavigatedParams;

  @override
  Future<NavigationResult> navigate(
    String routerLink, [
    NavigationParams? navigationParams,
  ]) async {
    lastNavigatedPath = routerLink;
    lastNavigatedParams = navigationParams;
    return NavigationResult.success;
  }

  @override
  dynamic noSuchMethod(i) => super.noSuchMethod(i);
}

/// The path of the `href` of [anchor] (dart:html's `AnchorElement.pathname`).
String _pathname(Object anchor) => Uri.parse(attributeOf(anchor, 'href')!).path;
