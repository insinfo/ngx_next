// The size of an image, as the `probe-image-size` package (7.5.0), which
// less.js uses, reads it. That one reads from streams; this is a port of its
// parsers to a file in memory. Their license:
//
// Copyright (c) 2015 Vitaly Puzrin.
//
// Permission is hereby granted, free of charge, to any person
// obtaining a copy of this software and associated documentation
// files (the "Software"), to deal in the Software without
// restriction, including without limitation the rights to use,
// copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the
// Software is furnished to do so, subject to the following
// conditions:
//
// The above copyright notice and this permission notice shall be
// included in all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
// OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
// NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
// HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
// WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
// FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
// OTHER DEALINGS IN THE SOFTWARE.

import 'dart:math' as math;
import 'dart:typed_data';

import '../js.dart';

typedef ImageSize = ({double width, double height});

/// The size of an image, or null when its format is not known.
ImageSize? readImageSize(Uint8List data) {
  final bytes = ByteData.sublistView(data);
  for (final parse in const [_avif, _bmp, _gif, _ico, _jpeg, _png, _psd, _svg, _tiff, _webp]) {
    ImageSize? size;
    try {
      size = parse(data, bytes);
    } on RangeError {
      // The file is incomplete.
    }
    if (size != null) return size.width > 0 && size.height > 0 ? size : null;
  }
  return null;
}

ImageSize _of(int width, int height) => (width: width.toDouble(), height: height.toDouble());

bool _has(Uint8List data, int offset, String signature) {
  if (offset + signature.length > data.length) return false;
  for (var i = 0; i < signature.length; i++) {
    if (data[offset + i] != signature.codeUnitAt(i)) return false;
  }
  return true;
}

String _name(Uint8List data, int offset) => String.fromCharCodes(data, offset, offset + 4);

/// AVIF and HEIF: the boxes of ISO/IEC 23008-12.
ImageSize? _avif(Uint8List data, ByteData bytes) {
  // Only ordinary 32-bit box sizes and metadata preceding mdat are supported.
  var hasType = false;
  var position = 0;
  while (position + 8 <= data.length) {
    final size = bytes.getUint32(position);
    final type = _name(data, position + 4);
    if (size < 8 || type == 'mdat') return null;
    final start = position + 8, end = position + size;
    if (!hasType) {
      if (type != 'ftyp' || size < 16 || size % 4 != 0) return null;
      final brands = {
        for (var i = start; i < end; i += 4)
          if (i != start + 4) _name(data, i) // The second is the version.
      };
      if (!brands.contains('mif1') && !brands.contains('msf1') && !brands.contains('miaf')) return null;
      hasType = true;
    } else if (type == 'meta' && size > 8) {
      if (size < 12) return null;
      final variants = <ImageSize>[];
      return _meta(data, bytes, start + 4, end, 'meta', variants) && variants.isNotEmpty ? _largest(variants) : null;
    }
    position = end;
  }
  return null;
}

/// Reads the sizes of the boxes of a container, whether they are valid.
bool _meta(Uint8List data, ByteData bytes, int start, int end, String parent, List<ImageSize> variants) {
  var position = start;
  while (position < end) {
    if (position + 8 > end) return false;
    final size = bytes.getUint32(position);
    if (size < 8 || position + size > end) return false;
    final box = '$parent/${_name(data, position + 4)}';
    final boxStart = position + 8, boxEnd = position + size;
    if (box == 'meta/iprp' || box == 'iprp/ipco') {
      if (!_meta(data, bytes, boxStart, boxEnd, box.substring(5), variants)) return false;
    } else if (box == 'ipco/ispe') {
      if (variants.length >= 100 || boxStart + 12 > boxEnd) return false;
      variants.add(_of(bytes.getUint32(boxStart + 4), bytes.getUint32(boxStart + 8)));
    }
    position = boxEnd;
  }
  return true;
}

/// Choose the image with the largest single dimension.
ImageSize _largest(List<ImageSize> variants) {
  final widest = variants.reduce((a, b) => a.width > b.width || (a.width == b.width && a.height > b.height) ? a : b);
  final highest = variants.reduce((a, b) => a.height > b.height || (a.height == b.height && a.width > b.width) ? a : b);
  return widest.width > highest.height || (widest.width == highest.height && widest.height > highest.width)
      ? widest
      : highest;
}

ImageSize? _bmp(Uint8List data, ByteData bytes) {
  if (data.length < 26 || !_has(data, 0, 'BM')) return null;
  final headerSize = bytes.getUint32(14, Endian.little);
  if (headerSize < 12) return null;
  return headerSize == 12
      ? _of(bytes.getInt16(18, Endian.little), bytes.getInt16(20, Endian.little).abs())
      // Height can be negative to indicate a top-down bitmap
      : _of(bytes.getInt32(18, Endian.little), bytes.getInt32(22, Endian.little).abs());
}

ImageSize? _gif(Uint8List data, ByteData bytes) => _has(data, 0, 'GIF87a') || _has(data, 0, 'GIF89a')
    ? _of(bytes.getUint16(6, Endian.little), bytes.getUint16(8, Endian.little))
    : null;

ImageSize? _ico(Uint8List data, ByteData bytes) {
  if (data.length < 6 || bytes.getUint16(0) != 0 || bytes.getUint16(2, Endian.little) != 1) return null;
  final entries = bytes.getUint16(4, Endian.little);
  if (entries == 0) return null;
  var width = 0, height = 0;
  for (var i = 0; i < entries; i++) {
    final offset = 6 + i * 16;
    RangeError.checkValidRange(offset, offset + 16, data.length);
    final w = data[offset] == 0 ? 256 : data[offset];
    final h = data[offset + 1] == 0 ? 256 : data[offset + 1];
    if (w > width || h > height) (width, height) = (w, h);
  }
  return _of(width, height);
}

ImageSize? _jpeg(Uint8List data, ByteData bytes) {
  if (data.length < 3 || data[0] != 0xFF || data[1] != 0xD8 || data[2] != 0xFF) return null;
  var position = 3;
  while (true) {
    while (data[position] == 0xFF) {
      position++; // Marker padding.
    }
    final code = data[position++];
    if (code == 0xD9 /* EOI */ || code == 0xDA /* SOS */) return null;
    // Standalone markers have no length or payload.
    if ((code < 0xD0 || code > 0xD8) && code != 0x01) {
      if (code < 0xC0 || code > 0xFE) return null;
      final length = bytes.getUint16(position) - 2;
      position += 2;
      if (length < 0) return null;
      if (length >= 5 && code <= 0xCF && code != 0xC4 && code != 0xC8 && code != 0xCC) {
        return _of(bytes.getUint16(position + 3), bytes.getUint16(position + 1));
      }
      position += length;
    }
    // Tolerate extra bytes between segments.
    while (data[position++] != 0xFF) {}
  }
}

ImageSize? _png(Uint8List data, ByteData bytes) =>
    _has(data, 0, '\x89PNG\r\n\x1a\n') && _has(data, 12, 'IHDR') ? _of(bytes.getUint32(16), bytes.getUint32(20)) : null;

ImageSize? _psd(Uint8List data, ByteData bytes) =>
    _has(data, 0, '8BPS\x00\x01') ? _of(bytes.getUint32(18), bytes.getUint32(14)) : null;

ImageSize? _tiff(Uint8List data, ByteData bytes) {
  final isLittle = _has(data, 0, 'II*\x00');
  if (!isLittle && !_has(data, 0, 'MM\x00*')) return null;
  final endian = isLittle ? Endian.little : Endian.big;
  final offset = bytes.getUint32(4, endian);
  if (offset < 8) return null;

  int value(int entry) {
    final type = bytes.getUint16(entry + 2, endian);
    if (bytes.getUint32(entry + 4, endian) != 1 || (type != 3 && type != 4)) return 0;
    return type == 3 ? bytes.getUint16(entry + 8, endian) : bytes.getUint32(entry + 8, endian);
  }

  var width = 0, height = 0;
  final entries = bytes.getUint16(offset, endian);
  for (var i = 0; i < entries; i++) {
    final entry = offset + 2 + i * 12;
    RangeError.checkValidRange(entry, entry + 12, data.length);
    switch (bytes.getUint16(entry, endian)) {
      case 256:
        width = value(entry);
      case 257:
        height = value(entry);
    }
  }
  return width == 0 || height == 0 ? null : _of(width, height);
}

ImageSize? _webp(Uint8List data, ByteData bytes) {
  if (!_has(data, 0, 'RIFF') || !_has(data, 8, 'WEBP')) return null;
  final end = bytes.getUint32(4, Endian.little) + 8;
  var position = 12;
  while (true) {
    // Skip zero padding between RIFF chunks.
    while (position + 8 < end && data[position] == 0) {
      position++;
    }
    if (position + 8 >= end) return null;
    final type = _name(data, position);
    final length = bytes.getUint32(position + 4, Endian.little);
    position += 8;
    if (type == 'VP8 ' && length >= 10) {
      if (data[position + 3] == 0x9D && data[position + 4] == 0x01 && data[position + 5] == 0x2A) {
        return _of(bytes.getUint16(position + 6, Endian.little) & 0x3FFF,
            bytes.getUint16(position + 8, Endian.little) & 0x3FFF);
      }
    } else if (type == 'VP8L' && length >= 5) {
      if (data[position] == 0x2F) {
        final bits = bytes.getUint32(position + 1, Endian.little);
        return _of((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1);
      }
    } else if (type == 'VP8X' && length >= 10) {
      int uint24(int offset) => data[offset] | data[offset + 1] << 8 | data[offset + 2] << 16;
      return _of(uint24(position + 4) + 1, uint24(position + 7) + 1);
    }
    position += length;
  }
}

// What may be before the element: the BOM, spaces, processing instructions,
// comments, and a DOCTYPE, whose subset may have strings, comments and
// processing instructions.
final RegExp _svgTag = RegExp('^(?:\xEF\xBB\xBF)?'
    r'(?:[ \t\r\n]|<\?[^]*?\?>|<!--[^]*?-->|'
    r'''<![A-Za-z](?:[^"'\[>]|"[^"]*"|'[^']*'|\[(?:[^\]<]|<\?[^]*?\?>|<!--[^]*?-->|'''
    r'''<![A-Za-z](?:[^"'>]|"[^"]*"|'[^']*')*>)*\])*>)*'''
    r'<(?:[A-Za-z_:][\w:.-]*:)?svg(?![\w:.-])');
final RegExp _svgAttribute = RegExp(
    r'''[ \t\r\n]*(?:(/?>)|([A-Za-z_:][\w:.-]*)(?:[ \t\r\n]*=[ \t\r\n]*(?:"([^"]*)"(?=[\s>/])|'([^']*)'(?=[\s>/])|([^\x00-\x20"'=<>`]+)))?)''');
final RegExp _svgUnit = RegExp(r'(?:in|mm|cm|pt|pc|px|em|ex)$');
final RegExp _svgSeparator = RegExp(r'[\s,]+');

ImageSize? _svg(Uint8List data, ByteData bytes) {
  // As upstream, the tag has to be in the first 10 KB.
  final text = String.fromCharCodes(data, 0, math.min(data.length, 10 * 1024));
  final tag = _svgTag.matchAsPrefix(text);
  if (tag == null) return null;
  final attributes = <String, String>{};
  var position = tag.end;
  while (true) {
    final match = _svgAttribute.matchAsPrefix(text, position);
    if (match == null) return null;
    if (match[1] != null) break;
    attributes[match[2]!] = match[3] ?? match[4] ?? match[5] ?? '';
    position = match.end;
  }

  // percentages are relative to the viewport, we can't resolve those
  String? attribute(String name) {
    final value = attributes[name];
    return value == null || value.isEmpty || value.contains('%') ? null : value;
  }

  bool isPositive(double value) => value.isFinite && value > 0;
  String unit(String value) => _svgUnit.stringMatch(value) ?? 'px';

  final widthText = attribute('width'), heightText = attribute('height');
  final width = jsParseFloat(widthText ?? ''), height = jsParseFloat(heightText ?? '');

  // Extract from direct values
  if (widthText != null && heightText != null) {
    return isPositive(width) && isPositive(height) ? (width: width, height: height) : null;
  }

  // Extract from viewbox
  final viewBox = attributes['viewBox'] ?? attributes['viewbox'] ?? '';
  final parts = viewBox.trim().split(_svgSeparator);
  if (parts.length < 4) return null;
  final boxWidth = jsParseFloat(parts[2]), boxHeight = jsParseFloat(parts[3]);
  if (!isPositive(boxWidth) || !isPositive(boxHeight) || unit(parts[2]) != unit(parts[3])) return null;
  final ratio = boxWidth / boxHeight;
  if (widthText != null) return isPositive(width) ? (width: width, height: width / ratio) : null;
  if (heightText != null) return isPositive(height) ? (width: height * ratio, height: height) : null;
  return (width: boxWidth, height: boxHeight);
}
