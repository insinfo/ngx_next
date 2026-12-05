// Fixtures shared by the happy_*_test.dart files (port of the top of
// angular/packages/service-worker/worker/test/happy_spec.ts and of its
// helper functions).
import 'package:ngx_next/src/service_worker/config/generator.dart' show processNavigationUrls;
import 'package:ngx_next/src/service_worker/worker/manifest.dart';
import 'package:ngx_next/src/service_worker/worker/scope.dart';
import 'package:ngx_next/src/service_worker/worker/testing/fetch.dart';
import 'package:ngx_next/src/service_worker/worker/testing/mock.dart';
import 'package:ngx_next/src/service_worker/worker/testing/scope.dart';

final MockFileSystem dist = MockFileSystemBuilder()
    .addFile('/foo.txt', 'this is foo')
    .addFile('/bar.txt', 'this is bar')
    .addFile('/baz.txt', 'this is baz')
    .addFile('/qux.txt', 'this is qux')
    .addFile('/quux.txt', 'this is quux')
    .addFile('/quuux.txt', 'this is quuux')
    .addFile('/redirect-target.txt', 'this was a redirect')
    .addFile('/lazy/unchanged1.txt', 'this is unchanged (1)')
    .addFile('/lazy/unchanged2.txt', 'this is unchanged (2)')
    .addFile('/lazy/redirect-target.txt', 'this was a redirect too')
    .addUnhashedFile('/unhashed/a.txt', 'this is unhashed', {'Cache-Control': 'max-age=10'})
    .addUnhashedFile('/unhashed/b.txt', 'this is unhashed b', {'Cache-Control': 'no-cache'})
    .addUnhashedFile('/api/foo', 'this is api foo', {'Cache-Control': 'no-cache'})
    .addUnhashedFile('/api-static/bar', 'this is static api bar', {'Cache-Control': 'no-cache'})
    .build();

final MockFileSystem distUpdate = MockFileSystemBuilder()
    .addFile('/foo.txt', 'this is foo v2')
    .addFile('/bar.txt', 'this is bar')
    .addFile('/baz.txt', 'this is baz v2')
    .addFile('/qux.txt', 'this is qux v2')
    .addFile('/quux.txt', 'this is quux v2')
    .addFile('/quuux.txt', 'this is quuux v2')
    .addFile('/redirect-target.txt', 'this was a redirect')
    .addFile('/lazy/unchanged1.txt', 'this is unchanged (1)')
    .addFile('/lazy/unchanged2.txt', 'this is unchanged (2)')
    .addUnhashedFile('/unhashed/a.txt', 'this is unhashed v2', {'Cache-Control': 'max-age=10'})
    .addUnhashedFile('/ignored/file1', 'this is not handled by the SW')
    .addUnhashedFile('/ignored/dir/file2', 'this is not handled by the SW either')
    .build();

final MockFileSystem brokenFs =
    MockFileSystemBuilder().addFile('/foo.txt', 'this is foo (broken)').addFile('/bar.txt', 'this is bar (broken)').build();

final Manifest brokenManifest = Manifest({
  'configVersion': 1,
  'timestamp': 1234567890123,
  'index': '/foo.txt',
  'assetGroups': [
    {
      'name': 'assets',
      'installMode': 'prefetch',
      'updateMode': 'prefetch',
      'urls': ['/foo.txt'],
      'patterns': <String>[],
      'cacheQueryOptions': {'ignoreVary': true},
    },
  ],
  'dataGroups': <Object?>[],
  'navigationUrls': processNavigationUrls(''),
  'navigationRequestStrategy': 'performance',
  'hashTable': tmpHashTableForFs(brokenFs, breakHashes: {'/foo.txt': true}),
});

final Manifest brokenLazyManifest = Manifest({
  'configVersion': 1,
  'timestamp': 1234567890123,
  'index': '/foo.txt',
  'assetGroups': [
    {
      'name': 'assets',
      'installMode': 'prefetch',
      'updateMode': 'prefetch',
      'urls': ['/foo.txt'],
      'patterns': <String>[],
      'cacheQueryOptions': {'ignoreVary': true},
    },
    {
      'name': 'lazy-assets',
      'installMode': 'lazy',
      'updateMode': 'lazy',
      'urls': ['/bar.txt'],
      'patterns': <String>[],
      'cacheQueryOptions': {'ignoreVary': true},
    },
  ],
  'dataGroups': <Object?>[],
  'navigationUrls': processNavigationUrls(''),
  'navigationRequestStrategy': 'performance',
  'hashTable': tmpHashTableForFs(brokenFs, breakHashes: {'/bar.txt': true}),
});

final Manifest manifest = Manifest({
  'configVersion': 1,
  'timestamp': 1234567890123,
  'appData': {'version': 'original'},
  'index': '/foo.txt',
  'assetGroups': [
    {
      'name': 'assets',
      'installMode': 'prefetch',
      'updateMode': 'prefetch',
      'urls': ['/foo.txt', '/bar.txt', '/redirected.txt'],
      'patterns': ['/unhashed/.*'],
      'cacheQueryOptions': {'ignoreVary': true},
    },
    {
      'name': 'other',
      'installMode': 'lazy',
      'updateMode': 'lazy',
      'urls': ['/baz.txt', '/qux.txt', '/lazy/redirected.txt', '/lazy/cross-origin-redirected.txt'],
      'patterns': <String>[],
      'cacheQueryOptions': {'ignoreVary': true},
    },
    {
      'name': 'lazy_prefetch',
      'installMode': 'lazy',
      'updateMode': 'prefetch',
      'urls': ['/quux.txt', '/quuux.txt', '/lazy/unchanged1.txt', '/lazy/unchanged2.txt'],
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
    {
      'name': 'api-static',
      'version': 43,
      'maxAge': 3600000,
      'maxSize': 100,
      'strategy': 'performance',
      'patterns': ['/api-static/.*'],
      'cacheQueryOptions': {'ignoreVary': true},
    },
  ],
  'navigationUrls': processNavigationUrls(''),
  'navigationRequestStrategy': 'performance',
  'hashTable': tmpHashTableForFs(dist),
});

final Manifest manifestUpdate = Manifest({
  'configVersion': 1,
  'timestamp': 1234567890123,
  'appData': {'version': 'update'},
  'index': '/foo.txt',
  'assetGroups': [
    {
      'name': 'assets',
      'installMode': 'prefetch',
      'updateMode': 'prefetch',
      'urls': ['/foo.txt', '/bar.txt', '/redirected.txt'],
      'patterns': ['/unhashed/.*'],
      'cacheQueryOptions': {'ignoreVary': true},
    },
    {
      'name': 'other',
      'installMode': 'lazy',
      'updateMode': 'lazy',
      'urls': ['/baz.txt', '/qux.txt'],
      'patterns': <String>[],
      'cacheQueryOptions': {'ignoreVary': true},
    },
    {
      'name': 'lazy_prefetch',
      'installMode': 'lazy',
      'updateMode': 'prefetch',
      'urls': ['/quux.txt', '/quuux.txt', '/lazy/unchanged1.txt', '/lazy/unchanged2.txt'],
      'patterns': <String>[],
      'cacheQueryOptions': {'ignoreVary': true},
    },
  ],
  'navigationUrls': processNavigationUrls('', ['/**/file1', '/**/file2', '!/ignored/file1', '!/ignored/dir/**']),
  'navigationRequestStrategy': 'performance',
  'hashTable': tmpHashTableForFs(distUpdate),
});

/// A fresh builder with the base server setup (Angular's
/// `serverBuilderBase`; builders are mutable in ngx_next too, so each use
/// gets its own).
MockServerStateBuilder serverBuilderBase() => MockServerStateBuilder()
    .withStaticFiles(dist)
    .withRedirect('/redirected.txt', '/redirect-target.txt')
    .withRedirect('/lazy/redirected.txt', '/lazy/redirect-target.txt')
    .withRedirect('/lazy/cross-origin-redirected.txt', 'https://example.com/lazy/redirect-target.txt')
    .withRedirect('https://example.com/lazy/redirect-target.txt', '/lazy/redirect-target.txt')
    .withError('/error.txt');

final MockServerState server = serverBuilderBase().withManifest(manifest).build();

final MockServerState serverRollback =
    serverBuilderBase().withManifest(Manifest({...manifest.json, 'timestamp': manifest.timestamp + 1})).build();

final MockServerState serverUpdate = MockServerStateBuilder()
    .withStaticFiles(distUpdate)
    .withManifest(manifestUpdate)
    .withRedirect('/redirected.txt', '/redirect-target.txt')
    .build();

final MockServerState brokenServer =
    MockServerStateBuilder().withStaticFiles(brokenFs).withManifest(brokenManifest).build();

final MockServerState brokenLazyServer =
    MockServerStateBuilder().withStaticFiles(brokenFs).withManifest(brokenLazyManifest).build();

final MockServerState server404 = MockServerStateBuilder().withStaticFiles(dist).build();

final String manifestHash = hashManifest(manifest);
final String manifestUpdateHash = hashManifest(manifestUpdate);

/// Resets the shared server states (Angular's `beforeEach`).
void resetServers() {
  server.reset();
  serverUpdate.reset();
  server404.reset();
  brokenServer.reset();
}

/// Deletes [assetPath] from the cache of its asset group in the version
/// [appVersionManifest].
Future<bool> removeAssetFromCache(SwTestHarness scope, Manifest appVersionManifest, String assetPath) async {
  final assetGroupName =
      appVersionManifest.assetGroups.where((group) => group.urls.contains(assetPath)).firstOrNull?.name;
  final cacheName = '${hashManifest(appVersionManifest)}:assets:$assetGroupName:cache';
  final cache = await scope.caches.open(cacheName);
  return cache.delete(scope.newRequest(assetPath));
}

/// Fetches [url] through the worker; the body text of an ok response, else
/// null.
Future<String?> makeRequest(SwTestHarness scope, String url,
    [String clientId = 'default', SwRequestInit init = const SwRequestInit()]) async {
  final (resPromise, done) = scope.handleFetch(MockRequest(url, init), clientId);
  await done;
  final res = await resPromise;
  if (res != null && res.ok) return res.text();
  return null;
}

/// [makeRequest] for a worker script (`destination: 'worker'`).
Future<String?> makeWorkerRequest(SwTestHarness scope, String url,
    [String clientId = 'default', String resultingClientId = 'worker', SwRequestInit init = const SwRequestInit()]) async {
  final (resPromise, done) = scope.handleFetch(
    MockRequest(url, _withInit(init, destination: 'worker')),
    clientId,
    resultingClientId,
  );
  await done;
  final res = await resPromise;
  if (res != null && res.ok) return res.text();
  return null;
}

/// [makeRequest] for a navigation (`mode: 'navigate'`, HTML `Accept`).
///
/// As in Angular (`{headers: {...}, mode: 'navigate', ...init}`), the
/// headers and mode of [init] win over the defaults.
Future<String?> makeNavigationRequest(SwTestHarness scope, String url,
    [String clientId = 'default', SwRequestInit init = const SwRequestInit()]) {
  return makeRequest(
      scope,
      url,
      clientId,
      _withInit(init,
          headers: init.headers ?? const {'Accept': 'text/plain, text/html, text/css'}, mode: init.mode ?? 'navigate'));
}

SwRequestInit _withInit(SwRequestInit init, {Object? headers, String? mode, String? destination}) => SwRequestInit(
      method: init.method,
      headers: headers ?? init.headers,
      body: init.body,
      mode: mode ?? init.mode,
      cache: init.cache,
      credentials: init.credentials,
      redirect: init.redirect,
      referrer: init.referrer,
      referrerPolicy: init.referrerPolicy,
      destination: destination ?? init.destination,
    );
