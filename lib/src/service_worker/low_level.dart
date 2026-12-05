// Port of angular/packages/service-worker/src/low_level.ts.
//
// Observables are Dart streams (see `package:ngx_next/http.dart` for the
// conventions): Angular's Subjects are broadcast streams delivering events
// synchronously; its cold Observables are `Stream.multi` streams, which do
// the work on each `listen()` and also deliver synchronously (`addSync`,
// as RxJS subscribers are called synchronously); `take(1)` + promise is
// `first`.
import 'dart:async';
import 'dart:math' as math;

import '../core/application_ref.dart' show ApplicationRef;
import '../core/di/injector.dart';
import '../core/view/view.dart' show ngDevModeEnabled;
import 'container.dart';
import 'errors.dart';

const String errSwNotSupported = 'Service workers are disabled or not supported by this browser';

/// A version of the application: its manifest hash and the `appData` of its
/// `ngsw-config.json`.
class SwVersion {
  const SwVersion({required this.hash, this.appData});

  factory SwVersion.fromJson(Object? json) {
    final map = json is Map ? json : const {};
    return SwVersion(hash: '${map['hash']}', appData: map['appData']);
  }

  final String hash;
  final Object? appData;

  @override
  bool operator ==(Object other) => other is SwVersion && other.hash == hash && _deepEquals(other.appData, appData);

  @override
  int get hashCode => hash.hashCode;

  @override
  String toString() => 'SwVersion($hash${appData == null ? '' : ', $appData'})';
}

/// Events emitted by `SwUpdate.versionUpdates` (Angular's `VersionEvent`
/// union, discriminated by [type]).
sealed class VersionEvent {
  const VersionEvent();

  /// `VERSION_DETECTED`, `VERSION_INSTALLATION_FAILED`, `VERSION_READY` or
  /// `NO_NEW_VERSION_DETECTED`.
  String get type;

  /// Parses a message from the worker, or returns null for other messages.
  static VersionEvent? fromMessage(Map<String, Object?> data) => switch (data['type']) {
        'VERSION_DETECTED' => VersionDetectedEvent(version: SwVersion.fromJson(data['version'])),
        'VERSION_INSTALLATION_FAILED' => VersionInstallationFailedEvent(
            version: SwVersion.fromJson(data['version']), error: '${data['error']}'),
        'VERSION_READY' => VersionReadyEvent(
            currentVersion: SwVersion.fromJson(data['currentVersion']),
            latestVersion: SwVersion.fromJson(data['latestVersion'])),
        'NO_NEW_VERSION_DETECTED' => NoNewVersionDetectedEvent(version: SwVersion.fromJson(data['version'])),
        _ => null,
      };
}

/// The service worker checked the version of the app on the server and
/// didn't find a new version that it doesn't have already downloaded.
class NoNewVersionDetectedEvent extends VersionEvent {
  const NoNewVersionDetectedEvent({required this.version});
  @override
  String get type => 'NO_NEW_VERSION_DETECTED';
  final SwVersion version;
}

/// The service worker detected a new version of the app on the server and
/// is about to start downloading it.
class VersionDetectedEvent extends VersionEvent {
  const VersionDetectedEvent({required this.version});
  @override
  String get type => 'VERSION_DETECTED';
  final SwVersion version;
}

/// The installation of a new version failed. It may be used for
/// logging/monitoring purposes.
class VersionInstallationFailedEvent extends VersionEvent {
  const VersionInstallationFailedEvent({required this.version, required this.error});
  @override
  String get type => 'VERSION_INSTALLATION_FAILED';
  final SwVersion version;
  final String error;
}

/// A new version of the app is available.
class VersionReadyEvent extends VersionEvent {
  const VersionReadyEvent({required this.currentVersion, required this.latestVersion});
  @override
  String get type => 'VERSION_READY';
  final SwVersion currentVersion;
  final SwVersion latestVersion;
}

/// The version of the app used by the service worker to serve this client
/// is in a broken state that cannot be recovered from and a full page reload
/// is required.
///
/// For example, the service worker may not be able to retrieve a required
/// resource, neither from the cache nor from the server. This could happen
/// if a new version is deployed to the server and the service worker cache
/// has been partially cleaned by the browser, removing some files of a
/// previous app version but not all.
class UnrecoverableStateEvent {
  const UnrecoverableStateEvent({required this.reason});
  String get type => 'UNRECOVERABLE_STATE';
  final String reason;
}

/// An operation requested with [NgswCommChannel.postMessageWithOperation]
/// failed in the worker; [message] is the worker's error.
class SwOperationError implements Exception {
  SwOperationError(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The communication channel with the service worker (messages, events,
/// registration).
class NgswCommChannel {
  /// [serviceWorker] is null when service workers are disabled or not
  /// supported; [injector] (optional) supplies the `ApplicationRef` whose
  /// destruction removes the listeners.
  NgswCommChannel(this._serviceWorker, [Injector? injector]) {
    final serviceWorker = _serviceWorker;
    if (serviceWorker == null) {
      worker = registration = _errorStream<Never>();
      this.events = _errorStream<Never>();
      return;
    }

    SwServiceWorker? currentWorker;
    final workerSubject = StreamController<SwServiceWorker>.broadcast(sync: true);
    worker = Stream<SwServiceWorker>.multi((subscriber) {
      if (currentWorker != null) subscriber.addSync(currentWorker!);
      final sub = workerSubject.stream.listen(subscriber.addSync);
      subscriber.onCancel = sub.cancel;
    }, isBroadcast: true);

    void updateController() {
      final controller = serviceWorker.controller;
      if (controller == null) return;
      currentWorker = controller;
      workerSubject.add(controller);
    }

    serviceWorker.addControllerChangeListener(updateController);
    updateController();

    registration = _switchMapFuture(worker, (_) async {
      final registration = await serviceWorker.getRegistration();
      // `getRegistration()` may return null in non-secure contexts or
      // incognito mode, where service worker registration might not be
      // allowed.
      if (registration == null) {
        throw RuntimeError(SwRuntimeErrorCode.serviceWorkerDisabledOrNotSupportedByThisBrowser,
            ngDevModeEnabled ? errSwNotSupported : null);
      }
      return registration;
    });

    final eventsSubject = StreamController<Map<String, Object?>>.broadcast(sync: true);
    events = eventsSubject.stream;

    void messageListener(Object? data) {
      if (data is Map && _truthy(data['type'])) eventsSubject.add(data.cast<String, Object?>());
    }

    serviceWorker.addMessageListener(messageListener);

    // The injector is optional to avoid breaking changes.
    final appRef = injector?.get<ApplicationRef?>(ApplicationRef, optional: true);
    appRef?.onDestroy(() {
      serviceWorker.removeControllerChangeListener(updateController);
      serviceWorker.removeMessageListener(messageListener);
    });
  }

  final SwContainer? _serviceWorker;

  /// The worker controlling the page: the current one on listen (if any),
  /// then each new controller.
  late final Stream<SwServiceWorker> worker;

  /// The registration, for each controller.
  late final Stream<SwRegistration> registration;

  /// Messages from the worker that have a `type`.
  late final Stream<Map<String, Object?>> events;

  /// Posts `{action, ...payload}` to the worker (once there is one).
  Future<void> postMessage(String action, Map<String, Object?> payload) =>
      worker.first.then((sw) => sw.postMessage({'action': action, ...payload}));

  /// Posts a message and completes with the result of the
  /// `OPERATION_COMPLETED` event with [operationNonce] (or fails with its
  /// error).
  Future<bool> postMessageWithOperation(String type, Map<String, Object?> payload, int operationNonce) async {
    final waitForOperationCompleted = this.waitForOperationCompleted(operationNonce);
    final postMessage = this.postMessage(type, payload);
    // Like `Promise.all`: fails with the first error.
    final results = await Future.wait<Object?>([postMessage, waitForOperationCompleted], eagerError: true);
    return results[1]! as bool;
  }

  int generateNonce() => (_random.nextDouble() * 10000000).round();

  /// Events whose `type` is [type] (a `String`) or one of [type] (an
  /// `Iterable<String>`).
  Stream<Map<String, Object?>> eventsOfType(Object type) {
    if (type is String) return events.where((event) => event['type'] == type);
    final types = (type as Iterable<Object?>).toSet();
    return events.where((event) => types.contains(event['type']));
  }

  /// The next event of [type].
  Stream<Map<String, Object?>> nextEventOfType(String type) => eventsOfType(type).take(1);

  /// The result of the `OPERATION_COMPLETED` event with [nonce]; fails with
  /// a [SwOperationError] carrying the worker's error.
  Future<bool> waitForOperationCompleted(int nonce) =>
      eventsOfType('OPERATION_COMPLETED').where((event) => event['nonce'] == nonce).first.then((event) {
        final result = event['result'];
        if (result != null) return result as bool;
        throw SwOperationError('${event['error']}');
      });

  bool get isEnabled => _serviceWorker != null;
}

final math.Random _random = math.Random();

/// A stream that fails each listener with "not supported" (Angular's
/// `new Observable(subscriber => subscriber.error(...))`).
Stream<T> _errorStream<T>() => Stream<T>.multi((subscriber) {
      subscriber
        ..addError(RuntimeError(SwRuntimeErrorCode.serviceWorkerDisabledOrNotSupportedByThisBrowser,
            ngDevModeEnabled ? errSwNotSupported : null))
        ..close();
    }, isBroadcast: true);

/// RxJS `switchMap` with a future-returning [project]: each source event
/// starts [project]; only the result of the latest one is emitted. An error
/// terminates the stream (like an Observable error).
Stream<R> switchMapFuture<T, R>(Stream<T> source, Future<R> Function(T value) project) =>
    _switchMapFuture(source, project);

Stream<R> _switchMapFuture<T, R>(Stream<T> source, Future<R> Function(T value) project) =>
    Stream<R>.multi((subscriber) {
      var generation = 0;
      var closed = false;
      late StreamSubscription<T> sub;
      void fail(Object error, StackTrace stack) {
        if (closed) return;
        closed = true;
        sub.cancel();
        subscriber
          ..addErrorSync(error, stack)
          ..closeSync();
      }

      sub = source.listen(
        (value) {
          final current = ++generation;
          Future<R> result;
          try {
            result = project(value);
          } catch (e, s) {
            fail(e, s);
            return;
          }
          result.then((r) {
            if (!closed && current == generation) subscriber.addSync(r);
          }, onError: (Object e, StackTrace s) {
            if (current == generation) fail(e, s);
          });
        },
        onError: fail,
        onDone: () {
          // RxJS completes once the source and the inner observable complete;
          // the inner futures complete on their own.
        },
      );
      subscriber.onCancel = () {
        closed = true;
        return sub.cancel();
      };
    }, isBroadcast: true);

/// JavaScript truthiness of a JSON value.
bool _truthy(Object? v) => v != null && v != false && v != '' && v != 0 && !(v is double && v.isNaN);

bool _deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_deepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
