// Generates Dart locale data (lib/locales/*.dart) from Angular's locale data.
//
// Angular's locale files are plain array literals plus a small plural
// function (see angular/packages/common/locales/generate-locales-tool). This
// tool parses those literals, translates the plural function (a small subset
// of JavaScript: Math.floor/abs, parseInt, toString().replace(regex), %, ===,
// &&, ||, !) into Dart with exact JS semantics, and emits typed `const`
// `LocaleData` / `ExtraLocaleData` objects.
//
// Sources understood:
//  * Angular's bundled `common/locales/closure-locale.ts` (~100 locales with
//    their extra data and aliases) - the default source;
//  * `core/src/i18n/locale_en.ts` (the default `en` locale);
//  * any standalone locale file as published in `@angular/common/locales`
//    (`<id>.ts|.mjs|.js` + `extra/<id>.ts|.mjs|.js`), via `--dir` or
//    `--file`/`--extra`.
//
// Usage (from the package root):
//   dart run tool/gen_locales.dart                  # default set
//   dart run tool/gen_locales.dart fr-CA ko         # specific locales
//   dart run tool/gen_locales.dart --all            # every closure locale
//   dart run tool/gen_locales.dart --list           # list available ids
//   dart run tool/gen_locales.dart --dir node_modules/@angular/common/locales sw
//   dart run tool/gen_locales.dart --file path/xx.ts --extra path/extra/xx.ts
//   dart run tool/gen_locales.dart --currencies     # regenerate currencies.dart
//
// Options: --angular=<angular repo root> (default ../referencias/angular),
//          --out=<dir> (default lib/locales).
//
// lib/locales has every locale of `@angular/common`, generated with:
//   dart run tool/gen_locales.dart --dir=<unpacked npm package>/locales --all
import 'dart:convert';
import 'dart:io';

const List<String> defaultLocales = [
  'en', 'pt', 'pt-PT', 'es', 'fr', 'de', 'it', 'ja', 'zh',
  // Locales used by the ported Angular specs.
  'ar', 'da', 'de-AT', 'en-AU', 'en-CA', 'es-US', 'fi', 'he', 'hu', 'ro', 'sr', 'th',
];

/// English extra data (`@angular/common/locales/extra/en`). The `en` locale
/// is built into Angular core (`locale_en.ts`), whose extra data is only
/// produced at build time from CLDR.
const String enExtraSource = '[[["mi","n","in the morning","in the afternoon","in the evening","at night"],'
    '["midnight","noon","in the morning","in the afternoon","in the evening","at night"],u],'
    '[["midnight","noon","morning","afternoon","evening","night"],u,u],'
    '["00:00","12:00",["00:00","12:00"],["12:00","18:00"],["18:00","21:00"],["21:00","24:00"]]]';

void main(List<String> args) {
  var angularRoot = '../referencias/angular';
  var outDir = 'lib/locales';
  String? dir;
  String? file;
  String? extraFile;
  var all = false;
  var list = false;
  var currencies = false;
  final ids = <String>[];
  for (final a in args) {
    if (a.startsWith('--angular=')) {
      angularRoot = a.substring(10);
    } else if (a.startsWith('--out=')) {
      outDir = a.substring(6);
    } else if (a.startsWith('--dir=')) {
      dir = a.substring(6);
    } else if (a.startsWith('--file=')) {
      file = a.substring(7);
    } else if (a.startsWith('--extra=')) {
      extraFile = a.substring(8);
    } else if (a == '--all') {
      all = true;
    } else if (a == '--list') {
      list = true;
    } else if (a == '--currencies') {
      currencies = true;
    } else if (a == '--help' || a == '-h') {
      stdout.writeln(_usage);
      return;
    } else if (a.startsWith('--')) {
      stderr.writeln('Unknown option $a\n$_usage');
      exit(64);
    } else {
      ids.add(a);
    }
  }

  if (currencies) {
    final src = File('$angularRoot/packages/common/src/i18n/currencies.ts').readAsStringSync();
    final out = File('lib/src/common/i18n/currencies.dart');
    out.writeAsStringSync(generateCurrencies(src));
    stdout.writeln('wrote ${out.path}');
    if (ids.isEmpty && !all && file == null) return;
  }

  Directory(outDir).createSync(recursive: true);

  if (file != null) {
    final data = parseStandaloneLocale(File(file).readAsStringSync(), file);
    final extra = extraFile == null ? null : parseStandaloneExtra(File(extraFile).readAsStringSync(), extraFile);
    _write(outDir, LocaleSource(data.id, data, extra, const [], file));
    return;
  }

  if (dir != null && all) {
    final names = [
      for (final f in Directory(dir).listSync())
        if (f is File)
          if (RegExp(r'^([A-Za-z0-9-]+)\.(?:js|mjs)$').firstMatch(f.uri.pathSegments.last) case final m?) m[1]!,
    ]..sort();
    for (final id in names) {
      _write(outDir, _fromDir(dir, id));
    }
    return;
  }

  final closure = ClosureBundle.parse(
      File('$angularRoot/packages/common/locales/closure-locale.ts').readAsStringSync());
  if (list) {
    stdout.writeln(closure.ids.join(' '));
    return;
  }
  final wanted = all ? ['en', ...closure.ids] : (ids.isEmpty ? defaultLocales : ids);
  for (final id in wanted) {
    LocaleSource src;
    if (dir != null) {
      src = _fromDir(dir, id);
    } else if (_normalize(id) == 'en') {
      final data = parseStandaloneLocale(
          File('$angularRoot/packages/core/src/i18n/locale_en.ts').readAsStringSync(), 'locale_en.ts');
      final extra = parseExtraArray(parseLiteral(enExtraSource, 'en extra'), 'en extra');
      src = LocaleSource('en', data, extra, const ['en-US'], 'angular/packages/core/src/i18n/locale_en.ts');
    } else {
      src = closure.get(id);
    }
    _write(outDir, src);
  }
}

const String _usage = '''
Generates Dart locale data from Angular locale files.
  dart run tool/gen_locales.dart [ids...] [--all] [--list] [--currencies]
      [--dir=<@angular/common/locales dir>] [--file=<xx.ts> [--extra=<extra/xx.ts>]]
      [--angular=<angular repo root>] [--out=<output dir>]''';

LocaleSource _fromDir(String dir, String id) {
  for (final ext in const ['.ts', '.mjs', '.js']) {
    final f = File('$dir/$id$ext');
    if (!f.existsSync()) continue;
    final data = parseStandaloneLocale(f.readAsStringSync(), f.path);
    final ef = File('$dir/extra/$id$ext');
    final extra = ef.existsSync() ? parseStandaloneExtra(ef.readAsStringSync(), ef.path) : null;
    return LocaleSource(id, data, extra, const [], '${_packageVersion(dir)}locales/$id.js');
  }
  throw StateError('No locale file for "$id" in $dir');
}

/// `@angular/common <version> `, for the `locales` folder of that package.
String _packageVersion(String dir) {
  final package = File('$dir/../package.json');
  if (!package.existsSync()) return '';
  final json = jsonDecode(package.readAsStringSync()) as Map<String, Object?>;
  return '${json['name']} ${json['version']} ';
}

void _write(String outDir, LocaleSource src) {
  final name = fileNameFor(src.id);
  final out = File('$outDir/$name.dart');
  out.writeAsStringSync(emitLocaleFile(src));
  stdout.writeln('wrote ${out.path}');
}

String _normalize(String id) => id.toLowerCase().replaceAll('_', '-');

/// `pt-PT` -> `pt_pt`.
String fileNameFor(String id) => _normalize(id).replaceAll('-', '_');

/// `pt-PT` -> `PtPT`, `zh-Hant-HK` -> `ZhHantHK`.
String pascalFor(String id) =>
    id.split(RegExp('[-_]')).map((p) => p.isEmpty ? p : p[0].toUpperCase() + p.substring(1)).join();

// ---------------------------------------------------------------------------
// Sources
// ---------------------------------------------------------------------------

class LocaleSource {
  LocaleSource(this.id, this.data, this.extra, this.aliases, this.origin);
  final String id;
  final ParsedLocale data;
  final List<Object?>? extra;
  final List<String> aliases;
  final String origin;
}

class ParsedLocale {
  ParsedLocale(this.id, this.array, this.plural);
  final String id;
  final List<Object?> array;
  final JsFunction plural;
}

class JsFunction {
  JsFunction(this.param, this.body);
  final String param;
  final String body;
}

/// Parses a standalone Angular locale file (`export default [...]` + a
/// `plural` function).
ParsedLocale parseStandaloneLocale(String src, String origin) {
  final fns = extractFunctions(src);
  final exportIdx = src.indexOf('export default');
  if (exportIdx < 0) throw FormatException('No `export default` in $origin');
  final lit = _literalAt(src, exportIdx + 'export default'.length, origin);
  final arr = lit as List<Object?>;
  final pluralRef = arr.last;
  final fn = pluralRef is JsRef ? fns[pluralRef.name] : null;
  if (fn == null) throw FormatException('Plural function not found in $origin');
  return ParsedLocale(arr[0]! as String, arr, fn);
}

List<Object?> parseStandaloneExtra(String src, String origin) {
  final exportIdx = src.indexOf('export default');
  if (exportIdx < 0) throw FormatException('No `export default` in $origin');
  return parseExtraArray(_literalAt(src, exportIdx + 'export default'.length, origin), origin);
}

List<Object?> parseExtraArray(Object? lit, String origin) {
  if (lit is! List<Object?>) throw FormatException('Extra data of $origin is not an array');
  return lit;
}

Object? _literalAt(String src, int start, String origin) {
  final p = LiteralParser(src, start, origin);
  return p.parseValue();
}

Object? parseLiteral(String src, String origin) => LiteralParser(src, 0, origin).parseValue();

/// Extracts `function name(param: number): number { ... }` declarations.
Map<String, JsFunction> extractFunctions(String src) {
  final result = <String, JsFunction>{};
  final re = RegExp(r'function\s+([A-Za-z_$][\w$]*)\s*\(\s*([A-Za-z_$][\w$]*)\s*(?::\s*number)?\s*\)\s*(?::\s*number)?\s*\{');
  for (final m in re.allMatches(src)) {
    var depth = 1;
    var i = m.end;
    while (depth > 0 && i < src.length) {
      final c = src[i];
      if (c == '{') depth++;
      if (c == '}') depth--;
      if (c == '/' && i + 1 < src.length && src[i + 1] != '/' && src[i + 1] != '*') {
        // Skip regex literals so braces inside them are not counted.
        final prev = src.substring(0, i).trimRight();
        if (prev.endsWith('(') || prev.endsWith(',')) {
          i = _skipRegex(src, i);
          continue;
        }
      }
      i++;
    }
    result[m[1]!] = JsFunction(m[2]!, src.substring(m.end, i - 1));
  }
  return result;
}

int _skipRegex(String src, int start) {
  var i = start + 1;
  var inClass = false;
  while (i < src.length) {
    final c = src[i];
    if (c == '\\') {
      i += 2;
      continue;
    }
    if (c == '[') inClass = true;
    if (c == ']') inClass = false;
    if (c == '/' && !inClass) break;
    i++;
  }
  i++;
  while (i < src.length && RegExp('[a-z]').hasMatch(src[i])) {
    i++;
  }
  return i;
}

/// Angular's closure bundle (`closure-locale.ts`).
class ClosureBundle {
  ClosureBundle(this._consts, this._fns, this._aliases, this.ids);

  final Map<String, Object?> _consts;
  final Map<String, JsFunction> _fns;

  /// Canonical locale id -> case labels of its `switch` branch.
  final Map<String, List<String>> _aliases;
  final List<String> ids;

  static ClosureBundle parse(String src) {
    final fns = extractFunctions(src);
    final consts = <String, Object?>{};
    final re = RegExp(r'export const (locale_[\w]+) = ');
    for (final m in re.allMatches(src)) {
      final v = LiteralParser(src, m.end, m[1]!).parseValue();
      consts[m[1]!] = v;
    }
    // switch (goog.LOCALE) { case 'pt': case 'pt-BR': ... l = locale_pt; ...
    final aliases = <String, List<String>>{};
    final ids = <String>[];
    final caseRe = RegExp(r"((?:case '[^']+':\s*)+)\s*l = (locale_[\w]+);");
    for (final m in caseRe.allMatches(src)) {
      final labels = RegExp(r"case '([^']+)'").allMatches(m[1]!).map((c) => c[1]!).toList();
      final data = consts[m[2]!];
      if (data is! List<Object?>) continue;
      final id = data[0]! as String;
      aliases[_normalize(id)] = labels;
      ids.add(id);
    }
    return ClosureBundle(consts, fns, aliases, ids);
  }

  LocaleSource get(String requested) {
    final n = _normalize(requested);
    String? canonical;
    for (final e in _aliases.entries) {
      if (e.key == n || e.value.any((l) => _normalize(l) == n)) {
        canonical = e.key;
        break;
      }
    }
    if (canonical == null) {
      throw StateError('Locale "$requested" is not in closure-locale.ts. Use --dir/--file with '
          '@angular/common/locales to generate it (available: ${ids.join(' ')}).');
    }
    final varName = 'locale_${canonical.replaceAll('-', '_')}';
    final key = _consts.keys.firstWhere((k) => k.toLowerCase() == varName, orElse: () => varName);
    final arr = _resolve(key)! as List<Object?>;
    final extraKey = 'locale_extra_${key.substring('locale_'.length)}';
    final extra = _resolve(extraKey) as List<Object?>?;
    final pluralRef = arr.last;
    final fn = pluralRef is JsRef ? _fns[pluralRef.name] : null;
    if (fn == null) throw StateError('Plural function of $key not found');
    final id = arr[0]! as String;
    final aliases = [
      for (final l in _aliases[canonical]!)
        if (_normalize(l) != _normalize(id) && !l.contains('_')) l,
    ];
    return LocaleSource(id, ParsedLocale(id, arr, fn), extra, aliases,
        'angular/packages/common/locales/closure-locale.ts ($key)');
  }

  Object? _resolve(String name) {
    var v = _consts[name];
    var guard = 0;
    while (v is JsRef && guard++ < 10) {
      v = _consts[v.name];
    }
    return v;
  }
}

// ---------------------------------------------------------------------------
// JS literal parser
// ---------------------------------------------------------------------------

/// A reference to an identifier (plural function or another const).
class JsRef {
  JsRef(this.name);
  final String name;
  @override
  String toString() => name;
}

class LiteralParser {
  LiteralParser(this.src, this.pos, this.origin);
  final String src;
  int pos;
  final String origin;

  Never _fail(String msg) => throw FormatException('$msg in $origin', src, pos);

  void _ws() {
    while (pos < src.length) {
      final c = src.codeUnitAt(pos);
      if (c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09) {
        pos++;
      } else if (src.startsWith('//', pos)) {
        final nl = src.indexOf('\n', pos);
        pos = nl < 0 ? src.length : nl;
      } else if (src.startsWith('/*', pos)) {
        final end = src.indexOf('*/', pos);
        pos = end < 0 ? src.length : end + 2;
      } else {
        break;
      }
    }
  }

  Object? parseValue() {
    _ws();
    if (pos >= src.length) _fail('Unexpected end');
    final c = src[pos];
    if (c == '[') return _array();
    if (c == '{') return _object();
    if (c == '"' || c == "'") return _string();
    if (RegExp(r'[-0-9.]').hasMatch(c)) return _number();
    final m = RegExp(r'[A-Za-z_$][\w$]*').matchAsPrefix(src, pos);
    if (m == null) _fail('Unexpected "$c"');
    pos = m.end;
    final id = m[0]!;
    if (id == 'u' || id == 'undefined' || id == 'null') return null;
    if (id == 'true') return true;
    if (id == 'false') return false;
    return JsRef(id);
  }

  List<Object?> _array() {
    pos++; // [
    final out = <Object?>[];
    _ws();
    if (src[pos] == ']') {
      pos++;
      return out;
    }
    while (true) {
      _ws();
      if (src[pos] == ',') {
        out.add(null); // hole
        pos++;
        continue;
      }
      if (src[pos] == ']') {
        pos++;
        return out;
      }
      out.add(parseValue());
      _ws();
      if (src[pos] == ',') {
        pos++;
        _ws();
        if (src[pos] == ']') {
          pos++;
          return out;
        }
      } else if (src[pos] == ']') {
        pos++;
        return out;
      } else {
        _fail('Expected , or ]');
      }
    }
  }

  Map<String, Object?> _object() {
    pos++; // {
    final out = <String, Object?>{};
    while (true) {
      _ws();
      if (src[pos] == '}') {
        pos++;
        return out;
      }
      String key;
      if (src[pos] == '"' || src[pos] == "'") {
        key = _string();
      } else {
        final m = RegExp(r'[\w$]+').matchAsPrefix(src, pos);
        if (m == null) _fail('Expected key');
        key = m[0]!;
        pos = m.end;
      }
      _ws();
      if (src[pos] != ':') _fail('Expected :');
      pos++;
      out[key] = parseValue();
      _ws();
      if (src[pos] == ',') {
        pos++;
      } else if (src[pos] != '}') {
        _fail('Expected , or }');
      }
    }
  }

  num _number() {
    final m = RegExp(r'-?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?').matchAsPrefix(src, pos);
    if (m == null) _fail('Bad number');
    pos = m.end;
    return num.parse(m[0]!);
  }

  String _string() {
    final q = src[pos++];
    final sb = StringBuffer();
    while (true) {
      if (pos >= src.length) _fail('Unterminated string');
      final c = src[pos++];
      if (c == q) break;
      if (c != r'\') {
        sb.write(c);
        continue;
      }
      final e = src[pos++];
      switch (e) {
        case 'n':
          sb.write('\n');
        case 't':
          sb.write('\t');
        case 'r':
          sb.write('\r');
        case 'b':
          sb.write('\b');
        case 'f':
          sb.write('\f');
        case 'v':
          sb.write('\v');
        case '0':
          sb.write('\x00');
        case 'x':
          sb.writeCharCode(int.parse(src.substring(pos, pos + 2), radix: 16));
          pos += 2;
        case 'u':
          if (src[pos] == '{') {
            final end = src.indexOf('}', pos);
            sb.writeCharCode(int.parse(src.substring(pos + 1, end), radix: 16));
            pos = end + 1;
          } else {
            sb.writeCharCode(int.parse(src.substring(pos, pos + 4), radix: 16));
            pos += 4;
          }
        case '\n':
          break; // line continuation
        default:
          sb.write(e);
      }
    }
    return sb.toString();
  }
}

// ---------------------------------------------------------------------------
// Emitting Dart
// ---------------------------------------------------------------------------

String emitLocaleFile(LocaleSource src) {
  final p = pascalFor(src.id);
  var a = src.data.array;
  if (a.length == 19) {
    // The locales that CLDR removed (ff-CM, ff-GN and ff-MR) lack the currency
    // code and the directionality, which shifts the indices in Angular.
    a = [...a.take(15), null, ...a.skip(15).take(3), 'ltr', a.last];
  }
  if (a.length != 21) {
    throw FormatException('Unexpected locale array length ${a.length} for ${src.id}');
  }
  final dir = a[19];
  final plural = PluralTranslator(src.data.plural).translate();

  final sb = StringBuffer()
    ..writeln('// THIS CODE IS GENERATED by tool/gen_locales.dart - DO NOT MODIFY.')
    ..writeln('// Source: ${src.origin}')
    ..writeln('// ignore_for_file: prefer_single_quotes, lines_longer_than_80_chars')
    ..writeln("import '../src/common/i18n/locale_data.dart';");
  if (plural.usesJsHelpers) sb.writeln("import '../src/common/util/js.dart';");
  sb
    ..writeln()
    ..write(plural.code)
    ..writeln()
    ..writeln('/// Locale data for `${src.id}`.')
    ..writeln('const LocaleData locale$p = LocaleData(')
    ..writeln('  localeId: ${dartString(a[0]! as String)},')
    ..writeln('  dayPeriodsFormat: ${_widths(a[1])},');
  if (a[2] != null) sb.writeln('  dayPeriodsStandalone: ${_widths(a[2])},');
  sb.writeln('  daysFormat: ${_widths(a[3])},');
  if (a[4] != null) sb.writeln('  daysStandalone: ${_widths(a[4])},');
  sb.writeln('  monthsFormat: ${_widths(a[5])},');
  if (a[6] != null) sb.writeln('  monthsStandalone: ${_widths(a[6])},');
  sb
    ..writeln('  eras: ${_widths(a[7])},')
    ..writeln('  firstDayOfWeek: ${a[8]},')
    ..writeln('  weekendRange: ${_intList(a[9])},')
    ..writeln('  dateFormat: ${_stringList(a[10])},')
    ..writeln('  timeFormat: ${_stringList(a[11])},')
    ..writeln('  dateTimeFormat: ${_stringList(a[12])},')
    ..writeln('  numberSymbols: ${_stringList(a[13])},')
    ..writeln('  numberFormats: ${_stringList(a[14], nullable: false)},');
  if (a[15] != null) sb.writeln('  currencyCode: ${dartString(a[15]! as String)},');
  if (a[16] != null) sb.writeln('  currencySymbol: ${dartString(a[16]! as String)},');
  if (a[17] != null) sb.writeln('  currencyName: ${dartString(a[17]! as String)},');
  final cur = a[18];
  if (cur is Map<String, Object?> && cur.isNotEmpty) sb.writeln('  currencies: ${_currencies(cur)},');
  sb
    ..writeln('  directionality: ${dartString(dir! as String)},')
    ..writeln('  pluralCase: _plural,')
    ..writeln(');');

  final extra = src.extra;
  if (extra != null) {
    sb
      ..writeln()
      ..writeln('/// Extra locale data (day periods) for `${src.id}`.')
      ..writeln('const ExtraLocaleData locale${p}Extra = ExtraLocaleData(');
    if (extra.isNotEmpty && extra[0] != null) sb.writeln('  dayPeriodFormats: ${_widths(extra[0])},');
    if (extra.length > 1 && extra[1] != null) sb.writeln('  dayPeriodStandalone: ${_widths(extra[1])},');
    if (extra.length > 2 && extra[2] != null) sb.writeln('  dayPeriodsRules: ${_rules(extra[2])},');
    sb.writeln(');');
  }

  if (src.aliases.isNotEmpty) {
    sb
      ..writeln()
      ..writeln('/// Other locale ids Angular registers this data under (closure-locale.ts).')
      ..writeln('const List<String> locale${p}Aliases = ${_stringList(src.aliases, nullable: false)};');
  }
  return sb.toString();
}

String _widths(Object? v) {
  if (v is! List<Object?>) throw FormatException('Expected width array, got $v');
  return '[${v.map((w) => w == null ? 'null' : _stringList(w, nullable: false)).join(', ')}]';
}

String _stringList(Object? v, {bool nullable = true}) {
  if (v is! List<Object?>) throw FormatException('Expected string array, got $v');
  return '[${v.map((s) {
    if (s == null) {
      if (!nullable) throw FormatException('Unexpected undefined in $v');
      return 'null';
    }
    return dartString(s as String);
  }).join(', ')}]';
}

String _intList(Object? v) => '[${(v! as List<Object?>).join(', ')}]';

String _rules(Object? v) => '[${(v! as List<Object?>).map((r) {
      if (r is String) return '[${dartString(r)}]';
      return _stringList(r, nullable: false);
    }).join(', ')}]';

String _currencies(Map<String, Object?> m) {
  final entries = m.entries.map((e) {
    final l = (e.value as List<Object?>?) ?? const [];
    final args = <String>[];
    for (var i = 0; i < l.length && i < 3; i++) {
      final x = l[i];
      args.add(x == null ? 'null' : (x is num ? '$x' : dartString(x as String)));
    }
    while (args.isNotEmpty && args.last == 'null') {
      args.removeLast();
    }
    return '${dartString(e.key)}: CurrencyData(${args.join(', ')})';
  });
  return '{${entries.join(', ')}}';
}

/// A Dart single-quoted string literal. Invisible/format characters (bidi
/// marks, NBSP, ...) are escaped so the generated files stay readable.
String dartString(String s) {
  final sb = StringBuffer("'");
  for (final r in s.runes) {
    if (r == 0x27) {
      sb.write(r"\'");
    } else if (r == 0x5C) {
      sb.write(r'\\');
    } else if (r == 0x24) {
      sb.write(r'\$');
    } else if (r == 0x0A) {
      sb.write(r'\n');
    } else if (r < 0x20 ||
        (r >= 0x7F && r <= 0xA0) ||
        r == 0xAD ||
        (r >= 0x2000 && r <= 0x200F) ||
        (r >= 0x2028 && r <= 0x202F) ||
        (r >= 0x205F && r <= 0x206F) ||
        r == 0x3000 ||
        r == 0xFEFF) {
      sb.write('\\u{${r.toRadixString(16).toUpperCase()}}');
    } else {
      sb.writeCharCode(r);
    }
  }
  sb.write("'");
  return sb.toString();
}

// ---------------------------------------------------------------------------
// Plural function translation (JS subset -> Dart with JS semantics)
// ---------------------------------------------------------------------------

class TranslatedPlural {
  TranslatedPlural(this.code, this.usesJsHelpers);
  final String code;
  final bool usesJsHelpers;
}

enum _T { num, bool, str, regex }

class _E {
  _E(this.code, this.type, [this.refs = const {}]);
  final String code;
  final _T type;

  /// Identifiers referenced by this expression.
  final Set<String> refs;
}

class _Tok {
  _Tok(this.kind, this.text);
  final String kind; // num, id, str, re, op, eof
  final String text;
  @override
  String toString() => '$kind:$text';
}

class PluralTranslator {
  PluralTranslator(this.fn);
  final JsFunction fn;

  late List<_Tok> _toks;
  int _p = 0;
  bool _helpers = false;
  final List<String> _regexes = [];

  static const List<String> _plurals = ['zero', 'one', 'two', 'few', 'many', 'other'];

  TranslatedPlural translate() {
    final statements = _splitStatements(fn.body);
    final decls = <String, _E>{};
    final declOrder = <String>[];
    final body = <String>[];
    final bodyRefs = <String>{};
    for (final st in statements) {
      final s = st.trim();
      if (s.isEmpty) continue;
      final decl = RegExp(r'^(?:const|let|var)\s+([\s\S]*)$').firstMatch(s);
      if (decl != null) {
        for (final part in _splitTopLevel(decl[1]!, ',')) {
          final eq = part.indexOf('=');
          final name = part.substring(0, eq).trim();
          final e = _expr(part.substring(eq + 1));
          decls[name] = e;
          declOrder.add(name);
        }
        continue;
      }
      final ifM = RegExp(r'^if\s*\(([\s\S]*)\)\s*\{?\s*return\s+(\d+)\s*;?\s*\}?$').firstMatch(s);
      if (ifM != null) {
        final cond = _expr(ifM[1]!);
        bodyRefs.addAll(cond.refs);
        body.add('  if (${_strip(cond.code)}) return Plural.${_plurals[int.parse(ifM[2]!)]};');
        continue;
      }
      final ret = RegExp(r'^return\s+(\d+)\s*;?$').firstMatch(s);
      if (ret != null) {
        body.add('  return Plural.${_plurals[int.parse(ret[1]!)]};');
        continue;
      }
      throw FormatException('Unsupported plural statement: $s');
    }
    // Emit only declarations reachable from the body (JS evaluates all of
    // them eagerly, but they are side-effect free).
    final needed = <String>{};
    void need(String n) {
      if (!decls.containsKey(n) || !needed.add(n)) return;
      decls[n]!.refs.forEach(need);
    }

    bodyRefs.forEach(need);
    final sb = StringBuffer();
    for (var i = 0; i < _regexes.length; i++) {
      sb.writeln('final RegExp _re$i = RegExp(${_rawString(_regexes[i])});');
    }
    if (_regexes.isNotEmpty) sb.writeln();
    sb.writeln('Plural _plural(num ${fn.param}) {');
    final usesStr = needed.any((n) => decls[n]!.code.contains('valStr')) || body.any((b) => b.contains('valStr'));
    if (usesStr) sb.writeln('  final valStr = jsNumberToString(${fn.param});');
    for (final n in declOrder) {
      if (needed.contains(n)) sb.writeln('  final $n = ${_strip(decls[n]!.code)};');
    }
    body.forEach(sb.writeln);
    sb.writeln('}');
    return TranslatedPlural(sb.toString(), _helpers || usesStr);
  }

  static String _strip(String code) =>
      (code.startsWith('(') && _balancedOuter(code)) ? code.substring(1, code.length - 1) : code;

  static bool _balancedOuter(String code) {
    var depth = 0;
    for (var i = 0; i < code.length; i++) {
      if (code[i] == '(') depth++;
      if (code[i] == ')') depth--;
      if (depth == 0 && i < code.length - 1) return false;
    }
    return true;
  }

  static String _rawString(String s) => s.contains("'") ? 'r"$s"' : "r'$s'";

  List<String> _splitStatements(String body) {
    // Statements end with ';' at depth 0 or are `if (...) return n;`.
    final out = <String>[];
    var depth = 0;
    var start = 0;
    var i = 0;
    while (i < body.length) {
      final c = body[i];
      if (c == '/' && _regexAllowed(body, i)) {
        i = _skipRegex(body, i);
        continue;
      }
      if (c == "'" || c == '"') {
        i = body.indexOf(c, i + 1) + 1;
        continue;
      }
      if (c == '(' || c == '{') depth++;
      if (c == ')' || c == '}') depth--;
      if (c == ';' && depth == 0) {
        out.add(body.substring(start, i + 1));
        start = i + 1;
      }
      i++;
    }
    out.add(body.substring(start));
    return out;
  }

  static bool _regexAllowed(String s, int i) {
    final prev = s.substring(0, i).trimRight();
    return prev.isEmpty || '(,=:[!&|?{};'.contains(prev[prev.length - 1]);
  }

  static List<String> _splitTopLevel(String s, String sep) {
    final out = <String>[];
    var depth = 0;
    var start = 0;
    var i = 0;
    while (i < s.length) {
      final c = s[i];
      if (c == '/' && _regexAllowed(s, i)) {
        i = _skipRegex(s, i);
        continue;
      }
      if (c == "'" || c == '"') {
        i = s.indexOf(c, i + 1) + 1;
        continue;
      }
      if (c == '(' || c == '[' || c == '{') depth++;
      if (c == ')' || c == ']' || c == '}') depth--;
      if (depth == 0 && s.startsWith(sep, i)) {
        out.add(s.substring(start, i));
        start = i + sep.length;
      }
      i++;
    }
    final last = s.substring(start).replaceAll(';', '');
    out.add(last);
    return out;
  }

  // --- tokenizer ---
  List<_Tok> _tokenize(String s) {
    final toks = <_Tok>[];
    var i = 0;
    while (i < s.length) {
      final c = s[i];
      if (' \t\r\n'.contains(c)) {
        i++;
        continue;
      }
      if (c == '/' && (toks.isEmpty || const {'(', ',', '=', '!', '&&', '||', '==='}.contains(toks.last.text))) {
        final end = _skipRegex(s, i);
        toks.add(_Tok('re', s.substring(i, end)));
        i = end;
        continue;
      }
      if (c == "'" || c == '"') {
        final end = s.indexOf(c, i + 1);
        toks.add(_Tok('str', s.substring(i + 1, end)));
        i = end + 1;
        continue;
      }
      final num = RegExp(r'\d+(\.\d+)?').matchAsPrefix(s, i);
      if (num != null) {
        toks.add(_Tok('num', num[0]!));
        i = num.end;
        continue;
      }
      final id = RegExp(r'[A-Za-z_$][\w$]*').matchAsPrefix(s, i);
      if (id != null) {
        toks.add(_Tok('id', id[0]!));
        i = id.end;
        continue;
      }
      var matched = false;
      for (final op in const ['===', '!==', '==', '!=', '<=', '>=', '&&', '||', '(', ')', '.', ',', '!', '<', '>', '+', '-', '*', '/', '%']) {
        if (s.startsWith(op, i)) {
          toks.add(_Tok('op', op));
          i += op.length;
          matched = true;
          break;
        }
      }
      if (!matched) throw FormatException('Unexpected "$c" in plural expression: $s');
    }
    toks.add(_Tok('eof', ''));
    return toks;
  }

  _E _expr(String s) {
    _toks = _tokenize(s);
    _p = 0;
    final e = _or();
    if (_peek.kind != 'eof') throw FormatException('Trailing tokens in plural expression: $s');
    return e;
  }

  _Tok get _peek => _toks[_p];
  bool _isOp(String op) => _peek.kind == 'op' && _peek.text == op;
  _Tok _next() => _toks[_p++];
  void _expect(String op) {
    if (!_isOp(op)) throw FormatException('Expected "$op" but got $_peek');
    _p++;
  }

  Set<String> _union(_E a, _E b) => {...a.refs, ...b.refs};

  _E _or() {
    var l = _and();
    while (_isOp('||')) {
      _next();
      final r = _and();
      if (l.type == _T.bool && r.type == _T.bool) {
        l = _E('(${l.code} || ${r.code})', _T.bool, _union(l, r));
      } else {
        _helpers = true;
        l = _E('jsOrNum(${l.code}, ${r.code})', _T.num, _union(l, r));
      }
    }
    return l;
  }

  _E _and() {
    var l = _eq();
    while (_isOp('&&')) {
      _next();
      final r = _eq();
      l = _E('(${l.code} && ${r.code})', _T.bool, _union(l, r));
    }
    return l;
  }

  _E _eq() {
    var l = _rel();
    while (_isOp('===') || _isOp('!==') || _isOp('==') || _isOp('!=')) {
      final op = _next().text.startsWith('!') ? '!=' : '==';
      final r = _rel();
      l = _E('(${l.code} $op ${r.code})', _T.bool, _union(l, r));
    }
    return l;
  }

  _E _rel() {
    var l = _add();
    while (_isOp('<') || _isOp('<=') || _isOp('>') || _isOp('>=')) {
      final op = _next().text;
      final r = _add();
      l = _E('(${l.code} $op ${r.code})', _T.bool, _union(l, r));
    }
    return l;
  }

  _E _add() {
    var l = _mul();
    while (_isOp('+') || _isOp('-')) {
      final op = _next().text;
      final r = _mul();
      l = _E('(${l.code} $op ${r.code})', l.type == _T.str || r.type == _T.str ? _T.str : _T.num, _union(l, r));
    }
    return l;
  }

  _E _mul() {
    var l = _unary();
    while (_isOp('*') || _isOp('/') || _isOp('%')) {
      final op = _next().text;
      final r = _unary();
      final code = op == '%' ? '${l.code}.remainder(${r.code})' : '(${l.code} $op ${r.code})';
      l = _E(code, _T.num, _union(l, r));
    }
    return l;
  }

  _E _unary() {
    if (_isOp('!')) {
      _next();
      final e = _unary();
      return _E('!${_wrap(e.code)}', _T.bool, e.refs);
    }
    if (_isOp('-')) {
      _next();
      final e = _unary();
      return _E('(-${e.code})', _T.num, e.refs);
    }
    return _postfix(_primary());
  }

  String _wrap(String code) => code.startsWith('(') && _balancedOuter(code) ? code : '($code)';

  _E _primary() {
    final t = _next();
    switch (t.kind) {
      case 'num':
        return _E(t.text, _T.num);
      case 'str':
        return _E(dartString(t.text), _T.str);
      case 're':
        final last = t.text.lastIndexOf('/');
        final flags = t.text.substring(last + 1);
        final source = t.text.substring(1, last);
        var index = _regexes.indexOf(source);
        if (index < 0) {
          _regexes.add(source);
          index = _regexes.length - 1;
        }
        return _E('_re$index', _T.regex, {if (flags.contains('g')) '#global'});
      case 'op':
        if (t.text == '(') {
          final e = _or();
          _expect(')');
          return _E(_wrap(e.code), e.type, e.refs);
        }
      case 'id':
        if (t.text == 'Math') {
          _expect('.');
          final fnName = _next().text;
          final args = _args();
          _helpers = true;
          final refs = {for (final a in args) ...a.refs};
          switch (fnName) {
            case 'floor':
              return _E('jsFloor(${args[0].code})', _T.num, refs);
            case 'ceil':
              return _E('jsCeil(${args[0].code})', _T.num, refs);
            case 'round':
              return _E('jsRound(${args[0].code})', _T.num, refs);
            case 'abs':
              return _E('${args[0].code}.abs()', _T.num, refs);
          }
          throw FormatException('Unsupported Math.$fnName');
        }
        if (t.text == 'parseInt' || t.text == 'parseFloat' || t.text == 'Number') {
          final args = _args();
          _helpers = true;
          final refs = {for (final a in args) ...a.refs};
          if (t.text == 'parseInt') {
            return _E('jsParseInt(${args.map((a) => a.code).join(', ')})', _T.num, refs);
          }
          if (t.text == 'parseFloat') return _E('jsParseFloat(${args[0].code})', _T.num, refs);
          return _E('jsToNumber(${args[0].code})', _T.num, refs);
        }
        return _E(t.text, _T.num, {t.text});
    }
    throw FormatException('Unexpected token $t in plural function');
  }

  List<_E> _args() {
    _expect('(');
    final args = <_E>[];
    if (!_isOp(')')) {
      args.add(_or());
      while (_isOp(',')) {
        _next();
        args.add(_or());
      }
    }
    _expect(')');
    return args;
  }

  _E _postfix(_E target) {
    var e = target;
    while (_isOp('.')) {
      _next();
      final name = _next().text;
      if (name == 'length') {
        e = _E('${e.code}.length', _T.num, e.refs);
        continue;
      }
      final args = _args();
      final refs = {...e.refs, for (final a in args) ...a.refs}..remove('#global');
      switch (name) {
        case 'toString':
          if (e.code == fn.param) {
            e = _E('valStr', _T.str, refs);
          } else {
            _helpers = true;
            e = _E('jsNumberToString(${e.code})', _T.str, refs);
          }
        case 'replace':
          final re = args[0];
          final global = re.refs.contains('#global');
          final repl = args[1];
          final replText = repl.code.substring(1, repl.code.length - 1);
          if (replText.contains(r'\$')) {
            // `$n` group references.
            final parts = <String>[];
            final groupRe = RegExp(r'\\\$(\d)');
            var last = 0;
            for (final m in groupRe.allMatches(replText)) {
              if (m.start > last) parts.add("'${replText.substring(last, m.start)}'");
              parts.add("(m[${m[1]}] ?? '')");
              last = m.end;
            }
            if (last < replText.length) parts.add("'${replText.substring(last)}'");
            final body = parts.isEmpty ? "''" : parts.join(' + ');
            e = _E('${e.code}.${global ? 'replaceAllMapped' : 'replaceFirstMapped'}(${re.code}, (m) => $body)',
                _T.str, refs);
          } else {
            e = _E('${e.code}.${global ? 'replaceAll' : 'replaceFirst'}(${re.code}, ${repl.code})', _T.str, refs);
          }
        default:
          throw FormatException('Unsupported method .$name in plural function');
      }
    }
    return e;
  }
}

// ---------------------------------------------------------------------------
// currencies.ts -> currencies.dart
// ---------------------------------------------------------------------------

String generateCurrencies(String src) {
  final idx = src.indexOf('CURRENCIES_EN');
  final eq = src.indexOf('= {', idx);
  final map = LiteralParser(src, eq + 2, 'currencies.ts').parseValue()! as Map<String, Object?>;
  final sb = StringBuffer()
    ..writeln('// THIS CODE IS GENERATED by tool/gen_locales.dart --currencies - DO NOT MODIFY.')
    ..writeln('// Source: angular/packages/common/src/i18n/currencies.ts')
    ..writeln("import 'locale_data.dart';")
    ..writeln()
    ..writeln('/// Currency symbols and digits of the `en` locale (`CURRENCIES_EN`).')
    ..writeln('const Map<String, CurrencyData> currenciesEn = {');
  for (final e in map.entries) {
    final l = (e.value as List<Object?>?) ?? const [];
    final args = <String>[];
    for (var i = 0; i < l.length && i < 3; i++) {
      final x = l[i];
      args.add(x == null ? 'null' : (x is num ? '$x' : dartString(x as String)));
    }
    while (args.isNotEmpty && args.last == 'null') {
      args.removeLast();
    }
    sb.writeln('  ${dartString(e.key)}: CurrencyData(${args.join(', ')}),');
  }
  sb.writeln('};');
  return sb.toString();
}
