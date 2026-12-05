// Port of angular/packages/router/test/router_state.spec.ts, plus the
// Dart-specific stream/signal mapping of `ActivatedRoute`.
import 'dart:async';

import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/router/router_library.dart';
import 'package:test/test.dart';

import 'helpers.dart';

final injector = EnvironmentInjector(const [], Injector.nullInjector, scopes: const {'root'});

ActivatedRouteSnapshot createActivatedRouteSnapshot(String cmp,
        {List<UrlSegment> url = const [],
        Params params = const {},
        Params queryParams = const {},
        String? fragment,
        Data data = const {}}) =>
    ActivatedRouteSnapshot(url, params, queryParams, fragment, data, PRIMARY_OUTLET, null, null, const {}, injector);

ActivatedRoute createActivatedRoute(String cmp) =>
    ActivatedRoute(url: [UrlSegment('', {})], futureSnapshot: createActivatedRouteSnapshot(cmp));

void main() {
  group('RouterStateSnapshot', () {
    late RouterStateSnapshot state;
    late ActivatedRouteSnapshot a;
    late ActivatedRouteSnapshot b;
    late ActivatedRouteSnapshot c;

    setUp(() {
      a = createActivatedRouteSnapshot('a');
      b = createActivatedRouteSnapshot('b');
      c = createActivatedRouteSnapshot('c');
      final root = TreeNode<ActivatedRouteSnapshot>(a, [TreeNode(b, []), TreeNode(c, [])]);
      state = RouterStateSnapshot('url', root);
    });

    test('should return first child', () => expect(state.root.firstChild, same(b)));

    test('should return children', () {
      final cc = state.root.children;
      expect(cc[0], same(b));
      expect(cc[1], same(c));
    });

    test('should return root', () => expect(state.root.firstChild!.root, same(state.root)));

    test('should return parent', () => expect(state.root.firstChild!.parent, same(state.root)));

    test('should return path from root', () {
      final b = state.root.firstChild!;
      final p = b.pathFromRoot;
      expect(p[0], same(state.root));
      expect(p[1], same(b));
    });
  });

  group('RouterState', () {
    late RouterState state;
    late ActivatedRoute a;
    late ActivatedRoute b;
    late ActivatedRoute c;

    setUp(() {
      a = createActivatedRoute('a');
      b = createActivatedRoute('b');
      c = createActivatedRoute('c');
      final root = TreeNode<ActivatedRoute>(a, [TreeNode(b, []), TreeNode(c, [])]);
      final snapshot = RouterStateSnapshot('', TreeNode<ActivatedRouteSnapshot>(createActivatedRouteSnapshot('a'), []));
      state = RouterState(root, snapshot);
    });

    test('should return first child', () => expect(state.root.firstChild, same(b)));

    test('should return children', () {
      final cc = state.root.children;
      expect(cc[0], same(b));
      expect(cc[1], same(c));
    });

    test('should return root', () => expect(state.root.firstChild!.root, same(state.root)));

    test('should return parent', () => expect(state.root.firstChild!.parent, same(state.root)));

    test('should return path from root', () {
      final b = state.root.firstChild!;
      final p = b.pathFromRoot;
      expect(p[0], same(state.root));
      expect(p[1], same(b));
    });
  });

  group('equalParamsAndUrlSegments', () {
    ActivatedRouteSnapshot createSnapshot(Params params, List<UrlSegment> url) {
      final snapshot = createActivatedRouteSnapshot('', params: params, url: url);
      RouterStateSnapshot('', TreeNode<ActivatedRouteSnapshot>(snapshot, []));
      return snapshot;
    }

    (ActivatedRouteSnapshot, ActivatedRouteSnapshot) createSnapshotPairWithParent(
        (Params, Params) params, (Params, Params) parentParams, (String, String) urls) {
      final snapshot1 = createSnapshot(params.$1, []);
      final snapshot2 = createSnapshot(params.$2, []);
      final snapshot1Parent = createSnapshot(parentParams.$1, [UrlSegment(urls.$1, {})]);
      final snapshot2Parent = createSnapshot(parentParams.$2, [UrlSegment(urls.$2, {})]);
      RouterStateSnapshot('', TreeNode<ActivatedRouteSnapshot>(snapshot1Parent, [TreeNode(snapshot1, [])]));
      RouterStateSnapshot('', TreeNode<ActivatedRouteSnapshot>(snapshot2Parent, [TreeNode(snapshot2, [])]));
      return (snapshot1, snapshot2);
    }

    test('should return false when params are different', () {
      expect(equalParamsAndUrlSegments(createSnapshot({'a': '1'}, []), createSnapshot({'a': '2'}, [])), isFalse);
    });

    test('should return false when urls are different', () {
      expect(
          equalParamsAndUrlSegments(
              createSnapshot({'a': '1'}, [UrlSegment('a', {})]), createSnapshot({'a': '1'}, [UrlSegment('b', {})])),
          isFalse);
    });

    test('should return true othewise', () {
      expect(
          equalParamsAndUrlSegments(
              createSnapshot({'a': '1'}, [UrlSegment('a', {})]), createSnapshot({'a': '1'}, [UrlSegment('a', {})])),
          isTrue);
    });

    test('should return false when upstream params are different', () {
      final (s1, s2) = createSnapshotPairWithParent(({'a': '1'}, {'a': '1'}), ({'b': '1'}, {'c': '1'}), ('a', 'a'));
      expect(equalParamsAndUrlSegments(s1, s2), isFalse);
    });

    test('should return false when upstream urls are different', () {
      final (s1, s2) = createSnapshotPairWithParent(({'a': '1'}, {'a': '1'}), ({'b': '1'}, {'b': '1'}), ('a', 'b'));
      expect(equalParamsAndUrlSegments(s1, s2), isFalse);
    });

    test('should return true when upstream urls and params are equal', () {
      final (s1, s2) = createSnapshotPairWithParent(({'a': '1'}, {'a': '1'}), ({'b': '1'}, {'b': '1'}), ('a', 'a'));
      expect(equalParamsAndUrlSegments(s1, s2), isTrue);
    });
  });

  group('advanceActivatedRoute', () {
    ActivatedRouteSnapshot createSnapshot(Params params, List<UrlSegment> url) {
      final snapshot = createActivatedRouteSnapshot('', params: params, url: url, fragment: '');
      RouterStateSnapshot('', TreeNode<ActivatedRouteSnapshot>(snapshot, []));
      return snapshot;
    }

    test('should call change observers', () async {
      final firstPlace = createSnapshot({'a': '1'}, []);
      final secondPlace = createSnapshot({'a': '2'}, []);
      final route = ActivatedRoute(futureSnapshot: secondPlace);
      route.snapshot = firstPlace;
      var hasSeenDataChange = false;
      route.data.listen((data) => hasSeenDataChange = true);
      advanceActivatedRoute(route);
      await pumpEventQueue();
      expect(hasSeenDataChange, isTrue);
    });

    test('emits only the changed observables, in Angular order', () async {
      final url = [UrlSegment('x', {})];
      final first = createSnapshot({'a': '1'}, url);
      final second = createSnapshot({'a': '2'}, url);
      final route = ActivatedRoute(futureSnapshot: second, params: {'a': '1'}, url: url);
      route.snapshot = first;
      final log = <String>[];
      route.paramsSubject.changes.listen((p) => log.add('params $p'));
      route.urlSubject.changes.listen((u) => log.add('url $u'));
      route.queryParamsSubject.changes.listen((q) => log.add('queryParams $q'));
      advanceActivatedRoute(route);
      expect(log, ['params {a: 2}']);
      expect(route.snapshot, same(second));
    });
  });

  group('ActivatedRoute', () {
    test('should get resolved route title', () async {
      final data = {RouteTitleKey: 'resolved title'};
      final route = createActivatedRoute('a');
      final snapshot = createActivatedRouteSnapshot('test', data: data);
      String? resolvedTitle;
      route.dataSubject.add(data);
      route.title.listen((title) => resolvedTitle = title);
      await pumpEventQueue();
      expect(resolvedTitle, 'resolved title');
      expect(snapshot.title, 'resolved title');
    });

    test('streams replay the current value asynchronously, then changes synchronously', () async {
      final route = ActivatedRoute(params: {'a': '1'}, futureSnapshot: createActivatedRouteSnapshot('a'));
      final seen = <Params>[];
      route.params.listen(seen.add);
      expect(seen, isEmpty);
      await Future<void>.delayed(Duration.zero);
      expect(seen, [
        {'a': '1'}
      ]);
      route.paramsSubject.add({'a': '2'});
      expect(seen.last, {'a': '2'});
      expect(await route.paramMap.first.then((m) => m.get('a')), '2');
    });

    test('snapshot paramMap', () {
      final s = createActivatedRouteSnapshot('a', params: {'a': '1'}, queryParams: {
        'q': ['x', 'y']
      });
      expect(s.paramMap.get('a'), '1');
      expect(s.paramMap.has('b'), isFalse);
      expect(s.queryParamMap.getAll('q'), ['x', 'y']);
    });
  });

  group('ActivatedRoute signals in a running app', () {
    test('track the params of a reused route and the pending state', () async {
      ActivatedRoute? route;
      final t = await createTestApp([
        Route(
            path: 'a/:id',
            resolve: {'r': (r, s) => later('v${r.params['id']}', 5)},
            component: cmp('c', [], (c) => route = c.route)),
      ]);
      await t.navigateByUrl('/a/1');
      final r = route!;
      expect(r.paramsSignal(), {'id': '1'});
      expect(r.dataSignal(), {'r': 'v1'});
      expect(r.pending(), isFalse);

      // Like Angular (outside g3), the router state is created after the
      // resolvers: hold the navigation after preactivation, where the
      // route is pending and the signals expose the future values.
      final reached = Completer<void>();
      final hold = Completer<void>();
      t.injector.get<NavigationTransitions>(NavigationTransitions).afterPreactivation = () {
        reached.complete();
        return hold.future;
      };
      final nav = t.router.navigateByUrl('/a/2?q=1#f');
      await reached.future;
      expect(r.pending(), isTrue);
      expect(r.paramsSignal(), {'id': '2'});
      expect(r.paramMapSignal().get('id'), '2');
      expect(r.queryParamsSignal(), {'q': '1'});
      expect(r.fragmentSignal(), 'f');
      expect(r.snapshot.params, {'id': '1'});
      hold.complete();
      expect(await nav, isTrue);
      expect(r.pending(), isFalse);
      expect(r.dataSignal(), {'r': 'v2'});
      expect(r.snapshot.params, {'id': '2'});
      t.destroy();
    });
  });
}
