// Port of the URL helpers of @angular/ssr
// (angular-cli/packages/angular/ssr/src/utils/url.ts, 22.3.0) that the
// extraction of routes uses.
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// The query placeholders (`?a=:b`) of `buildUrlWithParams` are parsed and
// serialized with the router's `DefaultUrlSerializer`, as in Angular.

import 'dart:convert' show utf8;

import '../router/router_library.dart' show DefaultUrlSerializer, UrlTree;

/// A segment of a route path.
sealed class PathSegment {
  const PathSegment();
}

class StaticSegment extends PathSegment {
  const StaticSegment(this.value);
  final String value;

  @override
  bool operator ==(Object other) => other is StaticSegment && other.value == value;

  @override
  int get hashCode => Object.hash(StaticSegment, value);

  @override
  String toString() => 'StaticSegment($value)';
}

class ParamSegment extends PathSegment {
  const ParamSegment(this.name);
  final String name;

  @override
  bool operator ==(Object other) => other is ParamSegment && other.name == name;

  @override
  int get hashCode => Object.hash(ParamSegment, name);

  @override
  String toString() => 'ParamSegment($name)';
}

/// `*`, or `*<index>` (the segment of that index of the requested path).
class WildcardSegment extends PathSegment {
  const WildcardSegment([this.index]);
  final int? index;

  @override
  bool operator ==(Object other) => other is WildcardSegment && other.index == index;

  @override
  int get hashCode => Object.hash(WildcardSegment, index);

  @override
  String toString() => 'WildcardSegment($index)';
}

const PathSegment wildcardSegment = WildcardSegment();

/// JavaScript's `decodeURIComponent`: the percent-encoded UTF-8 sequences of
/// [s] decoded, other characters as they are (non-ASCII ones too, which
/// `Uri.decodeComponent` rejects). Throws a [FormatException] for a malformed
/// sequence, as JavaScript throws a `URIError`.
String decodeUriComponent(String s) {
  if (!s.contains('%')) return s;
  final out = StringBuffer();
  var i = 0;
  while (i < s.length) {
    if (s.codeUnitAt(i) != 0x25 /* % */) {
      out.writeCharCode(s.codeUnitAt(i++));
      continue;
    }
    final bytes = <int>[];
    while (i < s.length && s.codeUnitAt(i) == 0x25) {
      if (i + 2 >= s.length) throw FormatException('URI malformed', s, i);
      final byte = int.tryParse(s.substring(i + 1, i + 3), radix: 16);
      if (byte == null || !RegExp('^[0-9A-Fa-f]{2}\$').hasMatch(s.substring(i + 1, i + 3))) {
        throw FormatException('URI malformed', s, i);
      }
      bytes.add(byte);
      i += 3;
    }
    out.write(utf8.decode(bytes));
  }
  return out.toString();
}

String stripTrailingSlash(String url) => url.length > 1 && url.endsWith('/') ? url.substring(0, url.length - 1) : url;

String stripLeadingSlash(String url) => url.length > 1 && url.startsWith('/') ? url.substring(1) : url;

String addLeadingSlash(String url) => url.startsWith('/') ? url : '/$url';

String addTrailingSlash(String url) => url.endsWith('/') ? url : '$url/';

/// Joins [parts] with single slashes, with a leading slash; the query and
/// fragment of the last part are kept.
String joinUrlParts(List<String> parts) {
  final normalized = <String>[];
  var suffix = '';
  var lastIndex = parts.length - 1;
  while (lastIndex >= 0 && parts[lastIndex].isEmpty) {
    lastIndex--;
  }
  for (var i = 0; i <= lastIndex; i++) {
    final part = parts[i];
    if (part.isEmpty) continue;
    var start = 0;
    var end = part.length;
    if (i == lastIndex) {
      final queryIndex = part.indexOf('?');
      final hashIndex = part.indexOf('#');
      final suffixIndex = queryIndex == -1
          ? hashIndex
          : hashIndex == -1
              ? queryIndex
              : (queryIndex < hashIndex ? queryIndex : hashIndex);
      if (suffixIndex != -1) {
        suffix = part.substring(suffixIndex);
        end = suffixIndex;
      }
    }
    while (start < end && part[start] == '/') {
      start++;
    }
    while (end > start && part[end - 1] == '/') {
      end--;
    }
    if (start < end) normalized.add(part.substring(start, end));
  }
  return addLeadingSlash(normalized.join('/')) + suffix;
}

final RegExp _positionalWildcard = RegExp(r'^\*\d+$');

PathSegment _parsePathSegment(String segment) {
  if (segment.startsWith('*')) {
    if (segment.length == 1) return wildcardSegment;
    if (_positionalWildcard.hasMatch(segment)) return WildcardSegment(int.parse(segment.substring(1)));
  } else if (segment.startsWith(':') && segment.length > 1) {
    return ParamSegment(segment.substring(1));
  }
  return StaticSegment(segment);
}

/// The segments of [path] (empty ones are skipped).
List<PathSegment> parsePathSegments(String path) => [
      for (final s in path.split('/'))
        if (s.isNotEmpty) _parsePathSegment(s),
    ];

String _serializePathSegment(PathSegment segment) => switch (segment) {
      StaticSegment(:final value) => value,
      ParamSegment(:final name) => ':$name',
      WildcardSegment(:final index) => index == null ? '*' : '*$index',
    };

String serializePathSegments(List<PathSegment> segments) {
  final out = StringBuffer();
  for (final s in segments) {
    final value = _serializePathSegment(s);
    if (value.isNotEmpty) out.write('/$value');
  }
  return out.isEmpty ? '/' : out.toString();
}

/// A query parameter of a redirect target: a literal value (a String, or
/// the List of a repeated parameter) or a placeholder (`?q=:term` is the
/// parameter `q` of the request parameter `term`).
sealed class QueryParam {
  const QueryParam(this.name);
  final String name;
}

class StaticQueryParam extends QueryParam {
  const StaticQueryParam(super.name, this.value);

  /// A String, or the List of a repeated parameter.
  final Object value;

  @override
  bool operator ==(Object other) =>
      other is StaticQueryParam &&
      other.name == name &&
      (value is List<Object?> && other.value is List<Object?>
          ? _listEquals(value as List<Object?>, other.value as List<Object?>)
          : other.value == value);

  @override
  int get hashCode => Object.hash(StaticQueryParam, name, value is List<Object?> ? Object.hashAll(value as List<Object?>) : value);

  @override
  String toString() => 'StaticQueryParam($name, $value)';
}

class ParamQueryParam extends QueryParam {
  const ParamQueryParam(super.name, this.param);
  final String param;

  @override
  bool operator ==(Object other) => other is ParamQueryParam && other.name == name && other.param == param;

  @override
  int get hashCode => Object.hash(ParamQueryParam, name, param);

  @override
  String toString() => 'ParamQueryParam($name, $param)';
}

bool _listEquals(List<Object?> a, List<Object?> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// A URL or a route template (a `redirectTo`), parsed.
class ParsedUrl {
  const ParsedUrl({
    required this.isAbsolute,
    required this.segments,
    required this.queryParams,
    required this.fragment,
    required this.rawSuffix,
    required this.hasDynamicSegments,
    required this.hasDynamicQueryParams,
  });

  final bool isAbsolute;
  final List<PathSegment> segments;

  /// The query parameters, read only when one may be a placeholder (`=:`).
  final List<QueryParam> queryParams;
  final String? fragment;

  /// The query and fragment, as written.
  final String rawSuffix;
  final bool hasDynamicSegments;
  final bool hasDynamicQueryParams;
}

/// Parses [url] (port of `parseUrl`). The query is read with the router's
/// serializer only when a placeholder may be present (`?…=:`).
ParsedUrl parseUrl(String url) {
  final queryIndex = url.indexOf('?');
  final hashIndex = url.indexOf('#');
  final suffixIndex = queryIndex == -1
      ? hashIndex
      : hashIndex == -1
          ? queryIndex
          : (queryIndex < hashIndex ? queryIndex : hashIndex);
  final path = suffixIndex == -1 ? url : url.substring(0, suffixIndex);
  final rawSuffix = suffixIndex == -1 ? '' : url.substring(suffixIndex);
  final segments = parsePathSegments(path);
  final hasDynamicSegments = segments.any((s) => s is! StaticSegment);
  if (rawSuffix.startsWith('?') && rawSuffix.contains('=:')) {
    final tree = _urlSerializer.parse(rawSuffix);
    final queryParams = <QueryParam>[];
    var hasDynamicQueryParams = false;
    tree.queryParams.forEach((name, value) {
      if (value is String && value.startsWith(':')) {
        queryParams.add(ParamQueryParam(name, value.substring(1)));
        hasDynamicQueryParams = true;
      } else {
        queryParams.add(StaticQueryParam(name, value!));
      }
    });
    return ParsedUrl(
      isAbsolute: path.startsWith('/'),
      segments: segments,
      queryParams: queryParams,
      fragment: tree.fragment,
      rawSuffix: rawSuffix,
      hasDynamicSegments: hasDynamicSegments,
      hasDynamicQueryParams: hasDynamicQueryParams,
    );
  }
  return ParsedUrl(
    isAbsolute: path.startsWith('/'),
    segments: segments,
    queryParams: const [],
    fragment: hashIndex == -1 ? null : decodeUriComponent(url.substring(hashIndex + 1)),
    rawSuffix: rawSuffix,
    hasDynamicSegments: hasDynamicSegments,
    hasDynamicQueryParams: false,
  );
}

/// [url] without its final `/index.html`.
Uri stripIndexHtmlFromUrl(Uri url) {
  if (!url.path.endsWith('/index.html')) return url;
  final path = url.path.substring(0, url.path.length - '/index.html'.length);
  // A URL with a host has at least the path `/` (as in WHATWG URLs).
  return url.replace(path: path.isEmpty && url.hasAuthority ? '/' : path);
}

final RegExp _matrixParams = RegExp(r';[^/]+');

/// [pathname] without its matrix parameters (`/a;p=1/b` is `/a/b`).
String stripMatrixParams(String pathname) => pathname.contains(';') ? pathname.replaceAll(_matrixParams, '') : pathname;

List<String> _extractPathSegments(String path) => [for (final s in path.split('/')) if (s.isNotEmpty) s];

const DefaultUrlSerializer _urlSerializer = DefaultUrlSerializer();

/// The target [toUrl] of a redirect of the route tree (`*` and `*<index>`
/// segments, `?name=:param` query parameters) with the segments of
/// [fromPath] and the query parameters of [fromSearch] (port of
/// `buildUrlWithParams`).
String buildUrlWithParams(String toUrl, String fromPath, [String? fromSearch]) {
  if (!toUrl.startsWith('/')) {
    throw ArgumentError("Invalid toUrl: The string must start with a '/'. Received: '$toUrl'");
  }
  if (!fromPath.startsWith('/')) {
    throw ArgumentError("Invalid fromPath: The string must start with a '/'. Received: '$fromPath'");
  }
  if (!toUrl.contains('/*') && (fromSearch == null || !toUrl.contains('=:'))) return toUrl;
  final parsed = parseUrl(toUrl);
  if (!parsed.hasDynamicSegments && (fromSearch == null || !parsed.hasDynamicQueryParams)) return toUrl;
  String resolvedPath;
  if (parsed.hasDynamicSegments) {
    final fromSegments = _extractPathSegments(fromPath);
    final built = StringBuffer();
    for (var i = 0; i < parsed.segments.length; i++) {
      final segment = parsed.segments[i];
      final index = segment is WildcardSegment ? (segment.index ?? i) : null;
      final value = index != null && index < fromSegments.length ? fromSegments[index] : _serializePathSegment(segment);
      if (value.isNotEmpty) built.write('/$value');
    }
    resolvedPath = built.isEmpty ? '/' : built.toString();
  } else {
    resolvedPath = serializePathSegments(parsed.segments);
  }
  var suffix = parsed.rawSuffix;
  if (fromSearch != null && parsed.hasDynamicQueryParams) {
    final actual = fromSearch.isEmpty ? const <String, Object?>{} : _urlSerializer.parse(fromSearch).queryParams;
    final resolved = <String, Object?>{
      for (final p in parsed.queryParams)
        p.name: switch (p) {
          // JavaScript writes the missing ones as `undefined`.
          ParamQueryParam(:final param) => actual[param] ?? 'undefined',
          StaticQueryParam(:final value) => value,
        },
    };
    // The tree has an empty root: it serializes as `/?…#…`.
    suffix = _urlSerializer.serialize(UrlTree(null, resolved, parsed.fragment)).substring(1);
  }
  return resolvedPath + suffix;
}
