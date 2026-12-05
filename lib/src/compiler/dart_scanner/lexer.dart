/// A fast, allocation-light tokenizer for the Dart 3.x lexical grammar.
///
/// Tokens are stored in parallel typed arrays ([TokenStream]) instead of
/// objects. Whitespace and comments are not tokens; doc comments can be
/// recovered from the gap preceding a token with
/// [TokenStream.docCommentBefore]. String literals (including nested
/// interpolations) are single tokens. Brackets `()[]{}` are paired during
/// lexing so the parser can skip bodies in O(1).
library;

import 'dart:typed_data';

import 'model.dart' show DartScanError;

/// Token kind constants (stored in a [Uint8List]).
abstract final class TokenKind {
  static const int eof = 0;
  static const int identifier = 1;
  static const int string = 2;
  static const int number = 3;
  static const int openParen = 4;
  static const int closeParen = 5;
  static const int openBracket = 6;
  static const int closeBracket = 7;
  static const int openBrace = 8;
  static const int closeBrace = 9;

  /// `<` (only the single char; `<=`, `<<`, `<<=` are [operator]).
  static const int lt = 10;

  /// `>`, `>>`, `>>>`, `>=`, `>>=`, `>>>=` share the "closes type args"
  /// concern, so they get distinct kinds.
  static const int gt = 11;
  static const int gtGt = 12;
  static const int gtGtGt = 13;
  static const int gtEq = 14;
  static const int gtGtEq = 15;
  static const int gtGtGtEq = 16;
  static const int semicolon = 17;
  static const int comma = 18;
  static const int dot = 19;
  static const int dotDot = 20;
  static const int ellipsis = 21;
  static const int ellipsisQuestion = 22;
  static const int question = 23;
  static const int questionDot = 24;
  static const int questionDotDot = 25;
  static const int questionQuestion = 26;
  static const int colon = 27;
  static const int eq = 28;
  static const int arrow = 29;
  static const int at = 30;
  static const int hash = 31;
  static const int minus = 32;
  static const int star = 33;

  /// Any other operator: `+ ++ += -- -= *= / /= ~/ ~/= % %= ~ ! != == & &&
  /// &= | || |= ^ ^= << <= <<= ??=`.
  static const int operator = 34;

  /// An unexpected character.
  static const int error = 35;

  static const List<String> names = [
    'eof', 'identifier', 'string', 'number', '(', ')', '[', ']', '{', '}', //
    '<', '>', '>>', '>>>', '>=', '>>=', '>>>=', ';', ',', '.', '..', '...',
    '...?', '?', '?.', '?..', '??', ':', '=', '=>', '@', '#', '-', '*',
    'operator', 'error',
  ];

  static bool isOpenBracket(int k) =>
      k == openParen || k == openBracket || k == openBrace;
  static bool isCloseBracket(int k) =>
      k == closeParen || k == closeBracket || k == closeBrace;

  /// Number of `>` characters for the `>`-family kinds, else 0.
  static int gtCount(int k) {
    switch (k) {
      case gt:
      case gtEq:
        return 1;
      case gtGt:
      case gtGtEq:
        return 2;
      case gtGtGt:
      case gtGtGtEq:
        return 3;
    }
    return 0;
  }
}

/// A materialized token, for tests and debugging only.
final class Token {
  final int kind;
  final int offset;
  final int end;
  final String lexeme;
  const Token(this.kind, this.offset, this.end, this.lexeme);

  String get kindName => TokenKind.names[kind];

  @override
  String toString() => '$kindName($lexeme)@$offset';
}

/// The token arrays for one source.
final class TokenStream {
  final String source;
  final Uint8List kinds;
  final Int32List starts;
  final Int32List ends;

  /// For bracket tokens, the index of the matching bracket, or -1 if
  /// unmatched. Undefined for other tokens.
  final Int32List matches;

  /// Number of tokens including the trailing EOF token.
  final int length;
  final List<DartScanError> errors;

  TokenStream._(this.source, this.kinds, this.starts, this.ends, this.matches,
      this.length, this.errors);

  int get eofIndex => length - 1;

  String lexeme(int i) => source.substring(starts[i], ends[i]);

  /// Source text spanning tokens [from, to) (exclusive). Empty if to <= from.
  String text(int from, int to) =>
      to <= from ? '' : source.substring(starts[from], ends[to - 1]);

  /// Whether token [i] is an identifier spelled exactly [word].
  bool isWord(int i, String word) {
    if (kinds[i] != TokenKind.identifier) return false;
    final s = starts[i];
    final n = word.length;
    if (ends[i] - s != n) return false;
    final src = source;
    for (var k = 0; k < n; k++) {
      if (src.codeUnitAt(s + k) != word.codeUnitAt(k)) return false;
    }
    return true;
  }

  /// Whether token [i] has exactly the text [op] (any kind).
  bool isText(int i, String op) {
    final s = starts[i];
    final n = op.length;
    if (ends[i] - s != n) return false;
    final src = source;
    for (var k = 0; k < n; k++) {
      if (src.codeUnitAt(s + k) != op.codeUnitAt(k)) return false;
    }
    return true;
  }

  /// True if no whitespace/comments separate token [i] and token [i + 1].
  bool adjacentToNext(int i) => ends[i] == starts[i + 1];

  List<Token> toList() => [
        for (var i = 0; i < length; i++)
          Token(kinds[i], starts[i], ends[i], lexeme(i)),
      ];

  /// The doc comment (`///` lines or `/** */`) immediately preceding token
  /// [i] (only whitespace/comments in between), with comment markers kept.
  String? docCommentBefore(int i) {
    final gapStart = i == 0 ? 0 : ends[i - 1];
    return _docCommentIn(source, gapStart, starts[i]);
  }
}

String? _docCommentIn(String src, int from, int to) {
  // Fast check: any '/' in the gap at all?
  var hasSlash = false;
  for (var p = from; p < to; p++) {
    if (src.codeUnitAt(p) == _slash) {
      hasSlash = true;
      break;
    }
  }
  if (!hasSlash) return null;
  var docStart = -1;
  var docEnd = -1;
  var lastWasLineDoc = false;
  var p = from;
  while (p < to) {
    final c = src.codeUnitAt(p);
    if (c == _slash && p + 1 < to) {
      final c1 = src.codeUnitAt(p + 1);
      if (c1 == _slash) {
        final isDoc = p + 2 < to &&
            src.codeUnitAt(p + 2) == _slash &&
            !(p + 3 < to && src.codeUnitAt(p + 3) == _slash);
        var e = p + 2;
        while (e < to) {
          final ch = src.codeUnitAt(e);
          if (ch == _lf || ch == _cr) break;
          e++;
        }
        if (isDoc) {
          if (!lastWasLineDoc) docStart = p;
          docEnd = e;
          lastWasLineDoc = true;
        } else {
          lastWasLineDoc = false;
          docStart = -1;
        }
        p = e;
        continue;
      }
      if (c1 == _star) {
        final isDoc = p + 2 < to &&
            src.codeUnitAt(p + 2) == _star &&
            !(p + 3 < to && src.codeUnitAt(p + 3) == _slash);
        var depth = 1;
        var e = p + 2;
        while (e < to && depth > 0) {
          final ch = src.codeUnitAt(e);
          if (ch == _star && e + 1 < to && src.codeUnitAt(e + 1) == _slash) {
            depth--;
            e += 2;
          } else if (ch == _slash &&
              e + 1 < to &&
              src.codeUnitAt(e + 1) == _star) {
            depth++;
            e += 2;
          } else {
            e++;
          }
        }
        if (isDoc) {
          docStart = p;
          docEnd = e;
        } else {
          docStart = -1;
        }
        lastWasLineDoc = false;
        p = e;
        continue;
      }
    }
    p++;
  }
  if (docStart < 0) return null;
  return src.substring(docStart, docEnd);
}

const int _tab = 0x09;
const int _lf = 0x0A;
const int _cr = 0x0D;
const int _space = 0x20;
const int _bang = 0x21;
const int _dq = 0x22;
const int _hash = 0x23;
const int _dollar = 0x24;
const int _percent = 0x25;
const int _amp = 0x26;
const int _sq = 0x27;
const int _lparen = 0x28;
const int _rparen = 0x29;
const int _star = 0x2A;
const int _plus = 0x2B;
const int _comma = 0x2C;
const int _minus = 0x2D;
const int _dot = 0x2E;
const int _slash = 0x2F;
const int _0 = 0x30;
const int _9 = 0x39;
const int _colon = 0x3A;
const int _semicolon = 0x3B;
const int _lt = 0x3C;
const int _eq = 0x3D;
const int _gt = 0x3E;
const int _question = 0x3F;
const int _at = 0x40;
const int _lbracket = 0x5B;
const int _backslash = 0x5C;
const int _rbracket = 0x5D;
const int _caret = 0x5E;
const int _underscore = 0x5F;
const int _r = 0x72;
const int _lbrace = 0x7B;
const int _pipe = 0x7C;
const int _rbrace = 0x7D;
const int _tilde = 0x7E;

// Character class bits.
const int _cIdentStart = 1;
const int _cIdentPart = 2;
const int _cDigit = 4;
const int _cSpace = 8;
const int _cHexDigit = 16;

final Uint8List _charClass = () {
  final t = Uint8List(128);
  for (var c = 0x41; c <= 0x5A; c++) {
    t[c] = _cIdentStart | _cIdentPart;
  }
  for (var c = 0x61; c <= 0x7A; c++) {
    t[c] = _cIdentStart | _cIdentPart;
  }
  t[_underscore] = _cIdentStart | _cIdentPart;
  t[_dollar] = _cIdentStart | _cIdentPart;
  for (var c = _0; c <= _9; c++) {
    t[c] = _cIdentPart | _cDigit | _cHexDigit;
  }
  for (var c = 0x41; c <= 0x46; c++) {
    t[c] |= _cHexDigit;
  }
  for (var c = 0x61; c <= 0x66; c++) {
    t[c] |= _cHexDigit;
  }
  t[_space] = _cSpace;
  t[_tab] = _cSpace;
  t[_lf] = _cSpace;
  t[_cr] = _cSpace;
  t[0x0B] = _cSpace;
  t[0x0C] = _cSpace;
  return t;
}();

bool _isIdentStart(int c) => c < 128 && (_charClass[c] & _cIdentStart) != 0;
bool _isIdentPart(int c) => c < 128 && (_charClass[c] & _cIdentPart) != 0;
bool _isDigit(int c) => c >= _0 && c <= _9;

/// Tokenizes [source].
TokenStream tokenize(String source) => DartLexer(source).tokenize();

/// Tokenizer state. Use [tokenize] or [DartLexer.tokenize].
final class DartLexer {
  final String source;
  final int _len;
  final List<DartScanError> errors = [];

  Uint8List _kinds;
  Int32List _starts;
  Int32List _ends;
  Int32List _matches;
  int _count = 0;

  Int32List _stack = Int32List(64);
  int _sp = 0;

  DartLexer(this.source)
      : _len = source.length,
        _kinds = Uint8List(source.length ~/ 4 + 16),
        _starts = Int32List(source.length ~/ 4 + 16),
        _ends = Int32List(source.length ~/ 4 + 16),
        _matches = Int32List(source.length ~/ 4 + 16);

  TokenStream tokenize() {
    final src = source;
    final len = _len;
    var pos = 0;
    // Script tag.
    if (len >= 2 && src.codeUnitAt(0) == _hash && src.codeUnitAt(1) == _bang) {
      while (pos < len && src.codeUnitAt(pos) != _lf) {
        pos++;
      }
    }
    // Byte order mark.
    if (pos == 0 && len > 0 && src.codeUnitAt(0) == 0xFEFF) pos = 1;

    while (true) {
      // Skip whitespace and comments.
      int c;
      while (true) {
        if (pos >= len) {
          c = -1;
          break;
        }
        c = src.codeUnitAt(pos);
        if (c < 128 && (_charClass[c] & _cSpace) != 0) {
          pos++;
          continue;
        }
        if (c == _slash && pos + 1 < len) {
          final c1 = src.codeUnitAt(pos + 1);
          if (c1 == _slash) {
            pos += 2;
            while (pos < len) {
              final ch = src.codeUnitAt(pos);
              if (ch == _lf || ch == _cr) break;
              pos++;
            }
            continue;
          }
          if (c1 == _star) {
            pos = _skipBlockComment(pos);
            continue;
          }
        }
        break;
      }
      if (c < 0) break;
      final start = pos;

      if (c < 128 && (_charClass[c] & _cIdentStart) != 0) {
        pos++;
        while (pos < len) {
          final ch = src.codeUnitAt(pos);
          if (ch < 128 && (_charClass[ch] & _cIdentPart) != 0) {
            pos++;
          } else {
            break;
          }
        }
        if (c == _r && pos == start + 1 && pos < len) {
          final q = src.codeUnitAt(pos);
          if (q == _sq || q == _dq) {
            pos = _scanString(pos, true);
            _add(TokenKind.string, start, pos);
            continue;
          }
        }
        _add(TokenKind.identifier, start, pos);
        continue;
      }
      if (c >= _0 && c <= _9) {
        pos = _scanNumber(pos);
        _add(TokenKind.number, start, pos);
        continue;
      }
      switch (c) {
        case _sq:
        case _dq:
          pos = _scanString(pos, false);
          _add(TokenKind.string, start, pos);
        case _lparen:
          _open(TokenKind.openParen, pos);
          pos++;
        case _rparen:
          _close(TokenKind.closeParen, TokenKind.openParen, pos);
          pos++;
        case _lbracket:
          _open(TokenKind.openBracket, pos);
          pos++;
        case _rbracket:
          _close(TokenKind.closeBracket, TokenKind.openBracket, pos);
          pos++;
        case _lbrace:
          _open(TokenKind.openBrace, pos);
          pos++;
        case _rbrace:
          _close(TokenKind.closeBrace, TokenKind.openBrace, pos);
          pos++;
        case _semicolon:
          _add(TokenKind.semicolon, pos, ++pos);
        case _comma:
          _add(TokenKind.comma, pos, ++pos);
        case _colon:
          _add(TokenKind.colon, pos, ++pos);
        case _at:
          _add(TokenKind.at, pos, ++pos);
        case _hash:
          _add(TokenKind.hash, pos, ++pos);
        case _dot:
          if (_at1(pos + 1) == _dot) {
            if (_at1(pos + 2) == _dot) {
              if (_at1(pos + 3) == _question) {
                _add(TokenKind.ellipsisQuestion, pos, pos += 4);
              } else {
                _add(TokenKind.ellipsis, pos, pos += 3);
              }
            } else {
              _add(TokenKind.dotDot, pos, pos += 2);
            }
          } else if (_isDigit(_at1(pos + 1))) {
            pos = _scanNumber(pos);
            _add(TokenKind.number, start, pos);
          } else {
            _add(TokenKind.dot, pos, ++pos);
          }
        case _question:
          final c1 = _at1(pos + 1);
          if (c1 == _dot) {
            if (_at1(pos + 2) == _dot) {
              _add(TokenKind.questionDotDot, pos, pos += 3);
            } else {
              _add(TokenKind.questionDot, pos, pos += 2);
            }
          } else if (c1 == _question) {
            if (_at1(pos + 2) == _eq) {
              _add(TokenKind.operator, pos, pos += 3);
            } else {
              _add(TokenKind.questionQuestion, pos, pos += 2);
            }
          } else {
            _add(TokenKind.question, pos, ++pos);
          }
        case _eq:
          final c1 = _at1(pos + 1);
          if (c1 == _gt) {
            _add(TokenKind.arrow, pos, pos += 2);
          } else if (c1 == _eq) {
            _add(TokenKind.operator, pos, pos += 2);
          } else {
            _add(TokenKind.eq, pos, ++pos);
          }
        case _lt:
          final c1 = _at1(pos + 1);
          if (c1 == _eq) {
            _add(TokenKind.operator, pos, pos += 2);
          } else if (c1 == _lt) {
            _add(TokenKind.operator, pos, pos += _at1(pos + 2) == _eq ? 3 : 2);
          } else {
            _add(TokenKind.lt, pos, ++pos);
          }
        case _gt:
          var n = 1;
          while (n < 3 && _at1(pos + n) == _gt) {
            n++;
          }
          final hasEq = _at1(pos + n) == _eq;
          final int kind;
          if (n == 1) {
            kind = hasEq ? TokenKind.gtEq : TokenKind.gt;
          } else if (n == 2) {
            kind = hasEq ? TokenKind.gtGtEq : TokenKind.gtGt;
          } else {
            kind = hasEq ? TokenKind.gtGtGtEq : TokenKind.gtGtGt;
          }
          _add(kind, pos, pos += n + (hasEq ? 1 : 0));
        case _minus:
          final c1 = _at1(pos + 1);
          if (c1 == _minus || c1 == _eq) {
            _add(TokenKind.operator, pos, pos += 2);
          } else {
            _add(TokenKind.minus, pos, ++pos);
          }
        case _star:
          if (_at1(pos + 1) == _eq) {
            _add(TokenKind.operator, pos, pos += 2);
          } else {
            _add(TokenKind.star, pos, ++pos);
          }
        case _plus:
          final c1 = _at1(pos + 1);
          _add(TokenKind.operator, pos,
              pos += (c1 == _plus || c1 == _eq) ? 2 : 1);
        case _slash:
        case _percent:
        case _caret:
        case _bang:
          _add(TokenKind.operator, pos, pos += _at1(pos + 1) == _eq ? 2 : 1);
        case _tilde:
          if (_at1(pos + 1) == _slash) {
            _add(TokenKind.operator, pos, pos += _at1(pos + 2) == _eq ? 3 : 2);
          } else {
            _add(TokenKind.operator, pos, ++pos);
          }
        case _amp:
        case _pipe:
          final c1 = _at1(pos + 1);
          if (c1 == c) {
            _add(TokenKind.operator, pos, pos += _at1(pos + 2) == _eq ? 3 : 2);
          } else {
            _add(TokenKind.operator, pos, pos += c1 == _eq ? 2 : 1);
          }
        default:
          var e = pos + 1;
          // Keep surrogate pairs together.
          if (c >= 0xD800 && c <= 0xDBFF && e < len) e++;
          errors.add(DartScanError(
              'Unexpected character U+${c.toRadixString(16).padLeft(4, '0')}',
              pos,
              e));
          _add(TokenKind.error, pos, e);
          pos = e;
      }
    }
    _add(TokenKind.eof, len, len);
    // Guarantee lookahead slack past EOF: the parser may peek a few tokens
    // ahead without bounds checks; padding entries read as EOF at `len`.
    while (_kinds.length - _count < 8) {
      _grow();
    }
    for (var p = _count; p < _count + 8; p++) {
      _kinds[p] = TokenKind.eof;
      _starts[p] = len;
      _ends[p] = len;
      _matches[p] = -1;
    }
    // Unclosed brackets.
    while (_sp > 0) {
      final open = _stack[--_sp];
      _matches[open] = -1;
      errors.add(DartScanError(
          'Unmatched "${source[_starts[open]]}"', _starts[open], _ends[open]));
    }
    return TokenStream._(
        source, _kinds, _starts, _ends, _matches, _count, errors);
  }

  int _at1(int p) => p < _len ? source.codeUnitAt(p) : -1;

  void _add(int kind, int start, int end) {
    if (_count == _kinds.length) _grow();
    final i = _count++;
    _kinds[i] = kind;
    _starts[i] = start;
    _ends[i] = end;
  }

  void _grow() {
    final n = _kinds.length * 2;
    _kinds = Uint8List(n)..setRange(0, _count, _kinds);
    _starts = Int32List(n)..setRange(0, _count, _starts);
    _ends = Int32List(n)..setRange(0, _count, _ends);
    _matches = Int32List(n)..setRange(0, _count, _matches);
  }

  void _open(int kind, int pos) {
    final idx = _count;
    _add(kind, pos, pos + 1);
    _matches[idx] = -1;
    if (_sp == _stack.length) {
      _stack = Int32List(_sp * 2)..setRange(0, _sp, _stack);
    }
    _stack[_sp++] = idx;
  }

  void _close(int kind, int openKind, int pos) {
    final idx = _count;
    _add(kind, pos, pos + 1);
    _matches[idx] = -1;
    // Find the nearest matching opener; unwind mismatched ones.
    var s = _sp - 1;
    while (s >= 0 && _kinds[_stack[s]] != openKind) {
      s--;
    }
    if (s < 0) {
      errors.add(DartScanError('Unmatched "${source[pos]}"', pos, pos + 1));
      return;
    }
    for (var k = _sp - 1; k > s; k--) {
      final o = _stack[k];
      errors.add(DartScanError(
          'Unmatched "${source[_starts[o]]}"', _starts[o], _ends[o]));
    }
    final open = _stack[s];
    _sp = s;
    _matches[open] = idx;
    _matches[idx] = open;
  }

  int _skipBlockComment(int pos) {
    final src = source;
    final len = _len;
    final start = pos;
    var depth = 1;
    pos += 2;
    while (pos < len) {
      final c = src.codeUnitAt(pos);
      if (c == _star && pos + 1 < len && src.codeUnitAt(pos + 1) == _slash) {
        pos += 2;
        if (--depth == 0) return pos;
      } else if (c == _slash &&
          pos + 1 < len &&
          src.codeUnitAt(pos + 1) == _star) {
        pos += 2;
        depth++;
      } else {
        pos++;
      }
    }
    errors.add(DartScanError('Unterminated block comment', start, len));
    return len;
  }

  int _scanNumber(int pos) {
    final src = source;
    final len = _len;
    final c0 = src.codeUnitAt(pos);
    if (c0 == _0 && pos + 1 < len) {
      final x = src.codeUnitAt(pos + 1) | 0x20;
      if (x == 0x78 /* x */) {
        pos += 2;
        while (pos < len) {
          final c = src.codeUnitAt(pos);
          if (c == _underscore ||
              (c < 128 && (_charClass[c] & _cHexDigit) != 0)) {
            pos++;
          } else {
            break;
          }
        }
        return pos;
      }
    }
    pos = _digits(pos);
    if (pos + 1 < len &&
        src.codeUnitAt(pos) == _dot &&
        _isDigit(src.codeUnitAt(pos + 1))) {
      pos = _digits(pos + 1);
    }
    if (pos < len && (src.codeUnitAt(pos) | 0x20) == 0x65 /* e */) {
      var p = pos + 1;
      if (p < len) {
        final s = src.codeUnitAt(p);
        if (s == _plus || s == _minus) p++;
      }
      if (p < len && _isDigit(src.codeUnitAt(p))) {
        pos = _digits(p);
      }
    }
    return pos;
  }

  int _digits(int pos) {
    final src = source;
    final len = _len;
    while (pos < len) {
      final c = src.codeUnitAt(pos);
      if (_isDigit(c)) {
        pos++;
      } else if (c == _underscore) {
        // Digit separators: only consume when followed by more digits.
        var p = pos + 1;
        while (p < len && src.codeUnitAt(p) == _underscore) {
          p++;
        }
        if (p < len && _isDigit(src.codeUnitAt(p))) {
          pos = p;
        } else {
          break;
        }
      } else {
        break;
      }
    }
    return pos;
  }

  /// Scans a string literal whose opening quote is at [pos]. Returns the
  /// position after the closing quote.
  int _scanString(int pos, bool raw) =>
      scanStringLiteral(source, pos, raw, errors);
}

/// Scans a string literal whose opening quote is at [pos] in [src] (for raw
/// strings, [pos] points at the quote after the `r`). Returns the position
/// after the closing quote, recording problems in [errors].
int scanStringLiteral(
    String src, int pos, bool raw, List<DartScanError>? errors) {
  final len = src.length;
  final start = raw ? pos - 1 : pos;
  final q = src.codeUnitAt(pos);
  final triple = pos + 2 < len &&
      src.codeUnitAt(pos + 1) == q &&
      src.codeUnitAt(pos + 2) == q;
  if (triple) {
    pos += 3;
    while (pos < len) {
      final c = src.codeUnitAt(pos);
      if (c == q) {
        if (pos + 2 < len &&
            src.codeUnitAt(pos + 1) == q &&
            src.codeUnitAt(pos + 2) == q) {
          return pos + 3;
        }
        pos++;
      } else if (c == _backslash && !raw) {
        pos += 2;
      } else if (c == _dollar && !raw) {
        pos = skipInterpolation(src, pos, errors);
      } else {
        pos++;
      }
    }
    errors?.add(DartScanError('Unterminated string literal', start, len));
    return len;
  }
  pos++;
  while (pos < len) {
    final c = src.codeUnitAt(pos);
    if (c == q) return pos + 1;
    if (c == _lf || c == _cr) {
      errors?.add(DartScanError('Unterminated string literal', start, pos));
      return pos;
    }
    if (c == _backslash && !raw) {
      pos += 2;
    } else if (c == _dollar && !raw) {
      pos = skipInterpolation(src, pos, errors);
    } else {
      pos++;
    }
  }
  errors?.add(DartScanError('Unterminated string literal', start, len));
  return len;
}

/// At a `$` inside a string: skips `$ident` or `${ ... }` (with arbitrarily
/// nested strings/braces/comments). Returns the position after it.
int skipInterpolation(String src, int pos, List<DartScanError>? errors) {
  final len = src.length;
  final next = pos + 1 < len ? src.codeUnitAt(pos + 1) : -1;
  if (next == _lbrace) return skipBraceExpression(src, pos + 2, errors);
  if (next >= 0 && next != _dollar && _isIdentStart(next)) {
    var p = pos + 2;
    while (p < len) {
      final c = src.codeUnitAt(p);
      if (c != _dollar && _isIdentPart(c)) {
        p++;
      } else {
        break;
      }
    }
    return p;
  }
  return pos + 1;
}

/// Skips Dart code starting just after a `{` until the matching `}`; returns
/// the position after that `}`.
int skipBraceExpression(String src, int pos, List<DartScanError>? errors) {
  final len = src.length;
  final start = pos;
  var depth = 1;
  while (pos < len) {
    final c = src.codeUnitAt(pos);
    if (c == _lbrace) {
      depth++;
      pos++;
    } else if (c == _rbrace) {
      pos++;
      if (--depth == 0) return pos;
    } else if (c == _sq || c == _dq) {
      pos = scanStringLiteral(src, pos, false, errors);
    } else if (c == _slash && pos + 1 < len) {
      final c1 = src.codeUnitAt(pos + 1);
      if (c1 == _slash) {
        pos += 2;
        while (pos < len) {
          final ch = src.codeUnitAt(pos);
          if (ch == _lf || ch == _cr) break;
          pos++;
        }
      } else if (c1 == _star) {
        var d = 1;
        pos += 2;
        while (pos < len && d > 0) {
          final ch = src.codeUnitAt(pos);
          if (ch == _star &&
              pos + 1 < len &&
              src.codeUnitAt(pos + 1) == _slash) {
            d--;
            pos += 2;
          } else if (ch == _slash &&
              pos + 1 < len &&
              src.codeUnitAt(pos + 1) == _star) {
            d++;
            pos += 2;
          } else {
            pos++;
          }
        }
      } else {
        pos++;
      }
    } else if (_isIdentStart(c)) {
      final s = pos;
      pos++;
      while (pos < len && _isIdentPart(src.codeUnitAt(pos))) {
        pos++;
      }
      if (c == _r && pos == s + 1 && pos < len) {
        final q = src.codeUnitAt(pos);
        if (q == _sq || q == _dq)
          pos = scanStringLiteral(src, pos, true, errors);
      }
    } else {
      pos++;
    }
  }
  errors
      ?.add(DartScanError('Unterminated string interpolation', start - 2, len));
  return len;
}
