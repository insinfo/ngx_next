// Port of angular-cli/packages/angular/ssr/node/src/errors.ts (22.3.0): the
// global error handlers of the server.
//
// Angular attaches listeners to the Node.js process (`unhandledRejection`,
// `uncaughtException`) when an `AngularNodeAppEngine` (or `CommonEngine`) is
// created, so that an error nobody handles (an observable without an error
// callback, a rejected promise, an exception thrown in a timer) is logged
// instead of ending the server. A Dart process has no such listeners: an
// error nobody handles reaches the handler of the zone the failing code was
// scheduled in, and in the root zone it ends the process. The equivalent is
// a zone around the whole server, [runWithGlobalErrorHandlers], whose
// handler logs the errors once [attachNodeGlobalErrorHandlers] was called
// (by the constructor of `AngularIoAppEngine`, as Angular does) and leaves
// them to the enclosing zone before (the process ends, as in Node without the
// listeners). The program of the server that `ngx build` and `ngx serve`
// generate runs the `main` of "ssr.entry" in it.
//
// Node tells a rejected promise (`unhandledRejection`) from an exception
// (`uncaughtException`); Dart hands both to the same zone handler, with
// nothing telling them apart, so every error is logged as
// `uncaughtException`, with its stack trace (what `console.error` prints for
// an `Error`). Angular's handlers are a no-op with zone.js, whose own Node
// patch logs the errors: ngx_next has no zone.js, as a zoneless Angular
// application.
import 'dart:async';

import '../common/util/console.dart';

bool _attached = false;

/// Whether [attachNodeGlobalErrorHandlers] was called.
bool get nodeGlobalErrorHandlersAttached => _attached;

/// Logs, from now on, the errors nobody handles in the zones of
/// [runWithGlobalErrorHandlers] instead of ending the process (Angular's
/// `attachNodeGlobalErrorHandlers`). Only the first call does something.
void attachNodeGlobalErrorHandlers() {
  _attached = true;
}

/// Forgets [attachNodeGlobalErrorHandlers] (for tests).
void resetNodeGlobalErrorHandlersForTesting() {
  _attached = false;
}

/// Runs [body] in a zone whose errors nobody handles are logged (with
/// `console.error('uncaughtException', error)`), once
/// [attachNodeGlobalErrorHandlers] was called, and go to the enclosing zone
/// before. Runs [body] in the current zone when it is already in such a
/// zone.
R runWithGlobalErrorHandlers<R>(R Function() body) {
  if (Zone.current[_zoneKey] == true) return body();
  return runZoned(body,
      zoneValues: {_zoneKey: true},
      zoneSpecification: ZoneSpecification(handleUncaughtError: (self, parent, zone, error, stackTrace) {
        if (!_attached) {
          parent.handleUncaughtError(zone, error, stackTrace);
          return;
        }
        try {
          consoleError('uncaughtException $error\n$stackTrace');
        } catch (_) {
          // Logging must not fail the process either.
        }
      }));
}

final Object _zoneKey = Object();
