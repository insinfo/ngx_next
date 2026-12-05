// Port of angular/packages/service-worker/worker/test/data_spec.ts.
import 'dart:async';

import 'package:ngx_next/src/service_worker/worker/db_cache.dart';
import 'package:ngx_next/src/service_worker/worker/driver.dart';
import 'package:ngx_next/src/service_worker/worker/manifest.dart';
import 'package:ngx_next/src/service_worker/worker/scope.dart';
import 'package:ngx_next/src/service_worker/worker/testing/cache.dart';
import 'package:ngx_next/src/service_worker/worker/testing/fetch.dart';
import 'package:ngx_next/src/service_worker/worker/testing/mock.dart';
import 'package:ngx_next/src/service_worker/worker/testing/scope.dart';
import 'package:test/test.dart';

final MockFileSystem dist = MockFileSystemBuilder()
    .addFile('/foo.txt', 'this is foo')
    .addFile('/bar.txt', 'this is bar')
    .addFile('/api/test', 'version 1')
    .addFile('/api/a', 'version A')
    .addFile('/api/b', 'version B')
    .addFile('/api/c', 'version C')
    .addFile('/api/d', 'version D')
    .addFile('/api/e', 'version E')
    .addFile('/fresh/data', 'this is fresh data')
    .addFile('/refresh/data', 'this is some data')
    .addFile('/fresh-opaque/data', 'this is some fresh data')
    .addFile('/perf-opaque/data', 'this is some perf data')
    .build();

final MockFileSystem distUpdate = MockFileSystemBuilder()
    .addFile('/foo.txt', 'this is foo v2')
    .addFile('/bar.txt', 'this is bar')
    .addFile('/api/test', 'version 2')
    .addFile('/fresh/data', 'this is fresher data')
    .addFile('/refresh/data', 'this is refreshed data')
    .build();

final List<Map<String, Object?>> _dataGroups = [
  {
    'name': 'testPerf',
    'maxSize': 3,
    'strategy': 'performance',
    'patterns': ['^/api/.*\$'],
    'timeoutMs': 1000,
    'maxAge': 5000,
    'version': 1,
    'cacheQueryOptions': {'ignoreVary': true, 'ignoreSearch': true},
  },
  {
    'name': 'testRefresh',
    'maxSize': 3,
    'strategy': 'performance',
    'patterns': ['^/refresh/.*\$'],
    'timeoutMs': 1000,
    'refreshAheadMs': 1000,
    'maxAge': 5000,
    'version': 1,
    'cacheQueryOptions': {'ignoreVary': true},
  },
  {
    'name': 'testFresh',
    'maxSize': 3,
    'strategy': 'freshness',
    'patterns': ['^/fresh/.*\$'],
    'timeoutMs': 1000,
    'maxAge': 5000,
    'version': 1,
    'cacheQueryOptions': {'ignoreVary': true},
  },
  {
    'name': 'testFreshOpaque',
    'maxSize': 3,
    'strategy': 'freshness',
    'patterns': ['^/fresh-opaque/.*\$'],
    'timeoutMs': 1000,
    'maxAge': 5000,
    'version': 1,
    'cacheOpaqueResponses': false,
    'cacheQueryOptions': {'ignoreVary': true},
  },
  {
    'name': 'testPerfOpaque',
    'maxSize': 3,
    'strategy': 'performance',
    'patterns': ['^/perf-opaque/.*\$'],
    'timeoutMs': 1000,
    'maxAge': 5000,
    'version': 1,
    'cacheOpaqueResponses': true,
    'cacheQueryOptions': {'ignoreVary': true},
  },
];

Map<String, Object?> _manifestJson(List<Map<String, Object?>> dataGroups) => {
      'configVersion': 1,
      'timestamp': 1234567890123,
      'index': '/index.html',
      'assetGroups': [
        {
          'name': 'assets',
          'installMode': 'prefetch',
          'updateMode': 'prefetch',
          'urls': ['/foo.txt', '/bar.txt'],
          'patterns': <String>[],
          'cacheQueryOptions': {'ignoreVary': true},
        },
      ],
      'dataGroups': dataGroups,
      'navigationUrls': <Object?>[],
      'navigationRequestStrategy': 'performance',
      'hashTable': tmpHashTableForFs(dist),
    };

final Manifest manifest = Manifest(_manifestJson(_dataGroups));

final Manifest seqIncreasedManifest = Manifest(_manifestJson([
  {..._dataGroups[0], 'version': 2},
  _dataGroups[1],
  _dataGroups[2],
]));

final MockServerState server = MockServerStateBuilder().withStaticFiles(dist).withManifest(manifest).build();

final MockServerState serverUpdate =
    MockServerStateBuilder().withStaticFiles(distUpdate).withManifest(manifest).build();

final MockServerState serverSeqUpdate =
    MockServerStateBuilder().withStaticFiles(distUpdate).withManifest(seqIncreasedManifest).build();

/// A recorded `MockCache.prototype.match` call (Jasmine `spyOn(...).and.callThrough()`).
typedef _MatchCall = ({SwRequest? request, SwCacheQueryOptions? options});

/// Installs a spy on `MockCache.match` and returns the list of recorded calls.
List<_MatchCall> _spyOnMatch() {
  final calls = <_MatchCall>[];
  MockCache.spy = (method, request, options) {
    if (method == 'match') calls.add((request: request, options: options));
  };
  return calls;
}

/// Like Jasmine's `expect(matchSpy).toHaveBeenCalledWith(request, options)`.
void _expectMatchCalledWith(List<_MatchCall> calls, MockRequest request,
    {bool? ignoreSearch, bool? ignoreMethod, bool? ignoreVary}) {
  final found = calls.any((call) =>
      call.request == request &&
      call.options != null &&
      call.options!.ignoreSearch == ignoreSearch &&
      call.options!.ignoreMethod == ignoreMethod &&
      call.options!.ignoreVary == ignoreVary);
  expect(found, isTrue,
      reason: 'Expected MockCache.match to have been called with $request, '
          '{ignoreSearch: $ignoreSearch, ignoreMethod: $ignoreMethod, ignoreVary: $ignoreVary}; calls: '
          '${calls.map((c) => '${c.request} {ignoreSearch: ${c.options?.ignoreSearch}, '
              'ignoreMethod: ${c.options?.ignoreMethod}, ignoreVary: ${c.options?.ignoreVary}}').join(', ')}');
}

void main() {
  group('data cache', () {
    late SwTestHarness scope;
    late Driver driver;
    setUp(() async {
      scope = SwTestHarnessBuilder().withServerState(server).build();
      driver = Driver(scope, scope, CacheDatabase(scope));

      // Initialize.
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;
      server.clearRequests();
      serverUpdate.clearRequests();
      serverSeqUpdate.clearRequests();
    });
    tearDown(() {
      server.reset();
      serverUpdate.reset();
      serverSeqUpdate.reset();
      MockCache.spy = null;
    });

    group('in performance mode', () {
      test('names the caches correctly', () async {
        expect(await makeRequest(scope, '/api/test'), 'version 1');
        final keys = await scope.caches.original.keys();
        expect(keys.every((key) => key.startsWith('ngsw:/:')), true);
      });

      test('caches a basic request', () async {
        expect(await makeRequest(scope, '/api/test'), 'version 1');
        server.assertSawRequestFor('/api/test');
        scope.advance(1000);
        expect(await makeRequest(scope, '/api/test'), 'version 1');
        server.assertNoOtherRequests();
      });

      test('does not cache opaque responses by default', () async {
        expect(await makeNoCorsRequest(scope, '/api/test'), '');
        server.assertSawRequestFor('/api/test');

        expect(await makeNoCorsRequest(scope, '/api/test'), '');
        server.assertSawRequestFor('/api/test');
      });

      test('caches opaque responses when configured to do so', () async {
        expect(await makeNoCorsRequest(scope, '/perf-opaque/data'), '');
        server.assertSawRequestFor('/perf-opaque/data');

        expect(await makeNoCorsRequest(scope, '/perf-opaque/data'), '');
        server.assertNoOtherRequests();
      });

      test('refreshes after awhile', () async {
        expect(await makeRequest(scope, '/api/test'), 'version 1');
        server.clearRequests();
        scope.advance(10000);
        scope.updateServerState(serverUpdate);
        expect(await makeRequest(scope, '/api/test'), 'version 2');
      });

      test('expires the least recently used entry', () async {
        expect(await makeRequest(scope, '/api/a'), 'version A');
        expect(await makeRequest(scope, '/api/b'), 'version B');
        expect(await makeRequest(scope, '/api/c'), 'version C');
        expect(await makeRequest(scope, '/api/d'), 'version D');
        expect(await makeRequest(scope, '/api/e'), 'version E');
        server.clearRequests();
        expect(await makeRequest(scope, '/api/c'), 'version C');
        expect(await makeRequest(scope, '/api/d'), 'version D');
        expect(await makeRequest(scope, '/api/e'), 'version E');
        server.assertNoOtherRequests();
        expect(await makeRequest(scope, '/api/a'), 'version A');
        expect(await makeRequest(scope, '/api/b'), 'version B');
        server.assertSawRequestFor('/api/a');
        server.assertSawRequestFor('/api/b');
        server.assertNoOtherRequests();
      });

      test('does not carry over cache with new version', () async {
        expect(await makeRequest(scope, '/api/test'), 'version 1');
        scope.updateServerState(serverSeqUpdate);
        expect(await driver.checkForUpdate(), true);
        await driver.updateClient((await scope.clients.get('default'))!);
        expect(await makeRequest(scope, '/api/test'), 'version 2');
      });

      test('CacheQueryOptions are passed through', () async {
        await driver.initialized;
        final matchSpy = _spyOnMatch();
        // the first request fetches the resource from the server
        await makeRequest(scope, '/api/a');
        // the second one will be loaded from the cache
        await makeRequest(scope, '/api/a');
        _expectMatchCalledWith(matchSpy, MockRequest('/api/a'), ignoreVary: true, ignoreSearch: true);
      });

      test('still matches if search differs but ignoreSearch is enabled', () async {
        await driver.initialized;
        _spyOnMatch();
        // the first request fetches the resource from the server
        await makeRequest(scope, '/api/a?v=1');
        // the second one will be loaded from the cache
        server.clearRequests();
        await makeRequest(scope, '/api/a?v=2');
        server.assertNoOtherRequests();
      });
    });

    group('in freshness mode', () {
      test('goes to the server first', () async {
        expect(await makeRequest(scope, '/fresh/data'), 'this is fresh data');
        server.assertSawRequestFor('/fresh/data');
        server.clearRequests();
        expect(await makeRequest(scope, '/fresh/data'), 'this is fresh data');
        server.assertSawRequestFor('/fresh/data');
        server.assertNoOtherRequests();
        scope.updateServerState(serverUpdate);
        expect(await makeRequest(scope, '/fresh/data'), 'this is fresher data');
        serverUpdate.assertSawRequestFor('/fresh/data');
        serverUpdate.assertNoOtherRequests();
      });

      test('caches opaque responses', () async {
        expect(await makeNoCorsRequest(scope, '/fresh/data'), '');
        server.assertSawRequestFor('/fresh/data');

        server.online = false;

        expect(await makeRequest(scope, '/fresh/data'), '');
        server.assertNoOtherRequests();
      });

      test('falls back on the cache when server times out', () async {
        expect(await makeRequest(scope, '/fresh/data'), 'this is fresh data');
        server.assertSawRequestFor('/fresh/data');
        server.clearRequests();
        scope.updateServerState(serverUpdate);
        serverUpdate.pause();
        final (res, done) = makePendingRequest(scope, '/fresh/data');

        await serverUpdate.nextRequest;

        // Since the network request doesn't return within the timeout of 1,000ms,
        // this should return cached data.
        scope.advance(2000);

        expect(await res, 'this is fresh data');

        // Unpausing allows the worker to continue with caching.
        serverUpdate.unpause();
        await done;

        serverUpdate.pause();
        final (res2, _) = makePendingRequest(scope, '/fresh/data');
        await serverUpdate.nextRequest;
        scope.advance(2000);
        expect(await res2, 'this is fresher data');
      });

      test('refreshes ahead', () async {
        server.assertNoOtherRequests();
        serverUpdate.assertNoOtherRequests();
        expect(await makeRequest(scope, '/refresh/data'), 'this is some data');
        server.assertSawRequestFor('/refresh/data');
        server.clearRequests();
        expect(await makeRequest(scope, '/refresh/data'), 'this is some data');
        server.assertNoOtherRequests();
        scope.updateServerState(serverUpdate);
        scope.advance(1500);
        expect(await makeRequest(scope, '/refresh/data'), 'this is some data');
        // The refresh-ahead fetch is started (via `event.waitUntil()`, which
        // `done` does not wait for, as in Angular's harness) before the cached
        // response is returned, but the mock server only records it after
        // `await gate`. In JavaScript every `await` of an async function's
        // result costs a microtask, so the request is recorded before the
        // response reaches the test; in Dart a completed async function
        // resumes its awaiters synchronously, so the response gets here first.
        // Drain the microtask queue to restore the JavaScript ordering.
        await Future<void>.delayed(Duration.zero);
        serverUpdate.assertSawRequestFor('/refresh/data');
        expect(await makeRequest(scope, '/refresh/data'), 'this is refreshed data');
        serverUpdate.assertNoOtherRequests();
      });

      test('caches opaque responses on refresh by default', () async {
        // Make the initial request and populate the cache.
        expect(await makeRequest(scope, '/fresh/data'), 'this is fresh data');
        server.assertSawRequestFor('/fresh/data');
        server.clearRequests();

        // Update the server state and pause the server, so the next request times out.
        scope.updateServerState(serverUpdate);
        serverUpdate.pause();
        final (res, done) = makePendingRequest(
          scope,
          MockRequest('/fresh/data', const SwRequestInit(mode: 'no-cors')),
        );

        // The network request times out after 1,000ms and the cached response is returned.
        await serverUpdate.nextRequest;
        scope.advance(2000);
        expect(await res, 'this is fresh data');

        // Unpause the server to allow the network request to complete and be cached.
        serverUpdate.unpause();
        await done;

        // Pause the server to force the cached (opaque) response to be returned.
        serverUpdate.pause();
        final (res2, _) = makePendingRequest(scope, '/fresh/data');
        await serverUpdate.nextRequest;
        scope.advance(2000);

        expect(await res2, '');
      });

      test('does not cache opaque responses when configured not to do so', () async {
        // Make an initial no-cors request.
        expect(await makeNoCorsRequest(scope, '/fresh-opaque/data'), '');
        server.assertSawRequestFor('/fresh-opaque/data');

        // Pause the server, so the next request times out.
        server.pause();
        final (res, _) = makePendingRequest(scope, '/fresh-opaque/data');

        // The network request should time out after 1,000ms and thus return a cached response if
        // available. Since there is no cached response, however, the promise will not be resolved
        // until the server returns a response.
        var resolved = false;
        unawaited(res.then((_) => resolved = true));

        await server.nextRequest;
        scope.advance(2000);
        await Future<void>.delayed(Duration.zero); // Drain the microtask queue.
        expect(resolved, false);

        // Unpause the server, to allow the network request to complete.
        server.unpause();
        await Future<void>.delayed(Duration.zero); // Drain the microtask queue.
        expect(resolved, true);
      });

      test('CacheQueryOptions are passed through when falling back to cache', () async {
        final matchSpy = _spyOnMatch();
        await makeRequest(scope, '/fresh/data');
        server.clearRequests();
        scope.updateServerState(serverUpdate);
        serverUpdate.pause();
        final (res, done) = makePendingRequest(scope, '/fresh/data');

        await serverUpdate.nextRequest;

        // Since the network request doesn't return within the timeout of 1,000ms,
        // this should return cached data.
        scope.advance(2000);
        await res;
        _expectMatchCalledWith(matchSpy, MockRequest('/fresh/data'), ignoreVary: true);

        // Unpausing allows the worker to continue with caching.
        serverUpdate.unpause();
        await done;
      });
    });
  });
}

Future<String?> makeRequest(SwTestHarness scope, String url, [String? clientId]) {
  final (resTextPromise, done) = makePendingRequest(scope, url, clientId);
  return done.then((_) => resTextPromise);
}

Future<String?> makeNoCorsRequest(SwTestHarness scope, String url, [String? clientId]) {
  final req = MockRequest(url, const SwRequestInit(mode: 'no-cors'));
  final (resTextPromise, done) = makePendingRequest(scope, req, clientId);
  return done.then((_) => resTextPromise);
}

/// [urlOrReq] is a `String` URL or a [MockRequest].
(Future<String?>, Future<void>) makePendingRequest(SwTestHarness scope, Object urlOrReq, [String? clientId]) {
  final req = urlOrReq is String ? MockRequest(urlOrReq) : urlOrReq as MockRequest;
  final (resPromise, done) = scope.handleFetch(req, clientId ?? 'default');
  return (resPromise.then<String?>((res) => res?.text()), done);
}
