// Port of less.js `lib/less/tree/color.js`. Apache License 2.0, see LICENSE.

import 'dart:math' as math;

import '../contexts.dart';
import '../data/colors.dart';
import '../js.dart';
import 'node.dart';

typedef Hsla = ({double h, double s, double l, double a});
typedef Hsva = ({double h, double s, double v, double a});

/// RGB Colors - #ff0014, #eee
class Color extends Node {
  Color(this.rgb, [double? alpha, String? originalForm]) : alpha = alpha ?? 1 {
    value = originalForm;
  }

  /// A color of 3, 4, 6 or 8 digits, whose [value] is how it was written.
  factory Color.hex(String digits, [String? originalForm]) {
    final size = digits.length >= 6 ? 2 : 1;
    double component(int i) {
      final text = digits.substring(i * size, (i + 1) * size);
      return int.parse(size == 2 ? text : text + text, radix: 16).toDouble();
    }

    final hasAlpha = digits.length > 3 * size;
    return Color([component(0), component(1), component(2)], hasAlpha ? component(3) / 255 : null, originalForm);
  }

  static Color? fromKeyword(String keyword) {
    // The names are of letters only: most keywords are discarded here.
    final key = keyword.toLowerCase();
    final hex = colors[key];
    if (hex != null) return Color.hex(hex.substring(1), keyword);
    if (key == 'transparent') return Color([0, 0, 0], 0, keyword);
    return null;
  }

  @override
  NodeType get type => NodeType.color;

  final List<double> rgb;
  final double alpha;

  double luma() {
    double channel(double v) {
      v /= 255;
      return v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    }

    return 0.2126 * channel(rgb[0]) + 0.7152 * channel(rgb[1]) + 0.0722 * channel(rgb[2]);
  }

  @override
  void genCSS(Context context, CssOutput output) => output.add(toCSS(context));

  @override
  String toCSS(Context context) {
    final compress = context.compress;
    String? colorFunction;

    // `value` is set if this color was originally
    // converted from a named color string so we need
    // to respect this and try to output named color too.
    final alpha = Node.fround(context, this.alpha);
    final value = this.value as String?;
    if (value != null && value.isNotEmpty) {
      if (value.startsWith('rgb')) {
        if (alpha < 1) colorFunction = 'rgba';
      } else if (value.startsWith('hsl')) {
        colorFunction = alpha < 1 ? 'hsla' : 'hsl';
      } else {
        return value;
      }
    } else if (alpha < 1) {
      colorFunction = 'rgba';
    }

    if (colorFunction != null) {
      final List<String> args;
      if (colorFunction == 'rgba') {
        args = [for (final c in rgb) jsNumber(_clamp(jsRound(c), 255)), jsNumber(_clamp(alpha, 1))];
      } else {
        final color = toHSL();
        args = [
          jsNumber(Node.fround(context, color.h)),
          '${jsNumber(Node.fround(context, color.s * 100))}%',
          '${jsNumber(Node.fround(context, color.l * 100))}%',
          if (colorFunction == 'hsla') jsNumber(_clamp(alpha, 1)),
        ];
      }
      // Values are capped between `0` and `255`, rounded and zero-padded.
      return '$colorFunction(${args.join(compress ? ',' : ', ')})';
    }

    final color = toRGB();
    // Convert color to short format
    if (compress && color[1] == color[2] && color[3] == color[4] && color[5] == color[6]) {
      return '#${color[1]}${color[3]}${color[5]}';
    }
    return color;
  }

  /// Operations have to be done per-channel, if not,
  /// channels will spill onto each other. Once we have
  /// our result, in the form of an integer triplet,
  /// we create a new Color node to hold the result.
  Color operate(Context context, String op, Color other) => Color(
      [for (var c = 0; c < 3; c++) Node.operate(op, rgb[c], other.rgb[c])], alpha * (1 - other.alpha) + other.alpha);

  String toRGB() => _toHex(rgb);

  Hsla toHSL() {
    final r = rgb[0] / 255, g = rgb[1] / 255, b = rgb[2] / 255;
    final max = math.max(math.max(r, g), b), min = math.min(math.min(r, g), b);
    final l = (max + min) / 2;
    final d = max - min;
    var h = 0.0, s = 0.0;
    if (max != min) {
      s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
      h = _hue(r, g, b, max, d);
    }
    return (h: h * 360, s: s, l: l, a: alpha);
  }

  /// Adapted from http://mjijackson.com/2008/02/rgb-to-hsl-and-rgb-to-hsv-color-model-conversion-algorithms-in-javascript
  Hsva toHSV() {
    final r = rgb[0] / 255, g = rgb[1] / 255, b = rgb[2] / 255;
    final max = math.max(math.max(r, g), b), min = math.min(math.min(r, g), b);
    final d = max - min;
    return (h: max == min ? 0 : _hue(r, g, b, max, d) * 360, s: max == 0 ? 0 : d / max, v: max, a: alpha);
  }

  static double _hue(double r, double g, double b, double max, double d) {
    final double h;
    if (max == r) {
      h = (g - b) / d + (g < b ? 6 : 0);
    } else if (max == g) {
      h = (b - r) / d + 2;
    } else {
      h = (r - g) / d + 4;
    }
    return h / 6;
  }

  String toARGB() => _toHex([alpha * 255, ...rgb]);

  @override
  bool get isComparable => true;

  @override
  int? compareTo(Node other) => other is Color &&
          other.rgb[0] == rgb[0] &&
          other.rgb[1] == rgb[1] &&
          other.rgb[2] == rgb[2] &&
          other.alpha == alpha
      ? 0
      : null;

  static double _clamp(double v, double max) => math.min(math.max(v, 0), max);

  static String _toHex(List<double> v) {
    final out = StringBuffer('#');
    for (final component in v) {
      final c = _clamp(jsRound(component), 255);
      if (c.isNaN) {
        out.write('NaN');
      } else {
        if (c < 16) out.write('0');
        out.write(c.toInt().toRadixString(16));
      }
    }
    return out.toString();
  }
}
