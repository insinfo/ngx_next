// Port of css-what 8.1 (dist/parse.js), by Felix Böhm, under the BSD 2-clause
// license in LICENSE-css-what.

/// How two compound selectors are related.
enum Combinator { descendant, child, adjacent, sibling, parent, column }

enum AttributeAction { exists, equals, element, start, end, any, hyphen, not }

/// A part of a selector.
sealed class SelectorToken {
  const SelectorToken();
}

class CombinatorToken extends SelectorToken {
  const CombinatorToken(this.combinator);
  final Combinator combinator;
}

class TagToken extends SelectorToken {
  const TagToken(this.name);
  final String name;
}

class UniversalToken extends SelectorToken {
  const UniversalToken();
}

/// An attribute selector; also `.name` (`class`, [AttributeAction.element])
/// and `#name` (`id`, [AttributeAction.equals]).
class AttributeToken extends SelectorToken {
  const AttributeToken(this.name, this.action, this.value, {this.ignoreCase = false});
  final String name;
  final AttributeAction action;
  final String value;

  /// Whether it has the `i` flag.
  final bool ignoreCase;
}

/// A pseudo-class or a pseudo-element, with the selectors of its argument when
/// it takes them.
class PseudoToken extends SelectorToken {
  const PseudoToken(this.name, {this.isElement = false, this.selectors});
  final String name;
  final bool isElement;
  final List<List<SelectorToken>>? selectors;
}

final RegExp _name = RegExp(r'[^#\\{}@(]?(?:\\(?:[\da-f]{1,6}\s?|.)|[\w\u00B0-\uFFFF-])+');
final RegExp _escape = RegExp(r'\\([\da-f]{1,6}\s?|(\s)|.)', caseSensitive: false);

/// Pseudo-classes whose argument is a list of selectors.
const Set<String> _unpacked = {'has', 'not', 'matches', 'is', 'where', 'host', 'host-context'};

/// Pseudo-elements that can be written with one colon.
const Set<String> _elementsWithOneColon = {'before', 'after', 'first-line', 'first-letter'};

const Map<String, AttributeAction> _actions = {
  '~': AttributeAction.element,
  '^': AttributeAction.start,
  r'$': AttributeAction.end,
  '*': AttributeAction.any,
  '!': AttributeAction.not,
  '|': AttributeAction.hyphen,
};

String unescapeCss(String text) => text.contains(r'\')
    ? text.replaceAllMapped(_escape, (m) {
        final escaped = m[1]!;
        final codePoint = m[2] == null ? int.tryParse(escaped.trimRight(), radix: 16) : null;
        if (codePoint == null) return escaped;
        return String.fromCharCode(codePoint == 0 || codePoint > 0x10FFFF ? 0xFFFD : codePoint);
      })
    : text;

bool _isWhitespace(String c) => c == ' ' || c == '\t' || c == '\n' || c == '\f' || c == '\r';

/// Parses [selector]: the tokens of each of the selectors separated by commas.
/// Throws a [FormatException] when it is not one.
List<List<SelectorToken>> parseSelector(String selector) {
  final parser = _SelectorParser(selector);
  final out = parser.parse();
  if (parser._index < selector.length) {
    throw FormatException('Unmatched selector: ${selector.substring(parser._index)}');
  }
  return out;
}

class _SelectorParser {
  _SelectorParser(this.selector);

  final String selector;
  int _index = 0;

  String get _char => _charAt(_index);
  String _charAt(int index) => index < selector.length ? selector[index] : '';

  String _takeName(int offset) {
    final match = _name.matchAsPrefix(selector, _index + offset);
    if (match == null) throw FormatException('Expected name, found ${selector.substring(_index)}');
    _index = match.end;
    return unescapeCss(match[0]!);
  }

  void _skipWhitespace(int offset) {
    _index += offset;
    while (_isWhitespace(_char)) {
      _index++;
    }
  }

  void _skipArgument() {
    _index++;
    for (var depth = 1; _index < selector.length; _index++) {
      switch (_char) {
        case r'\':
          _index++;
        case '(':
          depth++;
        case ')' when --depth == 0:
          _index++;
          return;
      }
    }
    throw const FormatException('Parenthesis not matched');
  }

  List<List<SelectorToken>> parse() {
    var selectors = <List<SelectorToken>>[];
    var tokens = <SelectorToken>[];
    // The selectors around the argument being parsed.
    final stack = <(List<List<SelectorToken>>, List<SelectorToken>, String)>[];

    void addCombinator(Combinator combinator) {
      if (tokens.lastOrNull case CombinatorToken(combinator: final previous)) {
        if (previous != Combinator.descendant) {
          throw const FormatException('Did not expect successive traversals.');
        }
        tokens.removeLast();
      }
      tokens.add(CombinatorToken(combinator));
    }

    void finish() {
      if (tokens.lastOrNull case CombinatorToken(combinator: Combinator.descendant)) tokens.removeLast();
      if (tokens.isEmpty) throw const FormatException('Empty sub-selector');
      selectors.add(tokens);
    }

    _skipWhitespace(0);
    if (_index == selector.length) return selectors;

    loop:
    while (_index < selector.length) {
      final char = _char;
      switch (char) {
        case ' ' || '\t' || '\n' || '\f' || '\r':
          final first = tokens.firstOrNull;
          if (first is! CombinatorToken || first.combinator != Combinator.descendant) {
            if (tokens.lastOrNull is CombinatorToken) {
              throw const FormatException('Did not expect successive traversals.');
            }
            tokens.add(const CombinatorToken(Combinator.descendant));
          }
          _skipWhitespace(1);
        case '>' || '<' || '~' || '+':
          addCombinator(switch (char) {
            '>' => Combinator.child,
            '<' => Combinator.parent,
            '~' => Combinator.sibling,
            _ => Combinator.adjacent,
          });
          _skipWhitespace(1);
        case '.':
          tokens.add(AttributeToken('class', AttributeAction.element, _takeName(1)));
        case '#':
          tokens.add(AttributeToken('id', AttributeAction.equals, _takeName(1)));
        case '[':
          tokens.add(_attribute());
        case ':':
          if (_charAt(_index + 1) == ':') {
            final name = _takeName(2).toLowerCase();
            if (_char == '(') _skipArgument();
            tokens.add(PseudoToken(name, isElement: true));
            break;
          }
          final name = _takeName(1).toLowerCase();
          if (_elementsWithOneColon.contains(name)) {
            tokens.add(PseudoToken(name, isElement: true));
            break;
          }
          if (_char != '(') {
            tokens.add(PseudoToken(name));
            break;
          }
          if (!_unpacked.contains(name)) {
            _skipArgument();
            tokens.add(PseudoToken(name));
            break;
          }
          if (_charAt(_index + 1) case '"' || "'") {
            throw FormatException('Pseudo-selector $name cannot be quoted');
          }
          final argument = <List<SelectorToken>>[];
          _skipWhitespace(1);
          if (_index == selector.length) {
            throw FormatException('Missing closing parenthesis in :$name ($selector)');
          }
          tokens.add(PseudoToken(name, selectors: argument));
          stack.add((selectors, tokens, name));
          selectors = argument;
          tokens = [];
        case ',':
          finish();
          tokens = [];
          _skipWhitespace(1);
        default:
          if (selector.startsWith('/*', _index)) {
            final end = selector.indexOf('*/', _index + 2);
            if (end == -1) throw const FormatException('Comment was not terminated');
            _index = end + 2;
            if (tokens.isEmpty) _skipWhitespace(0);
            break;
          }
          String name;
          if (char == '*') {
            _index++;
            name = '*';
          } else if (char == '|') {
            name = '';
            if (_charAt(_index + 1) == '|') {
              addCombinator(Combinator.column);
              _skipWhitespace(2);
              break;
            }
          } else if (_name.matchAsPrefix(selector, _index) != null) {
            name = _takeName(0);
          } else if (stack.isNotEmpty && char == ')') {
            finish();
            (selectors, tokens, _) = stack.removeLast();
            _index++;
            break;
          } else {
            break loop;
          }
          // Namespaces say nothing about HTML.
          if (_char == '|' && _charAt(_index + 1) != '|') {
            if (_charAt(_index + 1) == '*') {
              name = '*';
              _index += 2;
            } else {
              name = _takeName(1);
            }
          }
          tokens.add(name == '*' ? const UniversalToken() : TagToken(name));
      }
    }
    finish();
    if (stack.isNotEmpty) {
      throw FormatException('Missing closing parenthesis in :${stack.last.$3} ($selector)');
    }
    return selectors;
  }

  AttributeToken _attribute() {
    _skipWhitespace(1);
    String name;
    if (_char == '|') {
      name = _takeName(1);
    } else if (selector.startsWith('*|', _index)) {
      name = _takeName(2);
    } else {
      name = _takeName(0);
      if (_char == '|' && _charAt(_index + 1) != '=') name = _takeName(1);
    }
    while (_char == ':') {
      name += ':${_takeName(1)}';
    }
    _skipWhitespace(0);
    var action = AttributeAction.exists;
    if (_actions[_char] case final known?) {
      action = known;
      if (_charAt(_index + 1) != '=') throw const FormatException('Expected `=`');
      _skipWhitespace(2);
    } else if (_char == '=') {
      action = AttributeAction.equals;
      _skipWhitespace(1);
    }
    var value = '';
    var ignoreCase = false;
    if (action != AttributeAction.exists) {
      if (_char case '"' || "'") {
        final quote = _char;
        final start = ++_index;
        while (_index < selector.length && _char != quote) {
          _index += _char == r'\' ? 2 : 1;
        }
        if (_char != quote) throw const FormatException("Attribute value didn't end");
        value = unescapeCss(selector.substring(start, _index));
        _index++;
      } else {
        final start = _index;
        while (_index < selector.length && !_isWhitespace(_char) && _char != ']') {
          _index += _char == r'\' ? 2 : 1;
        }
        value = unescapeCss(selector.substring(start, _index < selector.length ? _index : selector.length));
      }
      _skipWhitespace(0);
      if (_char case 'i' || 'I' || 's' || 'S') {
        ignoreCase = _char == 'i' || _char == 'I';
        _skipWhitespace(1);
      }
    }
    if (_char != ']') throw const FormatException("Attribute selector didn't terminate");
    _index++;
    return AttributeToken(name, action, value, ignoreCase: ignoreCase);
  }
}
