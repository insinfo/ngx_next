// Port of PostCSS 8.5 (lib/tokenize.js, lib/parser.js, lib/list.js, the
// serialization of lib/stringifier.js) with the fault tolerance of
// postcss-safe-parser 7.1, by Andrey Sitnik, under the MIT license in
// LICENSE-postcss.
//
// Only what the critical CSS compiler needs: no source positions, no syntax
// errors (the safe parser has none) and no serialization but the compressed
// one of Beasties' `serializeStylesheet`.

/// A node of a stylesheet.
sealed class CssNode {
  CssContainer? parent;

  /// What was between the previous node and this one.
  String before = '';

  CssRoot get root {
    CssNode node = this;
    while (node.parent != null) {
      node = node.parent!;
    }
    return node as CssRoot;
  }
}

/// A node that can have a `{}` block.
sealed class CssContainer extends CssNode {
  /// The nodes of the block; null for an at-rule without one.
  List<CssNode>? nodes = [];

  /// What was between the last child and the `}`.
  String after = '';

  /// Whether the last child ended with a semicolon.
  bool semicolon = false;

  /// Whether the block has rules or at-rules.
  bool get hasNestedRules => nodes?.any((n) => n is CssRule || n is CssAtRule) ?? false;
}

class CssRoot extends CssContainer {
  /// The values declared for each custom property anywhere in the stylesheet.
  late final Map<String, List<String>> customProperties = () {
    final out = <String, List<String>>{};
    void visit(CssContainer container) {
      for (final node in container.nodes ?? const <CssNode>[]) {
        switch (node) {
          case CssDeclaration(:final prop, :final value) when prop.startsWith('--'):
            (out[prop] ??= []).add(value);
          case CssContainer():
            visit(node);
          default:
        }
      }
    }

    visit(this);
    return out;
  }();
}

class CssRule extends CssContainer {
  /// The selector, without the comments next to its spaces.
  String selector = '';

  /// What was between the selector and the `{`.
  String between = '';

  /// The semicolon after the `}`, with the spaces before it.
  String ownSemicolon = '';

  List<String> get selectors => splitByComma(selector);
}

class CssAtRule extends CssContainer {
  CssAtRule(this.name);

  final String name;
  String params = '';

  /// [params] with its comments.
  String rawParams = '';
  String afterName = '';
  String between = '';
}

class CssDeclaration extends CssNode {
  String prop = '';
  String value = '';

  /// [value] with its comments.
  String rawValue = '';
  String between = '';

  /// `!important` as it was written, with the spaces before it.
  String important = '';
}

class CssComment extends CssNode {
  CssComment(this.text);

  /// The text, without the spaces around it.
  final String text;
}

enum _Type {
  space,
  word,
  string,
  brackets,
  atWord,
  comment,
  openSquare,
  closeSquare,
  openCurly,
  closeCurly,
  colon,
  semicolon,
  openParen,
  closeParen
}

typedef _Token = ({_Type type, String text});

const int _tab = 0x09, _newline = 0x0A, _feed = 0x0C, _cr = 0x0D, _space = 0x20;
const int _backslash = 0x5C, _slash = 0x2F, _asterisk = 0x2A;

bool _isSpace(int c) => c == _space || c == _newline || c == _tab || c == _cr || c == _feed;

/// PostCSS' tokenizer with `ignoreErrors`.
class _Tokenizer {
  _Tokenizer(this.css);

  static final RegExp _atEnd = RegExp(r'''[\t\n\f\r "#'()/;\[\\\]{}]''');
  static final RegExp _wordEnd = RegExp(r'''[\t\n\f\r !"#'():;@\[\\\]{}]|/(?=\*)''');
  static final RegExp _badBracket = RegExp(r'''.[\r\n"'(/\\]''');
  static final RegExp _urlName = RegExp(r'''(^|[\t\n\f\r "'(),/:;\[\]{}])url$''', caseSensitive: false);
  static final RegExp _quoted = RegExp(r'''[\t\n\f\r ]*["']''');

  final String css;
  int _pos = 0;
  int _lastBadParen = -1;
  final List<_Token> _returned = [];

  bool get endOfFile => _returned.isEmpty && _pos >= css.length;

  void back(_Token token) => _returned.add(token);

  int _at(int index) => index >= 0 && index < css.length ? css.codeUnitAt(index) : -1;

  /// The index of the next [delimiter] after [from] that is not escaped, or -1.
  int _unescaped(String delimiter, int from) {
    var next = from;
    while (true) {
      next = css.indexOf(delimiter, next + 1);
      if (next == -1) return -1;
      var escaped = false;
      for (var i = next; _at(i - 1) == _backslash; i--) {
        escaped = !escaped;
      }
      if (!escaped) return next;
    }
  }

  static bool _isHex(int c) => c >= 0x30 && c <= 0x39 || c >= 0x41 && c <= 0x46 || c >= 0x61 && c <= 0x66;

  _Token? next() {
    if (_returned.isNotEmpty) return _returned.removeLast();
    if (_pos >= css.length) return null;
    final start = _pos;
    // [end] is the last index of the token.
    _Token token(_Type type, int end) {
      _pos = end + 1;
      return (type: type, text: css.substring(start, _pos < css.length ? _pos : css.length));
    }

    final code = css.codeUnitAt(start);
    switch (code) {
      case _newline || _space || _tab || _cr || _feed:
        var end = start;
        while (_isSpace(_at(end + 1))) {
          end++;
        }
        return token(_Type.space, end);
      case 0x5B:
        return token(_Type.openSquare, start);
      case 0x5D:
        return token(_Type.closeSquare, start);
      case 0x7B:
        return token(_Type.openCurly, start);
      case 0x7D:
        return token(_Type.closeCurly, start);
      case 0x3A:
        return token(_Type.colon, start);
      case 0x3B:
        return token(_Type.semicolon, start);
      case 0x29:
        return token(_Type.closeParen, start);
      case 0x28:
        if (_urlName.hasMatch(css.substring(start < 4 ? 0 : start - 4, start)) &&
            _quoted.matchAsPrefix(css, start + 1) == null) {
          final end = _unescaped(')', start);
          return token(_Type.brackets, end == -1 ? start : end);
        }
        if (start <= _lastBadParen) return token(_Type.openParen, start);
        final end = css.indexOf(')', start + 1);
        if (end == -1 || _badBracket.hasMatch(css.substring(start, end + 1))) {
          _lastBadParen = end == -1 ? css.length : end;
          return token(_Type.openParen, start);
        }
        return token(_Type.brackets, end);
      case 0x27 || 0x22:
        final end = _unescaped(code == 0x27 ? "'" : '"', start);
        return token(_Type.string, end == -1 ? start + 1 : end);
      case 0x40:
        final end = css.indexOf(_atEnd, start + 1);
        return token(_Type.atWord, (end == -1 ? css.length : end) - 1);
      case _backslash:
        var end = start;
        var escape = true;
        while (_at(end + 1) == _backslash) {
          end++;
          escape = !escape;
        }
        final after = _at(end + 1);
        if (escape && after != _slash && !_isSpace(after)) {
          end++;
          if (_isHex(_at(end))) {
            while (_isHex(_at(end + 1))) {
              end++;
            }
            if (_at(end + 1) == _cr && _at(end + 2) == _newline) {
              end += 2;
            } else if (_isSpace(_at(end + 1))) {
              end++;
            }
          }
        }
        return token(_Type.word, end);
      default:
        if (code == _slash && _at(start + 1) == _asterisk) {
          final end = css.indexOf('*/', start + 2);
          return token(_Type.comment, end == -1 ? css.length - 1 : end + 1);
        }
        final end = css.indexOf(_wordEnd, start + 1);
        return token(_Type.word, (end == -1 ? css.length : end) - 1);
    }
  }
}

String _textOf(Iterable<_Token> tokens) => [for (final t in tokens) t.text].join();

bool _isBlank(_Token token) => token.type == _Type.space || token.type == _Type.comment;

/// Parses [css], making sense of what is not valid as a browser would.
CssRoot parseStylesheet(String css) {
  // PostCSS takes the byte order mark off.
  final text = css.startsWith('\u{FEFF}') ? css.substring(1) : css;
  return (_Parser(text)..parse())._root;
}

class _Parser {
  _Parser(String css) : _tokenizer = _Tokenizer(css);

  final _Tokenizer _tokenizer;
  final CssRoot _root = CssRoot();
  late CssContainer _current = _root;
  String _spaces = '';
  bool _semicolon = false;

  static final RegExp _wordCharacter = RegExp(r'\w');

  void parse() {
    while (!_tokenizer.endOfFile) {
      final token = _tokenizer.next()!;
      switch (token.type) {
        case _Type.space:
          _spaces += token.text;
        case _Type.semicolon:
          _freeSemicolon(token);
        case _Type.closeCurly:
          _end();
        case _Type.comment:
          _comment(token);
        case _Type.atWord:
          _atRule(token);
        case _Type.openCurly:
          final rule = CssRule();
          _init(rule);
          _current = rule;
        default:
          _other(token);
      }
    }
    _endFile();
  }

  void _init(CssNode node) {
    node.parent = _current;
    _current.nodes!.add(node);
    node.before = _spaces;
    _spaces = '';
    if (node is! CssComment) _semicolon = false;
  }

  void _comment(_Token token) {
    var text = token.text.substring(2);
    if (text.endsWith('*/')) text = text.substring(0, text.length - 2);
    _init(CssComment(text.trim()));
  }

  void _freeSemicolon(_Token token) {
    _spaces += token.text;
    final last = _current.nodes!.lastOrNull;
    if (last is CssRule && last.ownSemicolon.isEmpty) {
      last.ownSemicolon = _spaces;
      _spaces = '';
    }
  }

  void _end() {
    if (_current.nodes?.isNotEmpty ?? false) _current.semicolon = _semicolon;
    _semicolon = false;
    _current.after += _spaces;
    _spaces = '';
    final parent = _current.parent;
    if (parent != null) {
      _current = parent;
    } else {
      _current.after += '}';
    }
  }

  void _endFile() {
    if (_current.nodes?.isNotEmpty ?? false) _current.semicolon = _semicolon;
    _current.after += _spaces;
  }

  void _atRule(_Token start) {
    final node = CssAtRule(start.text.substring(1));
    _init(node);
    var last = false;
    var open = false;
    final params = <_Token>[];
    final brackets = <_Type>[];
    while (!_tokenizer.endOfFile) {
      final token = _tokenizer.next()!;
      final type = token.type;
      if (type == _Type.openParen || type == _Type.openSquare) {
        brackets.add(type == _Type.openParen ? _Type.closeParen : _Type.closeSquare);
      } else if (type == _Type.openCurly && brackets.isNotEmpty) {
        brackets.add(_Type.closeCurly);
      } else if (brackets.isNotEmpty && type == brackets.last) {
        brackets.removeLast();
      }
      if (brackets.isEmpty) {
        if (type == _Type.semicolon) {
          _semicolon = true;
          break;
        } else if (type == _Type.openCurly) {
          open = true;
          break;
        } else if (type == _Type.closeCurly) {
          _end();
          break;
        }
      }
      params.add(token);
      if (_tokenizer.endOfFile) {
        last = true;
        break;
      }
    }
    node.between = _blanksFromEnd(params);
    if (params.isNotEmpty) {
      node.afterName = _blanksFromStart(params);
      final (value, raw) = _value(params);
      node
        ..params = value
        ..rawParams = raw;
      if (last) {
        _spaces = node.between;
        node.between = '';
      }
    }
    if (open) {
      _current = node;
    } else {
      node.nodes = null;
    }
  }

  void _other(_Token start) {
    var end = false;
    var colon = false;
    final brackets = <_Type>[];
    final customProperty = start.text.startsWith('--');
    final tokens = <_Token>[];
    _Token? token = start;
    while (token != null) {
      final type = token.type;
      tokens.add(token);
      if (type == _Type.openParen || type == _Type.openSquare) {
        brackets.add(type == _Type.openParen ? _Type.closeParen : _Type.closeSquare);
      } else if (customProperty && colon && type == _Type.openCurly) {
        brackets.add(_Type.closeCurly);
      } else if (brackets.isEmpty) {
        if (type == _Type.semicolon) {
          if (colon) return _declaration(tokens, customProperty);
          break;
        } else if (type == _Type.openCurly) {
          return _rule(tokens);
        } else if (type == _Type.closeCurly) {
          _tokenizer.back(tokens.removeLast());
          end = true;
          break;
        } else if (type == _Type.colon) {
          colon = true;
        }
      } else if (type == brackets.last) {
        brackets.removeLast();
      }
      token = _tokenizer.next();
    }
    if (_tokenizer.endOfFile) end = true;
    if (end && colon) {
      if (!customProperty) {
        while (tokens.isNotEmpty && _isBlank(tokens.last)) {
          _tokenizer.back(tokens.removeLast());
        }
      }
      _declaration(tokens, customProperty);
    } else {
      _unknown(tokens);
    }
  }

  void _unknown(List<_Token> tokens) => _spaces += _textOf(tokens);

  void _rule(List<_Token> tokens) {
    tokens.removeLast();
    final rule = CssRule();
    _init(rule);
    rule.between = _blanksFromEnd(tokens);
    rule.selector = _value(tokens).$1;
    _current = rule;
  }

  void _declaration(List<_Token> tokens, [bool customProperty = false]) {
    if (tokens.length <= 1 || !tokens.any((t) => t.type == _Type.word)) return;
    final node = CssDeclaration();
    _init(node);
    if (tokens.last.type == _Type.semicolon) {
      _semicolon = true;
      tokens.removeLast();
    }
    var start = 0;
    while (tokens[start].type != _Type.word) {
      start++;
    }
    node.before += _textOf(tokens.take(start));
    final nameStart = start;
    while (start < tokens.length && tokens[start].type != _Type.colon && !_isBlank(tokens[start])) {
      start++;
    }
    node.prop = _textOf(tokens.getRange(nameStart, start));
    final betweenStart = start;
    while (start < tokens.length) {
      final token = tokens[start++];
      if (token.type == _Type.colon) break;
      if (token.type == _Type.word && _wordCharacter.hasMatch(token.text)) _unknown([token]);
    }
    node.between = _textOf(tokens.getRange(betweenStart, start));
    if (node.prop.startsWith('_') || node.prop.startsWith('*')) {
      node.before += node.prop[0];
      node.prop = node.prop.substring(1);
    }
    final spacesStart = start;
    while (start < tokens.length && _isBlank(tokens[start])) {
      start++;
    }
    var firstSpaces = tokens.sublist(spacesStart, start);
    final value = tokens.sublist(start);
    // A custom property takes everything up to its semicolon; the safe parser
    // breaks `--x: {a: b}` here.
    if (!customProperty) _precheckMissedSemicolon(value);

    for (var i = value.length - 1; i >= 0; i--) {
      final lower = value[i].text.toLowerCase();
      if (lower == '!important') {
        node.important = _importantFrom(value, i);
        break;
      } else if (lower == 'important') {
        var j = i - 1;
        while (j >= 0 && _isBlank(value[j])) {
          j--;
        }
        if (j >= 0 && value[j].type == _Type.word && value[j].text == '!') {
          node.important = _importantFrom(value, j);
          break;
        }
      }
      if (!_isBlank(value[i])) break;
    }
    if (value.any((t) => !_isBlank(t))) {
      node.between += _textOf(firstSpaces);
      firstSpaces = const [];
    }
    final (text, raw) = _value([...firstSpaces, ...value], customProperty);
    node
      ..value = text
      ..rawValue = raw;
  }

  /// Takes the `!important` of the tokens from [start] off [tokens], with the
  /// spaces before it.
  String _importantFrom(List<_Token> tokens, int start) {
    final text = _textOf(tokens.getRange(start, tokens.length));
    tokens.removeRange(start, tokens.length);
    var spaces = '';
    while (tokens.isNotEmpty && tokens.last.type == _Type.space) {
      spaces = tokens.removeLast().text + spaces;
    }
    return spaces + text;
  }

  /// Takes the declaration that follows a value without its semicolon
  /// (`color: red  width: 1px`) off [tokens].
  void _precheckMissedSemicolon(List<_Token> tokens) {
    final colon = _colon(tokens);
    if (colon == -1) return;
    var next = colon - 1;
    while (next >= 0 && tokens[next].type != _Type.word) {
      next--;
    }
    if (next <= 0) return;
    var previousEnd = next - 1;
    for (; previousEnd >= 0; previousEnd--) {
      if (tokens[previousEnd].type != _Type.space) {
        previousEnd++;
        break;
      }
    }
    if (previousEnd < 0) previousEnd = 0;
    final other = tokens.sublist(next);
    _spaces = _textOf(tokens.getRange(previousEnd, next));
    tokens.removeRange(previousEnd, tokens.length);
    _declaration(other);
  }

  int _colon(List<_Token> tokens) {
    var brackets = 0;
    _Token? previous;
    for (final (i, token) in tokens.indexed) {
      if (token.type == _Type.openParen) brackets++;
      if (token.type == _Type.closeParen) brackets--;
      if (brackets == 0 && token.type == _Type.colon && previous != null) {
        if (previous.type != _Type.word || previous.text != 'progid') return i;
        continue;
      }
      previous = token;
    }
    return -1;
  }

  String _blanksFromEnd(List<_Token> tokens) {
    var spaces = '';
    while (tokens.isNotEmpty && _isBlank(tokens.last)) {
      spaces = tokens.removeLast().text + spaces;
    }
    return spaces;
  }

  String _blanksFromStart(List<_Token> tokens) {
    final count = tokens.takeWhile(_isBlank).length;
    final spaces = _textOf(tokens.take(count));
    tokens.removeRange(0, count);
    return spaces;
  }

  /// The text of [tokens] without the comments next to spaces and without the
  /// last space, and the text as it was written.
  (String, String) _value(List<_Token> tokens, [bool customProperty = false]) {
    final value = StringBuffer();
    var last = '';
    var clean = true;
    bool apart(int i) => i < 0 || i >= tokens.length || tokens[i].type == _Type.space;
    for (final (i, token) in tokens.indexed) {
      if (token.type == _Type.space && i == tokens.length - 1 && !customProperty) {
        clean = false;
      } else if (token.type == _Type.comment && (apart(i - 1) || apart(i + 1) || last == ',')) {
        clean = false;
      } else if (token.text.isNotEmpty) {
        value.write(token.text);
        last = token.text[token.text.length - 1];
      }
    }
    final text = value.toString();
    return (text, clean ? text : _textOf(tokens));
  }
}

/// Splits [text] at its top-level commas (PostCSS' `list.comma`).
List<String> splitByComma(String text) {
  final out = <String>[];
  final current = StringBuffer();
  var depth = 0;
  String? quote;
  var escape = false;
  for (var i = 0; i < text.length; i++) {
    final letter = text[i];
    if (escape) {
      escape = false;
    } else if (letter == r'\') {
      escape = true;
    } else if (quote != null) {
      if (letter == quote) quote = null;
    } else if (letter == '"' || letter == "'") {
      quote = letter;
    } else if (letter == '/' && text.startsWith('*', i + 1)) {
      final close = text.indexOf('*/', i + 2);
      final end = close == -1 ? text.length : close + 2;
      current.write(text.substring(i, end));
      i = end - 1;
      continue;
    } else if (letter == '(') {
      depth++;
    } else if (letter == ')') {
      if (depth > 0) depth--;
    } else if (depth == 0 && letter == ',') {
      out.add(current.toString().trim());
      current.clear();
      continue;
    }
    current.write(letter);
  }
  return out..add(current.toString().trim());
}

/// The compressed CSS of [node] (Beasties' `serializeStylesheet`).
///
/// Unlike there, the semicolon dropped is the one of the last declaration,
/// also when nothing separates it from the `}`: Beasties 0.5.7 writes
/// `acolor:red;}` for `a{color:red;}`.
String serializeNode(CssNode node) {
  final out = StringBuffer();
  _write(node, false, out);
  return out.toString();
}

/// The block of [rule], from its `{` on.
String serializeBlock(CssRule rule) {
  final out = StringBuffer();
  _writeBlock(rule, out);
  return out.toString();
}

/// What can end the name of an at-rule, so that its parameters need no space.
final RegExp _atNameEnd = RegExp(r'''[\t\n\f\r "#'()/;\[\\\]{}]''');

void _write(CssNode node, bool semicolon, StringBuffer out) {
  switch (node) {
    case CssComment() || CssRoot():
      break;
    case CssDeclaration():
      out
        ..write((node.prop + node.between).trim())
        ..write(node.rawValue)
        ..write(node.important);
      if (semicolon) out.write(';');
    case CssRule():
      out.writeAll(node.selectors, ',');
      _writeBlock(node, out);
    case CssAtRule():
      var afterName = node.afterName;
      if (afterName.isEmpty && node.params.isNotEmpty && !_atNameEnd.hasMatch(node.params[0])) afterName = ' ';
      final start = '@${node.name}$afterName${node.rawParams}${node.between}';
      if (node.nodes == null) {
        out.write((semicolon ? '$start;' : start).trim());
      } else {
        out.write(start.trimLeft());
        _writeBlock(node, out);
      }
  }
}

void _writeBlock(CssContainer container, StringBuffer out) {
  out.write('{');
  final nodes = container.nodes!;
  final after = container.after.trim();
  var last = nodes.length - 1;
  while (last > 0 && nodes[last] is CssComment) {
    last--;
  }
  for (final (i, node) in nodes.indexed) {
    out.write(node.before.trim());
    var semicolon = i != last || container.semicolon;
    // What follows is only comments, which the declaration or the at-rule
    // would take in.
    if (!semicolon && i < nodes.length - 1) {
      semicolon = node is CssAtRule && node.nodes == null || node is CssDeclaration && _isCustomProperty(node);
    }
    // The last semicolon of a block is not needed.
    if (i == nodes.length - 1 && node is CssDeclaration && after.isEmpty) semicolon = false;
    _write(node, semicolon, out);
  }
  out
    ..write(after)
    ..write('}');
  if (container is CssRule) out.write(container.ownSemicolon.trim());
}

final RegExp _hackBefore = RegExp(r'[^\s;]$');

bool _isCustomProperty(CssDeclaration node) => node.prop.startsWith('--') && !_hackBefore.hasMatch(node.before);
