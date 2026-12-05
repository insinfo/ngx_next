// Port of angular/packages/service-worker/config/src/in.ts: the input
// format of `ngsw-config.json`.
//
// The TypeScript interfaces describe parsed JSON. Here they are classes
// with a `fromJson` factory (lenient like Angular's generator: the JSON
// schema, not the generator, validates enum values) and plain constructors
// for programmatic use.

/// A glob such as `/**/*.js` (Angular's `Glob`).
typedef Glob = String;

/// A duration such as `3d12h` (Angular's `Duration`, renamed so it does
/// not shadow `dart:core`'s); see `parseDurationToMs`.
typedef SwDuration = String;

/// A top-level Angular Service Worker configuration object
/// (`ngsw-config.json`).
class Config {
  const Config({
    required this.index,
    this.appData,
    this.assetGroups,
    this.dataGroups,
    this.navigationUrls,
    this.navigationRequestStrategy,
    this.applicationMaxAge,
  });

  factory Config.fromJson(Map<String, Object?> json) => Config(
        appData: json['appData'],
        index: json['index']! as String,
        assetGroups: (json['assetGroups'] as List<Object?>?)
            ?.map((g) => AssetGroup.fromJson((g! as Map).cast<String, Object?>()))
            .toList(),
        dataGroups: (json['dataGroups'] as List<Object?>?)
            ?.map((g) => DataGroup.fromJson((g! as Map).cast<String, Object?>()))
            .toList(),
        navigationUrls: (json['navigationUrls'] as List<Object?>?)?.cast<String>(),
        navigationRequestStrategy: json['navigationRequestStrategy'] as String?,
        applicationMaxAge: json['applicationMaxAge'] as String?,
      );

  /// Opaque application data, copied into `ngsw.json` and reported with
  /// version events (`SwUpdate.versionUpdates`).
  final Object? appData;

  /// The file that serves as the index page (usually `/index.html`).
  final String index;
  final List<AssetGroup>? assetGroups;
  final List<DataGroup>? dataGroups;

  /// Globs (optionally negated with a leading `!`) of URLs treated as
  /// navigation requests; defaults to all URLs without a file extension.
  final List<Glob>? navigationUrls;

  /// `'performance'` (default) or `'freshness'`.
  final String? navigationRequestStrategy;

  /// Maximum age of a cached application version.
  final SwDuration? applicationMaxAge;
}

/// Configuration for a particular group of assets.
class AssetGroup {
  const AssetGroup({
    required this.name,
    required this.resources,
    this.installMode,
    this.updateMode,
    this.cacheQueryOptions,
  });

  factory AssetGroup.fromJson(Map<String, Object?> json) => AssetGroup(
        name: json['name']! as String,
        installMode: json['installMode'] as String?,
        updateMode: json['updateMode'] as String?,
        resources: AssetGroupResources.fromJson((json['resources']! as Map).cast<String, Object?>()),
        cacheQueryOptions: (json['cacheQueryOptions'] as Map?)?.cast<String, Object?>(),
      );

  final String name;

  /// `'prefetch'` (default) or `'lazy'`.
  final String? installMode;

  /// `'prefetch'` or `'lazy'`; defaults to [installMode].
  final String? updateMode;
  final AssetGroupResources resources;

  /// `{ignoreSearch: bool}` (Angular's `Pick<CacheQueryOptions, 'ignoreSearch'>`).
  final Map<String, Object?>? cacheQueryOptions;
}

/// The `resources` of an [AssetGroup].
class AssetGroupResources {
  const AssetGroupResources({this.files, this.urls, this.hasVersionedFiles = false});

  factory AssetGroupResources.fromJson(Map<String, Object?> json) => AssetGroupResources(
        files: (json['files'] as List<Object?>?)?.cast<String>(),
        urls: (json['urls'] as List<Object?>?)?.cast<String>(),
        hasVersionedFiles: _truthy(json['versionedFiles']),
      );

  /// Globs of files of the build output (relative to the output root).
  final List<Glob>? files;

  /// Globs of URLs (possibly on other origins) cached on first request.
  final List<Glob>? urls;

  /// Whether the obsolete `versionedFiles` option was used (rejected by
  /// the generator).
  final bool hasVersionedFiles;
}

/// Configuration for a particular group of dynamic URLs.
class DataGroup {
  const DataGroup({required this.name, required this.urls, required this.cacheConfig, this.version, this.cacheQueryOptions});

  factory DataGroup.fromJson(Map<String, Object?> json) => DataGroup(
        name: json['name']! as String,
        urls: (json['urls']! as List<Object?>).cast<String>(),
        version: json['version'] as num?,
        cacheConfig: DataGroupCacheConfig.fromJson((json['cacheConfig']! as Map).cast<String, Object?>()),
        cacheQueryOptions: (json['cacheQueryOptions'] as Map?)?.cast<String, Object?>(),
      );

  final String name;
  final List<Glob> urls;

  /// Defaults to 1. Changing it discards previously cached data.
  final num? version;
  final DataGroupCacheConfig cacheConfig;
  final Map<String, Object?>? cacheQueryOptions;
}

/// The `cacheConfig` of a [DataGroup].
class DataGroupCacheConfig {
  const DataGroupCacheConfig({
    required this.maxSize,
    required this.maxAge,
    this.timeout,
    this.refreshAhead,
    this.strategy,
    this.cacheOpaqueResponses,
  });

  factory DataGroupCacheConfig.fromJson(Map<String, Object?> json) => DataGroupCacheConfig(
        maxSize: json['maxSize'] as num?,
        maxAge: json['maxAge']! as String,
        timeout: json['timeout'] as String?,
        refreshAhead: json['refreshAhead'] as String?,
        strategy: json['strategy'] as String?,
        cacheOpaqueResponses: json['cacheOpaqueResponses'] as bool?,
      );

  /// Maximum number of cached responses (LRU eviction).
  final num? maxSize;
  final SwDuration maxAge;
  final SwDuration? timeout;
  final SwDuration? refreshAhead;

  /// `'performance'` (default) or `'freshness'`.
  final String? strategy;
  final bool? cacheOpaqueResponses;
}

bool _truthy(Object? v) => v != null && v != false && v != 0 && v != '';
