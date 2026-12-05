// Port of angular/packages/service-worker/worker/src/api.ts.
import 'scope.dart';

/// Status of a resource in the most recent cache (see
/// [UpdateSource.recentCacheStatus]).
enum UpdateCacheStatus { notCached, cachedButUnused, cached }

/// A URL that has been normalized relative to an origin (usually that of the
/// ServiceWorker): the path for same-origin URLs, the full URL otherwise.
///
/// Like Angular's branded string: a `NormalizedUrl` is a `String`, but a
/// `String` is not a `NormalizedUrl`.
extension type const NormalizedUrl._(String _value) implements String {
  /// Marks [url] as normalized (it must already be).
  const NormalizedUrl.unsafe(String url) : this._(url);
}

/// A source for old versions of URL contents and other resources.
///
/// Used to abstract away the fetching of old contents, to avoid a circular
/// dependency between the `Driver` and `AppVersion`.
abstract class UpdateSource {
  /// Looks up an older version of a resource for which the hash is known.
  /// Returns null if it doesn't exist or doesn't match [hash].
  Future<SwResponse?> lookupResourceWithHash(NormalizedUrl url, String hash);

  /// Looks up the most recent previous version of a resource for which the
  /// hash is not known, with the metadata needed to re-cache it.
  Future<CacheState?> lookupResourceWithoutHash(NormalizedUrl url);

  /// The URLs of all of the resources which were previously cached (to
  /// discover resources picked up by URL patterns).
  Future<List<NormalizedUrl>> previouslyCachedResources();

  /// Whether a resource exists in the most recent cache, and whether it was
  /// used.
  Future<UpdateCacheStatus> recentCacheStatus(String url);
}

/// Metadata cached along with a URL.
class UrlMetadata {
  const UrlMetadata({required this.ts, required this.used});

  factory UrlMetadata.fromJson(Object? json) {
    final map = json! as Map;
    return UrlMetadata(ts: map['ts']! as num, used: map['used'] == true);
  }

  /// When this URL was stored in the cache (UNIX time in milliseconds).
  final num ts;

  /// Whether the resource was requested before for this cached instance.
  final bool used;

  Map<String, Object?> toJson() => {'ts': ts, 'used': used};
}

/// The fully cached state of a resource: the `Response` and its metadata.
class CacheState {
  const CacheState(this.response, [this.metadata]);
  final SwResponse response;
  final UrlMetadata? metadata;
}

/// Receives debug messages (implemented by `DebugHandler`).
abstract class DebugLogger {
  /// Logs [value] (a message or an error) with an optional [context].
  void log(Object value, [String context = '']);
}

class DebugState {
  const DebugState({required this.state, required this.why, required this.latestHash, required this.lastUpdateCheck});
  final String state;
  final String why;
  final String? latestHash;
  final num? lastUpdateCheck;
}

class DebugVersion {
  const DebugVersion({required this.hash, required this.manifest, required this.clients, required this.status});
  final String hash;
  final Object manifest;
  final List<String> clients;
  final String status;
}

class DebugIdleState {
  const DebugIdleState({required this.queue, required this.lastTrigger, required this.lastRun});
  final List<String> queue;
  final num? lastTrigger;
  final num? lastRun;
}

abstract class Debuggable {
  Future<DebugState> debugState();
  Future<List<DebugVersion>> debugVersions();
  Future<DebugIdleState> debugIdleState();
}
