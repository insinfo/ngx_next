// Entry point of `ngsw-worker.js` (port of
// angular/packages/service-worker/worker/main.ts), compiled with
// `dart compile js` by `ngx ngsw-config --worker` (see lib/src/cli/ngsw.dart).
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../db_cache.dart';
import '../driver.dart';
import 'browser_scope.dart';

void main() {
  installMicrotaskScheduler();
  final scope = BrowserServiceWorkerScope(globalContext as web.ServiceWorkerGlobalScope);
  final adapter = BrowserAdapter(scope.registration.scope, BrowserCacheStorage(scope.caches));
  Driver(scope, adapter, CacheDatabase(adapter));
}
