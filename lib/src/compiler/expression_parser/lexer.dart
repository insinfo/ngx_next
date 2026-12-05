// Ported from angular/packages/compiler/src/expression_parser/lexer.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * `Token.numValue` is a `num`. Number tokens hold an `int` when the literal is "simple"
//   (only digits and optional `_` separators: no leading `.`, no `.`, no exponent) and a
//   `double` otherwise, mirroring the TS `parseIntAutoRadix` / `parseFloat` split.
// * JS string APIs that tolerate out-of-range indices (`charCodeAt`, `substring`) are wrapped
//   in helpers that reproduce the JS semantics instead of throwing.
// ignore_for_file: constant_identifier_names

import '../chars.dart' as chars;
import 'ast.dart' show jsNumberToString;

enum TokenType {
  Character,
  Identifier,
  PrivateIdentifier,
  Keyword,
  String,
  Operator,
  Number,
  RegExpBody,
  RegExpFlags,
  Error,
}

enum StringTokenKind {
  Plain,
  TemplateLiteralPart,
  TemplateLiteralEnd,
}

const List<String> _KEYWORDS = [
  'var',
  'let',
  'as',
  'null',
  'undefined',
  'true',
  'false',
  'if',
  'else',
  'this',
  'typeof',
  'void',
  'in',
  'instanceof',
];

class Lexer {
  List<Token> tokenize(String text) {
    return _Scanner(text).scan();
  }
}

class Token {
  Token(this.index, this.end, this.type, this.numValue, this.strValue);

  int index;
  int end;
  TokenType type;
  num numValue;
  String strValue;

  bool isCharacter(int code) {
    return type == TokenType.Character && numValue == code;
  }

  bool isNumber() {
    return type == TokenType.Number;
  }

  bool isString() {
    return type == TokenType.String;
  }

  bool isOperator(String operator) {
    return type == TokenType.Operator && strValue == operator;
  }

  bool isIdentifier() {
    return type == TokenType.Identifier;
  }

  bool isPrivateIdentifier() {
    return type == TokenType.PrivateIdentifier;
  }

  bool isKeyword() {
    return type == TokenType.Keyword;
  }

  bool isKeywordLet() {
    return type == TokenType.Keyword && strValue == 'let';
  }

  bool isKeywordAs() {
    return type == TokenType.Keyword && strValue == 'as';
  }

  bool isKeywordNull() {
    return type == TokenType.Keyword && strValue == 'null';
  }

  bool isKeywordUndefined() {
    return type == TokenType.Keyword && strValue == 'undefined';
  }

  bool isKeywordTrue() {
    return type == TokenType.Keyword && strValue == 'true';
  }

  bool isKeywordFalse() {
    return type == TokenType.Keyword && strValue == 'false';
  }

  bool isKeywordThis() {
    return type == TokenType.Keyword && strValue == 'this';
  }

  bool isKeywordTypeof() {
    return type == TokenType.Keyword && strValue == 'typeof';
  }

  bool isKeywordVoid() {
    return type == TokenType.Keyword && strValue == 'void';
  }

  bool isKeywordIn() {
    return type == TokenType.Keyword && strValue == 'in';
  }

  bool isKeywordInstanceOf() {
    return type == TokenType.Keyword && strValue == 'instanceof';
  }

  bool isError() {
    return type == TokenType.Error;
  }

  bool isRegExpBody() {
    return type == TokenType.RegExpBody;
  }

  bool isRegExpFlags() {
    return type == TokenType.RegExpFlags;
  }

  num toNumber() {
    return type == TokenType.Number ? numValue : -1;
  }

  bool isTemplateLiteralPart() {
    final self = this;
    return self is StringToken &&
        self.kind == StringTokenKind.TemplateLiteralPart;
  }

  bool isTemplateLiteralEnd() {
    final self = this;
    return self is StringToken &&
        self.kind == StringTokenKind.TemplateLiteralEnd;
  }

  bool isTemplateLiteralInterpolationStart() {
    return isOperator(r'${');
  }

  @override
  String toString() {
    switch (type) {
      case TokenType.Character:
      case TokenType.Identifier:
      case TokenType.Keyword:
      case TokenType.Operator:
      case TokenType.PrivateIdentifier:
      case TokenType.String:
      case TokenType.Error:
      case TokenType.RegExpBody:
      case TokenType.RegExpFlags:
        return strValue;
      case TokenType.Number:
        return jsNumberToString(numValue);
    }
  }
}

class StringToken extends Token {
  StringToken(int index, int end, String strValue, this.kind)
      : super(index, end, TokenType.String, 0, strValue);

  final StringTokenKind kind;
}

Token _newCharacterToken(int index, int end, int code) {
  return Token(
      index, end, TokenType.Character, code, String.fromCharCode(code));
}

Token _newIdentifierToken(int index, int end, String text) {
  return Token(index, end, TokenType.Identifier, 0, text);
}

Token _newPrivateIdentifierToken(int index, int end, String text) {
  return Token(index, end, TokenType.PrivateIdentifier, 0, text);
}

Token _newKeywordToken(int index, int end, String text) {
  return Token(index, end, TokenType.Keyword, 0, text);
}

Token _newOperatorToken(int index, int end, String text) {
  return Token(index, end, TokenType.Operator, 0, text);
}

Token _newNumberToken(int index, int end, num n) {
  return Token(index, end, TokenType.Number, n, '');
}

Token _newErrorToken(int index, int end, String message) {
  return Token(index, end, TokenType.Error, 0, message);
}

Token _newRegExpBodyToken(int index, int end, String text) {
  return Token(index, end, TokenType.RegExpBody, 0, text);
}

Token _newRegExpFlagsToken(int index, int end, String text) {
  return Token(index, end, TokenType.RegExpFlags, 0, text);
}

// ignore: non_constant_identifier_names
final Token EOF = Token(-1, -1, TokenType.Character, 0, '');

class _Scanner {
  _Scanner(this.input) : length = input.length {
    advance();
  }

  final String input;
  final List<Token> tokens = [];
  final int length;
  int peek = 0;
  int index = -1;

  /// Each entry is either `'interpolation'` or `'expression'`.
  final List<String> braceStack = [];

  List<Token> scan() {
    var token = scanToken();

    while (token != null) {
      tokens.add(token);
      token = scanToken();
    }

    return tokens;
  }

  void advance() {
    peek = ++index >= length ? chars.$EOF : input.codeUnitAt(index);
  }

  /// JS `charCodeAt` semantics: out-of-range positions yield a value that is not a valid
  /// character (JS returns `NaN`); `-1` is used here.
  int _charCodeAt(int i) => i >= 0 && i < length ? input.codeUnitAt(i) : -1;

  Token? scanToken() {
    final input = this.input;
    final length = this.length;
    var peek = this.peek;
    var index = this.index;

    // Skip whitespace.
    while (peek <= chars.$SPACE) {
      if (++index >= length) {
        peek = chars.$EOF;
        break;
      } else {
        peek = input.codeUnitAt(index);
      }
    }

    this.peek = peek;
    this.index = index;

    if (index >= length) {
      return null;
    }

    // Handle identifiers and numbers.
    if (_isIdentifierStart(peek)) {
      return scanIdentifier();
    }

    if (chars.isDigit(peek)) {
      return scanNumber(index);
    }

    final int start = index;
    switch (peek) {
      case chars.$PERIOD:
        advance();

        if (chars.isDigit(this.peek)) {
          return scanNumber(start);
        }

        if (this.peek != chars.$PERIOD) {
          return _newCharacterToken(start, this.index, chars.$PERIOD);
        }

        advance();
        if (this.peek == chars.$PERIOD) {
          advance();
          return _newOperatorToken(start, this.index, '...');
        }
        return error('Unexpected character [${String.fromCharCode(peek)}]', 0);
      case chars.$LPAREN:
      case chars.$RPAREN:
      case chars.$LBRACKET:
      case chars.$RBRACKET:
      case chars.$COMMA:
      case chars.$COLON:
      case chars.$SEMICOLON:
        return scanCharacter(start, peek);
      case chars.$LBRACE:
        return scanOpenBrace(start, peek);
      case chars.$RBRACE:
        return scanCloseBrace(start, peek);
      case chars.$SQ:
      case chars.$DQ:
        return scanString();
      case chars.$BT:
        advance();
        return scanTemplateLiteralPart(start);
      case chars.$HASH:
        return scanPrivateIdentifier();
      case chars.$PLUS:
      case chars.$MINUS:
        return scanPlusOrMinus(start, peek);
      case chars.$SLASH:
        return isStartOfRegex()
            ? scanRegex(index)
            : scanComplexOperator(start, '/', chars.$EQ, '=');
      case chars.$PERCENT:
        return scanComplexOperator(start, '%', chars.$EQ, '=');
      case chars.$CARET:
        return scanOperator(start, '^');
      case chars.$STAR:
        return scanStar(start);
      case chars.$QUESTION:
        return scanQuestion(start);
      case chars.$LT:
      case chars.$GT:
        return scanComplexOperator(
            start, String.fromCharCode(peek), chars.$EQ, '=');
      case chars.$BANG:
        return scanComplexOperator(start, '!', chars.$EQ, '=', chars.$EQ, '=');
      case chars.$EQ:
        return scanEquals(start);
      case chars.$AMPERSAND:
        return scanComplexOperator(
            start, '&', chars.$AMPERSAND, '&', chars.$EQ, '=');
      case chars.$BAR:
        return scanComplexOperator(start, '|', chars.$BAR, '|', chars.$EQ, '=');
      case chars.$NBSP:
        while (chars.isWhitespace(this.peek)) {
          advance();
        }
        return scanToken();
    }

    advance();
    return error('Unexpected character [${String.fromCharCode(peek)}]', 0);
  }

  Token scanCharacter(int start, int code) {
    advance();
    return _newCharacterToken(start, index, code);
  }

  Token scanOperator(int start, String str) {
    advance();
    return _newOperatorToken(start, index, str);
  }

  Token scanOpenBrace(int start, int code) {
    braceStack.add('expression');
    advance();
    return _newCharacterToken(start, index, code);
  }

  Token scanCloseBrace(int start, int code) {
    advance();

    final currentBrace = braceStack.isEmpty ? null : braceStack.removeLast();
    if (currentBrace == 'interpolation') {
      tokens.add(_newCharacterToken(start, index, chars.$RBRACE));
      return scanTemplateLiteralPart(index);
    }

    return _newCharacterToken(start, index, code);
  }

  /// Tokenize a 2/3 char long operator
  ///
  /// [start] start index in the expression
  /// [one] first symbol (always part of the operator)
  /// [twoCode] code point for the second symbol
  /// [two] second symbol (part of the operator when the second code point matches)
  /// [threeCode] code point for the third symbol
  /// [three] third symbol (part of the operator when provided and matches source expression)
  Token scanComplexOperator(
    int start,
    String one,
    int twoCode,
    String two, [
    int? threeCode,
    String? three,
  ]) {
    advance();
    var str = one;
    if (peek == twoCode) {
      advance();
      str += two;
    }
    if (threeCode != null && peek == threeCode) {
      advance();
      str += three!;
    }
    return _newOperatorToken(start, index, str);
  }

  Token scanEquals(int start) {
    advance();
    var str = '=';
    if (peek == chars.$EQ) {
      advance();
      str += '=';
    } else if (peek == chars.$GT) {
      advance();
      str += '>';
      return _newOperatorToken(start, index, str);
    }
    if (peek == chars.$EQ) {
      advance();
      str += '=';
    }
    return _newOperatorToken(start, index, str);
  }

  Token scanIdentifier() {
    final start = index;
    advance();
    while (_isIdentifierPart(peek)) {
      advance();
    }
    final str = input.substring(start, index);
    return _KEYWORDS.contains(str)
        ? _newKeywordToken(start, index, str)
        : _newIdentifierToken(start, index, str);
  }

  /// Scans an ECMAScript private identifier.
  Token scanPrivateIdentifier() {
    final start = index;
    advance();
    if (!_isIdentifierStart(peek)) {
      return error('Invalid character [#]', -1);
    }
    while (_isIdentifierPart(peek)) {
      advance();
    }
    final identifierName = input.substring(start, index);
    return _newPrivateIdentifierToken(start, index, identifierName);
  }

  Token scanNumber(int start) {
    var simple = index == start;
    var hasSeparators = false;
    advance(); // Skip initial digit.
    while (true) {
      if (chars.isDigit(peek)) {
        // Do nothing.
      } else if (peek == chars.$_) {
        // Separators are only valid when they're surrounded by digits. E.g. `1_0_1` is
        // valid while `_101` and `101_` are not. The separator can't be next to the decimal
        // point or another separator either. Note that it's unlikely that we'll hit a case where
        // the underscore is at the start, because that's a valid identifier and it will be picked
        // up earlier in the parsing. We validate for it anyway just in case.
        if (!chars.isDigit(_charCodeAt(index - 1)) ||
            !chars.isDigit(_charCodeAt(index + 1))) {
          return error('Invalid numeric separator', 0);
        }
        hasSeparators = true;
      } else if (peek == chars.$PERIOD) {
        simple = false;
      } else if (_isExponentStart(peek)) {
        advance();
        if (_isExponentSign(peek)) advance();
        if (!chars.isDigit(peek)) return error('Invalid exponent', -1);
        simple = false;
      } else {
        break;
      }
      advance();
    }

    var str = input.substring(start, index);
    if (hasSeparators) {
      str = str.replaceAll('_', '');
    }
    final num value = simple ? _parseIntAutoRadix(str) : _parseFloat(str);
    return _newNumberToken(start, index, value);
  }

  Token scanString() {
    final start = index;
    final quote = peek;
    advance(); // Skip initial quote.

    var buffer = '';
    var marker = index;
    final input = this.input;

    while (peek != quote) {
      if (peek == chars.$BACKSLASH) {
        final result = scanStringBackslash(buffer, marker);
        if (result is! String) {
          return result as Token; // Error
        }
        buffer = result;
        marker = index;
      } else if (peek == chars.$EOF) {
        return error('Unterminated quote', 0);
      } else {
        advance();
      }
    }

    final last = input.substring(marker, index);
    advance(); // Skip terminating quote.

    return StringToken(start, index, buffer + last, StringTokenKind.Plain);
  }

  Token scanQuestion(int start) {
    advance();
    var operator = '?';
    // `a ?? b` or `a ??= b`.
    if (peek == chars.$QUESTION) {
      operator += '?';
      advance();

      if (peek == chars.$EQ) {
        operator += '=';
        advance();
      }
    } else if (peek == chars.$PERIOD) {
      // `a?.b`
      operator += '.';
      advance();
    }
    return _newOperatorToken(start, index, operator);
  }

  Token scanTemplateLiteralPart(int start) {
    var buffer = '';
    var marker = index;

    while (peek != chars.$BT) {
      if (peek == chars.$BACKSLASH) {
        final result = scanStringBackslash(buffer, marker);
        if (result is! String) {
          return result as Token; // Error
        }
        buffer = result;
        marker = index;
      } else if (peek == chars.$$) {
        final dollar = index;
        advance();

        if (peek == chars.$LBRACE) {
          braceStack.add('interpolation');
          tokens.add(
            StringToken(
              start,
              dollar,
              buffer + input.substring(marker, dollar),
              StringTokenKind.TemplateLiteralPart,
            ),
          );
          advance();
          return _newOperatorToken(
              dollar, index, input.substring(dollar, index));
        }
      } else if (peek == chars.$EOF) {
        return error('Unterminated template literal', 0);
      } else {
        advance();
      }
    }

    final last = input.substring(marker, index);
    advance();
    return StringToken(
        start, index, buffer + last, StringTokenKind.TemplateLiteralEnd);
  }

  Token error(String message, int offset) {
    final position = index + offset;
    return _newErrorToken(
      position,
      index,
      'Lexer Error: $message at column $position in expression [$input]',
    );
  }

  /// Returns either the new buffer (`String`) or an error [Token].
  Object scanStringBackslash(String buffer, int marker) {
    buffer += input.substring(marker, index);
    int unescapedCode;
    advance();
    if (peek == chars.$u) {
      // 4 character hex code for unicode character.
      final hex = _jsSubstring(input, index + 1, index + 5);
      if (RegExp(r'^[0-9a-f]+$', caseSensitive: false).hasMatch(hex)) {
        unescapedCode = int.parse(hex, radix: 16);
      } else {
        return error('Invalid unicode escape [\\u$hex]', 0);
      }
      for (var i = 0; i < 5; i++) {
        advance();
      }
    } else {
      unescapedCode = _unescape(peek);
      advance();
    }
    buffer += String.fromCharCode(unescapedCode);
    return buffer;
  }

  Token scanPlusOrMinus(int start, int code) {
    final char = String.fromCharCode(code);
    advance();
    var operator = char;

    if (peek == code) {
      operator += char;
      advance();
    } else if (peek == chars.$EQ) {
      operator += '=';
      advance();
    }

    return _newOperatorToken(start, index, operator);
  }

  Token scanStar(int start) {
    advance();
    // `*`, `**`, `**=` or `*=`
    var operator = '*';

    if (peek == chars.$STAR) {
      operator += '*';
      advance();

      if (peek == chars.$EQ) {
        operator += '=';
        advance();
      }
    } else if (peek == chars.$EQ) {
      operator += '=';
      advance();
    }

    return _newOperatorToken(start, index, operator);
  }

  bool isStartOfRegex() {
    if (tokens.isEmpty) {
      return true;
    }

    final prevToken = tokens[tokens.length - 1];

    // If a slash is preceded by a `!` operator, we need to distinguish whether it's a
    // negation or a non-null assertion. Regexes can only be precded by negations.
    if (prevToken.isOperator('!')) {
      final beforePrevToken =
          tokens.length > 1 ? tokens[tokens.length - 2] : null;
      final isNegation = beforePrevToken == null ||
          (beforePrevToken.type != TokenType.Identifier &&
              !beforePrevToken.isCharacter(chars.$RPAREN) &&
              !beforePrevToken.isCharacter(chars.$RBRACKET));

      return isNegation;
    }

    // Only consider the slash a regex if it's preceded either by:
    // - Any operator, aside from `!` which is special-cased above.
    // - Opening paren (e.g. `(/a/)`).
    // - Opening bracket (e.g. `[/a/]`).
    // - A comma (e.g. `[1, /a/]`).
    // - A colon (e.g. `{foo: /a/}`).
    return prevToken.type == TokenType.Operator ||
        prevToken.isCharacter(chars.$LPAREN) ||
        prevToken.isCharacter(chars.$LBRACKET) ||
        prevToken.isCharacter(chars.$COMMA) ||
        prevToken.isCharacter(chars.$COLON);
  }

  Token scanRegex(int tokenStart) {
    advance();
    final textStart = index;
    var inEscape = false;
    var inCharacterClass = false;

    while (true) {
      final peek = this.peek;

      if (peek == chars.$EOF) {
        return error('Unterminated regular expression', 0);
      }

      if (inEscape) {
        inEscape = false;
      } else if (peek == chars.$BACKSLASH) {
        inEscape = true;
      } else if (peek == chars.$LBRACKET) {
        inCharacterClass = true;
      } else if (peek == chars.$RBRACKET) {
        inCharacterClass = false;
      } else if (peek == chars.$SLASH && !inCharacterClass) {
        break;
      }
      advance();
    }

    // Note that we want the text without the slashes,
    // but we still want the slashes to be part of the span.
    final value = input.substring(textStart, index);
    advance();
    final bodyToken = _newRegExpBodyToken(tokenStart, index, value);
    final flagsToken = scanRegexFlags(index);

    if (flagsToken != null) {
      tokens.add(bodyToken);
      return flagsToken;
    }

    return bodyToken;
  }

  Token? scanRegexFlags(int start) {
    if (!chars.isAsciiLetter(peek)) {
      return null;
    }

    while (chars.isAsciiLetter(peek)) {
      advance();
    }

    return _newRegExpFlagsToken(start, index, input.substring(start, index));
  }
}

bool _isIdentifierStart(int code) {
  return (chars.$a <= code && code <= chars.$z) ||
      (chars.$A <= code && code <= chars.$Z) ||
      code == chars.$_ ||
      code == chars.$$;
}

bool _isIdentifierPart(int code) {
  return chars.isAsciiLetter(code) ||
      chars.isDigit(code) ||
      code == chars.$_ ||
      code == chars.$$;
}

bool _isExponentStart(int code) {
  return code == chars.$e || code == chars.$E;
}

bool _isExponentSign(int code) {
  return code == chars.$MINUS || code == chars.$PLUS;
}

int _unescape(int code) {
  switch (code) {
    case chars.$n:
      return chars.$LF;
    case chars.$f:
      return chars.$FF;
    case chars.$r:
      return chars.$CR;
    case chars.$t:
      return chars.$TAB;
    case chars.$v:
      return chars.$VTAB;
    default:
      return code;
  }
}

num _parseIntAutoRadix(String text) {
  // JS `parseInt` yields an (imprecise) double for integers that do not fit in 64 bits.
  final num? result = int.tryParse(text) ?? double.tryParse(text);
  if (result == null || result.isNaN) {
    throw StateError('Invalid integer literal when parsing $text');
  }
  return result;
}

final RegExp _floatPrefix =
    RegExp(r'^[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?');

/// JS `parseFloat` semantics: parses the longest valid numeric prefix, `NaN` if there is none.
double _parseFloat(String text) {
  final match = _floatPrefix.firstMatch(text.trimLeft());
  if (match == null) return double.nan;
  // Dart's `double.parse` may reject a `.` with no fraction digits (e.g. `1.` or `1.e5`).
  final str = match.group(0)!.replaceFirst(RegExp(r'\.(?=[eE]|$)'), '');
  return double.parse(str);
}

/// JS `String.prototype.substring` semantics (clamps indices and swaps them if needed).
String _jsSubstring(String s, int start, int end) {
  start = start.clamp(0, s.length);
  end = end.clamp(0, s.length);
  return start <= end ? s.substring(start, end) : s.substring(end, start);
}
