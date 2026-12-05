part of 'router_library.dart';

// Port of angular/packages/router/src/shared.ts, errors.ts and
// utils/type_guards.ts.

/// The primary routing outlet.
const String PRIMARY_OUTLET = 'primary';

/// Key of the resolved title in [ActivatedRouteSnapshot.data] (Angular's
/// `RouteTitleKey` symbol). Not a string, so it cannot collide with user keys.
const Object RouteTitleKey = _RouteTitleKey();

class _RouteTitleKey {
  const _RouteTitleKey();
  @override
  String toString() => 'Symbol(RouteTitle)';
}

/// A collection of matrix and query URL parameters (Angular's `Params`).
///
/// Values are usually `String` (or `List<String>` for repeated query
/// parameters), but query parameters passed to `navigate`/`createUrlTree`
/// may hold any value; it is stringified like JavaScript does when
/// serialized.
typedef Params = Map<String, Object?>;

/// Router error codes (Angular's `RuntimeErrorCode` of the router, NG04xxx).
abstract final class RouterErrorCode {
  static const int namedOutletRedirect = 4000;
  static const int missingRedirect = 4001;
  static const int noMatch = 4002;
  static const int rootSegmentMatrixParams = 4003;
  static const int misplacedOutletsCommand = 4004;
  static const int invalidDoubleDots = 4005;
  static const int twoSegmentsWithSameOutlet = 4006;
  static const int forRootCalledTwice = 4007;
  static const int nullishCommand = 4008;
  static const int emptyPathWithParams = 4009;
  static const int unparsableUrl = 4010;
  static const int unexpectedValueInUrl = 4011;
  static const int outletNotActivated = 4012;
  static const int outletAlreadyActivated = 4013;
  static const int invalidRouteConfig = 4014;
  static const int invalidRootUrlSegment = 4015;
  static const int infiniteRedirect = 4016;
  static const int invalidRouterLinkInputs = 4017;
  static const int errorParsingUrl = 4018;
  static const int protocolRelativeUrlNotAllowed = 4019;
  static const int cannotReadResourcesSynchronously = 4020;
}

/// A map that provides access to the required and optional parameters
/// specific to a route (Angular's `ParamMap`).
abstract interface class ParamMap {
  /// Reports whether the map contains a given parameter.
  bool has(String name);

  /// The value of the parameter, or the first value if it has several;
  /// null when the parameter does not exist.
  String? get(String name);

  /// All values of the parameter (empty when it does not exist).
  List<String> getAll(String name);

  /// Names of the parameters in the map.
  List<String> get keys;
}

class _ParamsAsMap implements ParamMap {
  _ParamsAsMap(this._params);

  final Params _params;

  @override
  bool has(String name) => _params.containsKey(name);

  @override
  String? get(String name) {
    if (!has(name)) return null;
    final v = _params[name];
    if (v is List) return v.isEmpty ? null : _paramString(v[0]);
    return _paramString(v);
  }

  @override
  List<String> getAll(String name) {
    if (!has(name)) return const [];
    final v = _params[name];
    if (v is List) return [for (final e in v) jsString(e)];
    return [jsString(v)];
  }

  @override
  List<String> get keys => _params.keys.toList();

  @override
  String toString() => 'ParamMap($_params)';
}

String? _paramString(Object? v) => v == null ? null : jsString(v);

/// Converts a [Params] instance to a [ParamMap].
ParamMap convertToParamMap(Params params) => _ParamsAsMap(params);

/// Stringifies [v] like JavaScript's `String(v)` (numbers without a trailing
/// `.0`, arrays joined with commas, null as `null`).
String jsString(Object? v) {
  if (v is String) return v;
  if (v == null) return 'null';
  if (v is double) {
    if (v.isNaN) return 'NaN';
    if (v.isInfinite) return v > 0 ? 'Infinity' : '-Infinity';
    if (v == v.truncateToDouble() && v.abs() < 1e21) return v.toInt().toString();
    return v.toString();
  }
  if (v is List) return v.map((e) => e == null ? '' : jsString(e)).join(',');
  if (v is Map) return '[object Object]';
  return v.toString();
}

bool _matchParts(List<String> routeParts, List<UrlSegment> urlSegments, Map<String, UrlSegment> posParams) {
  for (var i = 0; i < routeParts.length; i++) {
    final part = routeParts[i];
    final segment = urlSegments[i];
    final isParameter = part.startsWith(':');
    if (isParameter) {
      posParams[part.substring(1)] = segment;
    } else if (part != segment.path) {
      return false;
    }
  }
  return true;
}

/// Matches the route configuration (`route`) against the actual URL
/// (`segments`). Angular's `defaultUrlMatcher`.
UrlMatchResult? defaultUrlMatcher(List<UrlSegment> segments, UrlSegmentGroup segmentGroup, Route route) {
  final parts = route.path!.split('/');
  final wildcardIndex = parts.indexOf('**');
  if (wildcardIndex == -1) {
    // No wildcard, use original logic.
    if (parts.length > segments.length) {
      // The actual URL is shorter than the config, no match.
      return null;
    }
    if (route.pathMatch == PathMatch.full && (segmentGroup.hasChildren() || parts.length < segments.length)) {
      // The config is longer than the actual URL but we are looking for a
      // full match, return null.
      return null;
    }
    final posParams = <String, UrlSegment>{};
    final consumed = segments.sublist(0, parts.length);
    if (!_matchParts(parts, consumed, posParams)) return null;
    return UrlMatchResult(consumed: consumed, posParams: posParams);
  }
  // Path has a wildcard.
  if (wildcardIndex != parts.lastIndexOf('**')) {
    // We do not support more than one wildcard segment in the path.
    return null;
  }
  final pre = parts.sublist(0, wildcardIndex);
  final post = parts.sublist(wildcardIndex + 1);
  if (pre.length + post.length > segments.length) {
    // The actual URL is shorter than the config, no match.
    return null;
  }
  if (route.pathMatch == PathMatch.full && segmentGroup.hasChildren() && route.path != '**') {
    return null;
  }
  final posParams = <String, UrlSegment>{};
  // Match the segments before the wildcard.
  if (!_matchParts(pre, segments.sublist(0, pre.length), posParams)) return null;
  // Match the segments after the wildcard.
  if (!_matchParts(post, segments.sublist(segments.length - post.length), posParams)) return null;
  // TODO(router): Angular plans to put the wildcard segments into a `_splat`
  // param (needs a breaking change of UrlMatchResult upstream).
  return UrlMatchResult(consumed: segments, posParams: posParams);
}

/// The error emitted when a guard or resolver `Stream` completes without
/// emitting a value (RxJS `EmptyError`).
class EmptyError extends Error {
  EmptyError([this.message = 'no elements in sequence']);
  final String message;
  @override
  String toString() => 'EmptyError: $message';
}

bool isEmptyError(Object? e) => e is EmptyError;
