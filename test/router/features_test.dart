// Lazy loading, preloading and the `provideRouter` features (port of parts
// of integration.spec "lazy loading", router_preloader.spec,
// provide_router.spec, page_title_strategy.spec and router_scroller.spec).
import 'dart:async';

import 'package:ngx_next/src/common/location/location_strategy.dart';
import 'package:ngx_next/src/common/location/platform_location.dart';
import 'package:ngx_next/src/common/location/viewport_scroller.dart';
import 'package:ngx_next/src/core/application_ref.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/hydration/tokens.dart';
import 'package:ngx_next/src/core/render/dom_adapter.dart';
import 'package:ngx_next/src/core/view/change_detection_scheduler.dart' show PendingTasks;
import 'package:ngx_next/src/router/router_library.dart';
import 'package:test/test.dart';

import 'helpers.dart';

final simpleCmp = cmp('simple-cmp', ['simple']);
final lazyCmp = cmp('lazy-cmp', ['lazy']);

class FakeViewportScroller extends ViewportScroller {
  final List<String> log = [];
  List<num> position = const [0, 0];

  @override
  List<num> getScrollPosition() => position;

  @override
  void scrollToAnchor(String anchor, [ScrollOptions? options]) => log.add('anchor:$anchor');

  @override
  void scrollToPosition(List<num> position, [ScrollOptions? options]) => log.add('position:${position.join(',')}');

  @override
  void setHistoryScrollRestoration(HistoryScrollRestoration scrollRestoration) =>
      log.add('restoration:${scrollRestoration.name}');

  @override
  void setOffset(Object offset) {}
}

void main() {
  setUp(TCmp.log.clear);

  group('lazy loading', () {
    test('loadComponent loads the component once and emits config load events', () async {
      var loads = 0;
      final route = Route(
          path: 'lazy',
          loadComponent: () async {
            loads++;
            return lazyCmp;
          });
      final t = await createTestApp([route, Route(path: 'simple', component: simpleCmp)]);
      final events = recordEvents(t.router);
      await t.navigateByUrl('/lazy');
      expect(t.text, 'lazy');
      expect(events.whereType<RouteConfigLoadStart>().map((e) => e.route), [route]);
      expect(events.whereType<RouteConfigLoadEnd>().map((e) => e.route), [route]);
      await t.navigateByUrl('/simple');
      await t.navigateByUrl('/lazy');
      expect(t.text, 'lazy');
      expect(loads, 1);
      t.destroy();
    });

    test('loadChildren loads child routes', () async {
      var loads = 0;
      final t = await createTestApp([
        Route(
            path: 'lazy',
            loadChildren: () async {
              loads++;
              return [
                Route(path: 'loaded', component: cmp('loaded-cmp', ['loaded'])),
                Route(path: '', component: lazyCmp),
              ];
            }),
      ]);
      expect(await t.navigateByUrl('/lazy/loaded'), isTrue);
      expect(t.text, 'loaded');
      expect(await t.navigateByUrl('/lazy'), isTrue);
      expect(t.text, 'lazy');
      expect(loads, 1);
      t.destroy();
    });

    test('concurrent loads of the same route are shared', () async {
      var loads = 0;
      final route = Route(
          path: 'lazy',
          loadChildren: () async {
            loads++;
            await delay(5);
            return [Route(path: '', component: lazyCmp)];
          });
      final t = await createTestApp([route]);
      final loader = t.injector.get<RouterConfigLoader>(RouterConfigLoader);
      final a = loader.loadChildren(t.injector, route);
      final b = loader.loadChildren(t.injector, route);
      expect(identical(a, b), isTrue);
      await Future.wait([a, b]);
      expect(loads, 1);
      t.destroy();
    });

    test('canLoad false prevents loading the children', () async {
      var loads = 0;
      final t = await createTestApp([
        Route(
            path: 'lazy',
            canLoad: [(r, s) => false],
            loadChildren: () {
              loads++;
              return [Route(path: '', component: lazyCmp)];
            }),
      ]);
      final events = recordEvents(t.router);
      expect(await t.navigateByUrl('/lazy'), isFalse);
      expect(loads, 0);
      expect(eventsOf(events), ['NavigationStart /lazy', 'NavigationCancel /lazy']);
      t.destroy();
    });

    test('a failing loader errors the navigation and can be retried', () async {
      var fail = true;
      final t = await createTestApp([
        Route(
            path: 'lazy',
            loadChildren: () async {
              if (fail) throw StateError('boom');
              return [Route(path: '', component: lazyCmp)];
            }),
      ]);
      final events = recordEvents(t.router);
      await expectLater(t.router.navigateByUrl('/lazy'), throwsA(isA<StateError>()));
      expect(events.whereType<NavigationError>(), hasLength(1));
      fail = false;
      expect(await t.navigateByUrl('/lazy'), isTrue);
      expect(t.text, 'lazy');
      t.destroy();
    });

    test('route providers create an environment injector for the route', () async {
      const token = InjectionToken<String>('token');
      final seen = <String>[];
      final t = await createTestApp([
        Route(path: 'p', providers: const [
          ValueProvider(token, 'parent')
        ], children: [
          Route(
              path: 'c',
              component: cmp('c', [], (c) => seen.add(c.injector.get<String>(token))),
              canActivate: [
                (r, s) {
                  seen.add(inject<String>(token));
                  return true;
                }
              ]),
        ]),
      ]);
      await t.navigateByUrl('/p/c');
      expect(seen, ['parent', 'parent']);
      t.destroy();
    });

    test('PreloadAllModules preloads lazy children after navigation', () async {
      var loads = 0;
      final t = await createTestApp([
        Route(path: '', component: simpleCmp),
        Route(
            path: 'lazy',
            loadChildren: () async {
              loads++;
              return [
                Route(
                    path: 'nested',
                    loadChildren: () async {
                      loads++;
                      return [Route(path: '', component: lazyCmp)];
                    }),
              ];
            }),
      ], features: [
        withPreloading(PreloadAllModules)
      ]);
      await t.advance();
      await delay(10);
      expect(loads, 2);
      expect(await t.navigateByUrl('/lazy/nested'), isTrue);
      expect(loads, 2);
      expect(t.text, 'lazy');
      t.destroy();
    });

    test('NoPreloading does not preload', () async {
      var loads = 0;
      final t = await createTestApp([
        Route(path: '', component: simpleCmp),
        Route(
            path: 'lazy',
            loadChildren: () {
              loads++;
              return [Route(path: '', component: lazyCmp)];
            }),
      ], features: [
        withPreloading(NoPreloading)
      ]);
      await t.advance();
      await delay(10);
      expect(loads, 0);
      t.destroy();
    });
  });

  group('initial navigation', () {
    test('enabledNonBlocking navigates after bootstrap', () async {
      final t = await createTestApp([Route(path: 'a', component: simpleCmp)], initialPath: '/a');
      expect(t.text, 'simple');
      expect(t.router.navigated, isTrue);
      t.destroy();
    });

    test('withEnabledBlockingInitialNavigation runs guards and resolvers before the bootstrap', () async {
      final log = <String>[];
      final t = await createTestApp(
        [
          Route(path: 'a', component: simpleCmp, resolve: {
            'x': (r, s) {
              log.add('resolve');
              return later('x');
            }
          }),
        ],
        initialPath: '/a',
        features: [withEnabledBlockingInitialNavigation()],
        rootDef: cmp('root-cmp', [const OutletPart()], (c) => log.add('bootstrap')),
        providers: [
          EnvironmentInitializer(() {
            inject<Router>(Router).events.listen((e) {
              if (e is NavigationStart || e is ResolveEnd || e is ActivationEnd || e is NavigationEnd) {
                log.add('${e.runtimeType}');
              }
            });
          }),
        ],
      );
      expect(t.text, 'simple');
      expect(log, ['NavigationStart', 'resolve', 'ResolveEnd', 'bootstrap', 'ActivationEnd', 'NavigationEnd']);
      t.destroy();
    });

    test('withDisabledInitialNavigation does not navigate, but listens to location changes', () async {
      final t = await createTestApp([Route(path: 'a', component: simpleCmp)],
          initialPath: '/a', features: [withDisabledInitialNavigation()]);
      expect(t.router.navigated, isFalse);
      expect(t.text, '');
      t.simulateLocationChange('/a');
      await t.advance();
      expect(t.text, 'simple');
      t.destroy();
    });
  });

  group('features', () {
    test('withHashLocation uses the hash location strategy', () async {
      final t = await createTestApp([Route(path: 'a', component: simpleCmp)], features: [withHashLocation()]);
      expect(t.injector.get<LocationStrategy>(LocationStrategy), isA<HashLocationStrategy>());
      await t.navigateByUrl('/a');
      expect(t.injector.get<PlatformLocation>(PlatformLocation).hash, '#/a');
      t.destroy();
    });

    test('withRouterConfig sets the router options', () async {
      final t = await createTestApp([Route(path: 'a', component: simpleCmp)],
          features: [withRouterConfig(const RouterConfigOptions(onSameUrlNavigation: OnSameUrlNavigation.reload))]);
      await t.navigateByUrl('/a');
      final events = recordEvents(t.router);
      expect(await t.navigateByUrl('/a'), isTrue);
      expect(events.whereType<NavigationEnd>(), hasLength(1));
      t.destroy();
    });

    test('withNavigationErrorHandler can redirect', () async {
      final errors = <Object>[];
      final t = await createTestApp([
        Route(path: 'a', component: simpleCmp, canActivate: [(r, s) => throw StateError('nope')]),
        Route(path: 'error', component: cmp('error-cmp', ['error'])),
      ], features: [
        withNavigationErrorHandler((e) {
          errors.add(e.error!);
          return RedirectCommand(inject<Router>(Router).parseUrl('/error'));
        })
      ]);
      await t.router.navigateByUrl('/a').then((v) => v, onError: (Object e) => false);
      await t.advance();
      expect(errors.single, isA<StateError>());
      expect(t.location.path(), '/error');
      expect(t.text, 'error');
      t.destroy();
    });

    test('title strategy sets the document title from route titles', () async {
      final t = await createTestApp([
        Route(path: 'a', title: 'Static', component: simpleCmp),
        Route(path: 'b', title: (r, s) => later('Resolved ${r.params['x'] ?? ''}'), component: simpleCmp),
        Route(path: 'parent', title: 'Parent', component: cmp('p', [const OutletPart()]), children: [
          Route(path: 'child', title: 'Child', component: simpleCmp),
          Route(path: 'none', component: simpleCmp),
        ]),
      ]);
      final dom = t.injector.get<DomAdapter>(DomAdapter);
      await t.navigateByUrl('/a');
      expect(dom.getTitle(), 'Static');
      await t.navigateByUrl('/b;x=1');
      expect(dom.getTitle(), 'Resolved 1');
      await t.navigateByUrl('/parent/child');
      expect(dom.getTitle(), 'Child');
      await t.navigateByUrl('/parent/none');
      expect(dom.getTitle(), 'Parent');
      final route = (t.rootCmp.outlets.single.component! as TCmp).route!;
      expect(route.snapshot.title, 'Parent');
      t.destroy();
    });

    test('a custom TitleStrategy replaces the default one', () async {
      final titles = <String?>[];
      final t = await createTestApp([Route(path: 'a', title: 'A', component: simpleCmp)],
          providers: [ValueProvider(TitleStrategy, _RecordingTitleStrategy(titles))]);
      await t.navigateByUrl('/a');
      // The initial navigation (to '') also updates the title.
      expect(titles, [null, 'A']);
      t.destroy();
    });

    test('withInMemoryScrolling scrolls to anchors, top, and restores on popstate', () async {
      final scroller = FakeViewportScroller();
      final t = await createTestApp([
        Route(path: 'a', component: simpleCmp),
        Route(path: 'b', component: simpleCmp),
      ], features: [
        withInMemoryScrolling(const InMemoryScrollingOptions(
            anchorScrolling: AnchorScrolling.enabled, scrollPositionRestoration: ScrollPositionRestoration.enabled))
      ], providers: [
        ValueProvider(ViewportScroller, scroller)
      ]);
      final scrolls = <Scroll>[];
      t.router.events.listen((e) {
        if (e is Scroll) scrolls.add(e);
      });
      expect(scroller.log.first, 'restoration:manual');
      scroller.log.clear();

      await t.navigateByUrl('/a');
      await delay();
      expect(scroller.log, ['position:0,0']);
      scroller.position = const [0, 500];

      await t.navigateByUrl('/b#frag');
      await delay();
      expect(scroller.log, ['position:0,0', 'anchor:frag']);
      expect(scrolls.last.anchor, 'frag');
      expect(scrolls.last.position, isNull);

      t.location.back();
      await t.advance();
      await delay();
      expect(scrolls.last.position, [0, 500]);
      expect(scroller.log.last, 'position:0,500');
      t.destroy();
    });

    for (final mode in [ScrollPositionRestoration.enabled, ScrollPositionRestoration.top]) {
      test('does not scroll while hydrating (${mode.name})', () async {
        final scroller = FakeViewportScroller();
        // Hydration is in progress until the application is stable.
        final pending = Completer<void>();
        final t = await createTestApp([
          Route(path: 'a', component: simpleCmp),
          Route(path: 'b', component: simpleCmp),
        ], features: [
          withInMemoryScrolling(InMemoryScrollingOptions(scrollPositionRestoration: mode))
        ], providers: [
          ValueProvider(ViewportScroller, scroller),
          ValueProvider(IS_HYDRATION_DOM_REUSE_ENABLED, true),
          provideEnvironmentInitializer(() {
            final done = inject<PendingTasks>(PendingTasks).add();
            pending.future.then((_) => done());
          }),
        ], advance: false); // It would wait for the application to be stable.
        scroller.log.clear();

        expect(await t.router.navigateByUrl('/a'), isTrue);
        expect(await t.router.navigateByUrl('/a?filter=active'), isTrue);
        await delay();
        expect(scroller.log, isEmpty);

        pending.complete();
        await t.injector.get<ApplicationRef>(ApplicationRef).whenStable();
        await delay();
        expect(scroller.log, isEmpty);

        await t.navigateByUrl('/b');
        await delay();
        expect(scroller.log, ['position:0,0']);
        t.destroy();
      });
    }

    test('withViewTransitions falls back to a plain navigation without view transitions', () async {
      final t = await createTestApp([Route(path: 'a', component: simpleCmp)], features: [withViewTransitions()]);
      expect(await t.navigateByUrl('/a'), isTrue);
      expect(t.text, 'simple');
      t.destroy();
      // Browsers have view transitions, and the test renders to the server DOM.
    }, testOn: 'vm');

    test('withDebugTracing logs the router events', () async {
      final printed = <String>[];
      await runZoned(() async {
        final t = await createTestApp([Route(path: 'a', component: simpleCmp)], features: [withDebugTracing()]);
        await t.navigateByUrl('/a');
        expect(t.text, 'simple');
        t.destroy();
      }, zoneSpecification: ZoneSpecification(print: (self, parent, zone, line) => printed.add(line)));
      expect(printed, contains('Router Event: NavigationStart'));
      expect(printed, contains('NavigationEnd(id: 2, url: \'/a\', urlAfterRedirects: \'/a\')'));
    });
  });
}

class _RecordingTitleStrategy extends TitleStrategy {
  _RecordingTitleStrategy(this.titles);
  final List<String?> titles;

  @override
  void updateTitle(RouterStateSnapshot snapshot) => titles.add(buildTitle(snapshot));
}
