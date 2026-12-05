// Port of angular/packages/router/test/recognize.spec.ts.
//
// Not ported:
// * 'should set resolved data' reads the private `_resolve` of the snapshot.
// * 'should freeze ...' cases are checked as "unmodifiable map" (Dart has no
//   `Object.isFrozen`).
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/router/router_library.dart';
import 'package:test/test.dart';

class RootComponent {}

class ComponentA {}

class ComponentB {}

class ComponentC {}

class ComponentD {}

class ComponentE {}

ComponentView<Object?> _noTemplate(ComponentRef<Object?> ref) => throw UnimplementedError();

const rootCmp =
    ComponentDef<Object?>(type: RootComponent, selector: 'root', factory: RootComponent.new, template: _noTemplate);
const cmpA = ComponentDef<Object?>(type: ComponentA, selector: 'cmp-a', factory: ComponentA.new, template: _noTemplate);
const cmpB = ComponentDef<Object?>(type: ComponentB, selector: 'cmp-b', factory: ComponentB.new, template: _noTemplate);
const cmpC = ComponentDef<Object?>(type: ComponentC, selector: 'cmp-c', factory: ComponentC.new, template: _noTemplate);
const cmpD = ComponentDef<Object?>(type: ComponentD, selector: 'cmp-d', factory: ComponentD.new, template: _noTemplate);
const cmpE = ComponentDef<Object?>(type: ComponentE, selector: 'cmp-e', factory: ComponentE.new, template: _noTemplate);

UrlTree tree(String url) => const DefaultUrlSerializer().parse(url);

Future<RouterStateSnapshot> recognize(Routes config, String url,
    [ParamsInheritanceStrategy paramsInheritanceStrategy = ParamsInheritanceStrategy.always]) async {
  final result = await debugRecognize(
    EnvironmentInjector(const [], Injector.nullInjector, scopes: const {'root'}),
    RouterConfigLoader(),
    rootCmp,
    config,
    tree(url),
    const DefaultUrlSerializer(),
    paramsInheritanceStrategy,
  );
  return result.state;
}

void checkActivatedRoute(ActivatedRouteSnapshot? actual, String url, Map<String, Object?> params,
    ComponentDef<Object?>? cmp,
    [String outlet = PRIMARY_OUTLET]) {
  expect(actual, isNotNull);
  expect(actual!.url.map((s) => s.path).join('/'), url);
  expect(actual.params, params);
  expect(actual.component, same(cmp));
  expect(actual.outlet, outlet);
}

List<ActivatedRouteSnapshot> collectSnapshots(ActivatedRouteSnapshot snapshot,
    [List<ActivatedRouteSnapshot>? into]) {
  final out = into ?? <ActivatedRouteSnapshot>[];
  out.add(snapshot);
  for (final child in snapshot.children) {
    collectSnapshots(child, out);
  }
  return out;
}

ActivatedRouteSnapshot byOutlet(List<ActivatedRouteSnapshot> list, String outlet) =>
    list.firstWhere((r) => r.outlet == outlet);

Matcher throwsMessage(Pattern pattern) =>
    throwsA(predicate((Object? e) => e.toString().contains(pattern), 'error matching $pattern'));

void expectUnmodifiable(Map<Object?, Object?> map) {
  expect(() => map['__x__'] = 1, throwsUnsupportedError);
}

void main() {
  test('should work', () async {
    final s = await recognize([Route(path: 'a', component: cmpA)], 'a');
    checkActivatedRoute(s.root, '', {}, rootCmp);
    checkActivatedRoute(s.root.firstChild, 'a', {}, cmpA);
  });

  test('should freeze params object', () async {
    final s = await recognize([Route(path: 'a/:id', component: cmpA)], 'a/10');
    checkActivatedRoute(s.root, '', {}, rootCmp);
    expectUnmodifiable(s.root.firstChild!.params);
  });

  test('should freeze data object (but not original route data)', () async {
    final someData = <Object, Object?>{'a': 1};
    final s = await recognize([Route(path: '**', component: cmpA, data: someData)], 'a');
    checkActivatedRoute(s.root, '', {}, rootCmp);
    expectUnmodifiable(s.root.firstChild!.data);
    someData['b'] = 2; // still modifiable
  });

  test('should support secondary routes', () async {
    final s = await recognize([
      Route(path: 'a', component: cmpA),
      Route(path: 'b', component: cmpB, outlet: 'left'),
      Route(path: 'c', component: cmpC, outlet: 'right'),
    ], 'a(left:b//right:c)');
    final c = s.root.children;
    checkActivatedRoute(c[0], 'a', {}, cmpA);
    checkActivatedRoute(c[1], 'b', {}, cmpB, 'left');
    checkActivatedRoute(c[2], 'c', {}, cmpC, 'right');
  });

  test('should set url segment and index properly', () async {
    final url = tree('a(left:b//right:c)');
    final s = await recognize([
      Route(path: 'a', component: cmpA),
      Route(path: 'b', component: cmpB, outlet: 'left'),
      Route(path: 'c', component: cmpC, outlet: 'right'),
    ], 'a(left:b//right:c)');
    expect(s.root.url.join('/'), url.root.segments.join('/'));
    final c = s.root.children;
    expect(c[0].url.join('/'), url.root.children[PRIMARY_OUTLET].toString());
    expect(c[1].url.join('/'), url.root.children['left'].toString());
    expect(c[2].url.join('/'), url.root.children['right'].toString());
  });

  test('should match routes in the depth first order', () async {
    final s = await recognize([
      Route(path: 'a', component: cmpA, children: [Route(path: ':id', component: cmpB)]),
      Route(path: 'a/:id', component: cmpC),
    ], 'a/paramA');
    checkActivatedRoute(s.root, '', {}, rootCmp);
    checkActivatedRoute(s.root.firstChild, 'a', {}, cmpA);
    checkActivatedRoute(s.root.firstChild!.firstChild, 'paramA', {'id': 'paramA'}, cmpB);

    final s2 = await recognize([
      Route(path: 'a', component: cmpA),
      Route(path: 'a/:id', component: cmpC),
    ], 'a/paramA');
    checkActivatedRoute(s2.root, '', {}, rootCmp);
    checkActivatedRoute(s2.root.firstChild, 'a/paramA', {'id': 'paramA'}, cmpC);
  });

  test('should use outlet name when matching secondary routes', () async {
    final s = await recognize([
      Route(path: 'a', component: cmpA),
      Route(path: 'b', component: cmpB, outlet: 'left'),
      Route(path: 'b', component: cmpC, outlet: 'right'),
    ], 'a(right:b)');
    final c = s.root.children;
    checkActivatedRoute(c[0], 'a', {}, cmpA);
    checkActivatedRoute(c[1], 'b', {}, cmpC, 'right');
  });

  test('should handle non top-level secondary routes', () async {
    final s = await recognize([
      Route(path: 'a', component: cmpA, children: [
        Route(path: 'b', component: cmpB),
        Route(path: 'c', component: cmpC, outlet: 'left'),
      ]),
    ], 'a/(b//left:c)');
    final c = s.root.firstChild!.children;
    checkActivatedRoute(c[0], 'b', {}, cmpB, PRIMARY_OUTLET);
    checkActivatedRoute(c[1], 'c', {}, cmpC, 'left');
  });

  test('should sort routes by outlet name', () async {
    final s = await recognize([
      Route(path: 'a', component: cmpA),
      Route(path: 'c', component: cmpC, outlet: 'c'),
      Route(path: 'b', component: cmpB, outlet: 'b'),
    ], 'a(c:c//b:b)');
    final c = s.root.children;
    checkActivatedRoute(c[0], 'a', {}, cmpA);
    checkActivatedRoute(c[1], 'b', {}, cmpB, 'b');
    checkActivatedRoute(c[2], 'c', {}, cmpC, 'c');
  });

  test('should support matrix parameters', () async {
    final s = await recognize([
      Route(path: 'a', component: cmpA, children: [Route(path: 'b', component: cmpB)]),
      Route(path: 'c', component: cmpC, outlet: 'left'),
    ], 'a;a1=11;a2=22/b;b1=111;b2=222(left:c;c1=1111;c2=2222)', ParamsInheritanceStrategy.emptyOnly);
    final c = s.root.children;
    checkActivatedRoute(c[0], 'a', {'a1': '11', 'a2': '22'}, cmpA);
    checkActivatedRoute(c[0].firstChild, 'b', {'b1': '111', 'b2': '222'}, cmpB);
    checkActivatedRoute(c[1], 'c', {'c1': '1111', 'c2': '2222'}, cmpC, 'left');
  });

  group('data', () {
    test('should set static data', () async {
      final s = await recognize([
        Route(path: 'a', data: {'one': 1}, component: cmpA)
      ], 'a');
      expect(s.root.firstChild!.data, {'one': 1});
    });

    test("should inherit componentless route's data", () async {
      final s = await recognize([
        Route(path: 'a', data: {'one': 1}, children: [
          Route(path: 'b', data: {'two': 2}, component: cmpB)
        ]),
      ], 'a/b');
      expect(s.root.firstChild!.firstChild!.data, {'one': 1, 'two': 2});
    });

    test("should inherit route's data if it has component by default (paramsInheritanceStrategy is always)",
        () async {
      final s = await recognize([
        Route(path: 'a', component: cmpA, data: {'one': 1}, children: [
          Route(path: 'b', data: {'two': 2}, component: cmpB)
        ]),
      ], 'a/b');
      expect(s.root.firstChild!.firstChild!.data, {'one': 1, 'two': 2});
    });

    test("should not inherit route's data if it has loadComponent with emptyOnly strategy", () async {
      final s = await recognize([
        Route(path: 'a', loadComponent: () => cmpA, data: {'one': 1}, children: [
          Route(path: 'b', data: {'two': 2}, component: cmpB)
        ]),
      ], 'a/b', ParamsInheritanceStrategy.emptyOnly);
      expect(s.root.firstChild!.firstChild!.data, {'two': 2});
    });

    test("should inherit route's data if paramsInheritanceStrategy is 'always'", () async {
      final s = await recognize([
        Route(path: 'a', component: cmpA, data: {'one': 1}, children: [
          Route(path: 'b', data: {'two': 2}, component: cmpB)
        ]),
      ], 'a/b', ParamsInheritanceStrategy.always);
      expect(s.root.firstChild!.firstChild!.data, {'one': 1, 'two': 2});
    });
  });

  group('empty path', () {
    group('root', () {
      test('should work', () async {
        final s = await recognize([Route(path: '', component: cmpA)], '');
        checkActivatedRoute(s.root.firstChild, '', {}, cmpA);
      });

      test('should match when terminal', () async {
        final s = await recognize([Route(path: '', pathMatch: PathMatch.full, component: cmpA)], '');
        checkActivatedRoute(s.root.firstChild, '', {}, cmpA);
      });

      test('should work (nested case)', () async {
        final s = await recognize([
          Route(path: '', component: cmpA, children: [Route(path: '', component: cmpB)])
        ], '');
        checkActivatedRoute(s.root.firstChild, '', {}, cmpA);
        checkActivatedRoute(s.root.firstChild!.firstChild, '', {}, cmpB);
      });

      test('should inherit params', () async {
        final s = await recognize([
          Route(path: 'a', component: cmpA, children: [
            Route(path: '', component: cmpB, children: [Route(path: '', component: cmpC)]),
          ]),
        ], '/a;p=1');
        checkActivatedRoute(s.root.firstChild, 'a', {'p': '1'}, cmpA);
        checkActivatedRoute(s.root.firstChild!.firstChild, '', {'p': '1'}, cmpB);
        checkActivatedRoute(s.root.firstChild!.firstChild!.firstChild, '', {'p': '1'}, cmpC);
      });
    });

    group('aux split is in the middle', () {
      test('should match (non-terminal)', () async {
        final s = await recognize([
          Route(path: 'a', component: cmpA, children: [
            Route(path: 'b', component: cmpB),
            Route(path: '', component: cmpC, outlet: 'aux'),
          ]),
        ], 'a/b');
        checkActivatedRoute(s.root.firstChild, 'a', {}, cmpA);
        final c = s.root.firstChild!.children;
        checkActivatedRoute(c[0], 'b', {}, cmpB);
        checkActivatedRoute(c[1], '', {}, cmpC, 'aux');
      });

      test('should match (non-terminal) when both primary and secondary and primary has a child', () async {
        final config = [
          Route(path: 'parent', children: [
            Route(path: '', component: cmpA, children: [
              Route(path: 'b', component: cmpB),
              Route(path: 'c', component: cmpC),
            ]),
            Route(path: '', component: cmpD, outlet: 'secondary'),
          ]),
        ];
        final s = await recognize(config, 'parent/b');
        checkActivatedRoute(s.root, '', {}, rootCmp);
        checkActivatedRoute(s.root.firstChild, 'parent', {}, null);
        final cc = s.root.firstChild!.children;
        checkActivatedRoute(cc[0], '', {}, cmpA);
        checkActivatedRoute(cc[1], '', {}, cmpD, 'secondary');
        checkActivatedRoute(cc[0].firstChild, 'b', {}, cmpB);
      });

      test('should match (terminal)', () async {
        final s = await recognize([
          Route(path: 'a', component: cmpA, children: [
            Route(path: 'b', component: cmpB),
            Route(path: '', pathMatch: PathMatch.full, component: cmpC, outlet: 'aux'),
          ]),
        ], 'a/b');
        checkActivatedRoute(s.root.firstChild, 'a', {}, cmpA);
        final c = s.root.firstChild!.children;
        expect(c.length, 1);
        checkActivatedRoute(c[0], 'b', {}, cmpB);
      });
    });

    group('aux split at the end (no right child)', () {
      test('should match (non-terminal)', () async {
        final s = await recognize([
          Route(path: 'a', component: cmpA, children: [
            Route(path: '', component: cmpB),
            Route(path: '', component: cmpC, outlet: 'aux'),
          ]),
        ], 'a');
        checkActivatedRoute(s.root.firstChild, 'a', {}, cmpA);
        final c = s.root.firstChild!.children;
        checkActivatedRoute(c[0], '', {}, cmpB);
        checkActivatedRoute(c[1], '', {}, cmpC, 'aux');
      });

      test('should match (terminal)', () async {
        final s = await recognize([
          Route(path: 'a', component: cmpA, children: [
            Route(path: '', pathMatch: PathMatch.full, component: cmpB),
            Route(path: '', pathMatch: PathMatch.full, component: cmpC, outlet: 'aux'),
          ]),
        ], 'a');
        checkActivatedRoute(s.root.firstChild, 'a', {}, cmpA);
        final c = s.root.firstChild!.children;
        checkActivatedRoute(c[0], '', {}, cmpB);
        checkActivatedRoute(c[1], '', {}, cmpC, 'aux');
      });

      test('should work only only primary outlet', () async {
        final s = await recognize([
          Route(path: 'a', component: cmpA, children: [
            Route(path: '', component: cmpB),
            Route(path: 'c', component: cmpC, outlet: 'aux'),
          ]),
        ], 'a/(aux:c)');
        checkActivatedRoute(s.root.firstChild, 'a', {}, cmpA);
        final c = s.root.firstChild!.children;
        checkActivatedRoute(c[0], '', {}, cmpB);
        checkActivatedRoute(c[1], 'c', {}, cmpC, 'aux');
      });

      test('should work when split is at the root level', () async {
        final s = await recognize([
          Route(path: '', component: cmpA),
          Route(path: 'b', component: cmpB),
          Route(path: 'c', component: cmpC, outlet: 'aux'),
        ], '(aux:c)');
        checkActivatedRoute(s.root, '', {}, rootCmp);
        final children = s.root.children;
        expect(children.length, 2);
        checkActivatedRoute(children[0], '', {}, cmpA);
        checkActivatedRoute(children[1], 'c', {}, cmpC, 'aux');
      });
    });

    group('split at the end (right child)', () {
      test('should match (non-terminal)', () async {
        final s = await recognize([
          Route(path: 'a', component: cmpA, children: [
            Route(path: '', component: cmpB, children: [Route(path: 'd', component: cmpD)]),
            Route(path: '', component: cmpC, outlet: 'aux', children: [Route(path: 'e', component: cmpE)]),
          ]),
        ], 'a/(d//aux:e)');
        checkActivatedRoute(s.root.firstChild, 'a', {}, cmpA);
        final c = s.root.firstChild!.children;
        checkActivatedRoute(c[0], '', {}, cmpB);
        checkActivatedRoute(c[0].firstChild, 'd', {}, cmpD);
        checkActivatedRoute(c[1], '', {}, cmpC, 'aux');
        checkActivatedRoute(c[1].firstChild, 'e', {}, cmpE);
      });
    });

    group('with outlets', () {
      test('should work when outlet is a child of empty path parent', () async {
        final s = await recognize([
          Route(path: '', component: cmpA, children: [Route(path: 'b', outlet: 'b', component: cmpB)]),
        ], '(b:b)');
        checkActivatedRoute(s.root.children[0], '', {}, cmpA);
        checkActivatedRoute(s.root.children[0].children[0], 'b', {}, cmpB, 'b');
      });

      test('should work for outlets adjacent to empty path', () async {
        final s = await recognize([
          Route(path: '', component: cmpA, children: [Route(path: '', component: cmpC)]),
          Route(path: 'b', outlet: 'b', component: cmpB),
        ], '(b:b)');
        final primaryChild = s.root.children[0];
        final outletChild = s.root.children[1];
        checkActivatedRoute(primaryChild, '', {}, cmpA);
        checkActivatedRoute(outletChild, 'b', {}, cmpB, 'b');
        checkActivatedRoute(primaryChild.children[0], '', {}, cmpC);
      });

      test('should work with named outlets both adjecent to and as a child of empty path', () async {
        final s = await recognize([
          Route(path: '', component: cmpA, children: [Route(path: 'b', outlet: 'b', component: cmpB)]),
          Route(path: 'c', outlet: 'c', component: cmpC),
        ], '(b:b//c:c)');
        checkActivatedRoute(s.root.children[0], '', {}, cmpA);
        checkActivatedRoute(s.root.children[1], 'c', {}, cmpC, 'c');
        checkActivatedRoute(s.root.children[0].children[0], 'b', {}, cmpB, 'b');
      });

      test('should work with children outlets within two levels of empty parents', () async {
        final s = await recognize([
          Route(path: '', component: cmpA, children: [
            Route(path: '', component: cmpB, children: [Route(path: 'c', outlet: 'c', component: cmpC)]),
          ]),
        ], '(c:c)');
        final compAConfig = s.root.children[0];
        checkActivatedRoute(compAConfig, '', {}, cmpA);
        expect(compAConfig.children.length, 1);
        final compBConfig = compAConfig.children[0];
        checkActivatedRoute(compBConfig, '', {}, cmpB);
        expect(compBConfig.children.length, 1);
        checkActivatedRoute(compBConfig.children[0], 'c', {}, cmpC, 'c');
      });

      test('should not persist a primary segment beyond the boundary of a named outlet match', () async {
        final future = debugRecognize(
          EnvironmentInjector(const [], Injector.nullInjector, scopes: const {'root'}),
          RouterConfigLoader(),
          rootCmp,
          [
            Route(path: '', component: cmpA, outlet: 'a', children: [Route(path: 'b', component: cmpB)]),
          ],
          tree('/b'),
          const DefaultUrlSerializer(),
          ParamsInheritanceStrategy.emptyOnly,
        );
        await expectLater(future, throwsA(anything));
      });

      test('does not evaluate sibling routes under unconfigured zero-segment outlets', () async {
        var canMatchCalls = 0;
        final config = [
          Route(path: 'a', children: [
            Route(path: '', outlet: 'detail', children: [
              Route(path: ':id', component: cmpA, canMatch: [
                (r, s, c) {
                  canMatchCalls++;
                  return true;
                }
              ]),
            ]),
          ]),
        ];
        await expectLater(recognize(config, 'a/(detail:1//x0:/(detail:2)//x1:/(detail:3)//x2:/(detail:4))'),
            throwsMessage('Cannot match any routes'));
        expect(canMatchCalls, 1);

        canMatchCalls = 0;
        await expectLater(
            recognize(config, 'a/(detail:1///(detail:2///(detail:3)))'), throwsMessage('Cannot match any routes'));
        expect(canMatchCalls, 0);
      });

      test('does not match empty-path primary routes against unconfigured outlets', () async {
        var canMatchCalls = 0;
        Object countingGuard(Route r, List<UrlSegment> s, PartialMatchRouteSnapshot c) {
          canMatchCalls++;
          return true;
        }

        final s1 = await recognize([
          Route(path: 'a', children: [
            Route(path: '', component: cmpA, canMatch: [countingGuard])
          ]),
        ], 'a/(x0:/()//x1:/()//x2:/())');
        expect(canMatchCalls, 1);
        expect(s1.root.firstChild!.children.length, 1);

        canMatchCalls = 0;
        final s2 = await recognize([
          Route(path: 'shop', children: [
            Route(path: '', canMatch: [countingGuard], children: [Route(path: '', component: cmpA)]),
          ]),
        ], 'shop/(a:/()//b:/()//c:/())');
        expect(canMatchCalls, 1);
        expect(s2.root.firstChild!.children.length, 1);
      });

      test('allows navigation when an empty-path named outlet child fails canMatch', () async {
        final config = [
          Route(path: 'dashboard', component: cmpA, children: [
            Route(path: 'home', component: cmpC),
            Route(path: '', outlet: 'aux', component: cmpB, canMatch: [(r, s, c) => false]),
          ]),
        ];

        final s1 = await recognize(config, 'dashboard');
        checkActivatedRoute(s1.root.firstChild, 'dashboard', {}, cmpA);
        expect(s1.root.firstChild!.children.length, 0);

        final s2 = await recognize(config, 'dashboard/home');
        checkActivatedRoute(s2.root.firstChild, 'dashboard', {}, cmpA);
        expect(s2.root.firstChild!.children.length, 1);
        checkActivatedRoute(s2.root.firstChild!.firstChild, 'home', {}, cmpC);

        final s3 = await recognize([
          Route(path: '', outlet: 'aux', canMatch: [(r, s, c) => false], component: cmpA),
          Route(path: '', children: [Route(path: '', outlet: 'aux', component: cmpB)]),
        ], '');
        expect(s3.root.children.length, 1);
        expect(s3.root.firstChild!.children.length, 1);
        checkActivatedRoute(s3.root.firstChild!.firstChild, '', {}, cmpB, 'aux');
      });

      test('allows matching only the first level of a named outlet config with children', () async {
        final s = await recognize([
          Route(path: 'dashboard', component: cmpA, children: [
            Route(path: 'abc', outlet: 'detail', component: cmpB, children: [Route(path: 'sub', component: cmpC)]),
          ]),
        ], 'dashboard/(detail:abc)');
        checkActivatedRoute(s.root.firstChild, 'dashboard', {}, cmpA);
        expect(s.root.firstChild!.children.length, 1);
        checkActivatedRoute(s.root.firstChild!.firstChild, 'abc', {}, cmpB, 'detail');
        expect(s.root.firstChild!.firstChild!.children.length, 0);
      });

      test('should match an empty-path named outlet with multiple children', () async {
        final s = await recognize([
          Route(path: '', outlet: 'aux', component: cmpA, children: [
            Route(path: 'b', component: cmpB),
            Route(path: 'c', outlet: 'c', component: cmpC),
          ]),
        ], '(aux:/(b//c:c))');
        checkActivatedRoute(s.root.children[0], '', {}, cmpA, 'aux');
        checkActivatedRoute(s.root.children[0].children[0], 'b', {}, cmpB);
        checkActivatedRoute(s.root.children[0].children[1], 'c', {}, cmpC, 'c');
      });
    });

    group('nested empty paths with outlets (issue 67708)', () {
      test('should match nested primary child regardless of named outlet empty path sibling', () async {
        final config = [
          Route(path: '', component: cmpA, children: [
            Route(path: '', component: cmpB, children: [Route(path: 'component', component: cmpC)]),
            Route(
                path: '',
                outlet: 'secondary',
                component: cmpD,
                children: [Route(path: 'component-copy', component: cmpE)]),
          ]),
        ];
        final s = await recognize(config, 'component');
        checkActivatedRoute(s.root.firstChild, '', {}, cmpA);
        final c = s.root.firstChild!.children;
        checkActivatedRoute(c[0], '', {}, cmpB, PRIMARY_OUTLET);
        checkActivatedRoute(c[0].firstChild, 'component', {}, cmpC);
      });

      test('should match named outlet child when navigating to it via secondary URL', () async {
        final config = [
          Route(path: '', component: cmpA, children: [
            Route(path: '', component: cmpB, children: [Route(path: 'component', component: cmpC)]),
            Route(
                path: '',
                outlet: 'secondary',
                component: cmpD,
                children: [Route(path: 'component-copy', component: cmpA)]),
          ]),
        ];
        final s = await recognize(config, '(secondary:component-copy)');
        checkActivatedRoute(s.root.firstChild, '', {}, cmpA);
        final c = s.root.firstChild!.children;
        checkActivatedRoute(byOutlet(c, PRIMARY_OUTLET), '', {}, cmpB, PRIMARY_OUTLET);
        final secondaryRoute = byOutlet(c, 'secondary');
        checkActivatedRoute(secondaryRoute, '', {}, cmpD, 'secondary');
        checkActivatedRoute(secondaryRoute.firstChild, 'component-copy', {}, cmpA);
      });

      test('should match named outlet child when another named outlet empty path sibling exists', () async {
        final config = [
          Route(path: '', component: cmpA, children: [
            Route(path: '', component: cmpB, children: [Route(path: 'component', component: cmpC)]),
            Route(
                path: '',
                outlet: 'secondary',
                component: cmpD,
                children: [Route(path: 'component-copy', component: cmpA)]),
            Route(path: '', outlet: 'tertiary', component: cmpE),
          ]),
        ];
        final s = await recognize(config, '(secondary:component-copy)');
        checkActivatedRoute(s.root.firstChild, '', {}, cmpA);
        final c = s.root.firstChild!.children;
        checkActivatedRoute(byOutlet(c, PRIMARY_OUTLET), '', {}, cmpB, PRIMARY_OUTLET);
        final secondaryRoute = byOutlet(c, 'secondary');
        checkActivatedRoute(secondaryRoute, '', {}, cmpD, 'secondary');
        checkActivatedRoute(secondaryRoute.firstChild, 'component-copy', {}, cmpA);
        checkActivatedRoute(byOutlet(c, 'tertiary'), '', {}, cmpE, 'tertiary');
      });

      test('should match non-empty named outlet child alongside an empty-path named outlet sibling', () async {
        final config = [
          Route(path: '', component: cmpB, children: [
            Route(path: 'main', component: cmpA),
            Route(path: 'foo', outlet: 'secondary', component: cmpC),
            Route(path: '', outlet: 'tertiary', component: cmpD),
          ]),
        ];
        final s1 = await recognize(config, '(secondary:foo)');
        checkActivatedRoute(s1.root.firstChild, '', {}, cmpB);
        expect(s1.root.firstChild!.children.length, 2);
        checkActivatedRoute(byOutlet(s1.root.firstChild!.children, 'secondary'), 'foo', {}, cmpC, 'secondary');
        checkActivatedRoute(byOutlet(s1.root.firstChild!.children, 'tertiary'), '', {}, cmpD, 'tertiary');

        final s2 = await recognize(config, '(main//secondary:foo)');
        checkActivatedRoute(s2.root.firstChild, '', {}, cmpB);
        expect(s2.root.firstChild!.children.length, 3);
        checkActivatedRoute(byOutlet(s2.root.firstChild!.children, PRIMARY_OUTLET), 'main', {}, cmpA);
        checkActivatedRoute(byOutlet(s2.root.firstChild!.children, 'secondary'), 'foo', {}, cmpC, 'secondary');
        checkActivatedRoute(byOutlet(s2.root.firstChild!.children, 'tertiary'), '', {}, cmpD, 'tertiary');
      });

      test(
          'should match named outlet across multiple nested empty-path routes when empty-path named '
          'outlet siblings exist', () async {
        final config = [
          Route(path: '', component: cmpA, children: [
            Route(path: '', outlet: 'side1', component: cmpB),
            Route(path: '', component: cmpC, children: [
              Route(path: 'b', outlet: 'b', component: cmpD),
              Route(path: '', outlet: 'side2', component: cmpE),
            ]),
          ]),
        ];
        final s = await recognize(config, '(b:b)');
        checkActivatedRoute(s.root.firstChild, '', {}, cmpA);
        expect(s.root.firstChild!.children.length, 2);
        final level2 = byOutlet(s.root.firstChild!.children, PRIMARY_OUTLET);
        checkActivatedRoute(byOutlet(s.root.firstChild!.children, 'side1'), '', {}, cmpB, 'side1');
        checkActivatedRoute(level2, '', {}, cmpC, PRIMARY_OUTLET);
        expect(level2.children.length, 2);
        checkActivatedRoute(byOutlet(level2.children, 'b'), 'b', {}, cmpD, 'b');
        checkActivatedRoute(byOutlet(level2.children, 'side2'), '', {}, cmpE, 'side2');
      });
    });
  });

  group('wildcards', () {
    test('should support simple wildcards', () async {
      final s = await recognize([Route(path: '**', component: cmpA)], 'a/b/c/d;a1=11');
      checkActivatedRoute(s.root.firstChild, 'a/b/c/d', {'a1': '11'}, cmpA);
    });

    test("should match '**' with pathMatch: 'full' to a non-empty path", () async {
      final s = await recognize([Route(path: '**', pathMatch: PathMatch.full, component: cmpA)], 'a/b/c');
      checkActivatedRoute(s.root.firstChild, 'a/b/c', {}, cmpA);
    });

    test("should match '**' with pathMatch: 'full' to an empty path", () async {
      final s = await recognize([Route(path: '**', pathMatch: PathMatch.full, component: cmpA)], '');
      checkActivatedRoute(s.root.firstChild, '', {}, cmpA);
    });

    test("should match '**' with pathMatch: 'full' even when there are named outlets", () async {
      final s = await recognize([Route(path: '**', pathMatch: PathMatch.full, component: cmpA)], 'a/(aux:c)');
      checkActivatedRoute(s.root.firstChild, 'a', {}, cmpA);
    });

    test('should support segments after a wildcard', () async {
      final s = await recognize([
        Route(path: 'a', component: cmpA, children: [Route(path: '**/b', component: cmpB)]),
      ], 'a/1/2/b');
      final a = s.root.firstChild!;
      checkActivatedRoute(a, 'a', {}, cmpA);
      checkActivatedRoute(a.firstChild, '1/2/b', {}, cmpB);
    });

    group('with segments after', () {
      Future<RouterStateSnapshot> recognizer(String url) =>
          recognize([Route(path: 'foo/**/bar', component: cmpA)], url);

      test('matches a url with one segment for the wildcard', () async {
        final s = await recognizer('foo/a/bar');
        checkActivatedRoute(s.root.firstChild, 'foo/a/bar', {}, cmpA);
      });

      test('matches a url with multiple segments for the wildcard', () async {
        final s = await recognizer('foo/a/b/c/bar');
        checkActivatedRoute(s.root.firstChild, 'foo/a/b/c/bar', {}, cmpA);
      });

      test('matches a url with no segments for the wildcard', () async {
        final s = await recognizer('foo/bar');
        checkActivatedRoute(s.root.firstChild, 'foo/bar', {}, cmpA);
      });

      test('does not match a url with a wrong suffix', () async {
        await expectLater(recognizer('foo/a/b/baz'), throwsA(anything));
      });
    });

    group('with prefix', () {
      Future<RouterStateSnapshot> recognizer(String url) => recognize([Route(path: 'foo/**', component: cmpA)], url);

      test('matches a url with segments after the prefix', () async {
        final s = await recognizer('foo/a/b');
        checkActivatedRoute(s.root.firstChild, 'foo/a/b', {}, cmpA);
      });

      test('matches a url with no segments after the prefix', () async {
        final s = await recognizer('foo');
        checkActivatedRoute(s.root.firstChild, 'foo', {}, cmpA);
      });
    });

    group('with suffix', () {
      Future<RouterStateSnapshot> recognizer(String url) => recognize([Route(path: '**/bar', component: cmpA)], url);

      test('matches a url with segments before the suffix', () async {
        final s = await recognizer('a/b/bar');
        checkActivatedRoute(s.root.firstChild, 'a/b/bar', {}, cmpA);
      });

      test('matches a url with no segments before the suffix', () async {
        final s = await recognizer('bar');
        checkActivatedRoute(s.root.firstChild, 'bar', {}, cmpA);
      });
    });

    group('with wildcard and parameters', () {
      Future<ActivatedRouteSnapshot> wildcardChild(String path, String url) async {
        final s = await recognize([
          Route(path: 'a', component: cmpA, children: [Route(path: path, component: cmpB)]),
        ], url);
        final a = s.root.firstChild!;
        checkActivatedRoute(a, 'a', {}, cmpA);
        return a.firstChild!;
      }

      test('should support path parameter after a wildcard', () async {
        checkActivatedRoute(await wildcardChild('**/b/:id', 'a/1/2/b/3'), '1/2/b/3', {'id': '3'}, cmpB);
      });

      test('should support path parameter directly after a wildcard', () async {
        checkActivatedRoute(await wildcardChild('**/:id', 'a/1/2/3'), '1/2/3', {'id': '3'}, cmpB);
      });

      test('should support multiple path parameters after a wildcard', () async {
        checkActivatedRoute(
            await wildcardChild('**/:id1/:id2', 'a/1/2/3/4'), '1/2/3/4', {'id1': '3', 'id2': '4'}, cmpB);
      });

      test('should support path parameter before a wildcard', () async {
        checkActivatedRoute(await wildcardChild(':id/**', 'a/1/2/3'), '1/2/3', {'id': '1'}, cmpB);
      });

      test('should support multiple path parameters before a wildcard', () async {
        checkActivatedRoute(
            await wildcardChild(':id1/:id2/**', 'a/1/2/3/4'), '1/2/3/4', {'id1': '1', 'id2': '2'}, cmpB);
      });
    });
  });

  group('componentless routes', () {
    test('should work', () async {
      final s = await recognize([
        Route(path: 'p/:id', children: [
          Route(path: 'a', component: cmpA),
          Route(path: 'b', component: cmpB, outlet: 'aux'),
        ]),
      ], 'p/11;pp=22/(a;pa=33//aux:b;pb=44)');
      final p = s.root.firstChild!;
      checkActivatedRoute(p, 'p/11', {'id': '11', 'pp': '22'}, null);
      final c = p.children;
      checkActivatedRoute(c[0], 'a', {'id': '11', 'pp': '22', 'pa': '33'}, cmpA);
      checkActivatedRoute(c[1], 'b', {'id': '11', 'pp': '22', 'pb': '44'}, cmpB, 'aux');
    });

    test('should inherit params until encounters a normal route', () async {
      final s = await recognize([
        Route(path: 'p/:id', children: [
          Route(path: 'a/:name', children: [
            Route(path: 'b', component: cmpB, children: [Route(path: 'c', component: cmpC)]),
          ]),
        ]),
      ], 'p/11/a/victor/b/c', ParamsInheritanceStrategy.emptyOnly);
      final p = s.root.firstChild!;
      checkActivatedRoute(p, 'p/11', {'id': '11'}, null);
      final a = p.firstChild!;
      checkActivatedRoute(a, 'a/victor', {'id': '11', 'name': 'victor'}, null);
      final b = a.firstChild!;
      checkActivatedRoute(b, 'b', {'id': '11', 'name': 'victor'}, cmpB);
      checkActivatedRoute(b.firstChild, 'c', {}, cmpC);
    });

    test("should inherit all params if paramsInheritanceStrategy is 'always'", () async {
      final s = await recognize([
        Route(path: 'p/:id', children: [
          Route(path: 'a/:name', children: [
            Route(path: 'b', component: cmpB, children: [Route(path: 'c', component: cmpC)]),
          ]),
        ]),
      ], 'p/11/a/victor/b/c', ParamsInheritanceStrategy.always);
      final c = s.root.firstChild!.firstChild!.firstChild!.firstChild;
      checkActivatedRoute(c, 'c', {'id': '11', 'name': 'victor'}, cmpC);
    });
  });

  group('empty URL leftovers', () {
    test('should not throw when no children matching', () async {
      final s = await recognize([
        Route(path: 'a', component: cmpA, children: [Route(path: 'b', component: cmpB)])
      ], '/a');
      checkActivatedRoute(s.root.firstChild, 'a', {}, cmpA);
    });

    test('should not throw when no children matching (aux routes)', () async {
      final s = await recognize([
        Route(path: 'a', component: cmpA, children: [
          Route(path: 'b', component: cmpB),
          Route(path: '', component: cmpC, outlet: 'aux'),
        ]),
      ], '/a');
      final a = s.root.firstChild!;
      checkActivatedRoute(a, 'a', {}, cmpA);
      checkActivatedRoute(a.children[0], '', {}, cmpC, 'aux');
    });
  });

  group('custom path matchers', () {
    test('should run once', () async {
      var calls = 0;
      UrlMatchResult? matcher(List<UrlSegment> s, UrlSegmentGroup g, Route r) {
        calls++;
        return UrlMatchResult(consumed: s);
      }

      final s = await recognize([Route(matcher: matcher, component: cmpA)], '/a/1/b');
      checkActivatedRoute(s.root.firstChild, 'a/1/b', {}, cmpA);
      expect(calls, 1);
    });

    test('should use custom path matcher', () async {
      UrlMatchResult? matcher(List<UrlSegment> s, UrlSegmentGroup g, Route r) {
        if (s[0].path == 'a') {
          return UrlMatchResult(consumed: s.sublist(0, 2), posParams: {'id': s[1]});
        }
        return null;
      }

      final s = await recognize([
        Route(matcher: matcher, component: cmpA, children: [Route(path: 'b', component: cmpB)]),
      ], '/a/1;p=99/b', ParamsInheritanceStrategy.emptyOnly);
      final a = s.root.firstChild!;
      checkActivatedRoute(a, 'a/1', {'id': '1', 'p': '99'}, cmpA);
      checkActivatedRoute(a.firstChild, 'b', {}, cmpB);
    });

    test('should work with terminal route', () async {
      UrlMatchResult? matcher(List<UrlSegment> s, UrlSegmentGroup g, Route r) =>
          s.isEmpty ? UrlMatchResult(consumed: s) : null;
      final s = await recognize([Route(matcher: matcher, component: cmpA)], '');
      checkActivatedRoute(s.root.firstChild, '', {}, cmpA);
    });

    test('should work with child terminal route', () async {
      UrlMatchResult? matcher(List<UrlSegment> s, UrlSegmentGroup g, Route r) =>
          s.isEmpty ? UrlMatchResult(consumed: s) : null;
      final s = await recognize([
        Route(path: 'a', component: cmpA, children: [Route(matcher: matcher, component: cmpB)])
      ], 'a');
      checkActivatedRoute(s.root.firstChild, 'a', {}, cmpA);
    });
  });

  group('query parameters', () {
    test('should support query params', () async {
      final s = await recognize([Route(path: 'a', component: cmpA)], 'a?q=11');
      expect(s.root.queryParams, {'q': '11'});
      expect(s.root.queryParamMap.get('q'), '11');
    });

    test('should freeze query params object', () async {
      final s = await recognize([Route(path: 'a', component: cmpA)], 'a?q=11');
      expectUnmodifiable(s.root.queryParams);
    });

    test('should not freeze UrlTree query params', () async {
      final url = tree('a?q=11');
      await recognize([Route(path: 'a', component: cmpA)], 'a?q=11');
      url.queryParams['x'] = '1';
      expect(url.queryParams['x'], '1');
    });
  });

  group('fragment', () {
    test('should support fragment', () async {
      final s = await recognize([Route(path: 'a', component: cmpA)], 'a#f1');
      expect(s.root.fragment, 'f1');
    });
  });

  group('guards', () {
    test('should run canMatch guards on wildcard routes', () async {
      final s = await recognize([
        Route(path: '**', component: cmpA, data: {'id': 'a'}, canMatch: [(r, s, c) => false]),
        Route(path: '**', component: cmpB, data: {'id': 'b'}),
      ], 'a');
      expect(s.root.firstChild!.data['id'], 'b');
    });
  });

  group('with required param before wildcard', () {
    Future<RouterStateSnapshot> recognizer(String url) =>
        recognize([Route(path: 'foo/:anyRequired/**/bar', component: cmpA)], url);

    test('matches with one segment for wildcard', () async {
      final s = await recognizer('foo/required/a/bar');
      checkActivatedRoute(s.root.firstChild, 'foo/required/a/bar', {'anyRequired': 'required'}, cmpA);
    });

    test('matches with multiple segments for wildcard', () async {
      final s = await recognizer('foo/required/a/b/c/bar');
      checkActivatedRoute(s.root.firstChild, 'foo/required/a/b/c/bar', {'anyRequired': 'required'}, cmpA);
    });

    test('matches with no segments for wildcard', () async {
      final s = await recognizer('foo/required/bar');
      checkActivatedRoute(s.root.firstChild, 'foo/required/bar', {'anyRequired': 'required'}, cmpA);
    });

    test('does not match without the required segment', () async {
      await expectLater(recognizer('foo/bar'), throwsA(anything));
    });
  });

  group('snapshot creation', () {
    test('shares one queryParams object across every snapshot', () async {
      final s = await recognize([
        Route(path: 'a', children: [
          Route(path: '', children: [Route(path: '', component: cmpA)])
        ]),
      ], 'a?p=1&q=2');
      final snapshots = collectSnapshots(s.root);
      expect(snapshots.length, greaterThan(1));
      for (final snapshot in snapshots) {
        expect(snapshot.queryParams, same(s.root.queryParams));
      }
      expect(s.root.queryParams, {'p': '1', 'q': '2'});
      expectUnmodifiable(s.root.queryParams);
    });

    test('shares the parent params with a route that adds none of its own', () async {
      final s = await recognize([
        Route(path: 'a', children: [
          Route(path: '', component: cmpA),
          Route(path: '', outlet: 'modal', component: cmpB),
        ]),
      ], 'a;x=1/(modal:/())');
      final a = s.root.firstChild!;
      expect(a.params, {'x': '1'});
      expect(a.children.length, 2);
      for (final child in a.children) {
        expect(child.params, same(a.params));
        expectUnmodifiable(child.params);
      }
    });
  });

  group('outlet name uniqueness', () {
    test('rejects duplicates that appear only after empty path matches are merged', () async {
      await expectLater(
        recognize([
          Route(path: 'a', children: [
            Route(path: '', children: [Route(path: ':id', outlet: 'detail', component: cmpA)]),
          ]),
        ], 'a/(detail:1///(detail:2))'),
        throwsMessage("Two segments cannot have the same outlet name: '2' and '1'"),
      );
    });

    test('does not treat an outlet named after an Object member as a duplicate', () async {
      final s = await recognize([
        Route(path: 'a', children: [
          Route(path: 'b', outlet: 'constructor', component: cmpB),
          Route(path: 'c', component: cmpC),
        ]),
      ], 'a/(c//constructor:b)');
      final children = s.root.firstChild!.children;
      expect(children.length, 2);
      checkActivatedRoute(children[0], 'c', {}, cmpC);
      checkActivatedRoute(children[1], 'b', {}, cmpB, 'constructor');
    });
  });
}
