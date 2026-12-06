// Compiler benchmark against classic AngularDart: the synthetic apps of
// benchmark/compiler/synthetic_app.dart (same tree, files, members, pipes
// and directive) compiled by
//
// * ngdart 8.0.0-dev.4 (ngcompiler 3.0.0-dev.3) and
// * ngx_dart 9.0.0-dev.2 (ngx_compiler 9.0.0-dev.2),
//
// both through build_runner, next to ngx_next's own `ngx build`
// (benchmark/compiler/build_bench.dart, run in the same session).
//
//   dart run benchmark/angulardart/compiler_bench.dart [--sizes 100,1000,5000]
//       [--frameworks ngx_next,ngdart,ngx_dart] [--runs 3] [--edits 5]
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
//   generated files, which build_runner keeps in its cache). Reported: the
//   wall time, which includes compiling the build script (a one-time cost
//   per checkout and dependency change), the build script compile time and
//   build_runner's own "Succeeded after" time (the build alone);
// * no-op build: the same command with everything up to date;
// * incremental: a `build_runner watch` session, with the edits of
//   benchmark/compiler/incremental_worker.dart (template edit of a leaf,
//   class edit, comment edit and API edit of the shared pipes library).
//   Reported: build_runner's "Succeeded after" time of each rebuild (the
//   equivalent of the in-process build time ngx's worker reports) and the
//   wall time from the file write to the end of the rebuild, which adds the
//   file watcher's latency;
// * peak RSS of the whole process tree (see process_tree.dart).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../compiler/measure.dart' show median, mb;
import '../compiler/synthetic_app.dart';
import 'process_tree.dart';

Future<void> main(List<String> args) async {
  String? option(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final sizes = (option('--sizes') ?? '100,1000,5000').split(',').map(int.parse).toList();
  final frameworks = (option('--frameworks') ?? 'ngx_next,ngdart,ngx_dart').split(',');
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
              'no-op ${_ms((report['noopWallMicros']! as num) / 1000)}; '
              'watch: template ${inMs('templateEditMicros')}, class ${inMs('classEditMicros')}, '
              'shared ${inMs('sharedEditMicros')}, shared API ${inMs('sharedApiEditMicros')}, '
              'peak RSS ${mb((inc['peakRssBytes']! as num).toInt())}');
        } else {
          final flavor = switch (framework) {
            'ngdart' => AngularDartFlavor.ngdart,
            'ngx_dart' => AngularDartFlavor.ngxDart,
            _ => throw ArgumentError('Unknown framework $framework (ngx_next, ngdart or ngx_dart)'),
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

  final watch = await _watch(dart, app, size, edits);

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

/// One build of a watch session; [millis] is null when it failed.
typedef _WatchBuild = ({double? millis, int outputs, Duration end});

/// A `build_runner watch` session: the initial build, then [edits] edits of
/// each kind (the edits of benchmark/compiler/incremental_worker.dart).
Future<_WatchResult> _watch(String dart, Directory app, int size, int edits) async {
  final process = await Process.start(dart, ['run', 'build_runner', 'watch', '--delete-conflicting-outputs'],
      workingDirectory: app.path);
  final sampler = TreeRssSampler(process.pid)..start();
  final results = StreamController<_WatchBuild>();
  final clock = Stopwatch()..start();
  final transcript = StringBuffer();
  process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
    transcript.writeln(line);
    final m = RegExp(r'Succeeded after (.+) with (\d+) outputs').firstMatch(line);
    if (m != null) {
      results.add((millis: _parseDuration(m.group(1)!), outputs: int.parse(m.group(2)!), end: clock.elapsed));
    } else if (line.contains('Failed after')) {
      results.add((millis: null, outputs: 0, end: clock.elapsed));
    }
  });
  process.stderr.transform(utf8.decoder).listen(transcript.write);
  final next = StreamIterator(results.stream);
  Future<_WatchBuild> nextBuild() async {
    if (!await next.moveNext().timeout(const Duration(minutes: 60))) {
      throw StateError('build_runner watch exited:\n$transcript');
    }
    return next.current;
  }

  try {
    final initial = await nextBuild();
    if (initial.millis == null) throw StateError('The initial watch build failed:\n$transcript');
    final failures = {for (final k in _editKinds) k: 0};
    final succeeded = {for (final k in _editKinds) k: <double>[]};
    final wall = {for (final k in _editKinds) k: <double>[]};
    final outputs = {for (final k in _editKinds) k: <int>[]};
    Future<void> run(String kind, File file, String from, String Function(int k) to) async {
      Future<_WatchBuild> edit(String Function(String source) change) async {
        // Let the file watcher settle before the next edit.
        await Future<void>.delayed(const Duration(seconds: 1));
        // Written atomically (a new file renamed over the source, as editors
        // save): with an in-place write the watcher can see the truncated
        // file and build_runner then fails to resolve the component.
        final temp = File('${app.parent.path}/.${app.uri.pathSegments.lastWhere((s) => s.isNotEmpty)}.edit')
          ..writeAsStringSync(change(file.readAsStringSync()));
        final start = clock.elapsed;
        temp.renameSync(file.path);
        final build = await nextBuild();
        return (millis: build.millis, outputs: build.outputs, end: build.end - start);
      }

      // Until [edits] rebuilds succeeded (failed ones are not measured).
      for (var k = 0; succeeded[kind]!.length < edits; k++) {
        if (k >= edits * 3) throw StateError('Too many failed $kind rebuilds:\n$transcript');
        final build = await edit((source) {
          final i = source.indexOf(from);
          if (i < 0) throw StateError('"$from" not found in ${file.path}');
          return source.replaceRange(i, i + from.length, to(k));
        });
        final millis = build.millis;
        if (millis == null) {
          // build_runner's shared analysis driver sometimes fails to resolve
          // a constant after a change in watch mode ("Invalid constant
          // value"; the same edit succeeds in a new `build_runner build`).
          // Record the failure, then repair the build with an unmeasured
          // whitespace edit before going on.
          failures[kind] = failures[kind]! + 1;
          var repaired = false;
          for (var attempt = 0; attempt < 3 && !repaired; attempt++) {
            repaired = (await edit((source) => '$source\n')).millis != null;
          }
          if (!repaired) throw StateError('build_runner watch did not recover from a failed build:\n$transcript');
          continue;
        }
        succeeded[kind]!.add(millis);
        wall[kind]!.add(build.end.inMicroseconds / 1000);
        outputs[kind]!.add(build.outputs);
      }
    }

    await run('template', File(_componentPath(app, size - 1)), '<footer>', (k) => '<footer><i>edit $k</i>');
    await run('class', File(_componentPath(app, size ~/ 2)), '  void toggle()',
        (k) => '  int edit$k() => $k;\n\n  void toggle()');
    final pipes = File('${app.path}/lib/shared/pipes.dart');
    await run('shared', pipes, "@Pipe('shout')", (k) => "// edit $k\n@Pipe('shout')");
    await run('shared API', pipes, "@Pipe('shout')", (k) => "const int sharedVersion$k = $k;\n\n@Pipe('shout')");
    await _stop(process, sampler);
    return _WatchResult(
        initial.millis!, succeeded, wall, outputs, failures, sampler.peakBytes == 0 ? null : sampler.peakBytes);
  } finally {
    await _stop(process, sampler);
  }
}

Future<void> _stop(Process process, TreeRssSampler sampler) async {
  process.kill();
  await process.exitCode;
  await sampler.stop();
}

String _componentPath(Directory app, int i) => dartComponentPath(app, i);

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
