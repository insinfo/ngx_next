// Port of angular/packages/service-worker/worker/src/assets.ts.
import 'dart:math' as math;

import 'adapter.dart';
import 'api.dart';
import 'database.dart';
import 'db_cache.dart';
import 'error.dart';
import 'idle.dart';
import 'js_compat.dart';
import 'manifest.dart';
import 'named_cache_storage.dart';
import 'scope.dart';

final math.Random _random = math.Random();

/// A group of assets that are cached in a `Cache` and managed by a given
/// policy.
///
/// Concrete classes derive from this base and specify the exact caching
/// policy.
abstract class AssetGroup {
  AssetGroup(
    this.scope,
    this.adapter,
    this.idle,
    this.config,
    this.hashes,
    this.db,
    String cacheNamePrefix,
  )   : name = config.name,
        // Normalize the config's URLs to take the ServiceWorker's scope into account.
        urls = [for (final url in config.urls) adapter.normalizeUrl(url)],
        // Patterns in the config are regular expressions disguised as strings.
        // Breathe life into them.
        patterns = [for (final pattern in config.patterns) RegExp(pattern)] {
    _urlSet = urls.toSet();
    // This is the primary cache, which holds all of the cached requests for
    // this group. If a resource isn't in this cache, it hasn't been fetched
    // yet.
    cache = adapter.caches.open('$cacheNamePrefix:${config.name}:cache');
    // This is the metadata table, which holds specific information for each
    // cached URL, such as the timestamp of when it was added to the cache.
    metadata = db.open('$cacheNamePrefix:${config.name}:meta', config.cacheQueryOptions);
  }

  final SwGlobalScope scope;
  final Adapter adapter;
  final IdleScheduler idle;
  final AssetGroupConfig config;
  final Map<NormalizedUrl, String> hashes;
  final Database db;

  /// Group name from the configuration.
  final String name;

  /// Normalized resource URLs.
  final List<NormalizedUrl> urls;
  late final Set<String> _urlSet;

  /// Regular expression patterns.
  final List<RegExp> patterns;

  /// The `Cache` used to back this asset group (opened by the constructor).
  late final Future<NamedCache> cache;

  /// Metadata associated with specific cache entries.
  late final Future<Table> metadata;

  /// A deduplication cache, to make sure the SW never makes two network
  /// requests for the same resource at once. Managed by [fetchAndCacheOnce].
  final Map<String, Future<SwResponse>> _inFlightRequests = {};

  bool _handles(String url) => _urlSet.contains(url) || patterns.any((pattern) => pattern.hasMatch(url));

  Future<UpdateCacheStatus> cacheStatus(String url) async {
    final cache = await this.cache;
    final meta = await metadata;
    final req = adapter.newRequest(url);
    final res = await cache.match(req, config.cacheQueryOptions);
    if (res == null) return UpdateCacheStatus.notCached;
    try {
      final data = UrlMetadata.fromJson(await meta.read(req.url));
      if (!data.used) return UpdateCacheStatus.cachedButUnused;
    } catch (_) {
      // Error on the side of safety and assume cached.
    }
    return UpdateCacheStatus.cached;
  }

  /// Initializes this asset group, updating from [updateFrom] if available.
  Future<void> initializeFully([UpdateSource? updateFrom]);

  /// The names of all caches used by this group.
  Future<List<String>> getCacheNames() async {
    final (cache, metadata) = await (this.cache, this.metadata).wait;
    return [cache.name, (metadata as CacheTable).cacheName];
  }

  /// Processes a request for a given resource and returns it, or null if
  /// it's not available.
  Future<SwResponse?> handleFetch(SwRequest req, SwExtendableEvent event) async {
    final url = adapter.normalizeUrl(req.url);
    // Either the request matches one of the known resource URLs, one of the
    // patterns for dynamically matched URLs, or neither.
    if (!_handles(url)) return null;

    // This URL matches a known resource. Either it's been cached already or
    // it's missing, in which case it needs to be loaded from the network.
    final cache = await this.cache;

    // Look for a cached response. If one exists, it can be used to resolve
    // the fetch operation.
    SwResponse? cachedResponse;
    try {
      // Safari 16.4/17 is known to sometimes throw an unexpected internal
      // error on cache access. This try/catch prevents a failure of the
      // handleFetch, as the Driver falls back to safeFetch on critical
      // errors. See angular/angular#50378.
      cachedResponse = await cache.match(req, config.cacheQueryOptions);
    } catch (error) {
      throw SwCriticalError('Cache is throwing while looking for a match: ${jsErrorString(error)}');
    }

    if (cachedResponse != null) {
      // A response has already been cached (which presumably matches the
      // hash for this resource). Check whether it's safe to serve.
      if (hashes.containsKey(url)) {
        // This resource has a hash, and thus is versioned by the manifest.
        return cachedResponse;
      }
      // This resource has no hash, and yet exists in the cache. Check how old
      // this request is to make sure it's still usable.
      if (await _needToRevalidate(req, cachedResponse)) {
        idle.schedule('revalidate(${cache.name}): ${req.url}', () async {
          await fetchAndCacheOnce(req);
        });
      }
      // In either case (revalidation or not), the cached response must be good.
      return cachedResponse;
    }

    // No already-cached response exists, so attempt a fetch/cache operation.
    final res = await fetchAndCacheOnce(_newRequestWithMetadata(req.url, req));

    // If this is successful, the response needs to be cloned as it might be
    // used to respond to multiple fetch operations at the same time.
    return res.clone();
  }

  /// Some resources are cached without a hash, meaning that their expiration
  /// is controlled by HTTP caching headers. Checks whether the given
  /// request/response pair is still valid per the caching headers.
  Future<bool> _needToRevalidate(SwRequest req, SwResponse res) async {
    // Three different strategies apply here:
    // 1) The request has a Cache-Control header, and thus expiration needs to
    //    be based on its age.
    // 2) The request has an Expires header, and expiration is based on the
    //    current timestamp.
    // 3) The request has no applicable caching headers, and must be
    //    revalidated.
    if (res.headers.has('Cache-Control')) {
      // Figure out if there is a max-age directive in the Cache-Control header.
      final cacheControl = res.headers.get('Cache-Control')!;
      final cacheDirectives = [
        for (final v in cacheControl.split(','))
          [for (final (i, part) in v.trim().split('=').indexed) i == 0 ? part.toLowerCase() : part],
      ];

      // Find the max-age directive, if one exists.
      final maxAgeDirective = cacheDirectives.where((v) => v[0] == 'max-age').firstOrNull;
      final cacheAge = maxAgeDirective != null && maxAgeDirective.length > 1 ? maxAgeDirective[1] : null;

      if (cacheAge == null || cacheAge.isEmpty) {
        // No usable TTL defined. Must assume that the response is stale.
        return true;
      }
      try {
        final maxAge = 1000 * jsParseInt(cacheAge);

        // Determine the origin time of this request. If the SW has metadata on
        // the request (which it should), it will have the time the request
        // was added to the cache. If it doesn't for some reason, the request
        // may have a Date header which will serve the same purpose.
        double ts;
        try {
          // Check the metadata table. If a timestamp is there, use it.
          final metaTable = await metadata;
          ts = UrlMetadata.fromJson(await metaTable.read(req.url)).ts.toDouble();
        } catch (_) {
          // Otherwise, look for a Date header.
          final date = res.headers.get('Date');
          if (date == null) {
            // Unable to determine when this response was created. Assume that
            // it's stale, and revalidate it.
            return true;
          }
          ts = jsDateParse(date);
        }
        final age = adapter.time - ts;
        return age < 0 || age > maxAge;
      } catch (_) {
        // Assume stale.
        return true;
      }
    } else if (res.headers.has('Expires')) {
      // Determine if the expiration time has passed. (An unparsable date is
      // NaN, which, as in JavaScript, compares false.)
      final expiresStr = res.headers.get('Expires')!;
      return adapter.time > jsDateParse(expiresStr);
    } else {
      // No way to evaluate staleness, so assume the response is already stale.
      return true;
    }
  }

  /// Fetches the complete state of a cached resource, or null if it's not
  /// found.
  Future<CacheState?> fetchFromCacheOnly(String url) async {
    final cache = await this.cache;
    final metaTable = await this.metadata;

    // Look up the response in the cache.
    final request = adapter.newRequest(url);
    final response = await cache.match(request, config.cacheQueryOptions);
    if (response == null) return null;

    // Next, look up the cached metadata.
    UrlMetadata? metadata;
    try {
      metadata = UrlMetadata.fromJson(await metaTable.read(request.url));
    } catch (_) {
      // Do nothing, not found. This shouldn't happen, but it can be handled.
    }

    // Return both the response and any available metadata.
    return CacheState(response, metadata);
  }

  /// All resources currently stored in the cache which have no associated
  /// hash.
  Future<List<NormalizedUrl>> unhashedResources() async {
    final cache = await this.cache;
    // Start with the set of all cached requests, normalize their URLs and
    // exclude the URLs which have hashes.
    return [
      for (final request in await cache.keys())
        if (adapter.normalizeUrl(request.url) case final url when !hashes.containsKey(url)) url,
    ];
  }

  /// Fetches the given resource from the network, and caches it if able.
  Future<SwResponse> fetchAndCacheOnce(SwRequest req, {bool used = true}) async {
    // `_inFlightRequests` holds information about which caching operations
    // are currently underway for known resources. If this request appears
    // there, another "thread" is already in the process of caching it, and
    // this work should not be duplicated.
    final inFlight = _inFlightRequests[req.url];
    if (inFlight != null) {
      // Wait for it to complete, and hopefully it will have yielded a useful
      // response.
      return inFlight;
    }

    // No other caching operation is being attempted for this resource, so it
    // will be owned here. Go to the network and get the correct version.
    final fetchOp = fetchFromNetwork(req);

    // Save this operation in `_inFlightRequests` so any other "thread"
    // attempting to cache it will block on this chain instead of duplicating
    // effort.
    _inFlightRequests[req.url] = fetchOp;

    // Make sure this attempt is cleaned up properly on failure.
    try {
      // Wait for a response.
      final res = await fetchOp;

      // It's very important that only successful responses are cached.
      // Unsuccessful responses should never be cached as this can completely
      // break applications.
      if (!res.ok) {
        throw SwError('Response not Ok (fetchAndCacheOnce): request for ${req.url} returned response '
            '${res.status} ${res.statusText}');
      }

      try {
        // This response is safe to cache (as long as it's cloned). Wait until
        // the cache operation is complete.
        final cache = await this.cache;
        await cache.put(req, res.clone());

        // If the request is not hashed, update its metadata, especially the
        // timestamp. This is needed for future determination of whether this
        // cached response is stale or not.
        if (!hashes.containsKey(adapter.normalizeUrl(req.url))) {
          // Metadata is tracked for requests that are unhashed.
          final meta = UrlMetadata(ts: adapter.time, used: used);
          final metaTable = await metadata;
          await metaTable.write(req.url, meta.toJson());
        }

        return res;
      } catch (err) {
        // Among other cases, this can happen when the user clears all data
        // through the DevTools, but the SW is still running and serving
        // another tab. In that case, trying to write to the caches throws an
        // `Entry was not found` error. If this happens the SW can no longer
        // work correctly. This situation is unrecoverable.
        throw SwCriticalError(
            "Failed to update the caches for request to '${req.url}' (fetchAndCacheOnce): ${errorToString(err)}");
      }
    } finally {
      // Finally, it can be removed from `_inFlightRequests`. This might
      // result in a double-remove if some other chain was already making this
      // request too, but that won't hurt anything.
      _inFlightRequests.remove(req.url);
    }
  }

  Future<SwResponse> fetchFromNetwork(SwRequest req, [int redirectLimit = 3]) async {
    // Make a cache-busted request for the resource.
    final res = await cacheBustedFetchFromNetwork(req);

    // Check for redirected responses, and follow the redirects.
    if (res.redirected && res.url.isNotEmpty) {
      // If the redirect limit is exhausted, fail with an error.
      if (redirectLimit == 0) {
        throw SwCriticalError('Response hit redirect limit (fetchFromNetwork): request redirected too many '
            'times, next is ${res.url}');
      }
      // Unwrap the redirect directly.
      return fetchFromNetwork(_newRequestWithMetadata(res.url, req), redirectLimit - 1);
    }
    return res;
  }

  /// Loads a particular asset from the network, accounting for hash
  /// validation.
  Future<SwResponse> cacheBustedFetchFromNetwork(SwRequest req) async {
    final url = adapter.normalizeUrl(req.url);

    // If a hash is available for this resource, then compare the fetched
    // version with the canonical hash. Otherwise, the network version will
    // have to be trusted.
    final canonicalHash = hashes[url];
    if (canonicalHash == null) {
      // This URL doesn't exist in our hash database, so it must be requested
      // directly.
      return safeFetch(req);
    }

    // Ideally, the resource would be requested with cache-busting to
    // guarantee the SW gets the freshest version. However, doing this would
    // eliminate any chance of the response being in the HTTP cache. Given
    // that the browser has recently actively loaded the page, it's likely
    // that many of the responses the SW needs to cache are in the HTTP cache
    // and are fresh enough to use. So the resource is fetched directly,
    // without cache-busting, and if the hash test fails a cache-busted
    // request is tried before concluding that the resource isn't correct.

    // Fetch the resource from the network (possibly hitting the HTTP cache).
    var response = await safeFetch(req);

    // A cache-busted request is necessary only if the request was successful
    // but the hash of the retrieved contents does not match the canonical
    // hash from the manifest.
    var makeCacheBustedRequest = response.ok;
    if (makeCacheBustedRequest) {
      // (Clone the response so it can be used later if it proves to be valid.)
      final fetchedHash = await adapter.sha1Binary(await response.clone().arrayBuffer());
      makeCacheBustedRequest = fetchedHash != canonicalHash;
    }

    // Make a cache busted request to the network, if necessary.
    if (makeCacheBustedRequest) {
      // Hash failure, the version that was retrieved under the default URL
      // did not have the hash expected. This could be because the HTTP cache
      // got in the way and returned stale data, or because the version on the
      // server really doesn't match. A cache-busting request will
      // differentiate these two situations.
      // TODO(ngx): handle the case where the URL has parameters already
      // (unlikely for assets; same TODO as in Angular).
      final cacheBustReq = _newRequestWithMetadata(_cacheBust(req.url), req);
      response = await safeFetch(cacheBustReq);

      // If the response was successful, check the contents against the
      // canonical hash.
      if (response.ok) {
        final cacheBustedHash = await adapter.sha1Binary(await response.clone().arrayBuffer());

        // If the cache-busted version doesn't match, then the manifest is not
        // an accurate representation of the server's current set of files,
        // and the SW should give up.
        if (canonicalHash != cacheBustedHash) {
          throw SwCriticalError('Hash mismatch (cacheBustedFetchFromNetwork): ${req.url}: expected '
              '$canonicalHash, got $cacheBustedHash (after cache busting)');
        }
      }
    }

    // At this point, `response` is either successful with a matching hash or
    // is unsuccessful. Before returning it, check whether it failed with a
    // 404 status. This would signify an unrecoverable state.
    if (!response.ok && response.status == 404) {
      throw SwUnrecoverableStateError(
          'Failed to retrieve hashed resource from the server. (AssetGroup: ${config.name} | URL: $url)');
    }

    // Return the response (successful or unsuccessful).
    return response;
  }

  /// Possibly updates a resource, if it's expired and needs to be updated.
  /// A no-op otherwise.
  Future<bool> maybeUpdate(UpdateSource updateFrom, SwRequest req, SwCache cache) async {
    final url = adapter.normalizeUrl(req.url);
    // Check if this resource is hashed and already exists in the cache of a
    // prior version.
    final hash = hashes[url];
    if (hash != null) {
      // Check the caches of prior versions, using the hash to ensure the
      // correct version of the resource is loaded.
      final res = await updateFrom.lookupResourceWithHash(url, hash);

      // If a previously cached version was available, copy it over to this
      // cache.
      if (res != null) {
        await cache.put(req, res);
        // No need to do anything further with this resource, it's now cached
        // properly.
        return true;
      }
    }
    // No up-to-date version of this resource could be found.
    return false;
  }

  /// Creates a new request for [url], preserving only metadata of [options]
  /// that are known to be safe.
  ///
  /// Currently, headers, referrer, referrer policy, redirect policy, an
  /// explicit `credentials: 'omit'`, and the HTTP cache mode are preserved.
  /// On cross-origin redirects, sensitive headers are removed. This includes
  /// `Authorization`, as required by the Fetch redirect algorithm, and
  /// forbidden request headers that could contain credentials.
  ///
  /// `credentials: 'same-origin'` and `'include'` are intentionally not
  /// preserved: forwarding `'include'` could leak cookies to cross-origin
  /// asset hosts, and `'same-origin'` is the default. Requests with
  /// `cache: 'only-if-cached'` and `mode != 'same-origin'` are
  /// short-circuited earlier in `Driver.onFetch()`.
  // TODO(ngx): like Angular (TODO(gkalpak)), investigate preserving more
  // metadata (see angular/angular#41931).
  SwRequest _newRequestWithMetadata(String url, SwRequest options) {
    var headers = options.headers;
    final parsedUrl = adapter.parseUrl(url, adapter.origin);
    final hasHeaders = headers.keys.isNotEmpty;

    if (hasHeaders && parsedUrl.origin != adapter.origin) {
      headers = adapter.newHeaders(options.headers)
        ..delete('Authorization')
        ..delete('Proxy-Authorization')
        ..delete('Cookie');
    }

    return adapter.newRequest(
      url,
      SwRequestInit(
        headers: headers,
        referrer: options.referrer,
        referrerPolicy: options.referrerPolicy,
        redirect: options.redirect,
        credentials: options.credentials == 'omit' ? 'omit' : null,
        cache: options.cache,
      ),
    );
  }

  /// A cache-busting URL for [url].
  String _cacheBust(String url) =>
      '$url${url.contains('?') ? '&' : '?'}ngsw-cache-bust=${jsNumberString(_random.nextDouble())}';

  Future<SwResponse> safeFetch(SwRequest req) async {
    try {
      return await scope.fetch(req);
    } catch (_) {
      return adapter.newResponse('', const SwResponseInit(status: 504, statusText: 'Gateway Timeout'));
    }
  }
}

/// An [AssetGroup] that prefetches all of its resources during
/// initialization.
class PrefetchAssetGroup extends AssetGroup {
  PrefetchAssetGroup(super.scope, super.adapter, super.idle, super.config, super.hashes, super.db, super.cacheNamePrefix);

  @override
  Future<void> initializeFully([UpdateSource? updateFrom]) async {
    // Open the cache which actually holds requests.
    final cache = await this.cache;

    // Cache all known resources serially. Any error stops the sequence.
    for (final url in urls) {
      final req = adapter.newRequest(url);

      bool alreadyCached;
      try {
        // Safari 16.4/17 is known to sometimes throw an unexpected internal
        // error on cache access (angular/angular#50378).
        // First, check the cache to see if there is already a copy of this
        // resource.
        alreadyCached = await cache.match(req, config.cacheQueryOptions) != null;
      } catch (error) {
        throw SwCriticalError(
            'Cache is throwing while looking for a match in a PrefetchAssetGroup: ${jsErrorString(error)}');
      }

      // If the resource is in the cache already, it can be skipped.
      if (alreadyCached) continue;

      // If an update source is available.
      if (updateFrom != null && await maybeUpdate(updateFrom, req, cache)) continue;

      // Otherwise, go to the network and hopefully cache the response (if
      // successful).
      await fetchAndCacheOnce(req, used: false);
    }

    // Handle updating of unknown (unhashed) resources. This is only possible
    // if there's a source to update from.
    if (updateFrom != null) {
      final metaTable = await metadata;

      // Select all of the previously cached resources. These are cached
      // unhashed resources from previous versions of the app, in any asset
      // group. Narrow them down to those handled by this group (a known URL,
      // or one matching a pattern), and process each in turn.
      final previous = await updateFrom.previouslyCachedResources();
      for (final url in previous.where(_handles)) {
        final req = adapter.newRequest(url);

        // It's possible that the resource in question is already cached. If
        // so, continue to the next one.
        final alreadyCached = await cache.match(req, config.cacheQueryOptions) != null;
        if (alreadyCached) continue;

        // Get the most recent old version of the resource.
        final res = await updateFrom.lookupResourceWithoutHash(url);
        if (res == null || res.metadata == null) {
          // Unexpected, but not harmful.
          continue;
        }

        // Write it into the cache. It may already be expired, but it can still
        // serve traffic until it's updated (stale-while-revalidate approach).
        await cache.put(req, res.response);
        await metaTable.write(req.url, UrlMetadata(ts: res.metadata!.ts, used: false).toJson());
      }
    }
  }
}

/// An [AssetGroup] whose resources are fetched on first request.
class LazyAssetGroup extends AssetGroup {
  LazyAssetGroup(super.scope, super.adapter, super.idle, super.config, super.hashes, super.db, super.cacheNamePrefix);

  @override
  Future<void> initializeFully([UpdateSource? updateFrom]) async {
    // No action necessary if no update source is available - resources
    // managed in this group are all lazily loaded, so there's nothing to
    // initialize.
    if (updateFrom == null) return;

    // Open the cache which actually holds requests.
    final cache = await this.cache;

    // Loop through the listed resources, caching any which are available.
    for (final url in urls) {
      final req = adapter.newRequest(url);

      bool alreadyCached;
      try {
        // Safari 16.4/17 (angular/angular#50378): see PrefetchAssetGroup.
        alreadyCached = await cache.match(req, config.cacheQueryOptions) != null;
      } catch (error) {
        throw SwCriticalError(
            'Cache is throwing while looking for a match in a LazyAssetGroup: ${jsErrorString(error)}');
      }

      // If the resource is in the cache already, it can be skipped.
      if (alreadyCached) continue;

      final updated = await maybeUpdate(updateFrom, req, cache);
      if (config.updateMode == 'prefetch' && !updated) {
        // If the resource was not updated, either it was not cached before or
        // the previously cached version didn't match the updated hash. In
        // that case, prefetch update mode dictates that the resource will be
        // updated, except if it was not previously utilized. Check the status
        // of the cached resource to see.
        final cacheStatus = await updateFrom.recentCacheStatus(url);

        // If the resource is not cached, or was cached but unused, then it
        // will be loaded lazily.
        if (cacheStatus != UpdateCacheStatus.cached) continue;

        // Update from the network.
        await fetchAndCacheOnce(req, used: false);
      }
    }
  }
}
