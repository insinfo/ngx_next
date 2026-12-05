// `JSON.stringify` with JavaScript's exact output, used where the service
// worker formats must match Angular byte for byte:
//
// * `ngsw.json` is written with `JSON.stringify(control, null, 2)`;
// * manifest hashes are `sha1(JSON.stringify(manifest))`.
//
// Dart's `jsonEncode` differs from JavaScript for doubles on the VM
// (`1.0` vs `1`, `-0.0` vs `0`); everything else (string escaping, key
// order, indentation) follows the ECMAScript `SerializeJSONProperty`
// algorithm here. Map keys are serialized in iteration order, which for
// Dart's default (linked) maps is insertion order, as for parsed JSON in JS.
// (JavaScript objects list integer-like keys first; JSON decoded by dart2js
// keeps that order, while the VM keeps source order.)

/// Serializes [value] (null, bool, num, String, List and Map with String
/// keys) like JavaScript's `JSON.stringify(value, null, indent)`.
/// Non-finite numbers become `null`, as in JavaScript.
String jsJsonStringify(Object? value, {String indent = ''}) {
  final out = StringBuffer();
  _write(out, value, indent, '');
  return out.toString();
}

void _write(StringBuffer out, Object? value, String indent, String current) {
  if (value == null) {
    out.write('null');
  } else if (value is bool) {
    out.write(value ? 'true' : 'false');
  } else if (value is num) {
    out.write(jsNumberToString(value));
  } else if (value is String) {
    writeJsJsonString(out, value);
  } else if (value is List) {
    if (value.isEmpty) {
      out.write('[]');
      return;
    }
    final inner = current + indent;
    out.write('[');
    for (var i = 0; i < value.length; i++) {
      if (i > 0) out.write(',');
      if (indent.isNotEmpty) {
        out
          ..write('\n')
          ..write(inner);
      }
      _write(out, value[i], indent, inner);
    }
    if (indent.isNotEmpty) {
      out
        ..write('\n')
        ..write(current);
    }
    out.write(']');
  } else if (value is Map) {
    if (value.isEmpty) {
      out.write('{}');
      return;
    }
    final inner = current + indent;
    out.write('{');
    var first = true;
    value.forEach((k, v) {
      if (!first) out.write(',');
      first = false;
      if (indent.isNotEmpty) {
        out
          ..write('\n')
          ..write(inner);
      }
      writeJsJsonString(out, k.toString());
      out.write(indent.isNotEmpty ? ': ' : ':');
      _write(out, v, indent, inner);
    });
    if (indent.isNotEmpty) {
      out
        ..write('\n')
        ..write(current);
    }
    out.write('}');
  } else {
    throw ArgumentError.value(value, 'value', 'not JSON-serializable');
  }
}

/// JavaScript's `Number.prototype.toString()` for finite numbers, `null`
/// for NaN/Infinity (the JSON serialization of non-finite numbers).
String jsNumberToString(num n) {
  if (n is int && n.abs() < 9007199254740992) return n.toString();
  final d = n.toDouble();
  if (!d.isFinite) return 'null';
  if (d == 0) return '0'; // Also `-0`.

  // The shortest round-trip digits of `d` (Dart and JavaScript use the same
  // shortest representation; only the layout differs), as `0.<digits> *
  // 10^exponent`.
  var text = d.toString();
  final negative = text.startsWith('-');
  if (negative) text = text.substring(1);
  var exp = 0;
  final e = text.indexOf('e');
  if (e >= 0) {
    exp = int.parse(text.substring(e + 1));
    text = text.substring(0, e);
  }
  final dot = text.indexOf('.');
  final intLength = dot < 0 ? text.length : dot;
  var digits = dot < 0 ? text : '${text.substring(0, dot)}${text.substring(dot + 1)}';
  var exponent = intLength + exp;
  var lead = 0;
  while (lead < digits.length - 1 && digits.codeUnitAt(lead) == 0x30) {
    lead++;
  }
  digits = digits.substring(lead);
  exponent -= lead;
  var trail = digits.length;
  while (trail > 1 && digits.codeUnitAt(trail - 1) == 0x30) {
    trail--;
  }
  digits = digits.substring(0, trail);

  // ECMAScript Number::toString (radix 10).
  final k = digits.length;
  final String body;
  if (k <= exponent && exponent <= 21) {
    body = digits + '0' * (exponent - k);
  } else if (0 < exponent && exponent <= 21) {
    body = '${digits.substring(0, exponent)}.${digits.substring(exponent)}';
  } else if (-6 < exponent && exponent <= 0) {
    body = '0.${'0' * -exponent}$digits';
  } else {
    final e = exponent - 1;
    final mantissa = k == 1 ? digits : '${digits[0]}.${digits.substring(1)}';
    body = '${mantissa}e${e < 0 ? '-' : '+'}${e.abs()}';
  }
  return negative ? '-$body' : body;
}

/// Writes [s] as a JSON string literal with JavaScript's escaping
/// (`QuoteJSONString`): `"` `\` and control characters, plus lone
/// surrogates, are escaped.
void writeJsJsonString(StringBuffer out, String s) {
  out.writeCharCode(0x22);
  final n = s.length;
  var start = 0;
  for (var i = 0; i < n; i++) {
    final c = s.codeUnitAt(i);
    String? short;
    var escapeHex = false;
    if (c < 0x20) {
      switch (c) {
        case 0x08:
          short = 'b';
        case 0x09:
          short = 't';
        case 0x0a:
          short = 'n';
        case 0x0c:
          short = 'f';
        case 0x0d:
          short = 'r';
        default:
          escapeHex = true;
      }
    } else if (c == 0x22) {
      short = '"';
    } else if (c == 0x5c) {
      short = r'\';
    } else if (c >= 0xd800 && c <= 0xdfff) {
      // Escape unpaired surrogates only (well-formed JSON.stringify).
      final isLead = c <= 0xdbff;
      final paired = isLead
          ? (i + 1 < n && _isTrail(s.codeUnitAt(i + 1)))
          : (i > 0 && _isLead(s.codeUnitAt(i - 1)));
      if (!paired) escapeHex = true;
    }
    if (short == null && !escapeHex) continue;
    if (start < i) out.write(s.substring(start, i));
    out.writeCharCode(0x5c);
    if (short != null) {
      out.write(short);
    } else {
      out.writeCharCode(0x75); // 'u'
      out.write(c.toRadixString(16).padLeft(4, '0'));
    }
    start = i + 1;
  }
  if (start < n) out.write(s.substring(start));
  out.writeCharCode(0x22);
}

bool _isLead(int c) => c >= 0xd800 && c <= 0xdbff;
bool _isTrail(int c) => c >= 0xdc00 && c <= 0xdfff;
