// Compiler benchmark: `ngx build` on synthetic apps of 100, 1k and 5k
// components (see synthetic_app.dart).
//
//   dart run benchmark/compiler/build_bench.dart [--sizes 100,1000,5000]
//       [--runs 3] [--edits 5] [--jit] [--keep] [--json]
//
// Measures, per app size:
// * cold build: `ngx build` in a new process with no generated files
//   (AOT-compiled `ngx`, as installed with `dart pub global activate`;
//   --jit runs `dart run bin/ngx.dart` instead), wall time, the build time
//   reported by ngx itself and the peak RSS of the process;
// * no-op build: `ngx build` again with all outputs up to date (a new
//   process: it finds what changed through the build cache), and the same
//   with `--no-cache` (re-scans and re-compiles everything, skipping the
//   writes);
// * incremental rebuilds: what `ngx watch` does after an edit, in a
//   long-lived builder (incremental_worker.dart): a template edit of a leaf
//   component, a Dart-only edit of a component class, and an edit of the
//   shared pipes library that every component imports.
import 'dart:convert';
import 'dart:io';

import 'measure.dart';
import 'synthetic_app.dart';

Future<void> main(List<String> args) async {
  String? option(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final sizes = (option('--sizes') ?? '100,1000,5000').split(',').map(int.parse).toList();
  final runs = int.parse(option('--runs') ?? '3');
  final edits = int.parse(option('--edits') ?? '5');
  final jit = args.contains('--jit');
  final keep = args.contains('--keep');
  final json = args.contains('--json');
  void log(String line) {
    if (!json) stdout.writeln(line);
  }

  final root = Directory.fromUri(Platform.script.resolve('../../'));
  final work = Directory.systemTemp.createTempSync('ngx_build_bench_');
  final dart = Platform.resolvedExecutable;
  try {
    // AOT-compile the CLI and the incremental worker once.
    final ngxExe = '${work.path}/ngx${Platform.isWindows ? '.exe' : ''}';
    final workerExe = '${work.path}/incremental_worker${Platform.isWindows ? '.exe' : ''}';
    log('Compiling ngx and the incremental worker (dart compile exe)...');
    for (final (entry, out) in [('bin/ngx.dart', ngxExe), ('benchmark/compiler/incremental_worker.dart', workerExe)]) {
      if (jit && out == ngxExe) continue;
      final r = await Process.run(dart, ['compile', 'exe', '-o', out, entry], workingDirectory: root.path);
      if (r.exitCode != 0) throw StateError('dart compile exe $entry failed:\n${r.stdout}\n${r.stderr}');
    }
    final (String, List<String>) ngx = jit ? (dart, ['run', '${root.path}/bin/ngx.dart']) : (ngxExe, const <String>[]);

    final reports = <Map<String, Object?>>[];
    log('ngx_next compiler benchmark (Dart ${Platform.version.split(' ').first}, '
        '${Platform.operatingSystem}, ${Platform.numberOfProcessors} cores, ${jit ? 'JIT' : 'AOT'} ngx)');
    for (final size in sizes) {
      final app = Directory('${work.path}/app_$size')..createSync();
      final sources = writeDartApp(app, size, root);
      final bytes = sources.fold<int>(0, (sum, f) => sum + f.lengthSync());
      log('\n$size components: ${sources.length} files, ${(bytes / 1024).toStringAsFixed(0)} KB of source');

      final cold = <Measurement>[];
      final coldReported = <int>[];
      for (var r = 0; r < runs; r++) {
        await Process.run(ngx.$1, [...ngx.$2, 'clean', '--root', app.path]);
        final m = await measure(ngx.$1, [...ngx.$2, 'build', '--root', app.path]);
        _checkBuildOutput(m.stdout, size);
        cold.add(m);
        coldReported.add(_reportedMillis(m.stdout));
      }
      final noop = await measure(ngx.$1, [...ngx.$2, 'build', '--root', app.path]);
      _checkBuildOutput(noop.stdout, size, written: 0);
      final noopNoCache = await measure(ngx.$1, [...ngx.$2, 'build', '--no-cache', '--root', app.path]);
      _checkBuildOutput(noopNoCache.stdout, size, written: 0);

      final worker = await Process.run(workerExe, [app.path, '$size', '$edits']);
      if (worker.exitCode != 0) throw StateError('incremental worker failed:\n${worker.stdout}\n${worker.stderr}');
      final inc = jsonDecode(worker.stdout as String) as Map<String, Object?>;
      List<num> micros(String key) => (inc[key]! as List<Object?>).cast<num>();
      String ms(num micros) => '${(micros / 1000).toStringAsFixed(1)} ms';

      final coldWall = median([for (final m in cold) m.wall.inMicroseconds]);
      final coldRss = cold.map((m) => m.peakRssBytes ?? 0).reduce((a, b) => a > b ? a : b);
      log('  cold build         ${ms(coldWall).padLeft(10)} wall, ${'${median(coldReported).toStringAsFixed(0)} ms'.padLeft(8)} '
          'reported by ngx, peak RSS ${mb(coldRss)} (median of $runs)');
      log('  no-op build        ${ms(noop.wall.inMicroseconds).padLeft(10)} wall, '
          '${'${_reportedMillis(noop.stdout)} ms'.padLeft(8)} reported by ngx, peak RSS ${mb(noop.peakRssBytes)}');
      log('  no-op --no-cache   ${ms(noopNoCache.wall.inMicroseconds).padLeft(10)} wall, '
          '${'${_reportedMillis(noopNoCache.stdout)} ms'.padLeft(8)} reported by ngx, '
          'peak RSS ${mb(noopNoCache.peakRssBytes)}');
      log('  incremental (watch): template edit ${ms(median(micros('templateEditMicros')))}, '
          'class edit ${ms(median(micros('classEditMicros')))}, '
          'shared library edit ${ms(median(micros('sharedEditMicros')))}, '
          'shared library API edit ${ms(median(micros('sharedApiEditMicros')))} '
          '(median of $edits; peak RSS ${mb((inc['peakRssBytes']! as num).toInt())})');
      reports.add({
        'components': size,
        'sourceFiles': sources.length,
        'sourceBytes': bytes,
        'coldWallMicros': [for (final m in cold) m.wall.inMicroseconds],
        'coldReportedMillis': coldReported,
        'coldPeakRssBytes': [for (final m in cold) m.peakRssBytes],
        'noopWallMicros': noop.wall.inMicroseconds,
        'noopPeakRssBytes': noop.peakRssBytes,
        'noopNoCacheWallMicros': noopNoCache.wall.inMicroseconds,
        'noopNoCachePeakRssBytes': noopNoCache.peakRssBytes,
        'incremental': inc,
      });
      if (!keep) app.deleteSync(recursive: true);
    }
    if (json) stdout.writeln(jsonEncode({'jit': jit, 'results': reports}));
    if (keep) stdout.writeln('Apps kept in ${work.path}');
  } finally {
    if (!keep) work.deleteSync(recursive: true);
  }
}

/// The build time ngx prints (`... in N ms (peak RSS ...)`).
int _reportedMillis(String output) {
  final m = RegExp(r' in (\d+) ms').firstMatch(output);
  if (m == null) throw StateError('Unexpected ngx output: $output');
  return int.parse(m.group(1)!);
}

void _checkBuildOutput(String output, int size, {int? written}) {
  final m = RegExp(r'(\d+) libraries compiled, (\d+) written, .* (\d+) errors').firstMatch(output);
  if (m == null) throw StateError('Unexpected ngx output: $output');
  // The components, the root component, the pipes and the directive.
  final expected = size + 3;
  if (int.parse(m.group(1)!) != expected) {
    throw StateError('Expected $expected compiled libraries: $output');
  }
  if (int.parse(m.group(3)!) != 0) throw StateError('Build errors: $output');
  if (written != null && int.parse(m.group(2)!) != written) throw StateError('Expected $written written: $output');
}
