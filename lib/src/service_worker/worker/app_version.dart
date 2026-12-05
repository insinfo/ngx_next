// Port of angular/packages/service-worker/worker/src/app-version.ts.
import 'adapter.dart';
import 'api.dart';
import 'assets.dart';
import 'data.dart';
import 'database.dart';
import 'debug.dart';
import 'idle.dart';
import 'manifest.dart';
import 'scope.dart';

/// A specific version of the application, identified by a unique manifest as
/// determined by its hash.
///
/// Each `AppVersion` can be thought of as a published version of the app
/// that can be installed as an update to any previously installed versions.
class AppVersion implements UpdateSource {
  AppVersion(
    this._scope,
    this._adapter,
    Database database,
    IdleScheduler idle,
    DebugHandler debugHandler,
    this.manifest,
    this.manifestHash,
  ) : _indexUrl = _adapter.normalizeUrl(manifest.index) {
    // The hashTable within the manifest is an Object - convert it to a Map
    // keyed by normalized URL for easier lookups.
    manifest.hashTable.forEach((url, hash) {
      _hashTable[_adapter.normalizeUrl(url)] = hash;
    });

    // Process each `AssetGroup` declared in the manifest. Each declared group
    // gets an `AssetGroup` instance created for it, of a type that depends on
    // the configuration mode.
    final assetCacheNamePrefix = '$manifestHash:assets';
    _assetGroups = [
      for (final config in manifest.assetGroups)
        // Check the caching mode, which determines when resources will be
        // fetched/updated.
        switch (config.installMode) {
          'prefetch' =>
            PrefetchAssetGroup(_scope, _adapter, idle, config, _hashTable, database, assetCacheNamePrefix),
          'lazy' => LazyAssetGroup(_scope, _adapter, idle, config, _hashTable, database, assetCacheNamePrefix),
          // TypeScript's exhaustive switch over the declared modes returns
          // undefined for others (and the version then fails on first use).
          final mode => throw StateError('Unknown installMode "$mode" of asset group ${config.name}'),
        },
    ];

    // Process each `DataGroup` declared in the manifest.
    _dataGroups = [
      for (final config in manifest.dataGroups)
        DataGroup(_scope, _adapter, config, database, debugHandler, '${_jsNum(config.version)}:data'),
    ];

    // Create `include`/`exclude` RegExps for the `navigationUrls` declared in
    // the manifest.
    for (final spec in manifest.navigationUrls) {
      (spec.positive ? _navigationInclude : _navigationExclude).add(RegExp(spec.regex));
    }
  }

  final SwGlobalScope _scope;
  final Adapter _adapter;

  /// The parsed `ngsw.json` of this version.
  final Manifest manifest;
  final String manifestHash;

  /// Absolute URL paths (`/foo.txt`) to the known hash of their contents.
  final Map<NormalizedUrl, String> _hashTable = {};

  /// All of the asset groups active in this version of the app.
  late final List<AssetGroup> _assetGroups;

  /// All of the data groups active in this version of the app.
  late final List<DataGroup> _dataGroups;

  /// Requests to URLs that match any of the include RegExps and none of the
  /// exclude RegExps are considered navigation requests.
  final List<RegExp> _navigationInclude = [];
  final List<RegExp> _navigationExclude = [];

  /// The normalized URL to the file that serves as the index page to satisfy
  /// navigation requests. Usually this is `/index.html`.
  final NormalizedUrl _indexUrl;

  /// Tracks whether the manifest has encountered any inconsistencies.
  bool _okay = true;

  bool get okay => _okay;

  /// Fully initializes this version of the application. If this completes
  /// successfully, all required data has been safely downloaded.
  Future<void> initializeFully([UpdateSource? updateFrom]) async {
    try {
      // Fully initialize each asset group, in series. If there is a failure,
      // the whole sequence fails.
      for (final group in _assetGroups) {
        await group.initializeFully(updateFrom);
      }
    } catch (_) {
      _okay = false;
      rethrow;
    }
  }

  Future<SwResponse?> handleFetch(SwRequest req, SwExtendableEvent event) async {
    // Check the request against each `AssetGroup` in sequence. If an
    // `AssetGroup` can't handle the request, it returns null. The first
    // non-null response is the SW's answer to the request.
    for (final group in _assetGroups) {
      final asset = await group.handleFetch(req, event);
      if (asset != null) return asset;
    }

    // If not, check with the data caching groups.
    for (final group in _dataGroups) {
      final data = await group.handleFetch(req, event);
      if (data != null) return data;
    }

    // Next, check if this is a navigation request for a route. Detect
    // circular navigations by checking if the request URL is the same as the
    // index URL.
    if (_adapter.normalizeUrl(req.url) != _indexUrl && isNavigationRequest(req)) {
      if (manifest.navigationRequestStrategy == 'freshness') {
        // For navigation requests the freshness was configured. The request
        // will always go through the network and fall back to the default
        // `handleFetch` behavior in case of failure.
        try {
          return await _scope.fetch(req);
        } catch (_) {
          // Navigation request failed - application is likely offline. Proceed
          // to the default `handleFetch` behavior, where `indexUrl` will be
          // requested and it should be available in the cache.
        }
      }

      // This was a navigation request. Re-enter `handleFetch` with a request
      // for the index URL.
      return handleFetch(_adapter.newRequest(_indexUrl), event);
    }
    return null;
  }

  static final RegExp _trailingSlash = RegExp(r'/$');
  static final RegExp _queryOrHash = RegExp(r'[?#].*$');

  /// Whether [req] is a navigation request, based on its method and mode,
  /// its `Accept` header and the `navigationUrls` patterns.
  bool isNavigationRequest(SwRequest req) {
    if (req.method != 'GET' || req.mode != 'navigate') return false;
    if (!_acceptsTextHtml(req)) return false;

    final urlPrefix = _scope.registration.scope.replaceFirst(_trailingSlash, '');
    final url = req.url.startsWith(urlPrefix) ? req.url.substring(urlPrefix.length) : req.url;
    final urlWithoutQueryOrHash = url.replaceFirst(_queryOrHash, '');

    return _navigationInclude.any((regex) => regex.hasMatch(urlWithoutQueryOrHash)) &&
        !_navigationExclude.any((regex) => regex.hasMatch(urlWithoutQueryOrHash));
  }

  /// Checks this version for a given resource with a particular hash.
  @override
  Future<SwResponse?> lookupResourceWithHash(NormalizedUrl url, String hash) async {
    // Verify that this version has the requested resource cached, and with
    // the correct hash. If not, any cached response isn't usable.
    if (_hashTable[url] != hash) return null;
    final cacheState = await lookupResourceWithoutHash(url);
    return cacheState?.response;
  }

  /// Checks this version for a given resource regardless of its hash.
  @override
  Future<CacheState?> lookupResourceWithoutHash(NormalizedUrl url) async {
    // Limit the search to asset groups, and only scan the cache, don't load
    // resources from the network. `fetchFromCacheOnly()` returns the full set
    // of cache data, not just the response.
    for (final group in _assetGroups) {
      final state = await group.fetchFromCacheOnly(url);
      if (state != null) return state;
    }
    return null;
  }

  /// All unhashed resources from all asset groups.
  @override
  Future<List<NormalizedUrl>> previouslyCachedResources() async => [
        for (final group in _assetGroups) ...await group.unhashedResources(),
      ];

  @override
  Future<UpdateCacheStatus> recentCacheStatus(String url) async {
    var status = UpdateCacheStatus.notCached;
    for (final group in _assetGroups) {
      if (status == UpdateCacheStatus.cached) return status;
      final groupStatus = await group.cacheStatus(url);
      if (groupStatus != UpdateCacheStatus.notCached) status = groupStatus;
    }
    return status;
  }

  /// The names of all caches used by this version.
  Future<List<String>> getCacheNames() async {
    final allGroupCacheNames = await Future.wait([
      for (final group in _assetGroups) group.getCacheNames(),
      for (final group in _dataGroups) group.getCacheNames(),
    ]);
    return [for (final names in allGroupCacheNames) ...names];
  }

  /// The opaque application data which was provided with the manifest.
  Object? get appData => manifest.appData;

  /// Whether [req] accepts `text/html` (based on the `Accept` header).
  bool _acceptsTextHtml(SwRequest req) {
    final accept = req.headers.get('Accept');
    if (accept == null) return false;
    return accept.split(',').any((value) => value.trim().toLowerCase() == 'text/html');
  }
}

String _jsNum(num n) => n is int || n != n.truncateToDouble() ? '$n' : '${n.toInt()}';
