// Port of a subset of router_links.spec, router_link_active.spec,
// router_link_spec and the outlet/input-binding integration specs.

import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/router/router_library.dart';
import 'package:ngx_next/src/testing/server_test_platform.dart' show TestDomEvent;
import 'package:test/test.dart';

import 'helpers.dart';

final simpleCmp = cmp('simple-cmp', ['simple']);
final blankCmp = cmp('blank-cmp');

ComponentDef<Object?> linkCmp(List<Object> parts) => cmp('link-cmp', parts);

void main() {
  setUp(TCmp.log.clear);

  group('RouterLink', () {
    test('should support string router links on anchors', () async {
      final t = await createTestApp([
        Route(
            path: 'team/:id',
            component: linkCmp([
              LinkPart('link', configure: (l, c) {
                l.routerLink = '/team/33/simple';
                l.target = '_self';
              }),
              const OutletPart(),
            ]),
            children: [Route(path: 'simple', component: simpleCmp)]),
      ]);
      await t.navigateByUrl('/team/22');
      expect(t.html, contains('<a href="/team/33/simple" target="_self">link</a>'));
      final link = (t.rootCmp.outlets.single.component! as TCmp).links.single;
      expect(link.onClick(0, false, false, false, false), isFalse);
      await t.advance();
      expect(t.location.path(), '/team/33/simple');
      expect(t.text, 'linksimple');
      t.destroy();
    });

    test('handleClick reads the mouse button of the click event', () async {
      final t = await createTestApp([
        Route(path: 'a', component: linkCmp([LinkPart('link', configure: (l, c) => l.routerLink = '/b')])),
        Route(path: 'b', component: simpleCmp),
      ]);
      await t.navigateByUrl('/a');
      final link = (t.rootCmp.outlets.single.component! as TCmp).links.single;
      // A middle click keeps the browser's default (open in a new tab).
      expect(link.handleClick(TestDomEvent('click', button: 1)), isTrue);
      await t.advance();
      expect(t.location.path(), '/a');
      // A main-button click (or a synthetic click without a button) navigates.
      expect(link.handleClick(TestDomEvent('click', button: 0)), isFalse);
      await t.advance();
      expect(t.location.path(), '/b');
      t.destroy();
    });

    test('should not navigate on modified clicks or other targets', () async {
      final t = await createTestApp([
        Route(path: 'a', component: linkCmp([LinkPart('link', configure: (l, c) => l.routerLink = '/b')])),
        Route(path: 'b', component: simpleCmp),
      ]);
      await t.navigateByUrl('/a');
      final link = (t.rootCmp.outlets.single.component! as TCmp).links.single;
      expect(link.onClick(1, false, false, false, false), isTrue);
      expect(link.onClick(0, true, false, false, false), isTrue);
      expect(link.onClick(0, false, false, false, true), isTrue);
      link.target = '_blank';
      expect(link.onClick(0, false, false, false, false), isTrue);
      await t.advance();
      expect(t.location.path(), '/a');
      t.destroy();
    });

    test('should support router links on non-anchor elements (tabindex, no href)', () async {
      final t = await createTestApp([
        Route(
            path: 'a',
            component: linkCmp([LinkPart('link', tag: 'button', configure: (l, c) => l.routerLink = '/b')])),
        Route(path: 'b', component: simpleCmp),
      ]);
      await t.navigateByUrl('/a');
      expect(t.html, contains('<button tabindex="0">link</button>'));
      final link = (t.rootCmp.outlets.single.component! as TCmp).links.single;
      expect(link.href, isNull);
      expect(link.onClick(0, false, false, false, false), isTrue);
      await t.advance();
      expect(t.location.path(), '/b');
      t.destroy();
    });

    test('should keep an explicit tabindex on non-anchor elements', () async {
      final t = await createTestApp([
        Route(
            path: 'a',
            component: linkCmp([
              LinkPart('link', tag: 'div', attrs: const {'tabindex': '3'}, configure: (l, c) => l.routerLink = '/b')
            ])),
      ]);
      await t.navigateByUrl('/a');
      expect(t.html, contains('<div tabindex="3">link</div>'));
      t.destroy();
    });

    test('should support relative router links, query params and fragment', () async {
      final t = await createTestApp([
        Route(path: 'team/:id', component: cmp('team', [const OutletPart()]), children: [
          Route(
              path: 'link',
              component: linkCmp([
                LinkPart('link', configure: (l, c) {
                  l.routerLink = ['../simple'];
                  l.queryParams = {'q': '1'};
                  l.fragment = 'f';
                })
              ])),
          Route(path: 'simple', component: simpleCmp),
        ]),
      ]);
      await t.navigateByUrl('/team/22/link');
      expect(t.html, contains('href="/team/22/simple?q=1#f"'));
      final team = t.rootCmp.outlets.single.component! as TCmp;
      final link = (team.outlets.single.component! as TCmp).links.single;
      link.onClick(0, false, false, false, false);
      await t.advance();
      expect(t.location.path(true), '/team/22/simple?q=1#f');
      t.destroy();
    });

    test('should update the href when the url changes (queryParamsHandling preserve)', () async {
      final t = await createTestApp([
        Route(
            path: 'a',
            component: linkCmp([
              LinkPart('link', configure: (l, c) {
                l.routerLink = '/b';
                l.queryParamsHandling = QueryParamsHandling.preserve;
              })
            ])),
      ]);
      await t.navigateByUrl('/a?x=1');
      expect(t.html, contains('href="/b?x=1"'));
      await t.navigateByUrl('/a?x=2');
      expect(t.html, contains('href="/b?x=2"'));
      t.destroy();
    });

    test('should pass state and browserUrl on click', () async {
      final t = await createTestApp([
        Route(
            path: 'a',
            component: linkCmp([
              LinkPart('link', configure: (l, c) {
                l.routerLink = '/b';
                l.state = {'foo': 'bar'};
              })
            ])),
        Route(path: 'b', component: simpleCmp),
      ]);
      await t.navigateByUrl('/a');
      Map<String, Object?>? state;
      t.router.events.listen((e) {
        if (e is NavigationStart) state = t.router.getCurrentNavigation()!.extras.state;
      });
      final link = (t.rootCmp.outlets.single.component! as TCmp).links.single;
      link.onClick(0, false, false, false, false);
      await t.advance();
      expect(state, {'foo': 'bar'});
      expect((t.location.getState()! as Map<Object?, Object?>)['foo'], 'bar');
      t.destroy();
    });

    test('should support UrlTree router links', () async {
      final t = await createTestApp([
        Route(
            path: 'a',
            component:
                linkCmp([LinkPart('link', configure: (l, c) => l.routerLink = const DefaultUrlSerializer().parse('/b?c=1'))])),
        Route(path: 'b', component: simpleCmp),
      ]);
      await t.navigateByUrl('/a');
      expect(t.html, contains('href="/b?c=1"'));
      t.destroy();
    });

    test('null routerLink disables the link', () async {
      final t = await createTestApp([
        Route(path: 'a', component: linkCmp([LinkPart('link', configure: (l, c) => l.routerLink = null)])),
      ]);
      await t.navigateByUrl('/a');
      final link = (t.rootCmp.outlets.single.component! as TCmp).links.single;
      expect(link.urlTree, isNull);
      expect(link.href, isNull);
      expect(link.onClick(0, false, false, false, false), isTrue);
      t.destroy();
    });

    test('uses the location strategy to prepare the href (hash location)', () async {
      final t = await createTestApp([
        Route(path: 'a', component: linkCmp([LinkPart('link', configure: (l, c) => l.routerLink = '/b')])),
      ], features: [
        withHashLocation()
      ]);
      await t.navigateByUrl('/a');
      expect(t.html, contains('href="#/b"'));
      t.destroy();
    });
  });

  group('RouterLinkActive', () {
    ComponentDef<Object?> dummyLinkCmp({bool exact = false}) => linkCmp([
          const OutletPart(),
          LinkPart('link',
              configure: (l, c) => l.routerLink = ['./'],
              activeClasses: 'active',
              configureActive: (a, c) {
                a.routerLinkActiveOptions = {'exact': exact};
                a.ariaCurrentWhenActive = 'page';
              }),
        ]);

    test('should set the class when the link is active', () async {
      final t = await createTestApp([
        Route(path: 'team/:id', component: cmp('team', [const OutletPart()]), children: [
          Route(path: 'link', component: dummyLinkCmp(), children: [
            Route(path: '', component: simpleCmp),
            Route(path: 'simple', component: simpleCmp),
          ]),
        ]),
      ]);
      await t.navigateByUrl('/team/22/link;exact=true');
      await t.advance();
      expect(t.html, contains('<a href="/team/22/link;exact=true" class="active" aria-current="page">link</a>'));
      await t.navigateByUrl('/team/22/link/simple');
      await t.advance();
      expect(t.html, contains('class="active"'));
      t.destroy();
    });

    test('exact match only activates on the exact url', () async {
      final t = await createTestApp([
        Route(path: 'link', component: dummyLinkCmp(exact: true), children: [
          Route(path: '', component: blankCmp),
          Route(path: 'simple', component: simpleCmp),
        ]),
      ]);
      await t.navigateByUrl('/link');
      await t.advance();
      expect(t.html, contains('class="active"'));
      final active = (t.rootCmp.outlets.single.component! as TCmp).linkActives.single;
      expect(active.isActive, isTrue);
      await t.navigateByUrl('/link/simple');
      await t.advance();
      expect(t.html, isNot(contains('class="active"')));
      expect(t.html, isNot(contains('aria-current')));
      expect(active.isActive, isFalse);
      t.destroy();
    });

    test('emits isActiveChange', () async {
      final changes = <bool>[];
      final t = await createTestApp([
        Route(
            path: 'a',
            component: linkCmp([
              LinkPart('a',
                  configure: (l, c) => l.routerLink = '/a',
                  activeClasses: ['x', 'y'],
                  configureActive: (a, c) => a.isActiveChange.subscribe(changes.add)),
              LinkPart('b', configure: (l, c) => l.routerLink = '/b'),
            ])),
        Route(path: 'b', component: blankCmp),
      ]);
      await t.navigateByUrl('/a');
      await t.advance();
      expect(changes, [true]);
      expect(t.html, contains('class="x y"'));
      t.destroy();
    });

    test('tracks the descendant links of its content query', () async {
      final t = await createTestApp([
        Route(
            path: 'a',
            component: linkCmp([
              LinkPart('wrapper', tag: 'div', routerLink: false, activeClasses: 'active', children: [
                LinkPart('b', configure: (l, c) => l.routerLink = '/b'),
                LinkPart('a', configure: (l, c) => l.routerLink = '/a'),
              ]),
            ])),
        Route(path: 'b', component: blankCmp),
      ]);
      await t.navigateByUrl('/a');
      await t.advance();
      final active = (t.rootCmp.outlets.single.component! as TCmp).linkActives.single;
      expect(active.links!.map((l) => l.urlTree.toString()), ['/b', '/a']);
      expect(t.html, contains('<div class="active">wrapper<a href="/b">b</a><a href="/a">a</a></div>'));
      expect(active.isActive, isTrue);
      t.destroy();
    });

    test('updates when an input of a descendant link changes', () async {
      final t = await createTestApp([
        Route(
            path: 'a',
            component: linkCmp([
              LinkPart('wrapper', tag: 'div', routerLink: false, activeClasses: 'active', children: [
                LinkPart('x', configure: (l, c) => l.routerLink = '/x'),
              ]),
            ])),
      ]);
      await t.navigateByUrl('/a');
      await t.advance();
      final cmp = t.rootCmp.outlets.single.component! as TCmp;
      expect(cmp.linkActives.single.isActive, isFalse);
      final link = cmp.links.single;
      link.routerLink = '/a';
      link.ngOnChanges(const {});
      await t.advance();
      expect(cmp.linkActives.single.isActive, isTrue);
      expect(t.html, contains('<div class="active">'));
      t.destroy();
    });
  });

  group('RouterOutlet', () {
    test('provides routerOutletData to routed components', () async {
      final dataCmp = cmp('data-cmp', [Txt((c) => 'data ${c.injector.get<Signal<Object?>>(ROUTER_OUTLET_DATA)()}')]);
      final t = await createTestApp([Route(path: 'a', component: dataCmp)],
          rootDef: cmp('root-cmp', [const OutletPart()], (c) {}));
      final outlet = t.rootCmp.outlets.single;
      outlet.routerOutletData.applyValue('hello');
      await t.navigateByUrl('/a');
      expect(t.text, 'data hello');
      outlet.routerOutletData.applyValue('world');
      t.app.tick();
      expect(t.text, 'data world');
      t.destroy();
    });

    test('throws when reading the component of a deactivated outlet', () async {
      final t = await createTestApp([]);
      final outlet = t.rootCmp.outlets.single;
      expect(outlet.isActivated, isFalse);
      expect(() => outlet.component, throwsA(isA<Object>()));
      expect(outlet.activatedRouteData, isEmpty);
      t.destroy();
    });

    test('routed components resolve providers of the route injector and element injectors', () async {
      const token = InjectionToken<String>('t');
      String? fromRoute;
      final t = await createTestApp([
        Route(path: 'a', providers: const [
          ValueProvider(token, 'route')
        ], component: cmp('c', [], (c) {
          fromRoute = c.injector.get<String>(token);
        })),
      ]);
      await t.navigateByUrl('/a');
      expect(fromRoute, 'route');
      t.destroy();
    });

    test('route providers override root providers; element injectors come first', () async {
      const token = InjectionToken<String>('t');
      final seen = <String>[];
      final t = await createTestApp([
        Route(path: 'a', providers: const [
          ValueProvider(token, 'route')
        ], children: [
          Route(path: 'b', component: cmp('c', [], (c) => seen.add(c.injector.get<String>(token)))),
        ]),
        Route(path: 'plain', component: cmp('d', [], (c) => seen.add(c.injector.get<String>(token)))),
      ], providers: const [
        ValueProvider(token, 'root')
      ]);
      await t.navigateByUrl('/a/b');
      await t.navigateByUrl('/plain');
      expect(seen, ['route', 'root']);
      t.destroy();
    });

    test('nested outlets get their child contexts', () async {
      final t = await createTestApp([
        Route(path: 'p', component: cmp('p', ['p(', const OutletPart(), ')']), children: [
          Route(path: 'c', component: cmp('c', ['c(', const OutletPart(), ')']), children: [
            Route(path: 'd', component: simpleCmp),
          ]),
        ]),
      ]);
      await t.navigateByUrl('/p/c/d');
      expect(t.text, 'p(c(simple))');
      await t.navigateByUrl('/p');
      expect(t.text, 'p()');
      t.destroy();
    });
  });

  group('withComponentInputBinding', () {
    test('binds params, query params, data and resolved data to inputs', () async {
      final inputCmp = cmp('input-cmp', [Txt((c) => '${c.inputs}')], null, const ['id', 'q', 'title', 'resolved', 'missing']);
      final t = await createTestApp([
        Route(
            path: 'a/:id',
            component: inputCmp,
            data: {'title': 'T'},
            resolve: {'resolved': (r, s) => 'R'}),
      ], features: [
        withComponentInputBinding()
      ]);
      await t.navigateByUrl('/a/1?q=x');
      final c = t.rootCmp.outlets.single.component! as TCmp;
      expect(c.inputs, {'id': '1', 'q': 'x', 'title': 'T', 'resolved': 'R', 'missing': null});
      await t.navigateByUrl('/a/2');
      await t.advance();
      expect(c.inputs['id'], '2');
      expect(c.inputs['q'], isNull);
      t.destroy();
    });

    test('inputs are set before ngOnInit', () async {
      Object? idAtInit;
      final inputCmp = cmp('input-cmp', [Txt((c) {
        idAtInit ??= c.inputs['id'];
        return '';
      })], null, const ['id']);
      final t = await createTestApp([Route(path: 'a/:id', component: inputCmp)], features: [withComponentInputBinding()]);
      await t.navigateByUrl('/a/7');
      expect(idAtInit, '7');
      t.destroy();
    });

    test('records the bound inputs for ngOnChanges, skipping unchanged values', () async {
      final inputCmp = cmp('input-cmp', [], null, const ['id', 'q']);
      final t = await createTestApp([Route(path: 'a/:id', component: inputCmp)], features: [withComponentInputBinding()]);
      await t.navigateByUrl('/a/1');
      final c = t.rootCmp.outlets.single.component! as TCmp;
      expect(c.changes, [
        ['id:null->1(first)', 'q:null->null(first)']
      ]);
      await t.navigateByUrl('/a/1?q=x');
      await t.advance();
      expect(c.changes.last, ['q:null->x']);
      await t.navigateByUrl('/a/2?q=x');
      await t.advance();
      expect(c.changes.last, ['id:1->2']);
      expect(c.changes, hasLength(3));
      t.destroy();
    });

    test('queryParams: false does not bind query params', () async {
      final inputCmp = cmp('input-cmp', [], null, const ['q']);
      final t = await createTestApp([Route(path: 'a', component: inputCmp)],
          features: [withComponentInputBinding(const ComponentInputBindingOptions(queryParams: false))]);
      await t.navigateByUrl('/a?q=1');
      expect((t.rootCmp.outlets.single.component! as TCmp).inputs, {'q': null});
      t.destroy();
    });
  });
}
