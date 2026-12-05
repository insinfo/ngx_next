// Port of angular/packages/service-worker/worker/src/data.ts.
import 'dart:async';

import 'adapter.dart';
import 'database.dart';
import 'db_cache.dart';
import 'debug.dart';
import 'manifest.dart';
import 'named_cache_storage.dart';
import 'scope.dart';

/// A node in the LRU chain for a given [DataGroup].
///
/// Serializable, as previous/next are identified by their URL and are not
/// references.
class LruNode {
  LruNode(this.url, {this.previous, this.next});

  factory LruNode.fromJson(Map<Object?, Object?> json) =>
      LruNode(json['url']! as String, previous: json['previous'] as String?, next: json['next'] as String?);

  /// The URL tracked by this node.
  final String url;

  /// The previous (more recent) node in the chain, or null for the head.
  String? previous;

  /// The next (less recent) node in the chain, or null for the tail.
  String? next;

  Map<String, Object?> toJson() => {'url': url, 'previous': previous, 'next': next};
}

/// Serializable state of an entire LRU chain: a doubly linked list of URLs.
class LruState {
  LruState({this.head, this.tail, Map<String, LruNode>? map, this.count = 0}) : map = map ?? {};

  factory LruState.fromJson(Object? json) {
    final m = json! as Map;
    return LruState(
      head: m['head'] as String?,
      tail: m['tail'] as String?,
      map: {
        for (final e in ((m['map'] as Map?) ?? const {}).entries)
          if (e.value != null) e.key as String: LruNode.fromJson(e.value as Map),
      },
      count: (m['count'] as num?)?.toInt() ?? 0,
    );
  }

  /// URL of the head node, or null if the chain is empty.
  String? head;

  /// URL of the tail node, or null if the chain is empty.
  String? tail;

  /// URLs to the data for each URL (including next/prev pointers).
  Map<String, LruNode> map;

  /// The number of nodes in the chain.
  int count;

  Map<String, Object?> toJson() => {
        'head': head,
        'tail': tail,
        'map': {for (final e in map.entries) e.key: e.value.toJson()},
        'count': count,
      };
}

/// Manages an [LruState] and moves URLs to the head of the chain when
/// requested.
class LruList {
  LruList([LruState? state]) : state = state ?? LruState();

  final LruState state;

  /// The current count of URLs in the list.
  int get size => state.count;

  /// Removes the tail.
  String? pop() {
    // If there is no tail, return null.
    final url = state.tail;
    if (url == null) return null;
    remove(url);
    // This URL has been successfully evicted.
    return url;
  }

  bool remove(String url) {
    final node = state.map[url];
    if (node == null) return false;

    // Special case if removing the current head.
    if (state.head == url) {
      // The node is the current head. Special case the removal.
      if (node.next == null) {
        // This is the only node. Reset the cache to be empty.
        state
          ..head = null
          ..tail = null
          ..map = {}
          ..count = 0;
        return true;
      }

      // There is at least one other node. Make the next node the new head.
      final next = state.map[node.next!]!;
      next.previous = null;
      state.head = next.url;
      node.next = null;
      state.map.remove(url);
      state.count--;
      return true;
    }

    // The node is not the head, so it has a previous. It may or may not be
    // the tail. If it is not, then it has a next. First, grab the previous
    // node.
    final previous = state.map[node.previous!]!;

    // Fix the forward pointer to skip over node and go directly to node.next.
    previous.next = node.next;

    // node.next may or may not be set. If it is, fix the back pointer to skip
    // over node. If it's not set, then this node happened to be the tail, and
    // the tail needs to be updated to point to the previous node.
    if (node.next != null) {
      // There is a next node, fix its back pointer to skip this node.
      state.map[node.next!]!.previous = node.previous;
    } else {
      // There is no next node - the accessed node must be the tail. Move the
      // tail pointer.
      state.tail = node.previous;
    }

    node
      ..next = null
      ..previous = null;
    state.map.remove(url);
    // Count the removal.
    state.count--;
    return true;
  }

  void accessed(String url) {
    // When a URL is accessed, its node needs to be moved to the head of the
    // chain. This is accomplished in two steps:
    //
    // 1) remove the node from its position within the chain.
    // 2) insert the node as the new head.
    //
    // Sometimes, a URL is accessed which has not been seen before. In this
    // case, step 1 can be skipped completely (which will grow the chain by
    // one). Of course, if the node is already the head, this whole operation
    // can be skipped.
    if (state.head == url) {
      // The URL is already in the head position, accessing it is a no-op.
      return;
    }

    // Look up the node in the map, and construct a new entry if it's not
    // there.
    final existing = state.map[url];
    final node = existing ?? LruNode(url);

    // Step 1: remove the node from its position within the chain, if it is in
    // the chain.
    if (existing != null) remove(url);

    // Step 2: insert the node at the head of the chain.

    // First, check if there's an existing head node. If there is, it has
    // previous: null. Its previous pointer should be set to the node we're
    // inserting.
    if (state.head != null) state.map[state.head!]!.previous = url;

    // The next pointer of the node being inserted gets set to the old head,
    // before the head pointer is updated to this node.
    node.next = state.head;

    // The new head is the new node.
    state.head = url;

    // If there is no tail, then this is the first node, and is both the head
    // and the tail.
    state.tail ??= url;

    // Set the node in the map of nodes and count the insertion.
    state.map[url] = node;
    state.count++;
  }
}

/// A group of cached resources determined by a set of URL patterns which
/// follow a LRU policy for caching.
class DataGroup {
  DataGroup(this._scope, this._adapter, this._config, this._db, this._debugHandler, String cacheNamePrefix)
      : _patterns = [for (final pattern in _config.patterns) RegExp(pattern)] {
    _cache = _adapter.caches.open('$cacheNamePrefix:${_config.name}:cache');
    _lruTable = _db.open('$cacheNamePrefix:${_config.name}:lru', _config.cacheQueryOptions);
    _ageTable = _db.open('$cacheNamePrefix:${_config.name}:age', _config.cacheQueryOptions);
  }

  final SwGlobalScope _scope;
  final Adapter _adapter;
  final DataGroupConfig _config;
  final Database _db;
  final DebugHandler _debugHandler;

  /// Compiled regular expressions used to determine which resources fall
  /// under the purview of this group.
  final List<RegExp> _patterns;

  /// The `Cache` in which resources belonging to this group are cached.
  late final Future<NamedCache> _cache;

  /// Tracks the LRU state of resources in this cache.
  LruList? _lru;

  /// Database table used to store the state of the LRU cache.
  late final Future<Table> _lruTable;

  /// Database table used to store metadata for resources in the cache.
  late final Future<Table> _ageTable;

  String get _id => '${_config.name}@${_jsNum(_config.version)}';

  /// Lazily initializes/loads the LRU chain.
  Future<LruList> _lruList() async {
    if (_lru == null) {
      final table = await _lruTable;
      LruList lru;
      try {
        lru = LruList(LruState.fromJson(await table.read('lru')));
      } catch (_) {
        lru = LruList();
      }
      // Another call may have loaded it meanwhile; keep the first one.
      _lru ??= lru;
    }
    return _lru!;
  }

  /// Syncs the LRU chain to non-volatile storage.
  Future<void> syncLru() async {
    final lru = _lru;
    if (lru == null) return;
    final table = await _lruTable;
    try {
      return await table.write('lru', lru.state.toJson());
    } catch (err) {
      // Writing lru cache table failed. This could be a result of a full
      // storage. Continue serving clients as usual.
      _debugHandler.log(err, 'DataGroup($_id).syncLru()');
      await _detectStorageFull();
    }
  }

  /// Processes a fetch event and returns a response if the resource is
  /// covered by this group, or null otherwise.
  Future<SwResponse?> handleFetch(SwRequest req, SwExtendableEvent event) async {
    // Do nothing
    if (!_patterns.any((pattern) => pattern.hasMatch(req.url))) return null;

    // Lazily initialize the LRU cache.
    final lru = await _lruList();

    // The URL matches this cache. First, check whether this is a mutating
    // request or not.
    switch (req.method) {
      case 'OPTIONS':
        // Don't try to cache this - it's non-mutating, but is part of a
        // mutating request. Most likely SWs don't even see this, but this
        // guard is here just in case.
        return null;
      case 'GET':
      case 'HEAD':
        // Handle the request with whatever strategy was selected.
        switch (_config.strategy) {
          case 'freshness':
            return _handleFetchWithFreshness(req, event, lru);
          case 'performance':
            return _handleFetchWithPerformance(req, event, lru);
          default:
            throw StateError('Unknown strategy: ${_config.strategy}');
        }
      default:
        // This was a mutating request. Assume the cache for this URL is no
        // longer valid.
        final wasCached = lru.remove(req.url);

        // If there was a cached entry, remove it.
        if (wasCached) await _clearCacheForUrl(req.url);

        // Sync the LRU chain to non-volatile storage.
        await syncLru();

        // Finally, fall back on the network.
        return _safeFetch(req);
    }
  }

  Future<SwResponse?> _handleFetchWithPerformance(SwRequest req, SwExtendableEvent event, LruList lru) async {
    // The 'performance' strategy prioritizes cached response. Prefer to avoid
    // caching opaque responses to avoid caching an error response.
    final okToCacheOpaque = _config.cacheOpaqueResponses ?? false;

    // Check the cache first. If the resource exists there (and is not
    // expired), the cached version can be used.
    final fromCache = await _loadFromCache(req, lru);
    if (fromCache != null) {
      // Check the age of the resource.
      final refreshAheadMs = _config.refreshAheadMs;
      if (refreshAheadMs != null && fromCache.age >= refreshAheadMs) {
        event.waitUntil(_safeCacheResponse(req, _safeFetch(req), lru, okToCacheOpaque));
      }
      return fromCache.res;
    }

    // No match from the cache. Go to the network. Note that this is not an
    // 'await' call, networkFetch is the actual Future. This is due to timeout
    // handling.
    final (timeoutFetch, networkFetch) = _networkFetchWithTimeout(req);
    var res = await timeoutFetch;

    // Since fetch() will always return a response, null indicates a timeout.
    if (res == null) {
      // The request timed out. Return a Gateway Timeout error.
      res = _adapter.newResponse(null, const SwResponseInit(status: 504, statusText: 'Gateway Timeout'));
      // Cache the network response eventually.
      event.waitUntil(_safeCacheResponse(req, networkFetch, lru, okToCacheOpaque));
    } else {
      // The request completed in time, so cache it inline with the response
      // flow.
      await _safeCacheResponse(req, res, lru, okToCacheOpaque);
    }
    return res;
  }

  Future<SwResponse?> _handleFetchWithFreshness(SwRequest req, SwExtendableEvent event, LruList lru) async {
    // The 'freshness' strategy prioritizes responses from the network.
    // Therefore, it is OK to cache an opaque response, even if it is an error
    // response.
    final okToCacheOpaque = _config.cacheOpaqueResponses ?? true;

    // Start with a network fetch.
    final (timeoutFetch, networkFetch) = _networkFetchWithTimeout(req);
    SwResponse? res;

    // If that fetch errors, treat it as a timed out request.
    try {
      res = await timeoutFetch;
    } catch (_) {
      res = null;
    }

    // If the network fetch times out or errors, fall back on the cache.
    if (res == null) {
      event.waitUntil(_safeCacheResponse(req, networkFetch, lru, okToCacheOpaque));

      // Ignore the age, the network response will be cached anyway due to the
      // behavior of freshness.
      final fromCache = await _loadFromCache(req, lru);
      res = fromCache?.res;
    } else {
      await _safeCacheResponse(req, res, lru, okToCacheOpaque);
    }

    // Either the network fetch didn't time out, or the cache yielded a usable
    // response. In either case, use it.
    if (res != null) return res;

    // No response in the cache. No choice but to fall back on the full
    // network fetch.
    return networkFetch;
  }

  /// The (timeout-raced, full) network fetches for [req]: the first
  /// completes with null on timeout or error.
  (Future<SwResponse?>, Future<SwResponse>) _networkFetchWithTimeout(SwRequest req) {
    // If there is a timeout configured, race a timeout with the network
    // fetch. Otherwise, just fetch from the network directly.
    final timeoutMs = _config.timeoutMs;
    if (timeoutMs != null) {
      final networkFetch = _scope.fetch(req);
      final safeNetworkFetch = () async {
        try {
          return await networkFetch;
        } catch (_) {
          return _adapter.newResponse(null, const SwResponseInit(status: 504, statusText: 'Gateway Timeout'));
        }
      }();
      final networkFetchUndefinedError = () async {
        try {
          return await networkFetch;
        } catch (_) {
          return null;
        }
      }();
      // A future of null for the timeout.
      final timeout = _adapter.timeout(timeoutMs).then<SwResponse?>((_) => null);
      // Race that with the network fetch. This will either be a response, or
      // null in the event that the request errored or timed out.
      return (Future.any<SwResponse?>([networkFetchUndefinedError, timeout]), safeNetworkFetch);
    } else {
      final networkFetch = _safeFetch(req);
      // Do a plain fetch.
      return (networkFetch, networkFetch);
    }
  }

  Future<void> _safeCacheResponse(
    SwRequest req,
    FutureOr<SwResponse> resOrFuture,
    LruList lru,
    bool okToCacheOpaque,
  ) async {
    try {
      final res = await resOrFuture;
      try {
        await _cacheResponse(req, res, lru, okToCacheOpaque);
      } catch (err) {
        // Saving the API response failed. This could be a result of a full
        // storage. Since this data is cached lazily and temporarily, continue
        // serving clients as usual.
        _debugHandler.log(err, 'DataGroup($_id).safeCacheResponse(${req.url}, status: ${res.status})');
        await _detectStorageFull();
      }
    } catch (_) {
      // Request failed
      // TODO(ngx): handle this error somehow (same TODO as in Angular).
    }
  }

  Future<({SwResponse res, num age})?> _loadFromCache(SwRequest req, LruList lru) async {
    // Look for a response in the cache. If one exists, return it.
    final cache = await _cache;
    final res = await cache.match(req, _config.cacheQueryOptions);
    if (res != null) {
      // A response was found in the cache, but its age is not yet known. Look
      // it up.
      try {
        final ageTable = await _ageTable;
        final record = (await ageTable.read(req.url))! as Map;
        final age = _adapter.time - (record['age']! as num);
        // If the response is young enough, use it.
        if (age <= _config.maxAge) {
          // Successful match from the cache. Use the response, after marking
          // it as having been accessed.
          lru.accessed(req.url);
          return (res: res, age: age);
        }
        // Otherwise, or if there was an error, assume the response is
        // expired, and evict it.
      } catch (_) {
        // Some error getting the age for the response. Assume it's expired.
      }

      lru.remove(req.url);
      await _clearCacheForUrl(req.url);

      // TODO(ngx): avoid duplicate in event of network timeout, maybe (same
      // TODO as in Angular).
      await syncLru();
    }
    return null;
  }

  /// Caches the response from the server. This has to happen all at once,
  /// so that the cache and LRU tracking remain in sync. If the network
  /// request completes before the timeout, this runs inline with the
  /// response flow. If the request times out, an error is returned but the
  /// real network request still runs in the background, to be cached when
  /// it completes.
  Future<void> _cacheResponse(SwRequest req, SwResponse res, LruList lru, bool okToCacheOpaque) async {
    // Only cache successful responses.
    if (!(res.ok || (okToCacheOpaque && res.type == 'opaque'))) return;

    // If caching this response would make the cache exceed its maximum size,
    // evict something first.
    if (lru.size >= _config.maxSize) {
      // The cache is too big, evict something.
      final evictedUrl = lru.pop();
      if (evictedUrl != null) await _clearCacheForUrl(evictedUrl);
    }

    // TODO(ngx): evaluate for possible race conditions during flaky network
    // periods (same TODO as in Angular).

    // Mark this resource as having been accessed recently. This ensures it
    // won't be evicted until enough other resources are requested that it
    // falls off the end of the LRU chain.
    lru.accessed(req.url);

    // Store the response in the cache (cloning because the browser will
    // consume the body during the caching operation).
    await (await _cache).put(req, res.clone());

    // Store the age of the cache.
    final ageTable = await _ageTable;
    await ageTable.write(req.url, {'age': _adapter.time});

    // Sync the LRU chain to non-volatile storage.
    await syncLru();
  }

  /// Deletes all of the saved state which this group uses to track
  /// resources.
  Future<void> cleanup() async {
    // Remove both the cache and the database entries which track LRU stats.
    await Future.wait([
      _cache.then((cache) => _adapter.caches.delete(cache.name)),
      _ageTable.then((table) => _db.delete(table.name)),
      _lruTable.then((table) => _db.delete(table.name)),
    ]);
  }

  /// The names of all caches used by this group.
  Future<List<String>> getCacheNames() async {
    final (cache, ageTable, lruTable) = await (_cache, _ageTable, _lruTable).wait;
    return [cache.name, (ageTable as CacheTable).cacheName, (lruTable as CacheTable).cacheName];
  }

  /// Clears the state of the cache for a particular resource.
  ///
  /// This doesn't remove the resource from the LRU table, that is assumed to
  /// have been done already. This clears the GET and HEAD versions of the
  /// request from the cache itself, as well as the metadata stored in the
  /// age table.
  Future<void> _clearCacheForUrl(String url) async {
    final (cache, ageTable) = await (_cache, _ageTable).wait;
    await Future.wait([
      cache.delete(_adapter.newRequest(url, const SwRequestInit(method: 'GET')), _config.cacheQueryOptions),
      cache.delete(_adapter.newRequest(url, const SwRequestInit(method: 'HEAD')), _config.cacheQueryOptions),
      ageTable.delete(url),
    ]);
  }

  /// Fetches [req]. As in Angular, only a synchronous failure of `fetch`
  /// becomes a 504 response; a rejected fetch propagates.
  Future<SwResponse> _safeFetch(SwRequest req) {
    try {
      return _scope.fetch(req);
    } catch (_) {
      return Future.value(
          _adapter.newResponse(null, const SwResponseInit(status: 504, statusText: 'Gateway Timeout')));
    }
  }

  /// Detects if storage is full or approaching capacity (>= 95% of the
  /// quota), and logs it.
  Future<void> _detectStorageFull() async {
    try {
      final estimate = await _scope.storageEstimate();
      final quota = estimate.quota;
      final usage = estimate.usage;

      // Handle cases where quota or usage might be undefined.
      if (quota == null || usage == null) return;

      // Consider storage "full" if usage is >= 95% of quota. This provides a
      // safety buffer before actual storage exhaustion.
      final usagePercentage = (usage / quota) * 100;
      if (usagePercentage >= 95) {
        _debugHandler.log('Storage is full or nearly full', 'DataGroup($_id).detectStorageFull()');
      }
    } catch (_) {
      // Error estimating storage, possibly by unsupported browser.
    }
  }
}

String _jsNum(num n) => n is int || n != n.truncateToDouble() ? '$n' : '${n.toInt()}';
