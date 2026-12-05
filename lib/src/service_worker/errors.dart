// Port of angular/packages/service-worker/src/errors.ts.
export '../common/errors.dart' show RuntimeError, formatRuntimeError;

/// Error codes used in runtime code of the `service-worker` package
/// (reserved range: 5600-5699).
abstract final class SwRuntimeErrorCode {
  static const int unknownRegistrationStrategy = 5600;
  static const int serviceWorkerDisabledOrNotSupportedByThisBrowser = 5601;
  static const int notSubscribedToPushNotifications = 5602;
  static const int pushSubscriptionUnsubscribeFailed = 5603;
  static const int serviceWorkerRegistrationFailed = 5604;
}
