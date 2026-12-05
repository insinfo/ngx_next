// The browser's `navigator.serviceWorker` (`ServiceWorkerContainer`) and the
// objects reached from it, as Dart interfaces.
//
// Angular's `NgswCommChannel`, `SwPush` and the registration initializer
// use the DOM objects directly (and its tests patch `navigator`). Here they
// use these interfaces: the browser implementation wraps package:web
// (platform/container_web.dart) and tests use the in-memory mocks of
// testing/mock.dart. The container is injected with
// `SERVICE_WORKER_CONTAINER`.
import 'dart:typed_data';

/// `ServiceWorkerUpdateViaCache`.
enum SwUpdateViaCache {
  imports,
  all,
  none;
}

/// `WorkerType` of a service worker script.
enum SwWorkerType {
  /// ES module features such as `import` and `export` are not allowed.
  classic,

  /// The script is an ES module.
  module;
}

/// `navigator.serviceWorker`.
abstract class SwContainer {
  /// The active worker controlling this page, or null.
  SwServiceWorker? get controller;

  /// `controllerchange` events.
  void addControllerChangeListener(void Function() listener);
  void removeControllerChangeListener(void Function() listener);

  /// `message` events; the listener receives `event.data` converted to Dart
  /// values (maps, lists, primitives).
  void addMessageListener(void Function(Object? data) listener);
  void removeMessageListener(void Function(Object? data) listener);

  /// The registration for this page's scope, or null (e.g. in non-secure
  /// contexts or incognito mode, where registration might not be allowed).
  Future<SwRegistration?> getRegistration();

  /// Registers [scriptUrl] (`ServiceWorkerContainer.register`).
  Future<void> register(String scriptUrl, {String? scope, SwUpdateViaCache? updateViaCache, SwWorkerType? type});
}

/// A `ServiceWorker`.
abstract class SwServiceWorker {
  String get scriptUrl;

  /// Posts [message] (JSON-like Dart values).
  void postMessage(Object? message);
}

/// A `ServiceWorkerRegistration`.
abstract class SwRegistration {
  SwPushManager get pushManager;
}

/// `PushSubscriptionOptionsInit`.
class SwPushSubscriptionOptions {
  const SwPushSubscriptionOptions({this.userVisibleOnly = false, this.applicationServerKey});
  final bool userVisibleOnly;

  /// The server's public (VAPID) key.
  final Uint8List? applicationServerKey;
}

/// `PushManager`.
abstract class SwPushManager {
  Future<SwPushSubscription?> getSubscription();
  Future<SwPushSubscription> subscribe(SwPushSubscriptionOptions options);
}

/// `PushSubscription`.
abstract class SwPushSubscription {
  /// The push service endpoint to send messages to.
  String get endpoint;

  /// When the subscription expires (ms since the epoch), or null.
  num? get expirationTime;

  /// The `p256dh` or `auth` key, or null.
  Uint8List? getKey(String name);

  /// `PushSubscription.toJSON()`: `{endpoint, expirationTime, keys: {p256dh,
  /// auth}}` (base64url keys), the form sent to the application server.
  Map<String, Object?> toJson();

  Future<bool> unsubscribe();
}
