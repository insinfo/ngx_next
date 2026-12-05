// Tests of `installSafetyWorker` (port of Angular's `safety-worker.js`).
import 'package:ngx_next/src/service_worker/worker/db_cache.dart';
import 'package:ngx_next/src/service_worker/worker/driver.dart';
import 'package:ngx_next/src/service_worker/worker/safety_worker.dart';
import 'package:ngx_next/src/service_worker/worker/testing/fetch.dart';
import 'package:ngx_next/src/service_worker/worker/testing/mock.dart';
import 'package:ngx_next/src/service_worker/worker/testing/scope.dart';
import 'package:test/test.dart';

void main() {
  group('safety worker', () {
    late SwTestHarness scope;
    late List<String> logs;

    setUp(() {
      scope = SwTestHarnessBuilder().build();
      logs = [];
      installSafetyWorker(scope, scope.mockCaches, logs.add);
    });

    test('calls skipWaiting() on install', () async {
      expect(await scope.startup(true), true);
    });

    test('claims clients and unregisters on activate', () async {
      expect(scope.clients.claimCount, 0);
      expect(scope.unregistered, false);

      await scope.startup(true);

      expect(scope.clients.claimCount, 1);
      expect(scope.unregistered, true);
      expect(logs, ['NGSW Safety Worker - unregistered old service worker']);
    });

    test('deletes only `ngsw:` caches on activate', () async {
      for (final name in [
        'ngsw:/:db:control',
        'ngsw:/:12345:assets:app:cache',
        'ngsw:/other-scope/:db:control',
        'my-app-cache',
        'my-ngsw:cache',
        'NGSW:upper-case',
      ]) {
        await scope.mockCaches.open(name);
      }

      await scope.startup(true);

      expect(await scope.mockCaches.keys(), unorderedEquals(['my-app-cache', 'my-ngsw:cache', 'NGSW:upper-case']));
    });

    test('does not handle fetch events', () async {
      expect(() => scope.handleFetch(MockRequest('/foo.txt')), throwsStateError);
    });

    test('deletes the caches of a previously installed worker on activate', () async {
      // Install a regular worker, populating its caches.
      final dist = MockFileSystemBuilder().addFile('/foo.txt', 'this is foo').build();
      final manifest = tmpManifestSingleAssetGroup(dist);
      final server = MockServerStateBuilder().withStaticFiles(dist).withManifest(manifest).build();
      final oldScope = SwTestHarnessBuilder().withServerState(server).build();
      final driver = Driver(oldScope, oldScope, CacheDatabase(oldScope));
      final (res, done) = oldScope.handleFetch(MockRequest('/foo.txt'), 'default');
      expect(await (await res)!.text(), 'this is foo');
      await done;
      await driver.initialized;
      await oldScope.mockCaches.open('unrelated');
      expect((await oldScope.mockCaches.keys()).where((name) => name.startsWith('ngsw:')), isNotEmpty);

      // Replace it with the safety worker, on the same cache storage.
      final safetyScope = SwTestHarnessBuilder().withCacheState(oldScope.mockCaches.dehydrate()).build();
      installSafetyWorker(safetyScope, safetyScope.mockCaches, (_) {});
      expect(await safetyScope.startup(true), true);

      expect(await safetyScope.mockCaches.keys(), ['unrelated']);
      expect(safetyScope.clients.claimCount, 1);
      expect(safetyScope.unregistered, true);
    });
  });
}
