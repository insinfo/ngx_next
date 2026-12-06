import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// The result of comparing two screenshots.
class ImageDiff {
  ImageDiff(this.width, this.height, this.otherWidth, this.otherHeight, this.differing, this.diffPng);

  final int width;
  final int height;
  final int otherWidth;
  final int otherHeight;

  /// Pixels whose largest channel difference exceeds the threshold (the
  /// pixels outside the common area count when the sizes differ).
  final int differing;

  /// The differing pixels in red over a faded copy of the first image.
  final List<int>? diffPng;

  bool get sameSize => width == otherWidth && height == otherHeight;

  /// Differing pixels / pixels of the larger image.
  double get ratio {
    final total = (width > otherWidth ? width : otherWidth) * (height > otherHeight ? height : otherHeight);
    return total == 0 ? 0 : differing / total;
  }

  String get percent => '${(ratio * 100).toStringAsFixed(3)}%';

  @override
  String toString() => sameSize ? '$differing px ($percent)' : '${width}x$height vs ${otherWidth}x$otherHeight, $differing px ($percent)';
}

/// Compares the PNG images [a] and [b] pixel by pixel. A pixel differs when
/// one of its RGBA channels differs by more than [threshold] (0..255), which
/// absorbs antialiasing noise without hiding real changes.
ImageDiff comparePng(List<int> a, List<int> b, {int threshold = 16, bool withDiffImage = true}) {
  final ia = img.decodePng(Uint8List.fromList(a));
  final ib = img.decodePng(Uint8List.fromList(b));
  if (ia == null || ib == null) throw const FormatException('not a PNG image');
  final w = ia.width < ib.width ? ia.width : ib.width;
  final h = ia.height < ib.height ? ia.height : ib.height;
  final pa = ia.convert(numChannels: 4, format: img.Format.uint8).getBytes(order: img.ChannelOrder.rgba);
  final pb = ib.convert(numChannels: 4, format: img.Format.uint8).getBytes(order: img.ChannelOrder.rgba);
  final out = withDiffImage ? img.Image(width: ia.width, height: ia.height, numChannels: 4) : null;
  var differing = 0;
  for (var y = 0; y < ia.height; y++) {
    for (var x = 0; x < ia.width; x++) {
      final i = (y * ia.width + x) * 4;
      var diff = false;
      if (x >= w || y >= h) {
        diff = true;
      } else {
        final j = (y * ib.width + x) * 4;
        for (var c = 0; c < 4; c++) {
          if ((pa[i + c] - pb[j + c]).abs() > threshold) {
            diff = true;
            break;
          }
        }
      }
      if (diff) differing++;
      if (out != null) {
        if (diff) {
          out.setPixelRgba(x, y, 255, 0, 0, 255);
        } else {
          final g = (pa[i] * 0.3 + pa[i + 1] * 0.59 + pa[i + 2] * 0.11).round();
          final faded = 255 - ((255 - g) ~/ 4);
          out.setPixelRgba(x, y, faded, faded, faded, 255);
        }
      }
    }
  }
  // The pixels of b outside the common area are outside a.
  differing += ib.width * ib.height - w * h;
  return ImageDiff(ia.width, ia.height, ib.width, ib.height, differing,
      out != null && differing > 0 ? img.encodePng(out) : null);
}
