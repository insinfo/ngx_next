// End-to-end compiler pipelines: what it costs to get the synthetic apps of
// the compiler benchmark type-checked, and compiled to JavaScript, with
// ngx_next, Angular 22 and ngdart 8. `ngx build`, `ngc` and ngdart's
// build_runner builder alone do different amounts of work (see
// benchmark/README.md, "What each tool does"); these pipelines end at the
// same place for all three.
//
//   dart run benchmark/angulardart/pipeline_bench.dart [--sizes 100,1000,5000]
//       [--frameworks ngx_next,angular,ngdart] [--steps check,js,dev,ide]
//       [--runs 3] [--js-runs <n>] [--edits 3] [--work-dir <dir>] [--json-out <file>]
//
// Steps (each framework runs those that apply):
// * check: type-checked, cold.
//   - ngx_next: `ngx build`, then `dart analyze` of the whole package with a
//     new analysis cache (cold), then once more with that cache (warm);
//     then `ngx check` (the same, in one command, with the template type
//     errors reported at the template) after `ngx clean` with a new analysis
//     cache (cold) and once more (warm), and `ngx check --checker cfe` (the
//     Dart front end over the generated libraries) after `ngx clean`.
//   - Angular: `ngc -p` (type check including templates, and JS emit),
//     `ngc -p` with `noEmit`, and TypeScript's `tsc -p` with `noEmit` (no
//     template type checking).
//   - ngdart: `build_runner build` with the generated files written to the
//     source tree (build script already compiled), then `dart analyze` with
//     a new analysis cache.
// * js: to JavaScript for production, cold: ngx_next and ngdart are
//   compiled with `dart compile js -O4` after their build (ngx_next with
//   `-Dngx.prod=true`, its production mode: ngdart's dev mode is off
//   without assertions, Angular's production build sets `ngDevMode` to
//   false); Angular with `ng build` (application builder, production
//   configuration, no Angular CLI cache). Sizes count every JavaScript file
//   of the output, the deferred parts (`@defer`) included.
// * dev: development server, cold start and edits: `ngx serve` (DDC
//   through a resident frontend_server; the compiled DDC SDK module, built
//   once per SDK version, is copied in first), `ng serve` (Angular CLI dev
//   server, no CLI cache), and ngdart's `build_runner watch` with
//   build_web_compilers (DDC; what `webdev serve` runs). Measured: the time
//   to the first complete build, then the four edits of
//   benchmark/compiler/incremental_worker.dart (template edit of a leaf
//   component, class edit, comment and API edit of the shared pipes
//   library), from the file write to the end of the rebuild the tool
//   reports in its output.
// * ide: the type-checked editor loop of the Dart frameworks: `ngx watch`
//   (or ngdart's `build_runner watch`, writing to the source tree) next to
//   the Dart analysis server (`dart language-server --protocol=analyzer`
//   with the package as analysis root, as an IDE runs it), with the same
//   edits: from the file write to the end of the generated file's rewrite,
//   and to the analysis server going idle after it.
//
// Peak RSS is the peak of each whole process tree (TreeRssSampler, polled
// every 100 ms); for a pipeline of several commands, the largest of them;
// for the ide step, the sum of the two processes' peaks.
//
// Needs node and npm on the PATH for Angular (installed in the work
// directory, never in the repository).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../compiler/measure.dart' show median, mb;
import '../compiler/synthetic_app.dart';
import 'angular_ts.dart';
import 'compiler_bench.dart' show pubGet;
import 'process_tree.dart';

late final String _dart;
late final Directory _root;
late final Directory _work;
late final void Function(String) _log;

/// Runs of `dart compile js` / `ng build` (--js-runs, default --runs).
late final int _jsRuns;

Future<void> main(List<String> args) async {
  String? option(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final sizes = (option('--sizes') ?? '100,1000,5000').split(',').map(int.parse).toList();
  final frameworks = (option('--frameworks') ?? 'ngx_next,angular,ngdart').split(',');
  final steps = (option('--steps') ?? 'check,js,dev,ide').split(',').toSet();
  final runs = int.parse(option('--runs') ?? '3');
  final edits = int.parse(option('--edits') ?? '3');
  _jsRuns = int.parse(option('--js-runs') ?? '$runs');
  _dart = Platform.resolvedExecutable;
  _root = Directory.fromUri(Platform.script.resolve('../../'));
  final workOption = option('--work-dir');
  _work = workOption != null
      ? (Directory(workOption)..createSync(recursive: true))
      : Directory.systemTemp.createTempSync('ngx_pipeline_bench_');
  final jsonOut = option('--json-out');
  _log = stdout.writeln;
  _log('Pipeline comparison (Dart ${Platform.version.split(' ').first}, ${Platform.operatingSystem}, '
      '${Platform.numberOfProcessors} cores), work dir ${_work.path}');

  final ngx = await _compileNgx();
  final reports = <Map<String, Object?>>[];
  void save() {
    if (jsonOut != null) File(jsonOut).writeAsStringSync(jsonEncode({'dart': Platform.version, 'results': reports}));
  }

  try {
    for (final size in sizes) {
      for (final framework in frameworks) {
        _log('\n$framework, $size components (${await _uptime()})');
        final report = <String, Object?>{'framework': framework, 'components': size};
        reports.add(report);
        switch (framework) {
          case 'ngx_next':
            await _ngxNext(ngx, size, steps, runs, edits, report);
          case 'angular':
            await _angular(size, steps, runs, edits, report);
          case 'ngdart':
            await _ngdart(size, steps, runs, edits, report);
          default:
            throw ArgumentError('Unknown framework $framework (ngx_next, angular or ngdart)');
        }
        save();
      }
    }
  } finally {
    save();
    if (workOption == null) _work.deleteSync(recursive: true);
  }
}

// ---------------------------------------------------------------------------
// ngx_next
// ---------------------------------------------------------------------------

/// AOT-compiles `ngx` (as `dart pub global activate` installs it).
Future<String> _compileNgx() async {
  final exe = '${_work.path}/bin/ngx${Platform.isWindows ? '.exe' : ''}';
  Directory('${_work.path}/bin').createSync(recursive: true);
  final r = await Process.run(_dart, ['compile', 'exe', '-o', exe, 'bin/ngx.dart'], workingDirectory: _root.path);
  if (r.exitCode != 0) throw StateError('dart compile exe bin/ngx.dart failed:\n${r.stdout}\n${r.stderr}');
  return exe;
}

Future<void> _ngxNext(String ngx, int size, Set<String> steps, int runs, int edits, Map<String, Object?> report) async {
  final app = Directory('${_work.path}/ngx_next_$size');
  if (app.existsSync()) app.deleteSync(recursive: true);
  writeDartApp(app, size, _root);
  Future<TreeMeasurement> build() async {
    await Process.run(ngx, ['clean', '--root', app.path]);
    return runMeasured(ngx, ['build', '--root', app.path]);
  }

  if (steps.contains('check')) {
    final builds = <TreeMeasurement>[];
    final analyzeCold = <TreeMeasurement>[];
    late Directory cache;
    for (var r = 0; r < runs; r++) {
      builds.add(await build());
      cache = _newAnalysisCache('ngx_next_$size');
      analyzeCold.add(await _analyze(app, cache));
    }
    final analyzeWarm = await _analyze(app, cache);
    // `ngx check`: the build, then the type checker, with the template type
    // errors reported at the template (cold: a new analysis cache and a
    // build from scratch; warm: both cached, nothing changed).
    final checkCold = <TreeMeasurement>[];
    final checkCfe = <TreeMeasurement>[];
    for (var r = 0; r < runs; r++) {
      await Process.run(ngx, ['clean', '--root', app.path]);
      cache = _newAnalysisCache('ngx_next_check_$size');
      checkCold.add(await _ngxCheck(ngx, app, ['--analysis-cache', cache.path]));
    }
    final checkWarm = await _ngxCheck(ngx, app, ['--analysis-cache', cache.path]);
    for (var r = 0; r < runs; r++) {
      await Process.run(ngx, ['clean', '--root', app.path]);
      checkCfe.add(await _ngxCheck(ngx, app, ['--checker', 'cfe']));
    }
    report['check'] = {
      'build': _runs(builds),
      'analyzeCold': _runs(analyzeCold),
      'analyzeWarm': _runs([analyzeWarm]),
      'ngxCheckCold': _runs(checkCold),
      'ngxCheckWarm': _runs([checkWarm]),
      'ngxCheckCfe': _runs(checkCfe),
    };
    _log('  check: ngx build ${_med(builds)}, dart analyze cold ${_med(analyzeCold)} / warm ${_med([analyzeWarm])}, '
        'peak RSS ${mb(_peak([...builds, ...analyzeCold]))}');
    _log('  check: ngx check cold ${_med(checkCold)} / warm ${_med([checkWarm])}, '
        'ngx check --checker cfe ${_med(checkCfe)}, peak RSS ${mb(_peak([...checkCold, ...checkCfe]))}');
  }
  if (steps.contains('js')) {
    final b = await build();
    final js = <TreeMeasurement>[];
    final out = '${_work.path}/out/ngx_next_$size/main.dart.js';
    for (var r = 0; r < _jsRuns; r++) {
      _clearJsOutput(out);
      js.add(await runMeasured(_dart, ['compile', 'js', '-O4', '-Dngx.prod=true', '-o', out, 'web/main.dart'],
          workingDirectory: app.path));
    }
    final (:files, :bytes, :gzip) = _jsOutputSize(out);
    report['js'] = {'build': _runs([b]), 'dart2js': _runs(js), 'bytes': bytes, 'gzipBytes': gzip, 'files': files};
    _log('  js: ngx build ${_med([b])} + dart compile js -O4 ${_med(js)}, peak RSS ${mb(_peak([b, ...js]))}, '
        '$files files, ${_kb(bytes)} (${_kb(gzip)} gzip)');
  }
  if (steps.contains('dev')) {
    final serveArgs = ['serve', '--root', app.path, '--port', '0', '--dart-sdk', File(_dart).parent.parent.path];
    if (!_ddcSdkCache.existsSync()) {
      // Compiles the DDC SDK module once (unmeasured).
      final warm = await _Session.start(ngx, serveArgs, app);
      try {
        await warm.waitFor((l) => l.contains('ngx serve: initial'), timeout: const Duration(minutes: 30));
        _saveDdcSdk(app);
      } finally {
        await warm.stop();
      }
    }
    final sessions = <Map<String, Object?>>[];
    for (var r = 0; r < runs; r++) {
      await Process.run(ngx, ['clean', '--root', app.path]);
      _restoreDdcSdk(app);
      final serve = await _Session.start(ngx, serveArgs, app);
      try {
        final initial =
            await serve.waitFor((l) => l.contains('ngx serve: initial'), timeout: const Duration(minutes: 30));
        if (!initial.line.contains(' done in ')) throw StateError('ngx serve initial build failed:\n${serve.transcript}');
        _saveDdcSdk(app);
        final result = <String, Object?>{
          'initialWallMillis': _millis(initial.time),
          'initialReportedMillis': _reported(initial.line, RegExp(r'done in (\d+) ms')),
          'initialLine': initial.line,
        };
        // Edits only in the first session (the cold start is repeated).
        if (r == 0) {
          result['edits'] = await _edits(serve, _dartEdits(app, size, ngdart: false), edits, (l) {
            if (l.contains('ngx serve: build failed')) throw StateError('ngx serve rebuild failed:\n${serve.transcript}');
            return l.contains('ngx serve: rebuilt in ') ? _reported(l, RegExp(r'rebuilt in (\d+) ms')) : null;
          });
        }
        await serve.stop();
        result['peakRssBytes'] = serve.peakRss;
        sessions.add(result);
      } finally {
        await serve.stop();
      }
    }
    report['dev'] = sessions;
    _logDev('ngx serve (DDC)', sessions);
  }
  if (steps.contains('ide')) {
    await Process.run(ngx, ['clean', '--root', app.path]);
    final watch = await _Session.start(ngx, ['watch', '--root', app.path], app);
    try {
      await watch.waitFor((l) => l.contains('ngx: watching for changes'), timeout: const Duration(minutes: 30));
      final result = await _ideLoop(watch, app, size, edits, ngdart: false, builderLine: (l) {
        final m = RegExp(r'(\d+) written, .* (\d+) errors, .* in (\d+) ms').firstMatch(l);
        if (m == null) return null;
        if (m.group(2) != '0') throw StateError('ngx watch rebuild failed:\n${watch.transcript}');
        return (reported: double.parse(m.group(3)!), written: int.parse(m.group(1)!));
      });
      report['ide'] = result;
    } finally {
      await watch.stop();
    }
  }
}

/// The DDC SDK module (`dart_sdk.js`) that `ngx serve` compiles once per
/// SDK version, kept in the work directory across apps.
Directory get _ddcSdkCache => Directory('${_work.path}/ddc_sdk');

void _restoreDdcSdk(Directory app) {
  if (_ddcSdkCache.existsSync()) _copyDir(_ddcSdkCache, Directory('${app.path}/.dart_tool/ngx/serve/ddc_sdk'));
}

void _saveDdcSdk(Directory app) {
  final dir = Directory('${app.path}/.dart_tool/ngx/serve/ddc_sdk');
  if (!_ddcSdkCache.existsSync() && dir.existsSync()) _copyDir(dir, _ddcSdkCache);
}

void _copyDir(Directory from, Directory to) {
  for (final e in from.listSync(recursive: true)) {
    if (e is! File) continue;
    final rel = e.path.substring(from.path.length);
    File('${to.path}$rel')
      ..createSync(recursive: true)
      ..writeAsBytesSync(e.readAsBytesSync());
  }
}

// ---------------------------------------------------------------------------
// Angular
// ---------------------------------------------------------------------------

Future<void> _angular(int size, Set<String> steps, int runs, int edits, Map<String, Object?> report) async {
  final node = await nodeVersion();
  if (node == null) {
    _log('  skipped (node and npm must be on the PATH)');
    report['skipped'] = true;
    return;
  }
  final ngWork = Directory('${_work.path}/angular')..createSync(recursive: true);
  await npmInstall(ngWork, angularPackageJson('angular-pipeline-bench'));
  report['versions'] = {
    'node': node,
    'angular': installedVersion(ngWork, '@angular/compiler-cli'),
    'build': installedVersion(ngWork, '@angular/build'),
    'typescript': installedVersion(ngWork, 'typescript'),
  };
  final app = Directory('${ngWork.path}/app_$size');
  if (app.existsSync()) app.deleteSync(recursive: true);
  writeAngularApp(app, size, angularVersion: angularMajor);
  _writeAngularCliFiles(app);
  final ngc = ngcEntryPoint(ngWork);
  final tsc = '${ngWork.path}/node_modules/typescript/bin/tsc';
  final ng = '${ngWork.path}/node_modules/@angular/cli/bin/ng.js';
  final outDir = Directory('${app.path}/out-tsc');
  final cliCache = Directory('${app.path}/.angular');
  final dist = Directory('${app.path}/dist');

  if (steps.contains('check')) {
    final emit = <TreeMeasurement>[];
    final noEmit = <TreeMeasurement>[];
    final tscOnly = <TreeMeasurement>[];
    for (var r = 0; r < runs; r++) {
      if (outDir.existsSync()) outDir.deleteSync(recursive: true);
      emit.add(await runMeasured('node', [ngc, '-p', 'tsconfig.json'], workingDirectory: app.path));
      noEmit.add(await runMeasured('node', [ngc, '-p', 'tsconfig.noemit.json'], workingDirectory: app.path));
      tscOnly.add(await runMeasured('node', [tsc, '-p', 'tsconfig.noemit.json'], workingDirectory: app.path));
    }
    report['check'] = {'ngc': _runs(emit), 'ngcNoEmit': _runs(noEmit), 'tscNoEmit': _runs(tscOnly)};
    _log('  check: ngc -p ${_med(emit)} (peak RSS ${mb(_peak(emit))}), ngc noEmit ${_med(noEmit)} '
        '(${mb(_peak(noEmit))}), tsc noEmit ${_med(tscOnly)} (${mb(_peak(tscOnly))})');
  }
  if (steps.contains('js')) {
    final builds = <TreeMeasurement>[];
    for (var r = 0; r < _jsRuns; r++) {
      for (final d in [dist, cliCache]) {
        if (d.existsSync()) d.deleteSync(recursive: true);
      }
      builds.add(await runMeasured('node', [ng, 'build'], workingDirectory: app.path));
    }
    var bytes = 0;
    var gzip = 0;
    for (final f in Directory('${dist.path}/browser').listSync().whereType<File>().where((f) => f.path.endsWith('.js'))) {
      bytes += f.lengthSync();
      gzip += GZipCodec(level: 9).encode(f.readAsBytesSync()).length;
    }
    report['js'] = {'ngBuild': _runs(builds), 'bytes': bytes, 'gzipBytes': gzip};
    _log('  js: ng build ${_med(builds)}, peak RSS ${mb(_peak(builds))}, JS ${_kb(bytes)} (${_kb(gzip)} gzip)');
  }
  if (steps.contains('dev')) {
    final sessions = <Map<String, Object?>>[];
    final complete = RegExp(r'Application bundle generation (complete|failed)\. \[([\d.]+) seconds\]');
    for (var r = 0; r < runs; r++) {
      if (cliCache.existsSync()) cliCache.deleteSync(recursive: true);
      final serve = await _Session.start('node', [ng, 'serve', '--port', '0', '--no-open'], app);
      final result = <String, Object?>{};
      try {
        final initial = await serve.waitFor(complete.hasMatch, timeout: const Duration(minutes: 30));
        if (initial.line.contains('failed')) throw StateError('ng serve initial build failed:\n${serve.transcript}');
        result.addAll({
          'initialWallMillis': _millis(initial.time),
          'initialReportedMillis': double.parse(complete.firstMatch(initial.line)!.group(2)!) * 1000,
        });
        if (r == 0) {
          result['edits'] = await _edits(serve, _tsEdits(app, size), edits, (l) {
            final m = complete.firstMatch(l);
            if (m == null) return null;
            if (m.group(1) == 'failed') throw StateError('ng serve rebuild failed:\n${serve.transcript}');
            return double.parse(m.group(2)!) * 1000;
          });
        }
        await serve.stop();
        result['peakRssBytes'] = serve.peakRss;
        sessions.add(result);
      } on StateError catch (e) {
        // ng serve can exceed Node's heap at 5,000 components (as ngc --watch).
        final message = '$e';
        final log = File('${_work.path}/ng_serve_${size}_failure.log')..writeAsStringSync(message);
        await serve.stop();
        sessions.add({
          ...result,
          'error': RegExp(r'FATAL ERROR: .*').firstMatch(message)?.group(0) ?? message.split('\n').first,
          'transcript': log.path,
          'peakRssBytes': serve.peakRss,
        });
        _log('  dev: ng serve failed: ${sessions.last['error']} (transcript: ${log.path}; before the failure: '
            '${jsonEncode({...result, 'transcript': null})})');
        break;
      } finally {
        await serve.stop();
      }
    }
    report['dev'] = sessions;
    _logDev('ng serve', sessions);
  }
}

/// angular.json (application builder: production by default, development
/// for `ng serve`), tsconfig.app.json, tsconfig.noemit.json and index.html
/// for an app written by [writeAngularApp].
void _writeAngularCliFiles(Directory app) {
  const json = JsonEncoder.withIndent('  ');
  File('${app.path}/tsconfig.app.json').writeAsStringSync(json.convert({
    'compilerOptions': {
      'strict': true,
      'skipLibCheck': true,
      'isolatedModules': true,
      'target': 'ES2022',
      'module': 'preserve',
      'moduleResolution': 'bundler',
      'lib': ['ES2022', 'dom'],
    },
    'angularCompilerOptions': {'strictTemplates': true, 'strictInjectionParameters': true},
    'files': ['src/main.ts'],
  }));
  File('${app.path}/tsconfig.noemit.json').writeAsStringSync(json.convert({
    'extends': './tsconfig.json',
    'compilerOptions': {'noEmit': true, 'incremental': false},
  }));
  File('${app.path}/src/index.html').writeAsStringSync(
      '<!doctype html>\n<html><head><meta charset="utf-8"><title>Synthetic app</title><base href="/"></head>\n'
      '<body><app-root></app-root></body></html>\n');
  File('${app.path}/angular.json').writeAsStringSync(json.convert({
    'version': 1,
    'cli': {'analytics': false},
    'newProjectRoot': 'projects',
    'projects': {
      'synthetic': {
        'projectType': 'application',
        'root': '',
        'sourceRoot': 'src',
        'architect': {
          'build': {
            'builder': '@angular/build:application',
            'options': {
              'browser': 'src/main.ts',
              'index': 'src/index.html',
              'tsConfig': 'tsconfig.app.json',
              'outputPath': 'dist',
            },
            'configurations': {
              'production': {'optimization': true, 'outputHashing': 'none', 'sourceMap': false, 'extractLicenses': false},
              'development': {'optimization': false, 'extractLicenses': false, 'sourceMap': true},
            },
            'defaultConfiguration': 'production',
          },
          'serve': {
            'builder': '@angular/build:dev-server',
            'configurations': {
              'development': {'buildTarget': 'synthetic:build:development'},
            },
            'defaultConfiguration': 'development',
          },
        },
      },
    },
  }));
}

// ---------------------------------------------------------------------------
// ngdart
// ---------------------------------------------------------------------------

Future<void> _ngdart(int size, Set<String> steps, int runs, int edits, Map<String, Object?> report) async {
  final app = Directory('${_work.path}/ngdart_$size');
  if (app.existsSync()) app.deleteSync(recursive: true);
  writeAngularDartApp(app, size, AngularDartFlavor.ngdart, buildToSource: true);
  await pubGet(_dart, app);
  // Compiles build_runner and the build script once (kept out of the
  // measurements, as in compiler_bench.dart).
  final warm = await Process.run(_dart, ['run', 'build_runner', 'build', '--delete-conflicting-outputs'],
      workingDirectory: app.path);
  if (warm.exitCode != 0) throw StateError('build_runner build failed:\n${warm.stdout}\n${warm.stderr}');
  Future<TreeMeasurement> build() async {
    _deleteBuildState(app);
    final m = await runMeasured(_dart, ['run', 'build_runner', 'build', '--delete-conflicting-outputs'],
        workingDirectory: app.path);
    if (!m.stdout.contains('Succeeded after')) throw StateError('build_runner build failed:\n${m.stdout}');
    return m;
  }

  if (steps.contains('check')) {
    final builds = <TreeMeasurement>[];
    final analyze = <TreeMeasurement>[];
    late Directory cache;
    for (var r = 0; r < runs; r++) {
      builds.add(await build());
      cache = _newAnalysisCache('ngdart_$size');
      analyze.add(await _analyze(app, cache));
    }
    final analyzeWarm = await _analyze(app, cache);
    report['check'] = {
      'build': _runs(builds),
      'buildSucceededMillis': [for (final b in builds) _succeeded(b.stdout)],
      'analyzeCold': _runs(analyze),
      'analyzeWarm': _runs([analyzeWarm]),
    };
    _log('  check: build_runner build ${_med(builds)} '
        '(${_ms(median([for (final b in builds) _succeeded(b.stdout)]))} build phase), '
        'dart analyze cold ${_med(analyze)} / warm ${_med([analyzeWarm])}, '
        'peak RSS ${mb(_peak([...builds, ...analyze]))}');
  }
  if (steps.contains('js')) {
    final b = await build();
    final js = <TreeMeasurement>[];
    final out = '${_work.path}/out/ngdart_$size/main.dart.js';
    for (var r = 0; r < _jsRuns; r++) {
      _clearJsOutput(out);
      js.add(await runMeasured(_dart, ['compile', 'js', '-O4', '-o', out, 'web/main.dart'], workingDirectory: app.path));
    }
    final (:files, :bytes, :gzip) = _jsOutputSize(out);
    report['js'] = {'build': _runs([b]), 'dart2js': _runs(js), 'bytes': bytes, 'gzipBytes': gzip, 'files': files};
    _log('  js: build_runner build ${_med([b])} + dart compile js -O4 ${_med(js)}, peak RSS ${mb(_peak([b, ...js]))}, '
        '$files files, ${_kb(bytes)} (${_kb(gzip)} gzip)');
  }
  if (steps.contains('ide')) {
    _deleteBuildState(app);
    final watch = await _Session.start(_dart, ['run', 'build_runner', 'watch', '--delete-conflicting-outputs'], app);
    try {
      await watch.waitFor((l) => l.contains('Succeeded after'), timeout: const Duration(minutes: 30));
      report['ide'] = await _ideLoop(watch, app, size, edits, ngdart: true, builderLine: (l) {
        if (l.contains('Failed after')) return (reported: -1, written: 0);
        final m = RegExp(r'Succeeded after (.+) with (\d+) outputs').firstMatch(l);
        return m == null ? null : (reported: _parseDuration(m.group(1)!), written: int.parse(m.group(2)!));
      });
    } finally {
      await watch.stop();
    }
  }
  if (steps.contains('dev')) {
    // The standard AngularDart setup: the framework's own (optional)
    // builder, pulled in by build_web_compilers' DDC modules.
    final devApp = Directory('${_work.path}/ngdart_dev_$size');
    if (devApp.existsSync()) devApp.deleteSync(recursive: true);
    writeAngularDartApp(devApp, size, AngularDartFlavor.ngdart);
    File('${devApp.path}/build.yaml').deleteSync();
    File('${devApp.path}/pubspec.yaml').writeAsStringSync(
        angularDartPubspec('synthetic_app', AngularDartFlavor.ngdart).replaceFirst(
            'dev_dependencies:\n', 'dev_dependencies:\n  build_web_compilers: $buildWebCompilersVersion\n'));
    File('${devApp.path}/web/index.html').writeAsStringSync(
        '<!doctype html>\n<html><head><script defer src="main.dart.js"></script></head><body><app-root></app-root></body></html>\n');
    await pubGet(_dart, devApp);
    final warmDev = await Process.run(_dart, ['run', 'build_runner', 'build', '--delete-conflicting-outputs'],
        workingDirectory: devApp.path);
    if (warmDev.exitCode != 0) throw StateError('build_runner build failed:\n${warmDev.stdout}\n${warmDev.stderr}');
    final sessions = <Map<String, Object?>>[];
    for (var r = 0; r < runs; r++) {
      _deleteBuildState(devApp);
      final watch =
          await _Session.start(_dart, ['run', 'build_runner', 'watch', '--delete-conflicting-outputs'], devApp);
      try {
        final initial = await watch.waitFor((l) => l.contains('Succeeded after') || l.contains('Failed after'),
            timeout: const Duration(minutes: 60));
        if (initial.line.contains('Failed')) throw StateError('build_runner watch failed:\n${watch.transcript}');
        final result = <String, Object?>{
          'initialWallMillis': _millis(initial.time),
          'initialReportedMillis': _succeeded(initial.line),
        };
        if (r == 0) {
          result['edits'] = await _edits(watch, _dartEdits(devApp, size, ngdart: true), edits, (l) {
            if (l.contains('Failed after')) throw StateError('build_runner watch rebuild failed:\n${watch.transcript}');
            final m = RegExp(r'Succeeded after (.+) with (\d+) outputs').firstMatch(l);
            return m == null ? null : _parseDuration(m.group(1)!);
          });
        }
        await watch.stop();
        result['peakRssBytes'] = watch.peakRss;
        sessions.add(result);
      } finally {
        await watch.stop();
      }
    }
    report['dev'] = sessions;
    _logDev('build_runner watch + build_web_compilers (DDC)', sessions);
  }
}

/// build_web_compilers release of the ngdart dev server comparison (the
/// newest that resolves with ngdart 8 and build_runner 2.4.15 on Dart 3.6).
const String buildWebCompilersVersion = '4.1.1';

/// Deletes build_runner's asset graph and generated files (everything in
/// `.dart_tool/build` except the compiled build script), so the next build
/// is cold without compiling the build script again.
void _deleteBuildState(Directory app) {
  final dir = Directory('${app.path}/.dart_tool/build');
  if (!dir.existsSync()) return;
  for (final e in dir.listSync()) {
    if (e.path.endsWith('/entrypoint')) continue;
    e.deleteSync(recursive: true);
  }
}

// ---------------------------------------------------------------------------
// Edits
// ---------------------------------------------------------------------------

typedef _Edit = ({String kind, File file, String from, String Function(int k) to});

List<_Edit> _dartEdits(Directory app, int size, {required bool ngdart}) {
  final pipes = File('${app.path}/lib/shared/pipes.dart');
  return [
    (kind: 'template', file: File(dartComponentPath(app, size - 1)), from: '<footer>', to: (k) => '<footer><i>edit $k</i>'),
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
  ];
}

List<_Edit> _tsEdits(Directory app, int size) {
  final pipes = File('${app.path}/src/app/shared/pipes.ts');
  return [
    (kind: 'template', file: File(tsComponentPath(app, size - 1)), from: '<footer>', to: (k) => '<footer><i>edit $k</i>'),
    (
      kind: 'class',
      file: File(tsComponentPath(app, size ~/ 2)),
      from: '  toggle() {',
      to: (k) => '  edit$k() { return $k; }\n\n  toggle() {'
    ),
    (kind: 'shared', file: pipes, from: "@Pipe({name: 'shout'})", to: (k) => "// edit $k\n@Pipe({name: 'shout'})"),
    (
      kind: 'shared API',
      file: pipes,
      from: "@Pipe({name: 'shout'})",
      to: (k) => "export const sharedVersion$k = $k;\n\n@Pipe({name: 'shout'})"
    ),
  ];
}

/// Number of edits written so far: names added by edits stay unique across
/// the sessions on one app.
int _editSerial = 0;

/// Writes a change of [edit] atomically (a new file renamed over the
/// source, as editors save) and returns the session time of the write.
Duration _write(_Session session, _Edit edit) {
  final source = edit.file.readAsStringSync();
  final i = source.indexOf(edit.from);
  if (i < 0) throw StateError('"${edit.from}" not found in ${edit.file.path}');
  final temp = File('${edit.file.parent.path}/.bench_edit.tmp')
    ..writeAsStringSync(source.replaceRange(i, i + edit.from.length, edit.to(_editSerial++)));
  final t = session.now;
  temp.renameSync(edit.file.path);
  return t;
}

/// Runs [edits] edits of each kind in [session]; [rebuilt] returns the
/// rebuild time a line reports, or null for other lines. Returns, per kind,
/// the wall times from the write to that line and the reported times.
Future<Map<String, Object?>> _edits(
    _Session session, List<_Edit> specs, int edits, double? Function(String line) rebuilt) async {
  final result = <String, Object?>{};
  for (final spec in specs) {
    final wall = <double>[];
    final reported = <double>[];
    for (var k = 0; k < edits; k++) {
      // Let the watchers settle.
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      final t0 = _write(session, spec);
      double? time;
      final end = await session.waitFor((l) => (time = rebuilt(l)) != null, timeout: const Duration(minutes: 30));
      wall.add(_millis(end.time - t0));
      reported.add(time!);
    }
    result[spec.kind] = {'wallMillis': wall, 'reportedMillis': reported};
  }
  return result;
}

/// The ide step: [builder] (already past its initial build) and a new
/// analysis server on [app].
Future<Map<String, Object?>> _ideLoop(_Session builder, Directory app, int size, int edits,
    {required bool ngdart, required ({double reported, int written})? Function(String line) builderLine}) async {
  final server = await _AnalysisServer.start(app, _newAnalysisCache('ide_${app.uri.pathSegments.reversed.elementAt(1)}'));
  try {
    final initial = await server.settle(Duration.zero, Duration.zero);
    final initialErrors = server.errorCount;
    final result = <String, Object?>{'initialAnalysisMillis': initial == null ? null : _millis(initial)};
    for (final spec in _dartEdits(app, size, ngdart: ngdart)) {
      final build = <double>[];
      final reported = <double>[];
      final analyzed = <double?>[];
      for (var k = 0; k < edits; k++) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        final t0 = _write(builder, spec);
        final serverT0 = server.now - (builder.now - t0);
        ({double reported, int written})? info;
        final end = await builder.waitFor((l) => (info = builderLine(l)) != null, timeout: const Duration(minutes: 30));
        if (info!.reported < 0) throw StateError('Rebuild failed:\n${builder.transcript}');
        final serverT1 = server.now - (builder.now - end.time);
        final done = await server.settle(serverT0, info!.written > 0 ? serverT1 : serverT0);
        build.add(_millis(end.time - t0));
        reported.add(info!.reported);
        analyzed.add(done == null ? null : _millis(done - serverT0));
      }
      result[spec.kind] = {'buildWallMillis': build, 'buildReportedMillis': reported, 'analyzedWallMillis': analyzed};
    }
    result['errors'] = {'initial': initialErrors, 'final': server.errorCount};
    await builder.stop();
    await server.stop();
    result['builderPeakRssBytes'] = builder.peakRss;
    result['analysisServerPeakRssBytes'] = server.peakRss;
    String kinds(String key) => [
          for (final k in ['template', 'class', 'shared', 'shared API'])
            '$k ${_ms(median([for (final v in ((result[k]! as Map)[key] as List)) if (v != null) v as num]))}'
        ].join(', ');
    _log('  ide: initial analysis ${result['initialAnalysisMillis'] == null ? 'n/a' : _ms(result['initialAnalysisMillis']! as num)}; '
        'build: ${kinds('buildWallMillis')}; analyzed: ${kinds('analyzedWallMillis')}; '
        'peak RSS ${mb(builder.peakRss)} + ${mb(server.peakRss)} (analysis server); errors $initialErrors/${server.errorCount}');
    return result;
  } finally {
    await server.stop();
  }
}

// ---------------------------------------------------------------------------
// Processes
// ---------------------------------------------------------------------------

/// A long-running process whose output lines are timestamped.
class _Session {
  _Session._(this.process, this.sampler);

  static Future<_Session> start(String executable, List<String> args, Directory dir) async {
    final process = await Process.start(executable, args, workingDirectory: dir.path);
    final s = _Session._(process, TreeRssSampler(process.pid)..start());
    void onLine(String line) {
      s._lines.add((time: s.now, line: line));
      s.transcript.writeln(line);
      s._changed.add(null);
    }

    process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(onLine);
    process.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen(onLine);
    unawaited(process.exitCode.then((code) {
      s.exited = true;
      s.transcript.writeln('[exit code $code]');
      s._changed.add(null);
    }));
    return s;
  }

  final Process process;
  final TreeRssSampler sampler;
  final Stopwatch _clock = Stopwatch()..start();
  final List<({Duration time, String line})> _lines = [];
  final StreamController<void> _changed = StreamController.broadcast();
  final StringBuffer transcript = StringBuffer();
  int _cursor = 0;
  bool exited = false;
  bool _stopped = false;
  int? peakRss;

  Duration get now => _clock.elapsed;

  /// The next line (after the previous match) satisfying [test].
  Future<({Duration time, String line})> waitFor(bool Function(String line) test, {required Duration timeout}) async {
    final deadline = now + timeout;
    while (true) {
      while (_cursor < _lines.length) {
        final l = _lines[_cursor++];
        if (test(l.line)) return l;
      }
      if (exited) throw StateError('The process exited:\n$transcript');
      final left = deadline - now;
      if (left <= Duration.zero) throw StateError('Timed out:\n$transcript');
      await _changed.stream.first.timeout(left, onTimeout: () {});
    }
  }

  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    await sampler.sample();
    await killTree(process.pid);
    await process.exitCode.timeout(const Duration(seconds: 10), onTimeout: () => -1);
    await sampler.stop();
    peakRss = sampler.peakBytes == 0 ? null : sampler.peakBytes;
  }
}

/// SIGINT to [pid] (the dev servers shut down their children on it), then
/// SIGKILL to it and every descendant still alive.
Future<void> killTree(int pid) async {
  final descendants = await _descendants(pid);
  Process.killPid(pid, ProcessSignal.sigint);
  for (var i = 0; i < 50; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (!(await _alive([pid, ...descendants]))) return;
  }
  for (final p in [pid, ...descendants]) {
    Process.killPid(p, ProcessSignal.sigkill);
  }
}

Future<List<int>> _descendants(int pid) async {
  final r = await Process.run('ps', ['-A', '-o', 'pid=,ppid=']);
  final children = <int, List<int>>{};
  for (final line in LineSplitter.split(r.stdout as String)) {
    final parts = line.trim().split(RegExp(r'\s+'));
    if (parts.length < 2) continue;
    (children[int.parse(parts[1])] ??= []).add(int.parse(parts[0]));
  }
  final out = <int>[];
  final pending = [pid];
  while (pending.isNotEmpty) {
    for (final c in children[pending.removeLast()] ?? const <int>[]) {
      out.add(c);
      pending.add(c);
    }
  }
  return out;
}

Future<bool> _alive(List<int> pids) async {
  final r = await Process.run('ps', ['-o', 'pid=', '-p', pids.join(',')]);
  return (r.stdout as String).trim().isNotEmpty;
}

/// The Dart analysis server (legacy protocol) with [app] as its analysis
/// root, as an IDE runs it; tracks `server.status` and the error count.
class _AnalysisServer {
  _AnalysisServer._(this.process, this.sampler);

  static Future<_AnalysisServer> start(Directory app, Directory cache) async {
    final process = await Process.start(
        _dart, ['language-server', '--protocol=analyzer', '--cache=${cache.path}', '--client-id=ngx-pipeline-bench']);
    final s = _AnalysisServer._(process, TreeRssSampler(process.pid)..start());
    process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(s._onLine);
    process.stderr.drain<void>();
    s._send('server.setSubscriptions', {
      'subscriptions': ['STATUS']
    });
    s._send('analysis.setAnalysisRoots', {
      'included': [app.path],
      'excluded': <String>[]
    });
    return s;
  }

  final Process process;
  final TreeRssSampler sampler;
  final Stopwatch _clock = Stopwatch()..start();
  int _id = 0;
  bool analyzing = false;
  Duration lastEvent = Duration.zero;
  Duration? lastIdle;
  final Map<String, int> _errors = {};
  bool _stopped = false;
  int? peakRss;

  Duration get now => _clock.elapsed;
  int get errorCount => _errors.values.fold(0, (a, b) => a + b);

  void _send(String method, Map<String, Object?> params) =>
      process.stdin.writeln(jsonEncode({'id': '${_id++}', 'method': method, 'params': params}));

  void _onLine(String line) {
    final Object? message;
    try {
      message = jsonDecode(line);
    } on FormatException {
      return;
    }
    if (message is! Map<String, Object?>) return;
    final params = message['params'];
    if (params is! Map<String, Object?>) return;
    switch (message['event']) {
      case 'server.status':
        final analysis = params['analysis'];
        if (analysis is Map<String, Object?> && analysis['isAnalyzing'] is bool) {
          analyzing = analysis['isAnalyzing']! as bool;
          lastEvent = now;
          if (!analyzing) lastIdle = now;
        }
      case 'analysis.errors':
        final errors = (params['errors']! as List<Object?>).cast<Map<String, Object?>>();
        _errors[params['file']! as String] = errors.where((e) => e['severity'] == 'ERROR').length;
    }
  }

  /// Waits until the server has been idle for [quiet] after finishing an
  /// analysis that ended after [after] (the write of the generated file, or
  /// of the edit itself when nothing was generated) and returns the end of
  /// that analysis, or null when it did not analyze again within 8 s of
  /// [after] (the end of an analysis after [edit] is then used, if any).
  Future<Duration?> settle(Duration edit, Duration after,
      {Duration quiet = const Duration(milliseconds: 1500)}) async {
    final deadline = now + const Duration(minutes: 60);
    while (now < deadline) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (analyzing || now - lastEvent < quiet) continue;
      final idle = lastIdle;
      if (idle != null && idle > after) return idle;
      if (now - after > const Duration(seconds: 8)) return idle != null && idle > edit ? idle : null;
    }
    throw StateError('The analysis server did not settle');
  }

  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    await sampler.sample();
    _send('server.shutdown', {});
    await process.exitCode.timeout(const Duration(seconds: 10), onTimeout: () {
      process.kill(ProcessSignal.sigkill);
      return -1;
    });
    await sampler.stop();
    peakRss = sampler.peakBytes == 0 ? null : sampler.peakBytes;
  }
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

Directory _newAnalysisCache(String name) {
  final dir = Directory('${_work.path}/analysis_cache/$name');
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  return dir..createSync(recursive: true);
}

/// `ngx check` of [app] with [args]; fails on errors.
Future<TreeMeasurement> _ngxCheck(String ngx, Directory app, List<String> args) =>
    runMeasured(ngx, ['check', '--root', app.path, '--dart-sdk', File(_dart).parent.parent.path, ...args],
        workingDirectory: app.path);

/// `dart analyze` of the whole package with the analysis cache [cache];
/// fails on errors (warnings and infos are allowed).
Future<TreeMeasurement> _analyze(Directory app, Directory cache) async {
  final m = await runMeasured(_dart, ['analyze', '--no-fatal-warnings', '--cache=${cache.path}', '.'],
      workingDirectory: app.path);
  return m;
}

double _millis(Duration d) => d.inMicroseconds / 1000;

/// Deletes the output of a previous `dart compile js -o [out]`.
void _clearJsOutput(String out) {
  final dir = File(out).parent;
  if (dir.existsSync()) dir.deleteSync(recursive: true);
}

/// The JavaScript files `dart compile js -o [out]` wrote ([out] and its
/// deferred parts, `<out>_<n>.part.js`), their size and their gzip size
/// (level 9, file by file, as for Angular's chunks).
({int files, int bytes, int gzip}) _jsOutputSize(String out) {
  final js = File(out).parent.listSync().whereType<File>().where((f) => f.path.endsWith('.js')).toList();
  var bytes = 0;
  var gzip = 0;
  for (final f in js) {
    final content = f.readAsBytesSync();
    bytes += content.length;
    gzip += GZipCodec(level: 9).encode(content).length;
  }
  return (files: js.length, bytes: bytes, gzip: gzip);
}

double _reported(String line, RegExp pattern) => double.parse(pattern.firstMatch(line)!.group(1)!);

List<Map<String, Object?>> _runs(List<TreeMeasurement> ms) => [
      for (final m in ms) {'wallMillis': _millis(m.wall), 'peakRssBytes': m.peakRssBytes},
    ];

String _med(List<TreeMeasurement> ms) => _ms(median([for (final m in ms) _millis(m.wall)]));

int? _peak(List<TreeMeasurement> ms) =>
    ms.map((m) => m.peakRssBytes).whereType<int>().fold<int?>(null, (a, b) => a == null || b > a ? b : a);

String _ms(num millis) =>
    millis >= 1000 ? '${(millis / 1000).toStringAsFixed(2)} s' : '${millis.toStringAsFixed(1)} ms';

String _kb(int bytes) => '${(bytes / 1024).toStringAsFixed(1)} KB';

void _logDev(String name, List<Map<String, Object?>> sessions) {
  final ok = sessions.where((s) => s['initialWallMillis'] != null).toList();
  if (ok.isEmpty) return;
  final edits = ok.first['edits'] as Map<String, Object?>?;
  final kinds = edits == null
      ? ''
      : [
          for (final e in edits.entries)
            '${e.key} ${_ms(median(((e.value! as Map)['wallMillis'] as List).cast<num>()))} '
                '(${_ms(median(((e.value! as Map)['reportedMillis'] as List).cast<num>()))} reported)'
        ].join(', ');
  _log('  dev: $name cold start ${_ms(median([for (final s in ok) s['initialWallMillis']! as num]))} wall '
      '(${_ms(median([for (final s in ok) s['initialReportedMillis']! as num]))} reported); edits: $kinds; '
      'peak RSS ${mb(ok.map((s) => s['peakRssBytes'] as int?).whereType<int>().fold<int?>(null, (a, b) => a == null || b > a ? b : a))}');
}

/// build_runner's "Succeeded after <duration>" in [output], in ms.
double _succeeded(String output) {
  final m = RegExp(r'Succeeded after (.+?) with').firstMatch(output);
  if (m == null) throw StateError('build_runner did not succeed:\n$output');
  return _parseDuration(m.group(1)!);
}

/// Parses build_runner's durations (`26ms`, `2.7s`, `1m 3s`).
double _parseDuration(String text) {
  final t = text.trim();
  var m = RegExp(r'^(\d+)ms$').firstMatch(t);
  if (m != null) return double.parse(m.group(1)!);
  m = RegExp(r'^([\d.]+)s$').firstMatch(t);
  if (m != null) return double.parse(m.group(1)!) * 1000;
  m = RegExp(r'^(\d+)m (\d+)s$').firstMatch(t);
  if (m != null) return (int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!)) * 1000.0;
  throw FormatException('Unknown build_runner duration', text);
}

Future<String> _uptime() async {
  try {
    final r = await Process.run('uptime', const []);
    return (r.stdout as String).trim();
  } on ProcessException {
    return 'uptime n/a';
  }
}
