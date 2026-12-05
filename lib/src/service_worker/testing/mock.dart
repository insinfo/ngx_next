// Port of angular/packages/service-worker/testing/mock.ts: an in-memory
// `navigator.serviceWorker` for tests (provide it with
// `ValueProvider(SERVICE_WORKER_CONTAINER, mock)`).
import 'dart:async';

import '../container.dart';

/// A `register()` call of [MockServiceWorkerContainer].
typedef MockRegisterCall = ({String scriptUrl, String? scope, SwUpdateViaCache? updateViaCache, SwWorkerType? type});

class MockServiceWorkerContainer implements SwContainer {
  final List<void Function()> _onControllerChange = [];
  final List<void Function(Object?)> _onMessage = [];
  MockServiceWorkerRegistration? mockRegistration;

  @override
  MockServiceWorker? controller;

  /// Messages posted to the worker by the application.
  final StreamController<Map<String, Object?>> _messages = StreamController.broadcast(sync: true);
  Stream<Map<String, Object?>> get messages => _messages.stream;

  /// Angular's `notificationClicks` subject of the mock (unused by the
  /// library; tests may feed it with [addNotificationClick]).
  final StreamController<Object?> _notificationClicks = StreamController.broadcast(sync: true);
  Stream<Object?> get notificationClicks => _notificationClicks.stream;
  void addNotificationClick(Object? click) => _notificationClicks.add(click);

  /// The calls to [register].
  final List<MockRegisterCall> registerCalls = [];

  /// When set, [register] calls it (e.g. to fail the registration).
  Future<void> Function(String scriptUrl)? onRegister;

  @override
  void addControllerChangeListener(void Function() listener) => _onControllerChange.add(listener);

  @override
  void removeControllerChangeListener(void Function() listener) => _onControllerChange.remove(listener);

  @override
  void addMessageListener(void Function(Object? data) listener) => _onMessage.add(listener);

  @override
  void removeMessageListener(void Function(Object? data) listener) => _onMessage.remove(listener);

  /// Number of registered listeners (to check they are removed).
  int get listenerCount => _onControllerChange.length + _onMessage.length;

  @override
  Future<void> register(String scriptUrl, {String? scope, SwUpdateViaCache? updateViaCache, SwWorkerType? type}) async {
    registerCalls.add((scriptUrl: scriptUrl, scope: scope, updateViaCache: updateViaCache, type: type));
    final hook = onRegister;
    if (hook != null) await hook(scriptUrl);
  }

  @override
  Future<SwRegistration?> getRegistration() async => mockRegistration;

  /// Installs a worker (and registration) and fires `controllerchange`.
  void setupSw([String url = '/ngsw-worker.js']) {
    mockRegistration = MockServiceWorkerRegistration();
    controller = MockServiceWorker(this, url);
    for (final onChange in List.of(_onControllerChange)) {
      onChange();
    }
  }

  /// Delivers a message from the worker to the page.
  void sendMessage(Object? value) {
    for (final onMessage in List.of(_onMessage)) {
      onMessage(value);
    }
  }
}

class MockServiceWorker implements SwServiceWorker {
  MockServiceWorker(this._mock, this.scriptUrl);
  final MockServiceWorkerContainer _mock;

  @override
  final String scriptUrl;

  @override
  void postMessage(Object? value) => _mock._messages.add((value! as Map).cast<String, Object?>());
}

class MockServiceWorkerRegistration implements SwRegistration {
  @override
  final MockPushManager pushManager = MockPushManager();
}

class MockPushManager implements SwPushManager {
  MockPushSubscription? _subscription;

  /// The options of each [subscribe] call.
  final List<SwPushSubscriptionOptions> subscribeCalls = [];

  @override
  Future<SwPushSubscription?> getSubscription() => Future.value(_subscription);

  @override
  Future<SwPushSubscription> subscribe(SwPushSubscriptionOptions options) {
    subscribeCalls.add(options);
    return Future.value(_subscription = MockPushSubscription());
  }
}

class MockPushSubscription implements SwPushSubscription {
  /// What [unsubscribe] does (resolves to true by default); tests may make it
  /// throw or resolve to false.
  static Future<bool> Function() unsubscribeImpl = _defaultUnsubscribe;
  static Future<bool> _defaultUnsubscribe() => Future.value(true);

  /// Restores the default [unsubscribeImpl].
  static void resetUnsubscribe() => unsubscribeImpl = _defaultUnsubscribe;

  /// Number of [unsubscribe] calls (all instances).
  static int unsubscribeCount = 0;

  @override
  String get endpoint => 'https://push.example.com/mock';

  @override
  num? get expirationTime => null;

  @override
  Never getKey(String name) => throw UnimplementedError();

  @override
  Map<String, Object?> toJson() => {'endpoint': endpoint, 'expirationTime': null, 'keys': <String, String>{}};

  @override
  Future<bool> unsubscribe() {
    unsubscribeCount++;
    return unsubscribeImpl();
  }
}
