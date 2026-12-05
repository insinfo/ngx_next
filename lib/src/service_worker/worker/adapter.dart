// Port of angular/packages/service-worker/worker/src/adapter.ts.
import 'dart:async';
import 'dart:typed_data';

import '../sha1.dart' as sha1_impl;
import 'api.dart';
import 'named_cache_storage.dart';
import 'scope.dart';

/// The parts of a URL used by the worker.
typedef ParsedUrl = ({String origin, String path, String search});

/// Adapts the service worker to its runtime environment.
///
/// Mostly, this is used to mock out identifiers which are otherwise read
/// from the global scope: constructors of the Fetch API types, the clock,
/// timers and URL parsing. The browser implementation is `BrowserAdapter`;
/// tests use `SwTestHarness`.
abstract class Adapter {
  Adapter(this.scopeUrl, SwCacheStorage caches) {
    final parsedScopeUrl = parseUrl(scopeUrl);

    // Determine the origin from the registration scope. This is used to
    // differentiate between relative and absolute URLs.
    origin = parsedScopeUrl.origin;

    // Use the baseHref in the cache name prefix to avoid clash of cache names
    // for SWs with different scopes on the same domain.
    this.caches = NamedCacheStorage(caches, 'ngsw:${parsedScopeUrl.path}');
  }

  final String scopeUrl;
  late final NamedCacheStorage caches;
  late final String origin;

  /// Wrapper around the `Request` constructor.
  SwRequest newRequest(String url, [SwRequestInit? init]);

  /// Wrapper around the `Response` constructor; [body] is a `String` or
  /// null.
  SwResponse newResponse(String? body, [SwResponseInit? init]);

  /// Wrapper around the `Headers` constructor; [headers] is an [SwHeaders]
  /// or a `Map<String, String>`.
  SwHeaders newHeaders(Object headers);

  /// Whether [source] is a `Client`.
  bool isClient(Object? source) => source is SwClient;

  /// The current UNIX time in milliseconds.
  int get time => DateTime.now().millisecondsSinceEpoch;

  /// A normalized representation of a URL such as those found in the
  /// ServiceWorker's `ngsw.json` configuration:
  /// 1. Resolve the URL relative to the ServiceWorker's scope.
  /// 2. If the URL is relative to the ServiceWorker's own origin, return only
  ///    the path part. Otherwise, return the full URL.
  NormalizedUrl normalizeUrl(String url) {
    final parsed = parseUrl(url, scopeUrl);
    return NormalizedUrl.unsafe(parsed.origin == origin ? parsed.path : url);
  }

  /// Parses a URL into its `origin`, `path` (pathname) and `search` parts,
  /// resolving it against [relativeTo] if given (WHATWG `URL` semantics).
  ParsedUrl parseUrl(String url, [String? relativeTo]) => parseUrlWithDartUri(url, relativeTo);

  /// The `href` of `new URL(url, base)`.
  String resolveUrl(String url, String base) => Uri.parse(base).resolve(url).toString();

  /// Completes after [ms] milliseconds.
  Future<void> timeout(num ms) {
    final completer = Completer<void>();
    Timer(Duration(milliseconds: ms.isFinite && ms > 0 ? ms.round() : 0), completer.complete);
    return completer.future;
  }

  /// The SHA-1 of [bytes] (Angular's synchronous `sha1Binary`). Overridden
  /// in the browser to use `crypto.subtle` (native, off the Dart heap).
  Future<String> sha1Binary(Uint8List bytes) => Future.value(sha1_impl.sha1Binary(bytes));
}

/// WHATWG-style `new URL(url, relativeTo)` with `dart:core`'s [Uri]: the
/// origin of http(s)/ws(s)/ftp URLs (`scheme://host[:port]`, default ports
/// omitted, `null` for other schemes), the pathname (`/` for an empty path of
/// a special URL) and the search (`''` or `?query`).
///
/// Throws [FormatException] for unparsable URLs (like `new URL` throws a
/// `TypeError`).
ParsedUrl parseUrlWithDartUri(String url, [String? relativeTo]) {
  final base = relativeTo == null ? null : Uri.parse(relativeTo);
  final uri = base == null ? Uri.parse(url) : base.resolve(url);
  if (!uri.hasScheme) throw FormatException('Invalid URL', url);
  final scheme = uri.scheme.toLowerCase();
  final special = const {'http', 'https', 'ws', 'wss', 'ftp', 'file'}.contains(scheme);
  String origin;
  if (special && scheme != 'file') {
    final defaultPort = switch (scheme) { 'http' || 'ws' => 80, 'https' || 'wss' => 443, _ => 21 };
    final port = uri.hasPort && uri.port != defaultPort ? ':${uri.port}' : '';
    final host = uri.host.toLowerCase();
    origin = '$scheme://${host.contains(':') ? '[$host]' : host}$port';
  } else {
    origin = 'null';
  }
  var path = uri.path;
  if (special && path.isEmpty) path = '/';
  final search = uri.hasQuery && uri.query.isNotEmpty ? '?${uri.query}' : '';
  return (origin: origin, path: path, search: search);
}
