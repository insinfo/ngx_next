// Ported from esbuild v0.28.2 `internal/css_parser/css_decls_color.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

part of 'parser.dart';

// These names are shorter than their hex codes.
const Map<int, String> shortColorName = {
  0x000080ff: 'navy',
  0x008000ff: 'green',
  0x008080ff: 'teal',
  0x4b0082ff: 'indigo',
  0x800000ff: 'maroon',
  0x800080ff: 'purple',
  0x808000ff: 'olive',
  0x808080ff: 'gray',
  0xa0522dff: 'sienna',
  0xa52a2aff: 'brown',
  0xc0c0c0ff: 'silver',
  0xcd853fff: 'peru',
  0xd2b48cff: 'tan',
  0xda70d6ff: 'orchid',
  0xdda0ddff: 'plum',
  0xee82eeff: 'violet',
  0xf0e68cff: 'khaki',
  0xf0ffffff: 'azure',
  0xf5deb3ff: 'wheat',
  0xf5f5dcff: 'beige',
  0xfa8072ff: 'salmon',
  0xfaf0e6ff: 'linen',
  0xff0000ff: 'red',
  0xff6347ff: 'tomato',
  0xff7f50ff: 'coral',
  0xffa500ff: 'orange',
  0xffc0cbff: 'pink',
  0xffd700ff: 'gold',
  0xffe4c4ff: 'bisque',
  0xfffafaff: 'snow',
  0xfffff0ff: 'ivory',
};

/// Named colors (lowercase) to 0xRRGGBBAA.
const Map<String, int> colorNameToHex = {
  'black': 0x000000ff,
  'silver': 0xc0c0c0ff,
  'gray': 0x808080ff,
  'white': 0xffffffff,
  'maroon': 0x800000ff,
  'red': 0xff0000ff,
  'purple': 0x800080ff,
  'fuchsia': 0xff00ffff,
  'green': 0x008000ff,
  'lime': 0x00ff00ff,
  'olive': 0x808000ff,
  'yellow': 0xffff00ff,
  'navy': 0x000080ff,
  'blue': 0x0000ffff,
  'teal': 0x008080ff,
  'aqua': 0x00ffffff,
  'orange': 0xffa500ff,
  'aliceblue': 0xf0f8ffff,
  'antiquewhite': 0xfaebd7ff,
  'aquamarine': 0x7fffd4ff,
  'azure': 0xf0ffffff,
  'beige': 0xf5f5dcff,
  'bisque': 0xffe4c4ff,
  'blanchedalmond': 0xffebcdff,
  'blueviolet': 0x8a2be2ff,
  'brown': 0xa52a2aff,
  'burlywood': 0xdeb887ff,
  'cadetblue': 0x5f9ea0ff,
  'chartreuse': 0x7fff00ff,
  'chocolate': 0xd2691eff,
  'coral': 0xff7f50ff,
  'cornflowerblue': 0x6495edff,
  'cornsilk': 0xfff8dcff,
  'crimson': 0xdc143cff,
  'cyan': 0x00ffffff,
  'darkblue': 0x00008bff,
  'darkcyan': 0x008b8bff,
  'darkgoldenrod': 0xb8860bff,
  'darkgray': 0xa9a9a9ff,
  'darkgreen': 0x006400ff,
  'darkgrey': 0xa9a9a9ff,
  'darkkhaki': 0xbdb76bff,
  'darkmagenta': 0x8b008bff,
  'darkolivegreen': 0x556b2fff,
  'darkorange': 0xff8c00ff,
  'darkorchid': 0x9932ccff,
  'darkred': 0x8b0000ff,
  'darksalmon': 0xe9967aff,
  'darkseagreen': 0x8fbc8fff,
  'darkslateblue': 0x483d8bff,
  'darkslategray': 0x2f4f4fff,
  'darkslategrey': 0x2f4f4fff,
  'darkturquoise': 0x00ced1ff,
  'darkviolet': 0x9400d3ff,
  'deeppink': 0xff1493ff,
  'deepskyblue': 0x00bfffff,
  'dimgray': 0x696969ff,
  'dimgrey': 0x696969ff,
  'dodgerblue': 0x1e90ffff,
  'firebrick': 0xb22222ff,
  'floralwhite': 0xfffaf0ff,
  'forestgreen': 0x228b22ff,
  'gainsboro': 0xdcdcdcff,
  'ghostwhite': 0xf8f8ffff,
  'gold': 0xffd700ff,
  'goldenrod': 0xdaa520ff,
  'greenyellow': 0xadff2fff,
  'grey': 0x808080ff,
  'honeydew': 0xf0fff0ff,
  'hotpink': 0xff69b4ff,
  'indianred': 0xcd5c5cff,
  'indigo': 0x4b0082ff,
  'ivory': 0xfffff0ff,
  'khaki': 0xf0e68cff,
  'lavender': 0xe6e6faff,
  'lavenderblush': 0xfff0f5ff,
  'lawngreen': 0x7cfc00ff,
  'lemonchiffon': 0xfffacdff,
  'lightblue': 0xadd8e6ff,
  'lightcoral': 0xf08080ff,
  'lightcyan': 0xe0ffffff,
  'lightgoldenrodyellow': 0xfafad2ff,
  'lightgray': 0xd3d3d3ff,
  'lightgreen': 0x90ee90ff,
  'lightgrey': 0xd3d3d3ff,
  'lightpink': 0xffb6c1ff,
  'lightsalmon': 0xffa07aff,
  'lightseagreen': 0x20b2aaff,
  'lightskyblue': 0x87cefaff,
  'lightslategray': 0x778899ff,
  'lightslategrey': 0x778899ff,
  'lightsteelblue': 0xb0c4deff,
  'lightyellow': 0xffffe0ff,
  'limegreen': 0x32cd32ff,
  'linen': 0xfaf0e6ff,
  'magenta': 0xff00ffff,
  'mediumaquamarine': 0x66cdaaff,
  'mediumblue': 0x0000cdff,
  'mediumorchid': 0xba55d3ff,
  'mediumpurple': 0x9370dbff,
  'mediumseagreen': 0x3cb371ff,
  'mediumslateblue': 0x7b68eeff,
  'mediumspringgreen': 0x00fa9aff,
  'mediumturquoise': 0x48d1ccff,
  'mediumvioletred': 0xc71585ff,
  'midnightblue': 0x191970ff,
  'mintcream': 0xf5fffaff,
  'mistyrose': 0xffe4e1ff,
  'moccasin': 0xffe4b5ff,
  'navajowhite': 0xffdeadff,
  'oldlace': 0xfdf5e6ff,
  'olivedrab': 0x6b8e23ff,
  'orangered': 0xff4500ff,
  'orchid': 0xda70d6ff,
  'palegoldenrod': 0xeee8aaff,
  'palegreen': 0x98fb98ff,
  'paleturquoise': 0xafeeeeff,
  'palevioletred': 0xdb7093ff,
  'papayawhip': 0xffefd5ff,
  'peachpuff': 0xffdab9ff,
  'peru': 0xcd853fff,
  'pink': 0xffc0cbff,
  'plum': 0xdda0ddff,
  'powderblue': 0xb0e0e6ff,
  'rosybrown': 0xbc8f8fff,
  'royalblue': 0x4169e1ff,
  'saddlebrown': 0x8b4513ff,
  'salmon': 0xfa8072ff,
  'sandybrown': 0xf4a460ff,
  'seagreen': 0x2e8b57ff,
  'seashell': 0xfff5eeff,
  'sienna': 0xa0522dff,
  'skyblue': 0x87ceebff,
  'slateblue': 0x6a5acdff,
  'slategray': 0x708090ff,
  'slategrey': 0x708090ff,
  'snow': 0xfffafaff,
  'springgreen': 0x00ff7fff,
  'steelblue': 0x4682b4ff,
  'tan': 0xd2b48cff,
  'thistle': 0xd8bfd8ff,
  'tomato': 0xff6347ff,
  'turquoise': 0x40e0d0ff,
  'violet': 0xee82eeff,
  'wheat': 0xf5deb3ff,
  'whitesmoke': 0xf5f5f5ff,
  'yellowgreen': 0x9acd32ff,
  'rebeccapurple': 0x663399ff,
};

/// Parses hex digits like Go's `parseHex` (32-bit, wrapping).
int? parseHex(String text) {
  var hex = 0;
  for (var i = 0; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    hex = (hex << 4) & 0xFFFFFFFF;
    if (c >= 0x30 && c <= 0x39) {
      hex |= c - 0x30;
    } else if (c >= 0x61 && c <= 0x66) {
      hex |= c - (0x61 - 10);
    } else if (c >= 0x41 && c <= 0x46) {
      hex |= c - (0x41 - 10);
    } else {
      return null;
    }
  }
  return hex;
}

/// 0xAABBCCDD => 0xABCD
int compactHex(int v) => ((v & 0x0FF00000) >> 12) | ((v & 0x00000FF0) >> 4);

/// 0xABCD => 0xAABBCCDD
int expandHex(int v) =>
    (((v & 0xF000) << 16) |
        ((v & 0xFF00) << 12) |
        ((v & 0x0FF0) << 8) |
        ((v & 0x00FF) << 4) |
        (v & 0x000F)) &
    0xFFFFFFFF;

int hexR(int v) => v >> 24;
int hexG(int v) => (v >> 16) & 255;
int hexB(int v) => (v >> 8) & 255;
int hexA(int v) => v & 255;

String floatToStringForColor(double a) {
  var text = formatFixed(a, 3);
  while (text.codeUnitAt(text.length - 1) == 0x30) {
    text = text.substring(0, text.length - 1);
  }
  if (text.codeUnitAt(text.length - 1) == 0x2E) {
    text = text.substring(0, text.length - 1);
  }
  return text;
}

double? degreesForAngle(Token token) {
  switch (token.kind) {
    case T.number:
      return parseGoFloat(token.text);

    case T.dimension:
      final value = parseGoFloat(token.dimensionValue);
      if (value != null) {
        switch (token.dimensionUnit) {
          case 'deg':
            return value;
          case 'grad':
            return value * (360.0 / 400.0);
          case 'rad':
            return value * (180.0 / goPi);
          case 'turn':
            return value * 360.0;
        }
      }
  }
  return null;
}

Token lowerAlphaPercentageToNumber(Token token) {
  if (token.kind == T.percentage) {
    final value = parseGoFloat(token.text.substring(0, token.text.length - 1));
    if (value != null) {
      return token.copyWith(
          kind: T.number, text: floatToStringForColor(value / 100.0));
    }
  }
  return token;
}

/// A token that is absent (esbuild's zero `css_ast.Token{}`).
const Token _absentToken = Token(kind: 0);

/// esbuild `parsedColor`.
final class ParsedColor {
  const ParsedColor({
    this.x = 0,
    this.y = 0,
    this.z = 0,
    required this.hex,
    this.hasColorSpace = false,
  });

  // The color if [hasColorSpace].
  final double x;
  final double y;
  final double z;

  /// Color and alpha without a color space, only alpha with one.
  final int hex;
  final bool hasColorSpace;
}

extension ColorParser on Parser {
  /// Converts newer color syntax to older color syntax for older browsers,
  /// and minifies colors.
  Token lowerAndMinifyColor(Token token, BoolRef? wouldClipColor) {
    final text = token.text;
    switch (token.kind) {
      case T.hash:
        if (options.lowers(CssFeature.hexRgba) && (text.length == 4 || text.length == 8)) {
          // "#1234" => "rgba(1, 2, 3, 0.004)"
          // "#12345678" => "rgba(18, 52, 86, 0.47)"
          final hex = parseHex(text);
          if (hex != null) {
            return tryToGenerateColor(token, ParsedColor(hex: text.length == 4 ? expandHex(hex) : hex), null);
          }
        }

      case T.ident:
        if (options.lowers(CssFeature.rebeccaPurple) && equalFold(text, 'rebeccapurple')) {
          token = token.copyWith(kind: T.hash, text: '663399');
        }

      case T.function:
        switch (text.toLowerCase()) {
          case 'rgb' || 'rgba' || 'hsl' || 'hsla':
            if (options.lowers(CssFeature.modernRgbHsl)) token = _lowerModernRgbHsl(token);

          case 'hwb':
            if (options.lowers(CssFeature.hwb)) {
              final color = parseColor(token);
              if (color != null) return tryToGenerateColor(token, color, wouldClipColor);
            }

          case 'color' || 'lab' || 'lch' || 'oklab' || 'oklch':
            if (options.lowers(CssFeature.colorFunctions)) {
              final color = parseColor(token);
              if (color != null) return tryToGenerateColor(token, color, wouldClipColor);
            }
        }
    }

    // When minifying, try to parse the color and print it back out. This
    // minifies the color because we always print it out using the shortest
    // encoding.
    if (minifySyntax) {
      final color = parseColor(token);
      if (color != null) {
        token = tryToGenerateColor(token, color, wouldClipColor);
      }
    }

    return token;
  }

  Token _lowerModernRgbHsl(Token token) {
    final text = token.text;
    var args = List.of(token.children!);
    var removeAlpha = false;
    var addAlpha = false;

    // "hsl(1deg, 2%, 3%)" => "hsl(1, 2%, 3%)"
    if ((text == 'hsl' || text == 'hsla') && args.isNotEmpty) {
      final degrees = degreesForAngle(args[0]);
      if (degrees != null) args[0] = args[0].copyWith(kind: T.number, text: floatToStringForColor(degrees));
    }

    // These check for "isNumeric" to reject "var()" since a single "var()"
    // can substitute for multiple tokens and that messes up pattern matching.
    bool numeric(int i) => T.isNumeric(args[i].kind);
    bool comma(int i) => args[i].kind == T.comma;
    final separator = commaToken(token.loc);
    switch (args.length) {
      case 3:
        // "rgba(1 2 3)" => "rgb(1, 2, 3)"
        // "hsla(1 2% 3%)" => "hsl(1, 2%, 3%)"
        if (numeric(0) && numeric(1) && numeric(2)) {
          removeAlpha = true;
          args = [args[0].withWhitespace(0), separator, args[1].withWhitespace(0), separator, args[2]];
        }

      case 5:
        // "rgba(1, 2, 3)" => "rgb(1, 2, 3)"
        // "hsla(1, 2%, 3%)" => "hsl(1%, 2%, 3%)"
        if (numeric(0) && comma(1) && numeric(2) && comma(3) && numeric(4)) {
          removeAlpha = true;
        } else if (numeric(0) && numeric(1) && numeric(2) && args[3].kind == T.delimSlash && numeric(4)) {
          // "rgb(1 2 3 / 4%)" => "rgba(1, 2, 3, 0.04)"
          // "hsl(1 2% 3% / 4%)" => "hsla(1, 2%, 3%, 0.04)"
          addAlpha = true;
          args = [
            args[0].withWhitespace(0),
            separator,
            args[1].withWhitespace(0),
            separator,
            args[2].withWhitespace(0),
            separator,
            lowerAlphaPercentageToNumber(args[4]),
          ];
        }

      case 7:
        // "rgb(1%, 2%, 3%, 4%)" => "rgba(1%, 2%, 3%, 0.04)"
        // "hsl(1, 2%, 3%, 4%)" => "hsla(1, 2%, 3%, 0.04)"
        if (numeric(0) && comma(1) && numeric(2) && comma(3) && numeric(4) && comma(5) && numeric(6)) {
          addAlpha = true;
          args[6] = lowerAlphaPercentageToNumber(args[6]);
        }
    }

    final name = switch (text.toLowerCase()) {
      'rgba' when removeAlpha => 'rgb',
      'hsla' when removeAlpha => 'hsl',
      'rgb' when addAlpha => 'rgba',
      'hsl' when addAlpha => 'hsla',
      _ => text,
    };
    return token.copyWith(text: name, children: args);
  }

  Token tryToGenerateColor(
      Token token, ParsedColor color, BoolRef? wouldClipColor) {
    // Note: Do NOT remove color information from fully transparent colors.
    // Safari behaves differently than other browsers for color interpolation:
    // https://css-tricks.com/thing-know-gradients-transparent-black/

    // Attempt to convert other color spaces to sRGB, and only continue if
    // the result (rounded to the nearest byte) will be in the 0-to-1 range.
    int hex;
    if (!color.hasColorSpace) {
      hex = color.hex;
    } else {
      final result = tryToConvertToHexWithoutClipping(
          color.x, color.y, color.z, color.hex);
      if (result != null) {
        hex = result;
      } else if (wouldClipColor != null) {
        wouldClipColor.value = true;
        return token;
      } else {
        final (r, g, b) = gamutMappingXyzToSrgb(color.x, color.y, color.z);
        hex = packRGBA(r, g, b, color.hex);
      }
    }

    if (hexA(hex) == 255) {
      final name = shortColorName[hex];
      if (name != null && minifySyntax) {
        return token.copyWith(kind: T.ident, text: name, children: null);
      }
      hex >>= 8;
      final compact = compactHex(hex);
      final text = minifySyntax && hex == expandHex(compact)
          ? hexPadded(compact, 3)
          : hexPadded(hex, 6);
      return token.copyWith(kind: T.hash, text: text, children: null);
    }

    if (options.lowers(CssFeature.hexRgba)) {
      final separator = commaToken(token.loc);
      Token number(String text) => Token(kind: T.number, text: text, loc: token.loc);
      final index = hexA(hex) * 4;
      return token.copyWith(kind: T.function, text: 'rgba', children: [
        number('${hexR(hex)}'),
        separator,
        number('${hexG(hex)}'),
        separator,
        number('${hexB(hex)}'),
        separator,
        number(_alphaFractionTable.substring(index, index + 4).trimRight()),
      ]);
    }
    final compact = compactHex(hex);
    final text = minifySyntax && hex == expandHex(compact)
        ? hexPadded(compact, 4)
        : hexPadded(hex, 8);
    return token.copyWith(kind: T.hash, text: text, children: null);
  }
}

// Every four characters in this table is the fraction for that index.
const String _alphaFractionTable = ''
    '0   .004.008.01 .016.02 .024.027.03 .035.04 .043.047.05 .055.06 '
    '.063.067.07 .075.08 .082.086.09 .094.098.1  .106.11 .114.118.12 '
    '.125.13 .133.137.14 .145.15 .153.157.16 .165.17 .173.176.18 .184'
    '.19 .192.196.2  .204.208.21 .216.22 .224.227.23 .235.24 .243.247'
    '.25 .255.26 .263.267.27 .275.28 .282.286.29 .294.298.3  .306.31 '
    '.314.318.32 .325.33 .333.337.34 .345.35 .353.357.36 .365.37 .373'
    '.376.38 .384.39 .392.396.4  .404.408.41 .416.42 .424.427.43 .435'
    '.44 .443.447.45 .455.46 .463.467.47 .475.48 .482.486.49 .494.498'
    '.5  .506.51 .514.518.52 .525.53 .533.537.54 .545.55 .553.557.56 '
    '.565.57 .573.576.58 .584.59 .592.596.6  .604.608.61 .616.62 .624'
    '.627.63 .635.64 .643.647.65 .655.66 .663.667.67 .675.68 .682.686'
    '.69 .694.698.7  .706.71 .714.718.72 .725.73 .733.737.74 .745.75 '
    '.753.757.76 .765.77 .773.776.78 .784.79 .792.796.8  .804.808.81 '
    '.816.82 .824.827.83 .835.84 .843.847.85 .855.86 .863.867.87 .875'
    '.88 .882.886.89 .894.898.9  .906.91 .914.918.92 .925.93 .933.937'
    '.94 .945.95 .953.957.96 .965.97 .973.976.98 .984.99 .992.9961   ';

bool looksLikeColor(Token token) {
  switch (token.kind) {
    case T.ident:
      if (colorNameToHex.containsKey(token.text.toLowerCase())) return true;

    case T.hash:
      switch (token.text.length) {
        case 3 || 4 || 6 || 8:
          if (parseHex(token.text) != null) return true;
      }

    case T.function:
      switch (token.text.toLowerCase()) {
        case 'color-mix' ||
              'color' ||
              'hsl' ||
              'hsla' ||
              'hwb' ||
              'lab' ||
              'lch' ||
              'oklab' ||
              'oklch' ||
              'rgb' ||
              'rgba':
          return true;
      }
  }

  return false;
}

ParsedColor? parseColor(Token token) {
  final text = token.text;

  switch (token.kind) {
    case T.ident:
      final hex = colorNameToHex[text.toLowerCase()];
      if (hex != null) return ParsedColor(hex: hex);

    case T.hash:
      switch (text.length) {
        case 3:
          // "#123"
          final hex = parseHex(text);
          if (hex != null) {
            return ParsedColor(
                hex: ((expandHex(hex) << 8) | 0xFF) & 0xFFFFFFFF);
          }

        case 4:
          // "#1234"
          final hex = parseHex(text);
          if (hex != null) return ParsedColor(hex: expandHex(hex));

        case 6:
          // "#112233"
          final hex = parseHex(text);
          if (hex != null) {
            return ParsedColor(hex: ((hex << 8) | 0xFF) & 0xFFFFFFFF);
          }

        case 8:
          // "#11223344"
          final hex = parseHex(text);
          if (hex != null) return ParsedColor(hex: hex);
      }

    case T.function:
      final lowerText = text.toLowerCase();
      switch (lowerText) {
        case 'rgb' || 'rgba':
          final args = token.children!;
          var r = _absentToken;
          var g = _absentToken;
          var b = _absentToken;
          var a = _absentToken;

          switch (args.length) {
            case 3:
              // "rgb(1 2 3)"
              r = args[0];
              g = args[1];
              b = args[2];

            case 5:
              // "rgba(1, 2, 3)"
              if (args[1].kind == T.comma && args[3].kind == T.comma) {
                r = args[0];
                g = args[2];
                b = args[4];
                break;
              }

              // "rgb(1 2 3 / 4%)"
              if (args[3].kind == T.delimSlash) {
                r = args[0];
                g = args[1];
                b = args[2];
                a = args[4];
              }

            case 7:
              // "rgb(1%, 2%, 3%, 4%)"
              if (args[1].kind == T.comma &&
                  args[3].kind == T.comma &&
                  args[5].kind == T.comma) {
                r = args[0];
                g = args[2];
                b = args[4];
                a = args[6];
              }
          }

          final rb = parseColorByte(r, 1);
          if (rb != null) {
            final gb = parseColorByte(g, 1);
            if (gb != null) {
              final bb = parseColorByte(b, 1);
              if (bb != null) {
                final ab = parseAlphaByte(a);
                if (ab != null) {
                  return ParsedColor(
                      hex: ((rb << 24) | (gb << 16) | (bb << 8) | ab) &
                          0xFFFFFFFF);
                }
              }
            }
          }

        case 'hsl' || 'hsla':
          final args = token.children!;
          var h = _absentToken;
          var s = _absentToken;
          var l = _absentToken;
          var a = _absentToken;

          switch (args.length) {
            case 3:
              // "hsl(1 2 3)"
              h = args[0];
              s = args[1];
              l = args[2];

            case 5:
              // "hsla(1, 2, 3)"
              if (args[1].kind == T.comma && args[3].kind == T.comma) {
                h = args[0];
                s = args[2];
                l = args[4];
                break;
              }

              // "hsl(1 2 3 / 4%)"
              if (args[3].kind == T.delimSlash) {
                h = args[0];
                s = args[1];
                l = args[2];
                a = args[4];
              }

            case 7:
              // "hsl(1%, 2%, 3%, 4%)"
              if (args[1].kind == T.comma &&
                  args[3].kind == T.comma &&
                  args[5].kind == T.comma) {
                h = args[0];
                s = args[2];
                l = args[4];
                a = args[6];
              }
          }

          // HSL => RGB
          final hd = degreesForAngle(h);
          if (hd != null) {
            final sf = s.clampedFractionForPercentage();
            if (sf != null) {
              final lf = l.clampedFractionForPercentage();
              if (lf != null) {
                final ab = parseAlphaByte(a);
                if (ab != null) {
                  final (r, g, b) = hslToRgb(hd, sf, lf);
                  return ParsedColor(hex: packRGBA(r, g, b, ab));
                }
              }
            }
          }

        case 'hwb':
          final args = token.children!;
          var h = _absentToken;
          var s = _absentToken;
          var l = _absentToken;
          var a = _absentToken;

          switch (args.length) {
            case 3:
              // "hwb(1 2 3)"
              h = args[0];
              s = args[1];
              l = args[2];

            case 5:
              // "hwb(1 2 3 / 4%)"
              if (args[3].kind == T.delimSlash) {
                h = args[0];
                s = args[1];
                l = args[2];
                a = args[4];
              }
          }

          // HWB => RGB
          final hd = degreesForAngle(h);
          if (hd != null) {
            final white = s.clampedFractionForPercentage();
            if (white != null) {
              final black = l.clampedFractionForPercentage();
              if (black != null) {
                final ab = parseAlphaByte(a);
                if (ab != null) {
                  final (r, g, b) = hwbToRgb(hd, white, black);
                  return ParsedColor(hex: packRGBA(r, g, b, ab));
                }
              }
            }
          }

        case 'color':
          final args = token.children!;
          var colorSpace = _absentToken;
          var alpha = _absentToken;

          switch (args.length) {
            case 4:
              // "color(xyz 1 2 3)"
              colorSpace = args[0];

            case 6:
              // "color(xyz 1 2 3 / 50%)"
              if (args[4].kind == T.delimSlash) {
                colorSpace = args[0];
                alpha = args[5];
              }
          }

          if (colorSpace.kind == T.ident) {
            final v0 = args[1].numberOrFractionForPercentage(1, 0);
            if (v0 != null) {
              final v1 = args[2].numberOrFractionForPercentage(1, 0);
              if (v1 != null) {
                final v2 = args[3].numberOrFractionForPercentage(1, 0);
                if (v2 != null) {
                  final a = parseAlphaByte(alpha);
                  if (a != null) {
                    switch (colorSpace.text.toLowerCase()) {
                      case 'a98-rgb':
                        final (r, g, b) = linA98rgb(v0, v1, v2);
                        final (x, y, z) = linA98rgbToXyz(r, g, b);
                        return ParsedColor(
                            hasColorSpace: true, x: x, y: y, z: z, hex: a);

                      case 'display-p3':
                        final (r, g, b) = linP3(v0, v1, v2);
                        final (x, y, z) = linP3ToXyz(r, g, b);
                        return ParsedColor(
                            hasColorSpace: true, x: x, y: y, z: z, hex: a);

                      case 'prophoto-rgb':
                        final (r, g, b) = linProphoto(v0, v1, v2);
                        final (x0, y0, z0) = linProphotoToXyz(r, g, b);
                        final (x, y, z) = d50ToD65(x0, y0, z0);
                        return ParsedColor(
                            hasColorSpace: true, x: x, y: y, z: z, hex: a);

                      case 'rec2020':
                        final (r, g, b) = lin2020(v0, v1, v2);
                        final (x, y, z) = lin2020ToXyz(r, g, b);
                        return ParsedColor(
                            hasColorSpace: true, x: x, y: y, z: z, hex: a);

                      case 'srgb':
                        final (r, g, b) = linSrgb(v0, v1, v2);
                        final (x, y, z) = linSrgbToXyz(r, g, b);
                        return ParsedColor(
                            hasColorSpace: true, x: x, y: y, z: z, hex: a);

                      case 'srgb-linear':
                        final (x, y, z) = linSrgbToXyz(v0, v1, v2);
                        return ParsedColor(
                            hasColorSpace: true, x: x, y: y, z: z, hex: a);

                      case 'xyz' || 'xyz-d65':
                        return ParsedColor(
                            hasColorSpace: true, x: v0, y: v1, z: v2, hex: a);

                      case 'xyz-d50':
                        final (x, y, z) = d50ToD65(v0, v1, v2);
                        return ParsedColor(
                            hasColorSpace: true, x: x, y: y, z: z, hex: a);
                    }
                  }
                }
              }
            }
          }

        case 'lab' || 'lch' || 'oklab' || 'oklch':
          final args = token.children!;
          var t0 = _absentToken;
          var t1 = _absentToken;
          var t2 = _absentToken;
          var alpha = _absentToken;

          switch (args.length) {
            case 3:
              // "lab(1 2 3)"
              t0 = args[0];
              t1 = args[1];
              t2 = args[2];

            case 5:
              // "lab(1 2 3 / 50%)"
              if (args[3].kind == T.delimSlash) {
                t0 = args[0];
                t1 = args[1];
                t2 = args[2];
                alpha = args[4];
              }
          }

          if (t0.kind != 0) {
            final a = parseAlphaByte(alpha);
            if (a != null) {
              switch (lowerText) {
                case 'lab':
                  final v0 = t0.numberOrFractionForPercentage(100, 0);
                  if (v0 != null) {
                    final v1 = t1.numberOrFractionForPercentage(
                        125, allowAnyPercentage);
                    if (v1 != null) {
                      final v2 = t2.numberOrFractionForPercentage(
                          125, allowAnyPercentage);
                      if (v2 != null) {
                        final (x0, y0, z0) = labToXyz(v0, v1, v2);
                        final (x, y, z) = d50ToD65(x0, y0, z0);
                        return ParsedColor(
                            hasColorSpace: true, x: x, y: y, z: z, hex: a);
                      }
                    }
                  }

                case 'lch':
                  final v0 = t0.numberOrFractionForPercentage(100, 0);
                  if (v0 != null) {
                    final v1 = t1.numberOrFractionForPercentage(
                        125, allowPercentageAbove100);
                    if (v1 != null) {
                      final v2 = degreesForAngle(t2);
                      if (v2 != null) {
                        final (l, aa, bb) = lchToLab(v0, v1, v2);
                        final (x0, y0, z0) = labToXyz(l, aa, bb);
                        final (x, y, z) = d50ToD65(x0, y0, z0);
                        return ParsedColor(
                            hasColorSpace: true, x: x, y: y, z: z, hex: a);
                      }
                    }
                  }

                case 'oklab':
                  final v0 = t0.numberOrFractionForPercentage(1, 0);
                  if (v0 != null) {
                    final v1 = t1.numberOrFractionForPercentage(
                        0.4, allowAnyPercentage);
                    if (v1 != null) {
                      final v2 = t2.numberOrFractionForPercentage(
                          0.4, allowAnyPercentage);
                      if (v2 != null) {
                        final (x, y, z) = oklabToXyz(v0, v1, v2);
                        return ParsedColor(
                            hasColorSpace: true, x: x, y: y, z: z, hex: a);
                      }
                    }
                  }

                case 'oklch':
                  final v0 = t0.numberOrFractionForPercentage(1, 0);
                  if (v0 != null) {
                    final v1 = t1.numberOrFractionForPercentage(
                        0.4, allowPercentageAbove100);
                    if (v1 != null) {
                      final v2 = degreesForAngle(t2);
                      if (v2 != null) {
                        final (l, aa, bb) = oklchToOklab(v0, v1, v2);
                        final (x, y, z) = oklabToXyz(l, aa, bb);
                        return ParsedColor(
                            hasColorSpace: true, x: x, y: y, z: z, hex: a);
                      }
                    }
                  }
              }
            }
          }
      }
  }

  return null;
}

/// Reference: https://drafts.csswg.org/css-color/#hwb-to-rgb
Color3 hwbToRgb(double hue, double white, double black) {
  if (white + black >= 1) {
    final gray = white / (white + black);
    return (gray, gray, gray);
  }
  final delta = -(white + black) + 1;
  var (r, g, b) = hslToRgb(hue, 1, 0.5);
  r = delta * r + white;
  g = delta * g + white;
  b = delta * b + white;
  return (r, g, b);
}

/// Reference: https://drafts.csswg.org/css-color/#hsl-to-rgb
Color3 hslToRgb(double hue, double sat, double light) {
  hue = hue / 360.0;
  double t2;
  if (light <= 0.5) {
    t2 = (sat + 1) * light;
  } else {
    t2 = light + sat - light * sat;
  }
  final t1 = light * 2 - t2;
  final r = hueToRgb(t1, t2, hue + 1.0 / 3.0);
  final g = hueToRgb(t1, t2, hue);
  final b = hueToRgb(t1, t2, hue - 1.0 / 3.0);
  return (r, g, b);
}

double hueToRgb(double t1, double t2, double hue) {
  hue = hue - hue.floorToDouble();
  hue = hue * 6;
  double f;
  if (hue < 1) {
    f = _lerp(t1, t2, hue);
  } else if (hue < 3) {
    f = t2;
  } else if (hue < 4) {
    f = _lerp(t1, t2, -hue + 4);
  } else {
    f = t1;
  }
  return f;
}

/// esbuild `helpers.Lerp`.
double _lerp(double a, double b, double t) => (b - a) * t + a;

int packRGBA(double rf, double gf, double bf, int a) {
  final r = floatToByte(rf);
  final g = floatToByte(gf);
  final b = floatToByte(bf);
  return ((r << 24) | (g << 16) | (b << 8) | a) & 0xFFFFFFFF;
}

/// Go `int(math.Round(f))` clamped to a byte. Go's float-to-int conversion
/// of NaN or out-of-range values is platform-specific; this follows arm64
/// (saturating, NaN to 0), which the clamp makes 0 or 255.
int _roundToByte(double f) {
  final rounded = f.roundToDouble();
  if (rounded.isNaN || rounded < 0) return 0;
  if (rounded > 255) return 255;
  return rounded.toInt();
}

int floatToByte(double f) => _roundToByte(f * 255);

int? parseAlphaByte(Token token) {
  if (token.kind == 0) return 255;
  return parseColorByte(token, 255);
}

int? parseColorByte(Token token, double scale) {
  switch (token.kind) {
    case T.number:
      final f = parseGoFloat(token.text);
      if (f != null) return _roundToByte(f * scale);

    case T.percentage:
      final f = parseGoFloat(token.percentageValue);
      if (f != null) return _roundToByte(f * (255.0 / 100.0));
  }
  return null;
}

int? tryToConvertToHexWithoutClipping(double x, double y, double z, int a) {
  final (lr, lg, lb) = xyzToLinSrgb(x, y, z);
  final (r, g, b) = gamSrgb(lr, lg, lb);
  if (r < -0.5 / 255 ||
      r > 255.5 / 255 ||
      g < -0.5 / 255 ||
      g > 255.5 / 255 ||
      b < -0.5 / 255 ||
      b > 255.5 / 255) {
    return null;
  }
  return packRGBA(r, g, b, a);
}
