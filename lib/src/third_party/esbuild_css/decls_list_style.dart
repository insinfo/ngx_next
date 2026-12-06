// Ported from esbuild v0.28.2 `internal/css_parser/css_decls_list_style.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

part of 'parser.dart';

// list-style-image: <image> | none
// <image>: <url> | <gradient>
// <url>: <url()> | <src()>
// <gradient>: <linear-gradient()> | <repeating-linear-gradient()> | <radial-gradient()> | <repeating-radial-gradient()>
//
// list-style-type: <counter-style> | <string> | none (where the string is a literal bullet marker)
// <counter-style>: <counter-style-name> | <symbols()>
// <counter-style-name>: not: decimal | disc | square | circle | disclosure-open | disclosure-closed | <wide keyword>
// when parsing a <custom-ident> with conflicts, only parse one if no other thing can claim it

extension ListStyleParser on Parser {
  void processListStyleShorthand(List<Token> tokens) {
    if (tokens.isEmpty || tokens.length > 3) return;

    var foundImage = false;
    var foundPosition = false;
    var typeIndex = -1;
    var noneCount = 0;

    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      switch (t.kind) {
        case T.string:
          // "list-style-type" is definitely not a <custom-ident>.
          return;

        case T.url:
          if (!foundImage) {
            foundImage = true;
            continue;
          }

        case T.function:
          if (!foundImage) {
            switch (t.text.toLowerCase()) {
              case 'src' ||
                    'linear-gradient' ||
                    'repeating-linear-gradient' ||
                    'radial-gradient' ||
                    'radial-linear-gradient':
                foundImage = true;
                continue;
            }
          }

        case T.ident:
          final lower = t.text.toLowerCase();

          // If "none" is present, it's ambiguous whether it applies to
          // "list-style-image" or "list-style-type", so it's applied at the
          // end to whichever property isn't otherwise set.
          if (lower == 'none') {
            noneCount++;
            continue;
          }

          if (!foundPosition && (lower == 'inside' || lower == 'outside')) {
            foundPosition = true;
            continue;
          }

          if (typeIndex == -1) {
            if (cssWideAndReservedKeywords.contains(lower) ||
                predefinedCounterStyles.contains(lower)) {
              // "list-style-type" is definitely not a <custom-ident>.
              return;
            }
            typeIndex = i;
            continue;
          }
      }

      // Bail if we hit an unexpected token.
      return;
    }

    if (typeIndex != -1) {
      // The first "none" applies to "list-style-image" if it's missing.
      if (!foundImage && noneCount > 0) noneCount--;

      // "list-style-type" is "none", not a <custom-ident>.
      if (noneCount > 0) return;

      final t = tokens[typeIndex];
      if (t.kind == T.ident) {
        tokens[typeIndex] = t.copyWith(
            kind: T.symbol, payloadIndex: symbolForName(t.loc, t.text).ref);
      }
    }
  }

  void processListStyleType(List<Token> tokens, int i) {
    final t = tokens[i];
    if (t.kind == T.ident) {
      final lower = t.text.toLowerCase();
      if (lower != 'none' &&
          !cssWideAndReservedKeywords.contains(lower) &&
          !predefinedCounterStyles.contains(lower)) {
        tokens[i] = t.copyWith(
            kind: T.symbol, payloadIndex: symbolForName(t.loc, t.text).ref);
      }
    }
  }
}

// https://drafts.csswg.org/css-counter-styles-3/#predefined-counters
const Set<String> predefinedCounterStyles = {
  // 6.1. Numeric:
  'arabic-indic', 'armenian', 'bengali', 'cambodian', 'cjk-decimal', //
  'decimal-leading-zero', 'decimal', 'devanagari', 'georgian', 'gujarati',
  'gurmukhi', 'hebrew', 'kannada', 'khmer', 'lao', 'lower-armenian',
  'lower-roman', 'malayalam', 'mongolian', 'myanmar', 'oriya', 'persian',
  'tamil', 'telugu', 'thai', 'tibetan', 'upper-armenian', 'upper-roman',

  // 6.2. Alphabetic:
  'hiragana-iroha', 'hiragana', 'katakana-iroha', 'katakana', 'lower-alpha',
  'lower-greek', 'lower-latin', 'upper-alpha', 'upper-latin',

  // 6.3. Symbolic:
  'circle', 'disc', 'disclosure-closed', 'disclosure-open', 'square',

  // 6.4. Fixed:
  'cjk-earthly-branch', 'cjk-heavenly-stem',

  // 7.1.1. Japanese:
  'japanese-formal', 'japanese-informal',

  // 7.1.2. Korean:
  'korean-hangul-formal', 'korean-hanja-formal', 'korean-hanja-informal',

  // 7.1.3. Chinese:
  'simp-chinese-formal', 'simp-chinese-informal', 'trad-chinese-formal',
  'trad-chinese-informal',

  // 7.2. Ethiopic Numeric Counter Style:
  'ethiopic-numeric',
};
