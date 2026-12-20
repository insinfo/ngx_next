// The files stylesheets reference with `url()` (images, fonts).
//
// Ported from the Angular CLI:
// angular-cli/packages/angular/build/src/tools/esbuild/stylesheets/css-resource-plugin.ts
// (@angular/build 22.4.0-next.0), with the output of esbuild 0.28.2's `file`
// and `dataurl` loaders (internal/bundler/bundler.go,
// internal/helpers/dataurl.go, MIT).
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// The CLI resolves every relative `url()` against its stylesheet (then in
// `node_modules`), copies the file to `media/<name>-<hash>` in the output and
// rewrites the URL. Here the output is `web/`, next to the compiled
// application:
//
// * a file outside `web/` is copied to `web/media/<name>-<hash>` (the name is
//   the CLI's), see `lib/src/cli/media.dart`;
// * a file in `web/` is already published: the URL is made relative to the
//   document (component stylesheets, which are inlined in the page) or to the
//   CSS file (global stylesheets);
// * a package without `web/` is a library, whose stylesheets are published
//   in its generated code: the file is embedded as a `data:` URL, as
//   ng-packagr does (`cssUrl: "inline"`);
// * a URL that does not resolve is left as is, with a warning (an error in
//   the CLI) unless `web/` has the file: it resolves at runtime, against the
//   document. AngularDart applications were written that way.
import 'dart:convert';
import 'dart:typed_data';

import '../../third_party/path/path.dart' as p;

/// Where the files referenced by the stylesheets go.
final class StyleResourceOutput {
  /// The application at [webDir] (an absolute path): files are copied to its
  /// [mediaDirectory].
  const StyleResourceOutput.media(String this.webDir);

  /// A library: files are embedded in the stylesheets.
  const StyleResourceOutput.inline() : webDir = null;

  /// The directory served as the root of the application; null for a library.
  final String? webDir;
}

/// The directory of `web/` the files are copied to (the CLI's
/// `outputPath.media`).
const String mediaDirectory = 'media';

/// Separates the directory of a partial, relative to the entry stylesheet,
/// from the URL written in it (see `UrlRebasingImporter`). It cannot be in a
/// URL of a stylesheet (the CLI's marker).
const String rebasedUrlMarker = '||file:';

final RegExp _rebased = RegExp(r'([^"' "'" r'()]*)\|\|file:');

/// Replaces the [rebasedUrlMarker]s left in [css] by path separators.
String joinRebasedUrls(String css) =>
    css.contains(rebasedUrlMarker) ? css.replaceAllMapped(_rebased, (m) => '${m[1]}/') : css;

/// Root-relative, absolute, protocol-relative and fragment URLs, left as
/// they are.
final RegExp _external = RegExp(r'^((?:\w+:)?\/\/|data:|chrome:|#|\/)');

/// Other URLs with a scheme (`blob:`, `about:`; esbuild leaves them as they
/// are too, as it does not find them).
final RegExp _scheme = RegExp(r'^[A-Za-z][A-Za-z0-9+.-]*:');

/// Whether [url] does not name a file of the project.
bool isExternalUrl(String url) => url.isEmpty || _external.hasMatch(url);

/// Whether [url] has a scheme other than `package:`.
bool hasOtherScheme(String url) => _scheme.hasMatch(url) && !url.startsWith('package:');

/// The offset of the query or fragment of [url] (its length without one).
/// esbuild looks for the file without them when there is none with them
/// (`font.eot?#iefix`), and keeps them in the output.
int urlSuffixStart(String url) {
  for (var i = 1; i < url.length; i++) {
    final c = url.codeUnitAt(i);
    if (c == 0x3F /* ? */ || c == 0x23 /* # */) return i;
  }
  return url.length;
}

/// The name the file [path] with [contents] has in [mediaDirectory]:
/// esbuild's `[name]-[hash]` asset name.
String mediaFileName(String path, Uint8List contents) {
  final extension = p.extension(path);
  return '${p.basenameWithoutExtension(path)}-${assetHash(contents)}$extension';
}

/// The hash in [name], the name of a media file; null when it has none.
String? hashOfMediaFileName(String name) =>
    RegExp(r'-([A-Z2-7]{8})\.[^.]*$').firstMatch(name)?[1] ?? RegExp(r'-([A-Z2-7]{8})$').firstMatch(name)?[1];

/// esbuild's hash of a file's [contents] in an output name: the first 8
/// characters of the base32 form of its xxHash64.
String assetHash(Uint8List contents) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  var bits = xxHash64(contents);
  final out = StringBuffer();
  for (var i = 0; i < 8; i++) {
    out.write(alphabet[bits >>> 59]);
    bits <<= 5;
  }
  return out.toString();
}

/// xxHash64 of [bytes], with seed 0.
/// https://github.com/Cyan4973/xxHash/blob/dev/doc/xxhash_spec.md
int xxHash64(Uint8List bytes) {
  const prime1 = 0x9E3779B185EBCA87;
  const prime2 = 0xC2B2AE3D27D4EB4F;
  const prime3 = 0x165667B19E3779F9;
  const prime4 = 0x85EBCA77C2B2AE63;
  const prime5 = 0x27D4EB2F165667C5;
  int rotate(int v, int n) => (v << n) | (v >>> (64 - n));
  int round(int acc, int lane) => rotate(acc + lane * prime2, 31) * prime1;

  final data = ByteData.sublistView(bytes);
  final length = bytes.length;
  var i = 0;
  int h;
  if (length >= 32) {
    var v1 = prime1 + prime2;
    var v2 = prime2;
    var v3 = 0;
    var v4 = -prime1;
    for (; i + 32 <= length; i += 32) {
      v1 = round(v1, data.getUint64(i, Endian.little));
      v2 = round(v2, data.getUint64(i + 8, Endian.little));
      v3 = round(v3, data.getUint64(i + 16, Endian.little));
      v4 = round(v4, data.getUint64(i + 24, Endian.little));
    }
    h = rotate(v1, 1) + rotate(v2, 7) + rotate(v3, 12) + rotate(v4, 18);
    for (final v in [v1, v2, v3, v4]) {
      h = (h ^ round(0, v)) * prime1 + prime4;
    }
  } else {
    h = prime5;
  }
  h += length;
  for (; i + 8 <= length; i += 8) {
    h = rotate(h ^ round(0, data.getUint64(i, Endian.little)), 27) * prime1 + prime4;
  }
  if (i + 4 <= length) {
    h = rotate(h ^ data.getUint32(i, Endian.little) * prime1, 23) * prime2 + prime3;
    i += 4;
  }
  for (; i < length; i++) {
    h = rotate(h ^ bytes[i] * prime5, 11) * prime1;
  }
  h = (h ^ (h >>> 33)) * prime2;
  h = (h ^ (h >>> 29)) * prime3;
  return h ^ (h >>> 32);
}

/// The URL path of the file [path], relative to the directory [from]: its
/// segments with `%`, `?` and `#` escaped. `./` in front makes it relative
/// whatever the first segment is, as esbuild writes it.
String relativeUrl(String path, String from) {
  final segments = p.split(p.relative(path, from: from));
  final url = segments
      .map((s) => s.replaceAllMapped(
          RegExp('[%?#]'), (m) => '%${m[0]!.codeUnitAt(0).toRadixString(16).toUpperCase()}'))
      .join('/');
  return url.startsWith('../') ? url : './$url';
}

/// The shortest `data:` URL of a file [path] with [contents] (esbuild's
/// `dataurl` loader).
String dataUrl(String path, Uint8List contents) {
  final mimeType = _mimeTypes[p.extension(path).toLowerCase()] ?? 'application/octet-stream';
  final base64Url = 'data:$mimeType;base64,${base64.encode(contents)}';
  final String text;
  try {
    text = const Utf8Decoder().convert(contents);
  } on FormatException {
    return base64Url;
  }
  // The decoder removes a byte order mark.
  if (contents.length >= 3 && contents[0] == 0xEF && contents[1] == 0xBB && contents[2] == 0xBF) return base64Url;
  final escaped = _percentEscaped(mimeType, text);
  return utf8.encode(escaped).length < base64Url.length ? escaped : base64Url;
}

String _percentEscaped(String mimeType, String text) {
  final out = StringBuffer('data:$mimeType,');
  bool isHex(int c) => (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x46) || (c >= 0x61 && c <= 0x66);

  // Trailing characters that need to be escaped.
  var trailingStart = text.length;
  while (trailingStart > 0) {
    final c = text.codeUnitAt(trailingStart - 1);
    if (c > 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) break;
    trailingStart--;
  }
  for (var i = 0; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (c == 0x09 ||
        c == 0x0A ||
        c == 0x0D ||
        c == 0x23 ||
        i >= trailingStart ||
        (c == 0x25 && i + 2 < text.length && isHex(text.codeUnitAt(i + 1)) && isHex(text.codeUnitAt(i + 2)))) {
      out
        ..write('%')
        ..write(c.toRadixString(16).toUpperCase().padLeft(2, '0'));
    } else {
      out.writeCharCode(c);
    }
  }
  return out.toString();
}

/// esbuild's `helpers.MimeTypeByExtension`. Its content sniffing for other
/// extensions is not ported.
const Map<String, String> _mimeTypes = {
  // Text
  '.css': 'text/css;charset=utf-8',
  '.htm': 'text/html;charset=utf-8',
  '.html': 'text/html;charset=utf-8',
  '.js': 'text/javascript;charset=utf-8',
  '.json': 'application/json;charset=utf-8',
  '.markdown': 'text/markdown;charset=utf-8',
  '.md': 'text/markdown;charset=utf-8',
  '.mjs': 'text/javascript;charset=utf-8',
  '.xhtml': 'application/xhtml+xml;charset=utf-8',
  '.xml': 'text/xml;charset=utf-8',
  // Images
  '.avif': 'image/avif',
  '.gif': 'image/gif',
  '.ico': 'image/x-icon',
  '.jpeg': 'image/jpeg',
  '.jpg': 'image/jpeg',
  '.png': 'image/png',
  '.svg': 'image/svg+xml',
  '.webp': 'image/webp',
  // Fonts
  '.eot': 'application/vnd.ms-fontobject',
  '.otf': 'font/otf',
  '.sfnt': 'font/sfnt',
  '.ttf': 'font/ttf',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  // Other
  '.pdf': 'application/pdf',
  '.wasm': 'application/wasm',
  '.webmanifest': 'application/manifest+json',
};
