// Stylesheet minification (the esbuild 0.28.2 CSS port, see
// lib/src/third_party/esbuild_css/) against esbuild itself:
//
// * per stylesheet: output size (raw and gzip) and minification time, warm
//   (median of --runs after --warmup runs), with and without a source map,
//   and whether the output is byte-identical to esbuild's;
// * the synthetic app of benchmark/compiler (--synthetic N components with
//   `.scss` styleUrls): a cold in-process build without a configuration,
//   with `production` (minified) and with `development` (source maps), and
//   the size of the component styles in the generated code.
//
// esbuild is run when --esbuild <dir> (an installed `esbuild` npm package)
// is given, with --node <node executable> (default: `node`): `buildSync`
// with bundle, minify, target esnext and external `*` (as the CLI bundles a
// stylesheet), timed the same way in one Node process.
//
//   dart run benchmark/styles/minify_bench.dart <file.css>... [--runs 20] [--warmup 5]
//       [--synthetic 1000] [--esbuild <dir>] [--node <path>]
//
// For AOT numbers: `dart compile exe benchmark/styles/minify_bench.dart -o
// <dir>/minify_bench`, then run it from the ngx_next checkout.
import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/cli/project_config.dart';
import 'package:ngx_next/src/compiler/styles/style_options.dart';
import 'package:ngx_next/src/compiler/styles/stylesheet_compiler.dart';
import 'package:ngx_next/src/third_party/esbuild_css/minify.dart';

import '../compiler/synthetic_app.dart';

void main(List<String> args) {
  String? option(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final runs = int.parse(option('--runs') ?? '20');
  final warmup = int.parse(option('--warmup') ?? '5');
  final synthetic = int.parse(option('--synthetic') ?? '0');
  final esbuildDir = option('--esbuild');
  final node = option('--node') ?? 'node';
  final files = <String>[];
  for (var i = 0; i < args.length; i++) {
    if (args[i].startsWith('--')) {
      i++;
      continue;
    }
    files.add(args[i]);
  }
  final aot = Platform.executable.endsWith('minify_bench') || Platform.executable.endsWith('minify_bench.exe');
  // An AOT executable is run from the ngx_next checkout.
  final root = aot ? Directory.current : Directory.fromUri(Platform.script.resolve('../../'));
  final work = Directory.systemTemp.createTempSync('ngx_minify_bench_');
  try {
    stdout.writeln('Stylesheet minification benchmark (Dart ${Platform.version.split(' ').first}, '
        '${aot ? 'AOT' : 'JIT'}; median of $runs runs after $warmup)');
    final groups = {for (final f in files) f.substring(f.lastIndexOf('/') + 1): [f]};
    if (synthetic > 0) groups['synthetic app ($synthetic stylesheets)'] = _syntheticStyles(synthetic, root, work);
    if (groups.isNotEmpty) _stylesheets(groups, runs, warmup, esbuildDir, node, work);
    if (synthetic > 0) _syntheticApp(synthetic, root, work);
  } finally {
    work.deleteSync(recursive: true);
  }
}

double _medianMs(List<int> micros) => (micros.toList()..sort())[micros.length ~/ 2] / 1000;

String _kb(int bytes) => '${(bytes / 1024).toStringAsFixed(1)} KB';

String _ms(double ms) => ms < 10 ? '${ms.toStringAsFixed(2)} ms' : '${ms.toStringAsFixed(1)} ms';

int _gzip(String s) => GZipCodec(level: 6).encode(utf8.encode(s)).length;

/// Measures each group of stylesheets (a file, or the synthetic app's
/// component stylesheets): sizes are summed, a run minifies every
/// stylesheet of the group (one by one, as builds do).
void _stylesheets(Map<String, List<String>> groups, int runs, int warmup, String? esbuildDir, String node, Directory work) {
  Map<String, Object?>? esbuild;
  if (esbuildDir != null) {
    final script = File('${work.path}/esbuild_bench.cjs')..writeAsStringSync(_esbuildScript);
    final input = File('${work.path}/groups.json')..writeAsStringSync(jsonEncode(groups));
    final result = Process.runSync(node, [script.path, File(esbuildDir).absolute.path, '$runs', '$warmup', input.path]);
    if (result.exitCode != 0) throw StateError('esbuild benchmark failed: ${result.stderr}');
    esbuild = jsonDecode(result.stdout as String) as Map<String, Object?>;
    stdout.writeln('esbuild ${esbuild['version']}, Node ${esbuild['node']}');
  }
  stdout
    ..writeln()
    ..writeln('| Stylesheet | Input | Minified | gzip | ngx | ngx + map | esbuild | esbuild + map | Identical |')
    ..writeln('|---|---:|---:|---:|---:|---:|---:|---:|---|');
  groups.forEach((name, files) {
    final sources = [for (final f in files) File(f).readAsStringSync()];
    double time(CssMinifyOptions options) {
      for (var i = 0; i < warmup; i++) {
        for (final source in sources) {
          minifyCss(source, options);
        }
      }
      final micros = <int>[];
      for (var i = 0; i < runs; i++) {
        final sw = Stopwatch()..start();
        for (final source in sources) {
          minifyCss(source, options);
        }
        micros.add(sw.elapsedMicroseconds);
      }
      return _medianMs(micros);
    }

    final outputs = [for (final source in sources) minifyCss(source).css];
    final plain = time(const CssMinifyOptions());
    final mapped = time(const CssMinifyOptions(sourceMap: true));
    final theirs = (esbuild?['groups'] as Map<String, Object?>?)?[name] as Map<String, Object?>?;
    final input = sources.fold(0, (n, s) => n + utf8.encode(s).length);
    final minified = outputs.fold(0, (n, s) => n + utf8.encode(s).length);
    final gzip = outputs.fold(0, (n, s) => n + _gzip(s));
    final identical = theirs == null
        ? '—'
        : jsonEncode(theirs['css']) == jsonEncode(outputs)
            ? 'yes'
            : 'NO';
    stdout.writeln('| $name | ${_kb(input)} | ${_kb(minified)} | ${_kb(gzip)} | ${_ms(plain)} | ${_ms(mapped)} | '
        '${theirs == null ? '—' : _ms((theirs['ms']! as num).toDouble())} | '
        '${theirs == null ? '—' : _ms((theirs['mapMs']! as num).toDouble())} | $identical |');
  });
}

/// The synthetic app's component stylesheets compiled by Sass (as CSS
/// files).
List<String> _syntheticStyles(int size, Directory root, Directory work) {
  final app = Directory('${work.path}/app_$size')..createSync();
  writeDartApp(app, size, root, styles: StyleFlavor.scss);
  final compiler = StylesheetCompiler(workspaceRoot: app.path, options: StyleOptions(sassPath: ''));
  final out = Directory('${work.path}/synthetic_css')..createSync();
  return [
    for (final f in app.listSync(recursive: true))
      if (f is File && f.path.endsWith('.scss') && !f.path.contains('/_'))
        (File('${out.path}/${f.uri.pathSegments.last}.css')
              ..writeAsStringSync(compiler.compileFile(f.path, f.readAsStringSync()).css!))
            .path,
  ];
}

void _syntheticApp(int size, Directory root, Directory work) {
  final app = Directory('${work.path}/app_$size');
  // Warm up the VM on a small app.
  final warm = Directory('${work.path}/warm')..createSync();
  writeDartApp(warm, 30, root, styles: StyleFlavor.scss);
  for (final c in [null, 'production', 'development']) {
    Builder(BuildOptions(
            root: warm,
            printDiagnostics: false,
            useCache: false,
            styles: loadStyleOptions(warm.path, configurations: c == null ? const [] : [c])))
        .build();
  }
  stdout
    ..writeln()
    ..writeln('Synthetic app, $size components with `.scss` styleUrls (full build without build cache, in process, median of 3):')
    ..writeln()
    ..writeln('| Configuration | Build | Component styles in generated code |')
    ..writeln('|---|---:|---:|');
  final styleLiteral = RegExp(r"^  styles: \[(.*)\],$", multiLine: true);
  const configurations = [null, 'production', 'development'];
  final times = {for (final c in configurations) c: <int>[]};
  final sizes = <String?, int>{};
  // Interleaved rounds (each build writes every generated file).
  for (var round = 0; round < 3; round++) {
    for (final c in configurations) {
      final stats = Builder(BuildOptions(
              root: app,
              printDiagnostics: false,
              useCache: false,
              styles: loadStyleOptions(app.path, configurations: c == null ? const [] : [c])))
          .build();
      if (stats.errors > 0) throw StateError('${stats.diagnostics.take(5)}');
      times[c]!.add(stats.elapsed.inMicroseconds);
      var bytes = 0;
      for (final f in app.listSync(recursive: true)) {
        if (f is File && f.path.endsWith('.ngx.dart')) {
          for (final m in styleLiteral.allMatches(f.readAsStringSync())) {
            bytes += m[1]!.length;
          }
        }
      }
      sizes[c] = bytes;
    }
  }
  for (final c in configurations) {
    stdout.writeln('| ${c ?? '(none)'} | ${_ms(_medianMs(times[c]!))} | ${_kb(sizes[c]!)} |');
  }
}

const String _esbuildScript = r'''
const [dir, runs, warmup, groupsFile] = process.argv.slice(2);
const esbuild = require(dir);
const fs = require('fs');
const groups = JSON.parse(fs.readFileSync(groupsFile, 'utf8'));
const out = {version: esbuild.version, node: process.version, groups: {}};
function build(contents, sourcemap) {
  return esbuild.buildSync({stdin: {contents, loader: 'css', sourcefile: 'in.css'}, bundle: true, minify: true,
    sourcemap: sourcemap ? 'external' : false, write: false, target: 'esnext', external: ['*'], logLevel: 'silent',
    outfile: 'out.css'});
}
function time(sources, sourcemap) {
  for (let i = 0; i < +warmup; i++) for (const s of sources) build(s, sourcemap);
  const ms = [];
  for (let i = 0; i < +runs; i++) {
    const t = process.hrtime.bigint();
    for (const s of sources) build(s, sourcemap);
    ms.push(Number(process.hrtime.bigint() - t) / 1e6);
  }
  ms.sort((a, b) => a - b);
  return ms[Math.floor(ms.length / 2)];
}
for (const [name, files] of Object.entries(groups)) {
  const sources = files.map((f) => fs.readFileSync(f, 'utf8'));
  const css = sources.map((s) => build(s, false).outputFiles[0].text);
  out.groups[name] = {css, ms: time(sources, false), mapMs: time(sources, true)};
}
process.stdout.write(JSON.stringify(out));
''';
