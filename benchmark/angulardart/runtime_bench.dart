// Runtime benchmark against Angular and classic AngularDart: the suite of
// benchmark/runtime (js-framework-benchmark keyed operations, `tree`,
// `largetable`) for ngx_next, Angular 22 (TypeScript, angular_ts.dart),
// ngdart 8.0.0-dev.4 and ngx_dart 9.0.0-dev.2, compiled with
// `dart compile js -O4` (and dart2wasm where the framework supports it) or
// the Angular CLI, run back to back in headless Chrome. Also reports the
// bundle size of each app.
//
//   dart run benchmark/angulardart/runtime_bench.dart
//       [--frameworks ngx_next,angular,ngdart,ngx_dart] [--compilers dart2js,dart2wasm]
//       [--iterations 15] [--warmup 5] [--rounds 1] [--filter <substring>]
//       [--chrome <path>] [--work-dir <dir>] [--json]
//
// ngx_next compiles benchmark/runtime/web/main.dart (prod mode,
// -Dngx.prod=true), exactly like benchmark/runtime/browser.dart. The
// AngularDart apps (benchmark/angulardart/app, with the imports rewritten
// for ngx_dart) are packages written to the work directory, resolved with
// `dart pub get --offline` (or `dart pub get`), generated with
// `build_runner build` and then compiled from web/main.dart; dart2js drops
// assertions, which puts AngularDart in prod mode.
//
// With --rounds N, every framework runs the suite N times, in rotating
// order, and the samples of all rounds are merged.
import 'dart:convert';
import 'dart:io';

import '../compiler/synthetic_app.dart' show AngularDartFlavor, angularDartBuildYaml, angularDartPubspec;
import '../runtime/browser.dart' show compile, findChrome, packageRoot, runInChrome;
import '../runtime/suite.dart' show BenchResult;
import 'angular_ts.dart' show buildAngularApp;
import 'compiler_bench.dart' show pubGet;

Future<void> main(List<String> args) async {
  String? option(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final frameworks = (option('--frameworks') ?? 'ngx_next,angular,ngdart,ngx_dart').split(',');
  final compilers = (option('--compilers') ?? 'dart2js,dart2wasm').split(',');
  final iterations = option('--iterations') ?? '15';
  final warmup = option('--warmup') ?? '5';
  final rounds = int.parse(option('--rounds') ?? '1');
  final filter = option('--filter');
  final json = args.contains('--json');
  void log(String line) {
    if (!json) stdout.writeln(line);
  }

  final chrome = option('--chrome') ?? findChrome();
  if (chrome == null) {
    stderr.writeln('Chrome not found: pass --chrome <path> or set CHROME_EXECUTABLE.');
    exitCode = 2;
    return;
  }
  final root = packageRoot();
  final workOption = option('--work-dir');
  final work = workOption != null
      ? (Directory(workOption)..createSync(recursive: true))
      : Directory.systemTemp.createTempSync('ngx_angulardart_runtime_');
  final dart = Platform.resolvedExecutable;

  try {
    // Build every (framework, compiler) bundle first.
    final bundles = <_Bundle>[];
    for (final framework in frameworks) {
      if (framework == 'angular') {
        final sw = Stopwatch()..start();
        final out = await buildAngularApp(root, work, log);
        if (out == null) continue;
        final bundle = _Bundle(framework, 'esbuild', out);
        bundles.add(bundle);
        log('$framework: ng build in ${sw.elapsedMilliseconds} ms, ${bundle.describeSize()}');
        continue;
      }
      final flavor = switch (framework) {
        'ngx_next' => null,
        'ngdart' => AngularDartFlavor.ngdart,
        'ngx_dart' => AngularDartFlavor.ngxDart,
        _ => throw ArgumentError('Unknown framework $framework (ngx_next, angular, ngdart or ngx_dart)'),
      };
      Directory source = root;
      var entry = 'benchmark/runtime/web/main.dart';
      if (flavor != null) {
        source = await _writeAngularDartApp(dart, root, work, flavor);
        entry = 'web/main.dart';
        log('$framework: build_runner build done');
      }
      for (final compiler in compilers) {
        // dart:html (ngdart) is not available to dart2wasm.
        if (compiler == 'dart2wasm' && flavor == AngularDartFlavor.ngdart) {
          log('$framework: skipping dart2wasm (ngdart is built on dart:html, which dart2wasm does not support)');
          continue;
        }
        final out = Directory('${work.path}/out/${framework}_$compiler');
        if (out.existsSync()) out.deleteSync(recursive: true);
        out.createSync(recursive: true);
        final sw = Stopwatch()..start();
        try {
          await compile(compiler, source, out, prod: flavor == null, entry: entry);
        } on StateError catch (e) {
          log('$framework: $compiler failed, skipped:\n${'$e'.split('\n').take(20).join('\n')}');
          continue;
        }
        final bundle = _Bundle(framework, compiler, out);
        bundles.add(bundle);
        log('$framework: $compiler in ${sw.elapsedMilliseconds} ms, ${bundle.describeSize()}');
      }
    }

    // Run the suites, back to back, rotating the order every round.
    final samples = <_Bundle, Map<String, List<double>>>{};
    final userAgents = <String>{};
    log('\nRunning in Chrome ($rounds round(s); load before: ${await _uptime()})');
    for (var round = 0; round < rounds; round++) {
      final order = [...bundles.skip(round % bundles.length), ...bundles.take(round % bundles.length)];
      for (final bundle in order) {
        final report = await runInChrome(
            chrome,
            bundle.dir,
            bundle.compiler,
            {
              'compiler': bundle.compiler,
              'iterations': iterations,
              'warmup': warmup,
              if (filter != null) 'filter': filter,
            },
            headless: !args.contains('--headful'));
        final error = report['error'];
        if (error != null) throw StateError('${bundle.name} failed in Chrome: $error');
        if (report['mode'] != 'prod') throw StateError('${bundle.name} ran in ${report['mode']} mode');
        userAgents.add(report['userAgent']! as String);
        for (final r in (report['results']! as List<Object?>).cast<Map<String, Object?>>()) {
          ((samples[bundle] ??= {})[r['name']! as String] ??= [])
              .addAll([for (final s in r['samples']! as List<Object?>) (s! as num).toDouble()]);
        }
        log('  ${bundle.name}: done');
      }
    }
    log('Load after: ${await _uptime()}');

    final names = [for (final b in bundles) ...samples[b]!.keys].toSet().toList();
    if (json) {
      stdout.writeln(jsonEncode({
        'userAgents': userAgents.toList(),
        'bundles': [
          for (final b in bundles)
            {
              'framework': b.framework,
              'compiler': b.compiler,
              ...b.sizes,
              'results': [for (final e in samples[b]!.entries) BenchResult(e.key, e.value).toJson()],
            }
        ],
      }));
      return;
    }
    log('\n${userAgents.join('\n')}');
    log('Medians in ms (${rounds * int.parse(iterations)} timed runs after ${int.parse(warmup)} warm-up runs per round):');
    final header = StringBuffer('benchmark'.padRight(40));
    for (final b in bundles) {
      header.write(b.name.padLeft(20));
    }
    log(header.toString());
    for (final name in names) {
      final line = StringBuffer(name.padRight(40));
      for (final b in bundles) {
        final s = samples[b]![name];
        line.write((s == null ? '-' : BenchResult(name, s).median.toStringAsFixed(2)).padLeft(20));
      }
      log(line.toString());
    }
    log('\nBundle sizes:');
    for (final b in bundles) {
      log('  ${b.name.padRight(20)} ${b.describeSize()}');
    }
  } finally {
    if (workOption == null) work.deleteSync(recursive: true);
  }
}

/// A compiled app.
class _Bundle {
  _Bundle(this.framework, this.compiler, this.dir) : sizes = _sizes(compiler, dir);
  final String framework;
  final String compiler;
  final Directory dir;
  final Map<String, int> sizes;

  String get name => '$framework/$compiler';

  String describeSize() => [
        for (final e in sizes.entries)
          if (!e.key.endsWith('Gzip')) '${e.key} ${_kb(e.value)} (gzip -9: ${_kb(sizes['${e.key}Gzip']!)})',
      ].join(', ');

  static Map<String, int> _sizes(String compiler, Directory dir) {
    final files = switch (compiler) {
      'dart2js' => ['main.dart.js'],
      'dart2wasm' => ['main.wasm', 'main.mjs'],
      // The Angular CLI's output: main.js, plus any lazy chunks.
      _ => [
          for (final f in dir.listSync().whereType<File>())
            if (f.path.endsWith('.js')) f.uri.pathSegments.last,
        ]..sort(),
    };
    return {
      for (final f in files) ...{
        f: File('${dir.path}/$f').lengthSync(),
        '${f}Gzip': GZipCodec(level: 9).encode(File('${dir.path}/$f').readAsBytesSync()).length,
      },
    };
  }
}

String _kb(int bytes) => '${(bytes / 1024).toStringAsFixed(1)} KB';

/// Writes benchmark/angulardart/app as a package for [flavor] and runs its
/// code generation. Returns the package directory.
Future<Directory> _writeAngularDartApp(String dart, Directory root, Directory work, AngularDartFlavor flavor) async {
  final app = Directory('${work.path}/${flavor.package}_runtime');
  if (app.existsSync()) app.deleteSync(recursive: true);
  final template = Directory('${root.path}/benchmark/angulardart/app');
  for (final file in template.listSync(recursive: true).whereType<File>()) {
    final rel = file.path.substring(template.path.length + 1);
    if (!rel.endsWith('.dart')) continue;
    File('${app.path}/$rel')
      ..createSync(recursive: true)
      ..writeAsStringSync(file.readAsStringSync().replaceAll('package:ngdart/', 'package:${flavor.package}/'));
  }
  File('${app.path}/pubspec.yaml').writeAsStringSync(angularDartPubspec('angulardart_bench', flavor, web: true));
  File('${app.path}/build.yaml').writeAsStringSync(angularDartBuildYaml(flavor, buildToSource: true));
  await pubGet(dart, app);
  final r = await Process.run(dart, ['run', 'build_runner', 'build', '--delete-conflicting-outputs'],
      workingDirectory: app.path);
  if (r.exitCode != 0) throw StateError('build_runner failed for ${flavor.package}:\n${r.stdout}\n${r.stderr}');
  return app;
}

Future<String> _uptime() async {
  try {
    return ((await Process.run('uptime', const [])).stdout as String).trim();
  } on ProcessException {
    return 'n/a';
  }
}
