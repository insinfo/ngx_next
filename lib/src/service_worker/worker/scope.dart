// The parts of the ServiceWorker platform (`ServiceWorkerGlobalScope`, the
// Fetch API, `CacheStorage`, `Clients`, events) used by the worker, as
// small Dart interfaces.
//
// Angular's worker is written against the DOM types and tested with mocks
// that implement them (worker/testing). The Dart worker is written against
// these interfaces instead: `browser/` implements them with package:web for
// the compiled `ngsw-worker.js`, and `testing/` implements them in memory so
// the whole driver runs (and is tested) on the VM.
//
// String-typed enums (`RequestMode`, `RequestCache`, ...) keep the DOM
// values ('navigate', 'only-if-cached', ...), as the worker compares them
// with the platform's values.
import 'dart:typed_data';

// ---------------------------------------------------------------------------
// Fetch API
// ---------------------------------------------------------------------------

/// `Headers`. Header names are case-insensitive.
abstract class SwHeaders {
  String? get(String name);
  bool has(String name);
  void set(String name, String value);
  void append(String name, String value);
  void delete(String name);

  /// The (lowercased) header names.
  Iterable<String> get keys;

  /// Calls [action] with each value and name (DOM argument order).
  void forEach(void Function(String value, String name) action);
}

/// `Body`: the body of a request or response can be read once.
abstract class SwBody {
  bool get bodyUsed;
  Future<Uint8List> arrayBuffer();
  Future<String> text();

  /// The body parsed as JSON.
  Future<Object?> json();
}

/// `Request`.
abstract class SwRequest implements SwBody {
  String get url;
  String get method;

  /// `'navigate'`, `'same-origin'`, `'no-cors'` or `'cors'`.
  String get mode;

  /// `RequestCache`: `'default'`, `'no-store'`, `'reload'`, `'no-cache'`,
  /// `'force-cache'` or `'only-if-cached'`.
  String get cache;

  /// `'omit'`, `'same-origin'` or `'include'`.
  String get credentials;

  /// `'follow'`, `'error'` or `'manual'`.
  String get redirect;
  String get referrer;
  String get referrerPolicy;

  /// `RequestDestination` (`'document'`, `'worker'`, `'script'`, ...).
  String get destination;
  SwHeaders get headers;
  SwRequest clone();
}

/// `RequestInit` (the members used by the worker).
class SwRequestInit {
  const SwRequestInit({
    this.method,
    this.headers,
    this.body,
    this.mode,
    this.cache,
    this.credentials,
    this.redirect,
    this.referrer,
    this.referrerPolicy,
    this.destination,
  });

  final String? method;

  /// An [SwHeaders] or a `Map<String, String>`.
  final Object? headers;
  final String? body;
  final String? mode;
  final String? cache;
  final String? credentials;
  final String? redirect;
  final String? referrer;
  final String? referrerPolicy;

  /// Not settable on real requests; used by test mocks.
  final String? destination;
}

/// `Response`.
abstract class SwResponse implements SwBody {
  bool get ok;
  int get status;
  String get statusText;

  /// `'basic'`, `'cors'`, `'default'`, `'error'`, `'opaque'` or
  /// `'opaqueredirect'`.
  String get type;
  String get url;
  bool get redirected;
  SwHeaders get headers;
  SwResponse clone();
}

/// `ResponseInit`.
class SwResponseInit {
  const SwResponseInit({this.status, this.statusText, this.headers});
  final int? status;
  final String? statusText;

  /// An [SwHeaders] or a `Map<String, String>`.
  final Object? headers;
}

// ---------------------------------------------------------------------------
// Cache API
// ---------------------------------------------------------------------------

/// `CacheQueryOptions`.
class SwCacheQueryOptions {
  const SwCacheQueryOptions({this.ignoreSearch, this.ignoreMethod, this.ignoreVary});

  /// From the `cacheQueryOptions` object of `ngsw.json`.
  factory SwCacheQueryOptions.fromJson(Map<String, Object?> json) => SwCacheQueryOptions(
        ignoreSearch: json['ignoreSearch'] as bool?,
        ignoreMethod: json['ignoreMethod'] as bool?,
        ignoreVary: json['ignoreVary'] as bool?,
      );

  final bool? ignoreSearch;
  final bool? ignoreMethod;
  final bool? ignoreVary;
}

/// `Cache`.
abstract class SwCache {
  /// The cached response for [request], or null.
  Future<SwResponse?> match(SwRequest request, [SwCacheQueryOptions? options]);
  Future<void> put(SwRequest request, SwResponse response);
  Future<bool> delete(SwRequest request, [SwCacheQueryOptions? options]);
  Future<List<SwRequest>> keys();
}

/// `CacheStorage`.
abstract class SwCacheStorage {
  Future<bool> delete(String cacheName);
  Future<bool> has(String cacheName);
  Future<List<String>> keys();
  Future<SwResponse?> match(SwRequest request, [SwCacheQueryOptions? options]);
  Future<SwCache> open(String cacheName);
}

// ---------------------------------------------------------------------------
// Clients
// ---------------------------------------------------------------------------

/// `Client`.
abstract class SwClient {
  String get id;
  String get url;

  /// `'window'`, `'worker'`, `'sharedworker'` (or `'all'` for mocks).
  String get type;
  String get frameType;

  /// Posts [message] (JSON-like Dart values: maps, lists, primitives).
  void postMessage(Object? message);
}

/// `WindowClient`.
abstract class SwWindowClient implements SwClient {
  bool get focused;
  String get visibilityState;
  Future<SwWindowClient> focus();
  Future<SwWindowClient?> navigate(String url);
}

/// `Clients`.
abstract class SwClients {
  Future<SwClient?> get(String id);

  /// Clients of [type] (`'window'` by default, `'all'`), most recently
  /// focused first.
  Future<List<SwClient>> matchAll({String? type, bool includeUncontrolled = false});
  Future<SwWindowClient?> openWindow(String url);
  Future<void> claim();
}

// ---------------------------------------------------------------------------
// Registration
// ---------------------------------------------------------------------------

/// A `ServiceWorker` (the active worker of the registration).
abstract class SwServiceWorkerRef {
  void postMessage(Object? message);
}

/// `ServiceWorkerRegistration`.
abstract class SwRegistration {
  /// The registration scope URL (e.g. `https://example.com/app/`).
  String get scope;
  SwServiceWorkerRef? get active;

  /// Shows a notification; [options] are `NotificationOptions` members.
  Future<void> showNotification(String title, Map<String, Object?> options);
  Future<bool> unregister();
}

// ---------------------------------------------------------------------------
// Events
// ---------------------------------------------------------------------------

/// `Event`.
abstract class SwEvent {
  String get type;
}

/// `ExtendableEvent` (`install`, `activate`, ...).
abstract class SwExtendableEvent implements SwEvent {
  void waitUntil(Future<Object?> future);
}

/// `FetchEvent`.
abstract class SwFetchEvent implements SwExtendableEvent {
  SwRequest get request;
  String get clientId;
  String get resultingClientId;
  void respondWith(Future<SwResponse> response);
}

/// `ExtendableMessageEvent`.
abstract class SwExtendableMessageEvent implements SwExtendableEvent {
  /// The message, converted to Dart values (maps, lists, primitives).
  Object? get data;

  /// The sender: an [SwClient], or another object (the worker itself, a
  /// `MessagePort`), or null.
  Object? get source;
  String get origin;
}

/// `PushMessageData`.
abstract class SwPushMessageData {
  Object? json();
  String text();
}

/// `PushEvent`.
abstract class SwPushEvent implements SwExtendableEvent {
  SwPushMessageData? get data;
}

/// `Notification`, as seen by the worker.
abstract class SwNotification {
  /// Whether the notification has the property [name] (`name in
  /// notification`).
  bool hasProperty(String name);

  /// The value of the property [name], converted to Dart values.
  Object? operator [](String name);
  void close();
}

/// `NotificationEvent` (`notificationclick`, `notificationclose`).
abstract class SwNotificationEvent implements SwExtendableEvent {
  SwNotification get notification;
  String get action;
}

/// `PushSubscriptionChangeEvent`. Subscriptions are exposed as their JSON
/// representation (`PushSubscription.toJSON()`), the form that can be posted
/// to clients.
abstract class SwPushSubscriptionChangeEvent implements SwExtendableEvent {
  Object? get oldSubscription;
  Object? get newSubscription;
}

/// `PromiseRejectionEvent` (`unhandledrejection`).
abstract class SwPromiseRejectionEvent implements SwEvent {
  Object? get reason;
}

/// A listener registered with [SwGlobalScope.addEventListener].
typedef SwEventListener = void Function(SwEvent event);

/// `StorageEstimate` (`navigator.storage.estimate()`).
typedef SwStorageEstimate = ({num? quota, num? usage});

// ---------------------------------------------------------------------------
// Global scope
// ---------------------------------------------------------------------------

/// `ServiceWorkerGlobalScope`. Cache storage is deliberately not part of it:
/// as in Angular, all cache access goes through the [Adapter]'s
/// namespaced `NamedCacheStorage`.
abstract class SwGlobalScope {
  SwRegistration get registration;
  SwClients get clients;
  Future<SwResponse> fetch(SwRequest request);
  Future<void> skipWaiting();

  /// Registers [listener] for events of [type] (`install`, `activate`,
  /// `fetch`, `message`, `push`, `notificationclick`, `notificationclose`,
  /// `pushsubscriptionchange`, `messageerror`, `unhandledrejection`).
  void addEventListener(String type, SwEventListener listener);

  /// `navigator.storage.estimate()`; throws if unsupported.
  Future<SwStorageEstimate> storageEstimate();
}
