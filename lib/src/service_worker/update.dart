// Port of angular/packages/service-worker/src/update.ts.
import 'dart:async';

import '../core/view/view.dart' show ngDevModeEnabled;
import 'errors.dart';
import 'low_level.dart';

/// Subscribe to update notifications from the Service Worker, trigger update
/// checks, and forcibly activate updates.
///
/// Provided by `provideServiceWorker()`; inject it with
/// `inject<SwUpdate>(SwUpdate)`.
class SwUpdate {
  SwUpdate(this._sw) {
    if (!_sw.isEnabled) {
      versionUpdates = _never<VersionEvent>();
      unrecoverable = _never<UnrecoverableStateEvent>();
      return;
    }
    versionUpdates = _sw
        .eventsOfType(const ['VERSION_DETECTED', 'VERSION_INSTALLATION_FAILED', 'VERSION_READY', 'NO_NEW_VERSION_DETECTED'])
        .map((event) => VersionEvent.fromMessage(event)!);
    unrecoverable = _sw
        .eventsOfType('UNRECOVERABLE_STATE')
        .map((event) => UnrecoverableStateEvent(reason: '${event['reason']}'));
  }

  final NgswCommChannel _sw;

  /// Emits a [VersionDetectedEvent] whenever a new version is detected on
  /// the server, a [VersionInstallationFailedEvent] whenever checking for or
  /// downloading a new version fails, a [VersionReadyEvent] whenever a new
  /// version has been downloaded and is ready for activation and a
  /// [NoNewVersionDetectedEvent] when a check found no new version.
  late final Stream<VersionEvent> versionUpdates;

  /// Emits an [UnrecoverableStateEvent] whenever the version of the app used
  /// by the service worker to serve this client is in a broken state that
  /// cannot be recovered from without a full page reload.
  late final Stream<UnrecoverableStateEvent> unrecoverable;

  /// True if the Service Worker is enabled (supported by the browser and
  /// enabled via `provideServiceWorker()`).
  bool get isEnabled => _sw.isEnabled;

  Future<bool>? _ongoingCheckForUpdate;

  /// Checks for an update and waits until the new version is downloaded from
  /// the server and ready for activation.
  ///
  /// Completes with `true` if a new version was found and is ready to be
  /// activated, `false` if no new version was found; fails if any error
  /// occurs. Concurrent calls share the same check.
  Future<bool> checkForUpdate() {
    if (!_sw.isEnabled) return Future.error(StateError(errSwNotSupported));
    final ongoing = _ongoingCheckForUpdate;
    if (ongoing != null) return ongoing;
    final nonce = _sw.generateNonce();
    return _ongoingCheckForUpdate = _sw
        .postMessageWithOperation('CHECK_FOR_UPDATES', {'nonce': nonce}, nonce)
        .whenComplete(() => _ongoingCheckForUpdate = null);
  }

  /// Updates the current client (i.e. browser tab) to the latest version
  /// that is ready for activation.
  ///
  /// In most cases, you should not use this method and instead should update
  /// a client by reloading the page.
  ///
  /// Updating a client without reloading can easily result in a broken
  /// application due to a version mismatch between the application shell and
  /// other page resources, such as lazy-loaded chunks, whose filenames may
  /// change between versions. Only use this method if you are certain it is
  /// safe for your specific use case.
  ///
  /// Completes with `true` if an update was activated successfully, `false`
  /// if no update was available (for example, the client was already on the
  /// latest version); fails if any error occurs.
  Future<bool> activateUpdate() {
    if (!_sw.isEnabled) {
      return Future.error(RuntimeError(SwRuntimeErrorCode.serviceWorkerDisabledOrNotSupportedByThisBrowser,
          ngDevModeEnabled ? errSwNotSupported : null));
    }
    final nonce = _sw.generateNonce();
    return _sw.postMessageWithOperation('ACTIVATE_UPDATE', {'nonce': nonce}, nonce);
  }
}

/// RxJS `NEVER`: never emits, never completes.
Stream<T> _never<T>() => Stream<T>.multi((_) {}, isBroadcast: true);
