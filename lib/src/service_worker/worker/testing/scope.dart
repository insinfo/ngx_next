// Port of angular/packages/service-worker/worker/testing/scope.ts: an
// in-memory `ServiceWorkerGlobalScope` (and `Adapter`) with a mock clock,
// mock clients, caches and server.
import 'dart:async';

import '../adapter.dart';
import '../scope.dart';
import 'cache.dart';
import 'clients.dart';
import 'events.dart';
import 'fetch.dart';
import 'mock.dart';
import 'utils.dart' as utils;

final MockServerState _emptyServerState = MockServerStateBuilder().build();

class SwTestHarnessBuilder {
  SwTestHarnessBuilder([this._scopeUrl = 'http://localhost/'])
      : _origin = utils.parseUrl(_scopeUrl).origin {
    _caches = MockCacheStorage(_origin);
  }

  final String _scopeUrl;
  final String _origin;
  MockServerState _server = _emptyServerState;
  late MockCacheStorage _caches;

  SwTestHarnessBuilder withCacheState(String cache) {
    _caches = MockCacheStorage(_origin, cache);
    return this;
  }

  SwTestHarnessBuilder withServerState(MockServerState state) {
    _server = state;
    return this;
  }

  SwTestHarness build() => SwTestHarness(_server, _caches, _scopeUrl);
}

class _MockTimer {
  _MockTimer(this.at, this.duration, this.fn);
  final int at;
  final int duration;
  final void Function() fn;
  bool fired = false;
}

class _MockServiceWorkerRef implements SwServiceWorkerRef {
  _MockServiceWorkerRef(this._harness);
  final SwTestHarness _harness;

  @override
  void postMessage(Object? message) => _harness._selfMessageQueue.add(message);
}

/// The harness's `ServiceWorkerRegistration`.
class MockRegistration implements SwRegistration {
  MockRegistration(this._harness)
      : active = _MockServiceWorkerRef(_harness),
        scope = _harness.scopeUrl;
  final SwTestHarness _harness;

  @override
  final SwServiceWorkerRef? active;

  /// Initially the harness's scope URL; assignable, like the plain property
  /// of Angular's mock registration (the harness's own `scopeUrl` stays
  /// unchanged).
  @override
  String scope;

  @override
  Future<void> showNotification(String title, Map<String, Object?> options) async {
    _harness.notifications.add((title: title, options: options));
  }

  @override
  Future<bool> unregister() async {
    _harness.unregistered = true;
    return true;
  }
}

/// The test harness: both the worker's [SwGlobalScope] and its [Adapter].
class SwTestHarness extends Adapter implements SwGlobalScope {
  SwTestHarness(this._server, MockCacheStorage caches, String scopeUrl)
      : mockCaches = caches,
        super(scopeUrl, caches) {
    registration = MockRegistration(this);
  }

  MockServerState _server;

  /// The raw (un-namespaced) cache storage.
  final MockCacheStorage mockCaches;

  @override
  final MockClients clients = MockClients();
  final Map<String, SwEventListener> _eventHandlers = {};
  bool _skippedWaiting = false;

  List<Object?> _selfMessageQueue = [];
  bool autoAdvanceTime = false;
  bool unregistered = false;

  /// Notifications shown with `registration.showNotification`.
  final List<({String title, Map<String, Object?> options})> notifications = [];

  @override
  late final MockRegistration registration;

  int _mockTime = DateTime.now().millisecondsSinceEpoch;
  final List<_MockTimer> _timers = [];

  /// Requests passed to [fetch] (like `spyOn(scope, 'fetch').and.callThrough()`).
  final List<SwRequest> fetchedRequests = [];

  /// The result of `navigator.storage.estimate()`; null means unsupported
  /// (the estimate throws).
  SwStorageEstimate? storageEstimateResult;

  @override
  int get time => _mockTime;

  @override
  ParsedUrl parseUrl(String url, [String? relativeTo]) => utils.parseUrl(url, relativeTo);

  Future<void> resolveSelfMessages() async {
    while (_selfMessageQueue.isNotEmpty) {
      final queue = _selfMessageQueue;
      _selfMessageQueue = [];
      for (final msg in queue) {
        await handleMessage(msg, null);
      }
    }
  }

  /// Simulates the worker's startup: dispatches `install` and `activate` the
  /// first time. Returns whether `skipWaiting()` was called, or null.
  Future<bool?> startup([bool firstTime = false]) async {
    if (!firstTime) return null;
    var skippedWaiting = false;
    final install = _eventHandlers['install'];
    if (install != null) {
      final installEvent = MockInstallEvent();
      install(installEvent);
      await installEvent.ready;
      skippedWaiting = _skippedWaiting;
    }
    final activate = _eventHandlers['activate'];
    if (activate != null) {
      final activateEvent = MockActivateEvent();
      activate(activateEvent);
      await activateEvent.ready;
    }
    return skippedWaiting;
  }

  void updateServerState([MockServerState? server]) {
    _server = server ?? _emptyServerState;
  }

  @override
  Future<SwResponse> fetch(SwRequest req) {
    fetchedRequests.add(req);
    final mockReq = (req as MockRequest).clone()..url = utils.normalizeUrl(req.url, scopeUrl);
    return _server.fetch(mockReq);
  }

  @override
  void addEventListener(String type, SwEventListener listener) {
    _eventHandlers[type] = listener;
  }

  void removeEventListener(String type) {
    _eventHandlers.remove(type);
  }

  @override
  MockRequest newRequest(String url, [SwRequestInit? init]) =>
      MockRequest(utils.normalizeUrl(url, scopeUrl), init ?? const SwRequestInit());

  @override
  MockResponse newResponse(String? body, [SwResponseInit? init]) => MockResponse.init(body, init);

  @override
  MockHeaders newHeaders(Object headers) => MockHeaders(headers);

  @override
  Future<void> skipWaiting() async {
    _skippedWaiting = true;
  }

  @override
  Future<SwStorageEstimate> storageEstimate() async {
    final result = storageEstimateResult;
    if (result == null) throw UnsupportedError('navigator.storage is not available');
    return result;
  }

  /// Dispatches a `fetch` event for [req]; returns the response given to
  /// `respondWith` (null if not handled) and a future of the event's
  /// `waitUntil` work.
  (Future<SwResponse?>, Future<void>) handleFetch(SwRequest req, [String clientId = '', String? resultingClientId]) {
    final handler = _eventHandlers['fetch'];
    if (handler == null) throw StateError('No fetch handler registered');

    final isNavigation = req.mode == 'navigate';

    if (clientId.isNotEmpty && clients.getMock(clientId) == null) {
      clients.add(clientId, isNavigation ? req.url : scopeUrl);
    }

    final event = clientId.isNotEmpty && resultingClientId != null && resultingClientId.isNotEmpty
        ? MockFetchEvent(req, clientId, resultingClientId)
        : isNavigation
            ? MockFetchEvent(req, '', clientId)
            : MockFetchEvent(req, clientId, '');
    handler(event);
    return (event.response, event.ready);
  }

  Future<void> handleMessage(Object? data, String? clientId) {
    final handler = _eventHandlers['message'];
    if (handler == null) throw StateError('No message handler registered');

    if (clientId != null && clientId.isNotEmpty && clients.getMock(clientId) == null) {
      clients.add(clientId, scopeUrl);
    }

    final event = MockExtendableMessageEvent(
      data,
      clientId != null && clientId.isNotEmpty ? clients.getMock(clientId) : null,
    );
    handler(event);
    return event.ready;
  }

  Future<void> handleMessageError(String? clientId) {
    final handler = _eventHandlers['messageerror'];
    if (handler == null) throw StateError('No messageerror handler registered');

    if (clientId != null && clientId.isNotEmpty && clients.getMock(clientId) == null) {
      clients.add(clientId, scopeUrl);
    }

    final event = MockExtendableMessageEvent(
      null,
      clientId != null && clientId.isNotEmpty ? clients.getMock(clientId) : null,
    );
    handler(event);
    return event.ready;
  }

  Future<void> handlePush(Object? data) {
    final handler = _eventHandlers['push'];
    if (handler == null) throw StateError('No push handler registered');
    final event = MockPushEvent(data);
    handler(event);
    return event.ready;
  }

  Future<void> handleClick(Map<String, Object?> notification, [String action = '']) {
    final handler = _eventHandlers['notificationclick'];
    if (handler == null) throw StateError('No notificationclick handler registered');
    final event = MockNotificationEvent(notification, action);
    handler(event);
    return event.ready;
  }

  Future<void> handleClose(Map<String, Object?> notification, String action) {
    final handler = _eventHandlers['notificationclose'];
    if (handler == null) throw StateError('No notificationclose handler registered');
    final event = MockNotificationEvent(notification, action);
    handler(event);
    return event.ready;
  }

  Future<void> handlePushSubscriptionChange(Object? oldSubscription, Object? newSubscription) {
    final handler = _eventHandlers['pushsubscriptionchange'];
    if (handler == null) throw StateError('No pushsubscriptionchange handler registered');
    final event = MockPushSubscriptionChangeEvent(oldSubscription, newSubscription);
    handler(event);
    return event.ready;
  }

  void handleUnhandledRejection(Object? reason) {
    final handler = _eventHandlers['unhandledrejection'];
    if (handler == null) throw StateError('No unhandledrejection handler registered');
    handler(MockPromiseRejectionEvent(reason));
  }

  @override
  Future<void> timeout(num ms) {
    final completer = Completer<void>();
    final duration = ms.isFinite && ms > 0 ? ms.round() : 0;
    _timers.add(_MockTimer(_mockTime + duration, duration, completer.complete));
    if (autoAdvanceTime) advance(duration);
    return completer.future;
  }

  /// Advances the mock clock by [by] ms, firing due timers.
  void advance(int by) {
    _mockTime += by;
    for (final timer in _timers.toList()) {
      if (!timer.fired && timer.at <= _mockTime) {
        timer.fired = true;
        timer.fn();
      }
    }
    _timers.removeWhere((timer) => timer.fired);
  }

  @override
  bool isClient(Object? source) => source is MockClient;
}
