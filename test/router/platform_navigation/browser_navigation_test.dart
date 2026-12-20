// Port of the specs on the browser's Navigation API of
// angular/packages/router/test/with_platform_navigation.spec.ts.
@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';
import 'package:ngx_next/src/common/location/browser_platform_location.dart';
import 'package:ngx_next/src/common/navigation/browser_platform_navigation.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import 'components.ngx.dart';

Future<void> timeout([int ms = 0]) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  if (!globalContext.has('navigation')) {
    test('the browser does not support the Navigation API', () {
      expect(BrowserPlatformNavigation.new, throwsUnsupportedError);
    });
    return;
  }
  for (final precommit in [if (browserSupportsPrecommitHandler()) true, false]) {
    group('precommit handlers: $precommit;', () => _specs(precommit));
  }
}

void _specs(bool precommit) {
  registerTestBedHooks(setUp, tearDown);
  late Router router;
  late PlatformNavigation navigation;
  late web.HTMLElement body;

  setUp(() async {
    body = web.document.createElement('div') as web.HTMLElement;
    web.document.body!.append(body);
    TestBed.configureTestingModule(providers: [
      provideRouter([
        Route(path: 'guarded', canActivate: [
          (ActivatedRouteSnapshot _, RouterStateSnapshot __) =>
              inject<Router>(Router).parseUrl('/search?q=redirected$precommit'),
        ], children: []),
        Route(path: 'throwing', component: ThrowingCmpNgDef),
        Route(path: '**', children: []),
      ], [
        withExperimentalPlatformNavigation(),
      ]),
      ClassProvider(PlatformLocation, () => BrowserPlatformLocation()),
      ClassProvider(PlatformNavigation, () => BrowserPlatformNavigation()),
      ValueProvider(PRECOMMIT_HANDLER_SUPPORTED, precommit),
    ]);
    router = TestBed.inject<Router>(Router)..initialNavigation();
    navigation = TestBed.inject<PlatformNavigation>(PlatformNavigation);
    await timeout();
    await navigation.transition?.finished;
  });

  tearDown(() => body.remove());

  web.HTMLElement render(String tag, [Map<String, String> attributes = const {}]) {
    final element = web.document.createElement(tag) as web.HTMLElement;
    attributes.forEach((name, value) => element.setAttribute(name, value));
    body.append(element);
    return element;
  }

  List<Event> recordEvents() {
    final events = <Event>[];
    final subscription = router.events.listen(events.add);
    addTearDown(subscription.cancel);
    return events;
  }

  test('converts navigations of plain links to router navigations', () async {
    render('a', {'href': '/somewhere$precommit'}).click();
    await timeout(20);
    expect(router.url, '/somewhere$precommit');
    expect(web.window.location.pathname, '/somewhere$precommit');
  });

  test('does not convert reloads', () async {
    final events = recordEvents();
    navigation.onNavigate((e) => e.intercept(NavigationInterceptOptions(handler: () => timeout(2))), once: true);
    navigation.reload().ignore();
    await timeout(10);
    expect(events, isEmpty);
  });

  test('does not convert downloads', () async {
    final events = recordEvents();
    String? file;
    // Runs after the router's listener, so the router has handled the event.
    navigation.onNavigate((e) {
      file = e.downloadRequest;
      e.preventDefault();
    }, once: true);
    render('a', {'href': '/file.txt', 'download': 'name.txt'}).click();
    await timeout();
    expect(file, 'name.txt');
    expect(events, isEmpty);
  });

  test('traverses, with the state of the entries', () async {
    await router.navigateByUrl('/first$precommit', const NavigationBehaviorOptions(state: {'mine': 1}));
    await navigation.transition?.finished;
    final first = navigation.currentEntry!;
    expect(first.getState(), containsPair('mine', 1));
    await router.navigateByUrl('/second$precommit');
    await navigation.transition?.finished;
    expect(navigation.currentEntry, isNot(first));
    expect(navigation.canGoBack, isTrue);
    final types = <NavigationType>[];
    addTearDown(navigation.onNavigate((e) => types.add(e.navigationType)));
    expect(await navigation.back().finished, first);
    expect(types, [NavigationType.traverse]);
    expect(router.url, '/first$precommit');
  });

  // Not in Angular's spec: there the redirect aborts the traversal.
  test('a redirect of a traversal replaces the entry', () async {
    await router.navigateByUrl('/to-redirect$precommit');
    await navigation.transition?.finished;
    final index = navigation.currentEntry!.index;
    await router.navigateByUrl('/after$precommit');
    await navigation.transition?.finished;
    router.resetConfig([
      Route(path: 'to-redirect$precommit', canActivate: [
        (ActivatedRouteSnapshot _, RouterStateSnapshot __) =>
            inject<Router>(Router).parseUrl('/redirected$precommit'),
      ], children: []),
      Route(path: '**', children: []),
    ]);
    navigation.back().ignore();
    await timeout(50);
    expect(router.url, '/redirected$precommit');
    expect(web.window.location.pathname, '/redirected$precommit');
    expect(navigation.currentEntry!.index, index);
    expect(navigation.canGoForward, isTrue);
  });

  test('restores the URL without reloading the page when the activation fails', () async {
    final fixture = TestBed.createComponent(RootCmpNgDef);
    await fixture.whenStable();
    final urlBefore = web.window.location.href;
    final crossDocumentUrls = <String>[];
    var intercepted = 0;
    addTearDown(navigation.onNavigate((e) {
      if ((e.info, e.destination.sameDocument) case (null, false)) {
        crossDocumentUrls.add(e.destination.url);
        e.preventDefault();
      } else {
        intercepted++;
      }
    }));
    // The URL changes right before the activation, so it has to be restored.
    await expectLater(router.navigateByUrl('/throwing'), throwsStateError);
    await timeout(10);
    expect(crossDocumentUrls, isEmpty);
    expect(intercepted, 2);
    expect(web.window.location.href, urlBefore);
  });

  group('focusReset:', () {
    late web.HTMLElement input;
    setUp(() {
      input = render('input')..focus();
      expect(web.document.activeElement, input);
    });

    test('resets the focus by default', () async {
      await router.navigateByUrl('/search?q=default$precommit');
      await navigation.transition?.finished;
      expect(web.document.activeElement, web.document.body);
    });

    test('manual keeps the focus', () async {
      await router.navigateByUrl('/search?q=manual$precommit',
          const NavigationBehaviorOptions(focusReset: NavigationResetBehavior.manual));
      await navigation.transition?.finished;
      expect(web.document.activeElement, input);
    });

    test('manual keeps the focus when a guard redirects', () async {
      await router.navigateByUrl(
          '/guarded', const NavigationBehaviorOptions(focusReset: NavigationResetBehavior.manual));
      await navigation.transition?.finished;
      expect(router.url, '/search?q=redirected$precommit');
      expect(web.document.activeElement, input);
    });
  });
}
