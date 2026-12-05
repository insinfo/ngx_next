// Port of angular/packages/service-worker/test/comm_spec.ts.
//
// `TestBed` is an `EnvironmentInjector`; `navigator.serviceWorker` is the
// `SERVICE_WORKER_CONTAINER` token; Jasmine spies are the hooks of the
// mocks (`MockPushManager.subscribeCalls`,
// `MockPushSubscription.unsubscribeImpl`/`unsubscribeCount`).
import 'dart:async';
import 'dart:convert';

import 'package:ngx_next/src/common/errors.dart' show RuntimeError;
import 'package:ngx_next/src/core/application_ref.dart' show PLATFORM_ID;
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/service_worker/container.dart';
import 'package:ngx_next/src/service_worker/low_level.dart';
import 'package:ngx_next/src/service_worker/provider.dart';
import 'package:ngx_next/src/service_worker/push.dart';
import 'package:ngx_next/src/service_worker/testing/mock.dart';
import 'package:ngx_next/src/service_worker/update.dart';
import 'package:test/test.dart';

EnvironmentInjector _testBed(List<Object> providers) =>
    EnvironmentInjector(providers, Injector.nullInjector, scopes: const {'root'});

/// The providers of the `ngswCommChannelFactory` tests.
List<Object> _factoryProviders(String platformId, bool enabled, [SwContainer? container]) => [
      ValueProvider(PLATFORM_ID, platformId),
      ValueProvider(SwRegistrationOptions, SwRegistrationOptions(enabled: enabled)),
      const FactoryProvider(NgswCommChannel, ngswCommChannelFactory),
      ValueProvider(SERVICE_WORKER_CONTAINER, container),
    ];

/// Records the values of [stream] (a Jasmine spy subscribed to it).
class _Spy<T> {
  _Spy(Stream<T> stream) {
    sub = stream.listen((value) {
      calls.add(value);
      final next = _next;
      _next = Completer<void>();
      next.complete();
    });
  }
  late final StreamSubscription<T> sub;
  final List<T> calls = [];
  Completer<void> _next = Completer<void>();

  /// Completes on the next emission.
  Future<void> get nextEmit => _next.future;
}

void main() {
  late MockServiceWorkerContainer mock;
  late NgswCommChannel comm;

  setUp(() {
    mock = MockServiceWorkerContainer();
    comm = NgswCommChannel(mock);
  });

  group('NgswCommsChannel', () {
    test('can access the registration when it comes before subscription', () async {
      final mock = MockServiceWorkerContainer();
      final comm = NgswCommChannel(mock);

      mock.setupSw();

      await expectLater(comm.registration.first, completion(isA<MockServiceWorkerRegistration>()));
    });

    test('can access the registration when it comes after subscription', () async {
      final mock = MockServiceWorkerContainer();
      final comm = NgswCommChannel(mock);

      final reg = comm.registration.first;

      mock.setupSw();
      await expectLater(reg, completion(isA<MockServiceWorkerRegistration>()));
    });
  });

  group('ngswCommChannelFactory', () {
    group('server', () {
      test('gives disabled NgswCommChannel for platform-server', () {
        final testBed = _testBed(_factoryProviders('server', true, mock));
        expect(testBed.get<NgswCommChannel>(NgswCommChannel).isEnabled, false);
      });
    });

    test("gives disabled NgswCommChannel when 'enabled' option is false", () {
      final testBed = _testBed(_factoryProviders('browser', false, mock));
      expect(testBed.get<NgswCommChannel>(NgswCommChannel).isEnabled, false);
    });

    test('gives disabled NgswCommChannel when navigator.serviceWorker is undefined', () {
      final testBed = _testBed(_factoryProviders('browser', true));
      expect(testBed.get<NgswCommChannel>(NgswCommChannel).isEnabled, false);
    });

    test('gives disabled NgswCommChannel when navigator.serviceWorker is undefined (default container on the VM)', () {
      final testBed = _testBed([
        const ValueProvider(PLATFORM_ID, 'browser'),
        const ValueProvider(SwRegistrationOptions, SwRegistrationOptions(enabled: true)),
        const FactoryProvider(NgswCommChannel, ngswCommChannelFactory),
      ]);
      expect(testBed.get<NgswCommChannel>(NgswCommChannel).isEnabled, false);
    });

    test('gives enabled NgswCommChannel when browser supports SW and enabled option is true', () {
      final testBed = _testBed(_factoryProviders('browser', true, mock));
      expect(testBed.get<NgswCommChannel>(NgswCommChannel).isEnabled, true);
    });
  });

  group('SwPush', () {
    late SwPush push;

    setUp(() {
      push = SwPush(comm);
      mock.setupSw();
    });

    tearDown(() {
      MockPushSubscription.resetUnsubscribe();
      MockPushSubscription.unsubscribeCount = 0;
    });

    test('is injectable', () {
      final testBed = _testBed([swPushInjectableDef, ValueProvider(NgswCommChannel, comm)]);
      expect(() => testBed.get<SwPush>(SwPush), returnsNormally);
    });

    group('requestSubscription()', () {
      test('returns a promise that resolves to the subscription', () async {
        final promise = push.requestSubscription(serverPublicKey: 'test');
        expect(promise, isA<Future<SwPushSubscription>>());

        final sub = await promise;
        expect(sub, isA<MockPushSubscription>());
      });

      test('calls `PushManager.subscribe()` (with appropriate options)', () async {
        String decode(List<int> charCodeArr) => String.fromCharCodes(charCodeArr);

        // atob('c3ViamVjdHM/') === 'subjects?'
        const serverPublicKey = 'c3ViamVjdHM_';
        const appServerKeyStr = 'subjects?';

        final pushManager = mock.mockRegistration!.pushManager;
        await push.requestSubscription(serverPublicKey: serverPublicKey);

        expect(pushManager.subscribeCalls, hasLength(1));
        final options = pushManager.subscribeCalls.first;
        expect(options.userVisibleOnly, true);
        expect(options.applicationServerKey, isNotNull);

        final actualAppServerKeyStr = decode(options.applicationServerKey!);
        expect(actualAppServerKeyStr, appServerKeyStr);
      });

      test('emits the new `PushSubscription` on `SwPush.subscription`', () async {
        final subscriptionSpy = _Spy(push.subscription);
        final sub = await push.requestSubscription(serverPublicKey: 'test');

        expect(subscriptionSpy.calls, contains(sub));
      });
    });

    group('unsubscribe()', () {
      test('rejects if currently not subscribed to push notifications', () async {
        await expectLater(
          push.unsubscribe(),
          throwsA(isA<RuntimeError>()
              .having((e) => e.toString(), 'message', contains('Not subscribed to push notifications.'))),
        );
      });

      test('calls `PushSubscription.unsubscribe()`', () async {
        await push.requestSubscription(serverPublicKey: 'test');
        await push.unsubscribe();

        expect(MockPushSubscription.unsubscribeCount, 1);
      });

      test('rejects if `PushSubscription.unsubscribe()` fails', () async {
        MockPushSubscription.unsubscribeImpl = () => throw StateError('foo');

        await push.requestSubscription(serverPublicKey: 'test');
        await expectLater(push.unsubscribe(), throwsA(isA<StateError>().having((e) => e.message, 'message', 'foo')));
      });

      test('rejects if `PushSubscription.unsubscribe()` returns false', () async {
        MockPushSubscription.unsubscribeImpl = () => Future.value(false);

        await push.requestSubscription(serverPublicKey: 'test');
        await expectLater(
          push.unsubscribe(),
          throwsA(isA<RuntimeError>().having((e) => e.toString(), 'message', contains('Unsubscribe failed!'))),
        );
      });

      test('emits `null` on `SwPush.subscription`', () async {
        final subscriptionSpy = _Spy(push.subscription);

        await push.requestSubscription(serverPublicKey: 'test');
        await push.unsubscribe();

        expect(subscriptionSpy.calls, contains(null));
      });

      test('does not emit on `SwPush.subscription` on failure', () async {
        final subscriptionSpy = _Spy(push.subscription);
        final initialSubEmit = subscriptionSpy.nextEmit;

        await initialSubEmit;
        subscriptionSpy.calls.clear();

        // Error due to no subscription.
        await push.unsubscribe().catchError((_) {});
        expect(subscriptionSpy.calls, isEmpty);

        // Subscribe.
        await push.requestSubscription(serverPublicKey: 'test');
        subscriptionSpy.calls.clear();

        // Error due to `PushSubscription.unsubscribe()` error.
        MockPushSubscription.unsubscribeImpl = () => throw StateError('foo');
        await push.unsubscribe().catchError((_) {});
        expect(subscriptionSpy.calls, isEmpty);

        // Error due to `PushSubscription.unsubscribe()` failure.
        MockPushSubscription.unsubscribeImpl = () => Future.value(false);
        await push.unsubscribe().catchError((_) {});
        expect(subscriptionSpy.calls, isEmpty);
      });
    });

    group('messages', () {
      test('receives push messages', () {
        void sendMessage(String type, String message) => mock.sendMessage({
              'type': type,
              'data': {'message': message},
            });

        final receivedMessages = <String>[];
        push.messages.listen((msg) => receivedMessages.add((msg! as Map)['message'] as String));

        sendMessage('PUSH', 'this was a push message');
        sendMessage('NOTPUSH', 'this was not a push message');
        sendMessage('PUSH', 'this was a push message too');
        sendMessage('HSUP', 'this was a HSUP message');

        expect(receivedMessages, ['this was a push message', 'this was a push message too']);
      });
    });

    group('notificationClicks', () {
      test('receives notification clicked messages', () {
        void sendMessage(String type, String action) => mock.sendMessage({
              'type': type,
              'data': {'action': action},
            });

        final receivedMessages = <String>[];
        push.notificationClicks.listen((msg) => receivedMessages.add(msg.action));

        sendMessage('NOTIFICATION_CLICK', 'this was a click');
        sendMessage('NOT_IFICATION_CLICK', 'this was not a click');
        sendMessage('NOTIFICATION_CLICK', 'this was a click too');
        sendMessage('KCILC_NOITACIFITON', 'this was a KCILC_NOITACIFITON message');

        expect(receivedMessages, ['this was a click', 'this was a click too']);
      });
    });

    group('notificationCloses', () {
      test('receives notification closes messages', () {
        void sendMessage(String type, String action) => mock.sendMessage({
              'type': type,
              'data': {'action': action},
            });

        final receivedMessages = <String>[];
        push.notificationCloses.listen((msg) => receivedMessages.add(msg.action));

        sendMessage('NOTIFICATION_CLOSE', 'empty_string');

        expect(receivedMessages, ['empty_string']);
      });
    });

    group('subscription', () {
      late _Spy<SwPushSubscription?> subscriptionSpy;

      setUp(() {
        subscriptionSpy = _Spy(push.subscription);
      });

      test('emits on worker-driven changes (i.e. when the controller changes)', () async {
        // Initial emit for the current `ServiceWorkerController`.
        await subscriptionSpy.nextEmit;
        expect(subscriptionSpy.calls, [null]);

        subscriptionSpy.calls.clear();

        // Simulate a `ServiceWorkerController` change.
        mock.setupSw();
        await subscriptionSpy.nextEmit;
        expect(subscriptionSpy.calls, [null]);
      });

      test('emits on subscription changes (i.e. when subscribing/unsubscribing)', () async {
        await subscriptionSpy.nextEmit;
        subscriptionSpy.calls.clear();

        // Subscribe.
        await push.requestSubscription(serverPublicKey: 'test');
        expect(subscriptionSpy.calls, [isA<MockPushSubscription>()]);

        subscriptionSpy.calls.clear();

        // Subscribe again.
        await push.requestSubscription(serverPublicKey: 'test');
        expect(subscriptionSpy.calls, [isA<MockPushSubscription>()]);

        subscriptionSpy.calls.clear();

        // Unsubscribe.
        await push.unsubscribe();
        expect(subscriptionSpy.calls, [null]);
      });
    });

    group('with no SW', () {
      setUp(() {
        comm = NgswCommChannel(null);
        push = SwPush(comm);
      });

      test('does not crash on subscription to observables', () async {
        void fail(Object err) => throw TestFailure('$err');
        push.messages.listen(null, onError: fail);
        push.notificationClicks.listen(null, onError: fail);
        push.subscription.listen(null, onError: fail);
        await Future<void>.delayed(Duration.zero);
      });

      test('gives an error when registering', () async {
        await expectLater(push.requestSubscription(serverPublicKey: 'test'), throwsA(anything));
      });

      test('gives an error when unsubscribing', () async {
        await expectLater(push.unsubscribe(), throwsA(anything));
      });
    });

    test('decodeBase64 is atob (forgiving base64)', () {
      expect(String.fromCharCodes(SwPush.decodeBase64('c3ViamVjdHM/')), 'subjects?');
      expect(String.fromCharCodes(SwPush.decodeBase64('dGVzdA')), 'test');
      expect(SwPush.decodeBase64(' dGVz\ndA== '), utf8.encode('test'));
    });
  });

  group('SwUpdate', () {
    late SwUpdate update;

    setUp(() {
      update = SwUpdate(comm);
      mock.setupSw();
    });

    test('processes update availability notifications when sent', () async {
      final event = update.versionUpdates.where((evt) => evt.type == 'VERSION_READY').cast<VersionReadyEvent>().first;
      mock.sendMessage({
        'type': 'VERSION_READY',
        'currentVersion': {'hash': 'A'},
        'latestVersion': {'hash': 'B'},
      });
      final e = await event;
      expect(e.currentVersion, const SwVersion(hash: 'A'));
      expect(e.latestVersion, const SwVersion(hash: 'B'));
    });

    test('processes unrecoverable notifications when sent', () async {
      final event = update.unrecoverable.first;
      mock.sendMessage({'type': 'UNRECOVERABLE_STATE', 'reason': 'Invalid Resource'});
      final e = await event;
      expect(e.reason, 'Invalid Resource');
      expect(e.type, 'UNRECOVERABLE_STATE');
    });

    test('processes a no new version event when sent', () async {
      final event = update.versionUpdates.first;
      mock.sendMessage({
        'type': 'NO_NEW_VERSION_DETECTED',
        'version': {'hash': 'A'},
      });
      final e = await event;
      expect(e.type, 'NO_NEW_VERSION_DETECTED');
      expect((e as NoNewVersionDetectedEvent).version, const SwVersion(hash: 'A'));
    });

    test('process any version update event when sent', () async {
      final event = update.versionUpdates.first;
      mock.sendMessage({
        'type': 'VERSION_DETECTED',
        'version': {'hash': 'A'},
      });
      final e = await event;
      expect(e.type, 'VERSION_DETECTED');
      expect((e as VersionDetectedEvent).version, const SwVersion(hash: 'A'));
    });

    test('activates updates when requested', () async {
      mock.messages.listen((msg) {
        expect(msg['action'], 'ACTIVATE_UPDATE');
        mock.sendMessage({'type': 'OPERATION_COMPLETED', 'nonce': msg['nonce'], 'result': true});
      });
      expect(await update.activateUpdate(), isTrue);
    });

    test('reports activation failure when requested', () async {
      mock.messages.listen((msg) {
        expect(msg['action'], 'ACTIVATE_UPDATE');
        mock.sendMessage({'type': 'OPERATION_COMPLETED', 'nonce': msg['nonce'], 'error': 'Failed to activate'});
      });
      await expectLater(
        update.activateUpdate(),
        throwsA(isA<SwOperationError>().having((e) => e.message, 'message', 'Failed to activate')),
      );
    });

    test('is injectable', () {
      final testBed = _testBed([swUpdateInjectableDef, ValueProvider(NgswCommChannel, comm)]);
      expect(() => testBed.get<SwUpdate>(SwUpdate), returnsNormally);
    });

    group('with no SW', () {
      setUp(() {
        comm = NgswCommChannel(null);
      });

      test('can be instantiated', () {
        update = SwUpdate(comm);
      });

      test('does not crash on subscription to observables', () async {
        update = SwUpdate(comm);
        void fail(Object err) => throw TestFailure('$err');
        update.unrecoverable.listen(null, onError: fail);
        update.versionUpdates.listen(null, onError: fail);
        await Future<void>.delayed(Duration.zero);
      });

      test('gives an error when checking for updates', () async {
        update = SwUpdate(comm);
        await expectLater(update.checkForUpdate(), throwsA(anything));
      });

      test('gives an error when activating updates', () async {
        update = SwUpdate(comm);
        await expectLater(update.activateUpdate(), throwsA(anything));
      });
    });
  });
}
