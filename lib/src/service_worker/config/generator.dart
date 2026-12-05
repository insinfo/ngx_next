// Port of angular/packages/service-worker/config/src/generator.ts: turns an
// `ngsw-config.json` [Config] into the `ngsw.json` control file read by the
// service worker. The output is key-for-key identical to Angular's, so an
// application can switch between the Angular and the ngx_next worker.
import '../js_json.dart';
import 'duration.dart';
import 'filesystem.dart';
import 'glob.dart';
import 'in.dart';

const List<String> _defaultNavigationUrls = [
  '/**', // Include all URLs.
  '!/**/*.*', // Exclude URLs to files (containing a file extension in the last segment).
  '!/**/*__*', // Exclude URLs containing `__` in the last segment.
  '!/**/*__*/**', // Exclude URLs containing `__` in any other segment.
];

/// Number of files hashed concurrently.
const int _hashBatchSize = 500;

/// Consumes service worker configuration files and processes them into
/// control files.
class Generator {
  /// [clock] returns the current time in milliseconds since the epoch (the
  /// `timestamp` of the manifest); it defaults to the system clock.
  Generator(this.fs, this._baseHref, {int Function()? clock}) : _clock = clock ?? _now;

  final Filesystem fs;
  final String _baseHref;
  final int Function() _clock;

  static int _now() => DateTime.now().millisecondsSinceEpoch;

  /// Produces the JSON object of `ngsw.json` (see [stringifyControl] for its
  /// textual form).
  Future<Map<String, Object?>> process(Config config) async {
    final unorderedHashTable = <String, String>{};
    final assetGroups = await _processAssetGroups(config, unorderedHashTable);
    final applicationMaxAge = config.applicationMaxAge;

    return {
      'configVersion': 1,
      'timestamp': _clock(),
      if (config.appData != null) 'appData': config.appData,
      'index': _joinUrls(_baseHref, config.index),
      'assetGroups': assetGroups,
      'dataGroups': _processDataGroups(config),
      'hashTable': _withOrderedKeys(unorderedHashTable),
      'navigationUrls': processNavigationUrls(_baseHref, config.navigationUrls),
      'navigationRequestStrategy': config.navigationRequestStrategy ?? 'performance',
      if (applicationMaxAge != null && applicationMaxAge.isNotEmpty)
        'applicationMaxAge': parseDurationToMs(applicationMaxAge),
    };
  }

  Future<List<Map<String, Object?>>> _processAssetGroups(Config config, Map<String, String> hashTable) async {
    // Retrieve all files of the build.
    final allFiles = await fs.list('/');
    final seen = <String>{};
    final filesPerGroup = <(AssetGroup, List<String>)>[];

    // Compute which files belong to each asset-group.
    for (final group in config.assetGroups ?? const <AssetGroup>[]) {
      if (group.resources.hasVersionedFiles) {
        throw StateError("Asset-group '${group.name}' in 'ngsw-config.json' uses the 'versionedFiles' option, "
            "which is no longer supported. Use 'files' instead.");
      }

      final fileMatcher = _globListToMatcher(group.resources.files ?? const []);
      final matchedFiles = allFiles.where((file) => fileMatcher(file) && !seen.contains(file)).toList()..sort();
      seen.addAll(matchedFiles);
      filesPerGroup.add((group, matchedFiles));
    }

    // Compute hashes for all matched files and add them to the hash-table.
    final allMatchedFiles = [for (final (_, files) in filesPerGroup) ...files]..sort();
    final allMatchedHashes = <String>[];
    for (var i = 0; i < allMatchedFiles.length; i += _hashBatchSize) {
      final end = i + _hashBatchSize < allMatchedFiles.length ? i + _hashBatchSize : allMatchedFiles.length;
      allMatchedHashes.addAll(await Future.wait([for (var j = i; j < end; j++) fs.hash(allMatchedFiles[j])]));
    }
    for (var i = 0; i < allMatchedFiles.length; i++) {
      hashTable[_joinUrls(_baseHref, allMatchedFiles[i])] = allMatchedHashes[i];
    }

    // Generate and return the processed asset-groups.
    return [
      for (final (group, matchedFiles) in filesPerGroup)
        {
          'name': group.name,
          'installMode': group.installMode ?? 'prefetch',
          'updateMode': group.updateMode ?? group.installMode ?? 'prefetch',
          'cacheQueryOptions': _buildCacheQueryOptions(group.cacheQueryOptions),
          'urls': [for (final url in matchedFiles) _joinUrls(_baseHref, url)],
          'patterns': [
            for (final url in group.resources.urls ?? const <String>[])
              _urlToRegex(url, _baseHref, literalQuestionMark: true),
          ],
        },
    ];
  }

  List<Map<String, Object?>> _processDataGroups(Config config) => [
        for (final group in config.dataGroups ?? const <DataGroup>[])
          {
            'name': group.name,
            'patterns': [for (final url in group.urls) _urlToRegex(url, _baseHref, literalQuestionMark: true)],
            'strategy': group.cacheConfig.strategy ?? 'performance',
            if (group.cacheConfig.maxSize != null) 'maxSize': group.cacheConfig.maxSize,
            'maxAge': parseDurationToMs(group.cacheConfig.maxAge),
            // `timeout && parseDurationToMs(timeout)`: an empty string is
            // kept as is, like in Angular.
            if (group.cacheConfig.timeout != null)
              'timeoutMs': _durationOrEmpty(group.cacheConfig.timeout!),
            if (group.cacheConfig.refreshAhead != null)
              'refreshAheadMs': _durationOrEmpty(group.cacheConfig.refreshAhead!),
            if (group.cacheConfig.cacheOpaqueResponses != null)
              'cacheOpaqueResponses': group.cacheConfig.cacheOpaqueResponses,
            'cacheQueryOptions': _buildCacheQueryOptions(group.cacheQueryOptions),
            'version': group.version ?? 1,
          },
      ];
}

/// Serializes a control object like `JSON.stringify(control, null, 2)`,
/// i.e. the exact content of `ngsw.json` written by the Angular CLI.
String stringifyControl(Map<String, Object?> control) => jsJsonStringify(control, indent: '  ');

Object _durationOrEmpty(String duration) => duration.isEmpty ? duration : parseDurationToMs(duration);

/// Converts `navigationUrls` globs (with `!` for exclusions) into the
/// `{positive, regex}` entries of `ngsw.json`. [urls] defaults to all URLs
/// except files and URLs containing `__`.
List<Map<String, Object?>> processNavigationUrls(String baseHref, [List<String>? urls]) => [
      for (final raw in urls ?? _defaultNavigationUrls)
        () {
          final positive = !raw.startsWith('!');
          final url = positive ? raw : raw.substring(1);
          return <String, Object?>{'positive': positive, 'regex': '^${_urlToRegex(url, baseHref)}\$'};
        }(),
    ];

bool Function(String file) _globListToMatcher(List<String> globs) {
  final patterns = [
    for (final pattern in globs)
      pattern.startsWith('!')
          ? (positive: false, regex: RegExp('^${globToRegex(pattern.substring(1))}\$'))
          : (positive: true, regex: RegExp('^${globToRegex(pattern)}\$')),
  ];
  return (file) {
    var isMatch = false;
    for (final pattern in patterns) {
      if (pattern.positive) {
        isMatch = isMatch || pattern.regex.hasMatch(file);
      } else {
        isMatch = isMatch && !pattern.regex.hasMatch(file);
      }
    }
    return isMatch;
  };
}

final RegExp _leadingDotSlash = RegExp(r'^\.(?=\/)');

String _urlToRegex(String url, String baseHref, {bool literalQuestionMark = false}) {
  if (!url.startsWith('/') && !url.contains('://')) {
    // Prefix relative URLs with `baseHref`.
    // Strip a leading `.` from a relative `baseHref` (e.g. `./foo/`), since it
    // would result in an incorrect regex (matching a literal `.`).
    url = _joinUrls(baseHref.replaceFirst(_leadingDotSlash, ''), url);
  }
  return globToRegex(url, literalQuestionMark: literalQuestionMark);
}

String _joinUrls(String a, String b) {
  if (a.endsWith('/') && b.startsWith('/')) {
    return a + b.substring(1);
  } else if (!a.endsWith('/') && !b.startsWith('/')) {
    return '$a/$b';
  }
  return a + b;
}

Map<String, String> _withOrderedKeys(Map<String, String> unordered) {
  final keys = unordered.keys.toList()..sort();
  return {for (final key in keys) key: unordered[key]!};
}

Map<String, Object?> _buildCacheQueryOptions(Map<String, Object?>? inOptions) => {
      'ignoreVary': true,
      ...?inOptions,
    };
