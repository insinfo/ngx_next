// Ported from esbuild v0.28.2 `internal/css_parser/css_decls_font_family.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

part of 'parser.dart';

/// Values with a particular defaulting behavior instead of being identifier
/// values (e.g. "font-family: 'inherit'" is the font named "inherit" but
/// "font-family: inherit" is the inherited value).
const Set<String> cssWideAndReservedKeywords = {
  // CSS Values and Units Level 3: https://drafts.csswg.org/css-values-3/#common-keywords
  'initial', // CSS-wide keyword
  'inherit', // CSS-wide keyword
  'unset', // CSS-wide keyword
  'default', // CSS reserved keyword

  // CSS Cascading and Inheritance Level 5: https://drafts.csswg.org/css-cascade-5/#defaulting-keywords
  'revert', // Cascade-dependent keyword
  'revert-layer', // Cascade-dependent keyword
};

/// Font family names equal to these keywords must be quoted.
/// Specification: https://drafts.csswg.org/css-fonts/#generic-font-families
const Set<String> genericFamilyNames = {
  'serif', 'sans-serif', 'cursive', 'fantasy', 'monospace', 'system-ui', //
  'emoji', 'math', 'fangsong', 'ui-serif', 'ui-sans-serif', 'ui-monospace',
  'ui-rounded',
};

extension FontFamilyParser on Parser {
  // Specification: https://drafts.csswg.org/css-fonts/#font-family-prop
  List<Token>? mangleFontFamily(List<Token> tokens) {
    final result = <Token>[];
    var rest = mangleFamilyNameOrGenericName(result, tokens, 0);
    if (rest == null) return null;

    while (rest! < tokens.length && tokens[rest].kind == T.comma) {
      result.add(tokens[rest]);
      rest = mangleFamilyNameOrGenericName(result, tokens, rest + 1);
      if (rest == null) return null;
    }

    if (rest < tokens.length) return null;

    return result;
  }

  /// Appends to [result] and returns the index of the rest of [tokens]
  /// (starting at [start]), or null to bail.
  int? mangleFamilyNameOrGenericName(
      List<Token> result, List<Token> tokens, int start) {
    if (start < tokens.length) {
      var t = tokens[start];

      // Handle <generic-family>
      if (t.kind == T.ident && genericFamilyNames.contains(t.text)) {
        result.add(t);
        return start + 1;
      }

      // Handle <family-name>
      if (t.kind == T.string) {
        // "If a sequence of identifiers is given as a <family-name>, the
        // computed value is the name converted to a string by joining all the
        // identifiers in the sequence by single spaces."
        //
        // More information: https://mathiasbynens.be/notes/unquoted-font-family
        final names = t.text.split(' ');
        for (final name in names) {
          if (!isValidCustomIdent(name, genericFamilyNames)) {
            result.add(t);
            return start + 1;
          }
        }
        for (var i = 0; i < names.length; i++) {
          result.add(Token(
            loc: t.loc,
            kind: T.ident,
            text: names[i],
            whitespace: (i != 0 || !minifyWhitespace) ? whitespaceBefore : 0,
          ));
        }
        return start + 1;
      }

      // "Font family names other than generic families must either be given
      // quoted as <string>s, or unquoted as a sequence of one or more
      // <custom-ident>."
      if (t.kind == T.ident) {
        var i = start;
        while (true) {
          if (!isValidCustomIdent(t.text, genericFamilyNames)) return null;
          result.add(t);
          i++;
          if (i == tokens.length || tokens[i].kind != T.ident) break;
          t = tokens[i];
        }
        return i;
      }
    }

    // Anything other than the cases listed above causes us to bail.
    return null;
  }
}

// Specification: https://drafts.csswg.org/css-values-4/#custom-idents
bool isValidCustomIdent(String text, Set<String> predefinedKeywords) {
  final loweredText = text.toLowerCase();

  if (predefinedKeywords.contains(loweredText)) return false;
  if (cssWideAndReservedKeywords.contains(loweredText)) return false;
  if (loweredText == '') return false;

  // Validate if it contains characters which need to be escaped.
  if (!wouldStartIdentifierWithoutEscapes(text)) return false;
  for (final c in text.runes) {
    if (!isNameContinue(c)) return false;
  }

  return true;
}
