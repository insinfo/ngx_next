// Port of esbuild v0.28.2 `internal/helpers/dataurl.go` and
// `internal/resolver/dataurl.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

import 'dart:convert';

/// The shorter of the base64 and the percent-escaped `data:` URL of
/// [contents] (esbuild `EncodeStringAsShortestDataURL`).
String shortestDataUrl(String mimeType, List<int> contents) {
  final base64Url = 'data:$mimeType;base64,${base64.encode(contents)}';
  // The decoder removes a byte order mark.
  if (contents.length >= 3 && contents[0] == 0xEF && contents[1] == 0xBB && contents[2] == 0xBF) return base64Url;
  final String text;
  try {
    text = utf8.decode(contents);
  } on FormatException {
    return base64Url;
  }
  final escaped = _percentEscaped(mimeType, text);
  return utf8.encode(escaped).length < base64Url.length ? escaped : base64Url;
}

/// esbuild `EncodeStringAsPercentEscapedDataURL`.
String _percentEscaped(String mimeType, String text) {
  final out = StringBuffer('data:$mimeType,');

  // Scan for trailing characters that need to be escaped.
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
        (c == 0x25 && i + 2 < text.length && _isHex(text.codeUnitAt(i + 1)) && _isHex(text.codeUnitAt(i + 2)))) {
      out
        ..write('%')
        ..write(c.toRadixString(16).toUpperCase().padLeft(2, '0'));
    } else {
      out.writeCharCode(c);
    }
  }
  return out.toString();
}

bool _isHex(int c) => (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x46) || (c >= 0x61 && c <= 0x66);

/// The CSS of the `data:` [url] of a stylesheet; null for other URLs (esbuild
/// `ParseDataURL`). Throws a [FormatException] when it cannot be decoded.
String? cssOfDataUrl(String url) {
  final comma = url.indexOf(',');
  if (comma < 0 || !url.startsWith('data:')) return null;
  final type = url.substring('data:'.length, comma);
  if (type.split(';').first != 'text/css') return null;
  final data = url.substring(comma + 1);
  return utf8.decode(type.endsWith(';base64') ? base64.decode(data) : _percentDecoded(data), allowMalformed: true);
}

List<int> _percentDecoded(String data) {
  final bytes = utf8.encode(data);
  final out = <int>[];
  for (var i = 0; i < bytes.length; i++) {
    if (bytes[i] != 0x25) {
      out.add(bytes[i]);
      continue;
    }
    if (i + 2 >= bytes.length || !_isHex(bytes[i + 1]) || !_isHex(bytes[i + 2])) {
      final escape = utf8.decode(bytes.sublist(i, i + 3 > bytes.length ? bytes.length : i + 3), allowMalformed: true);
      throw FormatException('invalid URL escape "$escape"');
    }
    out.add(int.parse(String.fromCharCodes(bytes, i + 1, i + 3), radix: 16));
    i += 2;
  }
  return out;
}

/// The name esbuild gives to the stylesheet of a `data:` [url].
String prettyDataUrl(String url) {
  final line = (url.length > 65 ? url.substring(0, 65) : url).replaceAll('\n', r'\n');
  return line.length > 64 ? '<${line.substring(0, 64)}...>' : '<$line>';
}
