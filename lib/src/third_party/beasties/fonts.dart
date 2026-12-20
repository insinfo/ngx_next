// Port of Beasties 0.5 (src/fonts.ts).
//
// Font families and the characters of a document, for the compiler and the
// runtime.
import 'dart:typed_data';

const Set<String> _cssWideKeywords = {'inherit', 'initial', 'unset', 'revert', 'revert-layer'};

final RegExp _hexEscape = RegExp(r'\\([0-9a-f]{1,6})[\t\n\f\r ]?', caseSensitive: false);
final RegExp _charEscape = RegExp(r'\\(.)');
final RegExp _whitespaces = RegExp(r'\s+');
final RegExp _fontSize = RegExp(
    r'^(?:[+-]?(?:\d+|\d*\.\d+)(?:(?!deg|g?rad|turn)[a-z]+|%)|0$|(?:calc|clamp|min|max)\([\s\S]*(?:\d(?:(?!deg|g?rad|turn)[a-z]+|%)|var\())',
    caseSensitive: false);
final RegExp _varFunction = RegExp(r'^var\(', caseSensitive: false);
const Set<String> _fontSizeKeywords = {
  'xx-small', 'x-small', 'small', 'medium', 'large', 'x-large', 'xx-large', 'xxx-large', 'smaller', 'larger', //
};
final RegExp _var = RegExp(r'^var\(\s*(--[^\s,)]+)\s*(?:,([\s\S]*))?\)$', caseSensitive: false);
final RegExp _comma = RegExp(',');
final RegExp _space = RegExp(r'\s');
final RegExp _slash = RegExp('/');
final RegExp _unicodeRange = RegExp(r'^u\+([0-9a-f]{1,6})(?:-([0-9a-f]{1,6}))?$', caseSensitive: false);
final RegExp _unicodeWildcard = RegExp(r'^u\+([0-9a-f]{0,5})(\?{1,6})$', caseSensitive: false);

/// The ranges of a `unicode-range` descriptor as `[start, end, ...]` code
/// points, or null when a part of it is not understood: the font is then for
/// every character.
List<int>? parseUnicodeRanges(String value) {
  final ranges = <int>[];
  for (final token in _splitTopLevel(value)) {
    final part = token.trim();
    if (part.isEmpty) continue;
    if (_unicodeWildcard.firstMatch(part) case final wildcard?) {
      final prefix = wildcard[1]!;
      final digits = wildcard[2]!.length;
      if (prefix.length + digits > 6) return null;
      ranges
        ..add(int.parse(prefix + '0' * digits, radix: 16))
        ..add(int.parse(prefix + 'f' * digits, radix: 16));
      continue;
    }
    final range = _unicodeRange.firstMatch(part);
    if (range == null) return null;
    final start = int.parse(range[1]!, radix: 16);
    final end = range[2] == null ? start : int.parse(range[2]!, radix: 16);
    if (end < start) return null;
    ranges
      ..add(start)
      ..add(end);
  }
  return ranges.isEmpty ? null : ranges;
}

/// Whether a font for [ranges] has a character of a document with [chars].
/// What is not known counts as a yes.
bool unicodeRangeUsed(List<int>? ranges, Set<int>? chars) {
  if (ranges == null || chars == null) return true;
  for (final char in chars) {
    for (var i = 0; i < ranges.length; i += 2) {
      if (char >= ranges[i] && char <= ranges[i + 1]) return true;
    }
  }
  return false;
}

/// The code points of the text of a document.
class TextCodepoints {
  static final RegExp _entity = RegExp(r'&(#x[0-9a-f]+|#\d+|[a-z][a-z0-9]*);', caseSensitive: false);
  static const Map<String, int> _named = {
    'amp': 0x26, 'apos': 0x27, 'gt': 0x3E, 'lt': 0x3C, 'nbsp': 0xA0, 'quot': 0x22, //
  };

  final Uint8List _bmp = Uint8List(0x10000);
  final Set<int> _astral = {};
  bool _complete = true;

  /// The code points, or null when some of the text was not understood.
  Set<int>? toSet() => _complete
      ? {
          ..._astral,
          for (var i = 0; i < _bmp.length; i++)
            if (_bmp[i] != 0) i,
        }
      : null;

  void _add(int codePoint) {
    if (codePoint <= 0xFFFF) {
      _bmp[codePoint] = 1;
    } else if (codePoint <= 0x10FFFF) {
      _astral.add(codePoint);
    }
  }

  /// Adds [html], as written in the document, from [start] to [end].
  void add(String html, int start, int end) {
    for (var i = start; i < end; i++) {
      final code = html.codeUnitAt(i);
      if (code == 0x26) {
        final entity = _entity.matchAsPrefix(html, i);
        if (entity != null && entity.end <= end) {
          final body = entity[1]!;
          if (body.startsWith('#')) {
            final hex = body[1] == 'x' || body[1] == 'X';
            // A number out of the range of an integer is no character.
            _add((hex ? int.tryParse(body.substring(2), radix: 16) : int.tryParse(body.substring(1))) ?? 0x110000);
          } else if (_named[body.toLowerCase()] case final codePoint?) {
            _add(codePoint);
          } else {
            _complete = false;
          }
          i = entity.end - 1;
          continue;
        }
      }
      if (code & 0xFC00 == 0xD800 && i + 1 < end) {
        final low = html.codeUnitAt(i + 1);
        if (low & 0xFC00 == 0xDC00) {
          _astral.add(((code - 0xD800) << 10) + low - 0xDC00 + 0x10000);
          i++;
          continue;
        }
      }
      _bmp[code] = 1;
    }
  }
}

/// [family] without quotes, escapes or case, to compare it with another.
String normalizeFontFamily(String family) {
  var value = family.trim();
  if (value.length > 1 && (value[0] == '"' || value[0] == "'") && value.endsWith(value[0])) {
    value = value.substring(1, value.length - 1);
  }
  return value
      .replaceAllMapped(_hexEscape, (m) {
        final codePoint = int.parse(m[1]!, radix: 16);
        return String.fromCharCode(codePoint > 0x10FFFF ? 0xFFFD : codePoint);
      })
      .replaceAllMapped(_charEscape, (m) => m[1]!)
      .replaceAll(_whitespaces, ' ')
      .trim()
      .toLowerCase();
}

/// The families that the custom property [name] names as a value of
/// [property] (`font` or `font-family`).
typedef FontFamilyLookup = List<String> Function(String name, String property);

/// The normalized families of a `font-family` or `font` [value]. The keywords
/// of CSS and the system fonts (`font: menu`) are none. [lookup] resolves
/// `var()`.
List<String> parseFontFamilies(String property, String value, FontFamilyLookup lookup) {
  final segments = _splitTopLevel(value);
  final families = <String>[];
  if (property.toLowerCase() == 'font') {
    if (_resolveVar(segments[0], 'font', lookup) case final referenced?) {
      families.addAll(referenced);
      segments.removeAt(0);
    } else {
      final family = _shorthandFamily(segments[0]);
      if (family == null) return const [];
      segments[0] = family;
    }
  }
  for (final segment in segments) {
    if (_resolveVar(segment, 'font-family', lookup) case final referenced?) {
      families.addAll(referenced);
      continue;
    }
    final family = normalizeFontFamily(segment);
    if (family.isNotEmpty && !_cssWideKeywords.contains(family)) families.add(family);
  }
  return families;
}

/// The families of [value] when it is a `var()`, read as a value of
/// [property].
List<String>? _resolveVar(String value, String property, FontFamilyLookup lookup) {
  final tokens = _splitTopLevel(value.trim(), _space);
  final match = tokens.length == 1 ? _var.firstMatch(tokens[0]) : null;
  if (match == null) return null;
  return [...lookup(match[1]!, property), ...parseFontFamilies(property, match[2] ?? '', lookup)];
}

/// The family in the first [segment] of a `font` shorthand, or null when it
/// has no size and therefore no family (`font: inherit`).
String? _shorthandFamily(String segment) {
  final tokens = [
    for (final token in _splitTopLevel([for (final p in _splitTopLevel(segment, _slash)) p.trim()].join('/'), _space))
      if (token.isNotEmpty) token,
  ];
  final sizes = [for (final token in tokens) _splitTopLevel(token, _slash)[0]];
  var index = sizes.indexWhere((s) => _fontSize.hasMatch(s) || _fontSizeKeywords.contains(s.toLowerCase()));
  for (var i = sizes.length - 2; index == -1 && i >= 0; i--) {
    if (_varFunction.hasMatch(sizes[i])) index = i;
  }
  return index == -1 ? null : tokens.sublist(index + 1).join(' ');
}

/// Splits [value] at the [separator]s out of quotes and parentheses.
List<String> _splitTopLevel(String value, [RegExp? separator]) {
  separator ??= _comma;
  final segments = <String>[];
  var start = 0;
  var depth = 0;
  String? quote;
  for (var i = 0; i < value.length; i++) {
    final char = value[i];
    if (quote != null) {
      if (char == r'\') {
        i++;
      } else if (char == quote) {
        quote = null;
      }
      continue;
    }
    if (char == '"' || char == "'") {
      quote = char;
    } else if (char == '(') {
      depth++;
    } else if (char == ')') {
      if (depth > 0) depth--;
    } else if (depth == 0 && separator.hasMatch(char)) {
      segments.add(value.substring(start, i));
      start = i + 1;
    }
  }
  return segments..add(value.substring(start));
}
