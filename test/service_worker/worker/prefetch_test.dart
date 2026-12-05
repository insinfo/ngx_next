// Port of angular/packages/service-worker/worker/test/prefetch_spec.ts.
import 'dart:io';

import 'package:ngx_next/src/service_worker/worker/api.dart';
import 'package:ngx_next/src/service_worker/worker/assets.dart';
import 'package:ngx_next/src/service_worker/worker/error.dart';
import 'package:ngx_next/src/service_worker/worker/db_cache.dart';
import 'package:ngx_next/src/service_worker/worker/idle.dart';
import 'package:ngx_next/src/service_worker/worker/scope.dart';
import 'package:ngx_next/src/service_worker/worker/testing/cache.dart';
import 'package:ngx_next/src/service_worker/worker/testing/events.dart';
import 'package:ngx_next/src/service_worker/worker/testing/fetch.dart';
import 'package:ngx_next/src/service_worker/worker/testing/mock.dart';
import 'package:ngx_next/src/service_worker/worker/testing/scope.dart';
import 'package:test/test.dart';

/// `{log: (v, ctx = '') => console.error(v, ctx)}`.
class _ConsoleErrorLogger implements DebugLogger {
  @override
  void log(Object value, [String context = '']) => stderr.writeln('$value $context');
}

/// `tmpHashTable(manifest)`, typed as the `hashes` of an asset group.
Map<NormalizedUrl, String> _hashes(Map<String, String> table) =>
    {for (final e in table.entries) NormalizedUrl.unsafe(e.key): e.value};

/// Like Angular's `errorFrom`: the error [future] fails with.
Future<Object?> errorFrom(Future<Object?> future) => future.then<Object?>((v) => v, onError: (Object err) => err);

void main() {
  final dist = MockFileSystemBuilder()
      .addFile('/foo.txt', 'this is foo', {'Vary': 'Accept'})
      .addFile('/bar.txt', 'this is bar')
      .build();

  final manifest = tmpManifestSingleAssetGroup(dist);

  final server = MockServerStateBuilder().withStaticFiles(dist).withManifest(manifest).build();

  final scope = SwTestHarnessBuilder().withServerState(server).build();

  final db = CacheDatabase(scope);

  final testEvent = MockExtendableEvent('test');

  group('prefetch assets', () {
    late PrefetchAssetGroup group;
    late IdleScheduler idle;
    setUp(() {
      // Angular passes `null!` as the adapter: the scheduler is never
      // triggered (nor are tasks scheduled) by these tests. Dart's
      // `IdleScheduler` needs a non-null `Adapter`.
      idle = IdleScheduler(scope, 3000, 30000, _ConsoleErrorLogger());
      group = PrefetchAssetGroup(
        scope,
        scope,
        idle,
        manifest.assetGroups[0],
        _hashes(tmpHashTable(manifest)),
        db,
        'test',
      );
    });
    tearDown(() {
      MockCache.spy = null;
    });
    test('initializes without crashing', () async {
      await group.initializeFully();
    });
    test('fully caches the two files', () async {
      await group.initializeFully();
      scope.updateServerState();
      final res1 = await group.handleFetch(scope.newRequest('/foo.txt'), testEvent);
      final res2 = await group.handleFetch(scope.newRequest('/bar.txt'), testEvent);
      expect(await res1!.text(), 'this is foo');
      expect(await res2!.text(), 'this is bar');
    });
    test('persists the cache across restarts', () async {
      await group.initializeFully();
      final freshScope = SwTestHarnessBuilder().withCacheState(scope.mockCaches.dehydrate()).build();
      group = PrefetchAssetGroup(
        freshScope,
        freshScope,
        idle,
        manifest.assetGroups[0],
        _hashes(tmpHashTable(manifest)),
        CacheDatabase(freshScope),
        'test',
      );
      await group.initializeFully();
      final res1 = await group.handleFetch(scope.newRequest('/foo.txt'), testEvent);
      final res2 = await group.handleFetch(scope.newRequest('/bar.txt'), testEvent);
      expect(await res1!.text(), 'this is foo');
      expect(await res2!.text(), 'this is bar');
    });
    test('caches properly if resources are requested before initialization', () async {
      final res1 = await group.handleFetch(scope.newRequest('/foo.txt'), testEvent);
      final res2 = await group.handleFetch(scope.newRequest('/bar.txt'), testEvent);
      expect(await res1!.text(), 'this is foo');
      expect(await res2!.text(), 'this is bar');
      scope.updateServerState();
      await group.initializeFully();
    });
    test('throws if the server-side content does not match the manifest hash', () async {
      final badHashFs = dist.extend().addFile('/foo.txt', 'corrupted file').build();
      final badServer = MockServerStateBuilder().withManifest(manifest).withStaticFiles(badHashFs).build();
      final badScope = SwTestHarnessBuilder().withServerState(badServer).build();
      group = PrefetchAssetGroup(
        badScope,
        badScope,
        idle,
        manifest.assetGroups[0],
        _hashes(tmpHashTable(manifest)),
        CacheDatabase(badScope),
        'test',
      );
      final err = await errorFrom(group.initializeFully());
      expect(err, isA<SwError>().having((e) => e.message, 'message', contains('Hash mismatch')));
    });
    test('CacheQueryOptions are passed through', () async {
      await group.initializeFully();
      final matchCalls = <({SwRequest? request, SwCacheQueryOptions? options})>[];
      MockCache.spy = (method, request, options) {
        if (method == 'match') matchCalls.add((request: request, options: options));
      };
      await group.handleFetch(scope.newRequest('/foo.txt'), testEvent);
      // `expect(matchSpy).toHaveBeenCalledWith(new MockRequest('/foo.txt'), {ignoreVary: true})`.
      expect(
        matchCalls.any((call) =>
            call.request == MockRequest('/foo.txt') &&
            call.options != null &&
            call.options!.ignoreVary == true &&
            call.options!.ignoreSearch == null &&
            call.options!.ignoreMethod == null),
        isTrue,
      );
    });
  });
}
