// Port of angular/packages/service-worker/worker/testing/utils.ts.
import '../adapter.dart';
import '../api.dart';

/// A normalized representation of [url] relative to [relativeTo]: resolved
/// against it and, if on the same origin, stripped of the origin (keeping
/// the path and search parts). Otherwise the full URL.
NormalizedUrl normalizeUrl(String url, String relativeTo) {
  final parsed = parseUrl(url, relativeTo);
  final relativeToOrigin = parseUrl(relativeTo).origin;
  return NormalizedUrl.unsafe(parsed.origin == relativeToOrigin ? '${parsed.path}${parsed.search}' : url);
}

/// Parses a URL into its `origin`, `path` and `search` parts.
ParsedUrl parseUrl(String url, [String? relativeTo]) => parseUrlWithDartUri(url, relativeTo);
