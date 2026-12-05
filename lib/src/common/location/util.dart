// Port of angular/packages/common/src/location/util.ts.

/// Joins two parts of a URL with a slash if needed.
String joinWithSlash(String start, String end) {
  // If `start` is an empty string, return `end` as the result.
  if (start.isEmpty) return end;
  // If `end` is an empty string, return `start` as the result.
  if (end.isEmpty) return start;
  // If `start` ends with a slash, remove the leading slash from `end`.
  if (start.endsWith('/')) {
    return end.startsWith('/') ? start + end.substring(1) : start + end;
  }
  // If `start` doesn't end with a slash, add one if `end` doesn't start with a slash.
  return end.startsWith('/') ? start + end : '$start/$end';
}

/// Removes a trailing slash from the path part of [url] (before `?` / `#`).
String stripTrailingSlash(String url) {
  // Find the index of the first occurrence of `#`, `?`, or the end of the string.
  var pathEndIdx = url.length;
  for (var i = 0; i < url.length; i++) {
    final c = url.codeUnitAt(i);
    if (c == 0x23 /* # */ || c == 0x3F /* ? */) {
      pathEndIdx = i;
      break;
    }
  }
  // Check if the character before `pathEndIdx` is a trailing slash.
  return pathEndIdx > 0 && url.codeUnitAt(pathEndIdx - 1) == 0x2F /* / */
      ? url.substring(0, pathEndIdx - 1) + url.substring(pathEndIdx)
      : url;
}

/// Normalizes URL query parameters by prepending with `?` if needed.
String normalizeQueryParams(String params) =>
    params.isNotEmpty && params[0] != '?' ? '?$params' : params;
