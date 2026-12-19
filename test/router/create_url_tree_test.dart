// Port of angular/packages/router/test/create_url_tree.spec.ts.
import 'dart:async';
import 'dart:convert';

import 'package:ngx_next/src/common/location/testing/testing.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/view/change_detection_scheduler.dart' show PendingTasksInternal;
import 'package:ngx_next/src/core/view/view.dart' show ComponentDef;
import 'package:ngx_next/src/router/router_library.dart';
import 'package:test/test.dart';

const String protocolRelativeUrlWarning =
    "NG04019: Cannot serialize a UrlTree that would produce a protocol-relative URL. Falling back to '/' instead.";

/// Stand-in for Angular's `class {}` components: routes are recognized and
/// activated, but no outlet ever renders them.
ComponentDef<Object?> cmp([String name = 'cmp']) => ComponentDef<Object?>(
      type: Object,
      selector: name,
      factory: () => Object(),
      template: (ref) => throw UnimplementedError('not rendered'),
    );

Router createTestRouter({List<Route> routes = const <Route>[], List<Object> providers = const <Object>[]}) {
  final injector = EnvironmentInjector(
    <Object>[
      ValueProvider(PendingTasksInternal, PendingTasksInternal()),
      provideRouter(routes),
      ...provideLocationMocks(),
      ...providers,
    ],
    Injector.nullInjector,
    scopes: const {'root', 'platform'},
  );
  return injector.get<Router>(Router);
}

/// Runs [body] and returns what it printed (Angular's `console.warn` spy).
List<String> capturePrints(void Function() body) {
  final out = <String>[];
  runZoned(body, zoneSpecification: ZoneSpecification(print: (self, parent, zone, line) => out.add(line)));
  return out;
}

void main() {
  const serializer = DefaultUrlSerializer();

  void expectProtocolRelativeUrlFallback(UrlTree tree, [String expected = '/']) {
    late String serialized;
    final warnings = capturePrints(() => serialized = serializer.serialize(tree));
    expect(serialized, expected);
    expect(warnings, [protocolRelativeUrlWarning]);
  }

  group('createUrlTree', () {
    late Router router;

    setUp(() {
      router = createTestRouter();
      router.resetConfig([
        Route(path: 'parent', children: [
          Route(path: 'child', component: cmp()),
          Route(path: '**', outlet: 'secondary', component: cmp()),
        ]),
        Route(path: 'a', children: [
          Route(path: '**', component: cmp()),
          Route(path: '**', outlet: 'right', component: cmp()),
          Route(path: '**', outlet: 'left', component: cmp()),
        ]),
        Route(path: '**', component: cmp()),
        Route(path: '**', outlet: 'right', component: cmp()),
        Route(path: '**', outlet: 'left', component: cmp()),
        Route(path: '**', outlet: 'rootSecondary', component: cmp()),
      ]);
    });

    Future<UrlTree> createRoot(UrlTree tree, List<Object?> commands, [Params? queryParams, String? fragment]) async {
      await router.navigateByUrl(tree);
      return router.createUrlTree(
          commands, UrlCreationOptions(relativeTo: router.routerState.root, queryParams: queryParams, fragment: fragment));
    }

    UrlTree create(ActivatedRoute? relativeTo, List<Object?> commands, [Params? queryParams, String? fragment]) =>
        router.createUrlTree(
            commands, UrlCreationOptions(relativeTo: relativeTo, queryParams: queryParams, fragment: fragment));

    group('query parameters', () {
      test('should support parameter with multiple values', () async {
        final p1 = serializer.parse('/');
        final t1 = await createRoot(p1, ['/'], {
          'm': ['v1', 'v2']
        });
        expect(serializer.serialize(t1), '/?m=v1&m=v2');

        await router.navigateByUrl('/a/c');
        final t2 = create(router.routerState.root.children[0].children[0], [
          'c2'
        ], {
          'm': ['v1', 'v2']
        });
        expect(serializer.serialize(t2), '/a/c/c2?m=v1&m=v2');
      });

      test('should support parameter with empty arrays as values', () async {
        await router.navigateByUrl('/a/c');
        final t1 = create(router.routerState.root.children[0].children[0], ['c2'], {'m': <Object?>[]});
        expect(serializer.serialize(t1), '/a/c/c2');

        final t2 = create(router.routerState.root.children[0].children[0], ['c2'], {'m': <Object?>[], 'n': 1});
        expect(serializer.serialize(t2), '/a/c/c2?n=1');
      });

      test('should support parameter with single-item array', () async {
        await router.navigateByUrl('/a/c');
        final t1 = create(router.routerState.root.children[0].children[0], [
          'c2'
        ], {
          'm': [1]
        });
        expect(serializer.serialize(t1), '/a/c/c2?m=1');
        expect(t1.queryParams['m'], ['1']);
      });

      test('should set query params', () async {
        final p = serializer.parse('/');
        final t = await createRoot(p, [], {'a': 'hey'});
        expect(t.queryParams, {'a': 'hey'});
        expect(t.queryParamMap.get('a'), 'hey');
      });

      test('should stringify query params', () async {
        final p = serializer.parse('/');
        final t = await createRoot(p, [], {'a': 1});
        expect(t.queryParams, {'a': '1'});
        expect(t.queryParamMap.get('a'), '1');
      });

      test('should retain query parameter order', () async {
        await router.navigateByUrl('/a/c');
        final t = create(router.routerState.root.children[0].children[0], [
          'c2'
        ], {
          'z': 1,
          'a': '2',
          'm': [3, 4],
          'b': '5',
        });
        expect(serializer.serialize(t), '/a/c/c2?z=1&a=2&m=3&m=4&b=5');
      });
    });

    test('should navigate to the root', () async {
      final p = serializer.parse('/');
      final t = await createRoot(p, ['/']);
      expect(serializer.serialize(t), '/');
    });

    test('should error when navigating to the root segment with params', () async {
      final p = serializer.parse('/');
      await expectLater(
          createRoot(p, [
            '/',
            {'p': 11}
          ]),
          throwsA(predicate((Object? e) => e.toString().contains('Root segment cannot have matrix parameters'))));
    });

    test('should support nested segments', () async {
      final p = serializer.parse('/a/b');
      final t = await createRoot(p, ['/one', 11, 'two', 22]);
      expect(serializer.serialize(t), '/one/11/two/22');
    });

    test('should stringify positional parameters', () async {
      final p = serializer.parse('/a/b');
      final t = await createRoot(p, ['/one', 11]);
      final params = t.root.children[PRIMARY_OUTLET]!.segments;
      expect(params[0].path, 'one');
      expect(params[1].path, '11');
    });

    test('should support first segments containing slashes', () async {
      final p = serializer.parse('/');
      final t = await createRoot(p, [
        {'segmentPath': '/one'},
        'two/three'
      ]);
      expect(serializer.serialize(t), '/%2Fone/two%2Fthree');
    });

    group('leading empty path commands', () {
      test('should fall back for absolute navigations that would serialize as protocol-relative', () {
        final t = router.createUrlTree(['/', '', '', 'attacker.example', 'collect']);
        expectProtocolRelativeUrlFallback(t);
      });

      test('should fall back for an unsafe primary outlet string', () async {
        await router.navigateByUrl('/safe');
        final t = router.createUrlTree([
          {
            'outlets': {'primary': '/attacker.example/collect'}
          }
        ]);
        expectProtocolRelativeUrlFallback(t);
      });

      test('should fall back for an unsafe primary outlet array', () {
        final t = router.createUrlTree([
          {
            'outlets': {
              'primary': ['', 'attacker.example', 'collect']
            }
          }
        ]);
        expectProtocolRelativeUrlFallback(t);
      });

      test('should fall back for unsafe parent-relative commands', () async {
        router.resetConfig([Route(path: 'source', component: cmp())]);
        await router.navigateByUrl('/source');
        final t = create(router.routerState.root.firstChild, ['../', '', 'attacker.example', 'collect']);
        expectProtocolRelativeUrlFallback(t);
      });

      test('should fall back for an escaped slash after an empty path command', () {
        final t = router.createUrlTree([
          '/',
          '',
          {'segmentPath': '/'}
        ]);
        expectProtocolRelativeUrlFallback(t);
      });

      test('should fall back for final empty path commands', () {
        final t = router.createUrlTree(['/', '', '']);
        expectProtocolRelativeUrlFallback(t);
      });

      test('should fall back for dot segments that normalize to protocol-relative', () {
        final t = router.createUrlTree(['/', '.', '', 'attacker.example', 'collect']);
        expectProtocolRelativeUrlFallback(t);
      });

      test('should fall back for parent dot segments that normalize to protocol-relative', () {
        final t = router.createUrlTree(['/', '..', '', 'attacker.example', 'collect']);
        expectProtocolRelativeUrlFallback(t);
      });

      test('should preserve query params and fragment when falling back', () {
        final t = router.createUrlTree(['/', '', '', 'attacker.example', 'collect'],
            const UrlCreationOptions(queryParams: {'foo': 'bar'}, fragment: 'frag'));
        expectProtocolRelativeUrlFallback(t, '/?foo=bar#frag');
      });

      test('should not normalize a leading empty path command in a secondary outlet', () {
        final t = router.createUrlTree([
          '/',
          {
            'outlets': {
              'right': ['', 'child']
            }
          }
        ]);
        expect(t.root.children['right']!.segments.map((segment) => segment.path), ['', 'child']);
        expect(serializer.serialize(t), '/(right:/child)');
      });
    });

    group('named outlets', () {
      test('should preserve secondary segments', () async {
        final p = serializer.parse('/a/11/b(right:c)');
        final t = await createRoot(p, ['/a', 11, 'd']);
        expect(serializer.serialize(t), '/a/11/d(right:c)');
      });

      test('should support updating secondary segments (absolute)', () async {
        final p = serializer.parse('/a(right:b)');
        final t = await createRoot(p, [
          '/',
          {
            'outlets': {
              'right': ['c']
            }
          }
        ]);
        expect(serializer.serialize(t), '/a(right:c)');
      });

      test('should support updating secondary segments', () async {
        final p = serializer.parse('/a(right:b)');
        final t = await createRoot(p, [
          {
            'outlets': {
              'right': ['c', 11, 'd']
            }
          }
        ]);
        expect(serializer.serialize(t), '/a(right:c/11/d)');
      });

      test('should support updating secondary segments (nested case)', () async {
        final p = serializer.parse('/a/(b//right:c)');
        final t = await createRoot(p, [
          'a',
          {
            'outlets': {
              'right': ['d', 11, 'e']
            }
          }
        ]);
        expect(serializer.serialize(t), '/a/(b//right:d/11/e)');
      });

      test('should support removing secondary outlet with prefix', () async {
        final p = serializer.parse('/parent/(child//secondary:popup)');
        final t = await createRoot(p, [
          'parent',
          {
            'outlets': {'secondary': null}
          }
        ]);
        expect(serializer.serialize(t), '/parent/child');
      });

      test('should support updating secondary and primary outlets with prefix', () async {
        final p = serializer.parse('/parent/child');
        final t = await createRoot(p, [
          'parent',
          {
            'outlets': {'primary': 'child', 'secondary': 'popup'}
          }
        ]);
        expect(serializer.serialize(t), '/parent/(child//secondary:popup)');
      });

      test('should support updating two outlets at the same time relative to non-root segment', () async {
        await router.navigateByUrl('/parent/child');
        final t = create(router.routerState.root.children[0], [
          {
            'outlets': {'primary': 'child', 'secondary': 'popup'}
          }
        ]);
        expect(serializer.serialize(t), '/parent/(child//secondary:popup)');
      });

      test('should support adding multiple outlets with prefix', () async {
        final p = serializer.parse('');
        final t = await createRoot(p, [
          'parent',
          {
            'outlets': {'primary': 'child', 'secondary': 'popup'}
          }
        ]);
        expect(serializer.serialize(t), '/parent/(child//secondary:popup)');
      });

      test('should support updating clearing primary and secondary with prefix', () async {
        final p = serializer.parse('/parent/(child//secondary:popup)');
        final t = await createRoot(p, ['other']);
        expect(serializer.serialize(t), '/other');
      });

      test('should not clear secondary outlet when at root and prefix is used', () async {
        final p = serializer.parse('/other(rootSecondary:rootPopup)');
        final t = await createRoot(p, [
          'parent',
          {
            'outlets': {'primary': 'child', 'rootSecondary': null}
          }
        ]);
        expect(serializer.serialize(t), '/parent/child(rootSecondary:rootPopup)');
      });

      test('should not clear non-root secondary outlet when command is targeting root', () async {
        final p = serializer.parse('/parent/(child//secondary:popup)');
        final t = await createRoot(p, [
          {
            'outlets': {'secondary': null}
          }
        ]);
        expect(serializer.serialize(t), '/parent/(child//secondary:popup)');
      });

      test('can clear an auxiliary outlet at the correct segment level', () async {
        final p = serializer.parse('/parent/(child//secondary:popup)(rootSecondary:rootPopup)');
        final t = await createRoot(p, [
          'parent',
          {
            'outlets': {'primary': 'child', 'secondary': null}
          }
        ]);
        expect(serializer.serialize(t), '/parent/child(rootSecondary:rootPopup)');
      });

      test('works with named children of empty path primary, relative to non-empty parent', () async {
        router.resetConfig([
          Route(path: 'case', component: cmp(), children: [
            Route(path: '', component: cmp(), children: [
              Route(path: 'foo', outlet: 'foo', children: []),
            ]),
          ]),
        ]);
        await router.navigateByUrl('/case');
        expect(router.url, '/case');
        expect(
            router
                .createUrlTree([
                  {
                    'outlets': {
                      'foo': ['foo']
                    }
                  }
                ], UrlCreationOptions(relativeTo: router.routerState.root.firstChild))
                .toString(),
            '/case/(foo:foo)');
      });

      test('can change both primary and named outlets under an empty path', () async {
        router.resetConfig([
          Route(path: 'foo', children: [
            Route(path: '', component: cmp(), children: [
              Route(path: 'bar', component: cmp()),
              Route(path: 'baz', component: cmp(), outlet: 'other'),
            ]),
          ]),
        ]);
        await router.navigateByUrl('/foo/(bar//other:baz)');
        expect(router.url, '/foo/(bar//other:baz)');
        expect(
            router
                .createUrlTree([
                  {
                    'outlets': {
                      'other': null,
                      'primary': ['bar']
                    }
                  }
                ], UrlCreationOptions(relativeTo: router.routerState.root.firstChild))
                .toString(),
            '/foo/bar');
      });

      group('absolute navigations', () {
        test('with and pathless root', () async {
          router.resetConfig([
            Route(path: '', children: [Route(path: '**', outlet: 'left', component: cmp())]),
          ]);
          await router.navigateByUrl('(left:search)');
          expect(router.url, '/(left:search)');
          expect(
              router.createUrlTree([
                '/',
                {
                  'outlets': {
                    'left': ['projects', '123']
                  }
                }
              ]).toString(),
              '/(left:projects/123)');
        });

        test('empty path parent and sibling with a path', () async {
          router.resetConfig([
            Route(path: '', children: [
              Route(path: 'x', component: cmp()),
              Route(path: '**', outlet: 'left', component: cmp()),
            ]),
          ]);
          await router.navigateByUrl('/x(left:search)');
          expect(router.url, '/x(left:search)');
          expect(
              router.createUrlTree([
                '/',
                {
                  'outlets': {
                    'left': ['projects', '123']
                  }
                }
              ]).toString(),
              '/x(left:projects/123)');
          expect(
              router.createUrlTree([
                '/',
                {
                  'outlets': {
                    'primary': [
                      {
                        'outlets': {
                          'left': ['projects', '123']
                        }
                      }
                    ]
                  }
                }
              ]).toString(),
              '/x(left:projects/123)');
        });

        test('empty path parent and sibling', () async {
          router.resetConfig([
            Route(path: '', children: [
              Route(path: '', component: cmp()),
              Route(path: '**', outlet: 'left', component: cmp()),
              Route(path: '**', outlet: 'right', component: cmp()),
            ]),
          ]);
          await router.navigateByUrl('/(left:search//right:define)');
          expect(router.url, '/(left:search//right:define)');
          expect(
              router.createUrlTree([
                '/',
                {
                  'outlets': {
                    'left': ['projects', '123']
                  }
                }
              ]).toString(),
              '/(left:projects/123//right:define)');
        });

        test('two pathless parents', () async {
          router.resetConfig([
            Route(path: '', children: [
              Route(path: '', children: [Route(path: '**', outlet: 'left', component: cmp())]),
            ]),
          ]);
          await router.navigateByUrl('(left:search)');
          expect(router.url, '/(left:search)');
          expect(
              router.createUrlTree([
                '/',
                {
                  'outlets': {
                    'left': ['projects', '123']
                  }
                }
              ]).toString(),
              '/(left:projects/123)');
        });

        test('maintains structure when primary outlet is not pathless', () async {
          router.resetConfig([
            Route(path: 'a', children: [Route(path: '**', outlet: 'left', component: cmp())]),
            Route(path: '**', outlet: 'left', component: cmp()),
          ]);
          await router.navigateByUrl('/a/(left:search)');
          expect(router.url, '/a/(left:search)');
          expect(
              router.createUrlTree([
                '/',
                {
                  'outlets': {
                    'left': ['projects', '123']
                  }
                }
              ]).toString(),
              '/a/(left:search)(left:projects/123)');
        });
      });
    });

    test('can navigate to nested route where commands is string', () async {
      final p = serializer.parse('/');
      final t = await createRoot(p, [
        '/',
        {
          'outlets': {
            'primary': [
              'child',
              {
                'outlets': {'primary': 'nested-primary'}
              }
            ]
          }
        }
      ]);
      expect(serializer.serialize(t), '/child/nested-primary');
    });

    test('should throw when outlets is not the last command', () async {
      final p = serializer.parse('/a');
      await expectLater(
          createRoot(p, [
            'a',
            {
              'outlets': {
                'right': ['c']
              }
            },
            'c'
          ]),
          throwsA(anything));
    });

    test('should support updating using a string', () async {
      final p = serializer.parse('/a(right:b)');
      final t = await createRoot(p, [
        {
          'outlets': {'right': 'c/11/d'}
        }
      ]);
      expect(serializer.serialize(t), '/a(right:c/11/d)');
    });

    test('should support updating primary and secondary segments at once', () async {
      final p = serializer.parse('/a(right:b)');
      final t = await createRoot(p, [
        {
          'outlets': {'primary': 'y/z', 'right': 'c/11/d'}
        }
      ]);
      expect(serializer.serialize(t), '/y/z(right:c/11/d)');
    });

    test('should support removing primary segment', () async {
      final p = serializer.parse('/a/(b//right:c)');
      final t = await createRoot(p, [
        'a',
        {
          'outlets': {'primary': null, 'right': 'd'}
        }
      ]);
      expect(serializer.serialize(t), '/a/(right:d)');
    });

    test('should support removing secondary segments', () async {
      final p = serializer.parse('/a(right:b)');
      final t = await createRoot(p, [
        {
          'outlets': {'right': null}
        }
      ]);
      expect(serializer.serialize(t), '/a');
    });

    test('should support removing parenthesis for primary segment on second path element', () async {
      final p = serializer.parse('/a/(b//right:c)');
      final t = await createRoot(p, [
        'a',
        {
          'outlets': {'right': null}
        }
      ]);
      expect(serializer.serialize(t), '/a/b');
    });

    test('should update matrix parameters', () async {
      final p = serializer.parse('/a;pp=11');
      final t = await createRoot(p, [
        '/a',
        {'pp': 22, 'dd': 33}
      ]);
      expect(serializer.serialize(t), '/a;pp=22;dd=33');
    });

    test('should create matrix parameters', () async {
      final p = serializer.parse('/a');
      final t = await createRoot(p, [
        '/a',
        {'pp': 22, 'dd': 33}
      ]);
      expect(serializer.serialize(t), '/a;pp=22;dd=33');
    });

    test('should create matrix parameters together with other segments', () async {
      final p = serializer.parse('/a');
      final t = await createRoot(p, [
        '/a',
        'b',
        {'aa': 22, 'bb': 33}
      ]);
      expect(serializer.serialize(t), '/a/b;aa=22;bb=33');
    });

    test('should stringify matrix parameters', () async {
      await router.navigateByUrl('/a');
      final relative = create(router.routerState.root.children[0], [
        {'pp': 22}
      ]);
      final segmentR = relative.root.children[PRIMARY_OUTLET]!.segments[0];
      expect(segmentR.parameterMap.get('pp'), '22');

      final pa = serializer.parse('/a');
      final absolute = await createRoot(pa, [
        '/b',
        {'pp': 33}
      ]);
      final segmentA = absolute.root.children[PRIMARY_OUTLET]!.segments[0];
      expect(segmentA.parameterMap.get('pp'), '33');
    });

    group('relative navigation', () {
      test('should work', () async {
        await router.navigateByUrl('/a/(c//left:cp)(left:ap)');
        final t = create(router.routerState.root.children[0], ['c2']);
        expect(serializer.serialize(t), '/a/(c2//left:cp)(left:ap)');
      });

      test('should work when the first command starts with a ./', () async {
        await router.navigateByUrl('/a/(c//left:cp)(left:ap)');
        final t = create(router.routerState.root.children[0], ['./c2']);
        expect(serializer.serialize(t), '/a/(c2//left:cp)(left:ap)');
      });

      test('should work when the first command is ./)', () async {
        await router.navigateByUrl('/a/(c//left:cp)(left:ap)');
        final t = create(router.routerState.root.children[0], ['./', 'c2']);
        expect(serializer.serialize(t), '/a/(c2//left:cp)(left:ap)');
      });

      test('should support parameters-only navigation', () async {
        await router.navigateByUrl('/a');
        final t = create(router.routerState.root.children[0], [
          {'k': 99}
        ]);
        expect(serializer.serialize(t), '/a;k=99');
      });

      test('should support parameters-only navigation (nested case)', () async {
        await router.navigateByUrl('/a/(c//left:cp)(left:ap)');
        final t = create(router.routerState.root.children[0], [
          {'x': 99}
        ]);
        expect(serializer.serialize(t), '/a;x=99(left:ap)');
      });

      test('should support parameters-only navigation (with a double dot)', () async {
        await router.navigateByUrl('/a/(c//left:cp)(left:ap)');
        final t = create(router.routerState.root.children[0].children[0], [
          '../',
          {'x': 5}
        ]);
        expect(serializer.serialize(t), '/a;x=5(left:ap)');
      });

      test('should work when index > 0', () async {
        await router.navigateByUrl('/a/c');
        final t = create(router.routerState.root.children[0].children[0], ['c2']);
        expect(serializer.serialize(t), '/a/c/c2');
      });

      test('should support going to a parent (within a segment)', () async {
        await router.navigateByUrl('/a/c');
        final t = create(router.routerState.root.children[0].children[0], ['../c2']);
        expect(serializer.serialize(t), '/a/c2');
      });

      test('should support going to a parent (across segments)', () async {
        await router.navigateByUrl('/q/(a/(c//left:cp)//left:qp)(left:ap)');
        expect(router.url, '/q(left:ap)');
        // The `**` route drops the children of `q`, so Angular passes
        // `root.children[0].children[0]`, i.e. `undefined` (relative to the
        // root): the Dart port passes null.
        expect(router.routerState.root.children[0].children, isEmpty);
        final t = create(null, ['../../q2']);
        expect(serializer.serialize(t), '/q2(left:ap)');
      });

      test('should navigate to the root', () async {
        await router.navigateByUrl('/a/c');
        final t = create(router.routerState.root.children[0], ['../']);
        expect(serializer.serialize(t), '/');
      });

      test('should work with ../ when absolute url', () async {
        await router.navigateByUrl('/a/c');
        final t = create(router.routerState.root.children[0].children[0], ['../', 'c2']);
        expect(serializer.serialize(t), '/a/c2');
      });

      test('should work relative to root', () async {
        await router.navigateByUrl('/');
        final t = create(router.routerState.root, ['11']);
        expect(serializer.serialize(t), '/11');
      });

      test('should throw when too many ..', () async {
        await router.navigateByUrl('/a/(c//left:cp)(left:ap)');
        expect(() => create(router.routerState.root.children[0], ['../../']), throwsA(anything));
      });

      test('should support updating secondary segments', () async {
        await router.navigateByUrl('/a/b');
        final t = create(router.routerState.root.children[0].children[0], [
          {
            'outlets': {
              'right': ['c']
            }
          }
        ]);
        expect(serializer.serialize(t), '/a/b/(right:c)');
      });
    });

    test('should set fragment', () async {
      final p = serializer.parse('/');
      final t = await createRoot(p, [], {}, 'fragment');
      expect(t.fragment, 'fragment');
    });

    // Angular passes `router.routerState.root.children[0]` of a router that
    // has not navigated, i.e. `undefined`: the Dart port passes null.
    test('should support pathless route', () {
      final t = create(null, ['b']);
      expect(serializer.serialize(t), '/b');
    });

    test('should support pathless route with ../ at root', () {
      final t = create(null, ['../b']);
      expect(serializer.serialize(t), '/b');
    });

    test('should support pathless child of pathless root', () async {
      router.resetConfig([
        Route(path: '', children: [
          Route(path: '', component: cmp()),
          Route(path: 'lazy', component: cmp()),
        ]),
      ]);
      await router.navigateByUrl('/');
      final t = create(router.routerState.root.children[0].children[0], ['lazy']);
      expect(serializer.serialize(t), '/lazy');
    });
  });

  group('defaultQueryParamsHandling', () {
    Future<Router> setupRouter(QueryParamsHandling defaultQueryParamsHandling) async {
      final router = createTestRouter(providers: [
        provideRouter([Route(path: '**', component: cmp())],
            [withRouterConfig(RouterConfigOptions(defaultQueryParamsHandling: defaultQueryParamsHandling))]),
      ]);
      await router.navigateByUrl('/initial?a=1');
      return router;
    }

    test('can use "merge" as the default', () async {
      final router = await setupRouter(QueryParamsHandling.merge);
      await router.navigate(['new'], const NavigationExtras(queryParams: {'b': 2}));
      expect(router.url, '/new?a=1&b=2');
    });

    test('can use "perserve" as the default', () async {
      final router = await setupRouter(QueryParamsHandling.preserve);
      await router.navigate(['new'], const NavigationExtras(queryParams: {'b': 2}));
      expect(router.url, '/new?a=1');
    });

    test('can override the default by providing a new option', () async {
      final router = await setupRouter(QueryParamsHandling.preserve);
      await router.navigate(
          ['new'], const NavigationExtras(queryParams: {'b': 2}, queryParamsHandling: QueryParamsHandling.merge));
      expect(router.url, '/new?a=1&b=2');
      await router.navigate(['replace'], const NavigationExtras(queryParamsHandling: QueryParamsHandling.replace));
      expect(router.url, '/replace');
    });
  });

  group('createUrlTreeFromSnapshot', () {
    // Angular's 'can create a UrlTree relative to empty path named parent'
    // renders components through RouterOutlets; it is covered by the
    // integration tests of the outlet.

    test('can navigate to relative to `ActivatedRouteSnapshot` in guard', () async {
      late Router router;
      Object guard(ActivatedRouteSnapshot snapshot, RouterStateSnapshot state) {
        router.navigateByUrl(createUrlTreeFromSnapshot(snapshot, ['../sibling']));
        return false;
      }

      router = createTestRouter(routes: [
        Route(path: 'parent', component: cmp(), children: [
          Route(path: 'guarded', component: cmp(), canActivate: [guard]),
          Route(path: 'sibling', component: cmp()),
        ]),
      ]);
      await router.navigateByUrl('parent/guarded');
      // Let the navigation started by the guard complete.
      await Future<void>.delayed(Duration.zero);
      expect(router.url, '/parent/sibling');
    });

    test('should remove query params with null or undefined values', () async {
      final router = createTestRouter();
      router.resetConfig([Route(path: '**', component: cmp())]);
      await router.navigateByUrl('/a?a=1&b=2&c=3');
      final tree = createUrlTreeFromSnapshot(router.routerState.snapshot.root, [], {'a': null, 'b': null, 'c': '4'});
      expect(router.serializeUrl(tree), '/a?c=4');
    });

    test('creates trees relative to a snapshot child', () async {
      final router = createTestRouter(routes: [
        Route(path: 'parent', component: cmp(), children: [
          Route(path: 'child', component: cmp()),
        ]),
      ]);
      await router.navigateByUrl('/parent/child');
      final child = router.routerState.snapshot.root.firstChild!.firstChild!;
      expect(router.serializeUrl(createUrlTreeFromSnapshot(child, ['../other'], {'q': 1}, 'f')),
          '/parent/other?q=1#f');
      expect(router.serializeUrl(createUrlTreeFromSnapshot(child, ['/abs'])), '/abs');
    });
  });

  group('createUrlTree with custom serializer', () {
    late Router router;
    late UrlSerializer customSerializer;

    setUp(() {
      customSerializer = CustomUrlSerializer();
      router = createTestRouter(providers: [ValueProvider(UrlSerializer, customSerializer)]);
    });

    test('should work with custom URL serializer that handles objects', () {
      final tree = router.createUrlTree([
        'a'
      ], const UrlCreationOptions(queryParams: {
        'someObject': {'a': 1}
      }));
      final url = customSerializer.serialize(tree);
      expect(url, '/a?someObject=%7B%22a%22:1%7D');
      final parsedTree = customSerializer.parse(url);
      expect(parsedTree.queryParams, {
        'someObject': {'a': 1}
      });
    });

    test('should work with custom URL serializer and empty arrays', () {
      final tree = router.createUrlTree(['a'], const UrlCreationOptions(queryParams: {'empty': <Object?>[]}));
      final url = customSerializer.serialize(tree);
      expect(url, '/a?empty=%5B%5D');
      final parsedTree = customSerializer.parse(url);
      expect(parsedTree.queryParams, {'empty': <Object?>[]});
    });

    test('should work with custom URL serializer and single item arrays', () {
      final tree = router.createUrlTree([
        'a'
      ], const UrlCreationOptions(queryParams: {
        'one': ['1']
      }));
      final url = customSerializer.serialize(tree);
      expect(url, '/a?one=%5B%221%22%5D');
      final parsedTree = customSerializer.parse(url);
      expect(parsedTree.queryParams, {
        'one': ['1']
      });
    });
  });
}

class CustomUrlSerializer extends DefaultUrlSerializer {
  @override
  UrlTree parse(String url) {
    final tree = super.parse(url);
    final qp = <String, Object?>{};
    tree.queryParams.forEach((key, value) {
      if (value is String && (value.startsWith('{') || value.startsWith('['))) {
        try {
          qp[key] = jsonDecode(value);
        } catch (e) {
          // ignored, as in Angular's spec.
        }
      } else {
        qp[key] = value;
      }
    });
    tree.queryParams = qp;
    return tree;
  }

  @override
  String serialize(UrlTree tree) {
    final qp = <String, Object?>{};
    tree.queryParams.forEach((key, value) {
      if (value is Map || value is List) {
        qp[key] = jsonEncode(value);
      } else {
        qp[key] = value;
      }
    });
    tree.queryParams = qp;
    return super.serialize(tree);
  }
}
