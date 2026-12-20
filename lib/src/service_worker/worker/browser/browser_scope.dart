// The worker's platform interfaces (scope.dart) implemented with
// package:web for the real `ServiceWorkerGlobalScope`. Only compiled into
// `ngsw-worker.js` / `safety-worker.js` (dart2js).
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../../../common/util/js_values.dart';
import '../../sha1.dart' as sha1_impl;
import '../adapter.dart';
import '../scope.dart';

// ---------------------------------------------------------------------------
// Conversions
// ---------------------------------------------------------------------------

/// A JSON-like Dart value as a JS value (for `postMessage` and dictionaries).
JSAny? _toJs(Object? value) => value?.jsify();

/// A JS value as Dart values (maps, lists, primitives).
Object? _toDart(JSAny? value) => dartOf(value);

Future<JSAny?> _jsFuture(Future<Object?> future) => future.then<JSAny?>((_) => null);

JSObject _dictionary(Map<String, Object?> entries) {
  final o = JSObject();
  entries.forEach((key, value) {
    if (value != null) o[key] = value is JSAny ? value : _toJs(value);
  });
  return o;
}

// ---------------------------------------------------------------------------
// Fetch API
// ---------------------------------------------------------------------------

class BrowserHeaders implements SwHeaders {
  BrowserHeaders(this.native);
  final web.Headers native;

  @override
  void append(String name, String value) => native.append(name, value);
  @override
  void delete(String name) => native.delete(name);
  @override
  String? get(String name) => native.get(name);
  @override
  bool has(String name) => native.has(name);
  @override
  void set(String name, String value) => native.set(name, value);

  @override
  Iterable<String> get keys {
    final names = <String>[];
    forEach((_, name) => names.add(name));
    return names;
  }

  @override
  void forEach(void Function(String value, String name) action) {
    native.callMethod<JSAny?>('forEach'.toJS, ((JSString value, JSString name) => action(value.toDart, name.toDart)).toJS);
  }
}

abstract class _BrowserBody implements SwBody {
  JSObject get _body;

  @override
  bool get bodyUsed => (_body['bodyUsed']! as JSBoolean).toDart;

  @override
  Future<Uint8List> arrayBuffer() async =>
      (await _body.callMethod<JSPromise<JSArrayBuffer>>('arrayBuffer'.toJS).toDart).toDart.asUint8List();

  @override
  Future<String> text() async => (await _body.callMethod<JSPromise<JSString>>('text'.toJS).toDart).toDart;

  /// Parsed with `dart:convert` (backed by `JSON.parse` in dart2js), which
  /// keeps JavaScript's key order.
  @override
  Future<Object?> json() async => jsonDecode(await text());
}

class BrowserRequest extends _BrowserBody implements SwRequest {
  BrowserRequest(this.native);
  final web.Request native;

  @override
  JSObject get _body => native;
  @override
  String get url => native.url;
  @override
  String get method => native.method;
  @override
  String get mode => native.mode;
  @override
  String get cache => native.cache;
  @override
  String get credentials => native.credentials;
  @override
  String get redirect => native.redirect;
  @override
  String get referrer => native.referrer;
  @override
  String get referrerPolicy => native.referrerPolicy;
  @override
  String get destination => native.destination;
  @override
  late final BrowserHeaders headers = BrowserHeaders(native.headers);
  @override
  BrowserRequest clone() => BrowserRequest(native.clone());
}

class BrowserResponse extends _BrowserBody implements SwResponse {
  BrowserResponse(this.native);
  final web.Response native;

  @override
  JSObject get _body => native;
  @override
  bool get ok => native.ok;
  @override
  int get status => native.status;
  @override
  String get statusText => native.statusText;
  @override
  String get type => native.type;
  @override
  String get url => native.url;
  @override
  bool get redirected => native.redirected;
  @override
  late final BrowserHeaders headers = BrowserHeaders(native.headers);
  @override
  BrowserResponse clone() => BrowserResponse(native.clone());
}

JSAny? _headersToJs(Object? headers) => switch (headers) {
      null => null,
      final BrowserHeaders h => h.native,
      final SwHeaders h => () {
          final copy = web.Headers();
          h.forEach((value, name) => copy.append(name, value));
          return copy;
        }(),
      final Map<Object?, Object?> m => _toJs(m),
      _ => throw ArgumentError.value(headers, 'headers'),
    };

web.CacheQueryOptions? _cacheQueryOptions(SwCacheQueryOptions? options) => options == null
    ? null
    : _dictionary({
        'ignoreSearch': options.ignoreSearch?.toJS,
        'ignoreMethod': options.ignoreMethod?.toJS,
        'ignoreVary': options.ignoreVary?.toJS,
      }) as web.CacheQueryOptions;

web.Request _nativeRequest(SwRequest request) => (request as BrowserRequest).native;

// ---------------------------------------------------------------------------
// Cache API
// ---------------------------------------------------------------------------

class BrowserCache implements SwCache {
  BrowserCache(this.native);
  final web.Cache native;

  @override
  Future<bool> delete(SwRequest request, [SwCacheQueryOptions? options]) async {
    final opts = _cacheQueryOptions(options);
    final result = opts == null ? native.delete(_nativeRequest(request)) : native.delete(_nativeRequest(request), opts);
    return (await result.toDart).toDart;
  }

  @override
  Future<List<SwRequest>> keys() async => [for (final r in (await native.keys().toDart).toDart) BrowserRequest(r)];

  @override
  Future<SwResponse?> match(SwRequest request, [SwCacheQueryOptions? options]) async {
    final opts = _cacheQueryOptions(options);
    final result = opts == null ? native.match(_nativeRequest(request)) : native.match(_nativeRequest(request), opts);
    final res = await result.toDart;
    return res == null ? null : BrowserResponse(res);
  }

  @override
  Future<void> put(SwRequest request, SwResponse response) =>
      native.put(_nativeRequest(request), (response as BrowserResponse).native).toDart;
}

class BrowserCacheStorage implements SwCacheStorage {
  BrowserCacheStorage(this.native);
  final web.CacheStorage native;

  @override
  Future<bool> delete(String cacheName) async => (await native.delete(cacheName).toDart).toDart;
  @override
  Future<bool> has(String cacheName) async => (await native.has(cacheName).toDart).toDart;
  @override
  Future<List<String>> keys() async => [for (final k in (await native.keys().toDart).toDart) k.toDart];

  @override
  Future<SwResponse?> match(SwRequest request, [SwCacheQueryOptions? options]) async {
    final opts = _cacheQueryOptions(options);
    final result = opts == null
        ? native.match(_nativeRequest(request))
        : native.match(_nativeRequest(request), opts as web.MultiCacheQueryOptions);
    final res = await result.toDart;
    return res == null ? null : BrowserResponse(res);
  }

  @override
  Future<SwCache> open(String cacheName) async => BrowserCache(await native.open(cacheName).toDart);
}

// ---------------------------------------------------------------------------
// Clients
// ---------------------------------------------------------------------------

SwClient _wrapClient(web.Client client) =>
    client.type == 'window' ? BrowserWindowClient(client as web.WindowClient) : BrowserClient(client);

class BrowserClient implements SwClient {
  BrowserClient(this.native);
  final web.Client native;

  @override
  String get id => native.id;
  @override
  String get url => native.url;
  @override
  String get type => native.type;
  @override
  String get frameType => native.frameType;
  @override
  void postMessage(Object? message) => native.postMessage(_toJs(message));
}

class BrowserWindowClient extends BrowserClient implements SwWindowClient {
  BrowserWindowClient(web.WindowClient super.native);

  web.WindowClient get _window => native as web.WindowClient;

  @override
  bool get focused => _window.focused;
  @override
  String get visibilityState => _window.visibilityState;
  @override
  Future<SwWindowClient> focus() async => BrowserWindowClient(await _window.focus().toDart);

  @override
  Future<SwWindowClient?> navigate(String url) async {
    final client = await _window.navigate(url).toDart;
    return client == null ? null : BrowserWindowClient(client);
  }
}

class BrowserClients implements SwClients {
  BrowserClients(this.native);
  final web.Clients native;

  @override
  Future<void> claim() => native.claim().toDart;

  @override
  Future<SwClient?> get(String id) async {
    final client = await native.get(id).toDart;
    return client == null ? null : _wrapClient(client);
  }

  @override
  Future<List<SwClient>> matchAll({String? type, bool includeUncontrolled = false}) async {
    final options = web.ClientQueryOptions(includeUncontrolled: includeUncontrolled, type: type ?? 'window');
    return [for (final c in (await native.matchAll(options).toDart).toDart) _wrapClient(c)];
  }

  @override
  Future<SwWindowClient?> openWindow(String url) async {
    final client = await native.openWindow(url).toDart;
    return client == null ? null : BrowserWindowClient(client);
  }
}

// ---------------------------------------------------------------------------
// Registration
// ---------------------------------------------------------------------------

class _BrowserServiceWorkerRef implements SwServiceWorkerRef {
  _BrowserServiceWorkerRef(this.native);
  final web.ServiceWorker native;

  @override
  void postMessage(Object? message) => native.postMessage(_toJs(message));
}

class BrowserRegistration implements SwRegistration {
  BrowserRegistration(this.native);
  final web.ServiceWorkerRegistration native;

  @override
  SwServiceWorkerRef? get active {
    final worker = native.active;
    return worker == null ? null : _BrowserServiceWorkerRef(worker);
  }

  @override
  String get scope => native.scope;

  @override
  Future<void> showNotification(String title, Map<String, Object?> options) =>
      native.showNotification(title, _dictionary(options) as web.NotificationOptions).toDart;

  @override
  Future<bool> unregister() async => (await native.unregister().toDart).toDart;
}

// ---------------------------------------------------------------------------
// Events
// ---------------------------------------------------------------------------

class _BrowserEvent implements SwEvent {
  _BrowserEvent(this.native);
  final web.Event native;
  @override
  String get type => native.type;
}

class _BrowserExtendableEvent extends _BrowserEvent implements SwExtendableEvent {
  _BrowserExtendableEvent(web.ExtendableEvent super.native);
  @override
  void waitUntil(Future<Object?> future) => (native as web.ExtendableEvent).waitUntil(_jsFuture(future).toJS);
}

class _BrowserFetchEvent extends _BrowserExtendableEvent implements SwFetchEvent {
  _BrowserFetchEvent(web.FetchEvent super.native) : request = BrowserRequest(native.request);

  web.FetchEvent get _fetch => native as web.FetchEvent;

  @override
  final BrowserRequest request;
  @override
  String get clientId => _fetch.clientId;
  @override
  String get resultingClientId => _fetch.resultingClientId;
  @override
  void respondWith(Future<SwResponse> response) =>
      _fetch.respondWith(response.then((r) => (r as BrowserResponse).native).toJS);
}

class _BrowserMessageEvent extends _BrowserExtendableEvent implements SwExtendableMessageEvent {
  _BrowserMessageEvent(web.ExtendableMessageEvent super.native);

  web.ExtendableMessageEvent get _message => native as web.ExtendableMessageEvent;

  @override
  late final Object? data = _toDart(_message.data);

  @override
  Object? get source {
    final source = _message.source;
    if (source == null) return null;
    return source.instanceOfString('Client') ? _wrapClient(source as web.Client) : source;
  }

  @override
  String get origin => _message.origin;
}

class _BrowserPushMessageData implements SwPushMessageData {
  _BrowserPushMessageData(this.native);
  final web.PushMessageData native;
  @override
  Object? json() => _toDart(native.json());
  @override
  String text() => native.text();
}

class _BrowserPushEvent extends _BrowserExtendableEvent implements SwPushEvent {
  _BrowserPushEvent(web.PushEvent super.native);
  @override
  SwPushMessageData? get data {
    final data = (native as web.PushEvent).data;
    return data == null ? null : _BrowserPushMessageData(data);
  }
}

class _BrowserNotification implements SwNotification {
  _BrowserNotification(this.native);
  final web.Notification native;
  @override
  bool hasProperty(String name) => native.has(name);
  @override
  Object? operator [](String name) => _toDart(native[name]);
  @override
  void close() => native.close();
}

class _BrowserNotificationEvent extends _BrowserExtendableEvent implements SwNotificationEvent {
  _BrowserNotificationEvent(web.NotificationEvent super.native);
  @override
  SwNotification get notification => _BrowserNotification((native as web.NotificationEvent).notification);
  @override
  String get action => (native as web.NotificationEvent).action;
}

Object? _subscriptionJson(web.PushSubscription? subscription) =>
    subscription == null ? null : _toDart(subscription.callMethod<JSAny?>('toJSON'.toJS));

class _BrowserPushSubscriptionChangeEvent extends _BrowserExtendableEvent implements SwPushSubscriptionChangeEvent {
  _BrowserPushSubscriptionChangeEvent(web.PushSubscriptionChangeEvent super.native);
  web.PushSubscriptionChangeEvent get _change => native as web.PushSubscriptionChangeEvent;
  @override
  Object? get oldSubscription => _subscriptionJson(_change.oldSubscription);
  @override
  Object? get newSubscription => _subscriptionJson(_change.newSubscription);
}

@JS('String')
external JSString _jsString(JSAny? value);

class _BrowserRejectionEvent extends _BrowserEvent implements SwPromiseRejectionEvent {
  _BrowserRejectionEvent(web.PromiseRejectionEvent super.native);

  /// Primitive reasons as Dart values; objects (errors) as JavaScript's
  /// `String(reason)`.
  @override
  Object? get reason {
    final reason = (native as web.PromiseRejectionEvent).reason;
    if (reason == null) return null;
    if (reason.isA<JSObject>()) return _jsString(reason).toDart;
    return _toDart(reason);
  }
}

SwEvent _wrapEvent(String type, web.Event event) => switch (type) {
      'fetch' => _BrowserFetchEvent(event as web.FetchEvent),
      'message' || 'messageerror' => _BrowserMessageEvent(event as web.ExtendableMessageEvent),
      'push' => _BrowserPushEvent(event as web.PushEvent),
      'notificationclick' || 'notificationclose' => _BrowserNotificationEvent(event as web.NotificationEvent),
      'pushsubscriptionchange' => _BrowserPushSubscriptionChangeEvent(event as web.PushSubscriptionChangeEvent),
      'unhandledrejection' => _BrowserRejectionEvent(event as web.PromiseRejectionEvent),
      'install' || 'activate' => _BrowserExtendableEvent(event as web.ExtendableEvent),
      _ => _BrowserEvent(event),
    };

// ---------------------------------------------------------------------------
// Global scope and adapter
// ---------------------------------------------------------------------------

/// The real `ServiceWorkerGlobalScope` (`self`).
class BrowserServiceWorkerScope implements SwGlobalScope {
  BrowserServiceWorkerScope(this.native)
      : registration = BrowserRegistration(native.registration),
        clients = BrowserClients(native.clients);

  final web.ServiceWorkerGlobalScope native;

  @override
  final BrowserRegistration registration;
  @override
  final BrowserClients clients;

  /// The origin's raw `CacheStorage` (`self.caches`).
  web.CacheStorage get caches => native.caches;

  @override
  void addEventListener(String type, SwEventListener listener) {
    native.addEventListener(type, ((web.Event event) => listener(_wrapEvent(type, event))).toJS);
  }

  @override
  Future<SwResponse> fetch(SwRequest request) async =>
      BrowserResponse(await native.fetch(_nativeRequest(request)).toDart);

  @override
  Future<void> skipWaiting() => native.skipWaiting().toDart;

  @override
  Future<SwStorageEstimate> storageEstimate() async {
    final storage = (native['navigator']! as JSObject)['storage'] as JSObject?;
    if (storage == null) throw UnsupportedError('navigator.storage is not available');
    final estimate = await storage.callMethod<JSPromise<JSObject>>('estimate'.toJS).toDart;
    final quota = estimate['quota'];
    final usage = estimate['usage'];
    return (
      quota: quota.isA<JSNumber>() ? (quota! as JSNumber).toDartDouble : null,
      usage: usage.isA<JSNumber>() ? (usage! as JSNumber).toDartDouble : null,
    );
  }
}

/// The [Adapter] of the real worker: Fetch API constructors, WHATWG `URL`
/// parsing and `crypto.subtle` hashing.
class BrowserAdapter extends Adapter {
  BrowserAdapter(super.scopeUrl, super.caches);

  @override
  BrowserRequest newRequest(String url, [SwRequestInit? init]) {
    if (init == null) return BrowserRequest(web.Request(url.toJS));
    final options = _dictionary({
      'method': init.method,
      'headers': _headersToJs(init.headers),
      'body': init.body,
      'mode': init.mode,
      'cache': init.cache,
      'credentials': init.credentials,
      'redirect': init.redirect,
      'referrer': init.referrer,
      'referrerPolicy': init.referrerPolicy,
    });
    return BrowserRequest(web.Request(url.toJS, options as web.RequestInit));
  }

  @override
  BrowserResponse newResponse(String? body, [SwResponseInit? init]) {
    final options = _dictionary({
      'status': init?.status,
      'statusText': init?.statusText,
      'headers': _headersToJs(init?.headers),
    });
    return BrowserResponse(web.Response(body?.toJS, options as web.ResponseInit));
  }

  @override
  BrowserHeaders newHeaders(Object headers) {
    if (headers is BrowserHeaders) return BrowserHeaders(web.Headers(headers.native));
    return BrowserHeaders(web.Headers(_headersToJs(headers)! as web.HeadersInit));
  }

  @override
  ParsedUrl parseUrl(String url, [String? relativeTo]) {
    // Workaround a Safari bug (angular/angular#31061): only pass the base
    // when there is one.
    final parsed = relativeTo == null ? web.URL(url) : web.URL(url, relativeTo);
    return (origin: parsed.origin, path: parsed.pathname, search: parsed.search);
  }

  @override
  String resolveUrl(String url, String base) => web.URL(url, base).href;

  @override
  Future<String> sha1Binary(Uint8List bytes) async {
    final crypto = globalContext['crypto'] as JSObject?;
    final subtle = crypto?['subtle'] as JSObject?;
    if (subtle == null) return sha1_impl.sha1Binary(bytes);
    final digest =
        await subtle.callMethod<JSPromise<JSArrayBuffer>>('digest'.toJS, 'SHA-1'.toJS, bytes.toJS).toDart;
    final out = StringBuffer();
    for (final b in digest.toDart.asUint8List()) {
      out.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return out.toString();
  }
}

/// Makes dart2js run Dart microtasks as JavaScript microtasks.
///
/// dart2js schedules its microtask loop with `self.scheduleImmediate` if
/// defined, else a `MutationObserver` (which needs a `document`), else
/// `setImmediate`, else `setTimeout(0)`. Service workers have neither
/// `document` nor `setImmediate`, so every `await` would cost a macrotask
/// (clamped to 4 ms when nested). Must run before the first microtask is
/// scheduled.
void installMicrotaskScheduler() {
  if (globalContext['scheduleImmediate'] == null && globalContext['queueMicrotask'] != null) {
    globalContext['scheduleImmediate'] = globalContext['queueMicrotask'];
  }
}

/// `console.log(message)`.
void consoleLog(String message) {
  (globalContext['console']! as JSObject).callMethod<JSAny?>('log'.toJS, message.toJS);
}
