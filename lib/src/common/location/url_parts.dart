// Minimal WHATWG-like URL splitting shared by the server and mock platform
// locations. It keeps the path/query/hash exactly as written (no percent
// re-encoding), resolves relative references and removes dot segments, as the
// browser's `URL` does for http(s) URLs.

/// The parts of a parsed http(s) URL.
class UrlParts {
  const UrlParts(this.protocol, this.hostname, this.port, this.pathname, this.search, this.hash);

  /// e.g. `http:` (empty when unknown).
  final String protocol;
  final String hostname;
  final String port;

  /// Always starts with `/`.
  final String pathname;

  /// `?query` or ''.
  final String search;

  /// `#fragment` or ''.
  final String hash;

  String get origin => hostname.isEmpty ? '' : '$protocol//$hostname${port.isEmpty ? '' : ':$port'}';

  String get href => '$origin$pathname$search$hash';

  /// Path, query and fragment.
  String get url => '$pathname$search$hash';
}

final RegExp _schemeRe = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.\-]*):');

/// Parses [input] relative to [base] (which must be absolute, or null for an
/// origin-less base `/`).
UrlParts parseUrlParts(String input, {UrlParts? base}) {
  // Like the URL parser, strip leading/trailing C0 controls and spaces and
  // remove tabs and newlines.
  var s = input.trim().replaceAll(RegExp(r'[\t\n\r]'), '');
  final scheme = _schemeRe.firstMatch(s);
  String protocol = base?.protocol ?? '';
  String hostname = base?.hostname ?? '';
  String port = base?.port ?? '';
  String rest;
  if (scheme != null && (s.startsWith('//', scheme.end) || s.startsWith(r'\\', scheme.end))) {
    protocol = '${scheme.group(1)!.toLowerCase()}:';
    rest = s.substring(scheme.end);
  } else if (scheme != null && !_isWindowsDriveLike(s)) {
    // `http:path` (no authority): resolved against the base like a relative
    // reference.
    protocol = '${scheme.group(1)!.toLowerCase()}:';
    rest = s.substring(scheme.end);
  } else {
    rest = s;
  }
  rest = rest.replaceAll(r'\', '/');
  String pathAndMore;
  if (rest.startsWith('//')) {
    final authEnd = _indexOfAny(rest, const ['/', '?', '#'], 2);
    final authority = rest.substring(2, authEnd < 0 ? rest.length : authEnd);
    final at = authority.lastIndexOf('@');
    final hostPort = at >= 0 ? authority.substring(at + 1) : authority;
    final colon = hostPort.lastIndexOf(':');
    if (colon >= 0 && !hostPort.endsWith(']')) {
      hostname = hostPort.substring(0, colon).toLowerCase();
      port = hostPort.substring(colon + 1);
      if ((protocol == 'http:' && port == '80') || (protocol == 'https:' && port == '443')) port = '';
    } else {
      hostname = hostPort.toLowerCase();
      port = '';
    }
    pathAndMore = authEnd < 0 ? '/' : rest.substring(authEnd);
    if (!pathAndMore.startsWith('/')) pathAndMore = '/$pathAndMore';
  } else {
    pathAndMore = rest;
  }
  var hash = '';
  final hashIdx = pathAndMore.indexOf('#');
  if (hashIdx >= 0) {
    hash = pathAndMore.substring(hashIdx);
    pathAndMore = pathAndMore.substring(0, hashIdx);
  }
  var search = '';
  final queryIdx = pathAndMore.indexOf('?');
  if (queryIdx >= 0) {
    search = pathAndMore.substring(queryIdx);
    pathAndMore = pathAndMore.substring(0, queryIdx);
  }
  if (search == '?') search = '';
  if (hash == '#') hash = '';
  String pathname;
  if (pathAndMore.isEmpty) {
    pathname = base?.pathname ?? '/';
    if (queryIdx < 0) search = base?.search ?? '';
  } else if (pathAndMore.startsWith('/')) {
    pathname = removeDotSegments(pathAndMore);
  } else {
    final basePath = base?.pathname ?? '/';
    final dir = basePath.substring(0, basePath.lastIndexOf('/') + 1);
    pathname = removeDotSegments(dir + pathAndMore);
  }
  return UrlParts(protocol, hostname, port, pathname, search, hash);
}

bool _isWindowsDriveLike(String s) => false;

int _indexOfAny(String s, List<String> chars, int start) {
  var best = -1;
  for (final c in chars) {
    final i = s.indexOf(c, start);
    if (i >= 0 && (best < 0 || i < best)) best = i;
  }
  return best;
}

bool _isSingleDot(String s) => s == '.' || s.toLowerCase() == '%2e';

bool _isDoubleDot(String s) {
  final l = s.toLowerCase();
  return l == '..' || l == '.%2e' || l == '%2e.' || l == '%2e%2e';
}

/// Removes `.` and `..` segments from an absolute [path] (WHATWG path state).
String removeDotSegments(String path) {
  if (!path.contains('.') && !path.contains('%2')) return path;
  final input = path.split('/');
  final out = <String>[];
  // input[0] is '' (absolute path).
  for (var i = 1; i < input.length; i++) {
    final seg = input[i];
    final isLast = i == input.length - 1;
    if (_isDoubleDot(seg)) {
      if (out.isNotEmpty) out.removeLast();
      if (isLast) out.add('');
    } else if (_isSingleDot(seg)) {
      if (isLast) out.add('');
    } else {
      out.add(seg);
    }
  }
  return '/${out.join('/')}';
}
