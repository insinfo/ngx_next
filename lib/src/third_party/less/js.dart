// The JavaScript semantics Less relies on: number formatting and coercion,
// `Math.round`, `String.prototype.trim`, regular expression character classes
// and `String.prototype.replace` templates.

import 'less_error.dart';

/// `String(value)` of a JavaScript number.
String jsNumber(double value) {
  if (value == 0) return '0'; // Also -0.
  final text = value.toString();
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

/// `String(value)` of a value of a node.
String jsString(Object? value) => switch (value) {
      String() => value,
      null => 'undefined',
      double() => jsNumber(value),
      List() => value.map((v) => v == null ? '' : jsString(v)).join(','),
      _ => value.toString(),
    };

/// `Math.round(value)`: halves round up (also the negative ones).
double jsRound(double value) {
  if (!value.isFinite) return value;
  final rounded = value.roundToDouble();
  return value - rounded == 0.5 ? rounded + 1 : rounded;
}

/// `Number(value)` of a string.
double jsToNumber(String value) {
  final text = value.trim();
  return text.isEmpty ? 0 : double.tryParse(text) ?? double.nan;
}

/// `parseFloat(value)`: the number [value] starts with, or NaN.
double jsParseFloat(String value) {
  final match = _float.firstMatch(value);
  return match == null ? double.nan : double.parse(match[1]!);
}

final RegExp _float = RegExp(r'^\s*([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)');

/// What a JavaScript `TypeError` is here: upstream has them where a node is
/// not of the expected type, and reports their message.
Never jsTypeError(String message) => throw LessError(message: message);

/// `Cannot read properties of undefined (reading 'x')`.
Never jsUndefined(String property) => jsTypeError("Cannot read properties of undefined (reading '$property')");

/// `[0-9]`.
bool isDigit(int c) => c >= 0x30 && c <= 0x39;

/// `[A-Za-z]`.
bool isLetter(int c) => (c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A);

/// `\w`.
bool isWordChar(int c) => isLetter(c) || isDigit(c) || c == 0x5F;

/// `[\w-]`.
bool isNameChar(int c) => isLetter(c) || isDigit(c) || c == 0x5F || c == 0x2D;

/// `[A-Fa-f0-9]`.
bool isHexDigit(int c) => isDigit(c) || (c >= 0x61 && c <= 0x66) || (c >= 0x41 && c <= 0x46);

/// `\s`.
bool isSpace(int c) {
  if (c <= 0x20) return c == 0x20 || (c >= 0x09 && c <= 0x0D);
  if (c < 0xA0) return false;
  return c == 0xA0 ||
      c == 0xFEFF ||
      c == 0x1680 ||
      (c >= 0x2000 && c <= 0x200A) ||
      c == 0x2028 ||
      c == 0x2029 ||
      c == 0x202F ||
      c == 0x205F ||
      c == 0x3000;
}

/// `text.replace(pattern, replacement)`: [replacement] may refer to the match
/// (`$&`, `$1`, `$<name>`, ...). Only the first match unless [global].
String jsReplace(String text, RegExp pattern, String replacement, {required bool global}) {
  String expand(Match m) => replacement.contains(r'$') ? _expand(text, m as RegExpMatch, replacement) : replacement;
  return global ? text.replaceAllMapped(pattern, expand) : text.replaceFirstMapped(pattern, expand);
}

String _expand(String text, RegExpMatch m, String template) {
  final out = StringBuffer();
  final hasNames = m.groupNames.isNotEmpty;
  var i = 0;
  while (i < template.length) {
    final c = template.codeUnitAt(i);
    if (c != 0x24 || i + 1 == template.length) {
      out.writeCharCode(c);
      i++;
      continue;
    }
    final next = template.codeUnitAt(i + 1);
    switch (next) {
      case 0x24: // $$
        out.write(r'$');
        i += 2;
      case 0x26: // $&
        out.write(m[0]);
        i += 2;
      case 0x60: // $`
        out.write(text.substring(0, m.start));
        i += 2;
      case 0x27: // $'
        out.write(text.substring(m.end));
        i += 2;
      case 0x3C when hasNames && template.contains('>', i): // $<name>
        final end = template.indexOf('>', i);
        final name = template.substring(i + 2, end);
        if (m.groupNames.contains(name)) out.write(m.namedGroup(name) ?? '');
        i = end + 1;
      default:
        // $n or $nn.
        var end = i + 1;
        while (end < template.length && end < i + 3 && isDigit(template.codeUnitAt(end))) {
          end++;
        }
        while (end > i + 1) {
          final group = int.parse(template.substring(i + 1, end));
          if (group >= 1 && group <= m.groupCount) {
            out.write(m[group] ?? '');
            break;
          }
          end--;
        }
        if (end == i + 1) {
          out.write(r'$');
        }
        i = end;
    }
  }
  return out.toString();
}
