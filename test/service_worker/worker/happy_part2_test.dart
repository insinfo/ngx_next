// Port of angular/packages/service-worker/worker/test/happy_spec.ts, part 2:
// the `Driver` specs from `describe('cache naming')` to the end of the file.
// (The fixtures and helpers are in happy_fixtures.dart.)
import 'dart:convert';

import 'package:ngx_next/src/service_worker/config/generator.dart' show processNavigationUrls;
import 'package:ngx_next/src/service_worker/worker/db_cache.dart';
import 'package:ngx_next/src/service_worker/worker/debug.dart' show DebugMessage;
import 'package:ngx_next/src/service_worker/worker/driver.dart';
import 'package:ngx_next/src/service_worker/worker/error.dart';
import 'package:ngx_next/src/service_worker/worker/manifest.dart';
import 'package:ngx_next/src/service_worker/worker/scope.dart';
import 'package:ngx_next/src/service_worker/worker/testing/cache.dart';
import 'package:ngx_next/src/service_worker/worker/testing/fetch.dart';
import 'package:ngx_next/src/service_worker/worker/testing/mock.dart';
import 'package:ngx_next/src/service_worker/worker/testing/scope.dart';
import 'package:test/test.dart';

import 'happy_fixtures.dart';

/// Makes [MockCache.put] throw `new Error(message)` (Angular's
/// `spyOn(MockCache.prototype, 'put').and.throwError(message)`).
void _makeCachePutThrow(String message) {
  MockCache.spy = (method, request, options) {
    if (method == 'put') throw SwError(message);
  };
}

/// Whether the debugger logged [error] (compared like Jasmine compares
/// `Error`s: by message) with [context] (Angular's
/// `expect(driver.debugger.log).toHaveBeenCalledWith(error, context)`).
Matcher _loggedError(String message, String context) => contains(predicate<DebugMessage>(
      (entry) {
        final error = entry.error;
        return error is SwError && error.message == message && entry.context == context;
      },
      'a debug log entry for Error("$message") with context "$context"',
    ));

void main() {
  group('Driver', () {
    late SwTestHarness scope;
    late Driver driver;

    setUp(() {
      resetServers();

      scope = SwTestHarnessBuilder().withServerState(server).build();
      driver = Driver(scope, scope, CacheDatabase(scope));
    });

    tearDown(() {
      MockCache.spy = null;
    });

    group('cache naming', () {
      late int uid;

      // Helpers
      List<String> cacheKeysFor(String baseHref, String manifestHash) => [
            'ngsw:$baseHref:db:control',
            'ngsw:$baseHref:$manifestHash:assets:eager:cache',
            'ngsw:$baseHref:db:$manifestHash:assets:eager:meta',
            'ngsw:$baseHref:$manifestHash:assets:lazy:cache',
            'ngsw:$baseHref:db:$manifestHash:assets:lazy:meta',
            'ngsw:$baseHref:42:data:api:cache',
            'ngsw:$baseHref:db:42:data:api:lru',
            'ngsw:$baseHref:db:42:data:api:age',
          ];

      Manifest createManifestWithBaseHref(String baseHref, MockFileSystem distDir) => Manifest({
            'configVersion': 1,
            'timestamp': 1234567890123,
            'index': '${baseHref}foo.txt',
            'assetGroups': [
              {
                'name': 'eager',
                'installMode': 'prefetch',
                'updateMode': 'prefetch',
                'urls': ['${baseHref}foo.txt', '${baseHref}bar.txt'],
                'patterns': <String>[],
                'cacheQueryOptions': {'ignoreVary': true},
              },
              {
                'name': 'lazy',
                'installMode': 'lazy',
                'updateMode': 'lazy',
                'urls': ['${baseHref}baz.txt', '${baseHref}qux.txt'],
                'patterns': <String>[],
                'cacheQueryOptions': {'ignoreVary': true},
              },
            ],
            'dataGroups': [
              {
                'name': 'api',
                'version': 42,
                'maxAge': 3600000,
                'maxSize': 100,
                'strategy': 'freshness',
                'patterns': ['/api/.*'],
                'cacheQueryOptions': {'ignoreVary': true},
              },
            ],
            'navigationUrls': processNavigationUrls(baseHref),
            'navigationRequestStrategy': 'performance',
            'hashTable': tmpHashTableForFs(distDir, baseHref: baseHref),
          });

      Future<Object?> getClientAssignments(SwTestHarness sw, String baseHref) async {
        final cache = await sw.mockCaches.open('ngsw:$baseHref:db:control');
        final dehydrated = cache.dehydrate();
        return jsonDecode((dehydrated['/assignments']! as Map)['body']! as String);
      }

      Future<(SwTestHarness, String)> initializeSwFor(String baseHref, [String initialCacheState = '{}']) async {
        final newDistDir = dist.extend().addFile('/foo.txt', 'this is foo v${++uid}').build();
        final newManifest = createManifestWithBaseHref(baseHref, newDistDir);
        final newManifestHash = hashManifest(newManifest);

        final serverState = MockServerStateBuilder()
            .withRootDirectory(baseHref)
            .withStaticFiles(newDistDir)
            .withManifest(newManifest)
            .build();

        final newScope = SwTestHarnessBuilder('http://localhost$baseHref')
            .withCacheState(initialCacheState)
            .withServerState(serverState)
            .build();
        final newDriver = Driver(newScope, newScope, CacheDatabase(newScope));

        await makeRequest(newScope, newManifest.index, baseHref.replaceAll('/', '_'));
        await newDriver.initialized;

        return (newScope, newManifestHash);
      }

      setUp(() {
        uid = 0;
      });

      test('includes the SW scope in all cache names', () async {
        // SW with scope `/`.
        final (rootScope, rootManifestHash) = await initializeSwFor('/');
        final cacheNames = await rootScope.caches.original.keys();

        expect(cacheNames, cacheKeysFor('/', rootManifestHash));
        expect(cacheNames.every((name) => name.contains('/')), isTrue);

        // SW with scope `/foo/`.
        final (fooScope, fooManifestHash) = await initializeSwFor('/foo/');
        final fooCacheNames = await fooScope.caches.original.keys();

        expect(fooCacheNames, cacheKeysFor('/foo/', fooManifestHash));
        expect(fooCacheNames.every((name) => name.contains('/foo/')), isTrue);
      });

      test('does not affect caches from other scopes', () async {
        // Create SW with scope `/foo/`.
        final (fooScope, fooManifestHash) = await initializeSwFor('/foo/');
        final fooAssignments = await getClientAssignments(fooScope, '/foo/');

        expect(fooAssignments, {'_foo_': fooManifestHash});

        // Add new SW with different scope.
        final (barScope, barManifestHash) = await initializeSwFor('/bar/', fooScope.mockCaches.dehydrate());
        final barCacheNames = await barScope.caches.original.keys();
        final barAssignments = await getClientAssignments(barScope, '/bar/');

        expect(barAssignments, {'_bar_': barManifestHash});
        expect(barCacheNames, [
          ...cacheKeysFor('/foo/', fooManifestHash),
          ...cacheKeysFor('/bar/', barManifestHash),
        ]);

        // The caches for `/foo/` should be intact.
        final fooAssignments2 = await getClientAssignments(barScope, '/foo/');
        expect(fooAssignments2, {'_foo_': fooManifestHash});
      });

      test('updates existing caches for same scope', () async {
        // Create SW with scope `/foo/`.
        final (fooScope, fooManifestHash) = await initializeSwFor('/foo/');
        await makeRequest(fooScope, '/foo/foo.txt', '_bar_');
        final fooAssignments = await getClientAssignments(fooScope, '/foo/');

        expect(fooAssignments, {
          '_foo_': fooManifestHash,
          '_bar_': fooManifestHash,
        });

        expect(await makeRequest(fooScope, '/foo/baz.txt', '_foo_'), 'this is baz');
        expect(await makeRequest(fooScope, '/foo/baz.txt', '_bar_'), 'this is baz');

        // Add new SW with same scope.
        final (fooScope2, fooManifestHash2) = await initializeSwFor('/foo/', fooScope.mockCaches.dehydrate());

        // Update client `_foo_` but not client `_bar_`.
        await fooScope2.handleMessage({'action': 'CHECK_FOR_UPDATES'}, '_foo_');
        await fooScope2.handleMessage({'action': 'ACTIVATE_UPDATE'}, '_foo_');
        final fooAssignments2 = await getClientAssignments(fooScope2, '/foo/');

        expect(fooAssignments2, {
          '_foo_': fooManifestHash2,
          '_bar_': fooManifestHash,
        });

        // Everything should still work as expected.
        expect(await makeRequest(fooScope2, '/foo/foo.txt', '_foo_'), 'this is foo v2');
        expect(await makeRequest(fooScope2, '/foo/foo.txt', '_bar_'), 'this is foo v1');

        expect(await makeRequest(fooScope2, '/foo/baz.txt', '_foo_'), 'this is baz');
        expect(await makeRequest(fooScope2, '/foo/baz.txt', '_bar_'), 'this is baz');
      });
    });

    group('request metadata', () {
      test('passes headers through to the server', () async {
        // Request a lazy-cached asset (so that it is fetched from the network) and provide headers.
        const reqInit = SwRequestInit(headers: {'SomeHeader': 'SomeValue'});
        expect(await makeRequest(scope, '/baz.txt', 'default', reqInit), 'this is baz');

        // Verify that the headers were passed through to the network.
        final [bazReq] = server.getRequestsFor('/baz.txt');
        expect(bazReq.headers.get('SomeHeader'), 'SomeValue');
      });

      test('does not pass non-allowed metadata through to the server', () async {
        // Request a lazy-cached asset (so that it is fetched from the network) and provide some
        // metadata.
        // (Angular also passes `unknownOption: 'UNKNOWN'`; `SwRequestInit` has no such option, so
        // it cannot reach the server request, whose type has no such property either: Angular's
        // `expect(bazReq.unknownOption).toBeUndefined()` holds statically.)
        const reqInit = SwRequestInit(credentials: 'include', mode: 'same-origin');
        expect(await makeRequest(scope, '/baz.txt', 'default', reqInit), 'this is baz');

        // Verify that the metadata were not passed through to the network.
        final [bazReq] = server.getRequestsFor('/baz.txt');
        expect(bazReq.credentials, 'same-origin'); // The default value.
        expect(bazReq.mode, 'cors'); // The default value.
      });

      test("passes 'credentials: omit' through to the server", () async {
        // Request a lazy-cached asset (so that it is fetched from the network) and provide an
        // explicit anonymous credentials mode.
        const reqInit = SwRequestInit(credentials: 'omit');
        expect(await makeRequest(scope, '/baz.txt', 'default', reqInit), 'this is baz');

        // Verify that the explicit `'omit'` value was preserved (instead of being replaced by the
        // default `'same-origin'`).
        final [bazReq] = server.getRequestsFor('/baz.txt');
        expect(bazReq.credentials, 'omit');
      });

      test("passes 'referrer' through to the server", () async {
        const reqInit = SwRequestInit(referrer: 'http://localhost/profile?token=secret');
        expect(await makeRequest(scope, '/baz.txt', 'default', reqInit), 'this is baz');

        final [bazReq] = server.getRequestsFor('/baz.txt');
        expect(bazReq.referrer, 'http://localhost/profile?token=secret');
      });

      test('passes \'referrer: ""\' through to the server', () async {
        const reqInit = SwRequestInit(referrer: '');
        expect(await makeRequest(scope, '/baz.txt', 'default', reqInit), 'this is baz');

        final [bazReq] = server.getRequestsFor('/baz.txt');
        expect(bazReq.referrer, '');
      });

      test("passes 'referrerPolicy' through to the server", () async {
        const reqInit = SwRequestInit(referrerPolicy: 'no-referrer');
        expect(await makeRequest(scope, '/baz.txt', 'default', reqInit), 'this is baz');

        final [bazReq] = server.getRequestsFor('/baz.txt');
        expect(bazReq.referrerPolicy, 'no-referrer');
      });

      test("passes 'cache' through to the server", () async {
        // Request a lazy-cached asset (so that it is fetched from the network) and provide an
        // explicit HTTP cache mode.
        const reqInit = SwRequestInit(cache: 'no-store');
        expect(await makeRequest(scope, '/baz.txt', 'default', reqInit), 'this is baz');

        // Verify that the explicit `cache` value was preserved (instead of being replaced by the
        // default `'default'`).
        final [bazReq] = server.getRequestsFor('/baz.txt');
        expect(bazReq.cache, 'no-store');
      });

      group('for redirect requests', () {
        test('passes headers through to the server', () async {
          // Request a redirected, lazy-cached asset (so that it is fetched from the network) and
          // provide headers.
          const reqInit = SwRequestInit(headers: {
            'Authorization': 'Bearer secret',
            'SomeHeader': 'SomeValue',
          });
          expect(await makeRequest(scope, '/lazy/redirected.txt', 'default', reqInit), 'this was a redirect too');

          // Verify that the headers were passed through to the network.
          final [redirectReq] = server.getRequestsFor('/lazy/redirect-target.txt');
          expect(redirectReq.headers.get('Authorization'), 'Bearer secret');
          expect(redirectReq.headers.get('SomeHeader'), 'SomeValue');
        });

        test('does not pass sensitive headers through to a different origin', () async {
          const reqInit = SwRequestInit(headers: {
            'Authorization': 'Bearer secret',
            'Cookie': 'session=secret',
            'Proxy-Authorization': 'Basic secret',
            'SomeHeader': 'SomeValue',
          });
          expect(
            await makeRequest(scope, '/lazy/cross-origin-redirected.txt', 'default', reqInit),
            'this was a redirect too',
          );

          final [redirectReq] = server.getRequestsFor('https://example.com/lazy/redirect-target.txt');
          expect(redirectReq.headers.get('Authorization'), isNull);
          expect(redirectReq.headers.get('Cookie'), isNull);
          expect(redirectReq.headers.get('Proxy-Authorization'), isNull);
          expect(redirectReq.headers.get('SomeHeader'), 'SomeValue');
        });

        test('does not pass non-allowed metadata through to the server', () async {
          // Request a redirected, lazy-cached asset (so that it is fetched from the network) and
          // provide some metadata.
          // (See the non-redirect test above about Angular's `unknownOption`.)
          const reqInit = SwRequestInit(credentials: 'include', mode: 'same-origin');
          expect(await makeRequest(scope, '/lazy/redirected.txt', 'default', reqInit), 'this was a redirect too');

          // Verify that the metadata were not passed through to the network.
          final [redirectReq] = server.getRequestsFor('/lazy/redirect-target.txt');
          expect(redirectReq.credentials, 'same-origin'); // The default value.
          expect(redirectReq.mode, 'cors'); // The default value.
        });

        test('does not follow redirects when redirect policy is error', () async {
          await expectLater(
            makeRequest(scope, '/lazy/redirected.txt', 'default', const SwRequestInit(redirect: 'error')),
            throwsA(anything),
          );
        });

        test("passes 'credentials: omit' through to the server", () async {
          // Request a redirected, lazy-cached asset (so that it is fetched from the network) and
          // provide an explicit anonymous credentials mode.
          const reqInit = SwRequestInit(credentials: 'omit');
          expect(await makeRequest(scope, '/lazy/redirected.txt', 'default', reqInit), 'this was a redirect too');

          // Verify that the explicit `'omit'` value was preserved across the redirect
          // reconstruction (instead of being replaced by the default `'same-origin'`).
          final [redirectReq] = server.getRequestsFor('/lazy/redirect-target.txt');
          expect(redirectReq.credentials, 'omit');
        });

        test("passes 'referrer' through to the server", () async {
          const reqInit = SwRequestInit(referrer: 'http://localhost/profile?token=secret');
          expect(await makeRequest(scope, '/lazy/redirected.txt', 'default', reqInit), 'this was a redirect too');

          final [redirectReq] = server.getRequestsFor('/lazy/redirect-target.txt');
          expect(redirectReq.referrer, 'http://localhost/profile?token=secret');
        });

        test('passes \'referrer: ""\' through to the server', () async {
          const reqInit = SwRequestInit(referrer: '');
          expect(await makeRequest(scope, '/lazy/redirected.txt', 'default', reqInit), 'this was a redirect too');

          final [redirectReq] = server.getRequestsFor('/lazy/redirect-target.txt');
          expect(redirectReq.referrer, '');
        });

        test("passes 'referrerPolicy' through to the server", () async {
          const reqInit = SwRequestInit(referrerPolicy: 'no-referrer');
          expect(await makeRequest(scope, '/lazy/redirected.txt', 'default', reqInit), 'this was a redirect too');

          final [redirectReq] = server.getRequestsFor('/lazy/redirect-target.txt');
          expect(redirectReq.referrerPolicy, 'no-referrer');
        });

        test("passes 'cache' through to the server", () async {
          // Request a redirected, lazy-cached asset (so that it is fetched from the network) and
          // provide an explicit HTTP cache mode.
          const reqInit = SwRequestInit(cache: 'no-store');
          expect(await makeRequest(scope, '/lazy/redirected.txt', 'default', reqInit), 'this was a redirect too');

          // Verify that the explicit `cache` value was preserved across the redirect
          // reconstruction (instead of being replaced by the default `'default'`).
          final [redirectReq] = server.getRequestsFor('/lazy/redirect-target.txt');
          expect(redirectReq.cache, 'no-store');
        });
      });
    });

    group('unhashed requests', () {
      setUp(() async {
        expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
        await driver.initialized;
        server.clearRequests();
      });

      test('are cached appropriately', () async {
        expect(await makeRequest(scope, '/unhashed/a.txt'), 'this is unhashed');
        server.assertSawRequestFor('/unhashed/a.txt');
        expect(await makeRequest(scope, '/unhashed/a.txt'), 'this is unhashed');
        server.assertNoOtherRequests();
      });

      test("don't error when 'Cache-Control' is 'no-cache'", () async {
        expect(await makeRequest(scope, '/unhashed/b.txt'), 'this is unhashed b');
        server.assertSawRequestFor('/unhashed/b.txt');
        expect(await makeRequest(scope, '/unhashed/b.txt'), 'this is unhashed b');
        server.assertNoOtherRequests();
      });

      test('avoid opaque responses', () async {
        expect(
          await makeRequest(scope, '/unhashed/a.txt', 'default', const SwRequestInit(credentials: 'include')),
          'this is unhashed',
        );
        server.assertSawRequestFor('/unhashed/a.txt');
        expect(await makeRequest(scope, '/unhashed/a.txt'), 'this is unhashed');
        server.assertNoOtherRequests();
      });

      test('expire according to Cache-Control headers', () async {
        expect(await makeRequest(scope, '/unhashed/a.txt'), 'this is unhashed');
        server.clearRequests();

        // Update the resource on the server.
        scope.updateServerState(serverUpdate);

        // Move ahead by 15 seconds.
        scope.advance(15000);

        expect(await makeRequest(scope, '/unhashed/a.txt'), 'this is unhashed');
        serverUpdate.assertNoOtherRequests();

        // Another 6 seconds.
        scope.advance(6000);
        await driver.idle.empty;
        await Future<void>.delayed(Duration.zero); // Wait for async operations to complete.
        serverUpdate.assertSawRequestFor('/unhashed/a.txt');

        // Now the new version of the resource should be served.
        expect(await makeRequest(scope, '/unhashed/a.txt'), 'this is unhashed v2');
        server.assertNoOtherRequests();
      });

      test('survive serialization', () async {
        expect(await makeRequest(scope, '/unhashed/a.txt'), 'this is unhashed');
        server.clearRequests();

        final state = scope.mockCaches.dehydrate();
        scope = SwTestHarnessBuilder().withCacheState(state).withServerState(server).build();
        driver = Driver(scope, scope, CacheDatabase(scope));
        expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
        await driver.initialized;
        server.assertNoRequestFor('/unhashed/a.txt');
        server.clearRequests();

        expect(await makeRequest(scope, '/unhashed/a.txt'), 'this is unhashed');
        server.assertNoOtherRequests();

        // Advance the clock by 6 seconds, triggering the idle tasks. If an idle task
        // was scheduled from the request above, it means that the metadata was not
        // properly saved.
        scope.advance(6000);
        await driver.idle.empty;
        server.assertNoRequestFor('/unhashed/a.txt');
      });

      test('get carried over during updates', () async {
        expect(await makeRequest(scope, '/unhashed/a.txt'), 'this is unhashed');
        server.clearRequests();

        scope = SwTestHarnessBuilder()
            .withCacheState(scope.mockCaches.dehydrate())
            .withServerState(serverUpdate)
            .build();
        driver = Driver(scope, scope, CacheDatabase(scope));
        expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
        await driver.initialized;

        scope.advance(15000);
        await driver.idle.empty;
        serverUpdate.assertNoRequestFor('/unhashed/a.txt');
        serverUpdate.clearRequests();

        expect(await makeRequest(scope, '/unhashed/a.txt'), 'this is unhashed');
        serverUpdate.assertNoOtherRequests();

        scope.advance(15000);
        await driver.idle.empty;
        serverUpdate.assertSawRequestFor('/unhashed/a.txt');

        expect(await makeRequest(scope, '/unhashed/a.txt'), 'this is unhashed v2');
        serverUpdate.assertNoOtherRequests();
      });
    });

    group('routing', () {
      Future<String?> navRequest(String url, [SwRequestInit init = const SwRequestInit()]) =>
          makeNavigationRequest(scope, url, 'default', init);

      setUp(() async {
        expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
        await driver.initialized;
        server.clearRequests();
      });

      test('redirects to index on a route-like request', () async {
        expect(await navRequest('/baz'), 'this is foo');
        server.assertNoOtherRequests();
      });

      test('redirects to index on a request to the scope URL', () async {
        expect(await navRequest('http://localhost/'), 'this is foo');
        server.assertNoOtherRequests();
      });

      test('does not redirect to index on a non-GET request', () async {
        expect(await navRequest('/baz', const SwRequestInit(method: 'POST')), isNull);
        server.assertSawRequestFor('/baz');

        expect(await navRequest('/qux', const SwRequestInit(method: 'PUT')), isNull);
        server.assertSawRequestFor('/qux');
      });

      test('does not redirect to index on a non-navigation request', () async {
        // Angular passes `{mode: undefined}`, which overrides `mode: 'navigate'` and leaves the
        // `MockRequest` default mode, `'cors'` (`makeNavigationRequest` treats a null mode as
        // "use the default `'navigate'`", so the resulting mode is passed explicitly).
        expect(await navRequest('/baz', const SwRequestInit(mode: 'cors')), isNull);
        server.assertSawRequestFor('/baz');
      });

      test('does not redirect to index on a request that does not accept HTML', () async {
        expect(await navRequest('/baz', const SwRequestInit(headers: <String, String>{})), isNull);
        server.assertSawRequestFor('/baz');

        expect(await navRequest('/qux', const SwRequestInit(headers: {'Accept': 'text/plain'})), isNull);
        server.assertSawRequestFor('/qux');
      });

      test('does not redirect to index on a request with an extension', () async {
        expect(await navRequest('/baz.html'), isNull);
        server.assertSawRequestFor('/baz.html');

        // Only considers the last path segment when checking for a file extension.
        expect(await navRequest('/baz.html/qux'), 'this is foo');
        server.assertNoOtherRequests();
      });

      test('does not redirect to index if the URL contains `__`', () async {
        expect(await navRequest('/baz/x__x'), isNull);
        server.assertSawRequestFor('/baz/x__x');

        expect(await navRequest('/baz/x__x/qux'), isNull);
        server.assertSawRequestFor('/baz/x__x/qux');

        expect(await navRequest('/baz/__'), isNull);
        server.assertSawRequestFor('/baz/__');

        expect(await navRequest('/baz/__/qux'), isNull);
        server.assertSawRequestFor('/baz/__/qux');
      });

      group('(with custom `navigationUrls`)', () {
        setUp(() async {
          scope.updateServerState(serverUpdate);
          await driver.checkForUpdate();
          serverUpdate.clearRequests();
        });

        test('redirects to index on a request that matches any positive pattern', () async {
          expect(await navRequest('/foo/file0'), isNull);
          serverUpdate.assertSawRequestFor('/foo/file0');

          expect(await navRequest('/foo/file1'), 'this is foo v2');
          serverUpdate.assertNoOtherRequests();

          expect(await navRequest('/bar/file2'), 'this is foo v2');
          serverUpdate.assertNoOtherRequests();
        });

        test('does not redirect to index on a request that matches any negative pattern', () async {
          expect(await navRequest('/ignored/file1'), 'this is not handled by the SW');
          serverUpdate.assertSawRequestFor('/ignored/file1');

          expect(await navRequest('/ignored/dir/file2'), 'this is not handled by the SW either');
          serverUpdate.assertSawRequestFor('/ignored/dir/file2');

          expect(await navRequest('/ignored/directory/file2'), 'this is foo v2');
          serverUpdate.assertNoOtherRequests();
        });

        test('strips URL query before checking `navigationUrls`', () async {
          expect(await navRequest('/foo/file1?query=/a/b'), 'this is foo v2');
          serverUpdate.assertNoOtherRequests();

          expect(await navRequest('/ignored/file1?query=/a/b'), 'this is not handled by the SW');
          serverUpdate.assertSawRequestFor('/ignored/file1');

          expect(await navRequest('/ignored/dir/file2?query=/a/b'), 'this is not handled by the SW either');
          serverUpdate.assertSawRequestFor('/ignored/dir/file2');
        });

        test('strips registration scope before checking `navigationUrls`', () async {
          expect(await navRequest('http://localhost/ignored/file1'), 'this is not handled by the SW');
          serverUpdate.assertSawRequestFor('/ignored/file1');
        });
      });
    });

    group('with relative base href', () {
      Manifest createManifestWithRelativeBaseHref(MockFileSystem distDir) => Manifest({
            'configVersion': 1,
            'timestamp': 1234567890123,
            'index': './index.html',
            'assetGroups': [
              {
                'name': 'eager',
                'installMode': 'prefetch',
                'updateMode': 'prefetch',
                'urls': ['./index.html', './main.js', './styles.css'],
                'patterns': ['/unhashed/.*'],
                'cacheQueryOptions': {'ignoreVary': true},
              },
              {
                'name': 'lazy',
                'installMode': 'lazy',
                'updateMode': 'prefetch',
                'urls': [
                  './changed/chunk-1.js',
                  './changed/chunk-2.js',
                  './unchanged/chunk-3.js',
                  './unchanged/chunk-4.js',
                ],
                'patterns': ['/lazy/unhashed/.*'],
                'cacheQueryOptions': {'ignoreVary': true},
              },
            ],
            'navigationUrls': processNavigationUrls('./'),
            'navigationRequestStrategy': 'performance',
            'hashTable': tmpHashTableForFs(distDir, baseHref: './'),
          });

      MockServerState createServerWithBaseHref(MockFileSystem distDir) => MockServerStateBuilder()
          .withRootDirectory('/base/href')
          .withStaticFiles(distDir)
          .withManifest(createManifestWithRelativeBaseHref(distDir))
          .build();

      final initialDistDir = MockFileSystemBuilder()
          .addFile('/index.html', 'This is index.html')
          .addFile('/main.js', 'This is main.js')
          .addFile('/styles.css', 'This is styles.css')
          .addFile('/changed/chunk-1.js', 'This is chunk-1.js')
          .addFile('/changed/chunk-2.js', 'This is chunk-2.js')
          .addFile('/unchanged/chunk-3.js', 'This is chunk-3.js')
          .addFile('/unchanged/chunk-4.js', 'This is chunk-4.js')
          .build();

      final serverWithBaseHref = createServerWithBaseHref(initialDistDir);

      setUp(() {
        serverWithBaseHref.reset();

        scope = SwTestHarnessBuilder('http://localhost/base/href/').withServerState(serverWithBaseHref).build();
        driver = Driver(scope, scope, CacheDatabase(scope));
      });

      test('initializes prefetched content correctly, after a request kicks it off', () async {
        expect(await makeRequest(scope, '/base/href/index.html'), 'This is index.html');
        await driver.initialized;
        serverWithBaseHref.assertSawRequestFor('/base/href/ngsw.json');
        serverWithBaseHref.assertSawRequestFor('/base/href/index.html');
        serverWithBaseHref.assertSawRequestFor('/base/href/main.js');
        serverWithBaseHref.assertSawRequestFor('/base/href/styles.css');
        serverWithBaseHref.assertNoOtherRequests();

        expect(await makeRequest(scope, '/base/href/main.js'), 'This is main.js');
        expect(await makeRequest(scope, '/base/href/styles.css'), 'This is styles.css');
        serverWithBaseHref.assertNoOtherRequests();
      });

      test('prefetches updates to lazy cache when set', () async {
        // Helper
        Future<String?> request(String url) => makeRequest(scope, url);

        expect(await request('/base/href/index.html'), 'This is index.html');
        await driver.initialized;

        // Fetch some files from the `lazy` asset group.
        expect(await request('/base/href/changed/chunk-1.js'), 'This is chunk-1.js');
        expect(await request('/base/href/unchanged/chunk-3.js'), 'This is chunk-3.js');

        // Install update.
        final updatedDistDir = initialDistDir
            .extend()
            .addFile('/changed/chunk-1.js', 'This is chunk-1.js v2')
            .addFile('/changed/chunk-2.js', 'This is chunk-2.js v2')
            .build();
        final updatedServer = createServerWithBaseHref(updatedDistDir);

        scope.updateServerState(updatedServer);
        expect(await driver.checkForUpdate(), isTrue);

        // Previously requested and changed: Fetch from network.
        updatedServer.assertSawRequestFor('/base/href/changed/chunk-1.js');
        // Never requested and changed: Don't fetch.
        updatedServer.assertNoRequestFor('/base/href/changed/chunk-2.js');
        // Previously requested and unchanged: Fetch from cache.
        updatedServer.assertNoRequestFor('/base/href/unchanged/chunk-3.js');
        // Never requested and unchanged: Don't fetch.
        updatedServer.assertNoRequestFor('/base/href/unchanged/chunk-4.js');

        updatedServer.clearRequests();

        // Update client.
        await driver.updateClient((await scope.clients.get('default'))!);

        // Already cached.
        expect(await request('/base/href/changed/chunk-1.js'), 'This is chunk-1.js v2');
        updatedServer.assertNoOtherRequests();

        // Not cached: Fetch from network.
        expect(await request('/base/href/changed/chunk-2.js'), 'This is chunk-2.js v2');
        updatedServer.assertSawRequestFor('/base/href/changed/chunk-2.js');

        // Already cached (copied from old cache).
        expect(await request('/base/href/unchanged/chunk-3.js'), 'This is chunk-3.js');
        updatedServer.assertNoOtherRequests();

        // Not cached: Fetch from network.
        expect(await request('/base/href/unchanged/chunk-4.js'), 'This is chunk-4.js');
        updatedServer.assertSawRequestFor('/base/href/unchanged/chunk-4.js');

        updatedServer.assertNoOtherRequests();
      });

      group('routing', () {
        setUp(() async {
          expect(await makeRequest(scope, '/base/href/index.html'), 'This is index.html');
          await driver.initialized;
          serverWithBaseHref.clearRequests();
        });

        test('redirects to index on a route-like request', () async {
          expect(await makeNavigationRequest(scope, '/base/href/baz'), 'This is index.html');
          serverWithBaseHref.assertNoOtherRequests();
        });

        test('redirects to index on a request to the scope URL', () async {
          expect(await makeNavigationRequest(scope, 'http://localhost/base/href/'), 'This is index.html');
          serverWithBaseHref.assertNoOtherRequests();
        });
      });
    });

    group('bugs', () {
      test('does not crash with bad index hash', () async {
        scope = SwTestHarnessBuilder().withServerState(brokenServer).build();
        scope.registration.scope = 'http://site.com';
        driver = Driver(scope, scope, CacheDatabase(scope));

        expect(await makeRequest(scope, '/foo.txt'), 'this is foo (broken)');
      });

      test('enters degraded mode when update has a bad index', () async {
        expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
        await driver.initialized;
        server.clearRequests();

        scope = SwTestHarnessBuilder()
            .withCacheState(scope.mockCaches.dehydrate())
            .withServerState(brokenServer)
            .build();
        driver = Driver(scope, scope, CacheDatabase(scope));
        await driver.checkForUpdate();

        scope.advance(12000);
        await driver.idle.empty;

        expect(driver.state, DriverReadyState.existingClientsOnly);
      });

      test('enters degraded mode when failing to write to cache', () async {
        // Initialize the SW.
        await makeRequest(scope, '/foo.txt');
        await driver.initialized;
        expect(driver.state, DriverReadyState.normal);

        server.clearRequests();

        // Operate normally.
        expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
        server.assertNoOtherRequests();

        // Clear the caches and make them unwritable.
        await clearAllCaches(scope.caches);
        _makeCachePutThrow("Can't touch this");

        // Enter degraded mode and serve from network.
        expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
        expect(driver.state, DriverReadyState.existingClientsOnly);
        server.assertSawRequestFor('/foo.txt');
      });

      test('keeps serving api requests with freshness strategy when failing to write to cache', () async {
        // Initialize the SW.
        expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
        await driver.initialized;
        server.clearRequests();

        // Make the caches unwritable.
        _makeCachePutThrow("Can't touch this");

        expect(await makeRequest(scope, '/api/foo'), 'this is api foo');
        expect(driver.state, DriverReadyState.normal);
        // Since we are swallowing an error here, make sure it is at least properly logged
        expect(
          driver.debugger.messages,
          _loggedError("Can't touch this", 'DataGroup(api@42).safeCacheResponse(/api/foo, status: 200)'),
        );
        server.assertSawRequestFor('/api/foo');
      });

      test('keeps serving api requests with performance strategy when failing to write to cache', () async {
        // Initialize the SW.
        expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
        await driver.initialized;
        server.clearRequests();

        // Make the caches unwritable.
        _makeCachePutThrow("Can't touch this");

        expect(await makeRequest(scope, '/api-static/bar'), 'this is static api bar');
        expect(driver.state, DriverReadyState.normal);
        // Since we are swallowing an error here, make sure it is at least properly logged
        expect(
          driver.debugger.messages,
          _loggedError("Can't touch this", 'DataGroup(api-static@43).safeCacheResponse(/api-static/bar, status: 200)'),
        );
        server.assertSawRequestFor('/api-static/bar');
      });

      test('keeps serving mutating api requests when failing to write to cache', () async {
        // sw can invalidate LRU cache entry and try to write to cache storage on mutating request
        // Initialize the SW.
        expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
        await driver.initialized;
        server.clearRequests();

        // Make the caches unwritable.
        _makeCachePutThrow("Can't touch this");
        expect(await makeRequest(scope, '/api/foo', 'default', const SwRequestInit(method: 'post')), 'this is api foo');
        expect(driver.state, DriverReadyState.normal);
        // Since we are swallowing an error here, make sure it is at least properly logged
        expect(driver.debugger.messages, _loggedError("Can't touch this", 'DataGroup(api@42).syncLru()'));
        server.assertSawRequestFor('/api/foo');
      });

      test('enters degraded mode when something goes wrong with the latest version', () async {
        await driver.initialized;

        // Two clients on initial version.
        expect(await makeRequest(scope, '/foo.txt', 'client1'), 'this is foo');
        expect(await makeRequest(scope, '/foo.txt', 'client2'), 'this is foo');

        // Install a broken version (`bar.txt` has invalid hash).
        scope.updateServerState(brokenLazyServer);
        await driver.checkForUpdate();

        // Update `client1` but not `client2`.
        await makeNavigationRequest(scope, '/', 'client1');
        server.clearRequests();
        brokenLazyServer.clearRequests();

        expect(await makeRequest(scope, '/foo.txt', 'client1'), 'this is foo (broken)');
        expect(await makeRequest(scope, '/foo.txt', 'client2'), 'this is foo');
        server.assertNoOtherRequests();
        brokenLazyServer.assertNoOtherRequests();

        // Trying to fetch `bar.txt` (which has an invalid hash) should invalidate the latest
        // version, enter degraded mode and "forget" clients that are on that version (i.e.
        // `client1`).
        expect(await makeRequest(scope, '/bar.txt', 'client1'), 'this is bar (broken)');
        expect(driver.state, DriverReadyState.existingClientsOnly);
        brokenLazyServer.assertSawRequestFor('/bar.txt');
        brokenLazyServer.clearRequests();

        // `client1` should still be served from the latest (broken) version.
        expect(await makeRequest(scope, '/foo.txt', 'client1'), 'this is foo (broken)');
        brokenLazyServer.assertNoOtherRequests();

        // `client2` should still be served from the old version (since it never updated).
        expect(await makeRequest(scope, '/foo.txt', 'client2'), 'this is foo');
        server.assertNoOtherRequests();
        brokenLazyServer.assertNoOtherRequests();

        // New clients should be served from the network.
        expect(await makeRequest(scope, '/foo.txt', 'client3'), 'this is foo (broken)');
        brokenLazyServer.assertSawRequestFor('/foo.txt');
      });

      test('enters does not enter degraded mode when something goes wrong with an older version', () async {
        await driver.initialized;

        // Three clients on initial version.
        expect(await makeRequest(scope, '/foo.txt', 'client1'), 'this is foo');
        expect(await makeRequest(scope, '/foo.txt', 'client2'), 'this is foo');
        expect(await makeRequest(scope, '/foo.txt', 'client3'), 'this is foo');

        // Install a broken version (`bar.txt` has invalid hash).
        scope.updateServerState(brokenLazyServer);
        await driver.checkForUpdate();

        // Update `client1` and `client2` but not `client3`.
        await makeNavigationRequest(scope, '/', 'client1');
        await makeNavigationRequest(scope, '/', 'client2');
        server.clearRequests();
        brokenLazyServer.clearRequests();

        expect(await makeRequest(scope, '/foo.txt', 'client1'), 'this is foo (broken)');
        expect(await makeRequest(scope, '/foo.txt', 'client2'), 'this is foo (broken)');
        expect(await makeRequest(scope, '/foo.txt', 'client3'), 'this is foo');
        server.assertNoOtherRequests();
        brokenLazyServer.assertNoOtherRequests();

        // Install a newer, non-broken version.
        scope.updateServerState(serverUpdate);
        await driver.checkForUpdate();

        // Update `client1` bot not `client2` or `client3`.
        await makeNavigationRequest(scope, '/', 'client1');
        expect(await makeRequest(scope, '/foo.txt', 'client1'), 'this is foo v2');

        // Trying to fetch `bar.txt` (which has an invalid hash on the broken version) from
        // `client2` should invalidate that particular version (which is not the latest one).
        // (NOTE: Since the file is not cached locally, it is fetched from the server.)
        expect(await makeRequest(scope, '/bar.txt', 'client2'), 'this is bar');
        expect(driver.state, DriverReadyState.normal);
        serverUpdate.clearRequests();

        // Existing clients should still be served from their assigned versions.
        expect(await makeRequest(scope, '/foo.txt', 'client1'), 'this is foo v2');
        expect(await makeRequest(scope, '/foo.txt', 'client2'), 'this is foo (broken)');
        expect(await makeRequest(scope, '/foo.txt', 'client3'), 'this is foo');
        server.assertNoOtherRequests();
        brokenLazyServer.assertNoOtherRequests();
        serverUpdate.assertNoOtherRequests();

        // New clients should be served from the latest version.
        expect(await makeRequest(scope, '/foo.txt', 'client4'), 'this is foo v2');
        serverUpdate.assertNoOtherRequests();
      });

      test('recovers from degraded `EXISTING_CLIENTS_ONLY` mode as soon as there is a valid update', () async {
        await driver.initialized;
        expect(driver.state, DriverReadyState.normal);

        // Install a broken version.
        scope.updateServerState(brokenServer);
        await driver.checkForUpdate();
        expect(driver.state, DriverReadyState.existingClientsOnly);

        // Install a good version.
        scope.updateServerState(serverUpdate);
        await driver.checkForUpdate();
        expect(driver.state, DriverReadyState.normal);
      });

      test('should not enter degraded mode if manifest for latest hash is missing upon initialization', () async {
        // Initialize the SW.
        scope.handleMessage({'action': 'INITIALIZE'}, null);
        await driver.initialized;
        expect(driver.state, DriverReadyState.normal);

        // Ensure the data has been stored in the DB.
        final db = await scope.caches.open('db:control');
        Future<Object?> getLatestHashFromDb() async =>
            ((await (await db.match(scope.newRequest('/latest')))!.json())! as Map)['latest'];
        expect(await getLatestHashFromDb(), manifestHash);

        // Change the latest hash to not correspond to any manifest.
        await db.put(scope.newRequest('/latest'), MockResponse('{"latest": "wrong-hash"}'));
        expect(await getLatestHashFromDb(), 'wrong-hash');

        // Re-initialize the SW and ensure it does not enter a degraded mode.
        driver.initialized = null;
        scope.handleMessage({'action': 'INITIALIZE'}, null);
        await driver.initialized;
        expect(driver.state, DriverReadyState.normal);
        expect(await getLatestHashFromDb(), manifestHash);
      });

      test('ignores invalid `only-if-cached` requests ', () async {
        Future<String?> requestFoo(String cache, String mode) =>
            makeRequest(scope, '/foo.txt', 'default', SwRequestInit(cache: cache, mode: mode));

        expect(await requestFoo('default', 'no-cors'), 'this is foo');
        expect(await requestFoo('only-if-cached', 'same-origin'), 'this is foo');
        expect(await requestFoo('only-if-cached', 'no-cors'), isNull);
      });

      test('ignores passive mixed content requests ', () async {
        // `scope.fetchedRequests` records the requests passed to `scope.fetch` (Angular's
        // `spyOn(scope, 'fetch').and.callThrough()`).
        List<String> getRequestUrls() => [for (final req in scope.fetchedRequests) req.url];

        const httpScopeUrl = 'http://mock.origin.dev';
        const httpsScopeUrl = 'https://mock.origin.dev';
        const httpRequestUrl = 'http://other.origin.sh/unknown.png';
        const httpsRequestUrl = 'https://other.origin.sh/unknown.pnp';

        // Registration scope: `http:`
        scope.registration.scope = httpScopeUrl;

        await makeRequest(scope, httpRequestUrl);
        await makeRequest(scope, httpsRequestUrl);
        final requestUrls1 = getRequestUrls();

        expect(requestUrls1, contains(httpRequestUrl));
        expect(requestUrls1, contains(httpsRequestUrl));

        scope.fetchedRequests.clear();

        // Registration scope: `https:`
        scope.registration.scope = httpsScopeUrl;

        await makeRequest(scope, httpRequestUrl);
        await makeRequest(scope, httpsRequestUrl);
        final requestUrls2 = getRequestUrls();

        expect(requestUrls2, isNot(contains(httpRequestUrl)));
        expect(requestUrls2, contains(httpsRequestUrl));
      });

      test('does not enter degraded mode when offline while fetching an uncached asset', () async {
        // Trigger SW initialization and wait for it to complete.
        expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
        await driver.initialized;

        // Request an uncached asset while offline.
        // The SW will not be able to get the content, but it should not enter a degraded mode either.
        server.online = false;
        await expectLater(
          makeRequest(scope, '/baz.txt'),
          throwsA(isA<SwError>().having(
            (e) => e.message,
            'message',
            'Response not Ok (fetchAndCacheOnce): request for /baz.txt returned response 504 Gateway Timeout',
          )),
        );
        expect(driver.state, DriverReadyState.normal);

        // Once we are back online, everything should work as expected.
        server.online = true;
        expect(await makeRequest(scope, '/baz.txt'), 'this is baz');
        expect(driver.state, DriverReadyState.normal);
      });

      group('unrecoverable state', () {
        ({MockServerState serverState, Manifest manifest}) generateMockServerState(MockFileSystem fileSystem) {
          final manifest = Manifest({
            'configVersion': 1,
            'timestamp': 1234567890123,
            'index': '/index.html',
            'assetGroups': [
              {
                'name': 'assets',
                'installMode': 'prefetch',
                'updateMode': 'prefetch',
                'urls': fileSystem.list(),
                'patterns': <String>[],
                'cacheQueryOptions': {'ignoreVary': true},
              },
            ],
            'dataGroups': <Object?>[],
            'navigationUrls': processNavigationUrls(''),
            'navigationRequestStrategy': 'performance',
            'hashTable': tmpHashTableForFs(fileSystem),
          });

          return (
            serverState: MockServerStateBuilder().withManifest(manifest).withStaticFiles(fileSystem).build(),
            manifest: manifest,
          );
        }

        test('notifies affected clients', () async {
          final (serverState: serverState1, manifest: _) = generateMockServerState(
            MockFileSystemBuilder()
                .addFile('/index.html', '<script src="foo.hash.js"></script>')
                .addFile('/foo.hash.js', 'console.log("FOO");')
                .build(),
          );

          final (serverState: serverState2, manifest: manifest2) = generateMockServerState(
            MockFileSystemBuilder()
                .addFile('/index.html', '<script src="bar.hash.js"></script>')
                .addFile('/bar.hash.js', 'console.log("BAR");')
                .build(),
          );

          final (serverState: serverState3, manifest: _) = generateMockServerState(
            MockFileSystemBuilder()
                .addFile('/index.html', '<script src="baz.hash.js"></script>')
                .addFile('/baz.hash.js', 'console.log("BAZ");')
                .build(),
          );

          // Create initial server state and initialize the SW.
          scope = SwTestHarnessBuilder().withServerState(serverState1).build();
          driver = Driver(scope, scope, CacheDatabase(scope));

          // Verify that all three clients are able to make the request.
          expect(await makeRequest(scope, '/foo.hash.js', 'client1'), 'console.log("FOO");');
          expect(await makeRequest(scope, '/foo.hash.js', 'client2'), 'console.log("FOO");');
          expect(await makeRequest(scope, '/foo.hash.js', 'client3'), 'console.log("FOO");');

          await driver.initialized;
          serverState1.clearRequests();

          // Verify that the `foo.hash.js` file is cached.
          expect(await makeRequest(scope, '/foo.hash.js'), 'console.log("FOO");');
          serverState1.assertNoRequestFor('/foo.hash.js');

          // Update the ServiceWorker to the second version.
          scope.updateServerState(serverState2);
          expect(await driver.checkForUpdate(), isTrue);

          // Update the first two clients to the latest version, keep `client3` as is.
          final [client1, client2] = await Future.wait([
            scope.clients.get('client1'),
            scope.clients.get('client2'),
          ]);

          await Future.wait([driver.updateClient(client1!), driver.updateClient(client2!)]);

          // Update the ServiceWorker to the latest version
          scope.updateServerState(serverState3);
          expect(await driver.checkForUpdate(), isTrue);

          // Remove `bar.hash.js` from the cache to emulate the browser evicting files from the cache.
          await removeAssetFromCache(scope, manifest2, '/bar.hash.js');

          // Get all clients and verify their messages
          final mockClient1 = scope.clients.getMock('client1')!;
          final mockClient2 = scope.clients.getMock('client2')!;
          final mockClient3 = scope.clients.getMock('client3')!;

          // Try to retrieve `bar.hash.js`, which is neither in the cache nor on the server.
          // This should put the SW in an unrecoverable state and notify clients.
          expect(await makeRequest(scope, '/bar.hash.js', 'client1'), isNull);
          serverState2.assertSawRequestFor('/bar.hash.js');
          const unrecoverableMessage = {
            'type': 'UNRECOVERABLE_STATE',
            'reason': 'Failed to retrieve hashed resource from the server. (AssetGroup: assets | URL: /bar.hash.js)',
          };

          expect(mockClient1.messages, contains(equals(unrecoverableMessage)));
          expect(mockClient2.messages, contains(equals(unrecoverableMessage)));
          expect(mockClient3.messages, isNot(contains(equals(unrecoverableMessage))));

          // Because `client1` failed, `client1` and `client2` have been moved to the latest version.
          // Verify that by retrieving `baz.hash.js`.
          expect(await makeRequest(scope, '/baz.hash.js', 'client1'), 'console.log("BAZ");');
          serverState2.assertNoRequestFor('/baz.hash.js');
          expect(await makeRequest(scope, '/baz.hash.js', 'client2'), 'console.log("BAZ");');
          serverState2.assertNoRequestFor('/baz.hash.js');

          // Ensure that `client3` remains on the first version and can request `foo.hash.js`.
          expect(await makeRequest(scope, '/foo.hash.js', 'client3'), 'console.log("FOO");');
          serverState2.assertNoRequestFor('/foo.hash.js');
        });

        test('enters degraded mode', () async {
          final originalFiles = MockFileSystemBuilder()
              .addFile('/index.html', '<script src="foo.hash.js"></script>')
              .addFile('/foo.hash.js', 'console.log("FOO");')
              .build();

          final updatedFiles = MockFileSystemBuilder()
              .addFile('/index.html', '<script src="bar.hash.js"></script>')
              .addFile('/bar.hash.js', 'console.log("BAR");')
              .build();

          final (serverState: originalServer, :manifest) = generateMockServerState(originalFiles);
          final (serverState: updatedServer, manifest: _) = generateMockServerState(updatedFiles);

          // Create initial server state and initialize the SW.
          scope = SwTestHarnessBuilder().withServerState(originalServer).build();
          driver = Driver(scope, scope, CacheDatabase(scope));

          expect(await makeRequest(scope, '/foo.hash.js'), 'console.log("FOO");');
          await driver.initialized;
          originalServer.clearRequests();

          // Verify that the `foo.hash.js` file is cached.
          expect(await makeRequest(scope, '/foo.hash.js'), 'console.log("FOO");');
          originalServer.assertNoRequestFor('/foo.hash.js');

          // Update the server state to emulate deploying a new version (where `foo.hash.js` does not
          // exist any more). Keep the cache though.
          scope = SwTestHarnessBuilder()
              .withCacheState(scope.mockCaches.dehydrate())
              .withServerState(updatedServer)
              .build();
          driver = Driver(scope, scope, CacheDatabase(scope));

          // The SW is still able to serve `foo.hash.js` from the cache.
          expect(await makeRequest(scope, '/foo.hash.js'), 'console.log("FOO");');
          updatedServer.assertNoRequestFor('/foo.hash.js');

          // Remove `foo.hash.js` from the cache to emulate the browser evicting files from the cache.
          await removeAssetFromCache(scope, manifest, '/foo.hash.js');

          // Try to retrieve `foo.hash.js`, which is neither in the cache nor on the server.
          // This should put the SW in an unrecoverable state and notify clients.
          expect(await makeRequest(scope, '/foo.hash.js'), isNull);
          updatedServer.assertSawRequestFor('/foo.hash.js');

          // This should also enter the `SW` into degraded mode, because the broken version was the
          // latest one.
          expect(driver.state, DriverReadyState.existingClientsOnly);
        });

        test('is handled correctly even if some of the clients no longer exist', () async {
          final originalFiles = MockFileSystemBuilder()
              .addFile('/index.html', '<script src="foo.hash.js"></script>')
              .addFile('/foo.hash.js', 'console.log("FOO");')
              .build();

          final updatedFiles = MockFileSystemBuilder()
              .addFile('/index.html', '<script src="bar.hash.js"></script>')
              .addFile('/bar.hash.js', 'console.log("BAR");')
              .build();

          final (serverState: originalServer, :manifest) = generateMockServerState(originalFiles);
          final (serverState: updatedServer, manifest: _) = generateMockServerState(updatedFiles);

          // Create initial server state and initialize the SW.
          scope = SwTestHarnessBuilder().withServerState(originalServer).build();
          driver = Driver(scope, scope, CacheDatabase(scope));

          expect(await makeRequest(scope, '/foo.hash.js', 'client-1'), 'console.log("FOO");');
          expect(await makeRequest(scope, '/foo.hash.js', 'client-2'), 'console.log("FOO");');
          await driver.initialized;

          // Update the server state to emulate deploying a new version (where `foo.hash.js` does not
          // exist any more). Keep the cache though.
          scope = SwTestHarnessBuilder()
              .withCacheState(scope.mockCaches.dehydrate())
              .withServerState(updatedServer)
              .build();
          driver = Driver(scope, scope, CacheDatabase(scope));

          // The SW is still able to serve `foo.hash.js` from the cache.
          expect(await makeRequest(scope, '/foo.hash.js', 'client-1'), 'console.log("FOO");');
          expect(await makeRequest(scope, '/foo.hash.js', 'client-2'), 'console.log("FOO");');

          // Remove `foo.hash.js` from the cache to emulate the browser evicting files from the cache.
          await removeAssetFromCache(scope, manifest, '/foo.hash.js');

          // Remove one of the clients to emulate closing a browser tab.
          scope.clients.remove('client-1');

          // Retrieve the remaining client to ensure it is notified.
          final mockClient2 = scope.clients.getMock('client-2')!;
          expect(mockClient2.messages, isEmpty);

          // Try to retrieve `foo.hash.js`, which is neither in the cache nor on the server.
          // This should put the SW in an unrecoverable state and notify clients (even if some of the
          // previously known clients no longer exist).
          expect(await makeRequest(scope, '/foo.hash.js', 'client-2'), isNull);
          expect(mockClient2.messages, [
            isA<Map<Object?, Object?>>().having((m) => m['type'], "['type']", 'UNRECOVERABLE_STATE'),
          ]);

          // This should also enter the `SW` into degraded mode, because the broken version was the
          // latest one.
          expect(driver.state, DriverReadyState.existingClientsOnly);
        });
      });
    });

    group('navigationRequestStrategy', () {
      ({MockServerState server, SwTestHarness scope, Driver driver}) createSwForFreshnessStrategy() {
        final freshnessManifest = Manifest({...manifest.json, 'navigationRequestStrategy': 'freshness'});
        final server = serverBuilderBase().withManifest(freshnessManifest).build();
        final scope = SwTestHarnessBuilder().withServerState(server).build();
        final driver = Driver(scope, scope, CacheDatabase(scope));

        return (server: server, scope: scope, driver: driver);
      }

      test("doesn't create navigate request in performance mode", () async {
        await makeRequest(scope, '/foo.txt');
        await driver.initialized;
        server.clearRequests();

        // Create multiple navigation requests to prove no navigation request was made.
        // By default the navigation request is not sent, it's replaced
        // with the index request - thus, the `this is foo` value.
        expect(await makeNavigationRequest(scope, '/', ''), 'this is foo');
        expect(await makeNavigationRequest(scope, '/foo', ''), 'this is foo');
        expect(await makeNavigationRequest(scope, '/foo/bar', ''), 'this is foo');

        server.assertNoOtherRequests();
      });

      test('sends the request to the server in freshness mode', () async {
        final (:server, :scope, :driver) = createSwForFreshnessStrategy();

        await makeRequest(scope, '/foo.txt');
        await driver.initialized;
        server.clearRequests();

        // Create multiple navigation requests to prove the navigation request is constantly made.
        // When enabled, the navigation request is made each time and not replaced
        // with the index request - thus, the `null` value.
        expect(await makeNavigationRequest(scope, '/', ''), isNull);
        expect(await makeNavigationRequest(scope, '/foo', ''), isNull);
        expect(await makeNavigationRequest(scope, '/foo/bar', ''), isNull);

        server.assertSawRequestFor('/');
        server.assertSawRequestFor('/foo');
        server.assertSawRequestFor('/foo/bar');
        server.assertNoOtherRequests();
      });
    });

    group('applicationMaxAge', () {
      ({MockServerState server, SwTestHarness scope, Driver driver}) createSwForMaxAge() {
        final scope = SwTestHarnessBuilder().build();
        // set the timestamp of the manifest using the server time so it's always "new" on test start
        final maxAgeManifest = Manifest({
          ...manifest.json,
          'timestamp': scope.time,
          'applicationMaxAge': 2000,
        });
        final server = serverBuilderBase().withManifest(maxAgeManifest).build();
        final driver = Driver(scope, scope, CacheDatabase(scope));
        scope.updateServerState(server);

        return (server: server, scope: scope, driver: driver);
      }

      // When within the `applicationMaxAge`, the app should act like `performance` mode
      // When outside of it, it should act like `freshness` mode, except it also uncaches asset
      // requests
      test("doesn't create navigate requests within the maxAge", () async {
        final (:server, :scope, :driver) = createSwForMaxAge();

        await makeRequest(scope, '/foo.txt');
        await driver.initialized;
        server.clearRequests();

        // Create multiple requests to prove no navigation OR asset requests were made.
        // By default the navigation request is not sent, it's replaced
        // with the index request - thus, the `this is foo` value.
        expect(await makeNavigationRequest(scope, '/', ''), 'this is foo');
        expect(await makeNavigationRequest(scope, '/foo', ''), 'this is foo');

        expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
        expect(await makeRequest(scope, '/bar.txt'), 'this is bar');

        server.assertNoOtherRequests();
      });

      test('creates navigate requests outside the maxAge', () async {
        final (:server, :scope, :driver) = createSwForMaxAge();

        await makeRequest(scope, '/foo.txt');
        await driver.initialized;
        server.clearRequests();

        scope.advance(3000);

        // Create multiple requests to prove the navigation and asset requests are all made
        // When enabled, the navigation request is made each time and not replaced
        // with the index request - thus, the `null` value.
        expect(await makeNavigationRequest(scope, '/', ''), isNull);
        expect(await makeNavigationRequest(scope, '/foo', ''), isNull);

        expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
        expect(await makeRequest(scope, '/bar.txt'), 'this is bar');

        server.assertSawRequestFor('/');
        server.assertSawRequestFor('/foo');
        server.assertSawRequestFor('/foo.txt');
        server.assertSawRequestFor('/bar.txt');
        server.assertNoOtherRequests();
      });
    });
  });
}
