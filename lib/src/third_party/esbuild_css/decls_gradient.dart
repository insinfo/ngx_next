// Ported from esbuild v0.28.2 `internal/css_parser/css_decls_gradient.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.
//
// Only the minification paths are ported. TODO(styles): lowering for
// targets without GradientMidpoints, ColorFunctions, GradientInterpolation
// or GradientDoublePosition is not ported (esbuild's
// `removeColorInterpolation`, `tryToParseColorStops`, `tryToExpandGradient`,
// `switchToSinglePositions` and their interpolation helpers); every feature
// is supported here.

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

    // TODO(styles): lowering for targets without GradientMidpoints,
    // ColorFunctions or GradientInterpolation is not ported (esbuild expands
    // the gradient here); `didExpand` is always false.
    const didExpand = false;

    // Lower all colors in the gradient stop.
    for (final stop in gradient.colorStops) {
      stop.color = lowerAndMinifyColor(stop.color, wouldClipColor);
    }

    // TODO(styles): lowering for targets without GradientDoublePosition is
    // not ported (esbuild's `switchToSinglePositions`).
    if (minifySyntax) {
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
