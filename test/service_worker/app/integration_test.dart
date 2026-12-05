// Port of angular/packages/service-worker/test/integration_spec.ts: the
// app-side library (`SwUpdate`, `SwPush`) talking to the worker (`Driver`)
// through the mocks.
import 'package:ngx_next/src/service_worker/low_level.dart';
import 'package:ngx_next/src/service_worker/push.dart';
import 'package:ngx_next/src/service_worker/testing/mock.dart';
import 'package:ngx_next/src/service_worker/update.dart';
import 'package:ngx_next/src/service_worker/worker/db_cache.dart';
import 'package:ngx_next/src/service_worker/worker/driver.dart';
import 'package:ngx_next/src/service_worker/worker/manifest.dart';
import 'package:ngx_next/src/service_worker/worker/testing/fetch.dart';
import 'package:ngx_next/src/service_worker/worker/testing/mock.dart';
import 'package:ngx_next/src/service_worker/worker/testing/scope.dart';
import 'package:test/test.dart';

final MockFileSystem dist = MockFileSystemBuilder().addFile('/only.txt', 'this is only').build();

final MockFileSystem distUpdate = MockFileSystemBuilder().addFile('/only.txt', 'this is only v2').build();

/// `obs.pipe(take(1)).toPromise()`.
Future<T> obsToSinglePromise<T>(Stream<T> obs) => obs.first;

final Manifest manifest = Manifest({
  'configVersion': 1,
  'timestamp': 1234567890123,
  'appData': {'version': '1'},
  'index': '/only.txt',
  'assetGroups': [
    {
      'name': 'assets',
      'installMode': 'prefetch',
      'updateMode': 'prefetch',
      'urls': ['/only.txt'],
      'patterns': <String>[],
      'cacheQueryOptions': {'ignoreVary': true},
    },
  ],
  'navigationUrls': <Object?>[],
  'navigationRequestStrategy': 'performance',
  'hashTable': tmpHashTableForFs(dist),
});

final Manifest manifestUpdate = Manifest({
  'configVersion': 1,
  'timestamp': 1234567890123,
  'appData': {'version': '2'},
  'index': '/only.txt',
  'assetGroups': [
    {
      'name': 'assets',
      'installMode': 'prefetch',
      'updateMode': 'prefetch',
      'urls': ['/only.txt'],
      'patterns': <String>[],
      'cacheQueryOptions': {'ignoreVary': true},
    },
  ],
  'navigationUrls': <Object?>[],
  'navigationRequestStrategy': 'performance',
  'hashTable': tmpHashTableForFs(distUpdate),
});

final MockServerState server = MockServerStateBuilder().withStaticFiles(dist).withManifest(manifest).build();

final MockServerState serverUpdate =
    MockServerStateBuilder().withStaticFiles(distUpdate).withManifest(manifestUpdate).build();

void main() {
  group('ngsw + companion lib', () {
    late MockServiceWorkerContainer mock;
    late NgswCommChannel comm;
    late SwTestHarness scope;
    late Driver driver;

    setUp(() async {
      // Fire up the client.
      mock = MockServiceWorkerContainer();
      comm = NgswCommChannel(mock);
      scope = SwTestHarnessBuilder().withServerState(server).build();
      driver = Driver(scope, scope, CacheDatabase(scope));

      scope.clients.add('default', scope.registration.scope);
      scope.clients.getMock('default')!.queue.listen((msg) {
        mock.sendMessage(msg);
      });

      mock.messages.listen((msg) {
        scope.handleMessage(msg, 'default');
      });
      mock.notificationClicks.listen((msg) {
        scope.handleMessage(msg, 'default');
      });

      mock.setupSw();

      final (response, done) = scope.handleFetch(MockRequest('/only.txt'), 'default');
      await Future.wait([response, done]);
      await driver.initialized;
    });

    test('communicates back and forth via update check', () async {
      final update = SwUpdate(comm);
      await update.checkForUpdate();
    });

    test('detects an actual update', () async {
      final update = SwUpdate(comm);
      scope.updateServerState(serverUpdate);

      final gotUpdateNotice = obsToSinglePromise(update.versionUpdates);

      await update.checkForUpdate();
      await gotUpdateNotice;
    });

    test('receives push message notifications', () async {
      final push = SwPush(comm);
      scope.updateServerState(serverUpdate);

      final gotPushNotice = () async {
        final message = await obsToSinglePromise(push.messages);
        expect(message, {'test': 'success'});
      }();

      await scope.handlePush({'test': 'success'});
      await gotPushNotice;
    });

    test('receives push message click events', () async {
      final push = SwPush(comm);
      scope.updateServerState(serverUpdate);

      final gotNotificationClick = () async {
        final event = await obsToSinglePromise(push.notificationClicks);
        expect(event.action, 'clicked');
        expect(event.notification['title'], 'This is a test');
      }();

      await scope.handleClick({'title': 'This is a test'}, 'clicked');
      await gotNotificationClick;
    });
  });
}
