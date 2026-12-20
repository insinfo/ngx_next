// Ported from esbuild v0.28.2 `internal/css_parser/css_parser_media.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

part of 'parser.dart';

const int _mediaWithOr = 0;
const int _mediaWithoutOr = 1;

extension MediaParser on Parser {
  // Reference: https://drafts.csswg.org/mediaqueries-4/
  List<MediaQuery> parseMediaQueryListUntil(bool Function(int kind) stop) {
    final queries = <MediaQuery>[];
    eat(T.whitespace);
    while (!peek(T.endOfFile) && !stop(current().kind)) {
      final start = index;
      var query = _parseMediaQuery();
      if (query == null) {
        // If parsing failed, parse an arbitrary sequence of tokens instead.
        index = start;
        final loc = current().start;
        while (!peek(T.endOfFile) && !stop(current().kind) && !peek(T.comma)) {
          parseComponentValue();
        }
        final tokens = convertTokens(start, index);
        query = MediaQuery(loc, MQArbitraryTokens(tokens));
      }
      queries.add(query);
      eat(T.whitespace);
      if (!eat(T.comma)) break;
      eat(T.whitespace);
    }
    return queries;
  }

  MediaQuery? _parseMediaQuery() {
    final loc = current().start;

    // Check for a media condition first.
    if (_looksLikeMediaCondition()) {
      return _parseMediaCondition(_mediaWithOr);
    }

    // Parse the media type and potentially the leading "not" or "only".
    var mediaType = decoded();
    if (!peek(T.ident)) {
      expect(T.ident);
      return null;
    }
    var op = mqTypeOpNone;
    if (equalFold(mediaType, 'not')) {
      op = mqTypeOpNot;
    } else if (equalFold(mediaType, 'only')) {
      op = mqTypeOpOnly;
    }
    if (op != mqTypeOpNone) {
      advance();
      eat(T.whitespace);
      mediaType = decoded();
      if (!peek(T.ident)) {
        expect(T.ident);
        return null;
      }
    }

    // The <media-type> production does not include the keywords "only",
    // "not", "and", "or", and "layer".
    if (equalFold(mediaType, 'only') ||
        equalFold(mediaType, 'not') ||
        equalFold(mediaType, 'and') ||
        equalFold(mediaType, 'or') ||
        equalFold(mediaType, 'layer')) {
      unexpected();
      return null;
    }
    advance();
    eat(T.whitespace);

    // Potentially parse a chain of "and" operators.
    MediaQuery? andOrNull;
    if (peek(T.ident) && equalFold(decoded(), 'and')) {
      advance();
      eat(T.whitespace);
      andOrNull = _parseMediaCondition(_mediaWithoutOr);
      if (andOrNull == null) return null;
    }

    return MediaQuery(loc, MQType(op, mediaType, andOrNull));
  }

  bool _looksLikeMediaCondition() {
    final kind = current().kind;
    return kind == T.openParen ||
        kind == T.function ||
        (kind == T.ident &&
            equalFold(decoded(), 'not') &&
            next().kind == T.whitespace &&
            at(index + 2).kind == T.openParen);
  }

  MediaQuery? _parseMediaCondition(int or) {
    final loc = current().start;

    // Handle a leading "not".
    if (peek(T.ident) && equalFold(decoded(), 'not')) {
      advance();
      eat(T.whitespace);
      final inner = _parseMediaInParens();
      if (inner == null) return null;
      return _maybeSimplifyMediaNot(loc, inner);
    }

    // Parse the first term.
    final first = _parseMediaInParens();
    if (first == null) return null;
    eat(T.whitespace);

    // Potentially parse a chain of "and" or "or" operators.
    if (peek(T.ident)) {
      final keyword = decoded();
      if (equalFold(keyword, 'and') ||
          (or == _mediaWithOr && equalFold(keyword, 'or'))) {
        // esbuild checks the byte length: "or" is 2, "and" is 3.
        final op = keyword.length == 2 ? mqBinaryOpOr : mqBinaryOpAnd;
        var inner = _appendMediaTerm(<MediaQuery>[], first, op);
        while (true) {
          advance();
          eat(T.whitespace);
          final next = _parseMediaInParens();
          if (next == null) return null;
          inner = _appendMediaTerm(inner, next, op);
          eat(T.whitespace);
          if (!peek(T.ident) || !equalFold(decoded(), keyword)) break;
        }
        return MediaQuery(loc, MQBinary(op, inner));
      }
    }

    return first;
  }

  List<MediaQuery> _appendMediaTerm(
      List<MediaQuery> inner, MediaQuery term, int op) {
    // "(a and b) and c" => "a and b and c"
    // "(a or b) or c" => "a or b or c"
    final binary = term.data;
    if (binary is MQBinary && binary.op == op && minifySyntax) {
      return inner..addAll(binary.terms);
    } else {
      return inner..add(term);
    }
  }

  MediaQuery? _parseMediaInParens() {
    eat(T.whitespace);
    final start = index;

    // Consume the opening token.
    final isFunction = eat(T.function);
    if (!isFunction && !expect(T.openParen)) return null;
    eat(T.whitespace);

    // Handle a media condition.
    if (!isFunction && _looksLikeMediaCondition()) {
      final inner = _parseMediaCondition(_mediaWithOr);
      if (inner == null) return null;
      eat(T.whitespace);
      if (!expect(T.closeParen)) return null;
      return inner;
    }

    // Scan over the remaining tokens.
    while (!peek(T.closeParen) && !peek(T.endOfFile)) {
      parseComponentValue();
    }
    final end = index;
    if (!expect(T.closeParen)) return null;
    final tokens = convertTokens(start, end);
    final loc = tokens[0].loc;

    // Potentially pattern-match the tokens inside the parentheses.
    if (!isFunction && tokens.length == 1) {
      final children = tokens[0].children;
      if (children != null) {
        final plain = parsePlainOrBooleanMediaFeature(children);
        if (plain != null) return MediaQuery(loc, plain);
        final range = parseRangeMediaFeature(children);
        if (range != null) {
          if (options.lowers(CssFeature.mediaRange)) {
            final terms = [
              if (range.beforeCmp != MQCmp.none)
                _lowerMediaRange(range.nameLoc, range.name, MQCmp.reverse(range.beforeCmp), range.before),
              if (range.afterCmp != MQCmp.none)
                _lowerMediaRange(range.nameLoc, range.name, range.afterCmp, range.after),
            ];
            return terms.length == 1 ? terms[0] : MediaQuery(loc, MQBinary(mqBinaryOpAnd, terms));
          }
          return MediaQuery(loc, range);
        }
      }
    }
    return MediaQuery(loc, MQArbitraryTokens(tokens));
  }

  static MediaQuery _lowerMediaRange(int loc, String name, int cmp, List<Token> value) {
    MediaQuery plain(String name) => MediaQuery(loc, MQPlainOrBoolean(name, value));
    return switch (cmp) {
      // "foo <= 123" => "max-foo: 123"
      MQCmp.le => plain('max-$name'),
      // "foo >= 123" => "min-foo: 123"
      MQCmp.ge => plain('min-$name'),
      // "foo < 123" => "not (min-foo: 123)"
      MQCmp.lt => MediaQuery(loc, MQNot(plain('min-$name'))),
      // "foo > 123" => "not (max-foo: 123)"
      MQCmp.gt => MediaQuery(loc, MQNot(plain('max-$name'))),
      // "foo = 123" => "foo: 123"
      _ => plain(name),
    };
  }

  MediaQuery _maybeSimplifyMediaNot(int loc, MediaQuery inner) {
    if (minifySyntax) {
      switch (inner.data) {
        case final MQNot data:
          // "not (not a)" => "a"
          // "not (not (not a))" => "not a"
          return data.inner;

        case final MQBinary data:
          // "not ((not a) and (not b))" => "a or b"
          // "not ((not a) or (not b))" => "a and b"
          final terms = <MediaQuery>[];
          for (final term in data.terms) {
            final not = term.data;
            if (not is MQNot) {
              terms.add(not.inner);
            } else {
              break;
            }
          }
          if (terms.length == data.terms.length) {
            data.op ^= 1;
            data.terms = terms;
            return inner;
          }

        case final MQRange data:
          if ((data.beforeCmp == MQCmp.none && data.afterCmp != MQCmp.eq) ||
              (data.afterCmp == MQCmp.none && data.beforeCmp != MQCmp.eq)) {
            data.beforeCmp = MQCmp.flip(data.beforeCmp);
            data.afterCmp = MQCmp.flip(data.afterCmp);
            return inner;
          }

        default:
      }
    }
    return MediaQuery(loc, MQNot(inner));
  }
}

MQPlainOrBoolean? parsePlainOrBooleanMediaFeature(List<Token> tokens) {
  if (tokens.length == 1 && tokens[0].kind == T.ident) {
    return MQPlainOrBoolean(tokens[0].text, null);
  }
  if (tokens.length >= 3 &&
      tokens[0].kind == T.ident &&
      tokens[1].kind == T.colon) {
    final (value, rest) = scanMediaValue(tokens, 2);
    if (rest == tokens.length) {
      return MQPlainOrBoolean(tokens[0].text, value);
    }
  }
  return null;
}

MQRange? parseRangeMediaFeature(List<Token> tokens) {
  final (first, i1) = scanMediaValue(tokens, 0);
  if (first.isNotEmpty) {
    final (firstCmp, i2) = scanMediaComparison(tokens, i1);
    if (firstCmp != MQCmp.none) {
      final (second, i3) = scanMediaValue(tokens, i2);
      if (second.isNotEmpty) {
        if (i3 == tokens.length) {
          final firstIdent = isSingleIdent(first);
          if (firstIdent != null) {
            return MQRange(const [], MQCmp.none, firstIdent.$1, firstIdent.$2,
                firstCmp, second);
          }
          final secondIdent = isSingleIdent(second);
          if (secondIdent != null) {
            return MQRange(first, firstCmp, secondIdent.$1, secondIdent.$2,
                MQCmp.none, const []);
          }
        } else {
          final secondIdent = isSingleIdent(second);
          if (secondIdent != null) {
            final (secondCmp, i4) = scanMediaComparison(tokens, i3);
            if (secondCmp != MQCmp.none) {
              final f = MQCmp.dir(firstCmp);
              final s = MQCmp.dir(secondCmp);
              if ((f < 0 && s < 0) || (f > 0 && s > 0)) {
                final (third, i5) = scanMediaValue(tokens, i4);
                if (third.isNotEmpty && i5 == tokens.length) {
                  return MQRange(first, firstCmp, secondIdent.$1,
                      secondIdent.$2, secondCmp, third);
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

(String, int)? isSingleIdent(List<Token> tokens) {
  if (tokens.length == 1 && tokens[0].kind == T.ident) {
    return (tokens[0].text, tokens[0].loc);
  }
  return null;
}

/// esbuild `scanMediaComparison` over `tokens[start:]`: the comparison and
/// the index of the remaining tokens.
(int, int) scanMediaComparison(List<Token> tokens, int start) {
  final n = tokens.length - start;
  if (n >= 1) {
    final t0 = tokens[start];
    switch (t0.kind) {
      case T.delimEquals:
        return (MQCmp.eq, start + 1);

      case T.delimLessThan:
        // Handle "<=" or "<".
        if (n >= 2 &&
            tokens[start + 1].kind == T.delimEquals &&
            ((t0.whitespace & whitespaceAfter) |
                    (tokens[start + 1].whitespace & whitespaceBefore)) ==
                0) {
          return (MQCmp.le, start + 2);
        }
        return (MQCmp.lt, start + 1);

      case T.delimGreaterThan:
        // Handle ">=" or ">".
        if (n >= 2 &&
            tokens[start + 1].kind == T.delimEquals &&
            ((t0.whitespace & whitespaceAfter) |
                    (tokens[start + 1].whitespace & whitespaceBefore)) ==
                0) {
          return (MQCmp.ge, start + 2);
        }
        return (MQCmp.gt, start + 1);
    }
  }
  return (MQCmp.none, start);
}

/// esbuild `scanMediaValue` over `tokens[start:]`: the value and the index
/// of the remaining tokens. Like esbuild, this trims the whitespace of the
/// value's endpoints in place (the tokens alias the parent's children).
(List<Token>, int) scanMediaValue(List<Token> tokens, int start) {
  var n = 0;
  final len = tokens.length - start;

  if (len >= 1) {
    switch (tokens[start].kind) {
      case T.dimension || T.ident:
        n = 1;

      case T.number:
        // Potentially recognize a ratio which is "<number> / <number>".
        if (len >= 3 &&
            tokens[start + 1].kind == T.delimSlash &&
            tokens[start + 2].kind == T.number) {
          n = 3;
        } else {
          n = 1;
        }
    }
  }

  // Trim whitespace at the endpoints.
  if (n > 0) {
    tokens[start] = tokens[start]
        .withWhitespace(tokens[start].whitespace & ~whitespaceBefore);
    final last = start + n - 1;
    tokens[last] =
        tokens[last].withWhitespace(tokens[last].whitespace & ~whitespaceAfter);
  }

  return (tokens.sublist(start, start + n), start + n);
}
