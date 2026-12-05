// Port of angular/packages/service-worker/worker/src/db-cache.ts.
import 'dart:convert';

import 'adapter.dart';
import 'database.dart';
import 'named_cache_storage.dart';
import 'scope.dart';

/// A [Database] that uses the `CacheStorage` API to serialize state within
/// mock `Response` objects.
class CacheDatabase implements Database {
  CacheDatabase(this._adapter);

  final Adapter _adapter;
  static const String _cacheNamePrefix = 'db';
  final Map<String, CacheTable> _tables = {};

  @override
  Future<bool> delete(String name) {
    _tables.remove(name);
    return _adapter.caches.delete('$_cacheNamePrefix:$name');
  }

  @override
  Future<List<String>> list() async {
    const prefix = '$_cacheNamePrefix:';
    final allCacheNames = await _adapter.caches.keys();
    // Return the un-prefixed table names, so they can be used with other
    // `CacheDatabase` methods (for example, for opening/deleting a table).
    return [
      for (final name in allCacheNames)
        if (name.startsWith(prefix)) name.substring(prefix.length),
    ];
  }

  @override
  Future<CacheTable> open(String name, [Object? cacheQueryOptions]) async {
    var table = _tables[name];
    if (table == null) {
      final cache = await _adapter.caches.open('$_cacheNamePrefix:$name');
      // Another `open` of the same table may have completed meanwhile.
      table = _tables[name] ??= CacheTable(name, cache, _adapter, cacheQueryOptions as SwCacheQueryOptions?);
    }
    return table;
  }
}

/// A [Table] backed by a `Cache`.
class CacheTable implements Table {
  CacheTable(this.name, this._cache, this._adapter, [this._cacheQueryOptions]) : cacheName = _cache.name;

  @override
  final String name;
  final NamedCache _cache;
  final Adapter _adapter;
  final SwCacheQueryOptions? _cacheQueryOptions;

  /// The name of the backing cache (without the storage prefix).
  final String cacheName;

  SwRequest _request(String key) => _adapter.newRequest('/$key');

  @override
  Future<bool> delete(String key) => _cache.delete(_request(key), _cacheQueryOptions);

  @override
  Future<List<String>> keys() async => [for (final req in await _cache.keys()) req.url.substring(1)];

  @override
  Future<Object?> read(String key) async {
    final res = await _cache.match(_request(key), _cacheQueryOptions);
    if (res == null) throw NotFound(name, key);
    return res.json();
  }

  @override
  Future<void> write(String key, Object value) =>
      _cache.put(_request(key), _adapter.newResponse(jsonEncode(value)));
}
