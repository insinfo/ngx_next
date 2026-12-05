// Port of angular/packages/service-worker/worker/test/happy_spec.ts, part 1:
// `describe('Driver')` from its start up to and including
// `describe('serving ngsw/state')`. (The `cache naming` group and the
// following ones live in other happy_*_test.dart files.)
//
// Jasmine spies are replaced by the recording hooks of the mocks:
// - `spyOn(scope.clients, 'claim')` -> `scope.clients.claimCount`;
// - `spyOn(scope.clients, 'openWindow')` -> `scope.clients.openedWindows`;
// - `spyOn(scope.clients, 'matchAll').and.returnValue(...)` ->
//   `scope.clients.matchAllOverride`;
// - `spyOn(driver.debugger, 'log')` -> `driver.debugger.messages` (only the
//   messages logged after the point where the spy was installed);
// - `spyOn(server, 'fetch').and.callFake(...)` -> `server.fetchOverride`.
// `driver['latestHash']` (a private field) is read via `driver.debugState()`.
import 'dart:async';

import 'package:ngx_next/src/service_worker/worker/db_cache.dart';
import 'package:ngx_next/src/service_worker/worker/driver.dart';
import 'package:ngx_next/src/service_worker/worker/scope.dart';
import 'package:ngx_next/src/service_worker/worker/testing/clients.dart';
import 'package:ngx_next/src/service_worker/worker/testing/fetch.dart';
import 'package:ngx_next/src/service_worker/worker/testing/scope.dart';
import 'package:test/test.dart';

import 'happy_fixtures.dart';

/// The `latestHash` of [driver] (Angular's `driver['latestHash']`).
Future<String?> _latestHash(Driver driver) async => (await driver.debugState()).latestHash;

/// The `(message, context)` pairs logged by [driver] after the first [from]
/// messages (what a `spyOn(driver.debugger, 'log')` installed at that point
/// would have recorded).
List<(String, String)> _loggedSince(Driver driver, int from) =>
    [for (final msg in driver.debugger.messages.skip(from)) (msg.value, msg.context)];

/// The shown notifications as plain maps (records holding maps do not
/// compare structurally).
List<Map<String, Object?>> _notifications(SwTestHarness scope) =>
    [for (final n in scope.notifications) {'title': n.title, 'options': n.options}];

Map<String, Object?> _message(SwTestHarness scope, String clientId, int index) =>
    (scope.clients.getMock(clientId)!.messages[index]! as Map).cast<String, Object?>();

void main() {
  group('Driver', () {
    late SwTestHarness scope;
    late Driver driver;

    setUp(() {
      resetServers();

      scope = SwTestHarnessBuilder().withServerState(server).build();
      driver = Driver(scope, scope, CacheDatabase(scope));
    });

    test('activates without waiting', () async {
      final skippedWaiting = await scope.startup(true);
      expect(skippedWaiting, isTrue);
    });

    test('claims all clients, after activation', () async {
      await scope.startup(true);
      expect(scope.clients.claimCount, 1);
    });

    test('initializes prefetched content correctly, after activation', () async {
      // Automatically advance time to trigger idle tasks as they are added.
      scope.autoAdvanceTime = true;
      await scope.startup(true);
      await scope.resolveSelfMessages();
      scope.autoAdvanceTime = false;

      server.assertSawRequestFor('/ngsw.json');
      server.assertSawRequestFor('/foo.txt');
      server.assertSawRequestFor('/bar.txt');
      server.assertSawRequestFor('/redirected.txt');
      server.assertSawRequestFor('/redirect-target.txt');
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      expect(await makeRequest(scope, '/bar.txt'), 'this is bar');
      server.assertNoOtherRequests();
    });

    test('initializes prefetched content correctly, after a request kicks it off', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;
      server.assertSawRequestFor('/ngsw.json');
      server.assertSawRequestFor('/foo.txt');
      server.assertSawRequestFor('/bar.txt');
      server.assertSawRequestFor('/redirected.txt');
      server.assertSawRequestFor('/redirect-target.txt');
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      expect(await makeRequest(scope, '/bar.txt'), 'this is bar');
      server.assertNoOtherRequests();
    });

    test('initializes the service worker on fetch if it has not yet been initialized', () async {
      // Driver is initially uninitialized.
      expect(driver.initialized, isNull);
      expect(await _latestHash(driver), isNull);

      // Making a request initializes the driver (fetches assets).
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      expect(await _latestHash(driver), isA<String>());
      server.assertSawRequestFor('/ngsw.json');
      server.assertSawRequestFor('/foo.txt');
      server.assertSawRequestFor('/bar.txt');
      server.assertSawRequestFor('/redirected.txt');
      server.assertSawRequestFor('/redirect-target.txt');

      // Once initialized, cached resources are served without network requests.
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      expect(await makeRequest(scope, '/bar.txt'), 'this is bar');
      server.assertNoOtherRequests();
    });

    test('initializes the service worker on message if it has not yet been initialized', () async {
      // Driver is initially uninitialized.
      expect(driver.initialized, isNull);
      expect(await _latestHash(driver), isNull);

      // Pushing a message initializes the driver (fetches assets).
      unawaited(scope.handleMessage({'action': 'foo'}, 'someClient'));
      await Future<void>.delayed(Duration.zero); // Wait for async operations to complete.
      expect(await _latestHash(driver), isA<String>());
      server.assertSawRequestFor('/ngsw.json');
      server.assertSawRequestFor('/foo.txt');
      server.assertSawRequestFor('/bar.txt');
      server.assertSawRequestFor('/redirected.txt');
      server.assertSawRequestFor('/redirect-target.txt');

      // Once initialized, pushed messages are handled without re-initializing.
      await scope.handleMessage({'action': 'bar'}, 'someClient');
      server.assertNoOtherRequests();

      // Once initialized, cached resources are served without network requests.
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      expect(await makeRequest(scope, '/bar.txt'), 'this is bar');
      server.assertNoOtherRequests();
    });

    test('handles non-relative URLs', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;
      server.clearRequests();
      expect(await makeRequest(scope, 'http://localhost/foo.txt'), 'this is foo');
      server.assertNoOtherRequests();
    });

    test('handles actual errors from the browser', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;
      server.clearRequests();

      final (resPromise, done) = scope.handleFetch(MockRequest('/error.txt'), 'default');
      await done;
      final res = (await resPromise)!;
      expect(res.status, 504);
      expect(res.statusText, 'Gateway Timeout');
    });

    test('handles redirected responses', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;
      server.clearRequests();
      expect(await makeRequest(scope, '/redirected.txt'), 'this was a redirect');
      server.assertNoOtherRequests();
    });

    test('caches lazy content on-request', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;
      server.clearRequests();
      expect(await makeRequest(scope, '/baz.txt'), 'this is baz');
      server.assertSawRequestFor('/baz.txt');
      server.assertNoOtherRequests();
      expect(await makeRequest(scope, '/baz.txt'), 'this is baz');
      server.assertNoOtherRequests();
      expect(await makeRequest(scope, '/qux.txt'), 'this is qux');
      server.assertSawRequestFor('/qux.txt');
      server.assertNoOtherRequests();
    });

    test('updates to new content when requested', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;

      final client = scope.clients.getMock('default')!;
      expect(client.messages, isEmpty);

      scope.updateServerState(serverUpdate);
      expect(await driver.checkForUpdate(), isTrue);
      serverUpdate.assertSawRequestFor('/ngsw.json');
      serverUpdate.assertSawRequestFor('/foo.txt');
      serverUpdate.assertSawRequestFor('/redirected.txt');
      serverUpdate.assertSawRequestFor('/redirect-target.txt');
      serverUpdate.assertNoOtherRequests();

      expect(client.messages, [
        {
          'type': 'VERSION_DETECTED',
          'version': {
            'hash': manifestUpdateHash,
            'appData': {'version': 'update'},
          },
        },
        {
          'type': 'VERSION_READY',
          'currentVersion': {
            'hash': manifestHash,
            'appData': {'version': 'original'},
          },
          'latestVersion': {
            'hash': manifestUpdateHash,
            'appData': {'version': 'update'},
          },
        },
      ]);

      // Default client is still on the old version of the app.
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');

      // Sending a new client id should result in the updated version being returned.
      expect(await makeRequest(scope, '/foo.txt', 'new'), 'this is foo v2');

      // Of course, the old version should still work.
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');

      expect(await makeRequest(scope, '/bar.txt'), 'this is bar');
      serverUpdate.assertNoOtherRequests();
    });

    test('detects new version even if only `manifest.timestamp` is different', () async {
      expect(await makeRequest(scope, '/foo.txt', 'newClient'), 'this is foo');
      await driver.initialized;

      scope.updateServerState(serverUpdate);
      expect(await driver.checkForUpdate(), isTrue);
      expect(await makeRequest(scope, '/foo.txt', 'newerClient'), 'this is foo v2');

      scope.updateServerState(serverRollback);
      expect(await driver.checkForUpdate(), isTrue);
      expect(await makeRequest(scope, '/foo.txt', 'newestClient'), 'this is foo');
    });

    test('updates a specific client to new content on request', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;

      final client = scope.clients.getMock('default')!;
      expect(client.messages, isEmpty);

      scope.updateServerState(serverUpdate);
      expect(await driver.checkForUpdate(), isTrue);
      serverUpdate.clearRequests();
      await driver.updateClient(client);

      expect(client.messages, [
        {
          'type': 'VERSION_DETECTED',
          'version': {
            'hash': manifestUpdateHash,
            'appData': {'version': 'update'},
          },
        },
        {
          'type': 'VERSION_READY',
          'currentVersion': {
            'hash': manifestHash,
            'appData': {'version': 'original'},
          },
          'latestVersion': {
            'hash': manifestUpdateHash,
            'appData': {'version': 'update'},
          },
        },
      ]);

      expect(await makeRequest(scope, '/foo.txt'), 'this is foo v2');
    });

    test('returns old content for worker initialized from old version', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      expect(await makeRequest(scope, '/baz.txt'), 'this is baz');
      await driver.initialized;

      final client = scope.clients.getMock('default')!;
      expect(client.messages, isEmpty);

      scope.updateServerState(serverUpdate);
      expect(await driver.checkForUpdate(), isTrue);

      // Worker request came from default client, old version should be served
      expect(await makeWorkerRequest(scope, '/foo.txt'), 'this is foo');
      // Worker has been initialized from default client, further requests from worker should be served from old version
      expect(await makeRequest(scope, '/foo.txt', 'worker'), 'this is foo');
      expect(await makeRequest(scope, '/baz.txt', 'worker'), 'this is baz');
    });

    test('handles empty client ID', () async {
      // Initialize the SW.
      expect(await makeNavigationRequest(scope, '/foo/file1', ''), 'this is foo');
      await driver.initialized;

      // Update to a new version.
      scope.updateServerState(serverUpdate);
      expect(await driver.checkForUpdate(), isTrue);

      // Correctly handle navigation requests, even if `clientId` is null/empty.
      expect(await makeNavigationRequest(scope, '/foo/file1', ''), 'this is foo v2');
    });

    test('checks for updates on restart', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;

      scope = SwTestHarnessBuilder().withCacheState(scope.mockCaches.dehydrate()).withServerState(serverUpdate).build();
      driver = Driver(scope, scope, CacheDatabase(scope));
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;
      serverUpdate.assertNoOtherRequests();

      scope.advance(12000);
      await driver.idle.empty;

      serverUpdate.assertSawRequestFor('/ngsw.json');
      serverUpdate.assertSawRequestFor('/foo.txt');
      serverUpdate.assertSawRequestFor('/redirected.txt');
      serverUpdate.assertSawRequestFor('/redirect-target.txt');
      serverUpdate.assertNoOtherRequests();
    });

    test('checks for updates on navigation', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;
      server.clearRequests();

      expect(await makeNavigationRequest(scope, '/foo.txt'), 'this is foo');

      scope.advance(12000);
      await driver.idle.empty;

      server.assertSawRequestFor('/ngsw.json');
    });

    test('does not make concurrent checks for updates on navigation', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;
      server.clearRequests();

      expect(await makeNavigationRequest(scope, '/foo.txt'), 'this is foo');

      expect(await makeNavigationRequest(scope, '/foo.txt'), 'this is foo');

      scope.advance(12000);
      await driver.idle.empty;

      server.assertSawRequestFor('/ngsw.json');
      server.assertNoOtherRequests();
    });

    test('preserves multiple client assignments across restarts', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;

      scope.updateServerState(serverUpdate);
      expect(await driver.checkForUpdate(), isTrue);
      expect(await makeRequest(scope, '/foo.txt', 'new'), 'this is foo v2');
      serverUpdate.clearRequests();

      scope = SwTestHarnessBuilder().withCacheState(scope.mockCaches.dehydrate()).withServerState(serverUpdate).build();
      driver = Driver(scope, scope, CacheDatabase(scope));

      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      expect(await makeRequest(scope, '/foo.txt', 'new'), 'this is foo v2');
      serverUpdate.assertNoOtherRequests();
    });

    test('updates when refreshed', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;

      final client = scope.clients.getMock('default')!;

      scope.updateServerState(serverUpdate);
      expect(await driver.checkForUpdate(), isTrue);
      serverUpdate.clearRequests();

      expect(await makeNavigationRequest(scope, '/file1'), 'this is foo v2');

      expect(client.messages, [
        {
          'type': 'VERSION_DETECTED',
          'version': {
            'hash': manifestUpdateHash,
            'appData': {'version': 'update'},
          },
        },
        {
          'type': 'VERSION_READY',
          'currentVersion': {
            'hash': manifestHash,
            'appData': {'version': 'original'},
          },
          'latestVersion': {
            'hash': manifestUpdateHash,
            'appData': {'version': 'update'},
          },
        },
      ]);
      serverUpdate.assertNoOtherRequests();
    });

    test('sends a notification message after finding the same version on the server and installed', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;

      final client = scope.clients.getMock('default')!;

      expect(await driver.checkForUpdate(), isFalse);
      serverUpdate.clearRequests();

      expect(client.messages, [
        {
          'type': 'NO_NEW_VERSION_DETECTED',
          'version': {
            'hash': manifestHash,
            'appData': {'version': 'original'},
          },
        },
      ]);
      serverUpdate.assertNoOtherRequests();
    });

    test('cleans up properly when manually requested', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;

      scope.updateServerState(serverUpdate);
      expect(await driver.checkForUpdate(), isTrue);
      serverUpdate.clearRequests();

      expect(await makeRequest(scope, '/foo.txt', 'new'), 'this is foo v2');

      // Delete the default client.
      scope.clients.remove('default');

      // After this, the old version should no longer be cached.
      await driver.cleanupCaches();
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo v2');

      serverUpdate.assertNoOtherRequests();
    });

    test('cleans up properly on restart', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;

      scope = SwTestHarnessBuilder().withCacheState(scope.mockCaches.dehydrate()).withServerState(serverUpdate).build();
      driver = Driver(scope, scope, CacheDatabase(scope));
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;
      serverUpdate.assertNoOtherRequests();

      var keys = await scope.caches.keys();
      var hasOriginalCaches = keys.any((name) => name.startsWith('$manifestHash:'));
      expect(hasOriginalCaches, isTrue);

      scope.clients.remove('default');

      scope.advance(12000);
      await driver.idle.empty;
      serverUpdate.clearRequests();

      driver = Driver(scope, scope, CacheDatabase(scope));
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo v2');

      keys = await scope.caches.keys();
      hasOriginalCaches = keys.any((name) => name.startsWith('$manifestHash:'));
      expect(hasOriginalCaches, isFalse);
    });

    test('cleans up properly when failing to load stored state', () async {
      // Initialize the SW and cache the original app-version.
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;

      // Update and cache the updated app-version.
      scope.updateServerState(serverUpdate);
      expect(await driver.checkForUpdate(), isTrue);
      expect(await makeRequest(scope, '/foo.txt', 'newClient'), 'this is foo v2');

      // Verify both app-versions are stored in the cache.
      var cacheNames = await scope.caches.keys();
      var hasOriginalVersion = cacheNames.any((name) => name.startsWith('$manifestHash:'));
      var hasUpdatedVersion = cacheNames.any((name) => name.startsWith('$manifestUpdateHash:'));
      expect(hasOriginalVersion, isTrue, reason: 'Has caches for original version');
      expect(hasUpdatedVersion, isTrue, reason: 'Has caches for updated version');

      // Simulate failing to load the stored state (and thus starting from an empty state).
      unawaited(scope.caches.delete('db:control'));
      driver = Driver(scope, scope, CacheDatabase(scope));

      expect(await makeRequest(scope, '/foo.txt'), 'this is foo v2');
      await driver.initialized;

      // Verify that the caches for the obsolete original version are cleaned up.
      // await driver.cleanupCaches();
      scope.advance(6000);
      await driver.idle.empty;

      cacheNames = await scope.caches.keys();
      hasOriginalVersion = cacheNames.any((name) => name.startsWith('$manifestHash:'));
      hasUpdatedVersion = cacheNames.any((name) => name.startsWith('$manifestUpdateHash:'));
      expect(hasOriginalVersion, isFalse, reason: 'Has caches for original version');
      expect(hasUpdatedVersion, isTrue, reason: 'Has caches for updated version');
    });

    test('shows notifications for push notifications', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;
      await scope.handlePush({
        'notification': {
          'title': 'This is a test',
          'body': 'Test body',
        },
      });
      expect(_notifications(scope), [
        {
          'title': 'This is a test',
          'options': {'title': 'This is a test', 'body': 'Test body'},
        },
      ]);
      expect(scope.clients.getMock('default')!.messages, [
        {
          'type': 'PUSH',
          'data': {
            'notification': {
              'title': 'This is a test',
              'body': 'Test body',
            },
          },
        },
      ]);
    });

    group('notification click events', () {
      test('broadcasts notification click events with action', () async {
        expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
        await driver.initialized;
        await scope.handleClick(
          {'title': 'This is a test with action', 'body': 'Test body with action'},
          'button',
        );
        final message = _message(scope, 'default', 0);
        final data = message['data']! as Map;
        final notification = data['notification']! as Map;

        expect(message['type'], 'NOTIFICATION_CLICK');
        expect(data['action'], 'button');
        expect(notification['title'], 'This is a test with action');
        expect(notification['body'], 'Test body with action');
      });

      test('broadcasts notification click events without action', () async {
        expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
        await driver.initialized;
        await scope.handleClick({
          'title': 'This is a test without action',
          'body': 'Test body without action',
        });
        final message = _message(scope, 'default', 0);
        final data = message['data']! as Map;
        final notification = data['notification']! as Map;

        expect(message['type'], 'NOTIFICATION_CLICK');
        expect(data['action'], '');
        expect(notification['title'], 'This is a test without action');
        expect(notification['body'], 'Test body without action');
      });

      group('Client interactions', () {
        group('`openWindow` operation', () {
          test('opens a new client window at url', () async {
            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');

            const url = 'foo';

            await driver.initialized;
            await scope.handleClick(
              {
                'title': 'This is a test with url',
                'body': 'Test body with url',
                'data': {
                  'onActionClick': {
                    'foo': {'operation': 'openWindow', 'url': url},
                  },
                },
              },
              'foo',
            );
            expect(scope.clients.openedWindows, contains('${scope.registration.scope}$url'));
          });

          test('opens a new client window with `/` when no `url`', () async {
            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');

            await driver.initialized;
            await scope.handleClick(
              {
                'title': 'This is a test without url',
                'body': 'Test body without url',
                'data': {
                  'onActionClick': {
                    'foo': {'operation': 'openWindow'},
                  },
                },
              },
              'foo',
            );
            expect(scope.clients.openedWindows, contains(scope.registration.scope));
          });
        });

        group('`focusLastFocusedOrOpen` operation', () {
          test('focuses last client keeping previous url', () async {
            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');

            scope.clients.add('fooBar', 'http://localhost/unique', 'window');
            final mockClient = scope.clients.getMock('fooBar')! as MockWindowClient;
            const url = 'foo';

            expect(mockClient.url, 'http://localhost/unique');
            expect(mockClient.focused, isFalse);

            await driver.initialized;
            await scope.handleClick(
              {
                'title': 'This is a test with operation focusLastFocusedOrOpen',
                'body': 'Test body with operation focusLastFocusedOrOpen',
                'data': {
                  'onActionClick': {
                    'foo': {'operation': 'focusLastFocusedOrOpen', 'url': url},
                  },
                },
              },
              'foo',
            );
            expect(mockClient.url, 'http://localhost/unique');
            expect(mockClient.focused, isTrue);
          });

          test('falls back to openWindow at url when no last client to focus', () async {
            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
            scope.clients.matchAllOverride = ({String? type}) async => [];
            const url = 'foo';

            await driver.initialized;
            await scope.handleClick(
              {
                'title': 'This is a test with operation focusLastFocusedOrOpen',
                'body': 'Test body with operation focusLastFocusedOrOpen',
                'data': {
                  'onActionClick': {
                    'foo': {'operation': 'focusLastFocusedOrOpen', 'url': url},
                  },
                },
              },
              'foo',
            );
            expect(scope.clients.openedWindows, contains('${scope.registration.scope}$url'));
          });

          test('falls back to openWindow at `/` when no last client and no `url`', () async {
            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
            scope.clients.matchAllOverride = ({String? type}) async => [];

            await driver.initialized;
            await scope.handleClick(
              {
                'title': 'This is a test with operation focusLastFocusedOrOpen',
                'body': 'Test body with operation focusLastFocusedOrOpen',
                'data': {
                  'onActionClick': {
                    'foo': {'operation': 'focusLastFocusedOrOpen'},
                  },
                },
              },
              'foo',
            );
            expect(scope.clients.openedWindows, contains(scope.registration.scope));
          });
        });

        group('`navigateLastFocusedOrOpen` operation', () {
          test('navigates last client to `url`', () async {
            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');

            scope.clients.add('fooBar', 'http://localhost/unique', 'window');
            final mockClient = scope.clients.getMock('fooBar')! as MockWindowClient;
            const url = 'foo';

            expect(mockClient.url, 'http://localhost/unique');
            expect(mockClient.focused, isFalse);

            await driver.initialized;
            await scope.handleClick(
              {
                'title': 'This is a test with operation navigateLastFocusedOrOpen',
                'body': 'Test body with operation navigateLastFocusedOrOpen',
                'data': {
                  'onActionClick': {
                    'foo': {'operation': 'navigateLastFocusedOrOpen', 'url': url},
                  },
                },
              },
              'foo',
            );
            expect(mockClient.url, '${scope.registration.scope}$url');
            expect(mockClient.focused, isTrue);
          });

          test('navigates last client to `/` if no `url`', () async {
            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');

            scope.clients.add('fooBar', 'http://localhost/unique', 'window');
            final mockClient = scope.clients.getMock('fooBar')! as MockWindowClient;

            expect(mockClient.url, 'http://localhost/unique');
            expect(mockClient.focused, isFalse);

            await driver.initialized;
            await scope.handleClick(
              {
                'title': 'This is a test with operation navigateLastFocusedOrOpen',
                'body': 'Test body with operation navigateLastFocusedOrOpen',
                'data': {
                  'onActionClick': {
                    'foo': {'operation': 'navigateLastFocusedOrOpen'},
                  },
                },
              },
              'foo',
            );
            expect(mockClient.url, scope.registration.scope);
            expect(mockClient.focused, isTrue);
          });

          test('falls back to openWindow at url when no last client to focus', () async {
            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
            scope.clients.matchAllOverride = ({String? type}) async => [];
            const url = 'foo';

            await driver.initialized;
            await scope.handleClick(
              {
                'title': 'This is a test with operation navigateLastFocusedOrOpen',
                'body': 'Test body with operation navigateLastFocusedOrOpen',
                'data': {
                  'onActionClick': {
                    'foo': {'operation': 'navigateLastFocusedOrOpen', 'url': url},
                  },
                },
              },
              'foo',
            );
            expect(scope.clients.openedWindows, contains('${scope.registration.scope}$url'));
          });

          test('falls back to openWindow at `/` when no last client and no `url`', () async {
            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
            scope.clients.matchAllOverride = ({String? type}) async => [];

            await driver.initialized;
            await scope.handleClick(
              {
                'title': 'This is a test with operation navigateLastFocusedOrOpen',
                'body': 'Test body with operation navigateLastFocusedOrOpen',
                'data': {
                  'onActionClick': {
                    'foo': {'operation': 'navigateLastFocusedOrOpen'},
                  },
                },
              },
              'foo',
            );
            expect(scope.clients.openedWindows, contains(scope.registration.scope));
          });
        });

        group('`sendRequest` operation', () {
          test('sends a GET request to the specified URL', () async {
            // Initialize the SW.
            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
            await driver.initialized;
            server.clearRequests();

            // Trigger a `notificationlick` event.
            const url = '/some/url';
            await scope.handleClick(
              {
                'title': 'Test notification',
                'body': 'This is a test notifiction.',
                'data': {
                  'onActionClick': {
                    'foo': {'operation': 'sendRequest', 'url': url},
                  },
                },
              },
              'foo',
            );

            // Expect request to the server.
            server.assertSawRequestFor('/some/url');
          });

          test('falls back to sending a request to `/` when no URL is specified', () async {
            // Initialize the SW.
            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
            await driver.initialized;
            server.clearRequests();

            // Trigger a `notificationlick` event.
            await scope.handleClick(
              {
                'title': 'Test notification',
                'body': 'This is a test notifiction.',
                'data': {
                  'onActionClick': {
                    'bar': {'operation': 'sendRequest'},
                  },
                },
              },
              'bar',
            );

            // Expect request to the server.
            server.assertSawRequestFor('/');
          });
        });

        group('No matching onActionClick field', () {
          test('no client interaction', () async {
            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');

            await driver.initialized;
            await scope.handleClick(
              {
                'title': 'This is a test without onActionClick field',
                'body': 'Test body without onActionClick field',
                'data': {
                  'onActionClick': {
                    'fooz': {'operation': 'focusLastFocusedOrOpen', 'url': 'fooz'},
                  },
                },
              },
              'foo',
            );
            expect(scope.clients.openedWindows, isEmpty);
          });
        });

        group('no action', () {
          test('uses onActionClick default when no specific action is clicked', () async {
            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
            const url = 'fooz';

            await driver.initialized;
            await scope.handleClick(
              {
                'title': 'This is a test without action',
                'body': 'Test body without action',
                'data': {
                  'onActionClick': {
                    'default': {'operation': 'openWindow', 'url': url},
                  },
                },
              },
              '',
            );
            expect(scope.clients.openedWindows, contains('${scope.registration.scope}$url'));
          });

          group('no onActionClick default', () {
            test('has no client interaction', () async {
              expect(await makeRequest(scope, '/foo.txt'), 'this is foo');

              await driver.initialized;
              await scope.handleClick({
                'title': 'This is a test without action',
                'body': 'Test body without action',
              });
              expect(scope.clients.openedWindows, isEmpty);
            });
          });
        });

        group('no onActionClick field', () {
          test('has no client interaction', () async {
            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');

            await driver.initialized;
            await scope.handleClick({
              'title': 'This is a test without action',
              'body': 'Test body without action',
              'data': <String, Object?>{},
            });
            await scope.handleClick(
              {'title': 'This is a test with an action', 'body': 'Test body with an action', 'data': <String, Object?>{}},
              'someAction',
            );
            expect(scope.clients.openedWindows, isEmpty);
          });
        });

        group('URL resolution', () {
          test('should resolve relative to service worker scope', () async {
            scope.registration.scope = 'http://localhost/foo/bar/';

            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');

            await driver.initialized;
            await scope.handleClick(
              {
                'title': 'This is a test with a relative url',
                'body': 'Test body with a relative url',
                'data': {
                  'onActionClick': {
                    'foo': {'operation': 'openWindow', 'url': 'baz/qux'},
                  },
                },
              },
              'foo',
            );
            expect(scope.clients.openedWindows, contains('http://localhost/foo/bar/baz/qux'));
          });

          test('should resolve with an absolute path', () async {
            scope.registration.scope = 'http://localhost/foo/bar/';

            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');

            await driver.initialized;
            await scope.handleClick(
              {
                'title': 'This is a test with an absolute path url',
                'body': 'Test body with an absolute path url',
                'data': {
                  'onActionClick': {
                    'foo': {'operation': 'openWindow', 'url': '/baz/qux'},
                  },
                },
              },
              'foo',
            );
            expect(scope.clients.openedWindows, contains('http://localhost/baz/qux'));
          });

          test('should resolve other origins', () async {
            scope.registration.scope = 'http://localhost/foo/bar/';

            expect(await makeRequest(scope, '/foo.txt'), 'this is foo');

            await driver.initialized;
            await scope.handleClick(
              {
                'title': 'This is a test with external origin',
                'body': 'Test body with external origin',
                'data': {
                  'onActionClick': {
                    'foo': {'operation': 'openWindow', 'url': 'http://other.host/baz/qux'},
                  },
                },
              },
              'foo',
            );
            expect(scope.clients.openedWindows, contains('http://other.host/baz/qux'));
          });
        });
      });
    });

    group('messageerror events', () {
      test('logs message deserialization errors', () async {
        await driver.initialized;

        final logged = driver.debugger.messages.length;

        unawaited(scope.handleMessageError('someClient'));

        expect(
          _loggedSince(driver, logged),
          contains(('Message error occurred - data could not be deserialized', 'Driver.onMessageError(origin: )')),
        );
      });
    });

    group('unhandledrejection events', () {
      test('logs unhandled promise rejection errors', () async {
        await driver.initialized;

        final logged = driver.debugger.messages.length;

        // To drain the microtask queue (and process all rejections)
        await Future<void>.delayed(Duration.zero);

        scope.handleUnhandledRejection('Test rejection reason');

        expect(
          _loggedSince(driver, logged),
          contains(('Unhandled promise rejection occurred', 'Driver.onUnhandledRejection(reason: Test rejection reason)')),
        );
      });
    });

    group('notification close events', () {
      test('broadcasts notification close events', () async {
        expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
        const notification = {'title': 'This is a test with action', 'body': 'Test body with action'};
        await driver.initialized;
        await scope.handleClick(
          {'title': 'This is a test with action', 'body': 'Test body with action'},
          'button',
        );
        await scope.handleClose(notification, '');

        final messages = scope.clients.getMock('default')!.messages;

        expect(messages, [
          {
            'type': 'NOTIFICATION_CLICK',
            'data': {
              'action': 'button',
              'notification': {
                'title': notification['title'],
                'body': notification['body'],
              },
            },
          },
          {
            'type': 'NOTIFICATION_CLOSE',
            'data': {
              'action': '',
              'notification': {
                'title': notification['title'],
                'body': notification['body'],
              },
            },
          },
        ]);
      });
    });

    test('prefetches updates to lazy cache when set', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;

      // Fetch some files from the `lazy_prefetch` asset group.
      expect(await makeRequest(scope, '/quux.txt'), 'this is quux');
      expect(await makeRequest(scope, '/lazy/unchanged1.txt'), 'this is unchanged (1)');

      // Install update.
      scope.updateServerState(serverUpdate);
      expect(await driver.checkForUpdate(), isTrue);

      // Previously requested and changed: Fetch from network.
      serverUpdate.assertSawRequestFor('/quux.txt');
      // Never requested and changed: Don't fetch.
      serverUpdate.assertNoRequestFor('/quuux.txt');
      // Previously requested and unchanged: Fetch from cache.
      serverUpdate.assertNoRequestFor('/lazy/unchanged1.txt');
      // Never requested and unchanged: Don't fetch.
      serverUpdate.assertNoRequestFor('/lazy/unchanged2.txt');

      serverUpdate.clearRequests();

      // Update client.
      await driver.updateClient((await scope.clients.get('default'))!);

      // Already cached.
      expect(await makeRequest(scope, '/quux.txt'), 'this is quux v2');
      serverUpdate.assertNoOtherRequests();

      // Not cached: Fetch from network.
      expect(await makeRequest(scope, '/quuux.txt'), 'this is quuux v2');
      serverUpdate.assertSawRequestFor('/quuux.txt');

      // Already cached (copied from old cache).
      expect(await makeRequest(scope, '/lazy/unchanged1.txt'), 'this is unchanged (1)');
      serverUpdate.assertNoOtherRequests();

      // Not cached: Fetch from network.
      expect(await makeRequest(scope, '/lazy/unchanged2.txt'), 'this is unchanged (2)');
      serverUpdate.assertSawRequestFor('/lazy/unchanged2.txt');

      serverUpdate.assertNoOtherRequests();
    });

    test('bypasses the ServiceWorker on `ngsw-bypass` parameter', () async {
      // NOTE:
      // Requests that bypass the SW are not handled at all in the mock implementation of `scope`,
      // therefore no requests reach the server.

      await makeRequest(scope, '/some/url', 'default', const SwRequestInit(headers: {'ngsw-bypass': 'true'}));
      server.assertNoRequestFor('/some/url');

      await makeRequest(scope, '/some/url', 'default', const SwRequestInit(headers: {'ngsw-bypass': 'anything'}));
      server.assertNoRequestFor('/some/url');

      // Angular passes `null!` as the value; header values are strings (a
      // browser's `Headers` stores `null` as `'null'`), and only the presence
      // of the header matters.
      await makeRequest(scope, '/some/url', 'default', const SwRequestInit(headers: {'ngsw-bypass': 'null'}));
      server.assertNoRequestFor('/some/url');

      await makeRequest(scope, '/some/url', 'default', const SwRequestInit(headers: {'NGSW-bypass': 'upperCASE'}));
      server.assertNoRequestFor('/some/url');

      await makeRequest(scope, '/some/url', 'default', const SwRequestInit(headers: {'ngsw-bypasss': 'anything'}));
      server.assertSawRequestFor('/some/url');

      server.clearRequests();

      await makeRequest(scope, '/some/url?ngsw-bypass=true');
      server.assertNoRequestFor('/some/url');

      await makeRequest(scope, '/some/url?ngsw-bypasss=true');
      server.assertSawRequestFor('/some/url');

      server.clearRequests();

      await makeRequest(scope, '/some/url?ngsw-bypaSS=something');
      server.assertNoRequestFor('/some/url');

      await makeRequest(scope, '/some/url?testparam=test&ngsw-byPASS=anything');
      server.assertNoRequestFor('/some/url');

      await makeRequest(scope, '/some/url?testparam=test&angsw-byPASS=anything');
      server.assertSawRequestFor('/some/url');

      server.clearRequests();

      await makeRequest(
        scope,
        '/some/url&ngsw-bypass=true.txt?testparam=test&angsw-byPASS=anything',
      );
      server.assertSawRequestFor('/some/url&ngsw-bypass=true.txt');

      server.clearRequests();

      await makeRequest(scope, '/some/url&ngsw-bypass=true.txt');
      server.assertSawRequestFor('/some/url&ngsw-bypass=true.txt');

      server.clearRequests();

      await makeRequest(
        scope,
        '/some/url&ngsw-bypass=true.txt?testparam=test&ngSW-BYPASS=SOMETHING&testparam2=test',
      );
      server.assertNoRequestFor('/some/url&ngsw-bypass=true.txt');

      await makeRequest(scope, '/some/url?testparam=test&ngsw-bypass');
      server.assertNoRequestFor('/some/url');

      await makeRequest(scope, '/some/url?testparam=test&ngsw-bypass&testparam2');
      server.assertNoRequestFor('/some/url');

      await makeRequest(scope, '/some/url?ngsw-bypass&testparam2');
      server.assertNoRequestFor('/some/url');

      await makeRequest(scope, '/some/url?ngsw-bypass=&foo=ngsw-bypass');
      server.assertNoRequestFor('/some/url');

      await makeRequest(scope, '/some/url?ngsw-byapass&testparam2');
      server.assertSawRequestFor('/some/url');
    });

    test('unregisters when manifest 404s', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;

      scope.updateServerState(server404);
      expect(await driver.checkForUpdate(), isFalse);
      expect(scope.unregistered, isTrue);
      expect(await scope.caches.keys(), isEmpty);
    });

    test('does not unregister or change state when offline (i.e. manifest 504s)', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;
      server.online = false;

      expect(await driver.checkForUpdate(), isFalse);
      expect(driver.state, DriverReadyState.normal);
      expect(scope.unregistered, isFalse);
      expect(await scope.caches.keys(), isNotEmpty);
    });

    test('does not unregister or change state when status code is 503 (service unavailable)', () async {
      expect(await makeRequest(scope, '/foo.txt'), 'this is foo');
      await driver.initialized;
      server.fetchOverride = (req) async => MockResponse(
            null,
            status: 503,
            statusText: 'Service Unavailable',
          );

      expect(await driver.checkForUpdate(), isFalse);
      expect(driver.state, DriverReadyState.normal);
      expect(scope.unregistered, isFalse);
      expect(await scope.caches.keys(), isNotEmpty);
    });

    group('serving ngsw/state', () {
      test('should show debug info (when in NORMAL state)', () async {
        expect(
          await makeRequest(scope, '/ngsw/state'),
          matches(RegExp(r'^NGSW Debug Info:\n\nDriver version: .+\nDriver state: NORMAL')),
        );
      });

      test('should show debug info (when in EXISTING_CLIENTS_ONLY state)', () async {
        driver.state = DriverReadyState.existingClientsOnly;
        expect(
          await makeRequest(scope, '/ngsw/state'),
          matches(RegExp(r'^NGSW Debug Info:\n\nDriver version: .+\nDriver state: EXISTING_CLIENTS_ONLY')),
        );
      });

      test('should show debug info (when in SAFE_MODE state)', () async {
        driver.state = DriverReadyState.safeMode;
        expect(
          await makeRequest(scope, '/ngsw/state'),
          matches(RegExp(r'^NGSW Debug Info:\n\nDriver version: .+\nDriver state: SAFE_MODE')),
        );
      });

      test('should show debug info when the scope is not root', () async {
        final newScope = SwTestHarnessBuilder('http://localhost/foo/bar/').withServerState(server).build();
        Driver(newScope, newScope, CacheDatabase(newScope));

        expect(
          await makeRequest(newScope, '/foo/bar/ngsw/state'),
          matches(RegExp(r'^NGSW Debug Info:\n\nDriver version: .+\nDriver state: NORMAL')),
        );
      });
    });
  });
}
