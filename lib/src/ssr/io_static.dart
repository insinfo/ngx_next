// The static files of a `dart:io` server: a port of the `serve-static`
// middleware of Express (serve-static 2.2.0 with send 1.2.0), which the
// server of an Angular application (`server.ts`) uses for the browser output:
// `express.static(browserDistFolder, {maxAge: '1y', index: false, redirect: false})`.
//
// (The MIT License)
// Copyright (c) 2012 TJ Holowaychuk
// Copyright (c) 2014-2022 Douglas Christopher Wilson
//
// Not ported: `setHeaders` (the caller sets them before), several ranges in
// one request (send answers them with the whole file, as here), `extensions`
// and `dotfiles: "allow"` / `"deny"` (only `ignore`, the default).
import 'dart:io';

import '../cli/serve/mime.dart' show contentTypeFor;
import 'url.dart' show decodeUriComponent;

/// Serves the files of [root] (Express's `express.static`): [handle] answers
/// the requests for its files, and leaves the others to the server.
class StaticFiles {
  StaticFiles(String root,
      {this.maxAge = Duration.zero,
      this.immutable = false,
      this.index = 'index.html',
      this.redirect = true,
      this.etag = true,
      this.lastModified = true,
      this.acceptRanges = true,
      this.cacheControl = true,
      this.fallthrough = true})
      : root = Directory(root).absolute.path;

  /// The directory of the files, absolute.
  final String root;

  /// The `max-age` of `Cache-Control`.
  final Duration maxAge;

  /// `immutable` in `Cache-Control`.
  final bool immutable;

  /// The file of a directory; null: none.
  final String? index;

  /// Whether a directory without its final `/` is redirected to it.
  final bool redirect;
  final bool etag;
  final bool lastModified;
  final bool acceptRanges;
  final bool cacheControl;

  /// Whether the requests that are not for a file (other methods, missing
  /// files, invalid paths) are left to the server; else they are answered
  /// with an error.
  final bool fallthrough;

  /// Answers [request] when it is for a file of [root]: true. False: the
  /// server answers it.
  Future<bool> handle(HttpRequest request) async {
    final response = request.response;
    if (request.method != 'GET' && request.method != 'HEAD') {
      if (fallthrough) return false;
      response
        ..statusCode = HttpStatus.methodNotAllowed
        ..headers.set(HttpHeaders.allowHeader, 'GET, HEAD')
        ..headers.contentLength = 0;
      await response.close();
      return true;
    }
    final pathname = request.uri.path;
    String path;
    try {
      path = decodeUriComponent(pathname);
    } on FormatException {
      return _error(response, HttpStatus.badRequest);
    }
    if (path.contains('\u0000')) return _error(response, HttpStatus.badRequest);
    final segments = path.split(RegExp(r'[\\/]'));
    // `..` (a malicious path).
    if (segments.contains('..')) return _error(response, HttpStatus.forbidden);
    // Dot files are ignored.
    if (segments.any((s) => s.length > 1 && s.startsWith('.'))) return _error(response, HttpStatus.notFound);
    final relative = [for (final s in segments) if (s.isNotEmpty && s != '.') s];
    var file = relative.isEmpty ? root : '$root${Platform.pathSeparator}${relative.join(Platform.pathSeparator)}';
    var type = FileSystemEntity.typeSync(file);
    if (type == FileSystemEntityType.directory) {
      if (!pathname.endsWith('/')) {
        if (!redirect) return _error(response, HttpStatus.notFound);
        final location = '${request.uri.path}/${request.uri.hasQuery ? '?${request.uri.query}' : ''}';
        response
          ..statusCode = HttpStatus.movedPermanently
          ..headers.set(HttpHeaders.contentTypeHeader, 'text/html; charset=UTF-8')
          ..headers.set(HttpHeaders.locationHeader, location)
          ..headers.set('content-security-policy', "default-src 'none'")
          ..headers.set('x-content-type-options', 'nosniff')
          ..write(_redirectPage(location));
        await response.close();
        return true;
      }
      final index = this.index;
      if (index == null) return _error(response, HttpStatus.notFound);
      file = '$file${Platform.pathSeparator}$index';
      type = FileSystemEntity.typeSync(file);
    }
    if (type != FileSystemEntityType.file) return _error(response, HttpStatus.notFound);
    final stat = File(file).statSync();
    return _send(request, file, stat);
  }

  Future<bool> _send(HttpRequest request, String file, FileStat stat) async {
    final response = request.response;
    final headers = response.headers;
    final size = stat.size;
    final modified = stat.modified.toUtc();
    final etagValue = 'W/"${size.toRadixString(16)}-${modified.millisecondsSinceEpoch.toRadixString(16)}"';
    if (acceptRanges) headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    if (cacheControl) {
      headers.set(HttpHeaders.cacheControlHeader,
          'public, max-age=${maxAge.inSeconds}${immutable ? ', immutable' : ''}');
    }
    if (lastModified) headers.set(HttpHeaders.lastModifiedHeader, HttpDate.format(modified));
    if (etag) headers.set(HttpHeaders.etagHeader, etagValue);
    headers.set(HttpHeaders.contentTypeHeader, contentTypeFor(file));

    // Conditional requests.
    final requestHeaders = request.headers;
    if (_isPreconditionFailure(requestHeaders, etagValue, modified)) {
      return _status(response, HttpStatus.preconditionFailed);
    }
    if (_isFresh(requestHeaders, etagValue, modified)) {
      headers
        ..removeAll(HttpHeaders.contentTypeHeader)
        ..removeAll(HttpHeaders.contentLengthHeader);
      response.statusCode = HttpStatus.notModified;
      await response.close();
      return true;
    }

    // A range.
    var start = 0;
    var end = size - 1;
    final range = requestHeaders.value(HttpHeaders.rangeHeader);
    if (acceptRanges && range != null && range.startsWith('bytes=')) {
      if (_isRangeFresh(requestHeaders, etagValue, modified)) {
        final ranges = _parseRange(size, range.substring('bytes='.length));
        if (ranges == null) {
          // Unsatisfiable.
          headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
          return _status(response, HttpStatus.requestedRangeNotSatisfiable);
        }
        // Several ranges: the whole file.
        if (ranges.length == 1) {
          (start, end) = ranges.first;
          response.statusCode = HttpStatus.partialContent;
          headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$size');
        }
      }
    }
    headers.contentLength = size == 0 ? 0 : end - start + 1;
    if (request.method == 'HEAD' || size == 0) {
      await response.close();
      return true;
    }
    try {
      await response.addStream(File(file).openRead(start, end + 1));
    } on Object {
      // The client went away, or the file is gone.
    }
    try {
      await response.close();
    } on Object {
      // The connection is closed.
    }
    return true;
  }

  Future<bool> _error(HttpResponse response, int status) async {
    if (fallthrough) return false;
    return _status(response, status);
  }

  Future<bool> _status(HttpResponse response, int status) async {
    final message = switch (status) {
      HttpStatus.badRequest => 'Bad Request',
      HttpStatus.forbidden => 'Forbidden',
      HttpStatus.notFound => 'Not Found',
      HttpStatus.preconditionFailed => 'Precondition Failed',
      HttpStatus.requestedRangeNotSatisfiable => 'Range Not Satisfiable',
      HttpStatus.methodNotAllowed => 'Method Not Allowed',
      _ => '$status',
    };
    response
      ..statusCode = status
      ..headers.set(HttpHeaders.contentTypeHeader, 'text/html; charset=utf-8')
      ..headers.removeAll(HttpHeaders.etagHeader)
      ..headers.removeAll(HttpHeaders.lastModifiedHeader)
      ..headers.removeAll(HttpHeaders.cacheControlHeader)
      ..write('<!DOCTYPE html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n<title>Error</title>\n</head>\n'
          '<body>\n<pre>$message</pre>\n</body>\n</html>\n');
    await response.close();
    return true;
  }
}

String _redirectPage(String location) {
  final escaped = location.replaceAllMapped(RegExp('[&<>"\']'),
      (m) => const {'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'}[m[0]]!);
  return '<!DOCTYPE html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n<title>Redirecting</title>\n</head>\n'
      '<body>\n<pre>Redirecting to $escaped</pre>\n</body>\n</html>\n';
}

/// The entity tags of an `If-Match` / `If-None-Match` header.
List<String> _tags(String header) => [for (final t in header.split(',')) if (t.trim().isNotEmpty) t.trim()];

String _strong(String tag) => tag.startsWith('W/') ? tag.substring(2) : tag;

DateTime? _date(String? value) {
  if (value == null) return null;
  try {
    return HttpDate.parse(value);
  } on Object {
    return null;
  }
}

/// `If-Match` / `If-Unmodified-Since` (send's `isPreconditionFailure`).
bool _isPreconditionFailure(HttpHeaders headers, String etag, DateTime modified) {
  final match = headers.value(HttpHeaders.ifMatchHeader);
  if (match != null) {
    return match.trim() != '*' && !_tags(match).any((t) => t == etag || t == _strong(etag) || 'W/$t' == etag);
  }
  final unmodifiedSince = _date(headers.value(HttpHeaders.ifUnmodifiedSinceHeader));
  // HTTP dates have no milliseconds.
  return unmodifiedSince != null && modified.millisecondsSinceEpoch ~/ 1000 > unmodifiedSince.millisecondsSinceEpoch ~/ 1000;
}

/// Whether the client has the file (the `fresh` package).
bool _isFresh(HttpHeaders headers, String etag, DateTime modified) {
  final noneMatch = headers.value(HttpHeaders.ifNoneMatchHeader);
  final modifiedSince = headers.value(HttpHeaders.ifModifiedSinceHeader);
  if (noneMatch == null && modifiedSince == null) return false;
  final cacheControl = headers.value(HttpHeaders.cacheControlHeader);
  if (cacheControl != null && RegExp(r'(?:^|,)\s*no-cache\s*(?:,|$)').hasMatch(cacheControl)) return false;
  if (noneMatch != null && noneMatch != '*') {
    if (!_tags(noneMatch).any((t) => t == etag || t == _strong(etag) || 'W/$t' == etag)) return false;
  }
  if (modifiedSince != null) {
    final date = _date(modifiedSince);
    if (date == null || modified.millisecondsSinceEpoch ~/ 1000 > date.millisecondsSinceEpoch ~/ 1000) return false;
  }
  return true;
}

/// `If-Range` (send's `isRangeFresh`).
bool _isRangeFresh(HttpHeaders headers, String etag, DateTime modified) {
  final ifRange = headers.value(HttpHeaders.ifRangeHeader);
  if (ifRange == null) return true;
  if (ifRange.contains('"')) return ifRange.contains(etag);
  final date = _date(ifRange);
  return date != null && modified.millisecondsSinceEpoch ~/ 1000 <= date.millisecondsSinceEpoch ~/ 1000;
}

/// The ranges of `Range: bytes=<spec>` in a file of [size] bytes (the
/// `range-parser` package, with ranges combined); null when none is
/// satisfiable or the header is malformed.
List<(int, int)>? _parseRange(int size, String spec) {
  final ranges = <(int, int)>[];
  for (final part in spec.split(',')) {
    final dash = part.indexOf('-');
    if (dash == -1) return null;
    final startText = part.substring(0, dash).trim();
    final endText = part.substring(dash + 1).trim();
    var start = int.tryParse(startText);
    var end = int.tryParse(endText);
    if (startText.isEmpty) {
      // The last <end> bytes.
      if (end == null) return null;
      start = size - end;
      end = size - 1;
    } else if (endText.isEmpty) {
      end = size - 1;
    }
    if (start == null || end == null) return null;
    if (end > size - 1) end = size - 1;
    if (start < 0) start = 0;
    if (start > end) continue;
    ranges.add((start, end));
  }
  if (ranges.isEmpty) return null;
  ranges.sort((a, b) => a.$1.compareTo(b.$1));
  final combined = <(int, int)>[ranges.first];
  for (final r in ranges.skip(1)) {
    final last = combined.last;
    if (r.$1 > last.$2 + 1) {
      combined.add(r);
    } else if (r.$2 > last.$2) {
      combined[combined.length - 1] = (last.$1, r.$2);
    }
  }
  return combined;
}
