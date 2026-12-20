// CSS selector matching for the server DOM, so `By.css` and the testing
// DOM helpers accept the same selectors on the server platform as
// `Element.matches` / `querySelectorAll` in the browser (Angular's server
// platform uses Domino, a full DOM).
//
// Supported: selector lists, the descendant / child / next-sibling /
// subsequent-sibling combinators, type and universal selectors, `#id`,
// `.class`, attribute selectors (`[a]`, `=`, `~=`, `|=`, `^=`, `$=`, `*=`,
// with the `i` flag), `:not()`, `:is()` / `:where()`, `:has()`,
// `:first-child`, `:last-child`, `:only-child` and their `-of-type` forms,
// `:empty`, `:root`, `:nth-child()`, `:nth-last-child()` and their `-of-type`
// forms (`an+b`, `odd`, `even`), and of the form controls `:checked`,
// `:disabled`, `:enabled`, `:required` and `:optional`. Pseudo-classes
// depending on the user or the page (`:hover`, `:focus`, `:visited`...)
// throw a FormatException.
import '../platform/server/dom.dart';

/// A parsed selector list.
final class ServerCssSelector {
  ServerCssSelector._(this._alternatives);

  final List<_Complex> _alternatives;

  static final Map<String, ServerCssSelector> _cache = {};

  /// Parses [selector]; results are cached.
  factory ServerCssSelector.parse(String selector) =>
      _cache[selector] ??= ServerCssSelector._(_Parser(selector).parseList(topLevel: true));

  /// Whether [element] matches the selector.
  bool matches(SElement element) {
    for (final c in _alternatives) {
      if (c.matches(element)) return true;
    }
    return false;
  }
}

/// The descendants of [root] matching [selector], in document order.
List<SElement> serverQuerySelectorAll(SParentNode root, String selector) {
  final s = ServerCssSelector.parse(selector);
  return [
    for (final e in root.descendants)
      if (s.matches(e)) e,
  ];
}

/// The first descendant of [root] matching [selector].
SElement? serverQuerySelector(SParentNode root, String selector) {
  final s = ServerCssSelector.parse(selector);
  for (final e in root.descendants) {
    if (s.matches(e)) return e;
  }
  return null;
}

enum _Combinator { descendant, child, nextSibling, subsequentSibling }

/// `compound (combinator compound)*`, stored right to left.
final class _Complex {
  _Complex(this.compounds, this.combinators);

  /// Rightmost first.
  final List<_Compound> compounds;

  /// `combinators[i]` joins `compounds[i]` to `compounds[i + 1]` (on its left).
  final List<_Combinator> combinators;

  bool matches(SElement e) => _matchFrom(e, 0);

  bool _matchFrom(SElement e, int index) {
    if (!compounds[index].matches(e)) return false;
    if (index == compounds.length - 1) return true;
    switch (combinators[index]) {
      case _Combinator.child:
        final p = _parentElement(e);
        return p != null && _matchFrom(p, index + 1);
      case _Combinator.descendant:
        for (var p = _parentElement(e); p != null; p = _parentElement(p)) {
          if (_matchFrom(p, index + 1)) return true;
        }
        return false;
      case _Combinator.nextSibling:
        final s = _previousElementSibling(e);
        return s != null && _matchFrom(s, index + 1);
      case _Combinator.subsequentSibling:
        for (var s = _previousElementSibling(e); s != null; s = _previousElementSibling(s)) {
          if (_matchFrom(s, index + 1)) return true;
        }
        return false;
    }
  }
}

SElement? _parentElement(SElement e) {
  final p = e.parent;
  return p is SElement ? p : null;
}

SElement? _previousElementSibling(SElement e) {
  final p = e.parent;
  if (p == null) return null;
  final siblings = p.children;
  for (var i = siblings.indexOf(e) - 1; i >= 0; i--) {
    final s = siblings[i];
    if (s is SElement) return s;
  }
  return null;
}

List<SElement> _elementSiblings(SElement e) {
  final p = e.parent;
  if (p == null) return [e];
  return [for (final c in p.children) if (c is SElement) c];
}

abstract base class _Simple {
  bool matches(SElement e);
}

final class _Compound {
  _Compound(this.parts);
  final List<_Simple> parts;
  bool matches(SElement e) {
    for (final p in parts) {
      if (!p.matches(e)) return false;
    }
    return true;
  }
}

final class _Type extends _Simple {
  _Type(this.name);
  final String name;
  @override
  bool matches(SElement e) => e.namespace == null ? e.tagName.toLowerCase() == name.toLowerCase() : e.tagName == name;
}

final class _Id extends _Simple {
  _Id(this.id);
  final String id;
  @override
  bool matches(SElement e) => e.getAttribute('id') == id;
}

final class _Class extends _Simple {
  _Class(this.name);
  final String name;
  @override
  bool matches(SElement e) => e.classList.contains(name);
}

final class _Attribute extends _Simple {
  _Attribute(this.name, this.op, this.value, {required this.ignoreCase});
  final String name;
  final String? op;
  final String value;
  final bool ignoreCase;

  @override
  bool matches(SElement e) {
    final raw = e.getAttribute(name);
    if (raw == null) return false;
    if (op == null) return true;
    final actual = ignoreCase ? raw.toLowerCase() : raw;
    final expected = ignoreCase ? value.toLowerCase() : value;
    return switch (op) {
      '=' => actual == expected,
      '~=' => expected.isNotEmpty && actual.split(RegExp(r'\s+')).contains(expected),
      '|=' => actual == expected || actual.startsWith('$expected-'),
      '^=' => expected.isNotEmpty && actual.startsWith(expected),
      r'$=' => expected.isNotEmpty && actual.endsWith(expected),
      '*=' => expected.isNotEmpty && actual.contains(expected),
      _ => false,
    };
  }
}

final class _Not extends _Simple {
  _Not(this.list, {required this.negate});
  final List<_Complex> list;
  final bool negate;
  @override
  bool matches(SElement e) {
    final any = list.any((c) => c.matches(e));
    return negate ? !any : any;
  }
}

/// The element a `:has()` is checked on.
final class _Scope extends _Simple {
  SElement? element;
  @override
  bool matches(SElement e) => identical(e, element);
}

final class _Has extends _Simple {
  _Has(this.scope, this.list);
  final _Scope scope;

  /// The relative selectors, whose leftmost compound is [scope].
  final List<_Complex> list;

  @override
  bool matches(SElement e) {
    final previous = scope.element;
    scope.element = e;
    try {
      return list.any((c) => _candidates(e, c.combinators.last).any(c.matches));
    } finally {
      scope.element = previous;
    }
  }

  static Iterable<SElement> _candidates(SElement e, _Combinator combinator) sync* {
    if (combinator == _Combinator.child || combinator == _Combinator.descendant) {
      yield* e.descendants;
    } else {
      final siblings = _elementSiblings(e);
      for (final s in siblings.skip(siblings.indexOf(e) + 1)) {
        yield s;
        yield* s.descendants;
      }
    }
  }
}

/// The state of a form control, by its attributes (the server renderer
/// reflects the boolean properties).
final class _FormState extends _Simple {
  _FormState(this.name);
  final String name;

  static const _inputs = {'input', 'select', 'textarea'};
  static const _disableable = {..._inputs, 'button', 'option', 'optgroup', 'fieldset'};

  @override
  bool matches(SElement e) {
    final tag = e.tagName.toLowerCase();
    switch (name) {
      case 'checked':
        if (tag == 'option') return e.attributes.containsKey('selected');
        final type = e.getAttribute('type')?.toLowerCase();
        return tag == 'input' && (type == 'checkbox' || type == 'radio') && e.attributes.containsKey('checked');
      case 'disabled':
        return _disableable.contains(tag) && _isDisabled(e, tag);
      case 'enabled':
        return _disableable.contains(tag) && !_isDisabled(e, tag);
      case 'required':
        return _inputs.contains(tag) && e.attributes.containsKey('required');
      default:
        return _inputs.contains(tag) && !e.attributes.containsKey('required');
    }
  }

  static bool _isDisabled(SElement e, String tag) {
    if (e.attributes.containsKey('disabled')) return true;
    if (tag == 'optgroup') return false;
    if (tag == 'option') {
      final group = _parentElement(e);
      return group != null && group.tagName.toLowerCase() == 'optgroup' && group.attributes.containsKey('disabled');
    }
    // A disabled fieldset disables its controls, except those of its first
    // legend.
    var child = e;
    for (var p = _parentElement(e); p != null; child = p, p = _parentElement(p)) {
      if (p.tagName.toLowerCase() != 'fieldset' || !p.attributes.containsKey('disabled')) continue;
      final legend = p.children.whereType<SElement>().where((c) => c.tagName.toLowerCase() == 'legend').firstOrNull;
      if (!identical(legend, child)) return true;
    }
    return false;
  }
}

final class _Structural extends _Simple {
  _Structural(this.kind, [this.a = 0, this.b = 0]);
  final String kind;
  final int a;
  final int b;

  @override
  bool matches(SElement e) {
    switch (kind) {
      case 'root':
        return e.parent is SDocument;
      case 'empty':
        return e.children.every((c) => c is SComment || (c is SText && c.data.isEmpty)) && e.innerHtml == null;
    }
    final ofType = kind.endsWith('of-type');
    var siblings = _elementSiblings(e);
    if (ofType) siblings = [for (final s in siblings) if (s.tagName == e.tagName) s];
    final index = siblings.indexOf(e);
    switch (kind) {
      case 'first-child':
      case 'first-of-type':
        return index == 0;
      case 'last-child':
      case 'last-of-type':
        return index == siblings.length - 1;
      case 'only-child':
      case 'only-of-type':
        return siblings.length == 1;
      case 'nth-child':
      case 'nth-of-type':
      case 'nth-last-child':
      case 'nth-last-of-type':
        final n1 = kind.startsWith('nth-last') ? siblings.length - index : index + 1;
        if (a == 0) return n1 == b;
        final k = (n1 - b) / a;
        return k >= 0 && k == k.truncateToDouble();
    }
    return false;
  }
}

final class _Parser {
  _Parser(this.source);
  final String source;
  int _pos = 0;

  Never _error(String message) => throw FormatException('Invalid selector: $message', source, _pos);

  bool get _done => _pos >= source.length;
  String get _peek => source[_pos];

  void _skipWhitespace() {
    while (!_done && _isWhitespace(source.codeUnitAt(_pos))) {
      _pos++;
    }
  }

  static bool _isWhitespace(int c) => c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x0C;

  static bool _isIdentChar(int c) =>
      (c >= 0x61 && c <= 0x7A) ||
      (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x30 && c <= 0x39) ||
      c == 0x2D ||
      c == 0x5F ||
      c >= 0x80;

  String _ident() {
    final b = StringBuffer();
    while (!_done) {
      final c = source.codeUnitAt(_pos);
      if (c == 0x5C && _pos + 1 < source.length) {
        // Escaped character.
        b.write(source[_pos + 1]);
        _pos += 2;
      } else if (_isIdentChar(c)) {
        b.writeCharCode(c);
        _pos++;
      } else {
        break;
      }
    }
    if (b.isEmpty) _error('expected an identifier');
    return b.toString();
  }

  List<_Complex> parseList({required bool topLevel}) {
    final list = <_Complex>[];
    while (true) {
      _skipWhitespace();
      list.add(_complex());
      _skipWhitespace();
      if (_done) break;
      if (_peek == ',') {
        _pos++;
        continue;
      }
      if (!topLevel && _peek == ')') break;
      _error('unexpected "${_peek}"');
    }
    if (topLevel && !_done) _error('unexpected input');
    return list;
  }

  /// The relative selectors of a `:has()`: each may start with a combinator,
  /// the descendant one by default, relating it to [scope].
  List<_Complex> _relativeList(_Scope scope) {
    final list = <_Complex>[];
    while (true) {
      _skipWhitespace();
      final combinator = switch (_done ? '' : _peek) {
        '>' => _Combinator.child,
        '+' => _Combinator.nextSibling,
        '~' => _Combinator.subsequentSibling,
        _ => _Combinator.descendant,
      };
      if (combinator != _Combinator.descendant) {
        _pos++;
        _skipWhitespace();
      }
      final complex = _complex();
      list.add(_Complex([
        ...complex.compounds,
        _Compound([scope])
      ], [
        ...complex.combinators,
        combinator
      ]));
      _skipWhitespace();
      if (_done || _peek != ',') return list;
      _pos++;
    }
  }

  _Complex _complex() {
    final compounds = <_Compound>[_compound()];
    final combinators = <_Combinator>[];
    while (true) {
      final start = _pos;
      _skipWhitespace();
      if (_done || _peek == ',' || _peek == ')') break;
      _Combinator combinator;
      switch (_peek) {
        case '>':
          combinator = _Combinator.child;
          _pos++;
        case '+':
          combinator = _Combinator.nextSibling;
          _pos++;
        case '~':
          combinator = _Combinator.subsequentSibling;
          _pos++;
        default:
          if (_pos == start) _error('unexpected "${_peek}"');
          combinator = _Combinator.descendant;
      }
      _skipWhitespace();
      combinators.add(combinator);
      compounds.add(_compound());
    }
    return _Complex(compounds.reversed.toList(), combinators.reversed.toList());
  }

  _Compound _compound() {
    final parts = <_Simple>[];
    var universal = false;
    if (!_done && _peek == '*') {
      universal = true;
      _pos++;
    } else if (!_done && _isIdentChar(source.codeUnitAt(_pos))) {
      parts.add(_Type(_ident()));
    }
    while (!_done) {
      final c = _peek;
      if (c == '#') {
        _pos++;
        parts.add(_Id(_ident()));
      } else if (c == '.') {
        _pos++;
        parts.add(_Class(_ident()));
      } else if (c == '[') {
        _pos++;
        parts.add(_attribute());
      } else if (c == ':') {
        _pos++;
        parts.add(_pseudo());
      } else {
        break;
      }
    }
    if (parts.isEmpty && !universal) _error('expected a selector');
    return _Compound(parts);
  }

  _Simple _attribute() {
    _skipWhitespace();
    final name = _ident();
    _skipWhitespace();
    if (_done) _error('unterminated attribute selector');
    if (_peek == ']') {
      _pos++;
      return _Attribute(name, null, '', ignoreCase: false);
    }
    String op;
    if (_peek == '=') {
      op = '=';
      _pos++;
    } else if (_pos + 1 < source.length && source[_pos + 1] == '=' && '~|^\$*'.contains(_peek)) {
      op = '${_peek}=';
      _pos += 2;
    } else {
      _error('invalid attribute operator');
    }
    _skipWhitespace();
    String value;
    if (!_done && (_peek == '"' || _peek == "'")) {
      final quote = _peek;
      final end = source.indexOf(quote, _pos + 1);
      if (end < 0) _error('unterminated string');
      value = source.substring(_pos + 1, end);
      _pos = end + 1;
    } else {
      value = _ident();
    }
    _skipWhitespace();
    var ignoreCase = false;
    if (!_done && (_peek == 'i' || _peek == 'I')) {
      ignoreCase = true;
      _pos++;
      _skipWhitespace();
    } else if (!_done && (_peek == 's' || _peek == 'S')) {
      _pos++;
      _skipWhitespace();
    }
    if (_done || _peek != ']') _error('expected "]"');
    _pos++;
    return _Attribute(name, op, value, ignoreCase: ignoreCase);
  }

  _Simple _pseudo() {
    final name = _ident().toLowerCase();
    switch (name) {
      case 'not':
      case 'is':
      case 'where':
        _expect('(');
        final list = parseList(topLevel: false);
        _expect(')');
        return _Not(list, negate: name == 'not');
      case 'has':
        _expect('(');
        final scope = _Scope();
        final list = _relativeList(scope);
        _expect(')');
        return _Has(scope, list);
      case 'checked':
      case 'disabled':
      case 'enabled':
      case 'required':
      case 'optional':
        return _FormState(name);
      case 'nth-child':
      case 'nth-of-type':
      case 'nth-last-child':
      case 'nth-last-of-type':
        _expect('(');
        final close = source.indexOf(')', _pos);
        if (close < 0) _error('expected ")"');
        final (a, b) = _parseNth(source.substring(_pos, close).trim().toLowerCase());
        _pos = close + 1;
        return _Structural(name, a, b);
      case 'first-child':
      case 'last-child':
      case 'only-child':
      case 'first-of-type':
      case 'last-of-type':
      case 'only-of-type':
      case 'empty':
      case 'root':
        return _Structural(name);
    }
    _error('unsupported pseudo-class ":$name"');
  }

  (int, int) _parseNth(String s) {
    if (s == 'odd') return (2, 1);
    if (s == 'even') return (2, 0);
    final m = RegExp(r'^([+-]?\d*)n\s*(?:([+-])\s*(\d+))?$').firstMatch(s);
    if (m != null) {
      final aText = m.group(1)!;
      final a = aText.isEmpty || aText == '+' ? 1 : (aText == '-' ? -1 : int.parse(aText));
      final b = m.group(3) == null ? 0 : int.parse(m.group(3)!) * (m.group(2) == '-' ? -1 : 1);
      return (a, b);
    }
    final b = int.tryParse(s);
    if (b == null) _error('invalid :nth-child() argument "$s"');
    return (0, b);
  }

  void _expect(String c) {
    _skipWhitespace();
    if (_done || _peek != c) _error('expected "$c"');
    _pos++;
    _skipWhitespace();
  }
}
