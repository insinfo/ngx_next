// Port of angular/packages/service-worker/src/push.ts.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../core/view/view.dart' show ngDevModeEnabled;
import 'container.dart';
import 'errors.dart';
import 'low_level.dart';

/// The payload of a notification interaction ([SwPush.notificationClicks],
/// [SwPush.notificationCloses]).
class SwNotificationEvent {
  const SwNotificationEvent({required this.action, required this.notification});

  factory SwNotificationEvent.fromJson(Object? json) {
    final map = json is Map ? json : const {};
    final notification = map['notification'];
    return SwNotificationEvent(
      action: '${map['action'] ?? ''}',
      notification: notification is Map ? notification.cast<String, Object?>() : const {},
    );
  }

  /// The action the user interacted with, or `''`.
  final String action;

  /// The notification's `NotificationOptions` plus its `title` (not a
  /// `Notification` object).
  final Map<String, Object?> notification;

  String? get title => notification['title'] as String?;
}

/// An update of the push subscription ([SwPush.pushSubscriptionChanges]):
/// the subscriptions in their JSON form (`PushSubscription.toJSON()`).
class SwPushSubscriptionChange {
  const SwPushSubscriptionChange({this.oldSubscription, this.newSubscription});

  factory SwPushSubscriptionChange.fromJson(Object? json) {
    final map = json is Map ? json : const {};
    return SwPushSubscriptionChange(oldSubscription: map['oldSubscription'], newSubscription: map['newSubscription']);
  }

  /// Null if no previous subscription existed.
  final Object? oldSubscription;

  /// Null if the subscription was invalidated and not replaced.
  final Object? newSubscription;
}

/// Subscribe and listen to Web Push Notifications through the Angular
/// Service Worker.
///
/// To subscribe, call [requestSubscription], which asks the user for
/// permission and completes with a new [SwPushSubscription]. A request is
/// rejected if the user denies permission, or if the browser blocks or does
/// not support the Push API or ServiceWorkers. Check [isEnabled] to confirm
/// status.
///
/// Invoke Push Notifications by pushing a message with the following
/// payload (only `title` is required; see `Notification` instance
/// properties):
///
/// ```json
/// {
///   "notification": {
///     "actions": NotificationAction[],
///     "badge": USVString,
///     "body": DOMString,
///     "data": any,
///     "dir": "auto"|"ltr"|"rtl",
///     "icon": USVString,
///     "image": USVString,
///     "lang": DOMString,
///     "renotify": boolean,
///     "requireInteraction": boolean,
///     "silent": boolean,
///     "tag": DOMString,
///     "timestamp": DOMTimeStamp,
///     "title": DOMString,
///     "vibrate": number[]
///   }
/// }
/// ```
///
/// While the subscription is active, the Service Worker listens for push
/// events and creates notifications in response. Unsubscribe with
/// [unsubscribe]. [notificationClicks] notifies when a user clicks on a
/// notification.
class SwPush {
  SwPush(this._sw) {
    if (!_sw.isEnabled) {
      messages = _never();
      notificationClicks = _never();
      notificationCloses = _never();
      pushSubscriptionChanges = _never();
      subscription = _never();
      return;
    }

    messages = _sw.eventsOfType('PUSH').map((message) => message['data']);
    notificationClicks =
        _sw.eventsOfType('NOTIFICATION_CLICK').map((message) => SwNotificationEvent.fromJson(message['data']));
    notificationCloses =
        _sw.eventsOfType('NOTIFICATION_CLOSE').map((message) => SwNotificationEvent.fromJson(message['data']));
    pushSubscriptionChanges = _sw
        .eventsOfType('PUSH_SUBSCRIPTION_CHANGE')
        .map((message) => SwPushSubscriptionChange.fromJson(message['data']));

    final pushManager = _pushManager = _sw.registration.map((registration) => registration.pushManager);

    final workerDrivenSubscriptions = switchMapFuture(pushManager, (pm) => pm.getSubscription());
    subscription = Stream<SwPushSubscription?>.multi((subscriber) {
      final workerDrivenSubscription =
          workerDrivenSubscriptions.listen(subscriber.addSync,
              onError: subscriber.addErrorSync, onDone: subscriber.closeSync);
      final subscriptionChanges = _subscriptionChanges.stream.listen(subscriber.addSync);
      subscriber.onCancel = () {
        workerDrivenSubscription.cancel();
        subscriptionChanges.cancel();
      };
    }, isBroadcast: true);
  }

  final NgswCommChannel _sw;

  /// Emits the payloads of the received push notification messages.
  late final Stream<Object?> messages;

  /// Emits the payloads of the received push notification messages as well
  /// as the action the user interacted with. If no action was used the
  /// `action` is `''`.
  late final Stream<SwNotificationEvent> notificationClicks;

  /// Emits the payloads of notifications that were closed, along with the
  /// action (if any) associated with the close event (`''` if none).
  late final Stream<SwNotificationEvent> notificationCloses;

  /// Emits updates to the push subscription, including both the previous
  /// and the current values (either may be null). This allows reacting to
  /// automatic changes in push subscriptions, such as those triggered by
  /// browser expiration or key rotation.
  late final Stream<SwPushSubscriptionChange> pushSubscriptionChanges;

  /// Emits the currently active push subscription associated to the Service
  /// Worker registration, or null if there is no subscription.
  late final Stream<SwPushSubscription?> subscription;

  /// True if the Service Worker is enabled (supported by the browser and
  /// enabled via `provideServiceWorker()`).
  bool get isEnabled => _sw.isEnabled;

  Stream<SwPushManager>? _pushManager;
  final StreamController<SwPushSubscription?> _subscriptionChanges =
      StreamController<SwPushSubscription?>.broadcast(sync: true);

  /// Subscribes to Web Push Notifications, after requesting and receiving
  /// user permission. [serverPublicKey] is the application server's public
  /// (VAPID) key, base64url-encoded.
  Future<SwPushSubscription> requestSubscription({required String serverPublicKey}) async {
    final pushManager = _pushManager;
    if (!_sw.isEnabled || pushManager == null) throw StateError(errSwNotSupported);
    final options = SwPushSubscriptionOptions(
      userVisibleOnly: true,
      applicationServerKey: decodeBase64(serverPublicKey.replaceAll('_', '/').replaceAll('-', '+')),
    );
    final sub = await switchMapFuture(pushManager, (pm) => pm.subscribe(options)).first;
    _subscriptionChanges.add(sub);
    return sub;
  }

  /// Unsubscribes from Service Worker push notifications.
  ///
  /// Fails if there is no active subscription or the unsubscribe operation
  /// fails.
  Future<void> unsubscribe() async {
    if (!_sw.isEnabled) throw StateError(errSwNotSupported);
    final sub = await subscription.first;
    if (sub == null) {
      throw RuntimeError(SwRuntimeErrorCode.notSubscribedToPushNotifications,
          ngDevModeEnabled ? 'Not subscribed to push notifications.' : null);
    }
    final success = await sub.unsubscribe();
    if (!success) {
      throw RuntimeError(
          SwRuntimeErrorCode.pushSubscriptionUnsubscribeFailed, ngDevModeEnabled ? 'Unsubscribe failed!' : null);
    }
    _subscriptionChanges.add(null);
  }

  /// `atob(input)` as bytes: forgiving base64 (whitespace is ignored and
  /// padding is optional).
  static Uint8List decodeBase64(String input) {
    final compact = input.replaceAll(RegExp(r'[\t\n\f\r ]'), '');
    return base64.decode(base64.normalize(compact));
  }
}

/// RxJS `NEVER`: never emits, never completes.
Stream<T> _never<T>() => Stream<T>.multi((_) {}, isBroadcast: true);
