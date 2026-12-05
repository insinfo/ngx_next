// Entry point of `safety-worker.js` (port of
// angular/packages/service-worker/safety-worker.js).
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../safety_worker.dart';
import 'browser_scope.dart';

void main() {
  installMicrotaskScheduler();
  final scope = BrowserServiceWorkerScope(globalContext as web.ServiceWorkerGlobalScope);
  installSafetyWorker(scope, BrowserCacheStorage(scope.caches), consoleLog);
}
