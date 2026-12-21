// Three-way benchmark: the same app (js-framework-benchmark keyed rows,
// Angular's `tree` and `largetable`) built with Angular 22 (TypeScript,
// `ng build`), ngx_next + dart2js (`ngx build`, `dart compile js -O4`) and
// ngx_next + dartforge (`dartforge-jsprod -O4` over the `ngx build` output),
// measured for production JavaScript size, cold load and runtime in headless
// Chrome over the DevTools Protocol. See benchmark/README.md
// ("Three-way benchmark").
//
//   dart run benchmark/three_way/three_way.dart build
//       [--sides angular,dart2js,dartforge] [--node <dir>] [--dartforge <dartforge-jsprod>]
//       [--allow-stale-dartforge]
//   dart run benchmark/three_way/three_way.dart measure
//       [--sides ...] [--steps size,load,runtime] [--loads 15] [--rounds 3]
//       [--warmup 5] [--iterations 15] [--filter <substring>] [--chrome <path>] [--node <dir>]
//   dart run benchmark/three_way/three_way.dart report
//
// `build` writes the served files of every side to <out>/build/<side>/ and
// <out>/build.json; `measure` writes <out>/results.json and <out>/report.md;
// `report` rewrites report.md from results.json. <out> is
// benchmark/three_way/out (--out). A side that fails to build or to run is
// recorded with its error message, not dropped.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../compiler/synthetic_app.dart' show writePackageConfig;
import '../runtime/browser.dart' show findChrome;
import 'cdp.dart';

const allSides = ['angular', 'dart2js', 'dartforge'];

/// The column titles of the sides.
const sideTitles = {
  'angular': 'Angular 22 (TS)',
  'dart2js': 'ngx_next dart2js',
  'dartforge': 'ngx_next dartforge',
};

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.first.startsWith('-')) {
    stderr.writeln('usage: three_way.dart <build|measure|report> [options] (see the top of the file)');
    exitCode = 64;
    return;
  }
  final command = args.first;
  String? option(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final here = Directory.fromUri(Platform.script.resolve('.'));
  final ngxRoot = Directory.fromUri(Platform.script.resolve('../../'));
  final out = Directory(option('--out') ?? '${here.path}out')..createSync(recursive: true);
  final sides = (option('--sides') ?? allSides.join(',')).split(',');
  for (final s in sides) {
    if (!allSides.contains(s)) throw ArgumentError('Unknown side $s (${allSides.join(', ')})');
  }
  final node = Node(option('--node') ?? Platform.environment['NODE_BIN']);

  switch (command) {
    case 'build':
      await build(
        here: here,
        ngxRoot: ngxRoot,
        out: out,
        sides: sides,
        node: node,
        dartforge: option('--dartforge') ?? Platform.environment['DARTFORGE_JSPROD'],
        allowStaleDartforge: args.contains('--allow-stale-dartforge'),
      );
    case 'measure':
      final chrome = option('--chrome') ?? findChrome();
      if (chrome == null) {
        stderr.writeln('Chrome not found: pass --chrome <path> or set CHROME_EXECUTABLE.');
        exitCode = 2;
        return;
      }
      await measure(
        out: out,
        sides: sides,
        node: node,
        chrome: chrome,
        steps: (option('--steps') ?? 'size,load,runtime').split(','),
        loads: int.parse(option('--loads') ?? '15'),
        rounds: int.parse(option('--rounds') ?? '3'),
        warmup: int.parse(option('--warmup') ?? '5'),
        iterations: int.parse(option('--iterations') ?? '15'),
        filter: option('--filter'),
      );
    case 'report':
      final results = jsonDecode(File('${out.path}/results.json').readAsStringSync()) as Map<String, Object?>;
      File('${out.path}/report.md').writeAsStringSync(renderReport(results));
      stdout.write(renderReport(results));
    default:
      stderr.writeln('Unknown command $command (build, measure or report)');
      exitCode = 64;
  }
}

// --- tools ------------------------------------------------------------------

/// Node.js and npm: from [binDir] when given, else from the PATH. The
/// directory is put first on the PATH of every command run through it.
class Node {
  Node(this.binDir);
  final String? binDir;

  Map<String, String> get environment => {
        'PATH': binDir == null ? Platform.environment['PATH'] ?? '' : '$binDir:${Platform.environment['PATH'] ?? ''}',
        'NG_CLI_ANALYTICS': 'false',
        'NO_UPDATE_NOTIFIER': '1',
        'npm_config_update_notifier': 'false',
        'npm_config_fund': 'false',
        'npm_config_audit': 'false',
      };

  String get node => binDir == null ? 'node' : '$binDir/node';
  String get npm => binDir == null ? 'npm' : '$binDir/npm';

  Future<ProcessResult> run(String executable, List<String> args, {required String workingDirectory}) =>
      Process.run(executable, args, workingDirectory: workingDirectory, environment: environment);

  Future<String?> version() async {
    try {
      final r = await run(node, ['--version'], workingDirectory: Directory.current.path);
      return r.exitCode == 0 ? (r.stdout as String).trim() : null;
    } on ProcessException {
      return null;
    }
  }
}

/// Runs [executable], throwing with its output when it fails; returns the
/// wall time in milliseconds.
Future<int> _run(String executable, List<String> args,
    {required String workingDirectory, Map<String, String>? environment, required void Function(String) log}) async {
  log('  \$ ${[executable, ...args].join(' ')}  (in $workingDirectory)');
  final sw = Stopwatch()..start();
  final r = await Process.run(executable, args, workingDirectory: workingDirectory, environment: environment);
  sw.stop();
  if (r.exitCode != 0) {
    throw StateError('${[executable, ...args].join(' ')} exited with ${r.exitCode}:\n'
        '${_tail('${r.stdout}\n${r.stderr}'.trim(), 60)}');
  }
  return sw.elapsedMilliseconds;
}

String _tail(String text, int lines) {
  final l = text.split('\n');
  return l.length <= lines ? text : '...\n${l.sublist(l.length - lines).join('\n')}';
}

void _copyDir(Directory from, Directory to) {
  if (to.existsSync()) to.deleteSync(recursive: true);
  to.createSync(recursive: true);
  for (final f in from.listSync(recursive: true).whereType<File>()) {
    final rel = f.path.substring(from.path.length + 1);
    f.copySync((File('${to.path}/$rel')..parent.createSync(recursive: true)).path);
  }
}

String _sha256(File file) {
  final r = Process.runSync('shasum', ['-a', '256', file.path]);
  return r.exitCode == 0 ? (r.stdout as String).split(' ').first : 'n/a';
}

String _loadAverage() {
  try {
    final r = Process.runSync('sysctl', ['-n', 'vm.loadavg']);
    if (r.exitCode == 0) return (r.stdout as String).trim();
  } on ProcessException {
    // Not macOS.
  }
  try {
    return File('/proc/loadavg').readAsStringSync().trim();
  } on FileSystemException {
    return 'n/a';
  }
}

// --- build ------------------------------------------------------------------

Future<void> build({
  required Directory here,
  required Directory ngxRoot,
  required Directory out,
  required List<String> sides,
  required Node node,
  required String? dartforge,
  bool allowStaleDartforge = false,
}) async {
  void log(String line) => stdout.writeln(line);
  final buildDir = Directory('${out.path}/build')..createSync(recursive: true);
  final manifestFile = File('${out.path}/build.json');
  final manifest = manifestFile.existsSync()
      ? jsonDecode(manifestFile.readAsStringSync()) as Map<String, Object?>
      : <String, Object?>{};
  final dartSdk = File(Platform.resolvedExecutable).parent.parent.path;
  manifest['dart'] = Platform.version;
  manifest['loadBefore'] = _loadAverage();

  Future<void> side(String name, Future<Map<String, Object?>> Function() body) async {
    log('[$name]');
    try {
      final info = await body();
      manifest[name] = {'ok': true, 'builtAt': DateTime.now().toIso8601String(), ...info};
      log('  ok: ${jsonEncode(info)}');
    } on Object catch (e) {
      manifest[name] = {'ok': false, 'builtAt': DateTime.now().toIso8601String(), 'error': '$e'};
      final target = Directory('${buildDir.path}/$name');
      if (target.existsSync()) target.deleteSync(recursive: true);
      log('  FAILED: $e');
    }
  }

  if (sides.contains('angular')) {
    await side('angular', () async {
      final app = Directory('${here.path}angular_app');
      final nodeVersion = await node.version();
      if (nodeVersion == null) throw StateError('node not found (pass --node <dir> or set NODE_BIN)');
      // npm ci with the lock file (npm install the first time, which writes
      // it); skipped while the installed tree matches the lock file.
      final lock = File('${app.path}/package-lock.json');
      final marker = File('${app.path}/node_modules/.three-way-installed');
      var installMs = 0;
      if (!lock.existsSync()) {
        installMs = await _run(node.npm, ['install', '--no-audit', '--no-fund'],
            workingDirectory: app.path, environment: node.environment, log: log);
      } else if (!marker.existsSync() || marker.readAsStringSync() != lock.readAsStringSync()) {
        installMs = await _run(node.npm, ['ci', '--no-audit', '--no-fund'],
            workingDirectory: app.path, environment: node.environment, log: log);
      }
      marker.writeAsStringSync(lock.readAsStringSync());
      final dist = Directory('${app.path}/dist');
      if (dist.existsSync()) dist.deleteSync(recursive: true);
      final buildMs = await _run(node.node, ['node_modules/@angular/cli/bin/ng.js', 'build'],
          workingDirectory: app.path, environment: node.environment, log: log);
      _copyDir(Directory('${dist.path}/browser'), Directory('${buildDir.path}/angular'));
      String version(String package) =>
          (jsonDecode(File('${app.path}/node_modules/$package/package.json').readAsStringSync())
              as Map<String, Object?>)['version']! as String;
      return {
        'tool': 'ng build (production: @angular/build:application, esbuild)',
        'node': nodeVersion,
        'versions': {
          for (final p in ['@angular/core', '@angular/compiler-cli', '@angular/build', '@angular/cli', 'typescript'])
            p: version(p),
          'esbuild': version('esbuild'),
        },
        'installMs': installMs,
        'buildMs': buildMs,
      };
    });
  }

  final ngxApp = Directory('${here.path}ngx_app');
  final ngxDist = Directory('${ngxApp.path}/dist/three_way_bench/browser');
  var ngxBuilt = false;
  Future<int> ngxBuild() async {
    writePackageConfig(ngxApp, ngxRoot, name: 'three_way_bench');
    final ms = await _run(
        Platform.resolvedExecutable,
        [
          '${ngxRoot.path}bin/ngx.dart',
          'build',
          '--root',
          ngxApp.path,
          '--browser',
          'web/main.dart',
          '--configuration',
          'production',
        ],
        workingDirectory: ngxApp.path,
        log: log);
    ngxBuilt = true;
    return ms;
  }

  if (sides.contains('dart2js')) {
    await side('dart2js', () async {
      final ms = await ngxBuild();
      if (!ngxDist.existsSync()) throw StateError('ngx build wrote no ${ngxDist.path}');
      _copyDir(ngxDist, Directory('${buildDir.path}/dart2js'));
      return {
        'tool': 'ngx build --browser web/main.dart --configuration production '
            '(dart compile js -O4 -Dngx.prod=true --no-source-maps)',
        'buildMs': ms,
      };
    });
  }

  if (sides.contains('dartforge')) {
    await side('dartforge', () async {
      if (dartforge == null) throw StateError('no dartforge-jsprod (pass --dartforge <path> or set DARTFORGE_JSPROD)');
      final binary = File(dartforge);
      if (!binary.existsSync()) throw StateError('$dartforge does not exist');
      // A binary older than the last commit of its checkout measures an old
      // compiler: refuse it unless --allow-stale-dartforge.
      final git = _gitInfo(binary.parent);
      final headDate = DateTime.tryParse(git['gitHeadDate'] as String? ?? '');
      if (headDate != null && binary.lastModifiedSync().isBefore(headDate)) {
        final message = '$dartforge (modified ${binary.lastModifiedSync().toIso8601String()}) is older than the '
            'last commit of its checkout (${git['gitHead']}, ${headDate.toIso8601String()}): rebuild it, or pass '
            '--allow-stale-dartforge';
        if (!allowStaleDartforge) throw StateError(message);
        log('warning: $message');
      }
      final ngxMs = ngxBuilt ? 0 : await ngxBuild();
      if (!ngxDist.existsSync()) throw StateError('ngx build wrote no ${ngxDist.path}');
      // The files of the ngx build output, with dartforge's JavaScript in
      // place of dart2js's (under the same name, so index.html is unchanged).
      final target = Directory('${buildDir.path}/dartforge');
      _copyDir(ngxDist, target);
      final scripts = initialFiles(File('${target.path}/index.html').readAsStringSync());
      if (scripts.length != 1) throw StateError('expected one script in the ngx build index.html, found $scripts');
      for (final f in target.listSync().whereType<File>()) {
        if (f.path.endsWith('.js')) f.deleteSync();
      }
      final ms = await _run(
          binary.path,
          [
            'web/main.dart',
            '-o',
            '${target.path}/${scripts.single}',
            '-O4',
            '-Dngx.prod=true',
            '--packages',
            '.dart_tool/package_config.json',
          ],
          workingDirectory: ngxApp.path,
          environment: {
            'DART_SDK': dartSdk,
            'DARTFORGE_DART_SDK': dartSdk,
            'DARTFORGE_SDK_LIB': '$dartSdk/lib',
          },
          log: log);
      return {
        'tool': 'dartforge-jsprod web/main.dart -O4 -Dngx.prod=true (over the ngx build output)',
        'binary': binary.absolute.path,
        'binaryModified': binary.lastModifiedSync().toIso8601String(),
        'binarySha256': _sha256(binary),
        ...git,
        'buildMs': ms,
        if (ngxMs > 0) 'ngxBuildMs': ngxMs,
      };
    });
  }

  manifest['loadAfter'] = _loadAverage();
  manifestFile.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(manifest));
  log('wrote ${manifestFile.path}');
}

/// The HEAD and the number of changed files of the git checkout holding
/// [dir], if any.
Map<String, Object?> _gitInfo(Directory dir) {
  try {
    final head = Process.runSync('git', ['-C', dir.path, 'rev-parse', 'HEAD']);
    if (head.exitCode != 0) return const {};
    final date = Process.runSync('git', ['-C', dir.path, 'log', '-1', '--format=%cI']);
    final status = Process.runSync('git', ['-C', dir.path, 'status', '--porcelain', '--untracked-files=no']);
    return {
      'gitHead': (head.stdout as String).trim(),
      'gitHeadDate': (date.stdout as String).trim(),
      'gitChangedFiles': (status.stdout as String).trim().split('\n').where((l) => l.isNotEmpty).length,
    };
  } on ProcessException {
    return const {};
  }
}

/// The JavaScript files an index.html loads up front: `<script src>` and
/// `<link rel="modulepreload" href>`, in order.
List<String> initialFiles(String html) {
  final files = <String>[];
  for (final m in RegExp(r'<(script|link)\b([^>]*)>', caseSensitive: false).allMatches(html)) {
    final attrs = m.group(2)!;
    String? attr(String name) =>
        RegExp('\\b$name\\s*=\\s*"([^"]*)"', caseSensitive: false).firstMatch(attrs)?.group(1) ??
        RegExp("\\b$name\\s*=\\s*'([^']*)'", caseSensitive: false).firstMatch(attrs)?.group(1);
    final url = m.group(1)!.toLowerCase() == 'script'
        ? attr('src')
        : (attr('rel') == 'modulepreload' ? attr('href') : null);
    if (url != null && url.endsWith('.js') && !url.contains('://')) files.add(url);
  }
  return files;
}

// --- measure ----------------------------------------------------------------

Future<void> measure({
  required Directory out,
  required List<String> sides,
  required Node node,
  required String chrome,
  required List<String> steps,
  required int loads,
  required int rounds,
  required int warmup,
  required int iterations,
  required String? filter,
}) async {
  void log(String line) => stdout.writeln(line);
  final buildDir = Directory('${out.path}/build');
  final manifest = jsonDecode(File('${out.path}/build.json').readAsStringSync()) as Map<String, Object?>;
  final resultsFile = File('${out.path}/results.json');
  final results = resultsFile.existsSync()
      ? jsonDecode(resultsFile.readAsStringSync()) as Map<String, Object?>
      : <String, Object?>{};
  results['build'] = manifest;
  results['sides'] = sides;
  // The failures of the steps measured again are replaced.
  final failures = (results['failures'] as Map<String, Object?>?) ?? <String, Object?>{};
  failures.removeWhere((key, _) =>
      key.endsWith(' build') ||
      (steps.contains('load') && key.endsWith(' load')) ||
      (steps.contains('runtime') && key.contains(' runtime')));
  results['failures'] = failures;
  // The sides that built.
  final ok = [
    for (final s in sides)
      if ((manifest[s] as Map<String, Object?>?)?['ok'] == true) s
  ];
  for (final s in sides) {
    if (!ok.contains(s)) {
      failures['$s build'] = (manifest[s] as Map<String, Object?>?)?['error'] ?? 'not built';
    }
  }
  void save() {
    resultsFile.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
    File('${out.path}/report.md').writeAsStringSync(renderReport(results));
  }

  if (steps.contains('size')) {
    log('Sizes...');
    final sizes = (results['sizes'] as Map<String, Object?>?) ?? <String, Object?>{};
    results['sizes'] = sizes;
    for (final s in ok) {
      sizes[s] = await measureSizes(Directory('${buildDir.path}/$s'), node);
      log('  $s: ${jsonEncode(sizes[s])}');
    }
    save();
  }

  final server = await StaticServer.start(buildDir);
  final base = 'http://127.0.0.1:${server.port}';
  try {
    if (steps.contains('load')) {
      log('Cold loads ($loads per side, a fresh Chrome and profile each; load average ${_loadAverage()})...');
      for (final s in ok) {
        final dir = Directory('${buildDir.path}/$s');
        final html = File('${dir.path}/index.html').readAsStringSync();
        File('${dir.path}/load.html').writeAsStringSync(injectLoadProbe(html));
      }
      final samples = {for (final s in ok) s: <Map<String, Object?>>[]};
      final loadMeta = <String, Object?>{'loadBefore': _loadAverage(), 'loads': loads};
      // One load thrown away first: the first start of Chrome is slower.
      if (ok.isNotEmpty) await coldLoad(chrome, '$base/${ok.first}/load.html');
      for (var i = 0; i < loads; i++) {
        for (final s in _rotate(ok, i)) {
          try {
            samples[s]!.add(await coldLoad(chrome, '$base/$s/load.html'));
          } on Object catch (e) {
            failures['$s load'] = '$e';
            log('  $s load failed: $e');
          }
        }
        stdout.write('.');
      }
      stdout.writeln();
      loadMeta['loadAfter'] = _loadAverage();
      results['load'] = {
        ...loadMeta,
        for (final s in ok)
          s: {
            for (final key in ['render', 'fcp', 'scriptToRender', 'heapUsed'])
              key: Stats([
                for (final r in samples[s]!)
                  if ((r[key]! as num) >= 0) (r[key]! as num).toDouble()
              ]).toJson(),
          },
      };
      save();
    }

    if (steps.contains('runtime')) {
      log('Runtime ($rounds round(s) of $warmup warm-up + $iterations timed runs per benchmark; '
          'load average ${_loadAverage()})...');
      final script = {for (final s in ok) s: <String, List<double>>{}};
      final total = {for (final s in ok) s: <String, List<double>>{}};
      final meta = <String, Object?>{
        'rounds': rounds,
        'warmup': warmup,
        'iterations': iterations,
        'loadBefore': _loadAverage(),
      };
      List<String>? names;
      for (var round = 0; round < rounds; round++) {
        for (final s in _rotate(ok, round)) {
          final session = await ChromeSession.start(chrome, extraArgs: ['--js-flags=--expose-gc']);
          try {
            meta['chrome'] = await session.version();
            await Future<void>.delayed(const Duration(milliseconds: 500));
            await session.navigateAndWait('$base/$s/index.html', 'window.threeWay');
            final info = (await session.evaluate('threeWay.info()'))! as String;
            final isolated = await session.evaluate('self.crossOriginIsolated');
            meta['userAgent'] = await session.evaluate('navigator.userAgent');
            (meta['pages'] ??= <String, Object?>{}) as Map<String, Object?>;
            (meta['pages']! as Map<String, Object?>)[s] = {'info': info, 'crossOriginIsolated': isolated};
            if (!info.split(' ').contains('prod')) throw StateError('$s runs in dev mode: $info');
            final pageNames = ((await session.evaluate('threeWay.names()'))! as List<Object?>).cast<String>();
            names ??= pageNames;
            if (pageNames.join('|') != names.join('|')) {
              throw StateError('$s has other benchmarks: $pageNames');
            }
            for (final name in pageNames) {
              if (filter != null && !name.contains(filter)) continue;
              try {
                final v = ((await session.evaluate('threeWay.run(${jsonEncode(name)}, $warmup, $iterations)',
                        timeout: const Duration(minutes: 10)))! as List<Object?>)
                    .map((x) => (x! as num).toDouble())
                    .toList();
                (script[s]![name] ??= []).addAll(v.sublist(0, iterations));
                (total[s]![name] ??= []).addAll(v.sublist(iterations));
              } on Object catch (e) {
                failures['$s runtime: $name'] = '$e';
                log('  $s "$name" failed: $e');
              }
            }
            log('  round ${round + 1}: $s done');
          } on Object catch (e) {
            failures['$s runtime'] = '$e';
            log('  $s failed: $e');
          } finally {
            await session.close();
          }
        }
      }
      meta['loadAfter'] = _loadAverage();
      results['runtime'] = {
        ...meta,
        'names': names ?? const <String>[],
        for (final s in ok)
          s: {
            for (final name in script[s]!.keys)
              name: {'script': Stats(script[s]![name]!).toJson(), 'total': Stats(total[s]![name]!).toJson()},
          },
      };
      save();
    }
  } finally {
    await server.close();
  }
  log(renderReport(results));
  log('wrote ${resultsFile.path} and ${out.path}/report.md');
}

List<String> _rotate(List<String> list, int by) =>
    list.isEmpty ? list : [...list.skip(by % list.length), ...list.take(by % list.length)];

/// Raw, gzip -9 and brotli (quality 11) bytes of every .js file of [dir],
/// totalled, and of the files index.html loads up front.
Future<Map<String, Object?>> measureSizes(Directory dir, Node node) async {
  final files = [
    for (final f in dir.listSync(recursive: true).whereType<File>())
      if (f.path.endsWith('.js')) f.path.substring(dir.path.length + 1)
  ]..sort();
  final initial = initialFiles(File('${dir.path}/index.html').readAsStringSync());
  // Brotli is not in dart:io: Node's zlib (the brotli library, quality 11,
  // window 22, text mode with the size hint).
  final r = await node.run(
      node.node,
      [
        '-e',
        'const fs=require("fs"),z=require("zlib");'
            'for(const f of process.argv.slice(1)){const b=fs.readFileSync(f);'
            'console.log(z.brotliCompressSync(b,{params:{[z.constants.BROTLI_PARAM_QUALITY]:11,'
            '[z.constants.BROTLI_PARAM_MODE]:z.constants.BROTLI_MODE_TEXT,'
            '[z.constants.BROTLI_PARAM_SIZE_HINT]:b.length}}).length)}',
        for (final f in files) '${dir.path}/$f',
      ],
      workingDirectory: dir.path);
  if (r.exitCode != 0) throw StateError('brotli (node) failed: ${r.stderr}');
  final brotli = (r.stdout as String).trim().split('\n').map(int.parse).toList();
  final perFile = <String, Object?>{};
  for (var i = 0; i < files.length; i++) {
    final bytes = File('${dir.path}/${files[i]}').readAsBytesSync();
    perFile[files[i]] = {'raw': bytes.length, 'gzip': GZipCodec(level: 9).encode(bytes).length, 'brotli': brotli[i]};
  }
  Map<String, int> sum(Iterable<String> names) => {
        for (final k in ['raw', 'gzip', 'brotli'])
          k: names.fold(0, (a, n) => a + ((perFile[n]! as Map<String, Object?>)[k]! as int)),
      };
  return {
    'files': perFile,
    'initialFiles': initial,
    'initial': sum(initial.where(perFile.containsKey)),
    'total': sum(files),
  };
}

/// [html] with a probe at the start of <head> that records, relative to the
/// navigation start: the first render (the first element child of
/// <js-bench>, seen by a MutationObserver), the first contentful paint and
/// the end of the download of the last initial script. It publishes them as
/// `window.__threeWayLoad`.
String injectLoadProbe(String html) {
  const probe = '''
<script>
(function () {
  var t = {render: null, fcp: null};
  function done() {
    if (t.render == null || t.fcp == null || window.__threeWayLoad) return;
    var s = 0;
    performance.getEntriesByType('resource').forEach(function (e) {
      if (/\\.js(\\?|\$)/.test(e.name) && e.responseEnd > s) s = e.responseEnd;
    });
    window.__threeWayLoad = {render: t.render, fcp: t.fcp, scriptToRender: t.render - s};
  }
  new MutationObserver(function (m, o) {
    var r = document.querySelector('js-bench');
    if (!r || !r.firstElementChild) return;
    o.disconnect();
    t.render = performance.now();
    setTimeout(function () { if (t.fcp == null) { t.fcp = -1; done(); } }, 5000);
    done();
  }).observe(document.documentElement, {childList: true, subtree: true});
  new PerformanceObserver(function (list) {
    list.getEntries().forEach(function (e) {
      if (e.name === 'first-contentful-paint') { t.fcp = e.startTime; done(); }
    });
  }).observe({type: 'paint', buffered: true});
})();
</script>''';
  final head = RegExp(r'<head[^>]*>', caseSensitive: false).firstMatch(html);
  if (head == null) throw StateError('index.html has no <head>');
  return html.replaceRange(head.end, head.end, probe);
}

/// One cold load of [url] in a fresh Chrome (new profile: empty HTTP and
/// code caches). Returns the probe's timings and the JS heap in use after a
/// full GC.
Future<Map<String, Object?>> coldLoad(String chrome, String url) async {
  final session = await ChromeSession.start(chrome);
  try {
    // Lets the new browser finish starting before the navigation.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await session.navigateAndWait(url, 'window.__threeWayLoad');
    final r = Map<String, Object?>.of((await session.evaluate('window.__threeWayLoad'))! as Map<String, Object?>);
    await session.send('HeapProfiler.collectGarbage');
    r['heapUsed'] = (await session.send('Runtime.getHeapUsage'))['usedSize'];
    return r;
  } finally {
    await session.close();
  }
}

/// Median and spread of samples.
class Stats {
  Stats(List<double> samples) : samples = List.of(samples)..sort();
  final List<double> samples;

  double _quantile(double q) {
    if (samples.isEmpty) return double.nan;
    final pos = (samples.length - 1) * q;
    final lo = pos.floor();
    final hi = pos.ceil();
    return samples[lo] + (samples[hi] - samples[lo]) * (pos - lo);
  }

  Map<String, Object?> toJson() => {
        'n': samples.length,
        if (samples.isNotEmpty) ...{
          'median': _quantile(0.5),
          'p25': _quantile(0.25),
          'p75': _quantile(0.75),
          'min': samples.first,
          'max': samples.last,
        },
        'samples': samples,
      };
}

// --- report -----------------------------------------------------------------

String renderReport(Map<String, Object?> results) {
  final b = StringBuffer();
  final sides = ((results['sides'] as List<Object?>?) ?? allSides).cast<String>();
  final build = (results['build'] as Map<String, Object?>?) ?? const {};
  final runtime = results['runtime'] as Map<String, Object?>?;
  final load = results['load'] as Map<String, Object?>?;
  b.writeln('# Three-way benchmark\n');
  b.writeln('## Versions\n');
  final angular = build['angular'] as Map<String, Object?>?;
  if (angular?['versions'] case final Map<String, Object?> v) {
    b.writeln('- Angular: ${v.entries.map((e) => '${e.key} ${e.value}').join(', ')}; Node ${angular!['node']}');
  }
  b.writeln('- Dart: ${build['dart']}');
  if (runtime?['chrome'] != null) b.writeln('- Chrome: ${runtime!['chrome']} (${runtime['userAgent']})');
  final forge = build['dartforge'] as Map<String, Object?>?;
  if (forge != null && forge['ok'] == true) {
    b.writeln('- dartforge-jsprod: ${forge['binary']} (modified ${forge['binaryModified']}, sha256 '
        '${forge['binarySha256']}); checkout HEAD ${forge['gitHead']} (${forge['gitHeadDate']}), '
        '${forge['gitChangedFiles']} changed tracked files');
  }
  for (final s in sides) {
    final m = build[s] as Map<String, Object?>?;
    if (m == null) continue;
    b.writeln('- $s: ${m['ok'] == true ? '${m['tool']}, ${m['buildMs']} ms' : 'BUILD FAILED'}');
  }

  final sizes = results['sizes'] as Map<String, Object?>?;
  if (sizes != null) {
    for (final part in ['initial', 'total']) {
      b.writeln('\n## Size: ${part == 'initial' ? 'initial files' : 'all .js files'} (KB, ratio to Angular)\n');
      b.writeln('| Side | Files | Raw | gzip -9 | brotli 11 |');
      b.writeln('|---|---|---:|---:|---:|');
      Map<String, Object?>? ref(String s) => (sizes[s] as Map<String, Object?>?)?[part] as Map<String, Object?>?;
      for (final s in sides) {
        final m = sizes[s] as Map<String, Object?>?;
        if (m == null) {
          b.writeln('| ${sideTitles[s]} | failed | | | |');
          continue;
        }
        final v = m[part]! as Map<String, Object?>;
        final files = part == 'initial'
            ? (m['initialFiles']! as List<Object?>).join(', ')
            : '${(m['files']! as Map<String, Object?>).length}';
        String cell(String k) {
          final x = v[k]! as int;
          final a = ref('angular')?[k] as int?;
          return '${_kb(x)}${a != null && s != 'angular' ? ' (${_ratio(x / a)})' : ''}';
        }

        b.writeln('| ${sideTitles[s]} | $files | ${cell('raw')} | ${cell('gzip')} | ${cell('brotli')} |');
      }
    }
  }

  if (load != null) {
    b.writeln('\n## Cold load (median of ${load['loads']} loads; p25-p75; ratio to Angular)\n');
    b.writeln('Load average before ${load['loadBefore']}, after ${load['loadAfter']}.\n');
    b.writeln('| Side | Navigation to first render (ms) | Navigation to FCP (ms) | Script downloaded to render (ms) | JS heap after load (KB) |');
    b.writeln('|---|---:|---:|---:|---:|');
    for (final s in sides) {
      final m = load[s] as Map<String, Object?>?;
      if (m == null) {
        b.writeln('| ${sideTitles[s]} | failed | | | |');
        continue;
      }
      String cell(String k, {bool kb = false}) {
        final st = m[k]! as Map<String, Object?>;
        if (st['median'] == null) return 'n/a';
        double f(String q) => (st[q]! as num).toDouble() / (kb ? 1024 : 1);
        final a = ((load['angular'] as Map<String, Object?>?)?[k] as Map<String, Object?>?)?['median'] as num?;
        final ratio = a != null && s != 'angular' ? ' (${_ratio((st['median']! as num) / a)})' : '';
        return '${f('median').toStringAsFixed(kb ? 0 : 1)} [${f('p25').toStringAsFixed(kb ? 0 : 1)}-'
            '${f('p75').toStringAsFixed(kb ? 0 : 1)}]$ratio';
      }

      b.writeln('| ${sideTitles[s]} | ${cell('render')} | ${cell('fcp')} | ${cell('scriptToRender')} | '
          '${cell('heapUsed', kb: true)} |');
    }
  }

  if (runtime != null) {
    final names = (runtime['names']! as List<Object?>).cast<String>();
    for (final kind in ['script', 'total']) {
      b.writeln('\n## Runtime: ${kind == 'script' ? 'script (state change + markForCheck + tick)' : 'total (script + forced style and layout)'}\n');
      b.writeln('Median ms of ${runtime['rounds']} x ${runtime['iterations']} timed runs (after ${runtime['warmup']} '
          'warm-up runs per round), IQR as % of the median, ratio to Angular (< 1 is faster). '
          'Load average before ${runtime['loadBefore']}, after ${runtime['loadAfter']}.\n');
      b.writeln('| Benchmark | ${[for (final s in sides) sideTitles[s]].join(' | ')} |');
      b.writeln('|---|${[for (final _ in sides) '---:'].join('|')}|');
      final logRatios = {for (final s in sides) s: <double>[]};
      for (final name in names) {
        final cells = <String>[];
        final a = (((runtime['angular'] as Map<String, Object?>?)?[name] as Map<String, Object?>?)?[kind]
            as Map<String, Object?>?)?['median'] as num?;
        for (final s in sides) {
          final st = (((runtime[s] as Map<String, Object?>?)?[name] as Map<String, Object?>?)?[kind]
              as Map<String, Object?>?);
          if (st == null || st['median'] == null) {
            cells.add('failed');
            continue;
          }
          final med = (st['median']! as num).toDouble();
          final iqr = med > 0 ? ((st['p75']! as num) - (st['p25']! as num)) / med * 100 : 0;
          var cell = '${med.toStringAsFixed(med < 1 ? 3 : 2)} ±${iqr.toStringAsFixed(0)}%';
          if (a != null && s != 'angular' && a > 0) {
            cell += ' (${_ratio(med / a)})';
            logRatios[s]!.add(math.log(med / a));
          }
          cells.add(cell);
        }
        b.writeln('| $name | ${cells.join(' | ')} |');
      }
      final geo = [
        for (final s in sides)
          s == 'angular'
              ? '1.00x'
              : logRatios[s]!.isEmpty
                  ? 'n/a'
                  : _ratio(math.exp(logRatios[s]!.reduce((x, y) => x + y) / logRatios[s]!.length)),
      ];
      b.writeln('| **geometric mean of the ratios** | ${geo.join(' | ')} |');
    }
    final pages = runtime['pages'] as Map<String, Object?>?;
    if (pages != null) {
      b.writeln('\nPages: ${pages.entries.map((e) => '${e.key}: ${jsonEncode(e.value)}').join('; ')}');
    }
  }

  final failures = (results['failures'] as Map<String, Object?>?) ?? const {};
  if (failures.isNotEmpty) {
    b.writeln('\n## Failures\n');
    for (final e in failures.entries) {
      b.writeln('- **${e.key}**:\n\n```\n${e.value}\n```');
    }
  }
  return b.toString();
}

String _kb(int bytes) => (bytes / 1024).toStringAsFixed(1);

String _ratio(num r) => '${r.toStringAsFixed(2)}x';
