// Ported from angular/packages/compiler/src/template/pipeline/src/phases/parse_extracted_styles.ts
// (the `parse` and `hyphenate` helpers; formerly render3/view/style_parser.ts).
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// The `parseExtractedStyles` phase itself operates on the template pipeline IR and belongs to the
// code generator; it is not ported here.

// Any changes here should be ported to the Angular Domino fork.
// https://github.com/angular/domino/blob/main/lib/style_parser.js

abstract final class _Char {
  static const int OpenParen = 40;
  static const int CloseParen = 41;
  static const int Colon = 58;
  static const int Semicolon = 59;
  static const int BackSlash = 92;
  static const int QuoteNone = 0; // indicating we are not inside a quote
  static const int QuoteDouble = 34;
  static const int QuoteSingle = 39;
}

/// Parses string representation of a style and converts it into object literal.
///
/// [value] string representation of style as used in the `style` attribute in HTML.
///   Example: `color: red; height: auto`.
/// Returns an array of style property name and value pairs, e.g. `['color', 'red', 'height',
/// 'auto']`
///
/// (TS name: `parse`.)
List<String> parseStyle(String value) {
  // we use a string array here instead of a string map
  // because a string-map is not guaranteed to retain the
  // order of the entries whereas a string array can be
  // constructed in a [key, value, key, value] format.
  final styles = <String>[];

  var i = 0;
  var parenDepth = 0;
  var quote = _Char.QuoteNone;
  var valueStart = 0;
  var propStart = 0;
  String? currentProp;
  while (i < value.length) {
    final token = value.codeUnitAt(i++);
    switch (token) {
      case _Char.OpenParen:
        parenDepth++;
        break;
      case _Char.CloseParen:
        parenDepth--;
        break;
      case _Char.QuoteSingle:
        // valueStart needs to be there since prop values don't
        // have quotes in CSS
        if (quote == _Char.QuoteNone) {
          quote = _Char.QuoteSingle;
        } else if (quote == _Char.QuoteSingle &&
            value.codeUnitAt(i - 1) != _Char.BackSlash) {
          quote = _Char.QuoteNone;
        }
        break;
      case _Char.QuoteDouble:
        // same logic as above
        if (quote == _Char.QuoteNone) {
          quote = _Char.QuoteDouble;
        } else if (quote == _Char.QuoteDouble &&
            value.codeUnitAt(i - 1) != _Char.BackSlash) {
          quote = _Char.QuoteNone;
        }
        break;
      case _Char.Colon:
        if ((currentProp == null || currentProp.isEmpty) &&
            parenDepth == 0 &&
            quote == _Char.QuoteNone) {
          // TODO: Do not hyphenate CSS custom property names like: `--intentionallyCamelCase`
          currentProp = hyphenate(value.substring(propStart, i - 1).trim());
          valueStart = i;
        }
        break;
      case _Char.Semicolon:
        if (currentProp != null &&
            currentProp.isNotEmpty &&
            valueStart > 0 &&
            parenDepth == 0 &&
            quote == _Char.QuoteNone) {
          final styleVal = value.substring(valueStart, i - 1).trim();
          styles.addAll([currentProp, styleVal]);
          propStart = i;
          valueStart = 0;
          currentProp = null;
        }
        break;
    }
  }

  if (currentProp != null && currentProp.isNotEmpty && valueStart != 0) {
    final styleVal = value.substring(valueStart).trim();
    styles.addAll([currentProp, styleVal]);
  }

  return styles;
}

final RegExp _CAMEL_CASE_REGEXP = RegExp('[a-z][A-Z]');

String hyphenate(String value) {
  return value
      .replaceAllMapped(_CAMEL_CASE_REGEXP, (m) {
        final v = m[0]!;
        return '${v[0]}-${v[1]}';
      })
      .toLowerCase();
}
