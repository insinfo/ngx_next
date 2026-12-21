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
// TODO(ssr): the query parameters of `parseUrl` (`?a=:b`) and
// `buildUrlWithParams`, which only the server engine (`outputMode: "server"`)
// uses.

import 'dart:convert' show utf8;

/// A segment of a route path.
sealed class PathSegment {
  const PathSegment();
}

class StaticSegment extends PathSegment {
  const StaticSegment(this.value);
  final String value;
}

class ParamSegment extends PathSegment {
  const ParamSegment(this.name);
  final String name;
}

/// `*`, or `*<index>` (the segment of that index of the requested path).
class WildcardSegment extends PathSegment {
  const WildcardSegment([this.index]);
  final int? index;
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

/// A URL of the router configuration (`redirectTo`), parsed.
class ParsedUrl {
  const ParsedUrl({required this.isAbsolute, required this.segments, required this.rawSuffix, required this.hasDynamicSegments});

  final bool isAbsolute;
  final List<PathSegment> segments;

  /// The query and fragment, as written.
  final String rawSuffix;
  final bool hasDynamicSegments;
}

ParsedUrl parseUrl(String url) {
  final queryIndex = url.indexOf('?');
  final hashIndex = url.indexOf('#');
  final suffixIndex = queryIndex == -1
      ? hashIndex
      : hashIndex == -1
          ? queryIndex
          : (queryIndex < hashIndex ? queryIndex : hashIndex);
  final path = suffixIndex == -1 ? url : url.substring(0, suffixIndex);
  final segments = parsePathSegments(path);
  return ParsedUrl(
    isAbsolute: path.startsWith('/'),
    segments: segments,
    rawSuffix: suffixIndex == -1 ? '' : url.substring(suffixIndex),
    hasDynamicSegments: segments.any((s) => s is! StaticSegment),
  );
}
