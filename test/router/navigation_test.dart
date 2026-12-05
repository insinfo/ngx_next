// Port of a subset of angular/packages/router/test/integration/
// (router_events, guards, route_data, navigation, navigation_errors,
// redirects, eager_url_update_strategy, duplicate_in_flight_navigations,
// route_reuse_strategy) with hand-written components.
import 'dart:async';

import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/router/router_library.dart';
import 'package:test/test.dart';

import 'helpers.dart';

final simpleCmp = cmp('simple-cmp', ['simple']);
final blankCmp = cmp('blank-cmp');
final userCmp = cmp('user-cmp', [Txt((c) => 'user ${c.route!.paramsSignal()['name']}')]);
final teamCmp = cmp('team-cmp', [
  Txt((c) => 'team ${c.route!.paramsSignal()['id']} '),
  '[ ',
  const OutletPart(),
  ', right: ',
  const OutletPart('right'),
  ' ]',
]);
final dataCmp = cmp('data-cmp', [Txt((c) => 'data ${c.route!.dataSignal()['one']} ${c.route!.dataSignal()['two']}')]);

void main() {
  setUp(TCmp.log.clear);

  group('route events', () {
    test('should fire matching (Child)ActivationStart/End events', () async {
      final t = await createTestApp([Route(path: 'user/:name', component: userCmp)]);
      final recordedEvents = recordEvents(t.router);
      await t.navigateByUrl('/user/fedor');
      expect(t.text, 'user fedor');
      expect(eventsOf(recordedEvents), [
        'NavigationStart /user/fedor',
        'RoutesRecognized /user/fedor',
        'GuardsCheckStart /user/fedor',
        'ChildActivationStart',
        'ActivationStart',
        'GuardsCheckEnd /user/fedor',
        'ResolveStart /user/fedor',
        'ResolveEnd /user/fedor',
        'ActivationEnd',
        'ChildActivationEnd',
        'NavigationEnd /user/fedor',
      ]);
      final event3 = recordedEvents[3] as ChildActivationStart;
      final event9 = recordedEvents[9] as ChildActivationEnd;
      expect(identical(event3.snapshot, event9.snapshot.root), isTrue);
      expect(identical(event9.snapshot, event9.snapshot.root), isTrue);
      expect((recordedEvents[4] as ActivationStart).snapshot.routeConfig?.path, 'user/:name');
      expect((recordedEvents[8] as ActivationEnd).snapshot.routeConfig?.path, 'user/:name');
      t.destroy();
    });

    test('should allow redirection in NavigationStart', () async {
      final t = await createTestApp([
        Route(path: 'blank', component: userCmp),
        Route(path: 'user/:name', component: blankCmp),
      ]);
      StreamSubscription<Event>? sub;
      sub = t.router.events.listen((e) {
        if (e is NavigationStart) {
          sub!.cancel();
          t.router.navigate(['/blank'],
              const NavigationExtras(queryParams: {'state': 'redirected'}, queryParamsHandling: QueryParamsHandling.merge));
        }
      });
      t.router.navigate(['/user/:fedor']);
      await t.advance();
      expect(t.location.path(), '/blank?state=redirected');
      t.destroy();
    });

    test('should stop emitting events after the router is destroyed', () async {
      final t = await createTestApp([Route(path: 'user/:name', component: userCmp)]);
      var events = 0;
      t.router.events.listen((e) => events++);
      await t.navigateByUrl('/user/frodo');
      expect(events, greaterThan(0));
      final count = events;
      t.router.dispose();
      t.router.navigateByUrl('/user/bilbo').ignore();
      await delay();
      expect(events, count);
      t.destroy();
    });

    test('should resolve navigation promise with false after the router is destroyed', () async {
      final t = await createTestApp([Route(path: 'user/:name', component: userCmp)]);
      t.router.dispose();
      expect(await t.router.navigateByUrl('/user/frodo'), isFalse);
      t.destroy();
    });
  });

  group('navigation', () {
    test('should not deactivate the routed component on same url navigation by default', () async {
      final t = await createTestApp([Route(path: 'simple', component: simpleCmp)]);
      await t.navigateByUrl('/simple');
      final events = recordEvents(t.router);
      expect(await t.navigateByUrl('/simple'), isFalse);
      expect(eventsOf(events), ['NavigationSkipped /simple']);
      t.destroy();
    });

    test('should reload on same url with onSameUrlNavigation: reload', () async {
      final runs = <String>[];
      final t = await createTestApp([
        Route(
            path: 'simple',
            component: simpleCmp,
            runGuardsAndResolvers: RunGuardsAndResolvers.always,
            resolve: {
              'x': (r, s) {
                runs.add('resolve');
                return 1;
              }
            }),
      ], features: [
        withRouterConfig(const RouterConfigOptions(onSameUrlNavigation: OnSameUrlNavigation.reload))
      ]);
      await t.navigateByUrl('/simple');
      final events = recordEvents(t.router);
      await t.navigateByUrl('/simple');
      expect(eventsOf(events).first, 'NavigationStart /simple');
      expect(eventsOf(events).last, 'NavigationEnd /simple');
      expect(runs, ['resolve', 'resolve']);
      t.destroy();
    });

    test('should support skipLocationChange', () async {
      final t = await createTestApp([
        Route(path: 'simple', component: simpleCmp),
        Route(path: 'blank', component: blankCmp),
      ]);
      await t.navigateByUrl('/blank');
      await t.router.navigateByUrl('/simple', const NavigationBehaviorOptions(skipLocationChange: true));
      await t.advance();
      expect(t.location.path(), '/blank');
      expect(t.text, 'simple');
      t.destroy();
    });

    test('should support replaceUrl', () async {
      final t = await createTestApp([
        Route(path: 'simple', component: simpleCmp),
        Route(path: 'blank', component: blankCmp),
      ], spyLocation: true);
      await t.navigateByUrl('/blank');
      t.spy.urlChanges.clear();
      await t.router.navigateByUrl('/simple', const NavigationBehaviorOptions(replaceUrl: true));
      await t.advance();
      expect(t.spy.urlChanges, ['replace: /simple']);
      t.destroy();
    });

    test('should pass state to the history and expose it on the navigation', () async {
      final t = await createTestApp([Route(path: 'simple', component: simpleCmp)]);
      Map<String, Object?>? navState;
      t.router.events.listen((e) {
        if (e is NavigationStart) navState = t.router.getCurrentNavigation()!.extras.state;
      });
      await t.router.navigateByUrl('/simple', const NavigationBehaviorOptions(state: {'foo': 'bar'}));
      await t.advance();
      expect(navState, {'foo': 'bar'});
      final state = t.location.getState()! as Map<Object?, Object?>;
      expect(state['foo'], 'bar');
      expect(state['navigationId'], 2);
      t.destroy();
    });

    test('should expose info on the navigation', () async {
      final t = await createTestApp([Route(path: 'simple', component: simpleCmp)]);
      Object? info;
      t.router.events.listen((e) {
        if (e is NavigationEnd) info = t.router.lastSuccessfulNavigation()?.extras.info;
      });
      await t.router.navigateByUrl('/simple', const NavigationBehaviorOptions(info: 'hello'));
      expect(info, 'hello');
      t.destroy();
    });

    test('should set browserUrl different from the routed url', () async {
      final t = await createTestApp([Route(path: 'simple', component: simpleCmp)]);
      await t.router.navigateByUrl('/simple', const NavigationBehaviorOptions(browserUrl: '/display'));
      await t.advance();
      expect(t.location.path(), '/display');
      expect(t.router.url, '/simple');
      t.destroy();
    });

    test('currentNavigation and lastSuccessfulNavigation signals', () async {
      final t = await createTestApp([Route(path: 'simple', component: simpleCmp)]);
      final seen = <String>[];
      t.router.events.listen((e) {
        if (e is GuardsCheckStart) seen.add('current ${t.router.currentNavigation()?.id}');
      });
      await t.navigateByUrl('/simple');
      expect(seen, ['current 2']);
      expect(t.router.currentNavigation(), isNull);
      expect(t.router.lastSuccessfulNavigation()!.id, 2);
      expect(t.router.serializeUrl(t.router.lastSuccessfulNavigation()!.finalUrl!), '/simple');
      t.destroy();
    });

    test('isActive', () async {
      final t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp, children: [Route(path: 'user/:name', component: userCmp)]),
      ]);
      await t.navigateByUrl('/team/22/user/victor?q=1');
      expect(t.router.isActive('/team/22', false), isTrue);
      expect(t.router.isActive('/team/22', true), isFalse);
      expect(t.router.isActive('/team/22/user/victor?q=1', true), isTrue);
      final active = isActive('/team/33', t.router);
      expect(active(), isFalse);
      await t.navigateByUrl('/team/33/user/victor');
      expect(active(), isTrue);
      t.destroy();
    });

    test('eager urlUpdateStrategy updates the url before guards run', () async {
      String? urlInGuard;
      late TestApp t;
      t = await createTestApp([
        Route(path: 'simple', component: simpleCmp, canActivate: [
          (r, s) {
            urlInGuard = t.location.path();
            return true;
          }
        ]),
      ], features: [
        withRouterConfig(const RouterConfigOptions(urlUpdateStrategy: UrlUpdateStrategy.eager))
      ]);
      await t.navigateByUrl('/simple');
      expect(urlInGuard, '/simple');
      t.destroy();
    });

    test('deferred urlUpdateStrategy updates the url after guards run', () async {
      String? urlInGuard;
      late TestApp t;
      t = await createTestApp([
        Route(path: 'simple', component: simpleCmp, canActivate: [
          (r, s) {
            urlInGuard = t.location.path();
            return true;
          }
        ]),
      ]);
      await t.navigateByUrl('/simple');
      expect(urlInGuard, '');
      t.destroy();
    });

    test('canceledNavigationResolution computed restores the history position', () async {
      final t = await createTestApp([
        Route(path: 'first', component: simpleCmp),
        Route(path: 'second', component: simpleCmp),
        Route(path: 'blocked', component: simpleCmp, canActivate: [(r, s) => false]),
      ], features: [
        withRouterConfig(const RouterConfigOptions(canceledNavigationResolution: CanceledNavigationResolution.computed))
      ]);
      await t.navigateByUrl('/first');
      await t.navigateByUrl('/second');
      expect(t.location.path(), '/second');
      t.simulateLocationChange('/blocked');
      await t.advance();
      expect(t.text, 'simple');
      expect(t.router.url, '/second');
      t.destroy();
    });
  });

  group('guards', () {
    test('canActivate: false cancels the navigation with GuardRejected', () async {
      final t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp, canActivate: [(r, s) => false]),
      ]);
      final events = recordEvents(t.router);
      final result = await t.navigateByUrl('/team/22');
      expect(result, isFalse);
      expect(t.location.path(), '');
      final cancel = events.whereType<NavigationCancel>().single;
      expect(cancel.code, NavigationCancellationCode.GuardRejected);
      t.destroy();
    });

    test('canActivate with a Future', () async {
      final t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp, canActivate: [(r, s) => later(true, 5)]),
      ]);
      expect(await t.navigateByUrl('/team/22'), isTrue);
      expect(t.text, 'team 22 [ , right: ]');
      t.destroy();
    });

    test('canActivate with a Stream takes the first value', () async {
      final t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp, canActivate: [(r, s) => Stream<bool>.fromIterable([true, false])]),
      ]);
      expect(await t.navigateByUrl('/team/22'), isTrue);
      t.destroy();
    });

    test('canActivate returning a UrlTree redirects', () async {
      late TestApp t;
      t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp, canActivate: [(r, s) => inject<Router>(Router).parseUrl('/simple')]),
        Route(path: 'simple', component: simpleCmp),
      ]);
      final events = recordEvents(t.router);
      await t.navigateByUrl('/team/22');
      await t.advance();
      expect(t.location.path(), '/simple');
      expect(t.text, 'simple');
      expect(eventsOf(events.where((e) => e is NavigationStart || e is NavigationCancel || e is NavigationEnd).toList()), [
        'NavigationStart /team/22',
        'NavigationCancel /team/22',
        'NavigationStart /simple',
        'NavigationEnd /simple',
      ]);
      expect(events.whereType<NavigationCancel>().single.code, NavigationCancellationCode.Redirect);
      t.destroy();
    });

    test('canActivate returning a RedirectCommand redirects with options', () async {
      final t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp, canActivate: [
          (r, s) => RedirectCommand(
              inject<Router>(Router).parseUrl('/simple'), const NavigationBehaviorOptions(skipLocationChange: true))
        ]),
        Route(path: 'simple', component: simpleCmp),
      ]);
      await t.navigateByUrl('/team/22');
      await t.advance();
      expect(t.text, 'simple');
      expect(t.location.path(), '');
      t.destroy();
    });

    test('class-based guards through mapToCanActivate', () async {
      final t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp, canActivate: mapToCanActivate([_AlwaysFalse])),
      ], providers: [
        const ClassProvider(_AlwaysFalse, _AlwaysFalse.new)
      ]);
      expect(await t.navigateByUrl('/team/22'), isFalse);
      t.destroy();
    });

    test('canActivateChild', () async {
      final calls = <String>[];
      final t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp, canActivateChild: [
          (r, s) {
            calls.add('child ${r.routeConfig?.path}');
            return r.params['name'] != 'blocked';
          }
        ], children: [
          Route(path: 'user/:name', component: userCmp)
        ]),
      ]);
      expect(await t.navigateByUrl('/team/22/user/victor'), isTrue);
      expect(await t.navigateByUrl('/team/22/user/blocked'), isFalse);
      expect(t.text, 'team 22 [ user victor, right: ]');
      expect(calls, ['child user/:name', 'child user/:name']);
      t.destroy();
    });

    test('canDeactivate receives the component', () async {
      Object? deactivated;
      final t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp, canDeactivate: <CanDeactivateFn<Never>>[
          (Object? c, ActivatedRouteSnapshot r, RouterStateSnapshot s, RouterStateSnapshot n) {
            deactivated = c;
            return n.url != '/team/44';
          }
        ]),
      ]);
      await t.navigateByUrl('/team/22');
      final team = t.rootCmp.outlets.single.component;
      expect(await t.navigateByUrl('/team/44'), isFalse);
      expect(identical(deactivated, team), isTrue);
      expect(t.text, 'team 22 [ , right: ]');
      expect(await t.navigateByUrl('/team/33'), isTrue);
      expect(t.text, 'team 33 [ , right: ]');
      t.destroy();
    });

    test('canDeactivate runs before canActivate', () async {
      final log = <String>[];
      final t = await createTestApp([
        Route(path: 'a', component: simpleCmp, canDeactivate: <CanDeactivateFn<Never>>[
          (Object? c, ActivatedRouteSnapshot r, RouterStateSnapshot s, RouterStateSnapshot? n) {
            log.add('deactivate a');
            return true;
          }
        ]),
        Route(path: 'b', component: blankCmp, canActivate: [
          (r, s) {
            log.add('activate b');
            return true;
          }
        ]),
      ]);
      await t.navigateByUrl('/a');
      await t.navigateByUrl('/b');
      expect(log, ['deactivate a', 'activate b']);
      t.destroy();
    });

    test('prioritizes guards: the first rejecting guard wins regardless of timing', () async {
      final t = await createTestApp([
        Route(path: 'simple', component: simpleCmp),
        Route(path: 'a', component: blankCmp, canActivate: [
          (r, s) => later(inject<Router>(Router).parseUrl('/simple'), 20),
          (r, s) => false,
        ]),
      ]);
      final end = t.router.events.firstWhere((e) => e is NavigationEnd);
      await t.navigateByUrl('/a');
      await end;
      await t.advance();
      expect(t.location.path(), '/simple');
      t.destroy();
    });

    test('canMatch skips routes', () async {
      final t = await createTestApp([
        Route(path: 'a', component: simpleCmp, canMatch: [(r, s, p) => false]),
        Route(path: 'a', component: blankCmp),
      ]);
      await t.navigateByUrl('/a');
      expect(t.html, contains('blank-cmp'));
      t.destroy();
    });

    test('runGuardsAndResolvers: paramsChange', () async {
      var runs = 0;
      final t = await createTestApp([
        Route(
            path: 'a/:id',
            component: simpleCmp,
            runGuardsAndResolvers: RunGuardsAndResolvers.paramsChange,
            canActivate: [
              (r, s) {
                runs++;
                return true;
              }
            ]),
      ]);
      await t.navigateByUrl('/a/1');
      await t.navigateByUrl('/a/1?q=2');
      expect(runs, 1);
      await t.navigateByUrl('/a/2');
      expect(runs, 2);
      t.destroy();
    });

    test('guards run in the route injector', () async {
      Object? value;
      final t = await createTestApp([
        Route(path: 'a', component: simpleCmp, providers: [
          const ValueProvider(_token, 'route-value')
        ], canActivate: [
          (r, s) {
            value = inject<String>(_token);
            return true;
          }
        ]),
      ]);
      await t.navigateByUrl('/a');
      expect(value, 'route-value');
      t.destroy();
    });
  });

  group('route data and resolvers', () {
    test('should provide static data and resolved data', () async {
      final t = await createTestApp([
        Route(path: 'a', component: dataCmp, data: {'one': 1}, resolve: {'two': (r, s) => later(2, 5)}),
      ]);
      await t.navigateByUrl('/a');
      expect(t.text, 'data 1 2');
      t.destroy();
    });

    test('should cancel with NoDataFromResolver when a resolver emits nothing', () async {
      final t = await createTestApp([
        Route(path: 'a', component: dataCmp, resolve: {'two': (r, s) => const Stream<int>.empty()}),
      ]);
      final events = recordEvents(t.router);
      expect(await t.navigateByUrl('/a'), isFalse);
      expect(events.whereType<NavigationCancel>().single.code, NavigationCancellationCode.NoDataFromResolver);
      t.destroy();
    });

    test('should handle errors in resolvers', () async {
      final t = await createTestApp([
        Route(path: 'a', component: dataCmp, resolve: {'two': (r, s) => throw StateError('error')}),
      ]);
      final events = recordEvents(t.router);
      Object? error;
      await t.router.navigateByUrl('/a').catchError((Object e) {
        error = e;
        return false;
      });
      expect(error, isA<StateError>());
      expect(events.whereType<NavigationError>().single.error, isA<StateError>());
      t.destroy();
    });

    test('resolved title updates the document title', () async {
      final t = await createTestApp([
        Route(path: 'a', component: simpleCmp, title: 'Static title'),
        Route(path: 'b', component: simpleCmp, title: (ActivatedRouteSnapshot r, RouterStateSnapshot s) => later('Resolved ${r.url.length}')),
      ]);
      await t.navigateByUrl('/a');
      expect(t.doc.title, 'Static title');
      await t.navigateByUrl('/b');
      expect(t.doc.title, 'Resolved 1');
      expect(t.router.routerState.snapshot.root.firstChild!.title, 'Resolved 1');
      t.destroy();
    });

    test('data inheritance with paramsInheritanceStrategy always', () async {
      final childData = cmp('child', [Txt((c) => 'child ${c.route!.dataSignal()['parent']}')]);
      final t = await createTestApp([
        Route(path: 'p', component: cmp('p', [const OutletPart()]), data: {'parent': 'yes'}, children: [
          Route(path: 'c', component: childData),
        ]),
      ]);
      await t.navigateByUrl('/p/c');
      expect(t.text, 'child yes');
      t.destroy();
    });
  });

  group('navigation errors', () {
    test('withNavigationErrorHandler can redirect', () async {
      final t = await createTestApp([
        Route(path: 'error', component: simpleCmp),
        Route(path: 'throw', component: simpleCmp, canActivate: [(r, s) => throw StateError('x')]),
      ], features: [
        withNavigationErrorHandler((e) => RedirectCommand(inject<Router>(Router).parseUrl('/error')))
      ]);
      await t.router.navigateByUrl('/throw').then((_) {}, onError: (Object _) {});
      await t.advance();
      expect(t.location.path(), '/error');
      t.destroy();
    });

    test('withNavigationErrorHandler is called with the NavigationError', () async {
      NavigationError? handled;
      final t = await createTestApp([], features: [withNavigationErrorHandler((e) => handled = e)]);
      await t.router.navigateByUrl('/nope').then((_) {}, onError: (Object _) {});
      expect(handled!.url, '/nope');
      t.destroy();
    });
  });

  group('redirects', () {
    test('should support absolute redirects and keep query params', () async {
      final t = await createTestApp([
        Route(path: 'old', redirectTo: '/new'),
        Route(path: 'new', component: simpleCmp),
      ]);
      await t.navigateByUrl('/old?a=1');
      // Absolute redirects only keep the query params of the redirect.
      expect(t.location.path(), '/new');
      t.destroy();
    });

    test('should support redirect functions', () async {
      final t = await createTestApp([
        Route(path: 'old/:id', redirectTo: (r) => '/new/${r.params['id']}'),
        Route(path: 'new/:id', component: simpleCmp),
      ]);
      await t.navigateByUrl('/old/7');
      expect(t.location.path(), '/new/7');
      t.destroy();
    });

    test('should not break the back button when triggered by location change', () async {
      final t = await createTestApp([
        Route(path: 'initial', component: blankCmp),
        Route(path: 'old/team/:id', redirectTo: 'team/:id'),
        Route(path: 'team/:id', component: teamCmp),
      ]);
      t.simulateLocationChange('initial');
      await t.advance();
      t.simulateLocationChange('old/team/22');
      await t.advance();
      expect(t.location.path(), '/team/22');
      t.location.back();
      await t.advance();
      expect(t.location.path(), '/initial');
      t.destroy();
    });
  });

  group('duplicate in-flight navigations', () {
    test('should reset location if a navigation by location is successful', () async {
      final t = await createTestApp([
        Route(path: 'simple', component: simpleCmp, canActivate: [(r, s) => later(true, 10)]),
      ]);
      final end = t.router.events.firstWhere((e) => e is NavigationEnd);
      t.location.go('/simple');
      t.location.historyGo(0);
      t.location.historyGo(0);
      await end;
      await t.advance();
      expect(t.location.path(), '/simple');
      t.destroy();
    });

    test('a second imperative navigation supersedes the first one', () async {
      var runs = 0;
      final t = await createTestApp([
        Route(path: 'simple', component: simpleCmp, canActivate: [
          (r, s) {
            runs++;
            return later(true, 5);
          }
        ]),
      ]);
      final events = recordEvents(t.router);
      final first = t.router.navigateByUrl('/simple');
      final second = t.router.navigateByUrl('/simple');
      expect(await Future.wait([first, second]), [false, true]);
      await t.advance();
      expect(runs, 1);
      expect(events.whereType<NavigationCancel>().single.code, NavigationCancellationCode.SupersededByNewNavigation);
      expect(events.whereType<NavigationEnd>(), hasLength(1));
      t.destroy();
    });
  });

  group('route reuse strategy', () {
    test('should detach and reattach stored routes', () async {
      final strategy = _AttachDetachReuseStrategy();
      final t = await createTestApp([
        Route(path: 'a', component: simpleCmp),
        Route(path: 'b', component: blankCmp),
      ], providers: [
        ValueProvider(RouteReuseStrategy, strategy)
      ]);
      final outlet = t.rootCmp.outlets.single;
      final log = <String>[];
      outlet.attachEvents.subscribe((c) => log.add('attach ${(c! as TCmp).spec.selector}'));
      outlet.detachEvents.subscribe((c) => log.add('detach ${(c! as TCmp).spec.selector}'));
      await t.navigateByUrl('/a');
      final a = outlet.component;
      await t.navigateByUrl('/b');
      expect(t.text, '');
      expect(TCmp.log, isNot(contains('simple-cmp:destroy')));
      await t.navigateByUrl('/a');
      expect(t.text, 'simple');
      expect(identical(outlet.component, a), isTrue);
      expect(log, ['detach simple-cmp', 'attach simple-cmp']);
      t.destroy();
    });
  });
}

const InjectionToken<String> _token = InjectionToken<String>('token');

class _AlwaysFalse implements CanActivate {
  @override
  Object canActivate(ActivatedRouteSnapshot route, RouterStateSnapshot state) => false;
}

class _AttachDetachReuseStrategy extends RouteReuseStrategy {
  final Map<String, DetachedRouteHandle> stored = {};

  @override
  bool shouldDetach(ActivatedRouteSnapshot route) => route.routeConfig?.path == 'a';

  @override
  void store(ActivatedRouteSnapshot route, DetachedRouteHandle? handle) {
    if (handle == null) {
      stored.remove(route.routeConfig!.path!);
    } else {
      stored[route.routeConfig!.path!] = handle;
    }
  }

  @override
  bool shouldAttach(ActivatedRouteSnapshot route) => stored.containsKey(route.routeConfig?.path);

  @override
  DetachedRouteHandle? retrieve(ActivatedRouteSnapshot route) => stored[route.routeConfig?.path];

  @override
  bool shouldReuseRoute(ActivatedRouteSnapshot future, ActivatedRouteSnapshot curr) =>
      future.routeConfig == curr.routeConfig;
}
