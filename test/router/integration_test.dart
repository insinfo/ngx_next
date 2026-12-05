// Port of a subset of angular/packages/router/test/integration/*.spec.ts
// with hand-written components (see helpers.dart).
import 'dart:async';

import 'package:ngx_next/src/router/router_library.dart';
import 'package:test/test.dart';

import 'helpers.dart';

final simpleCmp = cmp('simple-cmp', ['simple']);
final blankCmp = cmp('blank-cmp');
final teamCmp = cmp('team-cmp', [
  Txt((c) => 'team ${c.route!.paramsSignal()['id']} '),
  '[ ',
  const OutletPart(),
  ', right: ',
  const OutletPart('right'),
  ' ]',
]);
final userCmp = cmp('user-cmp', [Txt((c) => 'user ${c.route!.paramsSignal()['name']}')]);
final wrapperCmp = cmp('wrapper', [const OutletPart()]);
final twoOutletsCmp = cmp('two-outlets-cmp', ['[ ', const OutletPart(), ', aux: ', const OutletPart('aux'), ' ]']);
final queryCmp = cmp('query-cmp', [
  Txt((c) => 'query: ${c.route!.queryParamMapSignal().get('name')} fragment: ${c.route!.fragmentSignal()}'),
]);

void main() {
  setUp(TCmp.log.clear);

  group('Integration', () {
    test('should navigate with a provided config', () async {
      final t = await createTestApp([Route(path: 'simple', component: simpleCmp)]);
      await t.navigateByUrl('/simple');
      expect(t.location.path(), '/simple');
      expect(t.text, 'simple');
      t.destroy();
    });

    test('should navigate from ngOnInit hook', () async {
      final t = await createTestApp([
        Route(path: '', component: simpleCmp),
        Route(path: 'one', component: simpleCmp),
      ], rootDef: cmp('root-cmp', [const OutletPart()], (c) {
        scheduleMicrotask(() => c.injector.get<Router>(Router).navigateByUrl('/one'));
      }));
      await t.advance();
      expect(t.location.path(), '/one');
      t.destroy();
    });

    test('should not render the routed component before the navigation', () async {
      final t = await createTestApp([Route(path: 'simple', component: simpleCmp)], advance: false);
      expect(t.text, '');
      await t.advance();
      t.destroy();
    });

    test('should navigate to the initial path', () async {
      final t = await createTestApp([Route(path: 'simple', component: simpleCmp)], initialPath: '/simple');
      expect(t.text, 'simple');
      t.destroy();
    });

    test('should update location when navigating', () async {
      final t = await createTestApp([Route(path: 'team/:id', component: teamCmp)]);
      await t.navigateByUrl('/team/22');
      expect(t.location.path(), '/team/22');
      await t.navigateByUrl('/team/33');
      expect(t.location.path(), '/team/33');
      expect(t.text, 'team 33 [ , right: ]');
      t.destroy();
    });

    test('should navigate when locations changes', () async {
      final t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp, children: [Route(path: 'user/:name', component: userCmp)]),
      ]);
      final events = recordEvents(t.router);
      await t.navigateByUrl('/team/22/user/victor');
      t.simulateLocationChange('/team/22/user/fedor');
      await t.advance();
      t.simulateLocationChange('/team/22/user/fedor');
      await t.advance();
      expect(t.text, 'team 22 [ user fedor, right: ]');
      final navs = events.whereType<NavigationStart>().map((e) => '${e.url} ${e.navigationTrigger.name}').toList();
      // The second location change to the same URL is skipped.
      expect(navs, ['/team/22/user/victor imperative', '/team/22/user/fedor popstate']);
      t.destroy();
    });

    test('should update the location when the matched route does not change', () async {
      final t = await createTestApp([Route(path: '**', component: simpleCmp)]);
      await t.navigateByUrl('/one/two');
      expect(t.location.path(), '/one/two');
      expect(t.text, 'simple');
      await t.navigateByUrl('/three/four');
      expect(t.location.path(), '/three/four');
      expect(t.text, 'simple');
      t.destroy();
    });

    test('should navigate back and forward', () async {
      final t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp, children: [
          Route(path: 'simple', component: simpleCmp),
          Route(path: 'user/:name', component: userCmp),
        ]),
      ]);
      await t.navigateByUrl('/team/33/simple');
      expect(t.location.path(), '/team/33/simple');
      await t.navigateByUrl('/team/22/user/victor');
      t.location.back();
      await t.advance();
      expect(t.location.path(), '/team/33/simple');
      expect(t.text, 'team 33 [ simple, right: ]');
      t.location.forward();
      await t.advance();
      expect(t.location.path(), '/team/22/user/victor');
      expect(t.text, 'team 22 [ user victor, right: ]');
      t.destroy();
    });

    test('should navigate to same component with different params', () async {
      final t = await createTestApp([Route(path: 'team/:id', component: teamCmp)]);
      await t.navigateByUrl('/team/22');
      expect(t.text, 'team 22 [ , right: ]');
      final team = t.rootCmp.outlets.single.component! as TCmp;
      await t.navigateByUrl('/team/33');
      expect(t.text, 'team 33 [ , right: ]');
      expect(identical(t.rootCmp.outlets.single.component, team), isTrue);
      expect(team.recordedParams, [
        {'id': '22'},
        {'id': '33'},
      ]);
      expect(team.snapshotParams, [
        {'id': '22'},
        {'id': '33'},
      ]);
      t.destroy();
    });

    test('should handle componentless paths', () async {
      final t = await createTestApp([
        Route(path: 'parent/:id', children: [
          Route(path: 'simple', component: simpleCmp),
          Route(path: 'user/:name', component: userCmp, outlet: 'right'),
        ]),
        Route(path: 'user/:name', component: userCmp),
      ], rootDef: cmp('root-cmp', ['primary [', const OutletPart(), '] right [', const OutletPart('right'), ']']));
      // navigate to a componentless route
      await t.navigateByUrl('/parent/11/(simple//right:user/victor)');
      expect(t.location.path(), '/parent/11/(simple//right:user/victor)');
      expect(t.text, 'primary [simple] right [user victor]');
      // navigate to the same route with different params (reuse)
      await t.navigateByUrl('/parent/22/(simple//right:user/fedor)');
      expect(t.location.path(), '/parent/22/(simple//right:user/fedor)');
      expect(t.text, 'primary [simple] right [user fedor]');
      // navigate to a normal route (check deactivation)
      await t.navigateByUrl('/user/victor');
      expect(t.location.path(), '/user/victor');
      expect(t.text, 'primary [user victor] right []');
      // navigate back to a componentless route
      await t.navigateByUrl('/parent/11/(simple//right:user/victor)');
      expect(t.location.path(), '/parent/11/(simple//right:user/victor)');
      expect(t.text, 'primary [simple] right [user victor]');
      t.destroy();
    });

    test('should support secondary routes', () async {
      final t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp, children: [
          Route(path: 'user/:name', component: userCmp),
          Route(path: 'simple', component: simpleCmp, outlet: 'right'),
        ]),
      ]);
      await t.navigateByUrl('/team/22/(user/victor//right:simple)');
      expect(t.text, 'team 22 [ user victor, right: simple ]');
      t.destroy();
    });

    test('should support secondary routes in separate commands', () async {
      final t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp, children: [
          Route(path: 'user/:name', component: userCmp),
          Route(path: 'simple', component: simpleCmp, outlet: 'right'),
        ]),
      ]);
      await t.navigateByUrl('/team/22/user/victor');
      t.router.navigate([
        'team',
        22,
        {
          'outlets': {'right': 'simple'}
        }
      ]);
      await t.advance();
      expect(t.text, 'team 22 [ user victor, right: simple ]');
      t.destroy();
    });

    test('should deactivate outlets', () async {
      final t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp, children: [
          Route(path: 'user/:name', component: userCmp),
          Route(path: 'simple', component: simpleCmp, outlet: 'right'),
        ]),
      ]);
      await t.navigateByUrl('/team/22/(user/victor//right:simple)');
      await t.navigateByUrl('/team/22/user/victor');
      expect(t.text, 'team 22 [ user victor, right: ]');
      t.destroy();
    });

    test('should deactivate nested outlets', () async {
      final t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp, children: [
          Route(path: 'user/:name', component: userCmp),
          Route(path: 'simple', component: simpleCmp, outlet: 'right'),
        ]),
        Route(path: '', component: blankCmp),
      ]);
      await t.navigateByUrl('/team/22/(user/victor//right:simple)');
      await t.navigateByUrl('/');
      expect(t.text, '');
      t.destroy();
    });

    test('should set query params and fragment', () async {
      final t = await createTestApp([Route(path: 'query', component: queryCmp)]);
      await t.navigateByUrl('/query?name=1#fragment1');
      expect(t.text, 'query: 1 fragment: fragment1');
      await t.navigateByUrl('/query?name=2#fragment2');
      expect(t.text, 'query: 2 fragment: fragment2');
      t.destroy();
    });

    test('should handle empty or missing fragments', () async {
      final t = await createTestApp([Route(path: 'query', component: queryCmp)]);
      await t.navigateByUrl('/query#');
      expect(t.text, 'query: null fragment:');
      await t.navigateByUrl('/query');
      expect(t.text, 'query: null fragment: null');
      t.destroy();
    });

    test('should ignore null and undefined query params', () async {
      final t = await createTestApp([Route(path: 'query', component: simpleCmp)]);
      t.router.navigate([
        'query'
      ], const NavigationExtras(queryParams: {
        'name': 1,
        'age': null,
        'page': null,
      }));
      await t.advance();
      expect(t.location.path(), '/query?name=1');
      t.destroy();
    });

    test('should push params only when they change', () async {
      final t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp, children: [Route(path: 'user/:name', component: userCmp)]),
      ]);
      await t.navigateByUrl('/team/22/user/victor');
      final team = t.rootCmp.outlets.single.component! as TCmp;
      final user = team.outlets.first.component! as TCmp;
      expect(team.recordedParams, [
        {'id': '22'}
      ]);
      // Angular v22 defaults `paramsInheritanceStrategy` to 'always'.
      expect(user.recordedParams, [
        {'id': '22', 'name': 'victor'}
      ]);
      await t.navigateByUrl('/team/22/user/fedor');
      expect(team.recordedParams, [
        {'id': '22'}
      ]);
      expect(user.recordedParams, [
        {'id': '22', 'name': 'victor'},
        {'id': '22', 'name': 'fedor'}
      ]);
      t.destroy();
    });

    test('should work when navigating to /', () async {
      final t = await createTestApp([
        Route(path: '', pathMatch: PathMatch.full, component: simpleCmp),
        Route(path: 'user/:name', component: userCmp),
      ]);
      await t.navigateByUrl('/user/victor');
      expect(t.text, 'user victor');
      await t.navigateByUrl('/');
      expect(t.text, 'simple');
      t.destroy();
    });

    test('should cancel in-flight navigations', () async {
      final t = await createTestApp([Route(path: 'user/:name', component: userCmp)]);
      await t.navigateByUrl('/user/init');
      final events = recordEvents(t.router);
      final recordedEvents = <String>[];
      t.router.events.listen((e) {
        if (e is NavigationStart || e is NavigationEnd || e is NavigationCancel) {
          recordedEvents.add('${e.runtimeType} ${(e as RouterEvent).url}');
        }
      });
      t.router.navigateByUrl('/user/victor');
      t.router.navigateByUrl('/user/fedor');
      await t.advance();
      expect(t.text, 'user fedor');
      expect(recordedEvents, [
        'NavigationStart /user/victor',
        'NavigationCancel /user/victor',
        'NavigationStart /user/fedor',
        'NavigationEnd /user/fedor',
      ]);
      expect(eventsOf(events).first, 'NavigationStart /user/victor');
      t.destroy();
    });

    test('should properly set currentNavigation when cancelling in-flight navigations', () async {
      final t = await createTestApp([Route(path: 'user/:name', component: userCmp)]);
      await t.navigateByUrl('/user/init');
      t.router.navigateByUrl('/user/victor');
      expect(t.router.getCurrentNavigation(), isNotNull);
      t.router.navigateByUrl('/user/fedor');
      // Due to https://github.com/angular/angular/issues/29389, this would be
      // `false` when running a second navigation.
      expect(t.router.getCurrentNavigation(), isNotNull);
      await t.advance();
      expect(t.router.getCurrentNavigation(), isNull);
      expect(t.text, 'user fedor');
      t.destroy();
    });

    test('should handle failed navigations gracefully', () async {
      final t = await createTestApp([Route(path: 'user/:name', component: userCmp)]);
      final recordedEvents = <String>[];
      t.router.events.listen((e) {
        if (e is RouterEvent) recordedEvents.add('${e.runtimeType} ${e.url}');
      });
      Object? error;
      await t.router.navigateByUrl('/invalid').catchError((Object e) {
        error = e;
        return false;
      });
      expect('$error', contains('NG04002'));
      expect(recordedEvents, ['NavigationStart /invalid', 'NavigationError /invalid']);
      await t.navigateByUrl('/user/fedor');
      expect(t.text, 'user fedor');
      t.destroy();
    });

    test('should be able to resolve navigations to false on error with resolveNavigationPromiseOnError', () async {
      final t = await createTestApp([Route(path: 'user/:name', component: userCmp)],
          features: [withRouterConfig(const RouterConfigOptions(resolveNavigationPromiseOnError: true))]);
      expect(await t.router.navigateByUrl('/invalid'), isFalse);
      t.destroy();
    });

    test('should dispatch NavigationError after the url has been reset back', () async {
      final t = await createTestApp([
        Route(path: 'simple', component: simpleCmp),
        Route(path: 'throwing', component: simpleCmp, canActivate: [(r, s) => throw StateError('boom')]),
      ]);
      await t.navigateByUrl('/simple');
      String? urlAtError;
      t.router.events.listen((e) {
        if (e is NavigationError) urlAtError = t.location.path();
      });
      await t.router.navigateByUrl('/throwing').then((_) {}, onError: (Object _) {});
      await t.advance();
      expect(urlAtError, '/simple');
      expect(t.location.path(), '/simple');
      t.destroy();
    });

    test('should support redirects', () async {
      final t = await createTestApp([
        Route(path: 'old/team/:id', redirectTo: 'team/:id'),
        Route(path: 'team/:id', component: teamCmp),
      ]);
      await t.navigateByUrl('old/team/22');
      expect(t.location.path(), '/team/22');
      t.destroy();
    });

    test('should update Navigation object after redirects are applied', () async {
      final t = await createTestApp([
        Route(path: 'old/team/:id', redirectTo: 'team/:id'),
        Route(path: 'team/:id', component: teamCmp),
      ]);
      UrlTree? initialUrl = UrlTree();
      UrlTree? afterRedirectUrl;
      t.router.events.listen((e) {
        if (e is NavigationStart) initialUrl = t.router.getCurrentNavigation()?.finalUrl;
        if (e is RoutesRecognized) afterRedirectUrl = t.router.getCurrentNavigation()?.finalUrl;
      });
      await t.navigateByUrl('old/team/22');
      expect(initialUrl, isNull);
      expect(t.router.serializeUrl(afterRedirectUrl!), '/team/22');
      t.destroy();
    });

    test('should not break the outlet when navigating with a wildcard', () async {
      final t = await createTestApp([
        Route(path: 'simple', component: simpleCmp),
        Route(path: '**', component: blankCmp),
      ]);
      await t.navigateByUrl('/not-found');
      expect(t.text, '');
      await t.navigateByUrl('/simple');
      expect(t.text, 'simple');
      t.destroy();
    });

    test('should render named outlets of the root component', () async {
      final t = await createTestApp([
        Route(path: 'team/:id', component: teamCmp),
        Route(path: 'simple', component: simpleCmp, outlet: 'aux'),
      ], rootDef: twoOutletsCmp);
      await t.navigateByUrl('/team/22(aux:simple)');
      expect(t.text, '[ team 22 [ , right: ], aux: simple ]');
      await t.navigateByUrl('/team/22');
      expect(t.text, '[ team 22 [ , right: ], aux: ]');
      t.destroy();
    });

    test('should create empty outlet components for named-outlet routes with children', () async {
      final t = await createTestApp([
        Route(path: 'popup', outlet: 'aux', children: [Route(path: 'simple', component: simpleCmp)]),
      ], rootDef: twoOutletsCmp);
      await t.navigateByUrl('/(aux:popup/simple)');
      expect(t.text, '[ , aux: simple ]');
      t.destroy();
    });

    test('lifecycle: routed components get ngOnInit and ngOnDestroy', () async {
      final t = await createTestApp([
        Route(path: 'simple', component: simpleCmp),
        Route(path: 'blank', component: blankCmp),
      ]);
      TCmp.log.clear();
      await t.navigateByUrl('/simple');
      await t.navigateByUrl('/blank');
      expect(TCmp.log, [
        'simple-cmp:create',
        'simple-cmp:init',
        'simple-cmp:destroy',
        'blank-cmp:create',
        'blank-cmp:init',
      ]);
      t.destroy();
    });

    test('outlet emits activate/deactivate', () async {
      final t = await createTestApp([
        Route(path: 'simple', component: simpleCmp),
        Route(path: 'blank', component: blankCmp),
      ]);
      final outlet = t.rootCmp.outlets.single;
      final log = <String>[];
      outlet.activateEvents.subscribe((c) => log.add('activate ${(c! as TCmp).spec.selector}'));
      outlet.deactivateEvents.subscribe((c) => log.add('deactivate ${(c! as TCmp).spec.selector}'));
      await t.navigateByUrl('/simple');
      await t.navigateByUrl('/blank');
      expect(log, ['activate simple-cmp', 'deactivate simple-cmp', 'activate blank-cmp']);
      expect(outlet.isActivated, isTrue);
      expect(outlet.activatedRoute.routeConfig!.path, 'blank');
      t.destroy();
    });
  });
}
