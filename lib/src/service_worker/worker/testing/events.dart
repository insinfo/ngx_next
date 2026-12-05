// Port of angular/packages/service-worker/worker/testing/events.ts.
import 'dart:convert';

import '../scope.dart';

class MockEvent implements SwEvent {
  MockEvent(this.type);
  @override
  final String type;
}

/// An `ExtendableEvent` whose [ready] future waits for all the futures
/// passed to [waitUntil] (including those added while waiting).
class MockExtendableEvent extends MockEvent implements SwExtendableEvent {
  MockExtendableEvent(super.type);

  final List<Future<Object?>> _queue = [];

  Future<void> get ready async {
    while (_queue.isNotEmpty) {
      await _queue.removeAt(0);
    }
  }

  @override
  void waitUntil(Future<Object?> future) {
    _queue.add(future);
  }
}

class MockActivateEvent extends MockExtendableEvent {
  MockActivateEvent() : super('activate');
}

class MockInstallEvent extends MockExtendableEvent {
  MockInstallEvent() : super('install');
}

class MockFetchEvent extends MockExtendableEvent implements SwFetchEvent {
  MockFetchEvent(this.request, this.clientId, this.resultingClientId) : super('fetch');

  @override
  final SwRequest request;
  @override
  final String clientId;
  @override
  final String resultingClientId;

  /// The response given to [respondWith], or null.
  Future<SwResponse?> response = Future<SwResponse?>.value();

  @override
  void respondWith(Future<SwResponse> response) {
    this.response = response;
  }
}

class MockExtendableMessageEvent extends MockExtendableEvent implements SwExtendableMessageEvent {
  MockExtendableMessageEvent(this.data, this.source) : super('message');

  @override
  final Object? data;
  @override
  final Object? source;
  @override
  final String origin = '';
}

/// A `Notification` with the given properties (and a no-op `close()`).
class MockNotification implements SwNotification {
  MockNotification(this.properties);
  final Map<String, Object?> properties;
  int closeCount = 0;

  @override
  bool hasProperty(String name) => properties.containsKey(name);

  @override
  Object? operator [](String name) => properties[name];

  @override
  void close() => closeCount++;
}

class MockNotificationEvent extends MockExtendableEvent implements SwNotificationEvent {
  MockNotificationEvent(Map<String, Object?> notification, [this.action = ''])
      : notification = MockNotification(notification),
        super('notification');

  @override
  final MockNotification notification;
  @override
  final String action;
}

class _MockPushMessageData implements SwPushMessageData {
  _MockPushMessageData(this._data);
  final Object? _data;

  @override
  Object? json() => _data;

  @override
  String text() => jsonEncode(_data);
}

class MockPushEvent extends MockExtendableEvent implements SwPushEvent {
  MockPushEvent(Object? data)
      : data = _MockPushMessageData(data),
        super('push');

  @override
  final SwPushMessageData? data;
}

class MockPushSubscriptionChangeEvent extends MockExtendableEvent implements SwPushSubscriptionChangeEvent {
  MockPushSubscriptionChangeEvent(this.oldSubscription, this.newSubscription) : super('pushsubscriptionchange');

  @override
  final Object? oldSubscription;
  @override
  final Object? newSubscription;
}

class MockPromiseRejectionEvent extends MockEvent implements SwPromiseRejectionEvent {
  MockPromiseRejectionEvent(this.reason) : super('unhandledrejection');

  @override
  final Object? reason;
}
