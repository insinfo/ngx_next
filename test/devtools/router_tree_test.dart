// Router tree (read-only) and navigation through the DevTools backend.
import 'package:ngx_next/devtools.dart';
import 'package:ngx_next/src/core/debug/class_debug_info.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/router/router_library.dart' as r;
import 'package:test/test.dart';

import '../router/helpers.dart';

Object authGuard(r.ActivatedRouteSnapshot route, r.RouterStateSnapshot state) => true;

Object? userResolver(r.ActivatedRouteSnapshot route, r.RouterStateSnapshot state) => 'u';

ComponentDef<Object?> named(ComponentDef<Object?> def, String className) => ComponentDef<Object?>(
      type: def.type,
      selector: def.selector,
      factory: def.factory,
      template: def.template,
      debugInfo: ClassDebugInfo(className: className),
    );

void main() {
  final simple = named(cmp('simple-cmp', ['simple']), 'SimpleCmp');
  final other = named(cmp('other-cmp', ['other']), 'OtherCmp');
  final routes = [
    r.Route(path: '', redirectTo: 'simple', pathMatch: r.PathMatch.full),
    r.Route(
      path: 'simple',
      component: simple,
      canActivate: [authGuard],
      resolve: {'user': userResolver},
      title: 'Simple',
      data: {'flag': true, 'fn': () {}},
    ),
    r.Route(path: 'other', component: other, children: [r.Route(path: 'child', component: simple)]),
    r.Route(path: 'lazy', loadChildren: () => [r.Route(path: 'x', component: other)]),
    r.Route(path: 'side', component: other, outlet: 'aux'),
  ];

  test('parseRoutes describes the configuration and the active routes', () async {
    final t = await createTestApp(routes);
    await t.navigateByUrl('/simple');
    final root = parseRoutes(t.router);
    expect(root.component, 'App Root');
    expect(root.isActive, isTrue);
    final children = root.children!;
    expect(children.map((c) => c.path), ['/', '/simple', '/other', '/lazy', '/(aux:side)']);
    expect(children[0].redirectTo, 'simple');
    expect(children[0].pathMatch, 'full');
    expect(children[0].component, 'no-name-route');
    final s = children[1];
    expect(s.component, 'SimpleCmp');
    expect(s.isActive, isTrue);
    expect(s.canActivateGuards, ['authGuard']);
    expect(s.resolvers, {'user': 'userResolver'});
    expect(s.title, 'Simple');
    expect(s.data, {'flag': true, 'fn': '[Non-serializable data]'});
    expect(children[2].isActive, isFalse);
    expect(children[2].children!.single.path, '/other/child');
    expect(children[3].isLazy, isTrue);
    expect(children[3].component, 'lazy [Lazy]');
    expect(children[4].isAux, isTrue);
    t.destroy();
  });

  test('getRoutes / navigateRoute over the message bus', () async {
    final t = await createTestApp(routes);
    await t.navigateByUrl('/simple');
    final (page, ui) = InMemoryMessageBus.pair(sync: true);
    final received = <(String, List<Object?>)>[];
    ui.onAny((topic, args) => received.add((topic, args)));
    final backend = DevToolsBackend(page);
    ui.emit(Topic.queryNgAvailability);
    ui.emit(Topic.getRoutes);
    final tree = received.lastWhere((m) => m.$1 == Topic.updateRouterTree).$2.single! as List;
    final root = Route.fromJson((tree.single as Map).cast());
    expect(root.children!.firstWhere((c) => c.path == '/simple').isActive, isTrue);

    ui.emit(Topic.navigateRoute, ['/other']);
    await t.advance();
    expect(t.router.url, '/other');
    ui.emit(Topic.getRoutes);
    final tree2 = received.lastWhere((m) => m.$1 == Topic.updateRouterTree).$2.single! as List;
    final root2 = Route.fromJson((tree2.single as Map).cast());
    expect(root2.children!.firstWhere((c) => c.path == '/other').isActive, isTrue);
    backend.shutdown();
    t.destroy();
  });
}
