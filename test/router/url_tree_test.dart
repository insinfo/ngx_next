// Port of angular/packages/router/test/url_tree.spec.ts and
// url_serializer.spec.ts.
import 'dart:async';

import 'package:ngx_next/src/common/location/testing/testing.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/core/view/change_detection_scheduler.dart' show PendingTasksInternal;
import 'package:ngx_next/src/router/router_library.dart';
import 'package:test/test.dart';

const String protocolRelativeUrlWarning =
    "NG04019: Cannot serialize a UrlTree that would produce a protocol-relative URL. Falling back to '/' instead.";

Router createTestRouter([List<Object> providers = const <Object>[]]) {
  final injector = EnvironmentInjector(
    <Object>[
      ValueProvider(PendingTasksInternal, PendingTasksInternal()),
      provideRouter(<Route>[]),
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

/// Fake router for `isActive` (Angular's spec uses a duck-typed object).
class FakeRouter implements Router {
  FakeRouter(this.serializer, String finalUrl)
      : _lastSuccessful = signal<Navigation?>(Navigation(
          id: 1,
          initialUrl: serializer.parse(finalUrl),
          extractedUrl: serializer.parse(finalUrl),
          finalUrl: serializer.parse(finalUrl),
          trigger: NavigationTrigger.imperative,
          extras: const NavigationExtras(),
          abort: () {},
          routesRecognizeHandler: NavigationDeferredHandle(),
          beforeActivateHandler: NavigationDeferredHandle(),
        ));

  final DefaultUrlSerializer serializer;
  final WritableSignal<Navigation?> _lastSuccessful;

  @override
  UrlTree parseUrl(String url) => serializer.parse(url);

  @override
  Signal<Navigation?> get lastSuccessfulNavigation => _lastSuccessful;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void expectSegment(UrlSegmentGroup? segment, String expected, [bool hasChildren = false]) {
  expect(segment, isNotNull);
  if (segment!.segments.any((s) => s.path.isEmpty)) {
    fail('UrlSegments cannot be empty ${segment.segments}');
  }
  final p = segment.segments.map(serializePath).join('/');
  expect(p, expected);
  expect(segment.children.isNotEmpty, hasChildren);
}

void main() {
  const serializer = DefaultUrlSerializer();

  group('UrlTree', () {
    group('DefaultUrlSerializer', () {
      test('should parse query parameters', () {
        final tree = serializer.parse('/path/to?k=v&k/(a;b)=c');
        expect(tree.queryParams, {'k': 'v', 'k/(a;b)': 'c'});
      });

      test('should allow question marks in query param values', () {
        final tree = serializer.parse('/path/to?first=http://foo/bar?baz=true&second=123');
        expect(tree.queryParams, {'first': 'http://foo/bar?baz=true', 'second': '123'});
      });

      test('should parse a query param named like an Object.prototype member', () {
        final tree = serializer.parse('/path/to?hasOwnProperty=foo&bar=baz');
        expect(tree.queryParams, {'hasOwnProperty': 'foo', 'bar': 'baz'});
      });

      test('create, serialize, parse, serialize results in same serialized tree with outlet and no primary children',
          () {
        final router = createTestRouter();
        final th = router.createUrlTree([
          '/',
          {
            'outlets': {
              'a': ['a'],
              'b': [
                {
                  'outlets': {
                    'a': ['b1']
                  }
                }
              ],
            }
          }
        ]);
        final serialized = router.serializeUrl(th);
        final p = router.parseUrl(serialized);
        expect(router.serializeUrl(p), serialized);
      });

      test('should work with named outlet with primary and immediate named siblings', () {
        final router = createTestRouter();
        final tree = router.createUrlTree([
          {
            'outlets': {
              'primary': ['Home'],
              'app': ['Welcome'],
              'dock': [
                {
                  'outlets': {
                    'primary': 'left',
                    '1': [
                      'One',
                      {'pinned': true}
                    ],
                  }
                }
              ],
            }
          }
        ]);
        final url = tree.toString();
        // Angular (JS object key order) prints the `1` outlet first inside
        // `dock`; Dart maps keep insertion order (same as Angular here
        // because `primary` is always serialized first).
        expect(url, '/Home(app:Welcome//dock:/(left//1:One;pinned=true))');
        final tree2 = serializer.parse(url);
        expect(serializer.serialize(tree2), url);
      });
    });

    group('containsTree', () {
      group('exact = true', () {
        test('should return true when two tree are the same', () {
          const url = '/one/(one//left:three)(right:four)';
          final t1 = serializer.parse(url);
          final t2 = serializer.parse(url);
          expect(containsTree(t1, t2, exactMatchOptions), isTrue);
          expect(containsTree(t2, t1, exactMatchOptions), isTrue);
        });

        test('should return true when queryParams are the same', () {
          final t1 = serializer.parse('/one/two?test=1&page=5');
          final t2 = serializer.parse('/one/two?test=1&page=5');
          expect(containsTree(t1, t2, exactMatchOptions), isTrue);
        });

        test('should return true when queryParams are the same but with different order', () {
          final t1 = serializer.parse('/one/two?test=1&page=5');
          final t2 = serializer.parse('/one/two?page=5&test=1');
          expect(containsTree(t1, t2, exactMatchOptions), isTrue);
        });

        test('should return true when queryParams contains array params that are the same', () {
          final t1 = serializer.parse('/one/two?test=a&test=b&pages=5&pages=6');
          final t2 = serializer.parse('/one/two?test=a&test=b&pages=5&pages=6');
          expect(containsTree(t1, t2, exactMatchOptions), isTrue);
        });

        test('should return false when queryParams contains array params but are not the same', () {
          final t1 = serializer.parse('/one/two?test=a&test=b&pages=5&pages=6');
          final t2 = serializer.parse('/one/two?test=a&test=b&pages=5&pages=7');
          expect(containsTree(t1, t2, subsetMatchOptions), isFalse);
        });

        test('should return false when queryParams are not the same', () {
          final t1 = serializer.parse('/one/two?test=1&page=5');
          final t2 = serializer.parse('/one/two?test=1');
          expect(containsTree(t1, t2, exactMatchOptions), isFalse);
        });

        test('should return false when queryParams are not the same (multiple params)', () {
          final t1 = serializer.parse('/one/two?test=4&test=4&test=2');
          final t2 = serializer.parse('/one/two?test=4&test=3&test=2');
          expect(containsTree(t1, t2, subsetMatchOptions), isFalse);
        });

        test('should return true when queryParams are the same in different order', () {
          final t1 = serializer.parse('/one/two?test=4&test=3&test=2');
          final t2 = serializer.parse('/one/two?test=2&test=3&test=4');
          expect(containsTree(t1, t2, subsetMatchOptions), isTrue);
        });

        test('should return true when queryParams are the same in different order (with duplicates)', () {
          final t1 = serializer.parse('/one/two?test=4&test=4&test=1');
          final t2 = serializer.parse('/one/two?test=1&test=4&test=4');
          expect(containsTree(t1, t2, subsetMatchOptions), isTrue);
        });

        test('should return false when containee is missing queryParams', () {
          final t1 = serializer.parse('/one/two?page=5');
          final t2 = serializer.parse('/one/two');
          expect(containsTree(t1, t2, exactMatchOptions), isFalse);
        });

        test('should return false when paths are not the same', () {
          final t1 = serializer.parse('/one/two(right:three)');
          final t2 = serializer.parse('/one/two2(right:three)');
          expect(containsTree(t1, t2, exactMatchOptions), isFalse);
        });

        test('should return false when container has an extra child', () {
          final t1 = serializer.parse('/one/two(right:three)');
          final t2 = serializer.parse('/one/two');
          expect(containsTree(t1, t2, exactMatchOptions), isFalse);
        });

        test('should return false when containee has an extra child', () {
          final t1 = serializer.parse('/one/two');
          final t2 = serializer.parse('/one/two(right:three)');
          expect(containsTree(t1, t2, exactMatchOptions), isFalse);
        });
      });

      group('isActive', () {
        test('should allow partial match options and use subset match options as default', () {
          final router = FakeRouter(serializer, '/one/two?a=1&b=2');
          final t2 = serializer.parse('/one/two?a=1');
          // Angular's `Partial<IsActiveMatchOptions>` is `subsetMatchOptions.copyWith(...)`.
          expect(isActive(t2, router, subsetMatchOptions.copyWith(paths: PathMatchOption.exact))(), isTrue);
        });

        test('should use subset match options as base for other properties', () {
          final router = FakeRouter(serializer, '/one/two#frag');
          final t2 = serializer.parse('/one/two#diff');
          expect(isActive(t2, router, subsetMatchOptions.copyWith(paths: PathMatchOption.exact))(), isTrue);
        });

        test('parses string urls with the router', () {
          final router = FakeRouter(serializer, '/one/two');
          expect(isActive('/one', router)(), isTrue);
          expect(isActive('/three', router)(), isFalse);
        });
      });

      group('exact = false', () {
        test('should return true when containee is missing a segment', () {
          final t1 = serializer.parse('/one/(two//left:three)(right:four)');
          final t2 = serializer.parse('/one/(two//left:three)');
          expect(containsTree(t1, t2, subsetMatchOptions), isTrue);
        });

        test('should return true when containee is missing some paths', () {
          final t1 = serializer.parse('/one/two/three');
          final t2 = serializer.parse('/one/two');
          expect(containsTree(t1, t2, subsetMatchOptions), isTrue);
        });

        test('should return true container has its paths split into multiple segments', () {
          final t1 = serializer.parse('/one/(two//left:three)');
          final t2 = serializer.parse('/one/two');
          expect(containsTree(t1, t2, subsetMatchOptions), isTrue);
        });

        test('should return false when containee has extra segments', () {
          final t1 = serializer.parse('/one/two');
          final t2 = serializer.parse('/one/(two//left:three)');
          expect(containsTree(t1, t2, subsetMatchOptions), isFalse);
        });

        test('should return false containee has segments that the container does not have', () {
          final t1 = serializer.parse('/one/(two//left:three)');
          final t2 = serializer.parse('/one/(two//right:four)');
          expect(containsTree(t1, t2, subsetMatchOptions), isFalse);
        });

        test('should return false when containee has extra paths', () {
          final t1 = serializer.parse('/one');
          final t2 = serializer.parse('/one/two');
          expect(containsTree(t1, t2, subsetMatchOptions), isFalse);
        });

        test('should return true when queryParams are the same', () {
          final t1 = serializer.parse('/one/two?test=1&page=5');
          final t2 = serializer.parse('/one/two?test=1&page=5');
          expect(containsTree(t1, t2, subsetMatchOptions), isTrue);
        });

        test('should return true when container contains containees queryParams', () {
          final t1 = serializer.parse('/one/two?test=1&u=5');
          final t2 = serializer.parse('/one/two?u=5');
          expect(containsTree(t1, t2, subsetMatchOptions), isTrue);
        });

        test('should return true when containee does not have queryParams', () {
          final t1 = serializer.parse('/one/two?page=5');
          final t2 = serializer.parse('/one/two');
          expect(containsTree(t1, t2, subsetMatchOptions), isTrue);
        });

        test('should return false when containee has but container does not have queryParams', () {
          final t1 = serializer.parse('/one/two');
          final t2 = serializer.parse('/one/two?page=1');
          expect(containsTree(t1, t2, subsetMatchOptions), isFalse);
        });

        test('should return true when container has array params but containee does not have', () {
          final t1 = serializer.parse('/one/two?test=a&test=b&pages=5&pages=6');
          final t2 = serializer.parse('/one/two?test=a&test=b');
          expect(containsTree(t1, t2, subsetMatchOptions), isTrue);
        });

        test('should return false when containee has array params but container does not have', () {
          final t1 = serializer.parse('/one/two?test=a&test=b');
          final t2 = serializer.parse('/one/two?test=a&test=b&pages=5&pages=6');
          expect(containsTree(t1, t2, subsetMatchOptions), isFalse);
        });

        test('should return false when containee has different queryParams', () {
          final t1 = serializer.parse('/one/two?page=5');
          final t2 = serializer.parse('/one/two?test=1');
          expect(containsTree(t1, t2, subsetMatchOptions), isFalse);
        });

        test('should return false when containee has more queryParams than container', () {
          final t1 = serializer.parse('/one/two?page=5');
          final t2 = serializer.parse('/one/two?page=5&test=1');
          expect(containsTree(t1, t2, subsetMatchOptions), isFalse);
        });
      });

      group('ignored query params', () {
        test('should return true when queryParams differ but are ignored', () {
          final t1 = serializer.parse('/?test=1&page=2');
          final t2 = serializer.parse('/?test=3&page=4&x=y');
          expect(containsTree(t1, t2, exactMatchOptions.copyWith(queryParams: ParamMatchOption.ignored)), isTrue);
        });
      });

      group('fragment', () {
        test('should return false when fragments differ but options require exact match', () {
          final t1 = serializer.parse('/#fragment1');
          final t2 = serializer.parse('/#fragment2');
          expect(containsTree(t1, t2, exactMatchOptions.copyWith(fragment: FragmentMatchOption.exact)), isFalse);
        });

        test('should return true when fragments differ but options ignore the fragment', () {
          final t1 = serializer.parse('/#fragment1');
          final t2 = serializer.parse('/#fragment2');
          expect(containsTree(t1, t2, exactMatchOptions.copyWith(fragment: FragmentMatchOption.ignored)), isTrue);
        });
      });

      group('matrix params', () {
        group('ignored', () {
          test('returns true when matrix params differ but are ignored', () {
            final t1 = serializer.parse('/a;id=15;foo=foo');
            final t2 = serializer.parse('/a;abc=123');
            expect(containsTree(t1, t2, exactMatchOptions.copyWith(matrixParams: ParamMatchOption.ignored)), isTrue);
          });
        });

        group('exact match', () {
          const matrixParams = ParamMatchOption.exact;

          test('returns true when matrix params match', () {
            final t1 = serializer.parse('/a;id=15;foo=foo');
            final t2 = serializer.parse('/a;id=15;foo=foo');
            expect(containsTree(t1, t2, exactMatchOptions.copyWith(matrixParams: matrixParams)), isTrue);
          });

          test('returns false when matrix params differ', () {
            final t1 = serializer.parse('/a;id=15;foo=foo');
            final t2 = serializer.parse('/a;abc=123');
            expect(containsTree(t1, t2, exactMatchOptions.copyWith(matrixParams: matrixParams)), isFalse);
          });

          test('returns true when matrix params match on the subset of the matched url tree', () {
            final t1 = serializer.parse('/a;id=15;foo=bar/c');
            final t2 = serializer.parse('/a;id=15;foo=bar');
            expect(containsTree(t1, t2, subsetMatchOptions.copyWith(matrixParams: matrixParams)), isTrue);
          });

          test(
              'should return true when matrix params match on subset of urlTree match '
              'with container paths split into multiple segments', () {
            final t1 = serializer.parse('/one;a=1/(two;b=2//left:three)');
            final t2 = serializer.parse('/one;a=1/two;b=2');
            expect(containsTree(t1, t2, subsetMatchOptions.copyWith(matrixParams: matrixParams)), isTrue);
          });
        });

        group('subset match', () {
          const matrixParams = ParamMatchOption.subset;

          test('returns true when matrix params match', () {
            final t1 = serializer.parse('/a;id=15;foo=foo');
            final t2 = serializer.parse('/a;id=15;foo=foo');
            expect(containsTree(t1, t2, exactMatchOptions.copyWith(matrixParams: matrixParams)), isTrue);
          });

          test('returns true when container has extra matrix params', () {
            final t1 = serializer.parse('/a;id=15;foo=foo');
            final t2 = serializer.parse('/a;id=15');
            expect(containsTree(t1, t2, exactMatchOptions.copyWith(matrixParams: matrixParams)), isTrue);
          });

          test('returns false when matrix params differ', () {
            final t1 = serializer.parse('/a;id=15;foo=foo');
            final t2 = serializer.parse('/a;abc=123');
            expect(containsTree(t1, t2, exactMatchOptions.copyWith(matrixParams: matrixParams)), isFalse);
          });

          test('returns true when matrix params match on the subset of the matched url tree', () {
            final t1 = serializer.parse('/a;id=15;foo=bar/c');
            final t2 = serializer.parse('/a;id=15;foo=bar');
            expect(containsTree(t1, t2, subsetMatchOptions.copyWith(matrixParams: matrixParams)), isTrue);
          });

          test(
              'should return true when matrix params match on subset of urlTree match '
              'with container paths split into multiple segments', () {
            final t1 = serializer.parse('/one;a=1/(two;b=2//left:three)');
            final t2 = serializer.parse('/one;a=1/two');
            expect(containsTree(t1, t2, subsetMatchOptions.copyWith(matrixParams: matrixParams)), isTrue);
          });
        });

        group('options', () {
          test('should default to subset matching when options are omitted', () {
            final t1 = serializer.parse('/one/two/three');
            final t2 = serializer.parse('/one/two');
            expect(containsTree(t1, t2), isTrue);
          });

          test('should perform exact matching when passing exactMatchOptions', () {
            final t1 = serializer.parse('/one/two/three');
            final t2 = serializer.parse('/one/two');
            expect(containsTree(t1, t2, exactMatchOptions), isFalse);
            final t3 = serializer.parse('/one/two');
            expect(containsTree(t3, t2, exactMatchOptions), isTrue);
          });

          test('should require exact query parameter matches when passing exactMatchOptions', () {
            final t1 = serializer.parse('/one/two?a=1&b=2');
            final t2 = serializer.parse('/one/two?a=1');
            expect(containsTree(t1, t2, exactMatchOptions), isFalse);
          });

          test('should handle null options gracefully', () {
            final t1 = serializer.parse('/one/two/three');
            final t2 = serializer.parse('/one/two');
            expect(containsTree(t1, t2, null), isTrue);
          });
        });

        group('partial options', () {
          test('should allow overriding specific options while applying subset defaults for the rest', () {
            final t1 = serializer.parse('/one/two/three?test=1&page=5');
            final t2 = serializer.parse('/one/two?test=1');
            expect(containsTree(t1, t2, subsetMatchOptions.copyWith(paths: PathMatchOption.subset)), isTrue);
          });

          test('should enforce exact paths when explicitly set while keeping subset queryParams default', () {
            final t1 = serializer.parse('/one/two/three?test=1&page=5');
            final t2 = serializer.parse('/one/two?test=1');
            expect(containsTree(t1, t2, subsetMatchOptions.copyWith(paths: PathMatchOption.exact)), isFalse);
          });
        });
      });
    });
  });

  group('url serializer', () {
    const url = DefaultUrlSerializer();

    test('should parse the root url', () {
      final tree = url.parse('/');
      expectSegment(tree.root, '');
      expect(url.serialize(tree), '/');
    });

    test('should parse non-empty urls', () {
      final tree = url.parse('one/two');
      expectSegment(tree.root.children[PRIMARY_OUTLET], 'one/two');
      expect(url.serialize(tree), '/one/two');
    });

    test('should parse multiple secondary segments', () {
      final tree = url.parse('/one/two(left:three//right:four)');
      expectSegment(tree.root.children[PRIMARY_OUTLET], 'one/two');
      expectSegment(tree.root.children['left'], 'three');
      expectSegment(tree.root.children['right'], 'four');
      expect(url.serialize(tree), '/one/two(left:three//right:four)');
    });

    test('should parse secondary segments with an = in the name', () {
      final tree = url.parse('/path/to/some=file');
      expect(tree.root.children['primary']!.segments[2].path, 'some=file');
    });

    test('should parse segments with matrix parameters when the name contains an =', () {
      final tree = url.parse('/path/to/some=file;test=11');
      final segment = tree.root.children['primary']!.segments[2];
      expect(segment.path, 'some=file');
      expect(segment.parameterMap.keys, hasLength(1));
      expect(segment.parameterMap.get('test'), '11');
    });

    test('should parse segments that end with an =', () {
      final tree = url.parse('/password/de/MDAtMNTk=');
      expect(tree.root.children['primary']!.segments[2].path, 'MDAtMNTk=');
    });

    test('should parse segments that only contain an =', () {
      final tree = url.parse('example.com/prefix/=');
      expect(tree.root.children['primary']!.segments[2].path, '=');
    });

    test('should parse segments with matrix parameter values containing an =', () {
      final tree = url.parse('/path/to/something;query=file=test;query2=test2');
      final segment = tree.root.children['primary']!.segments[2];
      expect(segment.path, 'something');
      expect(segment.parameterMap.keys, hasLength(2));
      expect(segment.parameterMap.get('query'), 'file=test');
      expect(segment.parameterMap.get('query2'), 'test2');
    });

    test('should parse top-level nodes with only secondary segment', () {
      final tree = url.parse('/(left:one)');
      expect(tree.root.numberOfChildren, 1);
      expectSegment(tree.root.children['left'], 'one');
      expect(url.serialize(tree), '/(left:one)');
    });

    test('should parse nodes with only secondary segment', () {
      final tree = url.parse('/one/(left:two)');
      final one = tree.root.children[PRIMARY_OUTLET];
      expectSegment(one, 'one', true);
      expect(one!.numberOfChildren, 1);
      expectSegment(one.children['left'], 'two');
      expect(url.serialize(tree), '/one/(left:two)');
    });

    test('should not parse empty path segments with params', () {
      expect(
          () => url.parse('/one/two/(;a=1//right:;b=2)'),
          throwsA(predicate((Object? e) => e.toString().contains('Empty path url segment cannot have parameters'))));
    });

    test('should parse scoped secondary segments', () {
      final tree = url.parse('/one/(two//left:three)');
      final primary = tree.root.children[PRIMARY_OUTLET];
      expectSegment(primary, 'one', true);
      expectSegment(primary!.children[PRIMARY_OUTLET], 'two');
      expectSegment(primary.children['left'], 'three');
      expect(url.serialize(tree), '/one/(two//left:three)');
    });

    test('should parse scoped secondary segments with unscoped ones', () {
      final tree = url.parse('/one/(two//left:three)(right:four)');
      final primary = tree.root.children[PRIMARY_OUTLET];
      expectSegment(primary, 'one', true);
      expectSegment(primary!.children[PRIMARY_OUTLET], 'two');
      expectSegment(primary.children['left'], 'three');
      expectSegment(tree.root.children['right'], 'four');
      expect(url.serialize(tree), '/one/(two//left:three)(right:four)');
    });

    test('should parse secondary segments that have children', () {
      final tree = url.parse('/one(left:two/three)');
      expectSegment(tree.root.children[PRIMARY_OUTLET], 'one');
      expectSegment(tree.root.children['left'], 'two/three');
      expect(url.serialize(tree), '/one(left:two/three)');
    });

    test('should parse a secondary segment named "__proto__"', () {
      final tree = url.parse('/one(__proto__:two)');
      expectSegment(tree.root.children[PRIMARY_OUTLET], 'one');
      expectSegment(tree.root.children['__proto__'], 'two');
      expect(tree.root.numberOfChildren, 2);
      expect(url.serialize(tree), '/one(__proto__:two)');
    });

    test('should parse an empty secondary segment group', () {
      final tree = url.parse('/one()');
      expectSegment(tree.root.children[PRIMARY_OUTLET], 'one');
      expect(url.serialize(tree), '/one');
    });

    test('should parse key-value matrix params', () {
      final tree = url.parse('/one;a=11a;b=11b(left:two;c=22//right:three;d=33)');
      expectSegment(tree.root.children[PRIMARY_OUTLET], 'one;a=11a;b=11b');
      expectSegment(tree.root.children['left'], 'two;c=22');
      expectSegment(tree.root.children['right'], 'three;d=33');
      expect(url.serialize(tree), '/one;a=11a;b=11b(left:two;c=22//right:three;d=33)');
    });

    test('should parse key only matrix params', () {
      final tree = url.parse('/one;a');
      expectSegment(tree.root.children[PRIMARY_OUTLET], 'one;a=');
      expect(url.serialize(tree), '/one;a=');
    });

    test('should parse query params (root)', () {
      final tree = url.parse('/?a=1&b=2');
      expect(tree.root.children, isEmpty);
      expect(tree.queryParams, {'a': '1', 'b': '2'});
      expect(url.serialize(tree), '/?a=1&b=2');
    });

    test('should parse query params', () {
      final tree = url.parse('/one?a=1&b=2');
      expect(tree.queryParams, {'a': '1', 'b': '2'});
    });

    test('should parse query params when with parenthesis', () {
      final tree = url.parse('/one?a=(11)&b=(22)');
      expect(tree.queryParams, {'a': '(11)', 'b': '(22)'});
    });

    test('should parse query params when with slashes', () {
      final tree = url.parse('/one?a=1/2&b=3/4');
      expect(tree.queryParams, {'a': '1/2', 'b': '3/4'});
    });

    test('should parse key only query params', () {
      final tree = url.parse('/one?a');
      expect(tree.queryParams, {'a': ''});
    });

    test('should parse a value-empty query param', () {
      final tree = url.parse('/one?a=');
      expect(tree.queryParams, {'a': ''});
    });

    test('should parse value-empty query params', () {
      final tree = url.parse('/one?a=&b=');
      expect(tree.queryParams, {'a': '', 'b': ''});
    });

    test('should serializer query params', () {
      final tree = url.parse('/one?a');
      expect(url.serialize(tree), '/one?a=');
    });

    test('should handle multiple query params of the same name into an array', () {
      final tree = url.parse('/one?a=foo&a=bar&a=swaz');
      expect(tree.queryParams, {
        'a': ['foo', 'bar', 'swaz']
      });
      expect(tree.queryParamMap.get('a'), 'foo');
      expect(tree.queryParamMap.getAll('a'), ['foo', 'bar', 'swaz']);
      expect(url.serialize(tree), '/one?a=foo&a=bar&a=swaz');
    });

    test('should parse fragment', () {
      final tree = url.parse('/one#two');
      expect(tree.fragment, 'two');
      expect(url.serialize(tree), '/one#two');
    });

    test('should parse fragment (root)', () {
      final tree = url.parse('/#one');
      expectSegment(tree.root, '');
      expect(url.serialize(tree), '/#one');
    });

    test('should parse empty fragment', () {
      final tree = url.parse('/one#');
      expect(tree.fragment, '');
      expect(url.serialize(tree), '/one#');
    });

    test('should parse no fragment', () {
      final tree = url.parse('/one');
      expect(tree.fragment, isNull);
      expect(url.serialize(tree), '/one');
    });

    group('encoding/decoding', () {
      test('should encode/decode path segments and parameters', () {
        final u = '/${encodeUriSegment('one two')};${encodeUriSegment('p 1')}=${encodeUriSegment('v 1')};'
            '${encodeUriSegment('p 2')}=${encodeUriSegment('v 2')}';
        final tree = url.parse(u);
        expect(tree.root.children[PRIMARY_OUTLET]!.segments[0].path, 'one two');
        expect(tree.root.children[PRIMARY_OUTLET]!.segments[0].parameters, {'p 1': 'v 1', 'p 2': 'v 2'});
        expect(url.serialize(tree), u);
      });

      test('should encode/decode "slash" in path segments and parameters', () {
        final u = '/${encodeUriSegment('one/two')};${encodeUriSegment('p/1')}=${encodeUriSegment('v/1')}/three';
        final tree = url.parse(u);
        final segment = tree.root.children[PRIMARY_OUTLET]!.segments[0];
        expect(segment.path, 'one/two');
        expect(segment.parameters, {'p/1': 'v/1'});
        expect(segment.parameterMap.get('p/1'), 'v/1');
        expect(segment.parameterMap.getAll('p/1'), ['v/1']);
        expect(url.serialize(tree), u);
      });

      test('should encode/decode query params', () {
        final u = '/one?${encodeUriQuery('p 1')}=${encodeUriQuery('v 1')}&${encodeUriQuery('p 2')}='
            '${encodeUriQuery('v 2')}';
        final tree = url.parse(u);
        expect(tree.queryParams, {'p 1': 'v 1', 'p 2': 'v 2'});
        expect(tree.queryParamMap.get('p 1'), 'v 1');
        expect(tree.queryParamMap.get('p 2'), 'v 2');
        expect(url.serialize(tree), u);
      });

      test('should decode spaces in query as %20 or +', () {
        final u1p = url.parse('/one?foo=bar baz');
        final u2p = url.parse('/one?foo=bar+baz');
        final u3p = url.parse('/one?foo=bar%20baz');
        expect(url.serialize(u1p), url.serialize(u2p));
        expect(url.serialize(u2p), url.serialize(u3p));
        expect(u1p.queryParamMap.get('foo'), 'bar baz');
        expect(u2p.queryParamMap.get('foo'), 'bar baz');
        expect(u3p.queryParamMap.get('foo'), 'bar baz');
      });

      test('should encode query params leaving sub-delimiters intact', () {
        const percentChars = '/?#&+=[] ';
        const percentCharsEncoded = '%2F%3F%23%26%2B%3D%5B%5D%20';
        const intactChars = r"!$'()*,;:";
        const params = percentChars + intactChars;
        const paramsEncoded = percentCharsEncoded + intactChars;
        const mixedCaseString = 'sTrInG';
        expect(encodeUriQuery(percentChars), percentCharsEncoded);
        expect(encodeUriQuery(intactChars), intactChars);
        expect(encodeUriQuery(params + params), paramsEncoded + paramsEncoded);
        expect(encodeUriQuery(mixedCaseString + params), mixedCaseString + paramsEncoded);
      });

      test('should encode/decode fragment', () {
        final u = '/one#${encodeUriFragment('one two=three four')}';
        final tree = url.parse(u);
        expect(tree.fragment, 'one two=three four');
        expect(url.serialize(tree), '/one#one%20two=three%20four');
      });
    });

    group('special character encoding/decoding', () {
      test('should parse encoded parens in matrix params', () {
        final auxParsed = url.parse('/abc;foo=(other:val)').root;
        final fooParsed = url.parse('/abc;foo=%28other:val%29').root;

        expect(auxParsed.children[PRIMARY_OUTLET]!.segments.length, 1);
        expect(auxParsed.children[PRIMARY_OUTLET]!.segments[0].path, 'abc');
        expect(auxParsed.children[PRIMARY_OUTLET]!.segments[0].parameters, {'foo': ''});
        expect(auxParsed.children['other']!.segments.length, 1);
        expect(auxParsed.children['other']!.segments[0].path, 'val');

        expect(fooParsed.children[PRIMARY_OUTLET]!.segments.length, 1);
        expect(fooParsed.children[PRIMARY_OUTLET]!.segments[0].path, 'abc');
        expect(fooParsed.children[PRIMARY_OUTLET]!.segments[0].parameters, {'foo': '(other:val)'});
      });

      test('should serialize encoded parens in matrix params', () {
        final parsed = url.parse('/abc;foo=%28one%29');
        expect(url.serialize(parsed), '/abc;foo=%28one%29');
      });

      test('should not serialize encoded parens in query params', () {
        final parsed = url.parse('/abc?foo=%28one%29');
        expect(parsed.queryParams, {'foo': '(one)'});
        expect(url.serialize(parsed), '/abc?foo=(one)');
      });

      const unreserved = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~';

      test('should encode a minimal set of special characters in queryParams', () {
        const notEncoded = '$unreserved:@!\$\'*,();';
        const encode = ' +%&=#[]/?';
        const encoded = '%20%2B%25%26%3D%23%5B%5D%2F%3F';
        final parsed = url.parse('/foo');
        parsed.queryParams = {'notEncoded': notEncoded, 'encode': encode};
        expect(url.serialize(parsed), '/foo?notEncoded=$notEncoded&encode=$encoded');
      });

      test('should encode a minimal set of special characters in fragment', () {
        const notEncoded = '$unreserved:@!\$\'*,();+&=#/?';
        const encode = ' %<>`"[]';
        const encoded = '%20%25%3C%3E%60%22%5B%5D';
        final parsed = url.parse('/foo');
        parsed.fragment = notEncoded + encode;
        expect(url.serialize(parsed), '/foo#$notEncoded$encoded');
      });

      test('should encode minimal special characters plus parens and semi-colon in matrix params', () {
        const notEncoded = '$unreserved:@!\$\'*,&';
        const encode = ' /%=#()[];?+';
        const encoded = '%20%2F%25%3D%23%28%29%5B%5D%3B%3F%2B';
        final parsed = url.parse('/foo');
        parsed.root.children[PRIMARY_OUTLET]!.segments[0].parameters = {'notEncoded': notEncoded, 'encode': encode};
        expect(url.serialize(parsed), '/foo;notEncoded=$notEncoded;encode=$encoded');
      });

      test('should encode special characters in the path the same as matrix params', () {
        const notEncoded = '$unreserved:@!\$\'*,&';
        const encode = ' /%=#()[];?+';
        const encoded = '%20%2F%25%3D%23%28%29%5B%5D%3B%3F%2B';
        final parsed = url.parse('/foo');
        parsed.root.children[PRIMARY_OUTLET]!.segments[0].path = notEncoded + encode;
        expect(url.serialize(parsed), '/$notEncoded$encoded');
      });

      test('should correctly encode ampersand in segments', () {
        const testUrl = '/parent&child';
        final parsed = url.parse(testUrl);
        expect(url.serialize(parsed), testUrl);
      });
    });

    group('multiple leading slashes', () {
      test('should normalize multiple leading slashes when parsing', () {
        expect(url.serialize(url.parse('///test')), '/test');
      });

      test('should normalize any number of leading slashes when parsing', () {
        expect(url.serialize(url.parse('////test')), '/test');
        expect(url.serialize(url.parse('/////test')), '/test');
      });

      test('should preserve query params and fragments after normalizing leading slashes', () {
        expect(url.serialize(url.parse('///test?foo=bar#frag')), '/test?foo=bar#frag');
      });
    });

    group('leading empty path segments', () {
      void expectFallback(UrlTree tree, String expected) {
        late String serialized;
        final warnings = capturePrints(() => serialized = url.serialize(tree));
        expect(serialized, expected);
        expect(warnings, [protocolRelativeUrlWarning]);
      }

      test('should fall back for a parsed primary outlet that would serialize as protocol-relative', () {
        final tree = url.parse('/(primary://attacker.example/collect)?token=RESET_TOKEN');
        expectFallback(tree, '/?token=RESET_TOKEN');
      });

      test('should fall back for multiple leading empty primary segments', () {
        final tree = url.parse('/attacker.example/collect');
        tree.root.children[PRIMARY_OUTLET]!.segments.insertAll(0, [UrlSegment('', {}), UrlSegment('', {})]);
        expectFallback(tree, '/');
      });

      test('should fall back for unsafe trees with secondary outlets, query params, and fragments', () {
        final tree = url.parse('/attacker.example/collect(popup:compose)?token=RESET_TOKEN#OAUTH_TOKEN');
        tree.root.children[PRIMARY_OUTLET]!.segments.insert(0, UrlSegment('', {}));
        expectFallback(tree, '/?token=RESET_TOKEN#OAUTH_TOKEN');
      });

      test('should fall back for a parsed path with dot and leading empty segment that would normalize to '
          'protocol-relative', () {
        final tree = url.parse('/.;/(//evil.test)');
        expectFallback(tree, '/');
      });

      test('should fall back for dot segments collapsing to protocol-relative path', () {
        final tree = url.parse('/attacker.example/collect');
        tree.root.children[PRIMARY_OUTLET]!.segments.insertAll(0, [UrlSegment('.', {}), UrlSegment('', {})]);
        expectFallback(tree, '/');
      });

      test('should fall back for double dot segments collapsing to protocol-relative path', () {
        final tree = url.parse('/attacker.example/collect');
        tree.root.children[PRIMARY_OUTLET]!.segments.insertAll(0, [UrlSegment('..', {}), UrlSegment('', {})]);
        expectFallback(tree, '/');
      });
    });

    group('error handling', () {
      test('should throw when invalid characters inside children', () {
        expect(() => url.parse('/one/(left#one)'), throwsA(anything));
      });

      test('should throw when missing closing )', () {
        expect(() => url.parse('/one/(left'), throwsA(anything));
      });

      test('should throw when the URL is too deeply nested', () {
        var urlStr = 'a';
        for (var i = 0; i < 60; i++) {
          urlStr = 'p/($urlStr)';
        }
        expect(() => url.parse('/$urlStr'),
            throwsA(predicate((Object? e) => e.toString().contains('URL is too deep'))));
      });

      test('should not throw when the URL is nested within the limit', () {
        var urlStr = 'a';
        for (var i = 0; i < 40; i++) {
          urlStr = 'p/($urlStr)';
        }
        expect(() => url.parse('/$urlStr'), returnsNormally);
      });
    });

    group('numeric parameter and outlet names', () {
      test('should round-trip numeric names without adding the internal sentinel', () {
        final tree = url.parse('/one;7=a;32=b;032=c;1e3=d(32:two)');
        expect(tree.root.children[PRIMARY_OUTLET]!.segments[0].parameters,
            {'7': 'a', '32': 'b', '032': 'c', '1e3': 'd'});
        expectSegment(tree.root.children['32'], 'two');
        expect(url.serialize(tree), '/one;7=a;32=b;032=c;1e3=d(32:two)');
      });

      test('should preserve names that match the internal sentinel', () {
        final tree = url.parse('/one;1073741824=keep;32=other(1073741824:two//32:three)');
        expect(tree.root.children[PRIMARY_OUTLET]!.segments[0].parameters, {'1073741824': 'keep', '32': 'other'});
        expectSegment(tree.root.children['1073741824'], 'two');
        expectSegment(tree.root.children['32'], 'three');
        // Angular serializes `/one;32=other;1073741824=keep(32:three//1073741824:two)`
        // because JS objects order integer-like keys first; Dart maps keep
        // the insertion order, so the URL round-trips unchanged.
        expect(url.serialize(tree), '/one;1073741824=keep;32=other(1073741824:two//32:three)');
      });
    });

    group('colon in non-root primary segment with sibling named outlet', () {
      test('should preserve encoded colon on round-trip when a primary child segment has a sibling named outlet', () {
        final initialTree = url.parse('/x/(admin%3Ay//aux:z)');
        final parentGroup = initialTree.root.children[PRIMARY_OUTLET]!;

        expect(parentGroup.segments.map((s) => s.path), ['x']);
        expect(parentGroup.children[PRIMARY_OUTLET], isNotNull);
        expect(parentGroup.children[PRIMARY_OUTLET]!.segments.map((s) => s.path), ['admin:y']);
        expect(parentGroup.children['admin'], isNull);
        expect(parentGroup.children['aux']!.segments.map((s) => s.path), ['z']);

        final serialized = url.serialize(initialTree);
        expect(serialized, '/x/(admin%3Ay//aux:z)');

        final reparsedParentGroup = url.parse(serialized).root.children[PRIMARY_OUTLET]!;
        expect(reparsedParentGroup.children[PRIMARY_OUTLET], isNotNull);
        expect(reparsedParentGroup.children[PRIMARY_OUTLET]!.segments.map((s) => s.path), ['admin:y']);
        expect(reparsedParentGroup.children['admin'], isNull);
        expect(reparsedParentGroup.children['aux']!.segments.map((s) => s.path), ['z']);
      });

      test('should not encode colons in unambiguous path segments, matrix params, or named outlets', () {
        final simpleTree = url.parse('/users/id:123/time:12:30');
        expect(url.serialize(simpleTree), '/users/id:123/time:12:30');

        final matrixTree = url.parse('/search;filter:key=type:book');
        expect(url.serialize(matrixTree), '/search;filter:key=type:book');
        expect(matrixTree.root.children[PRIMARY_OUTLET]!.segments[0].parameters, {'filter:key': 'type:book'});

        final rootWithAuxTree = url.parse('/admin:y(aux:z:1)');
        expect(url.serialize(rootWithAuxTree), '/admin:y(aux:z:1)');
        expect(rootWithAuxTree.root.children[PRIMARY_OUTLET]!.segments.map((s) => s.path), ['admin:y']);
        expect(rootWithAuxTree.root.children['aux']!.segments.map((s) => s.path), ['z:1']);

        final scopedTree = url.parse('/x:0/(first/admin:y;k=v:2//aux:z:3)');
        expect(url.serialize(scopedTree), '/x:0/(first/admin:y;k=v:2//aux:z:3)');
        final scopedParent = scopedTree.root.children[PRIMARY_OUTLET]!;
        expect(scopedParent.children[PRIMARY_OUTLET]!.segments.map((s) => s.path), ['first', 'admin:y']);
        expect(scopedParent.children[PRIMARY_OUTLET]!.segments[1].parameters, {'k': 'v:2'});
        expect(scopedParent.children['aux']!.segments.map((s) => s.path), ['z:3']);
      });
    });

    group('UrlTree', () {
      test('throws when the root has segments', () {
        expect(() => UrlTree(UrlSegmentGroup([UrlSegment('a', {})], {})), throwsA(isA<Error>()));
      });

      test('toString uses the default serializer', () {
        expect(url.parse('/a/b(left:c)?q=1#f').toString(), '/a/b(left:c)?q=1#f');
      });
    });
  });
}
