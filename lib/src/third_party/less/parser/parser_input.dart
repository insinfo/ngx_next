// Port of less.js `lib/less/parser/parser-input.js`. Apache License 2.0, see LICENSE.
//
// Upstream matches regular expressions against the rest of the input. Here the
// rules scan its code units from [i], and then call [advance] where upstream
// skips the match: the positions at which white space and comments are
// absorbed, and the furthest one (which is that of the errors), are the same.

import '../js.dart';

/// A comment found between tokens.
typedef CommentToken = ({int index, String text, bool isLineComment});

/// A string in the result of [ParserInput.parseUntil], with its quotes.
class QuotedText {
  const QuotedText(this.quote, this.text);
  final String quote;
  final String text;
}

/// What [ParserInput.parseUntil] found: the groups (each a [String] or a
/// [QuotedText]) before the token; or the missing character.
class RawText {
  const RawText(this.groups, this.bareVariableIndex) : expected = null;
  const RawText.missing(String this.expected)
      : groups = const [],
        bareVariableIndex = null;

  final List<Object> groups;

  /// The offset of the first `@name` that is not in parentheses.
  final int? bareVariableIndex;
  final String? expected;
}

class ParserInput {
  ParserInput(this.text) {
    advance(0);
  }

  final String text;

  /// The current offset. It may be one more than the length of [text].
  int i = 0;

  /// Whether the end was reached, even if the parser went back since.
  bool finished = false;
  bool autoCommentAbsorb = true;
  final List<CommentToken> commentStore = [];

  final List<int> _saveStack = [];

  /// The furthest offset the parser has gone to, and the probable cause.
  int _furthest = 0;
  String? _furthestPossibleErrorMessage;

  /// The code unit at [position], or -1 outside of the text.
  int at(int position) => position >= 0 && position < text.length ? text.codeUnitAt(position) : -1;

  /// Moves past a token of [length], and the white space and comments after it
  /// (upstream's `skipWhitespace`).
  void advance(int length) {
    final text = this.text;
    final end = text.length;
    var i = this.i + length;
    loop:
    for (; i < end; i++) {
      switch (text.codeUnitAt(i)) {
        case 0x20 || 0x0A || 0x09 || 0x0D:
          break;
        case 0x2F when autoCommentAbsorb: // /
          final next = i + 1 < end ? text.codeUnitAt(i + 1) : -1;
          if (next == 0x2F) {
            var newLine = text.indexOf('\n', i + 2);
            if (newLine < 0) newLine = end;
            commentStore.add((index: i, text: text.substring(i, newLine), isLineComment: true));
            i = newLine;
            break;
          } else if (next == 0x2A) {
            final close = text.indexOf('*/', i + 2);
            if (close >= 0) {
              commentStore.add((index: i, text: text.substring(i, close + 2), isLineComment: false));
              i = close + 1;
              break;
            }
          }
          break loop;
        default:
          break loop;
      }
    }
    this.i = i;
    if (i >= end) finished = true;
  }

  void save() => _saveStack.add(i);

  void restore([String? possibleErrorMessage]) {
    if (i > _furthest || (i == _furthest && possibleErrorMessage != null && _furthestPossibleErrorMessage == null)) {
      _furthest = i;
      _furthestPossibleErrorMessage = possibleErrorMessage;
    }
    if (_saveStack.isEmpty) jsUndefined('current');
    i = _saveStack.removeLast();
  }

  /// As upstream, some rules forget more states than they saved.
  void forget() {
    if (_saveStack.isNotEmpty) _saveStack.removeLast();
  }

  bool isWhitespace([int offset = 0]) {
    final c = at(i + offset);
    return c == 0x20 || c == 0x0D || c == 0x09 || c == 0x0A;
  }

  /// Takes the text up to [end], a match that starts at [i].
  String take(int end) {
    final match = text.substring(i, end);
    advance(end - i);
    return match;
  }

  /// Takes what [pattern] matches here. Only for the rules that are seldom
  /// tried.
  RegExpMatch? re(RegExp pattern) {
    if (i > text.length) return null;
    final match = pattern.matchAsPrefix(text, i);
    if (match == null) return null;
    advance(match.end - match.start);
    return match as RegExpMatch;
  }

  /// Takes the character [c].
  bool char(int c) {
    if (at(i) != c) return false;
    advance(1);
    return true;
  }

  bool peekChar(int c) => at(i) == c;

  bool peek(String token) => i <= text.length && text.startsWith(token, i);

  /// Takes [token].
  bool str(String token) {
    if (!peek(token)) return false;
    advance(token.length);
    return true;
  }

  /// The end of the string that starts at [start], or -1.
  int _quotedEnd(int start) {
    final quote = at(start);
    if (quote != 0x27 && quote != 0x22) return -1;
    for (var i = start + 1; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x5C) {
        i++;
      } else if (c == quote) {
        return i + 1;
      }
    }
    return -1;
  }

  /// Takes a string, with its quotes.
  String? quoted() {
    final end = _quotedEnd(i);
    return end == -1 ? null : take(end);
  }

  /// Permissive parsing. Ignores everything except matching {} [] () and quotes
  /// until matching token (outside of blocks)
  RawText? parseUntil(bool Function(int c) isEnd, {bool detectBareVariable = false}) {
    var inComment = false;
    var blockDepth = 0;
    var parenDepth = 0;
    int? bareVariable;
    final blockStack = <int>[];
    final groups = <Object>[];
    final start = this.i;
    var last = start;
    for (var i = start; i <= text.length; i++) {
      final c = at(i);
      if (blockDepth == 0 && c != -1 && isEnd(c)) {
        groups.add(i > last ? text.substring(last, i) : ' ');
        advance(i - start);
        return RawText(groups, bareVariable);
      }
      if (inComment) {
        if (c == 0x2A && at(i + 1) == 0x2F) {
          i++;
          blockDepth--;
          inComment = false;
        }
        continue;
      }
      if (detectBareVariable && bareVariable == null && c == 0x40 && parenDepth == 0 && isNameChar(at(i + 1))) {
        // A bare `@ident` (not `@{interpolation}`) outside any `(...)`:
        // a structural reference. Strings/comments are already skipped above.
        bareVariable = i;
      }
      switch (c) {
        case 0x5C: // \
          i++;
          final end = i + 1 < text.length ? i + 1 : text.length;
          groups.add(last < end ? text.substring(last, end) : '');
          last = i + 1;
        case 0x2F: // /
          if (at(i + 1) == 0x2A) {
            i++;
            inComment = true;
            blockDepth++;
          }
        case 0x27 || 0x22:
          final end = _quotedEnd(i);
          if (end == -1) {
            advance(i - start);
            return RawText.missing(String.fromCharCode(c));
          }
          groups
            ..add(text.substring(last, i))
            ..add(QuotedText(String.fromCharCode(c), text.substring(i, end)));
          i = end - 1;
          last = end;
        case 0x7B: // {
          blockStack.add(0x7D);
          blockDepth++;
        case 0x28: // (
          blockStack.add(0x29);
          blockDepth++;
          parenDepth++;
        case 0x5B: // [
          blockStack.add(0x5D);
          blockDepth++;
        case 0x7D || 0x29 || 0x5D:
          final expected = blockStack.isEmpty ? -1 : blockStack.removeLast();
          if (c != expected) {
            // move the parser to the error and return expected
            advance(i - start);
            return expected == -1 ? null : RawText.missing(String.fromCharCode(expected));
          }
          blockDepth--;
          if (c == 0x29 && parenDepth > 0) parenDepth--;
      }
    }
    return null;
  }

  /// The current character, or an empty string at the end.
  String get currentChar => i < text.length ? text[i] : '';

  bool peekNotNumeric() {
    final c = at(i);
    // Is the first char of the dimension 0-9, '.', '+' or '-'
    return c != -1 && (c > 0x39 || c < 0x2B || c == 0x2F || c == 0x2C);
  }

  /// How the parsing ended.
  ({bool isFinished, int furthest, String? possibleErrorMessage, bool furthestReachedEnd, String furthestChar}) end() {
    final isFinished = i >= text.length;
    String? message;
    if (i < _furthest) {
      message = _furthestPossibleErrorMessage;
      i = _furthest;
    }
    return (
      isFinished: isFinished,
      furthest: i,
      possibleErrorMessage: message,
      furthestReachedEnd: i >= text.length - 1,
      furthestChar: currentChar,
    );
  }
}
