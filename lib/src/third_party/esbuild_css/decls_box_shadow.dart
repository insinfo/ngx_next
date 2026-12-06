// Ported from esbuild v0.28.2 `internal/css_parser/css_decls_box_shadow.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

part of 'parser.dart';

extension BoxShadowParser on Parser {
  /// Mangles one shadow. [tokens] is a fresh list owned by the caller (esbuild
  /// works on a sub-slice of the declaration value in place).
  List<Token> lowerAndMangleBoxShadow(
      List<Token> tokens, BoolRef? wouldClipColor) {
    var insetCount = 0;
    var colorCount = 0;
    var numbersBegin = 0;
    var numbersCount = 0;
    var numbersDone = false;
    var foundUnexpectedToken = false;

    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      if (t.kind == T.number || t.kind == T.dimension) {
        // Track if we found a non-number in between two numbers.
        if (numbersDone) foundUnexpectedToken = true;
        if (minifySyntax) {
          // "0px" => "0"
          final zero = t.turnLengthIntoNumberIfZero();
          if (zero != null) tokens[i] = zero;
        }
        // Track the index of the first number.
        if (numbersCount == 0) numbersBegin = i;
        numbersCount++;
      } else {
        // Track when we find a non-number after a number.
        if (numbersCount != 0) numbersDone = true;

        if (looksLikeColor(t)) {
          colorCount++;
          tokens[i] = lowerAndMinifyColor(t, wouldClipColor);
        } else if (t.kind == T.ident && equalFold(t.text, 'inset')) {
          insetCount++;
        } else {
          // Track if we found a token other than a number, a color, or "inset".
          foundUnexpectedToken = true;
        }
      }
    }

    // If everything looks like a valid rule, trim trailing zeros off the
    // numbers (blur-radius and spread-radius are implied to be zero).
    if (minifySyntax &&
        insetCount <= 1 &&
        colorCount <= 1 &&
        numbersCount > 2 &&
        numbersCount <= 4 &&
        !foundUnexpectedToken) {
      final numbersEnd = numbersBegin + numbersCount;
      while (
          numbersCount > 2 && tokens[numbersBegin + numbersCount - 1].isZero) {
        numbersCount--;
      }
      tokens.removeRange(numbersBegin + numbersCount, numbersEnd);
    }

    // Set the whitespace flags.
    for (var i = 0; i < tokens.length; i++) {
      var whitespace = 0;
      if (i > 0 || !minifyWhitespace) whitespace |= whitespaceBefore;
      if (i + 1 < tokens.length) whitespace |= whitespaceAfter;
      tokens[i] = tokens[i].withWhitespace(whitespace);
    }
    return tokens;
  }

  List<Token> lowerAndMangleBoxShadows(
      List<Token> tokens, BoolRef? wouldClipColor) {
    final n = tokens.length;
    final result = <Token>[];
    var i = 0;

    while (i < n) {
      // Find the comma or the end of the token list.
      var comma = i;
      while (comma < n && tokens[comma].kind != T.comma) {
        comma++;
      }

      // Mangle this individual shadow.
      result.addAll(
          lowerAndMangleBoxShadow(tokens.sublist(i, comma), wouldClipColor));

      // Skip over the comma.
      if (comma < n) {
        result.add(tokens[comma]);
        comma++;
      }
      i = comma;
    }

    return result;
  }
}
