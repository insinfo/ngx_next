// Port of angular/packages/service-worker/worker/src/driver.ts.
import 'dart:async';
import 'dart:math' as math;

import 'adapter.dart';
import 'api.dart';
import 'app_version.dart';
import 'database.dart';
import 'db_cache.dart';
import 'debug.dart';
import 'error.dart';
import 'idle.dart';
import 'js_compat.dart';
import 'manifest.dart';
import 'msg.dart';
import 'scope.dart';

typedef ClientId = String;

const int _idleDelay = 5000;
const int _maxIdleDelay = 30000;

const int _supportedConfigVersion = 1;

const List<String> _notificationOptionNames = [
  'actions',
  'badge',
  'body',
  'data',
  'dir',
  'icon',
  'image',
  'lang',
  'renotify',
  'requireInteraction',
  'silent',
  'tag',
  'timestamp',
  'title',
  'vibrate',
];

final math.Random _random = math.Random();

final RegExp _localhostRe =
    RegExp(r'(?:^https?:\/\/)?(?:(?:^|[^\w.])localhost|\[::1\]|127(?:\.\d{1,3}){3})(?::\d+)?(?:\/.*)?$');

/// Whether a service worker registration [scope] URL corresponds to
/// localhost (where versions are initialized eagerly instead of when idle).
bool isLocalhost(String scope) => _localhostRe.hasMatch(scope);

final RegExp _bypassRe = RegExp(r'[?&]ngsw-bypass(?:[=&]|$)', caseSensitive: false);

/// The readiness condition under which the worker is operating.
enum DriverReadyState {
  /// The SW is operating in a normal mode, responding to all traffic.
  normal('NORMAL'),

  /// The SW does not have a clean installation of the latest version of the
  /// app, but older cached versions are safe to use so long as they don't
  /// try to fetch new dependencies. This is a degraded state.
  existingClientsOnly('EXISTING_CLIENTS_ONLY'),

  /// The SW has decided that caching is completely unreliable, and is
  /// forgoing request handling until the next restart.
  safeMode('SAFE_MODE');

  const DriverReadyState(this.label);

  /// The name used by Angular (`DriverReadyState[state]`), e.g. on the debug
  /// page.
  final String label;
}

/// The service worker: handles the worker's events, serves requests from the
/// cached application versions and keeps them up to date.
class Driver implements Debuggable, UpdateSource {
  Driver(this._scope, this._adapter, this._db) {
    _controlTable = _db.open('control');
    _ngswStatePath = _adapter.parseUrl('ngsw/state', _scope.registration.scope).path;

    // Set up all the event handlers that the SW needs.

    // The install event is triggered when the service worker is first
    // installed.
    _scope.addEventListener('install', (event) {
      // SW code updates are separate from application updates, so code
      // updates are almost as straightforward as restarting the SW. Because of
      // this, it's always safe to skip waiting until application tabs are
      // closed, and activate the new SW version immediately.
      (event as SwExtendableEvent).waitUntil(_scope.skipWaiting());
    });

    // The activate event is triggered when this version of the service worker
    // is first activated.
    _scope.addEventListener('activate', (event) {
      // As above, it's safe to take over from existing clients immediately,
      // since the new SW version will continue to serve the old application.
      (event as SwExtendableEvent).waitUntil(_scope.clients.claim());

      // Rather than wait for the first fetch event, which may not arrive until
      // the next time the application is loaded, the SW takes advantage of
      // the activation event to schedule initialization. However, if this
      // were run in the context of the 'activate' event, waitUntil() here
      // would cause fetch events to block until initialization completed.
      // Thus, the SW does a postMessage() to itself, to schedule a new event
      // loop iteration with an entirely separate event context. The SW will be
      // kept alive by waitUntil() within that separate context while
      // initialization proceeds, while at the same time the activation event
      // is allowed to resolve and traffic starts being served.
      _scope.registration.active?.postMessage(const {'action': 'INITIALIZE'});
    });

    // Handle the fetch, message, push, notificationclick, notificationclose,
    // pushsubscriptionchange, messageerror and unhandledrejection events.
    _scope.addEventListener('fetch', (event) => _onFetch(event as SwFetchEvent));
    _scope.addEventListener('message', (event) => _onMessage(event as SwExtendableMessageEvent));
    _scope.addEventListener('push', (event) => _onPush(event as SwPushEvent));
    _scope.addEventListener('notificationclick', (event) => _onClick(event as SwNotificationEvent));
    _scope.addEventListener('notificationclose', (event) => _onClose(event as SwNotificationEvent));
    _scope.addEventListener(
        'pushsubscriptionchange', (event) => _onPushSubscriptionChange(event as SwPushSubscriptionChangeEvent));
    _scope.addEventListener('messageerror', (event) => _onMessageError(event as SwExtendableMessageEvent));
    _scope.addEventListener('unhandledrejection', (event) => _onUnhandledRejection(event as SwPromiseRejectionEvent));

    // The debugger generates debug pages in response to debugging requests.
    debugger = DebugHandler(this, _adapter);

    // The IdleScheduler will execute idle tasks after a given delay.
    idle = IdleScheduler(_adapter, _idleDelay, _maxIdleDelay, debugger);
  }

  final SwGlobalScope _scope;
  final Adapter _adapter;
  final Database _db;

  /// The current readiness condition. Controls whether the SW attempts to
  /// respond to some or all requests.
  DriverReadyState state = DriverReadyState.normal;
  String _stateMessage = '(nominal)';

  /// Whether the SW is in an initialized state or not: null until
  /// initialization is attempted. Before initialization, it's not legal to
  /// respond to requests.
  Future<void>? initialized;

  /// Client IDs to the manifest hash of the application version used to serve
  /// them. Every hash in here is also in [_versions].
  final Map<ClientId, ManifestHash> _clientVersionMap = {};

  /// Manifest hashes to the [AppVersion] instances for those manifests.
  final Map<ManifestHash, AppVersion> _versions = {};

  /// The latest version fetched from the server (valid after
  /// initialization).
  ManifestHash? _latestHash;

  int? _lastUpdateCheck;

  /// Whether there is a check for updates currently scheduled due to
  /// navigation.
  bool _scheduledNavUpdateCheck = false;

  /// Whether an invalid `only-if-cached` request has been logged (see
  /// [_onFetch]).
  bool _loggedInvalidOnlyIfCachedRequest = false;

  late final String _ngswStatePath;

  /// Executes tasks when the SW is not doing any other work (not processing
  /// any other requests).
  late final IdleScheduler idle;

  late final DebugHandler debugger;

  /// The control DB table.
  late final Future<Table> _controlTable;

  /// The handler for fetch events.
  ///
  /// This is the transition point between the synchronous event handler and
  /// the asynchronous execution that eventually completes `respondWith()` and
  /// `waitUntil()`.
  void _onFetch(SwFetchEvent event) {
    final req = event.request;
    final scopeUrl = _scope.registration.scope;
    final requestUrlObj = _adapter.parseUrl(req.url, scopeUrl);

    if (req.headers.has('ngsw-bypass') || _bypassRe.hasMatch(requestUrlObj.search)) return;

    // The only thing that is served unconditionally is the debug page.
    if (requestUrlObj.path == _ngswStatePath) {
      // Allow the debugger to handle the request, but don't affect SW state in
      // any other way.
      event.respondWith(debugger.handleFetch(req));
      return;
    }

    // If the SW is in a broken state where it's not safe to handle requests at
    // all, returning causes the request to fall back on the network. This is
    // preferred over `respondWith(fetch(req))` because the latter still shows
    // in DevTools that the request was handled by the SW.
    if (state == DriverReadyState.safeMode) {
      // Even though the worker is in safe mode, idle tasks still need to
      // happen so things like update checks, etc. can take place.
      event.waitUntil(idle.trigger());
      return;
    }

    // Although "passive mixed content" (like images) only produces a warning
    // without a ServiceWorker, fetching it via a ServiceWorker results in an
    // error. Let such requests be handled by the browser, since handling with
    // the ServiceWorker would fail anyway (angular/angular#23012).
    if (requestUrlObj.origin.startsWith('http:') && scopeUrl.startsWith('https:')) {
      // Still, log the incident for debugging purposes.
      debugger.log('Ignoring passive mixed content request: Driver.fetch(${req.url})');
      return;
    }

    // When opening DevTools in Chrome, a request is made for the current URL
    // (and possibly related resources, e.g. scripts) with
    // `cache: 'only-if-cached'` and `mode: 'no-cors'`. These requests will
    // eventually fail, because `only-if-cached` is only allowed to be used
    // with `mode: 'same-origin'`. This is likely a bug in Chrome DevTools.
    // Avoid handling such requests (angular/angular#22362).
    // TODO(ngx): remove once no longer necessary (Angular's TODO(gkalpak)).
    if (req.cache == 'only-if-cached' && req.mode != 'same-origin') {
      // Log the incident only the first time it happens, to avoid spamming the
      // logs.
      if (!_loggedInvalidOnlyIfCachedRequest) {
        _loggedInvalidOnlyIfCachedRequest = true;
        debugger.log("Ignoring invalid request: 'only-if-cached' can be set only with 'same-origin' mode",
            'Driver.fetch(${req.url}, cache: ${req.cache}, mode: ${req.mode})');
      }
      return;
    }

    // Past this point, the SW commits to handling the request itself. This
    // could still fail (and result in `state` being set to `SAFE_MODE`), but
    // even in that case the SW will still deliver a response.
    event.respondWith(_handleFetch(event));
  }

  /// The handler for message events.
  void _onMessage(SwExtendableMessageEvent event) {
    // Ignore message events when the SW is in safe mode, for now.
    if (state == DriverReadyState.safeMode) return;

    // If the message doesn't have the expected signature, ignore it.
    final data = event.data;
    if (data is! Map || !_truthy(data['action'])) return;
    final msg = data.cast<String, Object?>();

    event.waitUntil(() async {
      // Initialization is the only event which is sent directly from the SW to
      // itself, and thus `event.source` is not a `Client`. Handle it here,
      // before the check for `Client` sources.
      if (msg['action'] == 'INITIALIZE') return _ensureInitialized(event);

      // Only messages from true clients are accepted past this point.
      final source = event.source;
      if (!_adapter.isClient(source)) return;

      // Handle the message and keep the SW alive until it's handled.
      await _ensureInitialized(event);
      await _handleMessage(msg, source! as SwClient);
    }());
  }

  void _onPush(SwPushEvent msg) {
    // Push notifications without data have no effect.
    final data = msg.data;
    if (data == null) return;

    // Handle the push and keep the SW alive until it's handled.
    msg.waitUntil(_handlePush(data.json()));
  }

  void _onClick(SwNotificationEvent event) {
    // Handle the click event and keep the SW alive until it's handled.
    event.waitUntil(_handleClick(event.notification, event.action));
  }

  void _onClose(SwNotificationEvent event) {
    // Handle the close event and keep the SW alive until it's handled.
    event.waitUntil(_handleClose(event.notification, event.action));
  }

  void _onPushSubscriptionChange(SwPushSubscriptionChangeEvent event) {
    // Handle the pushsubscriptionchange event and keep the SW alive until it's
    // handled.
    event.waitUntil(_handlePushSubscriptionChange(event));
  }

  void _onMessageError(SwExtendableMessageEvent event) {
    // Handle message deserialization errors that occur when receiving messages
    // that cannot be deserialized, typically due to corrupted data or
    // unsupported formats.
    debugger.log('Message error occurred - data could not be deserialized',
        'Driver.onMessageError(origin: ${event.origin})');
  }

  void _onUnhandledRejection(SwPromiseRejectionEvent event) {
    // Handle unhandled promise rejections in the service worker. This is for
    // debugging and preventing silent failures.
    debugger.log('Unhandled promise rejection occurred',
        'Driver.onUnhandledRejection(reason: ${jsErrorString(event.reason)})');
  }

  Future<void> _ensureInitialized(SwExtendableEvent event) async {
    // Since the SW may have just been started, it may or may not have been
    // initialized already. `initialized` will be null if initialization has
    // not yet been attempted, or will be a Future which will complete
    // (successfully or unsuccessfully) if it has.
    final existing = initialized;
    if (existing != null) return existing;

    // Initialization has not yet been attempted, so attempt it. This should
    // only ever happen once per SW instantiation.
    try {
      final init = initialized = _initialize();
      await init;
    } catch (error) {
      // If initialization fails, the SW needs to enter a safe state, where it
      // declines to respond to network requests.
      state = DriverReadyState.safeMode;
      _stateMessage = 'Initialization failed due to error: ${errorToString(error)}';
      rethrow;
    } finally {
      // Regardless if initialization succeeded, background tasks still need to
      // happen.
      event.waitUntil(idle.trigger());
    }
  }

  Future<void> _handleMessage(Map<String, Object?> msg, SwClient from) async {
    if (isMsgCheckForUpdates(msg)) {
      final action = checkForUpdate();
      await _completeOperation(from, action, msg['nonce']);
    } else if (isMsgActivateUpdate(msg)) {
      final action = updateClient(from);
      await _completeOperation(from, action, msg['nonce']);
    }
  }

  Future<void> _handlePush(Object? data) async {
    await broadcast({'type': 'PUSH', 'data': data});
    if (data is! Map) return;
    final notification = data['notification'];
    if (notification is! Map || !_truthy(notification['title'])) return;
    final options = <String, Object?>{
      for (final name in _notificationOptionNames)
        if (notification.containsKey(name)) name: notification[name],
    };
    await _scope.registration.showNotification(notification['title'].toString(), options);
  }

  Future<void> _handleClick(SwNotification notification, String? action) async {
    notification.close();

    // `name in notification`: the properties are on the prototype, so
    // `hasOwnProperty` would not work.
    final options = _notificationOptions(notification);

    final notificationAction = action == null || action.isEmpty ? 'default' : action;

    final data = notification['data'];
    final onActionClicks = data is Map ? data['onActionClick'] : null;
    final onActionClick = onActionClicks is Map ? onActionClicks[notificationAction] : null;
    final clickConfig = onActionClick is Map ? onActionClick : null;

    final urlToOpen = _adapter.resolveUrl(clickConfig?['url']?.toString() ?? '', _scope.registration.scope);

    switch (clickConfig?['operation']) {
      case 'openWindow':
        await _scope.clients.openWindow(urlToOpen);
      case 'focusLastFocusedOrOpen':
        final matchingClient = await _getLastFocusedMatchingClient(_scope);
        if (matchingClient != null) {
          await matchingClient.focus();
        } else {
          await _scope.clients.openWindow(urlToOpen);
        }
      case 'navigateLastFocusedOrOpen':
        var matchingClient = await _getLastFocusedMatchingClient(_scope);
        if (matchingClient != null) {
          matchingClient = await matchingClient.navigate(urlToOpen);
          await matchingClient?.focus();
        } else {
          await _scope.clients.openWindow(urlToOpen);
        }
      case 'sendRequest':
        await _scope.fetch(_adapter.newRequest(urlToOpen));
      default:
        break;
    }

    await broadcast({
      'type': 'NOTIFICATION_CLICK',
      'data': {'action': action, 'notification': options},
    });
  }

  /// Handles the closing of a notification by extracting its options and
  /// broadcasting a `NOTIFICATION_CLOSE` message.
  ///
  /// This is typically called when a notification is dismissed by the user
  /// or closed programmatically, and relays that information to clients
  /// listening for service worker events.
  Future<void> _handleClose(SwNotification notification, String action) async {
    final options = _notificationOptions(notification);
    await broadcast({
      'type': 'NOTIFICATION_CLOSE',
      'data': {'action': action, 'notification': options},
    });
  }

  Map<String, Object?> _notificationOptions(SwNotification notification) => {
        for (final name in _notificationOptionNames)
          if (notification.hasProperty(name)) name: notification[name],
      };

  /// Handles changes to the push subscription by broadcasting a
  /// `PUSH_SUBSCRIPTION_CHANGE` message with the old and new subscriptions.
  ///
  /// This is triggered when the browser invalidates an existing push
  /// subscription and creates a new one, which can happen without user
  /// interaction.
  Future<void> _handlePushSubscriptionChange(SwPushSubscriptionChangeEvent event) async {
    await broadcast({
      'type': 'PUSH_SUBSCRIPTION_CHANGE',
      'data': {'oldSubscription': event.oldSubscription, 'newSubscription': event.newSubscription},
    });
  }

  Future<SwWindowClient?> _getLastFocusedMatchingClient(SwGlobalScope scope) async {
    final windowClients = await scope.clients.matchAll(type: 'window');
    // As per the spec windowClients are `sorted in the most recently focused
    // order`.
    return windowClients.isEmpty ? null : windowClients.first as SwWindowClient;
  }

  Future<void> _completeOperation(SwClient client, Future<bool> future, Object? nonce) async {
    try {
      client.postMessage({'type': 'OPERATION_COMPLETED', 'nonce': nonce, 'result': await future});
    } catch (e) {
      client.postMessage({'type': 'OPERATION_COMPLETED', 'nonce': nonce, 'error': e.toString()});
    }
  }

  /// Moves [client] to the latest version. Returns false if it already is
  /// on the latest version.
  Future<bool> updateClient(SwClient client) async {
    // Figure out which version the client is on. If it's not on the latest,
    // it needs to be moved.
    final existing = _clientVersionMap[client.id];
    if (existing == _latestHash) {
      // Nothing to do, this client is already on the latest version.
      return false;
    }

    // Set the current version used by the client, and sync the mapping to
    // disk.
    _clientVersionMap[client.id] = _latestHash!;
    await _sync();
    return true;
  }

  Future<SwResponse> _handleFetch(SwFetchEvent event) async {
    try {
      // Ensure the SW instance has been initialized.
      await _ensureInitialized(event);
    } catch (_) {
      // Since the SW is already committed to responding to the currently
      // active request, respond with a network fetch.
      return safeFetch(event.request);
    }

    // On navigation requests, check for new updates.
    if (event.request.mode == 'navigate' && !_scheduledNavUpdateCheck) {
      _scheduledNavUpdateCheck = true;
      idle.schedule('check-updates-on-navigation', () async {
        _scheduledNavUpdateCheck = false;
        await checkForUpdate();
      });
    }

    // Decide which version of the app to use to serve this request. This is
    // asynchronous as in some cases, a record will need to be written to disk
    // about the assignment that is made.
    final appVersion = await _assignVersion(event);
    // If there's a configured max age, check whether this version is within
    // that age.
    final maxAge = appVersion?.manifest.applicationMaxAge;
    final isVersionWithinMaxAge = maxAge == null || _adapter.time - appVersion!.manifest.timestamp < maxAge;
    SwResponse? res;

    try {
      if (appVersion != null && isVersionWithinMaxAge) {
        try {
          // Handle the request. First try the AppVersion. If that doesn't
          // work, fall back on the network.
          res = await appVersion.handleFetch(event.request, event);
        } catch (err) {
          if (err is SwUnrecoverableStateError) {
            await notifyClientsAboutUnrecoverableState(appVersion, err.message);
          }
          if (err is SwCriticalError) {
            // Something went wrong with handling the request from this version.
            debugger.log(err, 'Driver.handleFetch(version: ${appVersion.manifestHash})');
            await _versionFailed(appVersion, err);
            return await safeFetch(event.request);
          }
          rethrow;
        }
      }

      // The response will be null only if no `AppVersion` can be assigned to
      // the request or if the assigned `AppVersion`'s manifest doesn't specify
      // what to do about the request. In that case, just fall back on the
      // network.
      if (res == null) return await safeFetch(event.request);

      // The `AppVersion` returned a usable response, so return it.
      return res;
    } finally {
      // Trigger the idle scheduling system. The future returned by `trigger()`
      // completes after a specific amount of time has passed. If `trigger()`
      // hasn't been called again by then (e.g. on a subsequent request), the
      // idle task queue will be drained and the future won't complete until
      // that operation is complete as well.
      event.waitUntil(idle.trigger());
    }
  }

  /// Attempts to quickly reach a state where it's safe to serve responses.
  Future<void> _initialize() async {
    // On initialization, all of the serialized state is read out of the
    // 'control' table. This includes:
    // - map of hashes to manifests of currently loaded application versions
    // - map of client IDs to their pinned versions
    // - record of the most recently fetched manifest hash
    //
    // If these values don't exist in the DB, then this is either the first
    // time the SW has run or the DB state has been wiped or is inconsistent.
    // In that case, load a fresh copy of the manifest and reset the state from
    // scratch.
    final table = await _controlTable;

    // Attempt to load the needed state from the DB. If this fails, the catch
    // block will populate these variables with freshly constructed values.
    Map<String, Manifest> manifests;
    Map<String, String> assignments;
    String latest;
    try {
      // Read them from the DB simultaneously.
      final (manifestsJson, assignmentsJson, latestJson) =
          await (table.read('manifests'), table.read('assignments'), table.read('latest')).wait;
      manifests = {
        for (final e in (manifestsJson! as Map).entries) e.key as String: Manifest.fromJson(e.value),
      };
      assignments = (assignmentsJson! as Map).cast<String, String>();
      latest = (latestJson! as Map)['latest']! as String;

      // Make sure latest manifest is correctly installed. If not (e.g.
      // corrupted data), it could stay locked in EXISTING_CLIENTS_ONLY or
      // SAFE_MODE state.
      if (!_versions.containsKey(latest) && !manifests.containsKey(latest)) {
        debugger.log('Missing manifest for latest version hash $latest', 'initialize: read from DB');
        throw SwError('Missing manifest for latest hash $latest');
      }

      // Successfully loaded from saved state. This implies a manifest exists,
      // so the update check needs to happen in the background.
      idle.schedule('init post-load (update)', () async {
        await checkForUpdate();
      });
    } catch (_) {
      // Something went wrong. Try to start over by fetching a new manifest
      // from the server and building up an empty initial state.
      final manifest = await _fetchLatestManifest();
      final hash = hashManifest(manifest);
      manifests = {hash: manifest};
      assignments = {};
      latest = hash;

      // Save the initial state to the DB.
      await Future.wait([
        table.write('manifests', {hash: manifest.json}),
        table.write('assignments', <String, String>{}),
        table.write('latest', {'latest': hash}),
      ]);
    }

    // At this point, either the state has been loaded successfully, or fresh
    // state with a new copy of the manifest has been produced. At this point,
    // the `Driver` can have its internals hydrated from the state.

    // Schedule cleaning up obsolete caches in the background.
    idle.schedule('init post-load (cleanup)', () async {
      await cleanupCaches();
    });

    // Initialize the `versions` map by setting each hash to a new `AppVersion`
    // instance for that manifest.
    manifests.forEach((hash, manifest) {
      // If the manifest is newly initialized, an AppVersion may have already
      // been created for it.
      _versions.putIfAbsent(hash, () => AppVersion(_scope, _adapter, _db, idle, debugger, manifest, hash));
    });

    // Map each client ID to its associated hash. Along the way, verify that
    // the hash is still valid for that client ID. It should not be possible
    // for a client to still be associated with a hash that was since removed
    // from the state.
    assignments.forEach((clientId, hash) {
      if (_versions.containsKey(hash)) {
        _clientVersionMap[clientId] = hash;
      } else {
        _clientVersionMap[clientId] = latest;
        debugger.log('Unknown version $hash mapped for client $clientId, using latest instead',
            'initialize: map assignments');
      }
    });

    // Set the latest version.
    _latestHash = latest;

    // Finally, assert that the latest version is in fact loaded.
    if (!_versions.containsKey(latest)) {
      throw SwError('Invariant violated (initialize): latest hash $latest has no known manifest');
    }

    // Finally, wait for the scheduling of initialization of all versions in
    // the manifest. Ordinarily this just schedules the initializations to
    // happen during the next idle period, but on localhost this might actually
    // wait for the full initialization. If any of these initializations fail,
    // versionFailed() will be called either synchronously or asynchronously
    // to handle the failure and re-map clients.
    await Future.wait([
      for (final hash in manifests.keys)
        () async {
          try {
            // Attempt to schedule or initialize this version. If this operation
            // is successful, then initialization either succeeded or was
            // scheduled. If it fails, then full initialization was attempted
            // and failed.
            await _scheduleInitialization(_versions[hash]!);
          } catch (err) {
            debugger.log(err, 'initialize: schedule init of $hash');
          }
        }(),
    ]);
  }

  AppVersion _lookupVersionByHash(ManifestHash hash, [String debugName = 'lookupVersionByHash']) {
    // The version should exist, but check just in case.
    final version = _versions[hash];
    if (version == null) {
      throw SwError('Invariant violated ($debugName): want AppVersion for $hash but not loaded');
    }
    return version;
  }

  /// Decides which version of the manifest to use for the event.
  Future<AppVersion?> _assignVersion(SwFetchEvent event) async {
    // First, check whether the event has a (non empty) client ID. If it does,
    // the version may already be associated.
    //
    // NOTE: For navigation requests, we care about the `resultingClientId`.
    //       If it is the empty string (which is the case for sub-resource
    //       requests), we look at `clientId`.
    //
    // NOTE: If a request is a worker script, we should use the `clientId`, as
    //       the worker is a part of the requesting client.
    final isWorkerScriptRequest = event.request.destination == 'worker' &&
        event.resultingClientId.isNotEmpty &&
        event.clientId.isNotEmpty;
    final clientId = isWorkerScriptRequest
        ? event.clientId
        : (event.resultingClientId.isNotEmpty ? event.resultingClientId : event.clientId);
    if (clientId.isNotEmpty) {
      // Check if there is an assigned client id.
      final hash = _clientVersionMap[clientId];
      if (hash != null) {
        // There is an assignment for this client already.
        var appVersion = _lookupVersionByHash(hash, 'assignVersion');

        // Ordinarily, this client would be served from its assigned version.
        // But, if this request is a navigation request, this client can be
        // updated to the latest version immediately.
        if (state == DriverReadyState.normal && hash != _latestHash && appVersion.isNavigationRequest(event.request)) {
          // Update this client to the latest version immediately.
          final latestHash = _latestHash;
          if (latestHash == null) {
            throw SwError('Invariant violated (assignVersion): latestHash was null');
          }

          final client = await _scope.clients.get(clientId);
          if (client != null) await updateClient(client);

          appVersion = _lookupVersionByHash(latestHash, 'assignVersion');
        }

        if (isWorkerScriptRequest) {
          final workerHash = _clientVersionMap[event.resultingClientId];
          if (workerHash == null) {
            // New worker hasn't been seen before; set this client to requesting
            // client version.
            _clientVersionMap[event.resultingClientId] = hash;
            await _sync();
          } else if (workerHash != hash) {
            throw SwError('Version mismatch between worker client ${event.resultingClientId} and requesting '
                'client $clientId');
          }
        }

        // TODO(ngx): make sure the version is valid (same TODO as in Angular).
        return appVersion;
      } else {
        // This is the first time this client ID has been seen. Whether the SW
        // is in a state to handle new clients depends on the current readiness
        // state, so check that first.
        if (state != DriverReadyState.normal) {
          // It's not safe to serve new clients in the current state. It's
          // possible that this is an existing client which has not been mapped
          // yet (see below) but even if that is the case, it's invalid to make
          // an assignment to a known invalid version, even if that assignment
          // was previously implicit. Return null here to let the caller know
          // that no assignment is possible at this time.
          return null;
        }

        // It's safe to handle this request. Two cases apply. Either:
        // 1) the browser assigned a client ID at the time of the navigation
        //    request, and this is truly the first time seeing this client, or
        // 2) a navigation request came previously from the same client, but
        //    with no client ID attached. Browsers do this to avoid creating a
        //    client under the origin in the event the navigation request is
        //    just redirected.
        //
        // In case 1, the latest version can safely be used.
        // In case 2, the latest version can be used, with the assumption that
        // the previous navigation request was answered under the same version.
        // This assumption relies on the fact that it's unlikely an update will
        // come in between the navigation request and requests for subsequent
        // resources on that page.

        // First validate the current state.
        final latestHash = _latestHash;
        if (latestHash == null) {
          throw SwError('Invariant violated (assignVersion): latestHash was null');
        }

        if (isWorkerScriptRequest) {
          final workerHash = _clientVersionMap[event.resultingClientId];
          if (workerHash == null) {
            // New worker hasn't been seen before; set this client to latest
            // hash as well.
            _clientVersionMap[event.resultingClientId] = latestHash;
          } else if (workerHash != latestHash) {
            throw SwError('Version mismatch between worker client ${event.resultingClientId} and requesting '
                'client $clientId');
          }
        }

        // Pin this client ID to the current latest version, indefinitely.
        _clientVersionMap[clientId] = latestHash;
        await _sync();

        // Return the latest `AppVersion`.
        return _lookupVersionByHash(latestHash, 'assignVersion');
      }
    } else {
      // No client ID was associated with the request. This must be a
      // navigation request for a new client. First check that the SW is
      // accepting new clients.
      if (state != DriverReadyState.normal) return null;

      // Serve it with the latest version, and assume that the client will
      // actually get associated with that version on the next request.

      // First validate the current state.
      final latestHash = _latestHash;
      if (latestHash == null) {
        throw SwError('Invariant violated (assignVersion): latestHash was null');
      }

      // Return the latest `AppVersion`.
      return _lookupVersionByHash(latestHash, 'assignVersion');
    }
  }

  /// Retrieves a copy of the latest manifest from the server. Returns null if
  /// [ignoreOfflineError] is true and the server or client are offline
  /// (detected as response status 503 (service unavailable) or 504 (gateway
  /// timeout)).
  Future<Manifest?> _fetchLatestManifestOrNull({bool ignoreOfflineError = false}) async {
    final res = await safeFetch(
        _adapter.newRequest('ngsw.json?ngsw-cache-bust=${jsNumberString(_random.nextDouble())}'));
    if (!res.ok) {
      if (res.status == 404) {
        await _deleteAllCaches();
        await _scope.registration.unregister();
      } else if ((res.status == 503 || res.status == 504) && ignoreOfflineError) {
        return null;
      }
      throw SwError('Manifest fetch failed! (status: ${res.status})');
    }
    _lastUpdateCheck = _adapter.time;
    return Manifest.fromJson(await res.json());
  }

  Future<Manifest> _fetchLatestManifest() async => (await _fetchLatestManifestOrNull())!;

  Future<void> _deleteAllCaches() async {
    final cacheNames = await _adapter.caches.keys();
    await Future.wait([for (final name in cacheNames) _adapter.caches.delete(name)]);
  }

  /// Schedules the SW's attempt to reach a fully prefetched state for the
  /// given [AppVersion] when the SW is not busy and has connectivity. The
  /// returned future must be awaited, as under some conditions the
  /// AppVersion might be initialized immediately.
  Future<void> _scheduleInitialization(AppVersion appVersion) async {
    Future<void> initialize() async {
      try {
        await appVersion.initializeFully();
      } catch (err) {
        debugger.log(err, 'initializeFully for ${appVersion.manifestHash}');
        await _versionFailed(appVersion, err);
      }
    }

    if (isLocalhost(_scope.registration.scope)) return initialize();
    idle.schedule('initialization(${appVersion.manifestHash})', initialize);
  }

  Future<void> _versionFailed(AppVersion appVersion, Object err) async {
    // This particular AppVersion is broken. First, find the manifest hash.
    final brokenHash = _hashOf(appVersion);

    // This version is no longer in use anyway, so nobody cares.
    if (brokenHash == null) return;

    // The specified version is broken and new clients should not be served
    // from it. However, it is deemed even riskier to switch the existing
    // clients to a different version or to the network. Therefore, we keep
    // clients on their current version (even if broken) and ensure that no
    // new clients will be assigned to it.

    // TODO(ngx): notify affected apps (same TODO as in Angular).

    // The action taken depends on whether the broken manifest is the active
    // (latest) or not.
    // - If the broken version is not the latest, no further action is
    //   necessary, since new clients will be assigned to the latest version
    //   anyway.
    // - If the broken version is the latest, the SW cannot accept new clients
    //   (but can continue to service old ones).
    if (_latestHash == brokenHash) {
      // The latest manifest is broken. This means that new clients are at the
      // mercy of the network, but caches continue to be valid for previous
      // versions. This is unfortunate but unavoidable.
      state = DriverReadyState.existingClientsOnly;
      _stateMessage = 'Degraded due to: ${errorToString(err)}';
    }
  }

  ManifestHash? _hashOf(AppVersion appVersion) {
    for (final entry in _versions.entries) {
      if (identical(entry.value, appVersion)) return entry.key;
    }
    return null;
  }

  Future<void> _setupUpdate(Manifest manifest, String hash) async {
    try {
      final newVersion = AppVersion(_scope, _adapter, _db, idle, debugger, manifest, hash);

      // Firstly, check if the manifest version is correct.
      if (manifest.configVersion != _supportedConfigVersion) {
        await _deleteAllCaches();
        await _scope.registration.unregister();
        throw SwError(
            'Invalid config version: expected $_supportedConfigVersion, got ${jsNumberString(manifest.configVersion)}.');
      }

      // Cause the new version to become fully initialized. If this fails, then
      // the version will not be available for use.
      await newVersion.initializeFully(this);

      // Install this as an active version of the app.
      _versions[hash] = newVersion;
      // Future new clients will use this hash as the latest version.
      _latestHash = hash;

      // If we are in `EXISTING_CLIENTS_ONLY` mode (meaning we didn't have a
      // clean copy of the last latest version), we can now recover to `NORMAL`
      // mode and start accepting new clients.
      if (state == DriverReadyState.existingClientsOnly) {
        state = DriverReadyState.normal;
        _stateMessage = '(nominal)';
      }

      await _sync();
      await notifyClientsAboutVersionReady(manifest, hash);
    } catch (e) {
      await notifyClientsAboutVersionInstallationFailed(manifest, hash, e);
      rethrow;
    }
  }

  /// Checks the server for a new version and installs it. Completes with
  /// true if a new version was installed.
  Future<bool> checkForUpdate() async {
    var hash = '(unknown)';
    try {
      final manifest = await _fetchLatestManifestOrNull(ignoreOfflineError: true);

      if (manifest == null) {
        // Client or server offline. Unable to check for updates at this time.
        // Continue to service clients (existing and new).
        debugger.log('Check for update aborted. (Client or server offline.)');
        return false;
      }

      hash = hashManifest(manifest);

      // Check whether this is really an update.
      if (_versions.containsKey(hash)) {
        await notifyClientsAboutNoNewVersionDetected(manifest, hash);
        return false;
      }

      await notifyClientsAboutVersionDetected(manifest, hash);
      await _setupUpdate(manifest, hash);
      return true;
    } catch (err) {
      debugger.log(err, 'Error occurred while updating to manifest $hash');
      state = DriverReadyState.existingClientsOnly;
      _stateMessage = 'Degraded due to failed initialization: ${errorToString(err)}';
      return false;
    }
  }

  /// Synchronizes the existing state to the underlying database.
  Future<void> _sync() async {
    final table = await _controlTable;

    // Construct a serializable map of hashes to manifests.
    final manifests = {for (final e in _versions.entries) e.key: e.value.manifest.json};

    // Construct a serializable map of client ids to version hashes.
    final assignments = Map<String, String>.of(_clientVersionMap);

    // Record the latest entry. Since this is a sync which is necessarily
    // happening after initialization, latestHash should always be valid.
    final latest = {'latest': _latestHash!};

    // Synchronize all of these.
    await Future.wait([
      table.write('manifests', manifests),
      table.write('assignments', assignments),
      table.write('latest', latest),
    ]);
  }

  Future<void> cleanupCaches() async {
    try {
      // Query for all currently active clients, and list the client IDs. This
      // may skip some clients in the browser back-forward cache, but not much
      // can be done about that.
      final activeClients = {for (final client in await _scope.clients.matchAll()) client.id};

      // Remove clients in the `clientVersionMap` that are no longer active.
      _clientVersionMap.removeWhere((id, _) => !activeClients.contains(id));

      // Next, determine the set of versions which are still used. All others
      // can be removed.
      final usedVersions = _clientVersionMap.values.toSet();

      // Remove all the versions which are no longer used.
      _versions.removeWhere((version, _) => !usedVersions.contains(version) && version != _latestHash);

      // Commit all the changes to the saved state.
      await _sync();

      // Delete all caches that are no longer needed.
      final allCaches = await _adapter.caches.keys();
      final usedCaches = (await _getCacheNames()).toSet();
      await Future.wait([
        for (final name in allCaches)
          if (!usedCaches.contains(name)) _adapter.caches.delete(name),
      ]);
    } catch (err) {
      // Oh well? Not much that can be done here. These caches will be removed
      // on the next attempt or when the SW revs its format version, which
      // happens from time to time.
      debugger.log(err, 'cleanupCaches');
    }
  }

  /// Determines if a specific version of the given resource is cached
  /// anywhere within the SW, and fetches it if so.
  @override
  Future<SwResponse?> lookupResourceWithHash(NormalizedUrl url, String hash) async {
    // Scan through the set of all cached versions, valid or otherwise. It's
    // safe to do such lookups even for invalid versions as the cached version
    // of a resource will have the same hash regardless.
    for (final version in _versions.values.toList()) {
      final res = await version.lookupResourceWithHash(url, hash);
      if (res != null) return res;
    }
    return null;
  }

  @override
  Future<CacheState?> lookupResourceWithoutHash(NormalizedUrl url) async {
    await initialized;
    final version = _versions[_latestHash];
    return version?.lookupResourceWithoutHash(url);
  }

  @override
  Future<List<NormalizedUrl>> previouslyCachedResources() async {
    await initialized;
    final version = _versions[_latestHash];
    return version == null ? const [] : version.previouslyCachedResources();
  }

  @override
  Future<UpdateCacheStatus> recentCacheStatus(String url) async {
    final version = _versions[_latestHash];
    return version == null ? UpdateCacheStatus.notCached : version.recentCacheStatus(url);
  }

  Map<String, Object?> _mergeHashWithAppData(Manifest manifest, String hash) =>
      {'hash': hash, 'appData': manifest.appData};

  Future<void> notifyClientsAboutUnrecoverableState(AppVersion appVersion, String reason) async {
    final brokenHash = _hashOf(appVersion);
    // This version is no longer in use anyway, so nobody cares.
    if (brokenHash == null) return;

    final affectedClients = [
      for (final e in _clientVersionMap.entries)
        if (e.value == brokenHash) e.key,
    ];

    await Future.wait([
      for (final clientId in affectedClients)
        () async {
          final client = await _scope.clients.get(clientId);
          client?.postMessage({'type': 'UNRECOVERABLE_STATE', 'reason': reason});
        }(),
    ]);
  }

  Future<void> notifyClientsAboutVersionInstallationFailed(Manifest manifest, String hash, Object? error) async {
    await initialized;
    final clients = await _scope.clients.matchAll();
    for (final client in clients) {
      // Send a notice.
      client.postMessage({
        'type': 'VERSION_INSTALLATION_FAILED',
        'version': _mergeHashWithAppData(manifest, hash),
        'error': errorToString(error),
      });
    }
  }

  Future<void> notifyClientsAboutNoNewVersionDetected(Manifest manifest, String hash) async {
    await initialized;
    final clients = await _scope.clients.matchAll();
    for (final client in clients) {
      // Send a notice.
      client.postMessage({'type': 'NO_NEW_VERSION_DETECTED', 'version': _mergeHashWithAppData(manifest, hash)});
    }
  }

  Future<void> notifyClientsAboutVersionDetected(Manifest manifest, String hash) async {
    await initialized;
    final clients = await _scope.clients.matchAll();
    for (final client in clients) {
      // Firstly, determine which version this client is on. Unmapped client:
      // assume it's the latest.
      if (!_clientVersionMap.containsKey(client.id)) continue;

      // Send a notice.
      client.postMessage({'type': 'VERSION_DETECTED', 'version': _mergeHashWithAppData(manifest, hash)});
    }
  }

  Future<void> notifyClientsAboutVersionReady(Manifest manifest, String hash) async {
    await initialized;
    final clients = await _scope.clients.matchAll();
    for (final client in clients) {
      // Firstly, determine which version this client is on.
      final version = _clientVersionMap[client.id];
      // Unmapped client - assume it's the latest.
      if (version == null) continue;
      // Client is already on the latest version, no need for a notification.
      if (version == _latestHash) continue;

      final current = _versions[version]!;

      // Send a notice.
      client.postMessage({
        'type': 'VERSION_READY',
        'currentVersion': _mergeHashWithAppData(current.manifest, version),
        'latestVersion': _mergeHashWithAppData(manifest, hash),
      });
    }
  }

  /// Posts [msg] to all window clients.
  Future<void> broadcast(Map<String, Object?> msg) async {
    final clients = await _scope.clients.matchAll();
    for (final client in clients) {
      client.postMessage(msg);
    }
  }

  @override
  Future<DebugState> debugState() async => DebugState(
        state: state.label,
        why: _stateMessage,
        latestHash: _latestHash,
        lastUpdateCheck: _lastUpdateCheck,
      );

  @override
  Future<List<DebugVersion>> debugVersions() async => [
        for (final MapEntry(key: hash, value: version) in _versions.entries)
          DebugVersion(
            hash: hash,
            manifest: version.manifest.json,
            clients: [
              for (final e in _clientVersionMap.entries)
                if (e.value == hash) e.key,
            ],
            status: '',
          ),
      ];

  @override
  Future<DebugIdleState> debugIdleState() async =>
      DebugIdleState(queue: idle.taskDescriptions, lastTrigger: idle.lastTrigger, lastRun: idle.lastRun);

  Future<SwResponse> safeFetch(SwRequest req) async {
    try {
      return await _scope.fetch(req);
    } catch (err) {
      debugger.log(err, 'Driver.fetch(${req.url})');
      return _adapter.newResponse(null, const SwResponseInit(status: 504, statusText: 'Gateway Timeout'));
    }
  }

  Future<List<String>> _getCacheNames() async {
    final controlTable = (await _controlTable) as CacheTable;
    final appVersionCacheNames = await Future.wait([for (final version in _versions.values) version.getCacheNames()]);
    return [controlTable.cacheName, for (final names in appVersionCacheNames) ...names];
  }

  // Debug accessors used by tests.

  /// The hash of the latest version (null before initialization).
  ManifestHash? get latestHash => _latestHash;

  /// The current state message (e.g. `(nominal)`).
  String get stateMessage => _stateMessage;
}

/// JavaScript truthiness of a JSON value.
bool _truthy(Object? v) => v != null && v != false && v != '' && v != 0 && !(v is double && v.isNaN);
