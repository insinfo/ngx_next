// Port of angular/packages/service-worker/safety-worker.js: a "kill switch"
// worker. Deployed in place of `ngsw-worker.js`, it takes over from the
// installed worker, unregisters itself and deletes all `ngsw:` caches, so
// that clients go back to the network.
import 'scope.dart';

final RegExp _ngswCacheName = RegExp('^ngsw:');

/// Installs the safety worker's event handlers on [scope]. [caches] is the
/// origin's raw `CacheStorage` (not namespaced); [log] is `console.log`.
void installSafetyWorker(SwGlobalScope scope, SwCacheStorage caches, void Function(String message) log) {
  scope.addEventListener('install', (event) {
    scope.skipWaiting();
  });

  scope.addEventListener('activate', (event) {
    final e = event as SwExtendableEvent;
    e.waitUntil(scope.clients.claim());

    e.waitUntil(scope.registration.unregister().then<void>((_) {
      log('NGSW Safety Worker - unregistered old service worker');
    }));

    e.waitUntil(caches.keys().then((cacheNames) {
      final ngswCacheNames = cacheNames.where(_ngswCacheName.hasMatch);
      return Future.wait([for (final name in ngswCacheNames) caches.delete(name)]);
    }));
  });
}
