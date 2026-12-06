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
extension type NgZone(core.NgZone _zone) implements core.NgZone {
  /// Whether the current zone is an Angular zone.
  static bool isInAngularZone() => core.NgZone.isInAngularZone();

  /// Whether the code runs inside the Angular zone.
  bool get inInnerZone => core.NgZone.isInAngularZone();

  /// Whether the code runs outside the Angular zone.
  bool get inOuterZone => !core.NgZone.isInAngularZone();

  /// Runs [callback] in the Angular zone, reporting its error instead of
  /// throwing it.
  void runGuarded(void Function() callback) => _zone.runGuarded<void>(callback);

  /// Whether the zone is running code (not stable).
  bool get isRunning => !_zone.isStable;

  /// Fires when the zone starts running code (Angular's `onUnstable`).
  Stream<void> get onTurnStart => _zone.onUnstable;

  /// Fires when the zone finished running code and has no pending
  /// microtasks (Angular's `onStable`).
  Stream<void> get onTurnDone => _zone.onStable;

  /// Fires when the microtask queue of a turn is empty.
  Stream<void> get onEventDone => _zone.onMicrotaskEmpty;

  /// Errors thrown in the zone.
  Stream<UncaughtError> get onUncaughtError =>
      _zone.onError.map((e) => UncaughtError(e, e is Error ? e.stackTrace ?? StackTrace.empty : StackTrace.empty));

  /// Runs [callback] once the current turn is done.
  void runAfterChangesObserved(void Function() callback) {
    if (_zone.isStable && !_zone.hasPendingMicrotasks) {
      scheduleMicrotask(callback);
    } else {
      _zone.onStable.first.then((_) => scheduleMicrotask(callback));
    }
  }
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
