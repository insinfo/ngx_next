// Ported from esbuild v0.28.2 `internal/css_parser/css_decls_gradient.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

part of 'parser.dart';

enum GradientKind { linearGradient, radialGradient, conicGradient }

final class ParsedGradient {
  ParsedGradient(this.kind, this.repeating);

  List<Token> leadingTokens = const [];
  List<ColorStop> colorStops = [];
  final GradientKind kind;
  final bool repeating;
}

final class ColorStop {
  ColorStop(this.color, this.positions, this.midpoint);

  List<Token> positions;
  Token color;

  /// Null when absent.
  Token? midpoint;
}

ParsedGradient? parseGradient(Token token) {
  if (token.kind != T.function) return null;

  final ParsedGradient gradient;
  switch (token.text.toLowerCase()) {
    case 'linear-gradient':
      gradient = ParsedGradient(GradientKind.linearGradient, false);
    case 'radial-gradient':
      gradient = ParsedGradient(GradientKind.radialGradient, false);
    case 'conic-gradient':
      gradient = ParsedGradient(GradientKind.conicGradient, false);
    case 'repeating-linear-gradient':
      gradient = ParsedGradient(GradientKind.linearGradient, true);
    case 'repeating-radial-gradient':
      gradient = ParsedGradient(GradientKind.radialGradient, true);
    case 'repeating-conic-gradient':
      gradient = ParsedGradient(GradientKind.conicGradient, true);
    default:
      return null;
  }

  // Bail if any token is a "var()" since it may introduce commas.
  final tokens = token.children!;
  for (final t in tokens) {
    if (t.kind == T.function && equalFold(t.text, 'var')) return null;
  }

  // Try to strip the initial tokens.
  var i = 0;
  final n = tokens.length;
  if (n > 0 && !looksLikeColor(tokens[0])) {
    while (i < n && tokens[i].kind != T.comma) {
      i++;
    }
    gradient.leadingTokens = tokens.sublist(0, i);
    i = i < n ? i + 1 : n;
  }

  // Try to parse the color stops.
  while (i < n) {
    // Parse the color.
    final color = tokens[i];
    if (!looksLikeColor(color)) return null;
    i++;

    // Parse up to two positions.
    final positions = <Token>[];
    while (positions.length < 2 && i < n) {
      final position = tokens[i];
      if (T.isNumeric(position.kind) ||
          (position.kind == T.function && equalFold(position.text, 'calc'))) {
        positions.add(position);
      } else {
        break;
      }
      i++;
    }

    // Parse the comma.
    Token? midpoint;
    if (i < n) {
      if (tokens[i].kind != T.comma) return null;
      i++;
      if (i >= n) return null;

      // Parse the midpoint, if any.
      if (i < n && T.isNumeric(tokens[i].kind)) {
        midpoint = tokens[i];
        i++;

        // Followed by a mandatory comma.
        if (i >= n || tokens[i].kind != T.comma) return null;
        i++;
      }
    }

    // Add the color stop.
    gradient.colorStops.add(ColorStop(color, positions, midpoint));
  }

  return gradient;
}

extension GradientParser on Parser {
  Token generateGradient(Token token, ParsedGradient gradient) {
    final children = <Token>[];
    final comma = commaToken(token.loc);

    children.addAll(gradient.leadingTokens);
    for (final stop in gradient.colorStops) {
      if (children.isNotEmpty) children.add(comma);
      var color = stop.color;
      if (stop.positions.isEmpty && stop.midpoint == null) {
        color = color.withWhitespace(color.whitespace & ~whitespaceAfter);
      }
      children.add(color);
      children.addAll(stop.positions);
      final midpoint = stop.midpoint;
      if (midpoint != null) {
        children
          ..add(comma)
          ..add(midpoint);
      }
    }

    return token.copyWith(children: children);
  }

  Token lowerAndMinifyGradient(Token token, BoolRef? wouldClipColor) {
    final gradient = parseGradient(token);
    if (gradient == null) return token;

    final lowerMidpoints = options.lowers(CssFeature.gradientMidpoints);
    final lowerInterpolation = options.lowers(CssFeature.gradientInterpolation);

    // Assume that if the browser doesn't support color spaces in gradients,
    // then it doesn't correctly interpolate non-sRGB colors even when a color
    // space is not specified. This is the case for Firefox 120, for example,
    // which has support for the "color()" syntax but not for color spaces in
    // gradients.
    //
    // Note that this edge case means we have to _replace_ the original gradient
    // with the expanded one instead of inserting a fallback before it.
    // Otherwise Firefox 120 would use the original gradient instead of the
    // fallback because it supports the syntax, but just renders it incorrectly.
    final lowerColorSpaces = lowerInterpolation || options.lowers(CssFeature.colorFunctions);

    // Potentially expand the gradient to handle unsupported features.
    var didExpand = false;
    if (lowerMidpoints || lowerColorSpaces) {
      final colorStops = _tryToParseColorStops(gradient);
      if (colorStops != null) {
        final hasColorSpace = colorStops.any((stop) => stop.hasColorSpace);
        final hasMidpoint = colorStops.any((stop) => stop.midpoint != null);
        final interpolation = _removeColorInterpolation(gradient.leadingTokens);
        if ((interpolation != null && lowerInterpolation) ||
            (hasColorSpace && lowerColorSpaces) ||
            (hasMidpoint && lowerMidpoints)) {
          final (remaining, colorSpace, hueMethod) = interpolation ??
              (gradient.leadingTokens, hasColorSpace ? ColorSpace.oklab : ColorSpace.srgb, HueMethod.shorterHue);
          _expandGradient(token.loc, gradient, colorStops, remaining, colorSpace, hueMethod);
          didExpand = true;
        }
      }
    }

    // Lower all colors in the gradient stop.
    for (final stop in gradient.colorStops) {
      stop.color = lowerAndMinifyColor(stop.color, wouldClipColor);
    }

    if (options.lowers(CssFeature.gradientDoublePosition)) {
      // Replace double positions with duplicated single positions.
      if (gradient.colorStops.any((stop) => stop.positions.length > 1)) {
        gradient.colorStops = switchToSinglePositions(gradient.colorStops);
      }
    } else if (minifySyntax) {
      // Replace duplicated single positions with double positions.
      final stops = gradient.colorStops;
      for (var i = 0; i < stops.length; i++) {
        final stop = stops[i];
        if (i > 0 && stop.positions.length == 1) {
          final prev = stops[i - 1];
          if (prev.positions.length == 1 &&
              prev.midpoint == null &&
              prev.color.equal(stop.color)) {
            gradient.colorStops = switchToDoublePositions(gradient.colorStops);
            break;
          }
        }
      }
    }

    if (minifySyntax || didExpand) {
      gradient.colorStops =
          removeImpliedPositions(gradient.kind, gradient.colorStops);
    }

    return generateGradient(token, gradient);
  }
}

List<ColorStop> removeImpliedPositions(
    GradientKind kind, List<ColorStop> colorStops) {
  if (colorStops.isEmpty) return colorStops;

  final positions = <ValueWithUnit>[];
  for (final stop in colorStops) {
    ValueWithUnit? pos;
    if (stop.positions.length == 1) {
      pos = tryToParseValue(stop.positions[0], kind);
    }
    positions.add(pos ?? const ValueWithUnit('', double.nan));
  }

  var start = 0;
  while (start < colorStops.length) {
    final startPos = positions[start];
    if (!startPos.value.isNaN) {
      var end = start + 1;
      run:
      while (colorStops[end - 1].midpoint == null && end < colorStops.length) {
        final endPos = positions[end];
        if (endPos.value.isNaN || endPos.unit != startPos.unit) break;

        // Check that all values in this run are implied. Interpolation uses
        // the start and end positions because it's more accurate.
        for (var i = start + 1; i < end; i++) {
          final t = (i - start).toDouble() / (end - start).toDouble();
          final impliedValue = _lerp(startPos.value, endPos.value, t);
          if ((positions[i].value - impliedValue).abs() > 0.01) break run;
        }
        end++;
      }

      // Clear out all implied values.
      if (end - start > 1) {
        for (var i = start + 1; i + 1 < end; i++) {
          colorStops[i].positions = const [];
        }
        start = end - 1;
        continue;
      }
    }
    start++;
  }

  final first = colorStops[0].positions;
  if (first.length == 1 &&
      ((first[0].kind == T.percentage && first[0].percentageValue == '0') ||
          (first[0].kind == T.dimension && first[0].dimensionValue == '0'))) {
    colorStops[0].positions = const [];
  }

  final last = colorStops[colorStops.length - 1].positions;
  if (last.length == 1 &&
      last[0].kind == T.percentage &&
      last[0].percentageValue == '100') {
    colorStops[colorStops.length - 1].positions = const [];
  }

  return colorStops;
}

List<ColorStop> switchToSinglePositions(List<ColorStop> double) => [
      for (final stop in double)
        if (stop.positions.isEmpty)
          stop
        else
          for (final (i, position) in stop.positions.indexed)
            ColorStop(stop.color, [position.withWhitespace(whitespaceBefore)],
                i + 1 < stop.positions.length ? null : stop.midpoint),
    ];

List<ColorStop> switchToDoublePositions(List<ColorStop> single) {
  final result = <ColorStop>[];
  for (var i = 0; i < single.length; i++) {
    final stop = single[i];
    if (i + 1 < single.length &&
        stop.positions.length == 1 &&
        stop.midpoint == null) {
      final next = single[i + 1];
      if (next.positions.length == 1 && stop.color.equal(next.color)) {
        result.add(ColorStop(
            stop.color, [stop.positions[0], next.positions[0]], next.midpoint));
        i++;
        continue;
      }
    }
    result.add(stop);
  }
  return result;
}

final class ValueWithUnit {
  const ValueWithUnit(this.unit, this.value);
  final String unit;
  final double value;
}

ValueWithUnit? tryToParseValue(Token token, GradientKind kind) {
  if (kind == GradientKind.conicGradient) {
    // <angle-percentage>
    switch (token.kind) {
      case T.dimension:
        final degrees = degreesForAngle(token);
        if (degrees == null) return null;
        return ValueWithUnit('%', degrees * (100.0 / 360));

      case T.percentage:
        final percent = parseGoFloat(token.percentageValue);
        if (percent == null) return null;
        return ValueWithUnit('%', percent);

      default:
        return null;
    }
  } else {
    // <length-percentage>
    switch (token.kind) {
      case T.number:
        final zero = parseGoFloat(token.text);
        if (zero == null || zero != 0) return null;
        return const ValueWithUnit('%', 0);

      case T.dimension:
        final dimensionValue = parseGoFloat(token.dimensionValue);
        if (dimensionValue == null) return null;
        return ValueWithUnit(token.dimensionUnit, dimensionValue);

      case T.percentage:
        final percentageValue = parseGoFloat(token.percentageValue);
        if (percentageValue == null) return null;
        return ValueWithUnit('%', percentageValue);

      default:
        return null;
    }
  }
}

/// The leading tokens of a gradient without its color interpolation method,
/// and that method; null when it has none.
(List<Token>, ColorSpace, HueMethod)? _removeColorInterpolation(List<Token> tokens) {
  for (var i = 0; i + 1 < tokens.length; i++) {
    if (tokens[i].kind != T.ident || !equalFold(tokens[i].text, 'in')) continue;
    final space = tokens[i + 1];
    if (space.kind != T.ident) continue;
    var end = i + 2;

    // Parse the color space.
    final ColorSpace colorSpace;
    switch (space.text.toLowerCase()) {
      case 'a98-rgb':
        colorSpace = ColorSpace.a98Rgb;
      case 'display-p3':
        colorSpace = ColorSpace.displayP3;
      case 'hsl':
        colorSpace = ColorSpace.hsl;
      case 'hwb':
        colorSpace = ColorSpace.hwb;
      case 'lab':
        colorSpace = ColorSpace.lab;
      case 'lch':
        colorSpace = ColorSpace.lch;
      case 'oklab':
        colorSpace = ColorSpace.oklab;
      case 'oklch':
        colorSpace = ColorSpace.oklch;
      case 'prophoto-rgb':
        colorSpace = ColorSpace.prophotoRgb;
      case 'rec2020':
        colorSpace = ColorSpace.rec2020;
      case 'srgb':
        colorSpace = ColorSpace.srgb;
      case 'srgb-linear':
        colorSpace = ColorSpace.srgbLinear;
      case 'xyz':
        colorSpace = ColorSpace.xyz;
      case 'xyz-d50':
        colorSpace = ColorSpace.xyzD50;
      case 'xyz-d65':
        colorSpace = ColorSpace.xyzD65;
      default:
        return null;
    }

    // Parse the optional hue mode for polar color spaces.
    var hueMethod = HueMethod.shorterHue;
    if (colorSpace.isPolar &&
        i + 3 < tokens.length &&
        tokens[i + 3].kind == T.ident &&
        equalFold(tokens[i + 3].text, 'hue') &&
        tokens[i + 2].kind == T.ident) {
      switch (tokens[i + 2].text.toLowerCase()) {
        case 'shorter':
          hueMethod = HueMethod.shorterHue;
        case 'longer':
          hueMethod = HueMethod.longerHue;
        case 'increasing':
          hueMethod = HueMethod.increasingHue;
        case 'decreasing':
          hueMethod = HueMethod.decreasingHue;
        default:
          return null;
      }
      end = i + 4;
    }

    // Remove all parsed tokens.
    final remaining = [...tokens.getRange(0, i), ...tokens.getRange(end, tokens.length)];
    if (remaining.isNotEmpty) {
      remaining.first = remaining.first.withWhitespace(remaining.first.whitespace & ~whitespaceBefore);
      remaining.last = remaining.last.withWhitespace(remaining.last.whitespace & ~whitespaceAfter);
    }
    return (remaining, colorSpace, hueMethod);
  }
  return null;
}

/// esbuild `parsedColorStop`.
final class _ParsedColorStop {
  _ParsedColorStop(this.xyz, this.rgb, this.alpha, this.positionTerms, {required this.hasColorSpace});

  /// Position information (may be a sum of two different units).
  List<ValueWithUnit> positionTerms;

  /// Color midpoint (a.k.a. transition hint) information.
  ValueWithUnit? midpoint;

  /// Non-premultiplied color information in XYZ space.
  final Color3 xyz;

  /// Non-premultiplied color information in sRGB space.
  final Color3 rgb;
  final double alpha;

  /// Premultiplied color information in the interpolation color space.
  Color3 v = (0, 0, 0);

  /// True if the original color has a color space.
  final bool hasColorSpace;
}

List<_ParsedColorStop>? _tryToParseColorStops(ParsedGradient gradient) {
  final stops = <_ParsedColorStop>[];

  for (final stop in gradient.colorStops) {
    final color = parseColor(stop.color);
    if (color == null) return null;
    final Color3 xyz, rgb;
    if (!color.hasColorSpace) {
      rgb = (hexR(color.hex) / 255, hexG(color.hex) / 255, hexB(color.hex) / 255);
      final (r, g, b) = linSrgb(rgb.$1, rgb.$2, rgb.$3);
      xyz = linSrgbToXyz(r, g, b);
    } else {
      xyz = (color.x, color.y, color.z);
      final (r, g, b) = xyzToLinSrgb(color.x, color.y, color.z);
      rgb = gamSrgb(r, g, b);
    }
    void add(List<ValueWithUnit> terms) => stops.add(
        _ParsedColorStop(xyz, rgb, hexA(color.hex) / 255, terms, hasColorSpace: color.hasColorSpace));

    // Expands double positions.
    for (final token in stop.positions) {
      final position = tryToParseValue(token, gradient.kind);
      if (position == null) return null;
      add([position]);
    }
    if (stop.positions.isEmpty) add(const []);

    final midpointToken = stop.midpoint;
    if (midpointToken != null) {
      final midpoint = tryToParseValue(midpointToken, gradient.kind);
      if (midpoint == null) return null;
      stops.last.midpoint = midpoint;
    }
  }
  if (stops.isEmpty) return stops;

  // Automatically fill in missing positions, for the endpoints first.
  if (stops.first.positionTerms.isEmpty) stops.first.positionTerms = const [ValueWithUnit('%', 0)];
  if (stops.last.positionTerms.isEmpty) stops.last.positionTerms = const [ValueWithUnit('%', 100)];

  // Set all positions to be greater than the position before them.
  for (var i = 0; i < stops.length; i++) {
    final stop = stops[i];
    var prevPos = const ValueWithUnit('', 0);
    for (var j = i - 1; j >= 0; j--) {
      final prev = stops[j];
      if (prev.midpoint case final midpoint?) {
        prevPos = midpoint;
        break;
      }
      if (prev.positionTerms.length == 1) {
        prevPos = prev.positionTerms[0];
        break;
      }
    }
    if (stop.positionTerms.length == 1) {
      var pos = stop.positionTerms[0];
      if (prevPos.unit == pos.unit) {
        pos = ValueWithUnit(pos.unit, goMax(prevPos.value, pos.value));
        stop.positionTerms = [pos];
      }
      prevPos = pos;
    }
    if (stop.midpoint case final midpoint? when prevPos.unit == midpoint.unit) {
      stop.midpoint = ValueWithUnit(midpoint.unit, goMax(prevPos.value, midpoint.value));
    }
  }

  // Scan over all other stops with missing positions, then fill them in.
  final missing = <(_ParsedColorStop, List<ValueWithUnit>)>[];
  for (var i = 0; i < stops.length; i++) {
    if (stops[i].positionTerms.length == 1) continue;
    var fromPos = const ValueWithUnit('', 0);
    var toPos = const ValueWithUnit('', 0);
    var fromCount = 0;
    var toCount = 0;

    // Scan backward.
    for (var from = i - 1; from >= 0; from--) {
      fromCount++;
      if (stops[from].midpoint case final midpoint?) {
        fromPos = midpoint;
        break;
      }
      if (stops[from].positionTerms.length == 1) {
        fromPos = stops[from].positionTerms[0];
        break;
      }
    }

    // Scan forward.
    for (var to = i; to < stops.length; to++) {
      toCount++;
      if (stops[to].midpoint case final midpoint?) {
        toPos = midpoint;
        break;
      }
      if (to + 1 < stops.length && stops[to + 1].positionTerms.length == 1) {
        toPos = stops[to + 1].positionTerms[0];
        break;
      }
    }

    final t = fromCount / (fromCount + toCount);
    missing.add((
      stops[i],
      fromPos.unit == toPos.unit
          ? [ValueWithUnit(fromPos.unit, _lerp(fromPos.value, toPos.value, t))]
          : [ValueWithUnit(fromPos.unit, (-t + 1) * fromPos.value), ValueWithUnit(toPos.unit, t * toPos.value)]
    ));
  }
  for (final (stop, terms) in missing) {
    stop.positionTerms = terms;
  }

  // Midpoints are only supported if they use the same units as their
  // neighbors.
  for (var i = 0; i < stops.length; i++) {
    final midpoint = stops[i].midpoint;
    if (midpoint == null) continue;
    for (final terms in [stops[i].positionTerms, stops[i + 1].positionTerms]) {
      if (terms.length != 1 || terms[0].unit != midpoint.unit) return null;
    }
  }
  return stops;
}

/// A point between two color stops.
typedef _GradientPoint = ({Color3 rgb, double alpha, double t});

/// esbuild `tryToExpandGradient`: adds the color stops that approximate the
/// interpolation in [colorSpace] with ones in sRGB.
void _expandGradient(int loc, ParsedGradient gradient, List<_ParsedColorStop> stops, List<Token> remaining,
    ColorSpace colorSpace, HueMethod hueMethod) {
  // Convert color stops into the interpolation color space.
  for (final stop in stops) {
    final (x, y, z) = stop.xyz;
    stop.v = _premultiply(xyzToColorSpace(x, y, z, colorSpace), stop.alpha, colorSpace);
  }

  final result = <ColorStop>[];
  void add(Color3 xyz, double alpha, List<ValueWithUnit> positionTerms) => result.add(ColorStop(
      _makeColorToken(loc, xyz, alpha),
      [_makePositionToken(loc, positionTerms).withWhitespace(whitespaceBefore)],
      null));

  void generate(int depth, _ParsedColorStop from, _ParsedColorStop to, _GradientPoint prev, _GradientPoint next) {
    if (depth > 4) return;
    final t = (prev.t + next.t) / 2;
    var positionT = t;

    // Handle midpoints (which we have already checked uses the same units).
    if (from.midpoint case final midpoint?) {
      final fromPos = from.positionTerms[0].value;
      final toPos = to.positionTerms[0].value;
      final stopPos = _lerp(fromPos, toPos, t);
      final h = (midpoint.value - fromPos) / (toPos - fromPos);
      final p = (stopPos - fromPos) / (toPos - fromPos);
      if (h <= 0) {
        positionT = 1;
      } else if (h >= 1) {
        positionT = 0;
      } else {
        positionT = goPow(p, -1 / goLog2(h));
      }
    }

    final a = _lerp(from.alpha, to.alpha, positionT);
    final (v0, v1, v2) =
        _unpremultiply(_interpolateColors(from.v, to.v, colorSpace, hueMethod, positionT), a, colorSpace);
    final xyz = colorSpaceToXyz(v0, v1, v2, colorSpace);

    // Stop when the color is similar enough to the sRGB midpoint.
    const epsilon = 4.0 / 255;
    final (lr, lg, lb) = xyzToLinSrgb(xyz.$1, xyz.$2, xyz.$3);
    final rgb = gamSrgb(lr, lg, lb);
    double distance(double v, double prevV, double nextV) =>
        v * a - (prevV * prev.alpha + nextV * next.alpha) / 2;
    final dr = distance(rgb.$1, prev.rgb.$1, next.rgb.$1);
    final dg = distance(rgb.$2, prev.rgb.$2, next.rgb.$2);
    final db = distance(rgb.$3, prev.rgb.$3, next.rgb.$3);
    if (dr * dr + dg * dg + db * db < epsilon * epsilon) return;

    // Split recursively before and after this stop.
    final point = (rgb: rgb, alpha: a, t: t);
    generate(depth + 1, from, to, prev, point);
    add(xyz, a, _interpolatePositions(from.positionTerms, to.positionTerms, t));
    generate(depth + 1, from, to, point, next);
  }

  for (var i = 0; i < stops.length; i++) {
    final stop = stops[i];
    add(stop.xyz, stop.alpha, stop.positionTerms);

    // Generate new color stops in between as needed.
    if (i + 1 < stops.length) {
      final next = stops[i + 1];
      generate(0, stop, next, (rgb: stop.rgb, alpha: stop.alpha, t: 0), (rgb: next.rgb, alpha: next.alpha, t: 1));
    }
  }

  gradient
    ..leadingTokens = remaining
    ..colorStops = result;
}

final RegExp _trailingZeros = RegExp(r'0+$');

String _formatFloat(double value, int decimals) {
  final text = formatFixed(value, decimals).replaceFirst(_trailingZeros, '');
  return text.endsWith('.') ? text.substring(0, text.length - 1) : text;
}

Token _makeDimensionOrPercentToken(int loc, ValueWithUnit term) {
  final text = _formatFloat(term.value, 2);
  return term.unit == '%'
      ? Token(kind: T.percentage, text: '$text%', loc: loc)
      : Token(kind: T.dimension, text: '$text${term.unit}', loc: loc, unitOffset: text.length);
}

Token _makePositionToken(int loc, List<ValueWithUnit> terms) {
  if (terms.length == 1) return _makeDimensionOrPercentToken(loc, terms[0]);
  return Token(kind: T.function, text: 'calc', loc: loc, children: [
    for (final (i, term) in terms.indexed) ...[
      if (i > 0) Token(kind: T.delimPlus, text: '+', loc: loc, whitespace: whitespaceBefore | whitespaceAfter),
      _makeDimensionOrPercentToken(loc, term),
    ],
  ]);
}

Token _makeColorToken(int loc, Color3 xyz, double a) {
  final (x, y, z) = xyz;
  // Interpolating between stops at the same position gives NaN, which Go
  // converts to 0 (on arm64).
  final alpha = a.isNaN ? 0 : (a * 255).round();
  final hex = tryToConvertToHexWithoutClipping(x, y, z, alpha);
  if (hex != null) {
    return Token(kind: T.hash, text: alpha == 255 ? hexPadded(hex >> 8, 6) : hexPadded(hex, 8), loc: loc);
  }
  const both = whitespaceBefore | whitespaceAfter;
  Token number(double value, int whitespace) =>
      Token(kind: T.number, text: _formatFloat(value, 3), loc: loc, whitespace: whitespace);
  return Token(kind: T.function, text: 'color', loc: loc, children: [
    Token(kind: T.ident, text: 'xyz', loc: loc, whitespace: whitespaceAfter),
    number(x, both),
    number(y, both),
    number(z, whitespaceBefore),
    if (a < 1) ...[
      Token(kind: T.delimSlash, text: '/', loc: loc, whitespace: both),
      number(a, whitespaceBefore),
    ],
  ]);
}

double _interpolateHues(double a, double b, double t, HueMethod hueMethod) {
  a /= 360;
  b /= 360;
  a -= a.floorToDouble();
  b -= b.floorToDouble();

  switch (hueMethod) {
    case HueMethod.shorterHue:
      final delta = b - a;
      if (delta > 0.5) a += 1;
      if (delta < -0.5) b += 1;

    case HueMethod.longerHue:
      final delta = b - a;
      if (delta > 0 && delta < 0.5) a += 1;
      if (delta > -0.5 && delta <= 0) b += 1;

    case HueMethod.increasingHue:
      if (b < a) b += 1;

    case HueMethod.decreasingHue:
      if (a < b) a += 1;
  }
  return _lerp(a, b, t) * 360;
}

Color3 _interpolateColors(Color3 a, Color3 b, ColorSpace colorSpace, HueMethod hueMethod, double t) {
  final v1 = _lerp(a.$2, b.$2, t);
  return switch (colorSpace) {
    ColorSpace.hsl || ColorSpace.hwb => (_interpolateHues(a.$1, b.$1, t, hueMethod), v1, _lerp(a.$3, b.$3, t)),
    ColorSpace.lch || ColorSpace.oklch => (_lerp(a.$1, b.$1, t), v1, _interpolateHues(a.$3, b.$3, t, hueMethod)),
    _ => (_lerp(a.$1, b.$1, t), v1, _lerp(a.$3, b.$3, t)),
  };
}

List<ValueWithUnit> _interpolatePositions(List<ValueWithUnit> a, List<ValueWithUnit> b, double t) {
  // By unit, in order.
  final result = <String, double>{};
  for (final term in a) {
    result[term.unit] = (-t + 1) * term.value + (result[term.unit] ?? 0);
  }
  for (final term in b) {
    result[term.unit] = t * term.value + (result[term.unit] ?? 0);
  }

  // Remove an extra zero value for neatness. We don't remove all of them
  // because it may be important to retain a single zero.
  if (result.length > 1) {
    final zero = result.entries.where((e) => e.value == 0).firstOrNull;
    if (zero != null) result.remove(zero.key);
  }
  return [for (final MapEntry(:key, :value) in result.entries) ValueWithUnit(key, value)];
}

/// [v] with [scale] applied to every component but the hue.
Color3 _scale(Color3 v, double Function(double) scale, ColorSpace colorSpace) => switch (colorSpace) {
      ColorSpace.hsl || ColorSpace.hwb => (v.$1, scale(v.$2), scale(v.$3)),
      ColorSpace.lch || ColorSpace.oklch => (scale(v.$1), scale(v.$2), v.$3),
      _ => (scale(v.$1), scale(v.$2), scale(v.$3)),
    };

Color3 _premultiply(Color3 v, double alpha, ColorSpace colorSpace) =>
    alpha < 1 ? _scale(v, (c) => c * alpha, colorSpace) : v;

Color3 _unpremultiply(Color3 v, double alpha, ColorSpace colorSpace) =>
    alpha > 0 && alpha < 1 ? _scale(v, (c) => c / alpha, colorSpace) : v;
