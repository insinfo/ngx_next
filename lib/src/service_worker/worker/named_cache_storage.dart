// Port of angular/packages/service-worker/worker/src/named-cache-storage.ts.
import 'scope.dart';

/// A [SwCache] that knows its (un-prefixed) name.
class NamedCache implements SwCache {
  NamedCache(this._cache, this.name);

  final SwCache _cache;

  /// The cache name, without the [NamedCacheStorage] prefix.
  final String name;

  /// The underlying cache.
  SwCache get original => _cache;

  @override
  Future<SwResponse?> match(SwRequest request, [SwCacheQueryOptions? options]) => _cache.match(request, options);

  @override
  Future<void> put(SwRequest request, SwResponse response) => _cache.put(request, response);

  @override
  Future<bool> delete(SwRequest request, [SwCacheQueryOptions? options]) => _cache.delete(request, options);

  @override
  Future<List<SwRequest>> keys() => _cache.keys();
}

/// A wrapper around `CacheStorage` that:
/// - names all opened caches ([NamedCache.name]), so other operations that
///   need the cache name are easy;
/// - namespaces cache names to avoid conflicts with other caches (and other
///   service workers with different scopes) on the same origin.
class NamedCacheStorage implements SwCacheStorage {
  NamedCacheStorage(this.original, this._cacheNamePrefix);

  final SwCacheStorage original;
  final String _cacheNamePrefix;

  @override
  Future<bool> delete(String cacheName) => original.delete('$_cacheNamePrefix:$cacheName');

  @override
  Future<bool> has(String cacheName) => original.has('$_cacheNamePrefix:$cacheName');

  @override
  Future<List<String>> keys() async {
    final prefix = '$_cacheNamePrefix:';
    final allCacheNames = await original.keys();
    return [
      for (final name in allCacheNames)
        if (name.startsWith(prefix)) name.substring(prefix.length),
    ];
  }

  @override
  Future<SwResponse?> match(SwRequest request, [SwCacheQueryOptions? options]) => original.match(request, options);

  @override
  Future<NamedCache> open(String cacheName) async =>
      NamedCache(await original.open('$_cacheNamePrefix:$cacheName'), cacheName);
}
