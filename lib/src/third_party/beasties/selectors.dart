// Port of Beasties 0.5 (src/selectors.ts).

final RegExp _beforeAfter = RegExp(r'^::?(?:before|after)$');
final RegExp _leadingMatchesAny = RegExp(r':(?:is|where)\(', caseSensitive: false);
final RegExp _pseudo = RegExp('::?[a-z-]+', caseSensitive: false);
final RegExp _pseudoOrCombinator = RegExp('[:>+~]');
final RegExp _escapeAtEnd = RegExp(r'(?<!\\)(?:\\\\)*\\[0-9a-f]{0,6}$', caseSensitive: false);
final RegExp _hexEscapeAtEnd = RegExp(r'(?<!\\)(?:\\\\)*\\[0-9a-f]{1,6}$', caseSensitive: false);
final RegExp _hexDigit = RegExp('[0-9a-f]', caseSensitive: false);

/// Whether [selector] is critical in every document.
bool isAlwaysCriticalSelector(String selector) {
  final s = _unwrapLeadingMatchesAny(selector);
  return s == ':root' || s == 'html' || s == 'body' || _beforeAfter.hasMatch(s);
}

bool _isWhitespace(String c) => c == ' ' || c == '\t' || c == '\n' || c == '\f' || c == '\r';

/// Trims [s], but for a space at the end that is escaped or ends an escape.
String _trim(String s) {
  var start = 0;
  var end = s.length;
  while (start < end && _isWhitespace(s[start])) {
    start++;
  }
  while (end > start && _isWhitespace(s[end - 1])) {
    end--;
  }
  final trimmed = s.substring(start, end);
  return end < s.length && trimmed.contains(r'\') && _escapeAtEnd.hasMatch(trimmed)
      ? s.substring(start, end + 1)
      : trimmed;
}

/// Ends the escape at the end of [s], so that it does not take in what comes
/// after it.
String _endHexEscape(String s) => _hexEscapeAtEnd.hasMatch(s) ? '$s ' : s;

/// The index after the escape at [start].
int _escapeEnd(String s, int start) {
  var end = start + 1;
  while (end < s.length && end < start + 7 && _hexDigit.hasMatch(s[end])) {
    end++;
  }
  if (end == start + 1) return start + 2;
  if (s.startsWith('\r\n', end)) return end + 2;
  return end < s.length && _isWhitespace(s[end]) ? end + 1 : end;
}

bool _startsQuotedOrComment(String s, int index) => s[index] == '"' || s[index] == "'" || s.startsWith('/*', index);

int _quotedOrCommentEnd(String s, int start) {
  if (s[start] == '/') {
    final close = s.indexOf('*/', start + 2);
    return close == -1 ? s.length : close + 2;
  }
  for (var i = start + 1; i < s.length; i++) {
    if (s[i] == r'\') {
      i++;
    } else if (s[i] == s[start]) {
      return i + 1;
    }
  }
  return s.length;
}

int _whitespaceOrCommentEnd(String s, int start) {
  var i = start;
  while (i < s.length) {
    if (_isWhitespace(s[i])) {
      i++;
    } else if (s.startsWith('/*', i)) {
      i = _quotedOrCommentEnd(s, i);
    } else {
      break;
    }
  }
  return i;
}

/// The index of the `)` of an argument that starts at [start], or -1; with
/// [singleSelector], also when the argument has more than one.
int _closingParenthesis(String s, int start, {required bool singleSelector}) {
  var depth = 1;
  for (var i = start; i < s.length; i++) {
    final char = s[i];
    if (char == r'\') {
      i++;
    } else if (_startsQuotedOrComment(s, i)) {
      i = _quotedOrCommentEnd(s, i) - 1;
    } else if (char == '(') {
      depth++;
    } else if (char == ')') {
      if (--depth == 0) return i;
    } else if (char == ',' && depth == 1 && singleSelector) {
      return -1;
    }
  }
  return -1;
}

/// Puts the selector of a leading `:is()` or `:where()` with only one in its
/// place. With none it matches nothing, and the result is empty.
String _unwrapLeadingMatchesAny(String selector) {
  var s = selector;
  while (s.startsWith(':')) {
    final match = _leadingMatchesAny.matchAsPrefix(s);
    if (match == null) break;
    final end = _closingParenthesis(s, match.end, singleSelector: true);
    if (end == -1) break;
    final inner = _trim(s.substring(match.end, end));
    if (inner.isEmpty) return '';
    s = (inner.contains(r'\') ? _endHexEscape(inner) : inner) + s.substring(end + 1);
  }
  return s;
}

int _pseudoEnd(String s, int start) {
  final match = _pseudo.matchAsPrefix(s, start);
  if (match == null) return start;
  if (s.startsWith('(', match.end)) {
    final close = _closingParenthesis(s, match.end + 1, singleSelector: false);
    if (close != -1) return close + 1;
  }
  return match.end;
}

String _withUniversal(String s) {
  final trimmed = _trim(s);
  return trimmed.isEmpty ? '*' : '$trimmed *';
}

/// [selector] without its pseudo-classes and pseudo-elements: it matters only
/// that the elements exist. A compound with nothing else becomes `*` next to a
/// `>`, `+` or `~`, and goes otherwise.
String normalizeCssSelector(String selector) {
  final s = _unwrapLeadingMatchesAny(selector);
  if (!_pseudoOrCombinator.hasMatch(s)) return s;
  var out = '';
  var copied = 0;
  var empty = true;
  var stripped = false;
  var afterCombinator = false;
  var peeked = 0;
  var inAttribute = false;
  var hasEscape = false;

  void copyTo(int end, int next) {
    out += s.substring(copied, end);
    if (hasEscape) out = _endHexEscape(out);
    copied = next;
  }

  bool isCombinator(String c) => c == '>' || c == '+' || c == '~';

  for (var i = 0; i < s.length; i++) {
    final char = s[i];
    if (char == r'\') {
      empty = false;
      hasEscape = true;
      i = _escapeEnd(s, i) - 1;
    } else if (_startsQuotedOrComment(s, i)) {
      final end = _quotedOrCommentEnd(s, i);
      if (char == '/') copyTo(i, end);
      i = end - 1;
    } else if (inAttribute) {
      inAttribute = char != ']';
    } else if (char == '[') {
      inAttribute = true;
      empty = false;
    } else if (char == ':') {
      final end = _pseudoEnd(s, i);
      if (end == i) {
        empty = false;
      } else {
        copyTo(i, end);
        i = end - 1;
        stripped = true;
      }
    } else if (isCombinator(char)) {
      if (empty) {
        out = '${_withUniversal(out + s.substring(copied, i))} ';
        copied = i;
      }
      empty = true;
      stripped = false;
      afterCombinator = true;
    } else if (!_isWhitespace(char)) {
      empty = false;
    } else if ((!empty || stripped) && i >= peeked) {
      peeked = _whitespaceOrCommentEnd(s, i);
      if (peeked < s.length && !isCombinator(s[peeked])) {
        if (empty && afterCombinator) {
          out = _withUniversal(out + s.substring(copied, i));
          copied = i;
        }
        empty = true;
        stripped = false;
        afterCombinator = false;
      }
    }
  }
  out += copied < s.length ? s.substring(copied) : '';
  if (empty && afterCombinator) out = _withUniversal(out);
  return _trim(out);
}
