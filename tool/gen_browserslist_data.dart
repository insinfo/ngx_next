// Generates lib/src/third_party/browserslist/data.dart from the npm packages
// caniuse-lite (1.0.30001831 or later, for its packed format) and
// baseline-browser-mapping:
//
//   dart run tool/gen_browserslist_data.dart <caniuse-lite dir> <baseline-browser-mapping dir>
import 'dart:convert';
import 'dart:io';

/// The value of `module.exports=` of a data file of caniuse-lite.
Object? _module(File file) {
  var js = file.readAsStringSync().trim();
  js = js.substring('module.exports='.length);
  if (js.endsWith(';')) js = js.substring(0, js.length - 1);
  if (js.endsWith(',')) js = js.substring(0, js.length - 1);
  // JSON, except for unquoted keys, trailing commas, `.5` and `!0`.
  final out = StringBuffer();
  final token = RegExp(r'"(?:[^"\\]|\\.)*"|([A-Za-z_$][\w$]*)(?=:)|,(?=[\]}])|(?<![\d.])\.(?=\d)');
  out.write(js.replaceAllMapped(token, (m) {
    final text = m[0]!;
    if (text.startsWith('"')) return text;
    if (text == ',') return '';
    if (text == '.') return '0.';
    return '"$text"';
  }));
  return jsonDecode(out.toString());
}

String _version(String dir) => (jsonDecode(File('$dir/package.json').readAsStringSync()) as Map)['version'] as String;

String _number(num value) => value == 0 ? '' : '$value';

void main(List<String> args) {
  final [caniuse, baseline] = args;
  final names = (_module(File('$caniuse/data/browsers.js'))! as Map).cast<String, String>();
  final agents = (_module(File('$caniuse/data/agents.js'))! as Map).cast<String, Map<String, Object?>>();

  // Per browser: name|versions|how many are not released|usage|days between releases.
  final browsers = StringBuffer();
  final versionsOf = <String, List<String>>{};
  agents.forEach((key, agent) {
    final cells = <String?>[];
    for (final item in agent['C']! as List) {
      item is int ? cells.addAll(List.filled(item, null)) : cells.addAll((item as String).split(' '));
    }
    final versions = [for (final c in cells) if (c != null) c];
    final unreleased = cells.sublist(cells.length - 3).whereType<String>().length;
    versionsOf[key] = versions;
    final usage = agent['A']!;
    final dates = agent['F']!;
    if (usage is! List || dates is! List) throw StateError('unexpected data of ${names[key]}');
    browsers.writeln([
      names[key],
      versions.join(' '),
      unreleased,
      [for (final u in usage) _number(u as num)].join(' '),
      [for (final d in dates) d ?? '-'].join(' '),
    ].join('|'));
  });

  // Support of ES modules (see caniuse-lite's dist/unpacker/feature.js).
  final codes = (_module(File('$caniuse/data/featureSupport.js'))! as List).cast<int>();
  final packed = (_module(File('$caniuse/data/features/es6-module.js'))! as Map)['A']! as String;
  final modules = StringBuffer();
  var at = 0;
  int token() {
    var code = packed.codeUnitAt(at);
    if (code > 92) code--;
    if (code > 34) code--;
    return code - 32;
  }

  for (final key in names.keys) {
    final versions = versionsOf[key]!;
    final supported = <String>[];
    for (var from = 0; from < versions.length;) {
      var index = token();
      at++;
      if (index >= 35) {
        index = 35 + (index - 35) * 93 + token();
        at++;
      }
      var length = 0;
      while (at < packed.length && token() >= 38) {
        length = length * 55 + token() - 38 + 1;
        at++;
      }
      final to = length == 0 ? versions.length : from + length;
      // `y` (full support) or `a` (partial).
      final prefix = codes[index] & 1 != 0 ? '' : '~';
      if (codes[index] & (1 | 4) != 0) supported.addAll(versions.sublist(from, to).map((v) => '$prefix$v'));
      from = to;
    }
    modules.writeln('${names[key]}|${supported.join(' ')}');
  }

  // Baseline: per browser, the dates when its first compatible version changed.
  final source = File('$baseline/dist/index.js').readAsStringSync();
  final start = source.indexOf('"pre_baseline');
  final timeline = jsonDecode(source.substring(start, source.indexOf('"', start + 1) + 1)) as String;
  const baselineNames = {
    'c': 'chrome', 'ca': 'and_chr', 'e': 'edge', 'f': 'firefox', 'fa': 'and_ff', 's': 'safari', //
    'si': 'ios_saf', 'o': 'opera', 'oa': 'op_mob', 'sa': 'samsung', 'wva': 'android', 'y': null, //
    'u': 'and_uc', 'q': 'and_qq', 'k': 'kaios', 'fb': null, 'ia': null,
  };
  final changes = <String, List<String>>{};
  String? date;
  for (final line in const LineSplitter().convert(timeline)) {
    if (RegExp(r'^\d{8}$').hasMatch(line)) {
      date = '${line.substring(0, 4)}-${line.substring(4, 6)}-${line.substring(6)}';
      continue;
    }
    final fields = line.split(',');
    if (fields.length < 2) {
      // `pre_baseline`, or the releases after the timeline.
      date = null;
      continue;
    }
    if (date == null) continue;
    if (!baselineNames.containsKey(fields[0])) throw StateError('unknown browser ${fields[0]}');
    final name = baselineNames[fields[0]];
    if (name == null) continue;
    final list = changes[name] ??= [];
    if (list.isEmpty || list.last.split(' ').last != fields[1]) list.add('$date ${fields[1]}');
  }

  File('lib/src/third_party/browserslist/data.dart').writeAsStringSync('''
// Generated by tool/gen_browserslist_data.dart from caniuse-lite ${_version(caniuse)}
// (data of https://caniuse.com by Alexis Deveria, CC BY 4.0) and
// baseline-browser-mapping ${_version(baseline)} (Apache 2.0). See README.md.

/// Per browser: its name, its versions, how many of the last ones are not
/// released, their global usage, and the days since the previous release.
const String browsersData = \'\'\'
$browsers\'\'\';

/// Per browser, its versions with ES modules (caniuse's `es6-module`), with a
/// `~` when the support is partial.
const String es6ModuleData = \'\'\'
$modules\'\'\';

/// Per browser, the dates when the first version with the Baseline features of
/// the moment changed, and that version.
const String baselineData = \'\'\'
${[for (final e in changes.entries) '${e.key}|${e.value.join('|')}'].join('\n')}
\'\'\';
''');
}
