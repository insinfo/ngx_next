// Port of angular/packages/router/test/router_resource_spec.ts and
// router_resource_behavior_spec.ts.
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';
import 'package:ngx_next/router_testing.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/src/router/router_library.dart' show routerResource;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

/// Lets the timers and microtasks that are due run.
Future<void> pause([int ms = 1]) => Future<void>.delayed(Duration(milliseconds: ms));

/// A resource driven by signals, that does not support `reload`.
class CustomResource implements Resource<String?> {
  CustomResource(ResourceStatus status, String? value)
      : status = signal(status),
        value = signal(value);

  @override
  final WritableSignal<String?> value;
  @override
  final WritableSignal<ResourceStatus> status;
  @override
  late final Signal<bool> isLoading = computed(() => status() == ResourceStatus.loading);
  @override
  final Signal<Object?> error = signal<Object?>(null);
  @override
  late final Signal<ResourceSnapshot<String?>> snapshot = computed(() => ResourceValueSnapshot(status(), value()));
  @override
  bool hasValue() => value() != null;
}

Matcher throwsText(String text) => throwsA(predicate((e) => '$e'.contains(text), 'an error with "$text"'));

void main() {
  registerTestBedHooks(setUp, tearDown);

  late Router router;
  late RouterTestingHarness harness;

  Future<void> configure(List<Route> routes, [List<RouterFeature> features = const []]) async {
    TestBed.configureTestingModule(providers: [
      provideRouter(routes, [...features, withRouterResources()])
    ]);
    harness = await RouterTestingHarness.create();
    router = TestBed.inject<Router>(Router);
  }

  Future<Object?> go(String url) => harness.navigateByUrl<Object?>(url);
  ActivatedRoute? child([int depth = 1]) {
    ActivatedRoute? route = router.routerState.root;
    for (var i = 0; i < depth; i++) {
      route = route?.firstChild;
    }
    return route;
  }

  RouterResource<Object?> res(String name, [int depth = 1]) => child(depth)!.resources![name]!;

  ResourceRef<String?> load(Future<String> Function() loader) =>
      resource<String?, Object?>(loader: (_) => loader());

  group('route configuration', () {
    test('runs the resources on the initial navigation and exposes them', () async {
      var loads = 0;
      await configure([
        Route(path: 'test', component: TargetCmpNgDef, resources: (_) => {
          'data': nonBlocking(load(() async => 'loaded ${++loads}')),
        }),
      ]);
      await go('/test');
      await harness.fixture.whenStable();
      expect(res('data').value(), 'loaded 1');
      expect(child()!.snapshot.resources, same(child()!.resources));
    });

    test('keeps the type of the values', () async {
      await configure([
        Route(path: 'test', component: TargetCmpNgDef, resources: (_) => {'data': load(() async => 'x')}),
      ]);
      await go('/test');
      expect(res('data'), isA<RouterResource<String?>>());
    });

    test('supports asynchronous functions with non-blocking resources', () async {
      final loader = Completer<String>();
      await configure([
        Route(path: 'test', component: TargetCmpNgDef, resources: (_) async {
          final data = nonBlocking(load(() => loader.future));
          await pause(5);
          return {'data': data};
        }),
      ]);
      await router.navigateByUrl('/test');
      expect(router.url, '/test');
      expect((res('data').isLoading(), res('data').value()), (true, null));
      loader.complete('async loaded');
      await harness.fixture.whenStable();
      expect((res('data').isLoading(), res('data').value()), (false, 'async loaded'));
    });

    test('supports asynchronous functions with blocking resources', () async {
      final loader = Completer<String>();
      await configure([
        Route(path: 'test', component: TargetCmpNgDef, resources: (_) async {
          final data = load(() => loader.future);
          await pause(5);
          return {'data': data};
        }),
      ]);
      final navigation = go('/test');
      await pause(20);
      expect(router.url, isNot('/test'));
      loader.complete('resolved data');
      await navigation;
      expect((router.url, res('data').value()), ('/test', 'resolved data'));
    });

    for (final blocking in [true, false]) {
      test('ignores the asynchronous function of a superseded navigation (blocking: $blocking)', () async {
        final first = Completer<void>();
        Resource<Object?> data(String value) {
          final resource = load(() async => value);
          return blocking ? resource : nonBlocking(resource);
        }

        await configure([
          Route(path: 'first', component: TargetCmpNgDef, resources: (_) {
            final resource = data('first');
            return first.future.then((_) => {'data': resource});
          }),
          Route(path: 'second', component: TargetCmpNgDef, resources: (_) => {'data': data('second')}),
        ]);
        final superseded = router.navigateByUrl('/first');
        await pause(5);
        await go('/second');
        expect(router.url, '/second');
        first.complete();
        await harness.fixture.whenStable();
        expect(await superseded, false);
        expect((router.url, res('data').value()), ('/second', 'second'));
      });
    }

    test('fails the navigation when the asynchronous function fails', () async {
      await configure([
        Route(path: 'test', component: TargetCmpNgDef, resources: (_) async => throw StateError('Async setup failed')),
      ]);
      await expectLater(go('/test'), throwsText('Async setup failed'));
      expect(router.url, isNot(contains('/test')));
    });

    test('does not run again for the same route', () async {
      var calls = 0;
      await configure([
        Route(path: 'test/:id', component: TargetCmpNgDef, resources: (ctx) => {
          'data': nonBlocking(resource<String?, Object>(
              params: (_) => ctx.params(),
              loader: (_) async {
                calls++;
                return 'loaded';
              })),
        }),
      ]);
      await go('/test/1');
      expect(calls, 1);
      await go('/test/1');
      expect(calls, 1);
    });

    test('supports componentless routes', () async {
      await configure([
        Route(path: 'parent', resources: (_) => {'a': nonBlocking(load(() async => 'parent'))}, children: [
          Route(path: 'componentless', resources: (_) => {'b': nonBlocking(load(() async => 'comp'))}, children: [
            Route(path: 'child', component: TargetCmpNgDef),
          ]),
        ]),
      ]);
      await go('/parent/componentless/child');
      await harness.fixture.whenStable();
      expect((res('a').value(), res('b', 2).value()), ('parent', 'comp'));
    });

    test('leaves the resources null without any', () async {
      await configure([Route(path: 'test', component: TargetCmpNgDef)]);
      await go('/test');
      expect((child()!.resources, child()!.snapshot.resources), (null, null));
    });
  });

  group('blocking resources', () {
    test('load before the route is activated', () async {
      final loader = Completer<String>();
      var loads = 0;
      await configure([
        Route(path: 'test', component: TargetCmpNgDef, resources: (_) => {
          'data': load(() {
            loads++;
            return loader.future;
          }),
        }),
      ]);
      final navigation = go('/test');
      await pause(5);
      expect((router.url, loads), ('/', 1));
      loader.complete('resolved');
      await navigation;
      expect(router.url, '/test');
    });

    test('fail the navigation with their error', () async {
      await configure([
        Route(path: 'test', component: TargetCmpNgDef, resources: (_) => {
          'data': load(() => Future.error(StateError('test error'))),
        }),
      ]);
      final errors = <Object?>[];
      router.events.listen((e) {
        if (e is NavigationError) errors.add(e.error);
      });
      await expectLater(go('/test'), throwsText('test error'));
      expect(router.url, isNot(contains('/test')));
      expect(errors, [isA<StateError>()]);
    });

    test('are retried when the route is reused after an error', () async {
      var fail = false;
      await configure([
        Route(path: 'test/:id', component: TargetCmpNgDef, resources: (_) => {
          'data': load(() async => fail ? throw StateError('Failed') : '1'),
        }),
      ]);
      await go('/test/1');
      final data = res('data');
      fail = true;
      expect(data.reload(), true);
      await harness.fixture.whenStable();
      expect(data.status(), ResourceStatus.error);
      fail = false;
      await router.navigateByUrl(
          '/test/1', const NavigationBehaviorOptions(onSameUrlNavigation: OnSameUrlNavigation.reload));
      expect((router.url, data.status(), data.value()), ('/test/1', ResourceStatus.resolved, '1'));
    });

    test('block when they already have a value', () async {
      var loader = Completer<String>()..complete('val-1');
      await configure([
        Route(path: 'test/:id', component: TargetCmpNgDef, resources: (ctx) => {
          'data': resource<String?, Object>(params: (_) => ctx.params()['id'], loader: (_) => loader.future),
        }),
      ]);
      await go('/test/1');
      final data = res('data');
      expect(data.value(), 'val-1');
      loader = Completer<String>();
      final navigation = go('/test/2');
      await pause();
      expect(router.url, '/test/1');
      loader.complete('val-2');
      await navigation;
      expect((router.url, data.value()), ('/test/2', 'val-2'));
    });

    test('block when they have a default value', () async {
      final loader = Completer<String>();
      await configure([
        Route(path: 'test', component: InputBindingCmpNgDef, resources: (_) => {
          'user': resource<String, Object?>(defaultValue: 'default', loader: (_) => loader.future),
        }),
      ], [
        withComponentInputBinding()
      ]);
      final navigation = harness.navigateByUrl<InputBindingCmp>('/test');
      await pause();
      expect(router.url, isNot('/test'));
      loader.complete('loaded');
      expect((await navigation).user, 'loaded');
      expect((res('user').value(), res('user').isLoading()), ('loaded', false));
    });

    test('do not block when idle', () async {
      await configure([
        Route(path: 'search', component: TargetCmpNgDef, resources: (ctx) => {
          'data': resource<String?, Object>(
              params: (_) => ctx.queryParams()['q'], loader: (r) async => 'Query: ${r.params}'),
        }),
      ]);
      await go('/search');
      expect((router.url, res('data').status(), res('data').value()), ('/search', ResourceStatus.idle, null));
      await go('/search?q=x');
      expect(res('data').value(), 'Query: x');
    });

    test('block until the loading completes, even with a value', () async {
      final custom = CustomResource(ResourceStatus.loading, null);
      await configure([
        Route(path: 'stream', component: TargetCmpNgDef, resources: (_) => {'data': custom}),
      ]);
      final navigation = go('/stream');
      await pause();
      custom.value.set('streamed-1');
      await pause();
      expect(router.url, isNot('/stream'));
      custom.status.set(ResourceStatus.resolved);
      await navigation;
      expect((router.url, res('data').value()), ('/stream', 'streamed-1'));
      // Custom resources may not support reload.
      expect(res('data').reload(), false);
    });

    test('redirect with a RedirectCommand error or with the navigation error handler', () async {
      var handled = 0;
      await configure([
        Route(path: 'command', component: TargetCmpNgDef, resources: (_) => {
          'data': load(() async => throw RedirectCommand(router.parseUrl('/redirected'))),
        }),
        Route(path: 'error', component: TargetCmpNgDef, resources: (_) => {
          'data': load(() async => throw StateError('Resource failed')),
        }),
        Route(path: 'redirected', component: TargetCmpNgDef),
        Route(path: 'handled', component: TargetCmpNgDef),
      ], [
        withNavigationErrorHandler((e) {
          handled++;
          return RedirectCommand(router.parseUrl('/handled'));
        }),
      ]);
      await go('/command');
      expect((router.url, handled), ('/redirected', 0));
      await go('/error');
      expect((router.url, handled), ('/handled', 1));
    });
  });

  test('non-blocking resources expose their error without failing the navigation', () async {
    await configure([
      Route(path: 'test', component: TargetCmpNgDef, resources: (_) => {
        'data': nonBlocking(load(() async => throw StateError('Non-blocking error'))),
      }),
    ]);
    await go('/test');
    await harness.fixture.whenStable();
    expect((router.url, res('data').isLoading()), ('/test', false));
    expect('${res('data').error()}', contains('Non-blocking error'));
  });

  group('navigations', () {
    test('give the resolved data to the resources', () async {
      await configure([
        Route(
          path: 'test',
          component: TargetCmpNgDef,
          resolve: {'id': (ActivatedRouteSnapshot _, RouterStateSnapshot __) => '123'},
          resources: (ctx) => {
            'data': resource<String?, Object>(
                params: (_) => ctx.data()['id'], loader: (r) async => 'user ${r.params}'),
          },
        ),
      ]);
      await go('/test');
      expect(res('data').value(), 'user 123');
    });

    test('keep the state of the resources when rejected', () async {
      var allow = true;
      await configure([
        Route(
          path: 'test/:id',
          component: TargetCmpNgDef,
          canActivate: [(_, __) async => allow],
          resources: (ctx) => {
            'data': nonBlocking(resource<String?, Object>(
                params: (_) => ctx.params()['id'], loader: (r) async => r.params as String)),
          },
        ),
      ]);
      await go('/test/1');
      await harness.fixture.whenStable();
      allow = false;
      await go('/test/2');
      expect((res('data').value(), res('data').isLoading()), ('1', false));
    });

    test('keep it until the previous state is loaded again when they fail', () async {
      var loader = Completer<String>();
      await configure([
        Route(path: 'test/:id', component: TargetCmpNgDef, resources: (ctx) => {
          'data': resource<String?, Object>(
              params: (_) => ctx.params()['id'],
              loader: (r) async => r.params == '2' ? throw StateError('Failed navigation') : loader.future),
        }),
      ]);
      loader.complete('loaded-1');
      await go('/test/1');
      final data = res('data');
      loader = Completer<String>();
      await expectLater(go('/test/2'), throwsText('Failed navigation'));
      await pause();
      expect((data.isLoading(), data.value(), data.status()), (false, 'loaded-1', ResourceStatus.resolved));
      loader.complete('reloaded-1');
      await harness.fixture.whenStable();
      expect((data.isLoading(), data.value()), (false, 'reloaded-1'));
    });

    test('abort the loads of the superseded ones', () async {
      final first = Completer<String>();
      var aborted = false;
      await configure([
        Route(path: 'user/:id', component: TargetCmpNgDef, resources: (ctx) => {
          'user': nonBlocking(resource<String?, Object>(
              params: (_) => ctx.params()['id'],
              loader: (r) {
                if (r.params != '1') return Future.value('user 2');
                r.abortSignal.addListener(() => aborted = true);
                return first.future;
              })),
        }),
      ]);
      unawaited(router.navigateByUrl('/user/1'));
      await pause(5);
      await go('/user/2');
      await harness.fixture.whenStable();
      expect(aborted, true);
      expect(res('user').value(), 'user 2');
      first.complete('user 1');
      await pause();
      expect(res('user').value(), 'user 2');
    });

    test('load the parameters of a navigation superseding one to the same route', () async {
      final loaded = <Object?>[];
      final third = Completer<String>();
      await configure([
        Route(path: 'test/:id', component: TargetCmpNgDef, resources: (ctx) => {
          'data': resource<String?, Object>(
              params: (_) => ctx.params()['id'],
              loader: (r) {
                loaded.add(r.params);
                return switch (r.params) {
                  '2' => Completer<String>().future,
                  '3' => third.future,
                  _ => Future.value('loaded-1'),
                };
              }),
        }),
      ]);
      await go('/test/1');
      unawaited(router.navigateByUrl('/test/2'));
      await pause(5);
      final navigation = go('/test/3');
      await pause(5);
      // The superseded navigation first reverts to the parameters of /test/1:
      // unlike the browser's, the ticks of the VM may run before the next one
      // sets its own, and load them.
      expect(loaded.take(2), ['1', '2']);
      expect(loaded.last, '3');
      expect(router.url, '/test/1');
      third.complete('loaded-3');
      await navigation;
      expect(res('data').value(), 'loaded-3');
    });

    test('hide the loading during the redirects of guards', () async {
      var loader = Completer<String>()..complete('1');
      await configure([
        Route(path: 'target/:id', component: TargetCmpNgDef, resources: (ctx) => {
          'data': resource<String?, Object>(params: (_) => ctx.params()['id'], loader: (_) => loader.future),
        }),
        Route(path: 'bad-link', component: TargetCmpNgDef, canActivate: [(_, __) => router.createUrlTree(['/target/3'])]),
      ]);
      await go('/target/1');
      final data = res('data');
      loader = Completer<String>();
      final navigation = go('/bad-link');
      await pause(10);
      expect((data.isLoading(), data.value()), (false, '1'));
      loader.complete('3');
      await navigation;
      expect((router.url, data.isLoading(), data.value()), ('/target/3', false, '3'));
    });
  });

  group('dependent resources', () {
    ResourceRef<String?> chained(Resource<Object?> Function() source, [Future<String> Function(Object value)? loader]) =>
        resource<String?, Object>(
            params: (c) => c.chain(source()), loader: (r) async => loader == null ? 'of ${r.params}' : loader(r.params));

    test('of the same route', () async {
      final user = Completer<String>();
      await configure([
        Route(path: 'test', component: TargetCmpNgDef, resources: (_) {
          final u = load(() => user.future);
          return {'user': u, 'team': chained(() => u)};
        }),
      ]);
      final navigation = go('/test');
      await pause();
      expect(router.url, isNot('/test'));
      user.complete('u1');
      await navigation;
      expect((res('user').value(), res('team').value()), ('u1', 'of u1'));
    });

    test('of a parent route whose function takes longer', () async {
      final setup = Completer<void>(), parent = Completer<String>(), roles = Completer<String>();
      await configure([
        Route(path: 'user', resources: (_) async {
          final injector = inject<Injector>(Injector);
          await setup.future;
          return runInInjectionContext(injector, () => {'user': load(() => parent.future)});
        }, children: [
          Route(path: 'roles', component: TargetCmpNgDef, resources: (ctx) => {
            'roles': chained(() => ctx.resources()['user']!, (_) => roles.future),
          }),
        ]),
      ]);
      final navigation = go('/user/roles');
      for (final step in [() {}, setup.complete, () => parent.complete('admin')]) {
        step();
        await pause(5);
        expect(router.url, isNot('/user/roles'));
      }
      roles.complete('read');
      await navigation;
      expect((res('user').value(), res('user', 2).value(), res('roles', 2).value()), ('admin', 'admin', 'read'));
    });

    test('are loaded again, with the state frozen, when the parameters of the parent change', () async {
      var parent = Completer<String>()..complete('viewer');
      var details = Completer<String>()..complete('viewer-details');
      await configure([
        Route(path: 'user/:id', resources: (ctx) => {
          'user': resource<String?, Object>(params: (_) => ctx.params()['id'], loader: (_) => parent.future),
        }, children: [
          Route(path: 'details', component: TargetCmpNgDef, resources: (ctx) => {
            'details': chained(() => ctx.resources()['user']!, (_) => details.future),
          }),
        ]),
      ]);
      await go('/user/1/details');
      final route = child(2)!, resources = route.resources!, user = res('user', 2);
      (String, Object?, Object?) state() =>
          (router.url, route.resources!['user']!.value(), route.resources!['details']!.value());
      const first = ('/user/1/details', 'viewer', 'viewer-details');
      expect(state(), first);
      parent = Completer<String>();
      details = Completer<String>();
      final navigation = go('/user/2/details');
      await pause(5);
      expect(state(), first);
      parent.complete('admin');
      await pause(5);
      expect(state(), first);
      details.complete('admin-details');
      await navigation;
      expect(state(), ('/user/2/details', 'admin', 'admin-details'));
      // The route and its resources are the same.
      expect(child(2), same(route));
      expect(route.resources, same(resources));
      expect(res('user', 2), same(user));
    });

    test('created before an await can read the resources of the parent', () async {
      final setup = Completer<void>();
      Object? loadedWith;
      await configure([
        Route(path: 'user', resources: (_) => {'user': load(() async => 'editor')}, children: [
          Route(path: 'details', component: TargetCmpNgDef, resources: (ctx) async {
            final details = chained(() => ctx.resources()['user']!, (v) async => 'details of ${loadedWith = v}');
            await setup.future;
            return {'details': details};
          }),
        ]),
      ]);
      final navigation = go('/user/details');
      await pause(5);
      expect((loadedWith, router.url), ('editor', '/'));
      setup.complete();
      await navigation;
      expect(res('details', 2).value(), 'details of editor');
    });

    test('load through a computed and a route without resources', () async {
      final setup = Completer<void>(), org = Completer<String>();
      await configure([
        Route(path: 'org', resources: (_) async {
          final injector = inject<Injector>(Injector);
          await setup.future;
          return runInInjectionContext(injector, () => {'org': load(() => org.future)});
        }, children: [
          Route(path: 'team', children: [
            Route(path: 'members', component: TargetCmpNgDef, resources: (ctx) {
              final source = computed(() => ctx.resources()['org']!);
              return {'members': chained(source.call)};
            }),
          ]),
        ]),
      ]);
      final navigation = go('/org/team/members');
      await pause(5);
      setup.complete();
      await pause(5);
      expect(router.url, isNot('/org/team/members'));
      org.complete('ng-org');
      await navigation;
      expect((res('org', 3).value(), res('members', 3).value()), ('ng-org', 'of ng-org'));
    });

    test('of a non-blocking resource wait for it, and fail the navigation with it', () async {
      var loader = Completer<String>();
      await configure([
        Route(path: 'user', resources: (_) => {'user': nonBlocking(load(() => loader.future))}, children: [
          Route(path: 'perms', component: TargetCmpNgDef, resources: (ctx) => {
            'perms': chained(() => ctx.resources()['user']!),
          }),
        ]),
      ]);
      final failed = go('/user/perms');
      await pause(5);
      loader.completeError(StateError('user fetch failed'));
      await expectLater(failed, throwsText('user fetch failed'));
      expect(router.url, isNot('/user/perms'));
      loader = Completer<String>();
      final navigation = go('/user/perms');
      await pause(5);
      expect(router.url, isNot('/user/perms'));
      loader.complete('admin');
      await navigation;
      expect(res('perms', 2).value(), 'of admin');
    });

    test('cannot read those of a parent synchronously while they are not there', () async {
      await configure([
        Route(path: 'user', resources: (_) async {
          await null;
          return {};
        }, children: [
          Route(path: 'orders', component: TargetCmpNgDef, resources: (ctx) {
            ctx.resources();
            return {};
          }),
        ]),
      ]);
      await expectLater(go('/user/orders'), throwsText('Router resources should be accessed'));
      expect(router.url, isNot('/user/orders'));
    });
  });

  group('inheritance', () {
    test('child routes inherit the resources, and override them by name', () async {
      await configure([
        Route(path: 'parent', resources: (_) => {
          'shared': load(() async => 'parent-shared'),
          'only': load(() async => 'parent-only'),
        }, children: [
          Route(path: 'child', resources: (_) => {'shared': load(() async => 'child-shared')}, children: [
            Route(path: 'grandchild', component: TargetCmpNgDef, resources: (ctx) => {
              'summary': resource<String?, Object>(
                params: (c) => '${c.chain(ctx.resources()['shared']!)}:${c.chain(ctx.resources()['only']!)}',
                loader: (r) async => '${r.params}',
              ),
            }),
          ]),
        ]),
      ]);
      await go('/parent/child/grandchild');
      expect(child()!.resources!.keys, ['shared', 'only']);
      expect((res('shared').value(), res('shared', 2).value()), ('parent-shared', 'child-shared'));
      expect(res('shared', 3), same(res('shared', 2)));
      expect((res('only', 3).value(), res('summary', 3).value()), ('parent-only', 'child-shared:parent-only'));
      expect(child(3)!.snapshot.resources!['only'], same(res('only')));
    });

    test('does not depend on paramsInheritanceStrategy, and reaches every outlet', () async {
      await configure([
        Route(path: 'parent', component: TargetCmpNgDef, resources: (_) => {'data': load(() async => 'x')}, children: [
          Route(path: 'primary', component: TargetCmpNgDef),
          Route(path: 'aux', outlet: 'side', component: TargetCmpNgDef),
        ]),
      ], [
        withRouterConfig(const RouterConfigOptions(paramsInheritanceStrategy: ParamsInheritanceStrategy.emptyOnly)),
      ]);
      await go('/parent/(primary//side:aux)');
      expect([for (final r in child()!.children) r.resources!['data']!.value()], ['x', 'x']);
    });

    test('gives no resources to ctx.resources() without ancestors with some', () async {
      ResourceResult? observed;
      await configure([
        Route(path: 'top', component: TargetCmpNgDef, resources: (ctx) {
          observed = ctx.resources();
          return {};
        }),
      ]);
      await go('/top');
      expect(observed, isEmpty);
      expect(child()!.resources, isEmpty);
    });

    test('new child routes chain off the loaded resources of a reused parent', () async {
      var loads = 0;
      await configure([
        Route(path: 'user/:id', resources: (ctx) => {
          'user': resource<String?, Object>(params: (_) => ctx.params()['id'], loader: (r) async => 'user${++loads}'),
        }, children: [
          Route(path: 'overview', component: TargetCmpNgDef),
          Route(path: 'orders', component: TargetCmpNgDef, resources: (ctx) => {
            'orders': resource<String?, Object>(
                params: (c) => c.chain(ctx.resources()['user']!), loader: (r) async => 'orders of ${r.params}'),
          }),
        ]),
      ]);
      await go('/user/1/overview');
      await go('/user/1/orders');
      expect((loads, res('orders', 2).value()), (1, 'orders of user1'));
    });
  });

  group('components', () {
    test('get the value of blocking resources and the non-blocking resources as inputs', () async {
      var loader = Completer<String>()..complete('Alice');
      await configure([
        Route(path: 'parent/:id', resources: (ctx) => {
          'user': resource<String?, Object>(params: (_) => ctx.params()['id'], loader: (_) => loader.future),
          'extra': nonBlocking(load(() async => 'extra-info')),
        }, children: [
          Route(path: 'child', component: InputBindingCmpNgDef),
        ]),
      ], [
        withComponentInputBinding()
      ]);
      final component = await harness.navigateByUrl<InputBindingCmp>('/parent/1/child');
      expect((component.user, component.extra!.value()), ('Alice', 'extra-info'));
      // The inputs follow the resources of the reused route.
      loader = Completer<String>()..complete('Bob');
      expect(await go('/parent/2/child'), same(component));
      await harness.fixture.whenStable();
      expect(component.user, 'Bob');
      loader = Completer<String>()..complete('Carol');
      expect(res('user').reload(), true);
      await harness.fixture.whenStable();
      expect(component.user, 'Carol');
    });

    test('can keep the resources of their route', () async {
      var loads = 0;
      await configure([
        Route(path: 'user/:id', component: ProfileCmpNgDef, resources: (ctx) => {
          'user': resource<String?, Object>(
              params: (_) => ctx.params()['id'], loader: (r) async => 'User #${r.params}.${++loads}'),
        }),
      ]);
      String text() => (harness.routeNativeElement! as SElement).textContent;
      final component = await harness.navigateByUrl<ProfileCmp>('/user/1');
      await harness.fixture.whenStable();
      expect(text(), 'User #1.1|User #1.1|User #1.1');
      expect(await go('/user/2'), same(component));
      await harness.fixture.whenStable();
      expect(text(), 'User #2.2|User #2.2|User #2.2');
      expect(component.refresh(), true);
      await harness.fixture.whenStable();
      expect(text(), 'User #2.3|User #2.3|User #2.3');
      // Reads the server DOM.
    }, testOn: 'vm');

    test('get the blocking resources in the errorComponent', () async {
      await configure([
        Route(
            path: 'products/:id',
            component: CrashingCmpNgDef,
            errorComponent: ProductErrorCmpNgDef,
            resources: (_) => {'category': load(() async => 'electronics')}),
      ], [
        withErrorBoundaries(),
        withComponentInputBinding(),
      ]);
      await go('/products/12345');
      await harness.fixture.whenStable();
      expect((harness.routeNativeElement! as SElement).textContent, 'Error #12345 (electronics): Exception: Not found');
    });
  });

  group('lazy components', () {
    late Completer<ComponentDef<Object?>> component;
    late Completer<String> data;
    late List<String> log;

    setUp(() {
      component = Completer();
      data = Completer();
      log = [];
    });

    Route lazy() => Route(
        path: 'lazy',
        loadComponent: () {
          log.add('component');
          return component.future;
        },
        resources: (_) {
          inject<DestroyRef>(DestroyRef).onDestroy(() => log.add('destroyed'));
          return {
            'user': load(() {
              log.add('resources');
              return data.future;
            }),
          };
        });

    for (final componentFirst in [true, false]) {
      test('are loaded in parallel with the resources (component first: $componentFirst)', () async {
        await configure([lazy()], [withComponentInputBinding()]);
        final navigation = go('/lazy');
        await pause();
        expect(log, ['component', 'resources']);
        componentFirst ? component.complete(InputBindingCmpNgDef) : data.complete('Alice');
        await pause();
        expect(router.url, isNot('/lazy'));
        componentFirst ? data.complete('Alice') : component.complete(InputBindingCmpNgDef);
        expect(((await navigation)! as InputBindingCmp).user, 'Alice');
      });
    }

    test('that fail destroy the resources', () async {
      await configure([lazy()]);
      final navigation = go('/lazy');
      await pause();
      expect(log, isNot(contains('destroyed')));
      component.completeError(StateError('Chunk load failed'));
      await expectLater(navigation, throwsText('Chunk load failed'));
      expect(log.last, 'destroyed');
    });
  });

  test('resources are destroyed with their route', () async {
    var destroyed = 0;
    await configure([
      Route(path: 'a', component: TargetCmpNgDef, resources: (_) {
        inject<DestroyRef>(DestroyRef).onDestroy(() => destroyed++);
        return {'data': load(() async => 'x')};
      }),
      Route(path: 'b', component: LazyCmpNgDef),
    ]);
    await go('/a');
    expect(destroyed, 0);
    await go('/b');
    expect(destroyed, 1);
  });

  group('routerResource', () {
    late WritableSignal<String> param;
    late Completer<String> loader;
    late Completer<Object> guard2, guard3;

    setUp(() async {
      guard2 = Completer();
      guard3 = Completer();
      await configure([
        Route(path: 'route1', component: TargetCmpNgDef),
        Route(path: 'route2', component: TargetCmpNgDef, canActivate: [(_, __) => guard2.future]),
        Route(path: 'route3', component: TargetCmpNgDef, canActivate: [(_, __) => guard3.future]),
      ]);
      await go('/route1');
    });

    /// Loads 'initial' first, then the value of [loader].
    Future<RouterResource<String?>> create() async {
      param = signal('initial');
      loader = Completer<String>()..complete('initial');
      final wrapped = TestBed.runInInjectionContext(() =>
          routerResource<String?>(resource<String?, Object>(params: (_) => param(), loader: (_) => loader.future)));
      await pause();
      expect((wrapped.status(), wrapped.value()), (ResourceStatus.resolved, 'initial'));
      loader = Completer<String>();
      return wrapped;
    }

    test('gives the state of the source', () async {
      final wrapped = await create();
      param.set('updated');
      await pause();
      expect(wrapped.isLoading(), true);
      loader.complete('updated');
      await harness.fixture.whenStable();
      expect((wrapped.status(), wrapped.value()), (ResourceStatus.resolved, 'updated'));
    });

    test('is frozen until the end of the navigation', () async {
      final wrapped = await create();
      final navigation = go('/route2');
      await pause();
      param.set('updated');
      await pause();
      expect(wrapped.snapshot(), const ResourceValueSnapshot<String?>(ResourceStatus.resolved, 'initial'));
      expect(wrapped.reload(), false);
      loader.complete('updated');
      await pause();
      expect(wrapped.value(), 'initial');
      guard2.complete(true);
      await navigation;
      await harness.fixture.whenStable();
      expect(wrapped.value(), 'updated');
      expect(wrapped.reload(), true);
    });

    test('is not frozen by a skipped navigation', () async {
      final wrapped = await create();
      final navigation = router.navigateByUrl('/route1');
      param.set('updated');
      await pause();
      loader.complete('updated');
      await navigation;
      await harness.fixture.whenStable();
      expect(wrapped.value(), 'updated');
    });

    test('stays frozen during redirects', () async {
      final wrapped = await create();
      final navigation = go('/route2');
      await pause();
      param.set('updated');
      await pause();
      loader.complete('updated');
      guard2.complete(router.createUrlTree(['/route3']));
      await pause();
      expect(wrapped.value(), 'initial');
      guard3.complete(true);
      await navigation;
      await harness.fixture.whenStable();
      expect(wrapped.value(), 'updated');
    });

    test('stays frozen after a rejected navigation until the source is loaded', () async {
      final wrapped = await create();
      final navigation = go('/route2');
      await pause();
      param.set('rolled-back');
      await pause();
      guard2.complete(false);
      await navigation;
      await pause();
      expect((wrapped.status(), wrapped.value()), (ResourceStatus.resolved, 'initial'));
      loader.complete('settled');
      await harness.fixture.whenStable();
      expect((wrapped.status(), wrapped.value()), (ResourceStatus.resolved, 'settled'));
    });

    test('stays frozen when a navigation starts during the recovery', () async {
      final wrapped = await create();
      final first = go('/route2');
      await pause();
      param.set('rolled-back');
      guard2.complete(false);
      await first;
      await pause();
      final second = go('/route3');
      await pause();
      loader.complete('rolled-back');
      await pause();
      expect(wrapped.value(), 'initial');
      guard3.complete(true);
      await second;
      await harness.fixture.whenStable();
      expect(wrapped.value(), 'rolled-back');
    });

    test('supports resources with several values', () async {
      final trigger = signal('a');
      late StreamController<String> stream;
      final wrapped = TestBed.runInInjectionContext(() => routerResource<String?>(streamResource<String?, Object>(
          params: (_) => trigger(), stream: (_) => (stream = StreamController<String>()).stream)));
      await pause();
      stream.add('initial-1');
      await pause();
      stream.add('initial-2');
      await pause();
      expect(wrapped.value(), 'initial-2');
      final navigation = go('/route2');
      await pause();
      trigger.set('b');
      await pause();
      stream.add('updated-1');
      await pause();
      expect(wrapped.value(), 'initial-2');
      guard2.complete(true);
      await navigation;
      await harness.fixture.whenStable();
      expect(wrapped.value(), 'updated-1');
      stream.add('updated-2');
      await pause();
      expect(wrapped.value(), 'updated-2');
    });
  });
}
