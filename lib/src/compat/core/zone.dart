// AngularDart `NgZone` API (ngdart 8.0.0-dev.4 lib/src/core/zone/ng_zone.dart)
// and `ExceptionHandler` (lib/src/core/exception_handler.dart) on top of the
// ngx_next zone and error handler.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
library;

import 'dart:async';

import '../../common/util/console.dart' show consoleError;
import '../../core/zone/ng_zone.dart' as core;

/// An error thrown in the Angular zone (ngdart `UncaughtError`).
class UncaughtError {
  UncaughtError(this.error, this.stackTrace);
  final Object error;
  final StackTrace stackTrace;
}

/// AngularDart's `NgZone` API on the ngx_next zone (as a DI token, the
/// ngx_next `NgZone`).
extension type NgZone._(core.NgZone _zone) implements core.NgZone {
  /// Creates an Angular zone forked from the current zone (ngdart's
  /// `NgZone()`, which has no long stack traces).
  factory NgZone() => NgZone._(core.NgZone());

  /// Whether the current zone is an Angular zone.
  static bool isInAngularZone() => core.NgZone.isInAngularZone();

  /// Whether the code runs inside the Angular zone.
  bool get inInnerZone => core.NgZone.isInAngularZone();

  /// Whether the code runs outside the Angular zone.
  bool get inOuterZone => !core.NgZone.isInAngularZone();

  /// Runs [callback] in the Angular zone, reporting its error instead of
  /// throwing it.
  void runGuarded(void Function() callback) => _zone.runGuarded<void>(callback);

  /// Whether the zone is running the code of a turn. It is not during change
  /// detection, which comes after it.
  bool get isRunning => core.isNgZoneRunning(_zone);

  /// Whether timers of the zone are waiting to run. As in ngdart, periodic
  /// timers do not count: an application with one is stable for `Testability`.
  bool get hasPendingMacrotasks => core.hasPendingOneShotTimers(_zone);

  /// Fires when the zone starts running code (Angular's `onUnstable`).
  Stream<void> get onTurnStart => _zone.onUnstable;

  /// Fires when the zone finished running code and has no pending
  /// microtasks (Angular's `onStable`).
  Stream<void> get onTurnDone => _zone.onStable;

  /// Fires when the microtask queue of a turn is empty.
  Stream<void> get onEventDone => _zone.onMicrotaskEmpty;

  /// The uncaught errors of the zone, with their stack traces.
  ///
  /// In an AngularDart application (`runApp`, ngtest's `NgTestBed`), these
  /// are the errors reported to the application's error handler, as in
  /// ngdart, whose change detection runs guarded by the zone: the errors
  /// thrown in the zone and those thrown by change detection.
  Stream<UncaughtError> get onUncaughtError {
    final app = _applicationErrors[_zone];
    if (app != null) return app.stream;
    void Function()? remove;
    late final StreamController<UncaughtError> controller;
    controller = StreamController<UncaughtError>.broadcast(
      sync: true,
      onListen: () => remove = core.listenToNgZoneErrors(_zone, (e, s) => controller.add(UncaughtError(e, s))),
      onCancel: () {
        remove?.call();
        remove = null;
      },
    );
    return controller.stream;
  }

  /// Runs [callback] once the current turn is done, or in a microtask when
  /// the zone is not [isRunning].
  void runAfterChangesObserved(void Function() callback) {
    if (isRunning) {
      onTurnDone.first.whenComplete(() => scheduleMicrotask(callback));
    } else {
      scheduleMicrotask(callback);
    }
  }
}

/// Whether [zone] (the zone a timer or a microtask was created in, for
/// example) is [ngZone]'s Angular zone or one of its descendants (ngdart's
/// `inAngularZone`, from `package:ngdart/experimental.dart`).
bool inAngularZone(core.NgZone ngZone, Zone zone) => core.isZoneInNgZone(ngZone, zone);

/// The streams of errors of the zones of AngularDart applications.
final Expando<StreamController<UncaughtError>> _applicationErrors = Expando('ngxCompatApplicationErrors');

/// Makes the [NgZone.onUncaughtError] of [zone] report the errors given to
/// [reportApplicationError] (called by the error handler of AngularDart
/// applications) instead of the zone's own errors, which the application's
/// error handler also receives.
void registerApplicationZone(core.NgZone zone) {
  _applicationErrors[zone] ??= StreamController<UncaughtError>.broadcast(sync: true);
}

/// Reports an error of the application whose zone is [zone] to the
/// [NgZone.onUncaughtError] listeners.
void reportApplicationError(core.NgZone zone, Object error, StackTrace? stackTrace) {
  _applicationErrors[zone]?.add(UncaughtError(error, stackTrace ?? StackTrace.empty));
}

/// Reports errors of the application (ngdart `ExceptionHandler`). Provide a
/// subclass to replace it: `runApp` routes the ngx_next `ErrorHandler` to the
/// `ExceptionHandler` of the application's injector.
class ExceptionHandler {
  const ExceptionHandler();

  /// Formats an exception and its stack trace for logging.
  static String exceptionToString(Object exception, [Object? stackTrace, String? reason]) {
    final buffer = StringBuffer()..writeln('EXCEPTION: $exception');
    if (stackTrace != null) {
      buffer
        ..writeln('STACKTRACE: ')
        ..writeln(stackTrace.toString());
    }
    return buffer.toString();
  }

  /// Reports [exception].
  void call(Object exception, [Object? stackTrace, String? reason]) {
    consoleError(exceptionToString(exception, stackTrace, reason));
  }
}
