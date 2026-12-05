// Port of angular/packages/service-worker/worker/src/manifest.ts.
//
// A manifest is the parsed `ngsw.json`. It is kept as the JSON object it
// was parsed from (so that it is stored, hashed and reported exactly as
// received), with typed accessors.
import '../js_json.dart';
import '../sha1.dart';
import 'scope.dart';

typedef ManifestHash = String;

/// A parsed `ngsw.json`.
extension type const Manifest(Map<String, Object?> json) {
  /// Parses a JSON value read from `ngsw.json` or from the database.
  factory Manifest.fromJson(Object? json) => Manifest((json! as Map).cast<String, Object?>());

  num get configVersion => json['configVersion']! as num;
  num get timestamp => json['timestamp']! as num;

  /// Opaque application data (`appData` of `ngsw-config.json`), or null.
  Object? get appData => json['appData'];
  String get index => json['index']! as String;
  List<AssetGroupConfig> get assetGroups =>
      [for (final g in (json['assetGroups'] as List<Object?>?) ?? const []) AssetGroupConfig._((g! as Map).cast<String, Object?>())];
  List<DataGroupConfig> get dataGroups =>
      [for (final g in (json['dataGroups'] as List<Object?>?) ?? const []) DataGroupConfig._((g! as Map).cast<String, Object?>())];

  /// `{positive, regex}` entries.
  List<({bool positive, String regex})> get navigationUrls => [
        for (final u in (json['navigationUrls'] as List<Object?>?) ?? const [])
          if (u case final Map<Object?, Object?> m) (positive: m['positive'] == true, regex: m['regex']! as String),
      ];

  /// `'freshness'` or `'performance'`.
  String? get navigationRequestStrategy => json['navigationRequestStrategy'] as String?;
  num? get applicationMaxAge => json['applicationMaxAge'] as num?;

  /// URL to content hash.
  Map<String, String> get hashTable => ((json['hashTable'] as Map?) ?? const {}).cast<String, String>();
}

/// An asset group of a [Manifest].
extension type const AssetGroupConfig._(Map<String, Object?> json) {
  String get name => json['name']! as String;

  /// `'prefetch'` or `'lazy'`.
  String get installMode => json['installMode']! as String;

  /// `'prefetch'` or `'lazy'`.
  String get updateMode => json['updateMode']! as String;
  List<String> get urls => ((json['urls'] as List<Object?>?) ?? const []).cast<String>();
  List<String> get patterns => ((json['patterns'] as List<Object?>?) ?? const []).cast<String>();
  SwCacheQueryOptions? get cacheQueryOptions => _cacheQueryOptions(json);
}

/// A data group of a [Manifest].
extension type const DataGroupConfig._(Map<String, Object?> json) {
  String get name => json['name']! as String;
  num get version => json['version']! as num;

  /// `'freshness'` or `'performance'`.
  String get strategy => json['strategy']! as String;
  List<String> get patterns => ((json['patterns'] as List<Object?>?) ?? const []).cast<String>();
  num get maxSize => json['maxSize']! as num;
  num get maxAge => json['maxAge']! as num;
  num? get timeoutMs => _optionalNum(json['timeoutMs']);
  num? get refreshAheadMs => _optionalNum(json['refreshAheadMs']);
  bool? get cacheOpaqueResponses => json['cacheOpaqueResponses'] as bool?;
  SwCacheQueryOptions? get cacheQueryOptions => _cacheQueryOptions(json);
}

/// `timeoutMs`/`refreshAheadMs` are numbers; the generator emits `''` for
/// an empty duration string (JavaScript coerces it to 0 where it is used).
num? _optionalNum(Object? v) => v is String ? (v.isEmpty ? 0 : num.tryParse(v)) : v as num?;

SwCacheQueryOptions? _cacheQueryOptions(Map<String, Object?> json) {
  final o = json['cacheQueryOptions'];
  return o == null ? null : SwCacheQueryOptions.fromJson((o as Map).cast<String, Object?>());
}

/// The hash identifying a manifest: `sha1(JSON.stringify(manifest))`.
ManifestHash hashManifest(Manifest manifest) => sha1(jsJsonStringify(manifest.json));
