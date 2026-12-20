// `navigator.serviceWorker` through package:web.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../../common/util/js_values.dart';
import '../container.dart';

/// The browser's `navigator.serviceWorker`, or null if service workers are
/// not supported (`'serviceWorker' in navigator` is false).
SwContainer? defaultServiceWorkerContainer() {
  final navigator = globalContext['navigator'] as JSObject?;
  if (navigator == null || !navigator.has('serviceWorker')) return null;
  final container = navigator['serviceWorker'];
  if (container == null) return null;
  return BrowserSwContainer(container as web.ServiceWorkerContainer);
}

/// An [SwContainer] backed by a `ServiceWorkerContainer`.
class BrowserSwContainer implements SwContainer {
  BrowserSwContainer(this.native);

  final web.ServiceWorkerContainer native;
  final Map<void Function(), JSFunction> _controllerChangeListeners = {};
  final Map<void Function(Object?), JSFunction> _messageListeners = {};

  @override
  SwServiceWorker? get controller {
    final controller = native.controller;
    return controller == null ? null : BrowserSwServiceWorker(controller);
  }

  @override
  void addControllerChangeListener(void Function() listener) {
    final js = ((web.Event _) => listener()).toJS;
    _controllerChangeListeners[listener] = js;
    native.addEventListener('controllerchange', js);
  }

  @override
  void removeControllerChangeListener(void Function() listener) {
    final js = _controllerChangeListeners.remove(listener);
    if (js != null) native.removeEventListener('controllerchange', js);
  }

  @override
  void addMessageListener(void Function(Object? data) listener) {
    final js = ((web.MessageEvent event) => listener(dartOf(event.data))).toJS;
    _messageListeners[listener] = js;
    native.addEventListener('message', js);
  }

  @override
  void removeMessageListener(void Function(Object? data) listener) {
    final js = _messageListeners.remove(listener);
    if (js != null) native.removeEventListener('message', js);
  }

  @override
  Future<SwRegistration?> getRegistration() async {
    final registration = await native.getRegistration().toDart;
    return registration == null ? null : BrowserSwRegistration(registration);
  }

  @override
  Future<void> register(String scriptUrl, {String? scope, SwUpdateViaCache? updateViaCache, SwWorkerType? type}) async {
    final options = JSObject();
    if (scope != null) options['scope'] = scope.toJS;
    if (updateViaCache != null) options['updateViaCache'] = updateViaCache.name.toJS;
    if (type != null) options['type'] = type.name.toJS;
    await native.register(scriptUrl.toJS, options as web.RegistrationOptions).toDart;
  }
}

class BrowserSwServiceWorker implements SwServiceWorker {
  BrowserSwServiceWorker(this.native);
  final web.ServiceWorker native;

  @override
  String get scriptUrl => native.scriptURL;

  @override
  void postMessage(Object? message) => native.postMessage(message.jsify());
}

class BrowserSwRegistration implements SwRegistration {
  BrowserSwRegistration(this.native);
  final web.ServiceWorkerRegistration native;

  @override
  SwPushManager get pushManager => BrowserSwPushManager(native.pushManager);
}

class BrowserSwPushManager implements SwPushManager {
  BrowserSwPushManager(this.native);
  final web.PushManager native;

  @override
  Future<SwPushSubscription?> getSubscription() async {
    final sub = await native.getSubscription().toDart;
    return sub == null ? null : BrowserSwPushSubscription(sub);
  }

  @override
  Future<SwPushSubscription> subscribe(SwPushSubscriptionOptions options) async {
    final init = JSObject()..['userVisibleOnly'] = options.userVisibleOnly.toJS;
    final key = options.applicationServerKey;
    if (key != null) init['applicationServerKey'] = key.toJS;
    return BrowserSwPushSubscription(await native.subscribe(init as web.PushSubscriptionOptionsInit).toDart);
  }
}

/// A `PushSubscription`; [native] is the browser object.
class BrowserSwPushSubscription implements SwPushSubscription {
  BrowserSwPushSubscription(this.native);
  final web.PushSubscription native;

  @override
  String get endpoint => native.endpoint;

  @override
  num? get expirationTime => native.expirationTime;

  @override
  Uint8List? getKey(String name) => native.getKey(name)?.toDart.asUint8List();

  @override
  Map<String, Object?> toJson() =>
      ((dartOf(native.callMethod<JSAny?>('toJSON'.toJS)) as Map?) ?? const {}).cast<String, Object?>();

  @override
  Future<bool> unsubscribe() async => (await native.unsubscribe().toDart).toDart;
}
