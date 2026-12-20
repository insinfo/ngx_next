// Port of esbuild v0.28.2 `internal/helpers/dataurl.go`.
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
