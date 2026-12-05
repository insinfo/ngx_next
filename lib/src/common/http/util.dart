// Internal helpers of the http package: JavaScript string/URL semantics
// (encodeURI, decodeURIComponent, URLSearchParams, `${number}`) and the
// stream plumbing that maps RxJS cold observables onto Dart streams.
import 'dart:async';
import 'dart:convert';

export '../../core/view/view.dart' show ngDevModeEnabled;
export '../util/console.dart' show consoleWarn, consoleError;

// ---------------------------------------------------------------------------
// JavaScript string conversions
// ---------------------------------------------------------------------------

/// JavaScript's `${value}` for the primitive values accepted by
/// `HttpParams`/`HttpHeaders` (string, number, boolean). Integral doubles
/// print without a fraction (`1.0` -> `'1'`), like JS numbers.
String jsToString(Object? value) {
  if (value is String) return value;
  if (value is double) {
    if (value.isNaN) return 'NaN';
    if (value.isInfinite) return value > 0 ? 'Infinity' : '-Infinity';
    if (value == value.truncateToDouble() && value.abs() < 1e21) {
      return value.toInt().toString();
    }
  }
  return '$value';
}

const String _hex = '0123456789ABCDEF';

// Characters left untouched by `encodeURI`: A-Z a-z 0-9 ; , / ? : @ & = + $ - _ . ! ~ * ' ( ) #
final List<bool> _encodeUriSafe = _table(r";,/?:@&=+$-_.!~*'()#");

// Characters left untouched by the application/x-www-form-urlencoded
// serializer (URLSearchParams): * - . _ and alphanumerics.
final List<bool> _formSafe = _table('*-._');

List<bool> _table(String extra) {
  final t = List<bool>.filled(128, false);
  for (var c = 0x30; c <= 0x39; c++) {
    t[c] = true;
  }
  for (var c = 0x41; c <= 0x5A; c++) {
    t[c] = true;
  }
  for (var c = 0x61; c <= 0x7A; c++) {
    t[c] = true;
  }
  for (final c in extra.codeUnits) {
    t[c] = true;
  }
  return t;
}

/// Angular's `standardEncoding`:
/// `encodeURI(v).replace(/[&+#]/g, encodeURIComponent)`.
String standardEncoding(String v) {
  StringBuffer? out;
  final units = v.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    if (c < 128 && _encodeUriSafe[c] && c != 0x26 && c != 0x2B && c != 0x23) {
      out?.writeCharCode(c);
      continue;
    }
    out ??= StringBuffer(v.substring(0, i));
    if (c < 128) {
      _writePercent(out, c);
      continue;
    }
    // Encode the full code point as UTF-8 (surrogate pairs combined).
    var cp = c;
    if (c >= 0xD800 && c <= 0xDBFF && i + 1 < units.length) {
      final lo = units[i + 1];
      if (lo >= 0xDC00 && lo <= 0xDFFF) {
        cp = 0x10000 + ((c - 0xD800) << 10) + (lo - 0xDC00);
        i++;
      }
    }
    for (final b in utf8.encode(String.fromCharCode(cp))) {
      _writePercent(out, b);
    }
  }
  return out == null ? v : out.toString();
}

void _writePercent(StringBuffer out, int byte) {
  out
    ..writeCharCode(0x25)
    ..writeCharCode(_hex.codeUnitAt(byte >> 4))
    ..writeCharCode(_hex.codeUnitAt(byte & 0xF));
}

/// JavaScript's `decodeURIComponent`. Throws [FormatException] (JS throws
/// `URIError`) on malformed sequences.
String decodeUriComponent(String s) => s.contains('%') ? Uri.decodeComponent(s) : s;

/// The application/x-www-form-urlencoded serializer used by
/// `URLSearchParams.prototype.toString` (spaces become `+`).
String formUrlEncode(String v) {
  final out = StringBuffer();
  for (final b in utf8.encode(v)) {
    if (b == 0x20) {
      out.writeCharCode(0x2B);
    } else if (b < 128 && _formSafe[b]) {
      out.writeCharCode(b);
    } else {
      _writePercent(out, b);
    }
  }
  return out.toString();
}

/// The application/x-www-form-urlencoded parser used by
/// `new URLSearchParams(string)`: lenient percent-decoding (invalid
/// sequences are kept verbatim) and `+` as space.
List<MapEntry<String, String>> parseFormUrlEncoded(String input) {
  final result = <MapEntry<String, String>>[];
  var s = input;
  if (s.startsWith('?')) s = s.substring(1);
  for (final part in s.split('&')) {
    if (part.isEmpty) continue;
    final eq = part.indexOf('=');
    final name = eq < 0 ? part : part.substring(0, eq);
    final value = eq < 0 ? '' : part.substring(eq + 1);
    result.add(MapEntry(_formDecode(name), _formDecode(value)));
  }
  return result;
}

String _formDecode(String s) {
  if (!s.contains('%') && !s.contains('+')) return s;
  final bytes = <int>[];
  final input = utf8.encode(s);
  for (var i = 0; i < input.length; i++) {
    final b = input[i];
    if (b == 0x2B) {
      bytes.add(0x20);
    } else if (b == 0x25 && i + 2 < input.length && _isHex(input[i + 1]) && _isHex(input[i + 2])) {
      bytes.add(_hexValue(input[i + 1]) << 4 | _hexValue(input[i + 2]));
      i += 2;
    } else {
      bytes.add(b);
    }
  }
  return utf8.decode(bytes, allowMalformed: true);
}

bool _isHex(int c) => (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x46) || (c >= 0x61 && c <= 0x66);

int _hexValue(int c) {
  if (c <= 0x39) return c - 0x30;
  if (c <= 0x46) return c - 0x41 + 10;
  return c - 0x61 + 10;
}

/// `const p = new URLSearchParams(s); p.sort(); p.toString()`: a stable sort
/// by name, comparing UTF-16 code units.
String sortAndSerializeFormUrlEncoded(String s) {
  final entries = parseFormUrlEncoded(s);
  _stableSortByKey(entries);
  return entries.map((e) => '${formUrlEncode(e.key)}=${formUrlEncode(e.value)}').join('&');
}

void _stableSortByKey(List<MapEntry<String, String>> entries) {
  // Insertion sort is stable and the lists are tiny; `List.sort` is not
  // guaranteed to be stable.
  for (var i = 1; i < entries.length; i++) {
    final e = entries[i];
    var j = i - 1;
    while (j >= 0 && entries[j].key.compareTo(e.key) > 0) {
      entries[j + 1] = entries[j];
      j--;
    }
    entries[j + 1] = e;
  }
}

// ---------------------------------------------------------------------------
// Streams: RxJS operators used by Angular's http package
// ---------------------------------------------------------------------------

/// `defer(factory)`: a cold stream that calls [factory] on every listen and
/// forwards its events. A synchronous throw from [factory] becomes an error
/// event, as in RxJS. Events are forwarded synchronously (no extra microtask
/// per layer).
Stream<T> deferStream<T>(Stream<T> Function() factory) {
  return Stream<T>.multi((controller) {
    final Stream<T> source;
    try {
      source = factory();
    } catch (e, st) {
      controller
        ..addErrorSync(e, st)
        ..closeSync();
      return;
    }
    forwardTo(controller, source);
  });
}

/// Pipes [source] into [controller], forwarding pause/resume/cancel.
/// [onDone] (if given) runs once when the subscription ends for any reason
/// (completion, error or cancel), like RxJS `finalize`.
void forwardTo<T>(MultiStreamController<T> controller, Stream<T> source, {void Function()? onDone}) {
  var finalized = false;
  void finalize() {
    if (finalized) return;
    finalized = true;
    onDone?.call();
  }

  final sub = source.listen(
    controller.addSync,
    onError: (Object e, StackTrace st) {
      controller.addErrorSync(e, st);
    },
    onDone: () {
      controller.closeSync();
      finalize();
    },
  );
  controller
    ..onPause = sub.pause
    ..onResume = sub.resume
    ..onCancel = () {
      final f = sub.cancel();
      finalize();
      return f;
    };
}

/// `source.pipe(finalize(fn))`.
Stream<T> finalizeStream<T>(Stream<T> source, void Function() fn) {
  return Stream<T>.multi((controller) => forwardTo(controller, source, onDone: fn), isBroadcast: false);
}
