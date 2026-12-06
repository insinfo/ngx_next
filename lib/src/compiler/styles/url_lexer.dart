// Ported from the Angular CLI: angular-cli/packages/angular/build/src/tools/sass/lexer.ts
// (@angular/build 22.3.0).
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Porting notes: JS `codePointAt` is emulated over Dart's UTF-16 code units
// (a surrogate pair is one code point of width 2), so offsets are code unit
// offsets as in JS.

/// A CSS `url()` function value found by [findUrls].
class UrlToken {
  UrlToken(this.start, this.end, this.value);

  /// Offset of the value (including its quotes, for a quoted URL).
  final int start;

  /// Offset just past the value (past its closing quote, for a quoted URL).
  final int end;

  /// The unescaped URL.
  final String value;

  @override
  String toString() => 'UrlToken($start, $end, $value)';
}

/// Whether [code] is CSS whitespace
/// (https://www.w3.org/TR/css-syntax-3/#whitespace).
bool _isWhitespace(int code) => switch (code) {
      0x0009 || 0x0020 || 0x000a || 0x000c || 0x000d => true,
      _ => false,
    };

int _codePointAt(String s, int pos) {
  if (pos < 0 || pos >= s.length) return -1;
  final c = s.codeUnitAt(pos);
  if (c >= 0xd800 && c <= 0xdbff && pos + 1 < s.length) {
    final d = s.codeUnitAt(pos + 1);
    if (d >= 0xdc00 && d <= 0xdfff) return 0x10000 + ((c - 0xd800) << 10) + (d - 0xdc00);
  }
  return c;
}

/// Scans a CSS or Sass file and locates all valid url function values as
/// defined by the syntax specification.
Iterable<UrlToken> findUrls(String contents) sync* {
  var pos = 0;
  var width = 1;
  var current = -1;
  int next() {
    pos += width;
    current = _codePointAt(contents, pos);
    width = current > 0xffff ? 2 : 1;
    return current;
  }

  // Based on https://www.w3.org/TR/css-syntax-3/#consume-ident-like-token
  while ((pos = contents.indexOf('url(', pos)) != -1) {
    width = 1;
    // Ensure whitespace, comma, or colon before `url(`
    if (pos > 0) {
      pos -= 2;
      next();
      if (!_isWhitespace(current) && current != 0x002c && current != 0x003a) {
        // Skip - not a url token
        pos += 3;
        continue;
      }
      pos += 1;
    }

    // Set to position of the (
    pos += 3;

    // Consume all leading whitespace
    while (_isWhitespace(next())) {}

    // Initialize URL state
    final start = pos;
    var end = -1;
    final value = StringBuffer();
    var complete = false;

    // If " or ', then consume the value as a string
    if (current == 0x0022 || current == 0x0027) {
      final ending = current;
      // Based on https://www.w3.org/TR/css-syntax-3/#consume-string-token
      while (!complete) {
        switch (next()) {
          case -1: // EOF
            return;
          case 0x000a: // line feed
          case 0x000c: // form feed
          case 0x000d: // carriage return
            // Invalid
            complete = true;
          case 0x005c: // \ -- character escape
            // If not EOF or newline, add the character after the escape
            switch (next()) {
              case -1:
                return;
              case 0x000a: // line feed
              case 0x000c: // form feed
              case 0x000d: // carriage return
                // Skip when inside a string
                break;
              default:
                // TODO(styles): Handle hex escape codes (as upstream).
                value.writeCharCode(current);
            }
          default:
            if (current == ending) {
              // Full string position should include the quotes for replacement
              end = pos + 1;
              complete = true;
              yield UrlToken(start, end, value.toString());
            } else {
              value.writeCharCode(current);
            }
        }
      }

      next();
      continue;
    }

    // Based on https://www.w3.org/TR/css-syntax-3/#consume-url-token
    while (!complete) {
      switch (current) {
        case -1: // EOF
          return;
        case 0x0022: // "
        case 0x0027: // '
        case 0x0028: // (
          // Invalid
          complete = true;
        case 0x0029: // )
          // URL is valid and complete
          end = pos;
          complete = true;
        case 0x005c: // \ -- character escape
          // If not EOF or newline, add the character after the escape
          switch (next()) {
            case -1: // EOF
              return;
            case 0x000a: // line feed
            case 0x000c: // form feed
            case 0x000d: // carriage return
              // Invalid
              complete = true;
            default:
              // TODO(styles): Handle hex escape codes (as upstream).
              value.writeCharCode(current);
          }
        default:
          if (_isWhitespace(current)) {
            while (_isWhitespace(next())) {}
            // Unescaped whitespace is only valid before the closing )
            if (current == 0x0029) {
              // URL is valid
              end = pos;
            }
            complete = true;
          } else {
            // Add the character to the url value
            value.writeCharCode(current);
          }
      }
      next();
    }

    // An end position indicates a URL was found
    if (end != -1) yield UrlToken(start, end, value.toString());
  }
}
