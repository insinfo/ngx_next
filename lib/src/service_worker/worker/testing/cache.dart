// Port of angular/packages/service-worker/worker/testing/cache.ts.
import 'dart:convert';

import '../scope.dart';
import 'fetch.dart';
import 'utils.dart';

/// Observes (and may fail, by throwing) the calls to all [MockCache]s, like
/// a Jasmine spy on `MockCache.prototype`. [method] is `match`, `put`,
/// `delete` or `keys`; [request] and [options] are its arguments.
typedef MockCacheSpy = void Function(String method, SwRequest? request, SwCacheQueryOptions? options);

/// In-memory `CacheStorage`, optionally hydrated from [MockCacheStorage.dehydrate]d
/// state.
class MockCacheStorage implements SwCacheStorage {
  MockCacheStorage(this._origin, [String? hydrateFrom]) {
    if (hydrateFrom != null) {
      final hydrated = (jsonDecode(hydrateFrom) as Map).cast<String, Object?>();
      hydrated.forEach((name, cache) {
        _caches[name] = MockCache(_origin, (cache! as Map).cast<String, Object?>());
      });
    }
  }

  final String _origin;
  final Map<String, MockCache> _caches = {};

  @override
  Future<bool> has(String name) async => _caches.containsKey(name);

  @override
  Future<List<String>> keys() async => _caches.keys.toList();

  @override
  Future<MockCache> open(String name) async => _caches.putIfAbsent(name, () => MockCache(_origin));

  @override
  Future<SwResponse?> match(SwRequest req, [SwCacheQueryOptions? options]) async {
    for (final cache in _caches.values.toList()) {
      final res = await cache.match(req);
      if (res != null) return res;
    }
    return null;
  }

  @override
  Future<bool> delete(String name) async => _caches.remove(name) != null;

  /// Serializes all caches (see the `MockCacheStorage(origin, hydrateFrom)`
  /// constructor).
  String dehydrate() => jsonEncode({for (final e in _caches.entries) e.key: e.value.dehydrate()});
}

/// In-memory `Cache`, keyed by the normalized request URL.
class MockCache implements SwCache {
  MockCache(this._origin, [Map<String, Object?>? hydrated]) {
    hydrated?.forEach((url, value) {
      final resp = (value! as Map).cast<String, Object?>();
      _cache[url] = MockResponse(
        resp['body'] as String?,
        status: resp['status']! as int,
        statusText: resp['statusText']! as String,
        headers: (resp['headers']! as Map).cast<String, String>(),
      );
    });
  }

  /// Spy on all [MockCache] instances; reset it to null after each test.
  static MockCacheSpy? spy;

  final String _origin;
  final Map<String, SwResponse> _cache = {};

  @override
  Future<bool> delete(SwRequest request, [SwCacheQueryOptions? options]) async {
    spy?.call('delete', request, options);
    var url = _getRequestUrl(request);
    if (_cache.containsKey(url)) {
      _cache.remove(url);
      return true;
    } else if (options?.ignoreSearch ?? false) {
      url = _stripQueryAndHash(url);
      final cachedUrl = _cache.keys.where((key) => url == _stripQueryAndHash(key)).firstOrNull;
      if (cachedUrl != null) {
        _cache.remove(cachedUrl);
        return true;
      }
    }
    return false;
  }

  @override
  Future<List<SwRequest>> keys() async {
    spy?.call('keys', null, null);
    return [for (final url in _cache.keys) MockRequest(url)];
  }

  /// The cached URLs (normalized).
  List<String> get urls => _cache.keys.toList();

  @override
  Future<SwResponse?> match(SwRequest request, [SwCacheQueryOptions? options]) async {
    spy?.call('match', request, options);
    var url = _getRequestUrl(request);
    var res = _cache[url];
    if (res == null && (options?.ignoreSearch ?? false)) {
      // Check if the cache has the url by ignoring search.
      url = _stripQueryAndHash(url);
      final matchingReq = _cache.keys.where((key) => url == _stripQueryAndHash(key)).firstOrNull;
      if (matchingReq != null) res = _cache[matchingReq];
    }
    return res?.clone();
  }

  /// All cached responses, or those matching [request].
  Future<List<SwResponse>> matchAll([SwRequest? request, SwCacheQueryOptions? options]) async {
    if (request == null) return _cache.values.toList();
    final res = await match(request, options);
    return res == null ? [] : [res];
  }

  @override
  Future<void> put(SwRequest request, SwResponse response) async {
    spy?.call('put', request, null);
    final url = _getRequestUrl(request);
    _cache[url] = response.clone();
    // Even though the body above is cloned, consume it here because the real
    // cache consumes the body.
    await response.text();
  }

  Map<String, Object?> dehydrate() => {
        for (final e in _cache.entries)
          e.key: {
            'body': (e.value as MockResponse).bodyText,
            'status': e.value.status,
            'statusText': e.value.statusText,
            'headers': {for (final h in (e.value as MockResponse).headers.map.entries) h.key: h.value},
          },
      };

  /// The normalized URL of a request.
  String _getRequestUrl(SwRequest request) => normalizeUrl(request.url, _origin);

  static final RegExp _queryAndHash = RegExp(r'[?#].*');

  /// Removes the query/hash part from a url.
  String _stripQueryAndHash(String url) => url.replaceFirst(_queryAndHash, '');
}

/// Simulates a situation (bug?) where the user clears the caches from
/// DevTools while the SW is still running (e.g. serving another tab) and
/// keeps references to the deleted caches.
Future<void> clearAllCaches(SwCacheStorage caches) async {
  final cacheNames = await caches.keys();
  final cacheInstances = await Future.wait([for (final name in cacheNames) caches.open(name)]);

  // Delete all cache instances from `CacheStorage`.
  await Future.wait([for (final name in cacheNames) caches.delete(name)]);

  // Delete all entries from each cache instance.
  await Future.wait([
    for (final cache in cacheInstances)
      () async {
        final keys = await cache.keys();
        await Future.wait([for (final key in keys) cache.delete(key)]);
      }(),
  ]);
}
