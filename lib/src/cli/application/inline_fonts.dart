// Port of the Angular CLI's `InlineFontsProcessor`
// (angular-cli/packages/angular/build/src/utils/index-file/inline-fonts.ts,
// @angular/build 22.3.0): the stylesheets of Google Fonts and Adobe Fonts
// (Typekit) that `index.html` links are downloaded and inlined, with a
// `preconnect` to their font servers.
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// The stylesheets are cached in `.dart_tool/ngx/cache/angular-build-fonts`
// (the CLI's `angular-build-fonts` in its cache directory), each file the
// SHA-256 of its contents followed by them. The request goes through the
// proxy of `HTTPS_PROXY` (`https_proxy`), as the CLI's.
import 'dart:convert';
import 'dart:io';

import '../../common/http/sha256.dart' show sha256Bytes;
import '../../third_party/path/path.dart' as p;
import 'html_rewriting_stream.dart';

/// Fetches the text at [url]; throws a [StateError] with the CLI's message
/// when it fails.
typedef FontStylesheetFetcher = Future<String> Function(Uri url);

const Map<String, String> _providers = {
  'fonts.googleapis.com': 'https://fonts.gstatic.com',
  'use.typekit.net': 'https://use.typekit.net',
};

/// The length of the SHA-256 content hash stored in cached files.
const int _contentHashLength = 64;

String _sha256Hex(String s) => sha256Bytes(utf8.encode(s)).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

class InlineFontsProcessor {
  /// [cacheDirectory] is the cache of the build (null: no cache).
  InlineFontsProcessor({this.minify = false, String? cacheDirectory, FontStylesheetFetcher? fetch})
      : _cachePath = cacheDirectory == null ? null : p.join(cacheDirectory, 'angular-build-fonts'),
        _fetch = fetch ?? _httpsGet;

  final bool minify;
  final String? _cachePath;
  final FontStylesheetFetcher _fetch;

  /// [content] with the font stylesheets it links inlined.
  Future<String> process(String content) async {
    final hrefList = <String>[];
    final existingPreconnect = <String>{};
    // Collector link tags with href.
    RewritingStream(onStartTag: (tag, raw) {
      if (tag.tagName != 'link') return;
      String? hrefValue;
      String? relValue;
      for (final HtmlAttribute(:name, :value) in tag.attrs) {
        switch (name) {
          case 'rel':
            relValue = value;
          case 'href':
            hrefValue = value;
        }
        if (hrefValue != null && relValue != null) {
          switch (relValue) {
            case 'stylesheet':
              hrefList.add(hrefValue);
            case 'preconnect':
              existingPreconnect.add(hrefValue.replaceFirst(RegExp(r'/$'), ''));
          }
          return;
        }
      }
    }).transform(content);

    // Download stylesheets.
    final hrefsContent = <String, String>{};
    final newPreconnectUrls = <String>{};
    for (final href in hrefList) {
      final url = _normalizedUrl(href);
      if (url == null) continue;
      final css = await processUrl(url);
      if (css == null) continue;
      hrefsContent[href] = css;
      final preconnect = _providers[url.host];
      if (preconnect != null && !existingPreconnect.contains(preconnect)) newPreconnectUrls.add(preconnect);
    }
    if (hrefsContent.isEmpty) return content;

    // Replace link with style tag.
    late final RewritingStream rewriter;
    rewriter = RewritingStream(onStartTag: (tag, raw) {
      switch (tag.tagName) {
        case 'head':
          rewriter.emitStartTag(tag);
          for (final url in newPreconnectUrls) {
            rewriter.emitRaw('<link rel="preconnect" href="$url" crossorigin>');
          }
        case 'link':
          final isStylesheet = tag.attrs.any((a) => a.name == 'rel' && a.value == 'stylesheet');
          final href = isStylesheet
              ? tag.attrs.where((a) => a.name == 'href' && hrefsContent.containsKey(a.value)).firstOrNull
              : null;
          if (href != null) {
            rewriter.emitRaw('<style>${hrefsContent[href.value]}</style>');
          } else {
            rewriter.emitStartTag(tag);
          }
        default:
          rewriter.emitStartTag(tag);
      }
    });
    return rewriter.transform(content);
  }

  /// The stylesheet of a supported provider at [url] (minified with
  /// [minify]); null for another URL.
  Future<String?> processUrl(Object url) async {
    final normalized = url is Uri ? url : _normalizedUrl('$url');
    if (normalized == null || !_providers.containsKey(normalized.host)) return null;
    var css = await _response(normalized);
    if (minify) {
      css = css
          // Comments.
          .replaceAll(RegExp(r'\/\*([\s\S]*?)\*\/'), '')
          // New lines.
          .replaceAll('\n', '')
          // Safe spaces.
          .replaceAllMapped(RegExp(r'\s?[{:;]\s+'), (m) => m[0]!.trim());
    }
    return css;
  }

  /// Whether [url] is the stylesheet of a supported provider.
  bool canInlineRequest(String url) {
    final normalized = _normalizedUrl(url);
    return normalized != null && _providers.containsKey(normalized.host);
  }

  Future<String> _response(Uri url) async {
    File? cacheFile;
    if (_cachePath case final dir?) cacheFile = File(p.join(dir, _sha256Hex('$url')));
    if (cacheFile != null) {
      try {
        final data = cacheFile.readAsStringSync();
        // Check for valid content via stored hash.
        if (data.length > _contentHashLength) {
          final content = data.substring(_contentHashLength);
          if (data.substring(0, _contentHashLength) == _sha256Hex(content)) return content;
          // Delete corrupted cache content.
          cacheFile.deleteSync();
        }
      } on FileSystemException {
        // Not cached.
      }
    }
    final data = await _fetch(url);
    if (cacheFile != null) {
      try {
        cacheFile.parent.createSync(recursive: true);
        cacheFile.writeAsStringSync('${_sha256Hex(data)}$data');
      } on FileSystemException {
        // The cache is an optimization.
      }
    }
    return data;
  }

  static Uri? _normalizedUrl(String value) {
    // `//` is https.
    final Uri url;
    try {
      url = Uri.parse(value.startsWith('//') ? 'https:$value' : value);
    } on FormatException {
      return null;
    }
    if (url.scheme != 'http' && url.scheme != 'https') return null;
    return url.replace(scheme: 'https');
  }
}

/// GET of [url] through `HTTPS_PROXY`, always with the Windows user agent of
/// the CLI (it chose it for the hinting Google Fonts gives the fonts for
/// Windows).
Future<String> _httpsGet(Uri url) async {
  final client = HttpClient()..findProxy = HttpClient.findProxyFromEnvironment;
  try {
    final request = await client.getUrl(url);
    request.headers.set(HttpHeaders.userAgentHeader,
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36');
    final response = await request.close();
    if (response.statusCode != 200) {
      await response.drain<void>();
      throw StateError('Inlining of fonts failed. $url returned status code: ${response.statusCode}.');
    }
    return await response.transform(utf8.decoder).join();
  } on IOException catch (e) {
    throw StateError('Inlining of fonts failed. An error has occurred while retrieving $url over the internet.\n$e');
  } finally {
    client.close(force: true);
  }
}
