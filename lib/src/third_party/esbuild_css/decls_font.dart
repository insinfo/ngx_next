// Ported from esbuild v0.28.2 `internal/css_parser/css_decls_font.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

part of 'parser.dart';

extension FontParser on Parser {
  // Specification: https://drafts.csswg.org/css-fonts/#font-prop
  // [ <font-style> || <font-variant-css2> || <font-weight> || <font-stretch-css3> ]? <font-size> [ / <line-height> ]? <font-family>
  List<Token> mangleFont(List<Token> tokens) {
    final result = <Token>[];

    // Scan up to the font size.
    var pos = 0;
    for (; pos < tokens.length; pos++) {
      final token = tokens[pos];
      if (isFontSize(token)) break;

      switch (token.kind) {
        case T.ident:
          switch (token.text.toLowerCase()) {
            case 'normal':
              // "All subproperties of the font property are first reset to
              // their initial values", so "normal" doesn't do anything and
              // these tokens are dropped to save space.
              continue;

            // <font-style>
            case 'italic':
              break;
            case 'oblique':
              if (pos + 1 < tokens.length && tokens[pos + 1].isAngle) {
                result
                  ..add(token)
                  ..add(tokens[pos + 1]);
                pos++;
                continue;
              }

            // <font-variant-css2>
            case 'small-caps':
              break;

            // <font-weight>
            case 'bold' || 'bolder' || 'lighter':
              result.add(mangleFontWeight(token));
              continue;

            // <font-stretch-css3>
            case 'ultra-condensed' ||
                  'extra-condensed' ||
                  'condensed' ||
                  'semi-condensed' ||
                  'semi-expanded' ||
                  'expanded' ||
                  'extra-expanded' ||
                  'ultra-expanded':
              break;

            default:
              // All other tokens are unrecognized, so we bail if we hit one.
              return tokens;
          }
          result.add(token);

        case T.number:
          // "Only values greater than or equal to 1, and less than or equal
          // to 1000, are valid, and all other values are invalid."
          final value = parseGoFloat(token.text);
          if (value == null || value < 1 || value > 1000) return tokens;
          result.add(token);

        default:
          // All other tokens are unrecognized, so we bail if we hit one.
          return tokens;
      }
    }

    // <font-size>
    if (pos == tokens.length) return tokens;
    result.add(tokens[pos]);
    pos++;

    // / <line-height>
    if (pos < tokens.length && tokens[pos].kind == T.delimSlash) {
      if (pos + 1 == tokens.length) return tokens;
      result
        ..add(tokens[pos])
        ..add(tokens[pos + 1]);
      pos += 2;

      // Remove the whitespace around the "/" character.
      if (minifyWhitespace) {
        final n = result.length;
        result[n - 3] = result[n - 3]
            .withWhitespace(result[n - 3].whitespace & ~whitespaceAfter);
        result[n - 2] = result[n - 2].withWhitespace(0);
        result[n - 1] = result[n - 1]
            .withWhitespace(result[n - 1].whitespace & ~whitespaceBefore);
      }
    }

    // <font-family>
    final family = mangleFontFamily(tokens.sublist(pos));
    if (family != null) {
      if (result.isNotEmpty &&
          family.isNotEmpty &&
          family[0].kind != T.string) {
        family[0] =
            family[0].withWhitespace(family[0].whitespace | whitespaceBefore);
      }
      return result..addAll(family);
    }
    return tokens;
  }
}

const Set<String> fontSizeKeywords = {
  // <absolute-size>: https://drafts.csswg.org/css-fonts/#valdef-font-size-absolute-size
  'xx-small', 'x-small', 'small', 'medium', 'large', 'x-large', 'xx-large', //
  'xxx-large',

  // <relative-size>: https://drafts.csswg.org/css-fonts/#valdef-font-size-relative-size
  'larger', 'smaller',
};

// Specification: https://drafts.csswg.org/css-fonts/#font-size-prop
bool isFontSize(Token token) {
  // <length-percentage>
  if (token.kind == T.dimension || token.kind == T.percentage) return true;

  // <absolute-size> or <relative-size>
  if (token.kind == T.ident) {
    return fontSizeKeywords.contains(token.text.toLowerCase());
  }

  return false;
}
