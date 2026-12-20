// The usages of a member in the Dart code of its class.
//
// The scanner does not parse the bodies of members. This walks their tokens as
// statements and expressions, as far as telling which names are the member's
// takes: the variables, parameters, local functions and patterns that declare
// the name again, with their scopes, and the interpolations of the strings.
import '../compiler/dart_scanner/dart_scanner.dart';

/// The offsets in [source] where the body of [c] names its instance or static
/// member [name] (`name`, `this.name`, `super.name`), without its declarations.
Set<int> memberUsages(String source, DartClassInfo c, String name) {
  final walker = _Walker(source, name);
  for (final f in c.fields) {
    walker.field(f.offset, f.nameOffset, f.end);
  }
  for (final m in c.methods) {
    walker.member(m.offset, m.nameOffset, m.end);
  }
  for (final k in c.constructors) {
    walker.member(k.offset, k.nameOffset, k.end, isConstructor: true);
  }
  return walker.usages;
}

/// The words that start an expression where a type could: `await name;`.
const Set<String> _notTypes = {
  'return', 'await', 'yield', 'throw', 'assert', 'new', 'const', 'is', 'as', 'in', 'case', 'when', 'else', 'if', //
  'for', 'while', 'do', 'switch', 'try', 'rethrow', 'break', 'continue', 'this', 'super', 'null', 'true', 'false',
};

class _Walker {
  _Walker(this.source, this.name);
  final String source;
  final String name;
  final Set<int> usages = {};

  // The tokens of the region being walked (a member, or the code of an
  // interpolation), which starts at [base].
  TokenStream t = tokenize('');
  int base = 0;

  void _region(int start, int end, void Function(int end) walk) {
    final (tokens, offset) = (t, base);
    t = tokenize(source.substring(start, end));
    base = start;
    walk(t.eofIndex);
    t = tokens;
    base = offset;
  }

  int _kind(int i) => i < 0 || i >= t.length ? TokenKind.eof : t.kinds[i];
  bool _is(int i, String word) => _kind(i) == TokenKind.identifier && t.isWord(i, word);
  bool _isName(int i) => _is(i, name);
  bool _isAny(int i, Set<String> words) => _kind(i) == TokenKind.identifier && words.contains(t.lexeme(i));

  /// The token after the bracket closing the one at [i], at most [end].
  int _close(int i, int end) => t.matches[i] < 0 || t.matches[i] > end ? end : t.matches[i];
  int _after(int i, int end) => TokenKind.isOpenBracket(_kind(i)) ? _close(i, end - 1) + 1 : i + 1;

  void _use(int i) => usages.add(base + t.starts[i]);

  // Members -------------------------------------------------------------------

  void field(int start, int nameOffset, int end) => _region(start, end, (n) {
        for (var i = 0; i < n; i++) {
          if (base + t.starts[i] == nameOffset) return expression(i + 1, n, false);
        }
      });

  void member(int start, int nameOffset, int end, {bool isConstructor = false}) => _region(start, end, (n) {
        var i = 0;
        while (i < n && base + t.starts[i] < nameOffset) {
          i++;
        }
        expression(0, i, false); // The annotations.
        while (i < n && _kind(i) != TokenKind.openParen && _kind(i) != TokenKind.openBrace && _kind(i) != TokenKind.arrow) {
          i++;
        }
        var shadowed = false;
        if (_kind(i) == TokenKind.openParen) {
          final close = _close(i, n);
          shadowed = parameters(i + 1, close);
          i = close + 1;
        }
        if (isConstructor && _kind(i) == TokenKind.colon) i = _initializers(i, n, shadowed);
        _body(i, n, shadowed);
      });

  /// Walks the initializers of a constructor, from their `:`; the index of its
  /// body.
  int _initializers(int i, int end, bool shadowed) {
    var from = i + 1;
    for (i = from; i < end; i = _after(i, end)) {
      if (_kind(i) == TokenKind.openBrace && _close(i, end) == end - 1 || _kind(i) == TokenKind.semicolon) break;
      // The fields are not in the scope of the parameters.
      if (_isName(i) && _kind(i + 1) == TokenKind.eq && (_kind(i - 1) == TokenKind.colon || _kind(i - 1) == TokenKind.comma)) {
        expression(from, i, shadowed);
        _use(i);
        from = i + 1;
      }
    }
    expression(from, i, shadowed);
    return i;
  }

  /// Walks the body of a function: `[async] { ... }`, `[async] => ...` or `;`.
  /// The index after it.
  int _body(int i, int end, bool shadowed) {
    i = _modifiers(i);
    if (_kind(i) == TokenKind.openBrace) {
      block(i, end, shadowed);
      return _after(i, end);
    }
    if (_kind(i) != TokenKind.arrow) return i;
    final to = _expressionEnd(i + 1, end);
    expression(i + 1, to, shadowed);
    return to;
  }

  int _modifiers(int i) {
    if (!_is(i, 'async') && !_is(i, 'sync')) return i;
    return _kind(i + 1) == TokenKind.star ? i + 2 : i + 1;
  }

  /// Walks the parameters in [i, end); whether one of them is [name] (an
  /// initializing formal is the field).
  bool parameters(int i, int end) {
    var declared = false;
    var last = -1;
    for (; i < end; i = _after(i, end)) {
      switch (_kind(i)) {
        case TokenKind.openBrace || TokenKind.openBracket when last < 0 || _kind(i - 1) == TokenKind.comma:
          declared = parameters(i + 1, _close(i, end)) || declared;
        case TokenKind.eq || TokenKind.colon:
          declared = declared || _isParameter(last);
          final to = _expressionEnd(i + 1, end);
          expression(i + 1, to, false);
          i = to - 1;
          last = -1;
        case TokenKind.comma:
          declared = declared || _isParameter(last);
          last = -1;
        case TokenKind.identifier:
          last = i;
      }
    }
    return declared || _isParameter(last);
  }

  bool _isParameter(int i) {
    if (i < 0 || !_isName(i)) return false;
    if (_kind(i - 1) != TokenKind.dot) return true;
    _use(i);
    return false;
  }

  // Statements ----------------------------------------------------------------

  /// Walks the block at [open]. Its declarations are in scope in the whole of
  /// it.
  void block(int open, int end, bool shadowed) => statements(open + 1, _close(open, end), shadowed);

  void statements(int i, int end, bool shadowed) {
    final ranges = <(int, int)>[];
    while (i < end) {
      final to = statementEnd(i, end);
      ranges.add((i, to));
      shadowed = shadowed || declares(i, to);
      i = to;
    }
    for (final (from, to) in ranges) {
      statement(from, to, shadowed);
    }
  }

  /// The index after the statement at [i].
  int statementEnd(int i, int end) {
    if (i >= end) return end;
    if (_kind(i) == TokenKind.openBrace) return _after(i, end);
    if (_kind(i) != TokenKind.identifier) return _simpleEnd(i, end);
    if (_kind(i + 1) == TokenKind.colon && !_is(i, 'default')) return statementEnd(i + 2, end);
    switch (t.lexeme(i)) {
      case 'if' when _kind(i + 1) == TokenKind.openParen:
        final to = statementEnd(_after(i + 1, end), end);
        return _is(to, 'else') && to < end ? statementEnd(to + 1, end) : to;
      case 'await' when _is(i + 1, 'for'):
        return statementEnd(i + 1, end);
      case 'for' || 'while' when _kind(i + 1) == TokenKind.openParen:
        return statementEnd(_after(i + 1, end), end);
      case 'do':
        return _simpleEnd(statementEnd(i + 1, end), end);
      case 'switch' when _kind(i + 1) == TokenKind.openParen && _kind(_after(i + 1, end)) == TokenKind.openBrace:
        return _after(_after(i + 1, end), end);
      case 'try' when _kind(i + 1) == TokenKind.openBrace:
        i = _after(i + 1, end);
        while (i < end && _isAny(i, const {'on', 'catch', 'finally'})) {
          while (i < end && _kind(i) != TokenKind.openBrace) {
            i = _after(i, end);
          }
          i = _after(i, end);
        }
        return i > end ? end : i;
    }
    return _simpleEnd(i, end);
  }

  /// The end of a declaration or of an expression statement.
  int _simpleEnd(int i, int end) {
    final function = _localFunction(i, end);
    if (function != null) {
      final body = _modifiers(_after(function.parameters, end));
      if (_kind(body) == TokenKind.openBrace) return _after(body, end);
    }
    while (i < end && _kind(i) != TokenKind.semicolon) {
      i = _after(i, end);
    }
    return i < end ? i + 1 : end;
  }

  /// The local function declared at [i]: its name and the `(` of its
  /// parameters.
  ({int name, int parameters})? _localFunction(int i, int end) {
    final type = _type(i, end);
    for (final at in [i, if (type != null) type]) {
      if (_kind(at) != TokenKind.identifier || _isAny(at, _notTypes)) continue;
      final open = _kind(at + 1) == TokenKind.lt ? _typeArguments(at + 1, end) : at + 1;
      if (open == null || _kind(open) != TokenKind.openParen) continue;
      final body = _modifiers(_after(open, end));
      if (_kind(body) == TokenKind.openBrace || _kind(body) == TokenKind.arrow) return (name: at, parameters: open);
    }
    return null;
  }

  /// The index after the type at [i], or null when there is none.
  int? _type(int i, int end) {
    if (i >= end) return null;
    if (_kind(i) == TokenKind.openParen) {
      i = _after(i, end); // A record type.
    } else if (_kind(i) == TokenKind.identifier && !_isAny(i, _notTypes)) {
      if (!_is(i, 'Function')) i++;
      if (_kind(i) == TokenKind.dot && _kind(i + 1) == TokenKind.identifier) i += 2;
      if (_kind(i) == TokenKind.lt) {
        final to = _typeArguments(i, end);
        if (to == null) return null;
        i = to;
      }
    } else {
      return null;
    }
    if (_kind(i) == TokenKind.question) i++;
    while (_is(i, 'Function') && i < end) {
      var open = i + 1;
      if (_kind(open) == TokenKind.lt) {
        final to = _typeArguments(open, end);
        if (to == null) return null;
        open = to;
      }
      if (_kind(open) != TokenKind.openParen) break;
      i = _after(open, end);
      if (_kind(i) == TokenKind.question) i++;
    }
    return i;
  }

  /// The index after the type arguments or parameters at [i], or null when that
  /// `<` is an operator.
  int? _typeArguments(int i, int end) {
    var depth = 0;
    for (; i < end; i = _after(i, end)) {
      final kind = _kind(i);
      if (kind == TokenKind.lt) {
        depth++;
      } else if (TokenKind.gtCount(kind) case final count when count > 0) {
        depth -= count;
        if (depth <= 0) return i + 1;
      } else if (!const {
        TokenKind.identifier, TokenKind.comma, TokenKind.dot, TokenKind.question, TokenKind.openParen, TokenKind.openBrace, //
        TokenKind.openBracket, TokenKind.at,
      }.contains(kind)) {
        return null;
      }
    }
    return null;
  }

  /// Whether the statement (or the head of a `for`) in [i, end) declares
  /// [name] in the block (or loop) it is in.
  bool declares(int i, int end) {
    while (_kind(i) == TokenKind.at && i < end) {
      i += 2;
      while (_kind(i) == TokenKind.dot) {
        i += 2;
      }
      if (_kind(i) == TokenKind.openParen) i = _after(i, end);
    }
    final function = _localFunction(i, end);
    if (function != null) return _isName(function.name);
    var typed = false;
    while (_isAny(i, const {'late', 'final', 'var', 'const'}) && i < end) {
      typed = true;
      i++;
    }
    if (typed) {
      final pattern = _patternEnd(i, end);
      if (pattern != null) return patternDeclares(i, pattern, isDeclaration: true);
    }
    final type = _type(i, end);
    // Without a type, what reads as one is the name.
    var at = type != null && _kind(type) == TokenKind.identifier && !_is(type, 'in') ? type : (typed ? i : null);
    while (at != null && at < end) {
      final next = _kind(at + 1);
      if (_kind(at) != TokenKind.identifier ||
          !(next == TokenKind.eq || next == TokenKind.comma || next == TokenKind.semicolon || _is(at + 1, 'in'))) {
        return false;
      }
      if (_isName(at)) return true;
      at = at + 1;
      while (at! < end && _kind(at) != TokenKind.comma && _kind(at) != TokenKind.semicolon) {
        at = _after(at, end);
      }
      if (_kind(at) != TokenKind.comma) return false;
      at++;
    }
    return false;
  }

  /// The end of the pattern at [i] in `final (a, b) = ...` or
  /// `final Point(:x) in ...`, or null when a name is declared.
  int? _patternEnd(int i, int end) {
    var open = i;
    if (_kind(i) == TokenKind.identifier) {
      open++;
      if (_kind(open) == TokenKind.dot) open += 2;
      if (_kind(open) == TokenKind.lt) open = _typeArguments(open, end) ?? open;
      if (_kind(open) != TokenKind.openParen) return null;
    } else if (_kind(i) == TokenKind.lt) {
      open = _typeArguments(i, end) ?? i;
    }
    if (!TokenKind.isOpenBracket(_kind(open))) return null;
    final to = _after(open, end);
    return _kind(to) == TokenKind.eq || _is(to, 'in') ? to : null;
  }

  /// Whether the pattern in [i, end) declares [name]; in one of a declaration,
  /// every name is a variable.
  bool patternDeclares(int i, int end, {bool isDeclaration = false}) {
    for (; i < end; i++) {
      if (!_isName(i)) continue;
      final previous = _kind(i - 1);
      if (_is(i - 1, 'final') || _is(i - 1, 'var')) return true;
      if (isDeclaration) {
        final next = _kind(i + 1);
        if (previous != TokenKind.dot &&
            !const {TokenKind.dot, TokenKind.openParen, TokenKind.lt, TokenKind.colon}.contains(next)) {
          return true;
        }
      } else if (previous == TokenKind.gt || previous == TokenKind.question ||
          previous == TokenKind.identifier && !_isAny(i - 1, _notTypes)) {
        return true;
      }
    }
    return false;
  }

  void statement(int i, int end, bool shadowed) {
    if (i >= end) return;
    if (_kind(i) == TokenKind.openBrace) return block(i, end, shadowed);
    if (_kind(i) != TokenKind.identifier) return expression(i, end, shadowed);
    if (_kind(i + 1) == TokenKind.colon && !_is(i, 'default')) return statement(i + 2, end, shadowed);
    switch (t.lexeme(i)) {
      case 'if' when _kind(i + 1) == TokenKind.openParen:
        final inner = condition(i + 1, end, shadowed);
        final then = _after(i + 1, end);
        final to = statementEnd(then, end);
        statement(then, to, inner);
        if (to < end) statement(to + 1, end, shadowed);
      case 'await' when _is(i + 1, 'for'):
        statement(i + 1, end, shadowed);
      case 'for' when _kind(i + 1) == TokenKind.openParen:
        statement(_after(i + 1, end), end, loop(i + 1, end, shadowed));
      case 'while' when _kind(i + 1) == TokenKind.openParen:
        expression(i + 2, _close(i + 1, end), shadowed);
        statement(_after(i + 1, end), end, shadowed);
      case 'do':
        final to = statementEnd(i + 1, end);
        statement(i + 1, to, shadowed);
        expression(to, end, shadowed);
      case 'switch' when _kind(i + 1) == TokenKind.openParen && _kind(_after(i + 1, end)) == TokenKind.openBrace:
        expression(i + 2, _close(i + 1, end), shadowed);
        final open = _after(i + 1, end);
        _cases(open + 1, _close(open, end), shadowed);
      case 'try' when _kind(i + 1) == TokenKind.openBrace:
        block(i + 1, end, shadowed);
        var inner = shadowed;
        for (i = _after(i + 1, end); i < end; i = _after(i, end)) {
          if (_is(i, 'catch') && _kind(i + 1) == TokenKind.openParen) {
            inner = parameters(i + 2, _close(i + 1, end)) || shadowed;
            i++;
          } else if (_kind(i) == TokenKind.openBrace) {
            block(i, end, inner);
            inner = shadowed;
          }
        }
      default:
        expression(i, end, shadowed);
    }
  }

  /// The cases of a `switch` statement.
  void _cases(int i, int end, bool shadowed) {
    while (i < end) {
      var inner = shadowed;
      if (_is(i, 'case')) {
        final colon = _find(i + 1, end, (k) => _kind(k) == TokenKind.colon);
        inner = guarded(i + 1, colon, shadowed);
        i = colon + 1;
      } else if (_is(i, 'default') && _kind(i + 1) == TokenKind.colon) {
        i += 2;
      }
      final from = i;
      while (i < end && !_is(i, 'case') && !(_is(i, 'default') && _kind(i + 1) == TokenKind.colon)) {
        i = statementEnd(i, end);
      }
      statements(from, i, inner);
    }
  }

  /// Walks the condition in the parentheses at [open]; whether [name] is
  /// another one where it is true.
  bool condition(int open, int end, bool shadowed) {
    final close = _close(open, end);
    final at = _find(open + 1, close, (k) => _is(k, 'case'));
    expression(open + 1, at, shadowed);
    return at < close ? guarded(at + 1, close, shadowed) : shadowed;
  }

  /// Walks `pattern [when guard]`; whether [name] is another one after it.
  bool guarded(int i, int end, bool shadowed) {
    final when = _find(i, end, (k) => _is(k, 'when'));
    final inner = shadowed || patternDeclares(i, when);
    expression(i, when, inner); // Its constants.
    expression(when, end, inner);
    return inner;
  }

  /// Walks the head of a `for` in the parentheses at [open]; whether [name] is
  /// another one in its body.
  bool loop(int open, int end, bool shadowed) {
    final close = _close(open, end);
    final inner = shadowed || declares(open + 1, close);
    final at = _find(open + 1, close, (k) => _is(k, 'in'));
    expression(open + 1, at, inner);
    expression(at, close, shadowed);
    return inner;
  }

  int _find(int i, int end, bool Function(int i) test) {
    while (i < end && !test(i)) {
      i = _after(i, end);
    }
    return i < end ? i : end;
  }

  // Expressions ---------------------------------------------------------------

  /// The end of the expression at [i]: the `,`, `;` or bracket after it.
  int _expressionEnd(int i, int end) => _find(
      i, end, (k) => const {TokenKind.comma, TokenKind.semicolon}.contains(_kind(k)) || TokenKind.isCloseBracket(_kind(k)));

  /// Walks the code in [i, end) that declares nothing but in functions and
  /// patterns. [inParentheses]: these are arguments, which may have labels.
  void expression(int i, int end, bool shadowed, {bool inParentheses = false}) {
    while (i < end) {
      switch (_kind(i)) {
        case TokenKind.string:
          _string(i, shadowed);
          i++;
        case TokenKind.openParen:
          i = _parentheses(i, end, shadowed);
        case TokenKind.openBracket || TokenKind.openBrace:
          expression(i + 1, _close(i, end), shadowed);
          i = _after(i, end);
        case TokenKind.identifier:
          if (_isName(i)) _identifier(i, shadowed, inParentheses);
          i = _kind(i - 1) == TokenKind.dot || _kind(i + 1) != TokenKind.openParen
              ? i + 1
              : switch (t.lexeme(i)) {
                  // Of a collection.
                  'if' => _element(_after(i + 1, end), end, condition(i + 1, end, shadowed)),
                  'for' => _element(_after(i + 1, end), end, loop(i + 1, end, shadowed)),
                  'switch' => _switchExpression(i + 1, end, shadowed),
                  // The parameters of a type name nothing.
                  'Function' => _after(i + 1, end),
                  _ => i + 1,
                };
        default:
          i++;
      }
    }
  }

  void _identifier(int i, bool shadowed, bool inParentheses) {
    switch (_kind(i - 1)) {
      case TokenKind.dot || TokenKind.dotDot:
        if (_is(i - 2, 'this') || _is(i - 2, 'super')) _use(i);
      case TokenKind.questionDot || TokenKind.questionDotDot || TokenKind.hash:
        break;
      default:
        // `f(name: x)`.
        final isLabel = inParentheses &&
            _kind(i + 1) == TokenKind.colon &&
            (_kind(i - 1) == TokenKind.openParen || _kind(i - 1) == TokenKind.comma);
        if (!shadowed && !isLabel) _use(i);
    }
  }

  /// Walks the parentheses at [i], and the body when they are the parameters of
  /// a function; the index after them.
  int _parentheses(int i, int end, bool shadowed) {
    final close = _close(i, end);
    final body = _modifiers(close + 1);
    if (body < end && (_kind(body) == TokenKind.openBrace || _kind(body) == TokenKind.arrow)) {
      return _body(body, end, parameters(i + 1, close) || shadowed);
    }
    expression(i + 1, close, shadowed, inParentheses: true);
    return close + 1;
  }

  /// Walks the element at [i] of an `if` or `for` of a collection. The `else`
  /// is left to the caller.
  int _element(int i, int end, bool shadowed) {
    final to = _find(i, end, (k) => _kind(k) == TokenKind.comma || _is(k, 'else'));
    expression(i, to, shadowed);
    return to;
  }

  int _switchExpression(int open, int end, bool shadowed) {
    expression(open + 1, _close(open, end), shadowed);
    final body = _after(open, end);
    if (_kind(body) != TokenKind.openBrace) return body;
    final close = _close(body, end);
    for (var i = body + 1; i < close;) {
      final arrow = _find(i, close, (k) => _kind(k) == TokenKind.arrow);
      final inner = guarded(i, arrow, shadowed);
      final to = _expressionEnd(arrow + 1, close);
      expression(arrow + 1, to, inner);
      i = to + 1;
    }
    return close + 1;
  }

  /// Walks the interpolations of the string at [i].
  void _string(int i, bool shadowed) {
    final start = t.starts[i];
    final end = t.ends[i];
    final src = t.source;
    if (src.codeUnitAt(start) == 0x72) return; // r'...'
    for (var pos = start; pos < end; pos++) {
      final c = src.codeUnitAt(pos);
      if (c == 0x5C) {
        pos++;
      } else if (c == 0x24) {
        final to = skipInterpolation(src, pos, null);
        if (pos + 1 < end && src.codeUnitAt(pos + 1) == 0x7B) {
          final from = base + pos + 2;
          _region(from, base + to - 1, (n) => expression(0, n, shadowed));
        } else if (!shadowed && src.substring(pos + 1, to) == name) {
          usages.add(base + pos + 1);
        }
        pos = to - 1;
      }
    }
  }
}
