// Compiler benchmark against Angular and classic AngularDart: the
// synthetic apps of benchmark/compiler/synthetic_app.dart (same tree,
// files, members, pipes and directive) compiled by
//
// * Angular 22's `ngc` (TypeScript flavor, as benchmark/compiler/
//   ngc_bench.dart; needs node and npm on the PATH, installs in the work
//   directory);
// * ngdart 8.0.0-dev.4 (ngcompiler 3.0.0-dev.3) and
// * ngx_dart 9.0.0-dev.2 (ngx_compiler 9.0.0-dev.2), both through
//   build_runner,
//
// next to ngx_next's own `ngx build` (benchmark/compiler/build_bench.dart,
// run in the same session).
//
//   dart run benchmark/angulardart/compiler_bench.dart [--sizes 100,1000,5000]
//       [--frameworks ngx_next,angular,ngdart,ngx_dart] [--runs 3] [--edits 5]
//       [--work-dir <dir>] [--json] [--json-out <file>]
//
// The AngularDart apps are packages with their own pubspec, written to the
// work directory (a new temporary directory unless --work-dir is given) and
// resolved with `dart pub get --offline`, falling back to `dart pub get`.
// Only the framework's template and stylesheet builders run (no
// build_web_compilers, so no DDC or dart2js).
//
// Measured per framework and app size, back to back so every framework sees
// the same machine load:
// * cold build: `dart run build_runner build --delete-conflicting-outputs`
//   after deleting `.dart_tool/build` (build script, asset graph and the
//   generated files, which build_runner keeps in its cache), or `ngc -p
//   tsconfig.json` without its output and `.tsbuildinfo`. For build_runner
//   the wall time includes compiling the build script (a one-time cost per
//   checkout and dependency change); the script compile time and
//   build_runner's own "Succeeded after" time (the build alone) are
//   reported too;
// * no-op build: the same command with everything up to date;
// * incremental: a `build_runner watch` / `ngc --watch` session, with the
//   edits of benchmark/compiler/incremental_worker.dart (template edit of a
//   leaf, class edit, comment edit and API edit of the shared pipes
//   library). Reported: the rebuild time the tool prints ("Succeeded
//   after", or ngc's "Total time" with --diagnostics; the equivalent of the
//   in-process build time ngx's worker reports) and the wall time from the
//   file write to the end of the rebuild, which adds the file watcher's
//   latency and debounce. When ngc --watch dies (at 5,000 components it
//   exceeds Node's default heap; NODE_OPTIONS reaches it from this
//   process's environment), the compilations it finished are reported;
// * peak RSS of the whole process tree (see process_tree.dart).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../compiler/measure.dart' show median, mb;
import '../compiler/synthetic_app.dart';
import 'angular_ts.dart';
import 'process_tree.dart';

Future<void> main(List<String> args) async {
  String? option(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final sizes = (option('--sizes') ?? '100,1000,5000').split(',').map(int.parse).toList();
  final frameworks = (option('--frameworks') ?? 'ngx_next,angular,ngdart,ngx_dart').split(',');
  final runs = int.parse(option('--runs') ?? '3');
  final edits = int.parse(option('--edits') ?? '5');
  final json = args.contains('--json');
  void log(String line) {
    if (!json) stdout.writeln(line);
  }

  final root = Directory.fromUri(Platform.script.resolve('../../'));
  final workOption = option('--work-dir');
  final work = workOption != null
      ? (Directory(workOption)..createSync(recursive: true))
      : Directory.systemTemp.createTempSync('ngx_angulardart_bench_');
  final dart = Platform.resolvedExecutable;
  log('AngularDart compiler comparison (Dart ${Platform.version.split(' ').first}, '
      '${Platform.operatingSystem}, ${Platform.numberOfProcessors} cores), work dir ${work.path}');

  final reports = <Map<String, Object?>>[];
  try {
    for (final size in sizes) {
      log('\n$size components (${await _uptime()})');
      for (final framework in frameworks) {
        final Map<String, Object?> report;
        if (framework == 'ngx_next') {
          report = await _ngxNext(dart, root, size, runs, edits);
          final inc = report['incremental']! as Map<String, Object?>;
          String inMs(String key) => _ms(median((inc[key]! as List<Object?>).cast<num>()) / 1000);
          log('  ngx_next  cold ${_ms(median((report['coldWallMicros']! as List<Object?>).cast<num>()) / 1000)} '
              'wall / ${_ms(median((report['coldReportedMillis']! as List<Object?>).cast<num>()))} reported, '
              'peak RSS ${mb(_max(report['coldPeakRssBytes']))}; '
              'no-op ${_ms((report['noopWallMicros']! as num) / 1000)} '
              '(--no-cache ${_ms(((report['noopNoCacheWallMicros'] as num?) ?? 0) / 1000)}); '
              'watch: template ${inMs('templateEditMicros')}, class ${inMs('classEditMicros')}, '
              'shared ${inMs('sharedEditMicros')}, shared API ${inMs('sharedApiEditMicros')}, '
              'peak RSS ${mb((inc['peakRssBytes']! as num).toInt())}');
        } else if (framework == 'angular') {
          report = await _angular(work, size, runs, edits, log);
        } else {
          final flavor = switch (framework) {
            'ngdart' => AngularDartFlavor.ngdart,
            'ngx_dart' => AngularDartFlavor.ngxDart,
            _ => throw ArgumentError('Unknown framework $framework (ngx_next, angular, ngdart or ngx_dart)'),
          };
          report = await _angularDart(dart, work, flavor, size, runs, edits, log);
        }
        reports.add({'framework': framework, 'components': size, ...report});
      }
    }
    final report = jsonEncode({'dart': Platform.version, 'results': reports});
    if (json) stdout.writeln(report);
    final jsonOut = option('--json-out');
    if (jsonOut != null) File(jsonOut).writeAsStringSync(report);
  } finally {
    if (workOption == null) work.deleteSync(recursive: true);
  }
}

/// Runs benchmark/compiler/build_bench.dart for one size and returns its
/// JSON report.
Future<Map<String, Object?>> _ngxNext(String dart, Directory root, int size, int runs, int edits) async {
  final r = await Process.run(
      dart,
      [
        'run',
        'benchmark/compiler/build_bench.dart',
        '--sizes',
        '$size',
        '--runs',
        '$runs',
        '--edits',
        '$edits',
        '--json'
      ],
      workingDirectory: root.path);
  if (r.exitCode != 0) throw StateError('build_bench.dart failed:\n${r.stdout}\n${r.stderr}');
  final lines = LineSplitter.split(r.stdout as String).where((l) => l.startsWith('{')).toList();
  final results = (jsonDecode(lines.last) as Map<String, Object?>)['results']! as List<Object?>;
  return results.single! as Map<String, Object?>;
}

Future<Map<String, Object?>> _angularDart(String dart, Directory work, AngularDartFlavor flavor, int size, int runs,
    int edits, void Function(String) log) async {
  final app = Directory('${work.path}/${flavor.package}_$size');
  if (app.existsSync()) app.deleteSync(recursive: true);
  final sources = writeAngularDartApp(app, size, flavor);
  await pubGet(dart, app);
  // `dart run build_runner` compiles build_runner itself once per package
  // (cached in .dart_tool/pub/bin); keep that out of the measurements.
  final warm = await Process.run(dart, ['run', 'build_runner', 'help'], workingDirectory: app.path);
  if (warm.exitCode != 0) throw StateError('build_runner failed to start:\n${warm.stdout}\n${warm.stderr}');

  final buildCache = Directory('${app.path}/.dart_tool/build');
  final buildArgs = ['run', 'build_runner', 'build', '--delete-conflicting-outputs'];
  final cold = <_Build>[];
  for (var r = 0; r < runs; r++) {
    if (buildCache.existsSync()) buildCache.deleteSync(recursive: true);
    cold.add(_Build(await runMeasured(dart, buildArgs, workingDirectory: app.path), size));
  }
  final noop = _Build(await runMeasured(dart, buildArgs, workingDirectory: app.path), size);
  if (noop.outputs != 0) log('  warning: the no-op build wrote ${noop.outputs} outputs');

  final pipes = File('${app.path}/lib/shared/pipes.dart');
  final watch = await _watch(
      dart,
      ['run', 'build_runner', 'watch', '--delete-conflicting-outputs'],
      app,
      [
        (
          kind: 'template',
          file: File(dartComponentPath(app, size - 1)),
          from: '<footer>',
          to: (k) => '<footer><i>edit $k</i>'
        ),
        (
          kind: 'class',
          file: File(dartComponentPath(app, size ~/ 2)),
          from: '  void toggle()',
          to: (k) => '  int edit$k() => $k;\n\n  void toggle()'
        ),
        (kind: 'shared', file: pipes, from: "@Pipe('shout')", to: (k) => "// edit $k\n@Pipe('shout')"),
        (
          kind: 'shared API',
          file: pipes,
          from: "@Pipe('shout')",
          to: (k) => "const int sharedVersion$k = $k;\n\n@Pipe('shout')"
        ),
      ],
      edits,
      _buildRunnerLine);

  final name = flavor.package.padRight(8);
  log('  $name  cold ${_ms(median([for (final b in cold) b.wallMillis]))} wall / '
      '${_ms(median([for (final b in cold) b.succeededMillis]))} build_runner '
      '(build script compile ${_ms(median([for (final b in cold) b.scriptCompileMillis ?? 0]))}), '
      'peak RSS ${mb(_max([for (final b in cold) b.peakRss]))}; '
      'no-op ${_ms(noop.wallMillis)} wall / ${_ms(noop.succeededMillis)} build_runner; '
      'watch: ${[
    for (final kind in _editKinds)
      '$kind ${_ms(median(watch.succeeded[kind]!))} (${_ms(median(watch.wall[kind]!))} wall'
          '${watch.failures[kind]! > 0 ? ', ${watch.failures[kind]} failed' : ''})'
  ].join(', ')}, peak RSS ${mb(watch.peakRss)}');
  return {
    'sourceFiles': sources.where((f) => f.path.endsWith('.dart')).length,
    'sourceBytes': sources.fold<int>(0, (sum, f) => sum + f.lengthSync()),
    'cold': [for (final b in cold) b.toJson()],
    'noop': noop.toJson(),
    'watch': watch.toJson(),
  };
}

/// Angular (TypeScript): the same app (synthetic_app.dart's Angular
/// flavor, as benchmark/compiler/ngc_bench.dart) compiled by `ngc`, cold and
/// no-op in new processes, and incrementally by `ngc --watch`.
Future<Map<String, Object?>> _angular(Directory work, int size, int runs, int edits, void Function(String) log) async {
  final node = await nodeVersion();
  if (node == null) {
    log('  angular   skipped (node and npm must be on the PATH)');
    return {'skipped': true};
  }
  // One npm install shared by every app (apps live in subdirectories, so
  // Node's module resolution finds the packages in the work directory).
  await npmInstall(work, angularPackageJson('angular-compiler-bench'));
  final ngc = ngcEntryPoint(work);
  final app = Directory('${work.path}/angular_$size');
  if (app.existsSync()) app.deleteSync(recursive: true);
  writeAngularApp(app, size, angularVersion: angularMajor);
  final outDir = Directory('${app.path}/out-tsc');
  final ngcArgs = [ngc, '-p', '${app.path}/tsconfig.json'];
  final cold = <TreeMeasurement>[];
  for (var r = 0; r < runs; r++) {
    if (outDir.existsSync()) outDir.deleteSync(recursive: true);
    cold.add(await runMeasured('node', ngcArgs, workingDirectory: app.path));
  }
  final noop = await runMeasured('node', ngcArgs, workingDirectory: app.path);

  // `--diagnostics` makes ngc print "Total time: <t>" after each compilation
  // (two significant digits).
  double? total;
  _WatchBuild? parse(String line, Duration now) {
    final t = RegExp(r'Total time: ([\d.]+)(ms|s)\b').firstMatch(line);
    if (t != null) {
      total = double.parse(t.group(1)!) * (t.group(2) == 's' ? 1000 : 1);
      return null;
    }
    if (line.contains('Compilation complete. Watching for file changes.') ||
        line.contains('Compilation failed. Watching for file changes.')) {
      final millis = total;
      total = null;
      return (failed: line.contains('failed'), millis: millis, outputs: 0, end: now);
    }
    return null;
  }

  final pipes = File('${app.path}/src/app/shared/pipes.ts');
  final _WatchResult watch;
  try {
    watch = await _watch(
        'node',
        [...ngcArgs, '--watch', '--diagnostics'],
        app,
        [
          (
            kind: 'template',
            file: File(tsComponentPath(app, size - 1)),
            from: '<footer>',
            to: (k) => '<footer><i>edit $k</i>'
          ),
          (
            kind: 'class',
            file: File(tsComponentPath(app, size ~/ 2)),
            from: '  toggle() {',
            to: (k) => '  edit$k() { return $k; }\n\n  toggle() {'
          ),
          (
            kind: 'shared',
            file: pipes,
            from: "@Pipe({name: 'shout'})",
            to: (k) => "// edit $k\n@Pipe({name: 'shout'})"
          ),
          (
            kind: 'shared API',
            file: pipes,
            from: "@Pipe({name: 'shout'})",
            to: (k) => "export const sharedVersion$k = $k;\n\n@Pipe({name: 'shout'})"
          ),
        ],
        edits,
        parse);
  } on StateError catch (e) {
    // At 5,000 components ngc --watch can exceed Node's default heap limit
    // (raise it with NODE_OPTIONS=--max-old-space-size=...).
    final message = '$e';
    final fatal = RegExp(r'FATAL ERROR: .*').firstMatch(message)?.group(0) ?? message.split('\n').first;
    // The compilations ngc finished before it failed (the initial build
    // first, then the edits in order: template, class, shared, shared API).
    final totals = [
      for (final m in RegExp(r'Total time: ([\d.]+)(ms|s)\b').allMatches(message))
        double.parse(m.group(1)!) * (m.group(2) == 's' ? 1000 : 1),
    ];
    log('  angular   cold ${_ms(median([for (final m in cold) m.wall.inMicroseconds / 1000]))} wall, '
        'peak RSS ${mb(_max([for (final m in cold) m.peakRssBytes]))}; '
        'no-op ${_ms(noop.wall.inMicroseconds / 1000)} wall; ngc --watch failed after '
        '${totals.length} compilations (${totals.map(_ms).join(', ')}): $fatal');
    return {
      ..._angularVersions(node, work),
      ..._angularCold(cold, noop),
      'watchError': fatal,
      'watchCompilationMillis': totals,
    };
  }

  String reported(String kind) => watch.succeeded[kind]!.isEmpty ? 'n/a' : _ms(median(watch.succeeded[kind]!));
  log('  angular   cold ${_ms(median([for (final m in cold) m.wall.inMicroseconds / 1000]))} wall, '
      'peak RSS ${mb(_max([for (final m in cold) m.peakRssBytes]))}; '
      'no-op ${_ms(noop.wall.inMicroseconds / 1000)} wall; '
      'ngc --watch: ${[
    for (final kind in _editKinds)
      '$kind ${reported(kind)} (${_ms(median(watch.wall[kind]!))} wall'
          '${watch.failures[kind]! > 0 ? ', ${watch.failures[kind]} failed' : ''})'
  ].join(', ')}, peak RSS ${mb(watch.peakRss)}');
  return {..._angularVersions(node, work), ..._angularCold(cold, noop), 'watch': watch.toJson()};
}

Map<String, Object?> _angularVersions(String node, Directory work) => {
      'node': node,
      if (Platform.environment['NODE_OPTIONS'] case final options?) 'nodeOptions': options,
      'angular': installedVersion(work, '@angular/compiler-cli'),
      'typescript': installedVersion(work, 'typescript'),
    };

Map<String, Object?> _angularCold(List<TreeMeasurement> cold, TreeMeasurement noop) => {
      'cold': [
        for (final m in cold) {'wallMillis': m.wall.inMicroseconds / 1000, 'peakRssBytes': m.peakRssBytes},
      ],
      'noop': {'wallMillis': noop.wall.inMicroseconds / 1000, 'peakRssBytes': noop.peakRssBytes},
    };

/// `dart pub get --offline`, then `dart pub get` if the cache lacks a
/// package.
Future<void> pubGet(String dart, Directory app) async {
  var r = await Process.run(dart, ['pub', 'get', '--offline'], workingDirectory: app.path);
  if (r.exitCode != 0) r = await Process.run(dart, ['pub', 'get'], workingDirectory: app.path);
  if (r.exitCode != 0) throw StateError('dart pub get failed in ${app.path}:\n${r.stdout}\n${r.stderr}');
}

/// One `build_runner build`.
class _Build {
  _Build(TreeMeasurement m, int size)
      : wallMillis = m.wall.inMicroseconds / 1000,
        peakRss = m.peakRssBytes,
        succeededMillis = _succeeded(m.stdout).$1,
        outputs = _succeeded(m.stdout).$2,
        scriptCompileMillis = _took(m.stdout, 'Precompiling build script'),
        assetGraphMillis = _took(m.stdout, 'Building new asset graph') {
    // The components, the root component, the pipes and the directive (plus
    // their placeholders) are generated on a cold build.
    final expected = size + 3;
    if (scriptCompileMillis != null && outputs < expected) {
      throw StateError('Expected at least $expected outputs:\n${m.stdout}');
    }
  }

  final double wallMillis;
  final int? peakRss;
  final double succeededMillis;
  final int outputs;
  final double? scriptCompileMillis;
  final double? assetGraphMillis;

  Map<String, Object?> toJson() => {
        'wallMillis': wallMillis,
        'succeededMillis': succeededMillis,
        'outputs': outputs,
        'scriptCompileMillis': scriptCompileMillis,
        'assetGraphMillis': assetGraphMillis,
        'peakRssBytes': peakRss,
      };
}

const _editKinds = ['template', 'class', 'shared', 'shared API'];

class _WatchResult {
  _WatchResult(this.initialMillis, this.succeeded, this.wall, this.outputs, this.failures, this.peakRss);
  final double initialMillis;
  final Map<String, List<double>> succeeded;
  final Map<String, List<double>> wall;
  final Map<String, List<int>> outputs;

  /// Rebuilds that failed (and were repaired, unmeasured, before the next
  /// edit), per kind of edit.
  final Map<String, int> failures;
  final int? peakRss;

  Map<String, Object?> toJson() => {
        'initialMillis': initialMillis,
        'succeededMillis': succeeded,
        'wallMillis': wall,
        'outputs': outputs,
        'failures': failures,
        'peakRssBytes': peakRss,
      };
}

/// One build of a watch session: [millis] is the build time the tool
/// reports (null if it reports none), [end] the time of its last line.
typedef _WatchBuild = ({bool failed, double? millis, int outputs, Duration end});

/// One kind of edit of a watch session: [from] in [file] is replaced with
/// `to(k)` for the k-th edit.
typedef _EditSpec = ({String kind, File file, String from, String Function(int k) to});

/// A watch session of [executable] [args] in [dir]: the initial build, then
/// [edits] edits of each [specs] kind (the edits of
/// benchmark/compiler/incremental_worker.dart). [parse] turns an output
/// line (stdout or stderr) into the end of a build, or null.
Future<_WatchResult> _watch(String executable, List<String> args, Directory dir, List<_EditSpec> specs, int edits,
    _WatchBuild? Function(String line, Duration now) parse) async {
  final process = await Process.start(executable, args, workingDirectory: dir.path);
  final sampler = TreeRssSampler(process.pid)..start();
  final results = StreamController<_WatchBuild>();
  final clock = Stopwatch()..start();
  final transcript = StringBuffer();
  void onLine(String line) {
    transcript.writeln(line);
    final build = parse(line, clock.elapsed);
    if (build != null && !results.isClosed) results.add(build);
  }

  process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(onLine);
  process.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen(onLine);
  // Fails the session instead of waiting when the watch process dies.
  unawaited(process.exitCode.then((code) {
    transcript.writeln('[exit code $code]');
    results.close();
  }));
  final next = StreamIterator(results.stream);
  Future<_WatchBuild> nextBuild() async {
    if (!await next.moveNext().timeout(const Duration(minutes: 60))) {
      throw StateError('The watch process exited:\n$transcript');
    }
    return next.current;
  }

  try {
    final initial = await nextBuild();
    if (initial.failed) throw StateError('The initial watch build failed:\n$transcript');
    final failures = {for (final s in specs) s.kind: 0};
    final succeeded = {for (final s in specs) s.kind: <double>[]};
    final wall = {for (final s in specs) s.kind: <double>[]};
    final outputs = {for (final s in specs) s.kind: <int>[]};
    for (final spec in specs) {
      final file = spec.file;
      Future<_WatchBuild> edit(String Function(String source) change) async {
        // Let the file watcher settle before the next edit.
        await Future<void>.delayed(const Duration(seconds: 1));
        // Written atomically (a new file renamed over the source, as editors
        // save): with in-place writes the watcher can see the file between
        // truncation and write.
        final temp = File('${dir.parent.path}/.${dir.uri.pathSegments.lastWhere((s) => s.isNotEmpty)}.edit')
          ..writeAsStringSync(change(file.readAsStringSync()));
        final start = clock.elapsed;
        temp.renameSync(file.path);
        final build = await nextBuild();
        return (failed: build.failed, millis: build.millis, outputs: build.outputs, end: build.end - start);
      }

      // Until [edits] rebuilds succeeded (failed ones are not measured).
      for (var k = 0; wall[spec.kind]!.length < edits; k++) {
        if (k >= edits * 3) throw StateError('Too many failed ${spec.kind} rebuilds:\n$transcript');
        final build = await edit((source) {
          final i = source.indexOf(spec.from);
          if (i < 0) throw StateError('"${spec.from}" not found in ${file.path}');
          return source.replaceRange(i, i + spec.from.length, spec.to(k));
        });
        if (build.failed) {
          // build_runner's shared analysis driver sometimes fails to resolve
          // a constant after a change in watch mode ("Invalid constant
          // value"; the same edit succeeds in a new `build_runner build`).
          // Record the failure, then repair the build with an unmeasured
          // whitespace edit before going on.
          failures[spec.kind] = failures[spec.kind]! + 1;
          var repaired = false;
          for (var attempt = 0; attempt < 3 && !repaired; attempt++) {
            repaired = !(await edit((source) => '$source\n')).failed;
          }
          if (!repaired) throw StateError('The watch process did not recover from a failed build:\n$transcript');
          continue;
        }
        if (build.millis != null) succeeded[spec.kind]!.add(build.millis!);
        wall[spec.kind]!.add(build.end.inMicroseconds / 1000);
        outputs[spec.kind]!.add(build.outputs);
      }
    }
    await _stop(process, sampler);
    return _WatchResult(
        initial.millis ?? 0, succeeded, wall, outputs, failures, sampler.peakBytes == 0 ? null : sampler.peakBytes);
  } finally {
    await _stop(process, sampler);
  }
}

Future<void> _stop(Process process, TreeRssSampler sampler) async {
  process.kill();
  await process.exitCode;
  await sampler.stop();
}

/// Parses `build_runner watch` output.
_WatchBuild? _buildRunnerLine(String line, Duration now) {
  final m = RegExp(r'Succeeded after (.+) with (\d+) outputs').firstMatch(line);
  if (m != null) return (failed: false, millis: _parseDuration(m.group(1)!), outputs: int.parse(m.group(2)!), end: now);
  if (line.contains('Failed after')) return (failed: true, millis: null, outputs: 0, end: now);
  return null;
}

/// build_runner's "Succeeded after <duration> with <n> outputs".
(double, int) _succeeded(String output) {
  final m = RegExp(r'Succeeded after (.+) with (\d+) outputs').firstMatch(output);
  if (m == null) throw StateError('build_runner did not succeed:\n$output');
  return (_parseDuration(m.group(1)!), int.parse(m.group(2)!));
}

/// The duration of a "<task> completed, took <duration>" line, if any.
double? _took(String output, String task) {
  final m = RegExp('${RegExp.escape(task)}.* completed, took (.+)').firstMatch(output);
  return m == null ? null : _parseDuration(m.group(1)!.trim());
}

/// Parses build_runner's `humanReadable` durations (`26ms`, `2.7s`,
/// `1m 3s`, `1h 2m`) into milliseconds.
double _parseDuration(String text) {
  final t = text.trim();
  var m = RegExp(r'^(\d+)ms$').firstMatch(t);
  if (m != null) return double.parse(m.group(1)!);
  m = RegExp(r'^([\d.]+)s$').firstMatch(t);
  if (m != null) return double.parse(m.group(1)!) * 1000;
  m = RegExp(r'^(\d+)m (\d+)s$').firstMatch(t);
  if (m != null) return (int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!)) * 1000.0;
  m = RegExp(r'^(\d+)h (\d+)m$').firstMatch(t);
  if (m != null) return (int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!)) * 60000.0;
  throw FormatException('Unknown build_runner duration', text);
}

String _ms(num millis) =>
    millis >= 1000 ? '${(millis / 1000).toStringAsFixed(2)} s' : '${millis.toStringAsFixed(1)} ms';

int? _max(Object? values) =>
    (values as List<Object?>?)?.whereType<num>().fold<int?>(null, (a, b) => a == null || b > a ? b.toInt() : a);

Future<String> _uptime() async {
  try {
    final r = await Process.run('uptime', const []);
    return (r.stdout as String).trim();
  } on ProcessException {
    return 'uptime n/a';
  }
}
