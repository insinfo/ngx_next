// Port of angular/packages/common/test/location/location_spec.ts and
// provide_location_mocks_spec.ts, plus tests of the strategies, the server
// platform location and the URL parser.
import 'package:ngx_next/src/common/location/injectables.dart';
import 'package:ngx_next/src/common/location/location.dart';
import 'package:ngx_next/src/common/location/location_strategy.dart';
import 'package:ngx_next/src/common/location/platform_location.dart';
import 'package:ngx_next/src/common/location/server_platform_location.dart';
import 'package:ngx_next/src/common/location/subject.dart';
import 'package:ngx_next/src/common/location/testing/testing.dart';
import 'package:ngx_next/src/common/location/url_parts.dart';
import 'package:ngx_next/src/common/location/util.dart';
import 'package:ngx_next/src/common/location/viewport_scroller.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/platform/server/render.dart' show INITIAL_URL;
import 'package:test/test.dart';

EnvironmentInjector _injector(List<Object> providers) {
  ensureLocationInjectables();
  return EnvironmentInjector(providers, Injector.nullInjector, scopes: const {'root', 'platform'});
}

void main() {
  group('stripTrailingSlash', () {
    test('should strip single character slash', () {
      expect(stripTrailingSlash('/'), '');
    });

    test('should normalize strip a trailing slash', () {
      expect(stripTrailingSlash('/a/b/'), '/a/b');
    });

    test('should ignore query params when stripping a slash', () {
      expect(stripTrailingSlash('/a/b/?param=1'), '/a/b?param=1');
    });

    test('should not remove slashes inside query params', () {
      expect(stripTrailingSlash('/a/b?p=/c/'), '/a/b?p=/c/');
    });

    test('should not remove slashes after a pound sign', () {
      expect(stripTrailingSlash('/a/b#p=/c/'), '/a/b#p=/c/');
    });
  });

  group('joinWithSlash / normalizeQueryParams', () {
    test('joinWithSlash', () {
      expect(joinWithSlash('', '/a'), '/a');
      expect(joinWithSlash('/a', ''), '/a');
      expect(joinWithSlash('/a/', '/b'), '/a/b');
      expect(joinWithSlash('/a/', 'b'), '/a/b');
      expect(joinWithSlash('/a', '/b'), '/a/b');
      expect(joinWithSlash('/a', 'b'), '/a/b');
    });

    test('normalizeQueryParams', () {
      expect(normalizeQueryParams(''), '');
      expect(normalizeQueryParams('a=1'), '?a=1');
      expect(normalizeQueryParams('?a=1'), '?a=1');
    });
  });

  group('location.getState()', () {
    late Location location;

    setUp(() {
      final injector = _injector([
        const ClassProvider(LocationStrategy, PathLocationStrategy.fromInjector),
        FactoryProvider(PlatformLocation, () => MockPlatformLocation()),
        const ClassProvider(Location, Location.fromInjector),
      ]);
      location = injector.get<Location>(Location);
    });

    test('should get the state object', () {
      expect(location.getState(), isNull);
      location.go('/test', '', {'foo': 'bar'});
      expect(location.getState(), {'foo': 'bar'});
    });

    test('should work after using back button', () {
      expect(location.getState(), isNull);
      location.go('/test1', '', {'url': 'test1'});
      location.go('/test2', '', {'url': 'test2'});
      expect(location.getState(), {'url': 'test2'});
      location.back();
      expect(location.getState(), {'url': 'test1'});
    });

    test('should work after using forward button', () {
      expect(location.getState(), isNull);
      location.go('/test1', '', {'url': 'test1'});
      location.go('/test2', '', {'url': 'test2'});
      expect(location.getState(), {'url': 'test2'});
      location.back();
      expect(location.getState(), {'url': 'test1'});
      location.forward();
      expect(location.getState(), {'url': 'test2'});
    });

    test('should work after using location.historyGo()', () {
      expect(location.getState(), isNull);
      location.go('/test1', '', {'url': 'test1'});
      location.go('/test2', '', {'url': 'test2'});
      location.go('/test3', '', {'url': 'test3'});
      expect(location.getState(), {'url': 'test3'});

      location.historyGo(-2);
      expect(location.getState(), {'url': 'test1'});

      location.historyGo(2);
      expect(location.getState(), {'url': 'test3'});

      location.go('/test3', '', {'url': 'test4'});
      location.historyGo(0);
      expect(location.getState(), {'url': 'test4'});

      location.historyGo();
      expect(location.getState(), {'url': 'test4'});

      // Out of bounds: the state does not change.
      location.historyGo(100);
      expect(location.getState(), {'url': 'test4'});

      location.historyGo(-100);
      expect(location.getState(), {'url': 'test4'});

      location.back();
      expect(location.getState(), {'url': 'test3'});
    });

    test('path() follows go/replaceState', () {
      location.go('/a', 'x=1');
      expect(location.path(), '/a?x=1');
      location.replaceState('/b');
      expect(location.path(), '/b');
      location.back();
      expect(location.path(), '');
    });
  });

  group('location.onUrlChange()', () {
    late EnvironmentInjector injector;
    late Location location;
    late MockLocationStrategy locationStrategy;

    setUp(() {
      injector = _injector([
        const ClassProvider(LocationStrategy, MockLocationStrategy.new),
        FactoryProvider(PlatformLocation, () => MockPlatformLocation()),
        const ClassProvider(Location, Location.fromInjector),
      ]);
      location = injector.get<Location>(Location);
      locationStrategy = injector.get<LocationStrategy>(LocationStrategy) as MockLocationStrategy;
    });

    test('should unregister a URL change listener and unsubscribe when the injector is destroyed', () {
      var calls = 0;
      final removeUrlChangeFn = location.onUrlChange((url, state) => calls++);
      location.go('x');
      expect(calls, 1);

      removeUrlChangeFn();
      location.go('y');
      expect(calls, 1);

      var otherCalls = 0;
      location.onUrlChange((url, state) => otherCalls++);
      injector.destroy();
      // The listeners are unregistered when the injector (root view) is
      // destroyed, although the returned function wasn't invoked.
      locationStrategy.simulatePopState('/z');
      expect(otherCalls, 0);
    });

    test('should only notify listeners once when multiple listeners are registered', () {
      var notificationCount = 0;
      location.onUrlChange((url, state) => notificationCount += 1);
      location.onUrlChange((url, state) {});
      expect(notificationCount, 0);
      locationStrategy.simulatePopState('/test');
      expect(notificationCount, 1);
    });

    test('notifies url and state on go()', () {
      final changes = <String>[];
      location.onUrlChange((url, state) => changes.add('$url $state'));
      location.go('/a', 'b=1', {'s': 1});
      location.replaceState('/c');
      expect(changes, ['/a?b=1 {s: 1}', '/c null']);
    });

    test('should not report a UA visual transition when the platform event does not provide one', () {
      bool? hasUAVisualTransition;
      location.subscribe((event) => hasUAVisualTransition = event.hasUAVisualTransition);
      locationStrategy.simulatePopState('/test');
      expect(hasUAVisualTransition, isFalse);
    });

    test('subscribe receives popstate events with the normalized url', () {
      final events = <PopStateEvent>[];
      final sub = location.subscribe(events.add);
      locationStrategy.simulatePopState('/test');
      sub.cancel();
      locationStrategy.simulatePopState('/other');
      expect(events.map((e) => '${e.type} ${e.url} ${e.pop}'), ['popstate /test true']);
    });
  });

  group('location.normalize(url) should return only route', () {
    const basePath = '/en';
    const route = '/go/to/there';
    const url = basePath + route;
    String getBaseHref(String origin) => '$origin$basePath/';

    Location locationWithBaseHref(String baseHref) => _injector([
          ValueProvider(APP_BASE_HREF, baseHref),
          FactoryProvider(PlatformLocation, () => MockPlatformLocation()),
        ]).get<Location>(Location);

    test('in case APP_BASE_HREF starts with http:', () {
      expect(locationWithBaseHref(getBaseHref('http://example.com')).normalize(url), route);
    });

    test('in case APP_BASE_HREF starts with https:', () {
      expect(locationWithBaseHref(getBaseHref('https://example.com')).normalize(url), route);
    });

    test('in case APP_BASE_HREF starts with no protocol', () {
      expect(locationWithBaseHref(getBaseHref('//example.com')).normalize(url), route);
    });

    test('in case APP_BASE_HREF starts with no origin', () {
      expect(locationWithBaseHref(getBaseHref('')).normalize(url), route);
    });
  });

  group('location.normalize(url) should return properly normalized url', () {
    Location locationWithBaseHref(String baseHref) => _injector([
          ValueProvider(APP_BASE_HREF, baseHref),
          FactoryProvider(PlatformLocation, () => MockPlatformLocation()),
        ]).get<Location>(Location);

    test('in case url starts with the substring equals APP_BASE_HREF', () {
      const baseHref = '/en';
      const path = '/enigma';
      final location = locationWithBaseHref(baseHref);
      expect(location.normalize(path), path);
      expect(location.normalize(baseHref), '');
      expect(location.normalize(baseHref + path), path);
      expect(location.normalize('$baseHref?param1=123'), '?param1=123');
      expect(location.normalize('$baseHref;param1=123'), ';param1=123');
      expect(location.normalize('$baseHref#anchor1'), '#anchor1');
    });

    test('in case APP_BASE_HREF contains characters that have special meaning in a regex', () {
      const baseHref = 'c:/users/name(test)/en';
      const path = '/test-path';
      final location = locationWithBaseHref(baseHref);
      expect(location.normalize(path), path);
      expect(location.normalize(baseHref), '');
      expect(location.normalize(baseHref + path), path);
    });

    test('should only strip a literal /index.html suffix, not arbitrary characters', () {
      final location = locationWithBaseHref('/en');
      expect(location.normalize('/en/page/indexXhtml'), '/page/indexXhtml');
      expect(location.normalize('/en/page/index_html'), '/page/index_html');
      expect(location.normalize('/en/page/index.html'), '/page');
    });
  });

  group('PathLocationStrategy', () {
    test('prepareExternalUrl joins the base href', () {
      final platform = MockPlatformLocation();
      expect(PathLocationStrategy(platform, '/app/').prepareExternalUrl('/a'), '/app/a');
      expect(PathLocationStrategy(platform, '/app').prepareExternalUrl('a'), '/app/a');
      expect(PathLocationStrategy(platform, '').prepareExternalUrl('/a'), '/a');
    });

    test('path() includes the search and optionally the hash', () {
      final platform = MockPlatformLocation(const MockPlatformLocationConfig(startUrl: 'http://x.com/a/b?q=1#h'));
      final strategy = PathLocationStrategy(platform, '/');
      expect(strategy.path(), '/a/b?q=1');
      expect(strategy.path(true), '/a/b?q=1#h');
    });

    test('pushState/replaceState write the external url', () {
      final platform = MockPlatformLocation();
      final strategy = PathLocationStrategy(platform, '/app/');
      strategy.pushState(null, '', '/x', 'y=1');
      expect(platform.url, '/app/x?y=1');
      strategy.replaceState({'k': 1}, '', '/z', '');
      expect(platform.url, '/app/z');
      expect(platform.getState(), {'k': 1});
    });

    test('defaults the base href to the <base> element', () {
      final platform = MockPlatformLocation(const MockPlatformLocationConfig(appBaseHref: '/base/'));
      expect(PathLocationStrategy(platform).getBaseHref(), '/base/');
    });
  });

  group('HashLocationStrategy', () {
    test('path() reads the hash', () {
      final platform = MockPlatformLocation(const MockPlatformLocationConfig(startUrl: 'http://x.com/#/a/b?c=1'));
      final strategy = HashLocationStrategy(platform);
      expect(strategy.path(), '/a/b?c=1');
    });

    test('prepareExternalUrl prefixes with #', () {
      final strategy = HashLocationStrategy(MockPlatformLocation());
      expect(strategy.prepareExternalUrl('/a'), '#/a');
      expect(strategy.prepareExternalUrl(''), '');
      expect(HashLocationStrategy(MockPlatformLocation(), '/app').prepareExternalUrl('/a'), '#/app/a');
    });

    test('pushState writes the hash url', () {
      final platform = MockPlatformLocation();
      HashLocationStrategy(platform).pushState(null, '', '/a', 'b=2');
      expect(platform.hash, '#/a?b=2');
    });

    test('Location over the hash strategy', () {
      final platform = MockPlatformLocation();
      final location = Location(HashLocationStrategy(platform));
      location.go('/one');
      expect(location.path(), '/one');
      expect(location.prepareExternalUrl('/two'), '#/two');
    });
  });

  group('MockPlatformLocation', () {
    test('starts at the configured url and strips the base href', () {
      final l = MockPlatformLocation(
          const MockPlatformLocationConfig(startUrl: 'http://foo.com/base/a?x=1#y', appBaseHref: '/base'));
      expect(l.hostname, 'foo.com');
      expect(l.protocol, 'http:');
      expect(l.pathname, '/a');
      expect(l.search, '?x=1');
      expect(l.hash, '#y');
    });

    test('emits popstate and hashchange on back()', () {
      final l = MockPlatformLocation();
      final events = <String>[];
      l.onPopState((e) => events.add('${e.type} ${e.oldUrl} -> ${e.newUrl}'));
      l.onHashChange((e) => events.add('${e.type} ${e.oldUrl} -> ${e.newUrl}'));
      l.pushState(null, '', '/a#h');
      l.back();
      expect(events, ['popstate /a#h -> /', 'hashchange /a#h -> /']);
    });

    test('copies the history state', () {
      final l = MockPlatformLocation();
      final state = {'a': 1};
      l.pushState(state, '', '/x');
      state['a'] = 2;
      expect(l.getState(), {'a': 1});
    });
  });

  group('SpyLocation', () {
    test('records url changes', () {
      final l = SpyLocation();
      l.go('/a');
      l.go('/b', 'c=1');
      l.replaceState('/d');
      expect(l.urlChanges, ['/a', '/b?c=1', 'replace: /d']);
      expect(l.path(), '/d');
      l.back();
      expect(l.path(), '/a');
    });

    test('simulateHashChange fires popstate then hashchange', () {
      final l = SpyLocation();
      final types = <String?>[];
      l.subscribe((e) => types.add(e.type));
      l.simulateHashChange('/x');
      expect(types, ['popstate', 'hashchange']);
      expect(l.urlChanges, ['hash: /x']);
    });

    test('isCurrentPathEqualTo ignores a trailing slash', () {
      final l = SpyLocation()..setInitialPath('/a/');
      expect(l.isCurrentPathEqualTo('/a'), isTrue);
      expect(l.isCurrentPathEqualTo('/a/', 'x=1'), isFalse);
    });
  });

  group('provideLocationMocks', () {
    test('should mock Location and LocationStrategy classes', () {
      final injector = _injector(provideLocationMocks());
      expect(injector.get<Location>(Location), isA<SpyLocation>());
      expect(injector.get<LocationStrategy>(LocationStrategy), isA<MockLocationStrategy>());
    });
  });

  group('ServerPlatformLocation', () {
    test('parses the requested url', () {
      final l = ServerPlatformLocation(url: '/a/b?c=1#d');
      expect(l.pathname, '/a/b');
      expect(l.search, '?c=1');
      expect(l.hash, '#d');
      expect(l.hostname, 'localhost');
      expect(l.href, 'http://localhost/a/b?c=1#d');
      expect(l.requestedUrl, '/a/b?c=1#d');
    });

    test('absolute requested urls keep their origin', () {
      final l = ServerPlatformLocation(url: 'https://shop.example:8443/x');
      expect(l.protocol, 'https:');
      expect(l.hostname, 'shop.example');
      expect(l.port, '8443');
      expect(l.pathname, '/x');
    });

    test('navigations stay in the origin of an absolute requested url', () {
      // As requested by SSR servers (Angular's CommonEngine passes
      // `${protocol}://${host}${originalUrl}`); the router then commits its
      // navigation with a path. Found by the e2e router app.
      final l = ServerPlatformLocation(url: 'http://127.0.0.1:4200/login?returnUrl=%2Fadmin');
      l.replaceState(null, '', '/login?returnUrl=%2Fadmin');
      expect(l.href, 'http://127.0.0.1:4200/login?returnUrl=%2Fadmin');
      l.pushState(null, '', '/admin');
      expect(l.href, 'http://127.0.0.1:4200/admin');
      expect(() => l.replaceState(null, '', 'http://localhost/admin'), throwsStateError);
    });

    test('pushState/replaceState update the url', () {
      final l = ServerPlatformLocation(url: '/a');
      l.pushState(null, '', '/b?x=1');
      expect(l.url, '/b?x=1');
      expect(l.requestedUrl, '/a');
      l.replaceState(null, '', 'c');
      expect(l.url, '/c');
    });

    test('rejects origin changes and protocol relative urls', () {
      final l = ServerPlatformLocation(url: '/a');
      expect(() => l.replaceState(null, '', 'http://evil.com/'), throwsStateError);
      expect(() => l.replaceState(null, '', '//evil.com/'), throwsStateError);
    });

    test('emits hashchange asynchronously', () async {
      final l = ServerPlatformLocation(url: '/a');
      final events = <String>[];
      l.onHashChange((e) => events.add('${e.oldUrl} -> ${e.newUrl}'));
      l.replaceState(null, '', '/a#x');
      expect(events, isEmpty);
      await Future<void>.value();
      expect(events, ['/a -> /a#x']);
    });

    test('is the default PlatformLocation outside of the browser, fed from INITIAL_URL', () {
      final injector = _injector([const ValueProvider(INITIAL_URL, '/from/request?q=1')]);
      final platformLocation = injector.get<PlatformLocation>(PlatformLocation);
      expect(platformLocation, isA<ServerPlatformLocation>());
      expect(injector.get<Location>(Location).path(), '/from/request?q=1');
    });

    test('history traversal is unsupported', () {
      final l = ServerPlatformLocation();
      expect(l.back, throwsUnsupportedError);
      expect(l.forward, throwsUnsupportedError);
      expect(l.getState(), isNull);
    });
  });

  group('parseUrlParts', () {
    test('resolves relative references and dot segments', () {
      final base = parseUrlParts('http://h.com/a/b/c?q#f');
      expect(parseUrlParts('d', base: base).url, '/a/b/d');
      expect(parseUrlParts('../d', base: base).url, '/a/d');
      expect(parseUrlParts('./d/./e/../f', base: base).url, '/a/b/d/f');
      expect(parseUrlParts('?x', base: base).url, '/a/b/c?x');
      expect(parseUrlParts('#y', base: base).url, '/a/b/c?q#y');
      expect(parseUrlParts('/%2e%2E/z', base: base).url, '/z');
    });

    test('normalizes scheme, host and default ports', () {
      final p = parseUrlParts(' HTTP://Example.COM:80/a\\b ');
      expect(p.protocol, 'http:');
      expect(p.hostname, 'example.com');
      expect(p.port, '');
      expect(p.pathname, '/a/b');
    });
  });

  group('ViewportScroller', () {
    test('NullViewportScroller does nothing', () {
      const s = NullViewportScroller();
      expect(s.getScrollPosition(), [0, 0]);
      s.scrollToPosition([1, 2]);
      s.scrollToAnchor('a');
      s.setOffset([1, 2]);
      s.setHistoryScrollRestoration(HistoryScrollRestoration.manual);
    });

    test('is the default outside of the browser', () {
      expect(_injector(const []).get<ViewportScroller>(ViewportScroller), isA<NullViewportScroller>());
    });

    test('viewportOffsetGetter accepts lists and functions', () {
      expect(viewportOffsetGetter(const <num>[1, 2])(), [1, 2]);
      expect(viewportOffsetGetter(() => <num>[3, 4])(), [3, 4]);
      expect(() => viewportOffsetGetter('x'), throwsArgumentError);
    });
  });

  group('Subject', () {
    test('delivers re-entrant events depth-first', () {
      final s = Subject<int>();
      final log = <String>[];
      s.listen((v) {
        log.add('a$v');
        if (v == 1) s.add(2);
      });
      s.listen((v) => log.add('b$v'));
      s.add(1);
      expect(log, ['a1', 'a2', 'b2', 'b1']);
    });

    test('BehaviorSubject replays the current value in a microtask, then later values in order', () async {
      final s = BehaviorSubject<int>(1);
      final log = <int>[];
      s.listen(log.add);
      expect(log, isEmpty);
      s.add(2);
      expect(s.value, 2);
      await Future<void>.value();
      expect(log, [1, 2]);
      s.add(3);
      expect(log, [1, 2, 3]);
    });

    test('BehaviorSubject.changes skips the replay', () {
      final s = BehaviorSubject<int>(1);
      final log = <int>[];
      s.changes.listen(log.add);
      s.add(2);
      expect(log, [2]);
    });

    test('BehaviorSubject works with Stream combinators', () async {
      final s = BehaviorSubject<int>(5);
      expect(await s.first, 5);
      expect(await s.map((v) => v * 2).first, 10);
    });
  });
}
