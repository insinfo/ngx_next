// Angular `ngc` comparison of the compiler benchmark: compiles the same
// synthetic apps (synthetic_app.dart, TypeScript flavor) with Angular's
// compiler-cli. Needs Node.js and npm; without them it prints why and exits
// successfully.
//
//   dart run benchmark/compiler/ngc_bench.dart [--sizes 100,1000,5000]
//       [--runs 3] [--edits 5] [--angular-version 22] [--work-dir <dir>]
//       [--keep] [--json]
//
// The npm packages are installed once into the work directory (reused
// across runs with --work-dir). Measured per app size:
// * cold build: `ngc -p tsconfig.json` with no output and no .tsbuildinfo;
// * no-op build: `ngc` again with the outputs and .tsbuildinfo present;
// * edit rebuilds: `ngc` after a template edit of a leaf component, a
//   class-only edit, and an edit of the shared pipes file. The tsconfig
//   enables TypeScript's `incremental` mode; Angular keeps its own analysis
//   cache only in-process (the CLI's watch mode), so this is a new process
//   reusing TypeScript's state, not the equivalent of `ngx watch`.
import 'dart:convert';
import 'dart:io';

import 'measure.dart';
import 'synthetic_app.dart';

Future<void> main(List<String> args) async {
  String? option(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final node = await _version('node');
  final npm = await _version(Platform.isWindows ? 'npm.cmd' : 'npm');
  if (node == null || npm == null) {
    stdout.writeln('Skipped: the ngc comparison needs Node.js and npm on the PATH '
        '(${node == null ? 'node' : 'npm'} not found).');
    return;
  }

  final sizes = (option('--sizes') ?? '100,1000,5000').split(',').map(int.parse).toList();
  final runs = int.parse(option('--runs') ?? '3');
  final edits = int.parse(option('--edits') ?? '5');
  final angularVersion = option('--angular-version') ?? '22';
  final keep = args.contains('--keep') || option('--work-dir') != null;
  final json = args.contains('--json');
  void log(String line) {
    if (!json) stdout.writeln(line);
  }

  final workDirOption = option('--work-dir');
  final work = workDirOption != null
      ? (Directory(workDirOption)..createSync(recursive: true))
      : Directory.systemTemp.createTempSync('ngx_ngc_bench_');
  try {
    // One npm install shared by every app (apps live in subdirectories, so
    // Node's module resolution finds the packages in the work directory).
    final appsDir = Directory('${work.path}/apps')..createSync(recursive: true);
    writeAngularApp(Directory('${work.path}/_install'), 0, angularVersion: angularVersion);
    final installedManifest = File('${work.path}/package.json');
    final manifest = File('${work.path}/_install/package.json').readAsStringSync();
    if (!installedManifest.existsSync() || installedManifest.readAsStringSync() != manifest) {
      installedManifest.writeAsStringSync(manifest);
      log('npm install (Angular $angularVersion)...');
      final r = await Process.run(Platform.isWindows ? 'npm.cmd' : 'npm', ['install', '--no-audit', '--no-fund'],
          workingDirectory: work.path);
      if (r.exitCode != 0) throw StateError('npm install failed:\n${r.stdout}\n${r.stderr}');
    }
    final ngcJs = _ngcEntryPoint(work);
    final angular = (jsonDecode(File('${work.path}/node_modules/@angular/compiler-cli/package.json').readAsStringSync())
        as Map<String, Object?>)['version'];
    final typescript = (jsonDecode(File('${work.path}/node_modules/typescript/package.json').readAsStringSync())
        as Map<String, Object?>)['version'];
    log('Angular ngc benchmark (Node $node, @angular/compiler-cli $angular, TypeScript $typescript, '
        '${Platform.operatingSystem}, ${Platform.numberOfProcessors} cores)');

    final reports = <Map<String, Object?>>[];
    for (final size in sizes) {
      final app = Directory('${appsDir.path}/app_$size');
      if (app.existsSync()) app.deleteSync(recursive: true);
      writeAngularApp(app, size, angularVersion: angularVersion);
      final outDir = Directory('${app.path}/out-tsc');
      Future<Measurement> ngc() => measure('node', [ngcJs, '-p', '${app.path}/tsconfig.json'], workingDirectory: app.path);
      log('\n$size components');

      final cold = <Measurement>[];
      for (var r = 0; r < runs; r++) {
        if (outDir.existsSync()) outDir.deleteSync(recursive: true);
        cold.add(await ngc());
      }
      final noop = await ngc();

      Future<List<Measurement>> editRuns(File file, String from, String Function(int k) to) async {
        final result = <Measurement>[];
        for (var k = 0; k < edits; k++) {
          final source = file.readAsStringSync();
          final i = source.indexOf(from);
          if (i < 0) throw StateError('"$from" not found in ${file.path}');
          file.writeAsStringSync(source.replaceRange(i, i + from.length, to(k)));
          result.add(await ngc());
        }
        return result;
      }

      final template = await editRuns(File(tsComponentPath(app, size - 1)), '<footer>', (k) => '<footer><i>edit $k</i>');
      final classEdit = await editRuns(
          File(tsComponentPath(app, size ~/ 2)), '  toggle() {', (k) => '  edit$k() { return $k; }\n\n  toggle() {');
      final shared =
          await editRuns(File('${app.path}/src/app/shared/pipes.ts'), "@Pipe({name: 'shout'})", (k) => "// edit $k\n@Pipe({name: 'shout'})");

      String ms(num micros) => '${(micros / 1000).toStringAsFixed(1)} ms';
      double wall(List<Measurement> ms) => median([for (final m in ms) m.wall.inMicroseconds]);
      int? rss(List<Measurement> ms) => ms.map((m) => m.peakRssBytes ?? 0).reduce((a, b) => a > b ? a : b);
      log('  cold build   ${ms(wall(cold)).padLeft(10)} wall, peak RSS ${mb(rss(cold))} (median of $runs)');
      log('  no-op build  ${ms(noop.wall.inMicroseconds).padLeft(10)} wall, peak RSS ${mb(noop.peakRssBytes)}');
      log('  rebuild after edit: template ${ms(wall(template))}, class ${ms(wall(classEdit))}, '
          'shared file ${ms(wall(shared))} (median of $edits; peak RSS ${mb(rss([...template, ...classEdit, ...shared]))})');
      reports.add({
        'components': size,
        'coldWallMicros': [for (final m in cold) m.wall.inMicroseconds],
        'coldPeakRssBytes': [for (final m in cold) m.peakRssBytes],
        'noopWallMicros': noop.wall.inMicroseconds,
        'templateEditWallMicros': [for (final m in template) m.wall.inMicroseconds],
        'classEditWallMicros': [for (final m in classEdit) m.wall.inMicroseconds],
        'sharedEditWallMicros': [for (final m in shared) m.wall.inMicroseconds],
      });
      if (!keep) app.deleteSync(recursive: true);
    }
    if (json) {
      stdout.writeln(jsonEncode({'node': node, 'angular': angular, 'typescript': typescript, 'results': reports}));
    }
  } finally {
    if (!keep) work.deleteSync(recursive: true);
  }
}

/// `<tool> --version`, or null when the tool is not on the PATH.
Future<String?> _version(String tool) async {
  try {
    final r = await Process.run(tool, ['--version']);
    return r.exitCode == 0 ? (r.stdout as String).trim() : null;
  } on ProcessException {
    return null;
  }
}

/// The JavaScript file of the `ngc` bin of @angular/compiler-cli.
String _ngcEntryPoint(Directory work) {
  final dir = '${work.path}/node_modules/@angular/compiler-cli';
  final pkg = jsonDecode(File('$dir/package.json').readAsStringSync()) as Map<String, Object?>;
  final bin = pkg['bin'];
  final ngc = bin is Map<String, Object?> ? bin['ngc'] : null;
  if (ngc is! String) throw StateError('@angular/compiler-cli has no ngc bin');
  return '$dir/$ngc';
}
