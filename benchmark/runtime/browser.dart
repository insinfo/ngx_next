// Runs the runtime benchmarks in headless Chrome, compiled with dart2js
// and/or dart2wasm (in prod mode: -Dngx.prod=true):
//
//   dart run benchmark/runtime/browser.dart [--compilers dart2js,dart2wasm]
//       [--iterations N] [--warmup N] [--filter <substring>] [--json]
//       [--chrome <path>] [--headful] [--dev]
//
// Compiles benchmark/runtime/web/main.dart, serves it from a local HTTP
// server, opens it in Chrome and waits for the page to POST its results.
// Chrome is found through --chrome, $CHROME_EXECUTABLE or the usual install
// locations.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'suite.dart' show BenchResult, formatResult;

Future<void> main(List<String> args) async {
  String? option(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final compilers = (option('--compilers') ?? 'dart2js,dart2wasm').split(',');
  final iterations = option('--iterations') ?? '15';
  final warmup = option('--warmup') ?? '5';
  final filter = option('--filter');
  final json = args.contains('--json');
  final prod = !args.contains('--dev');
  final chrome = option('--chrome') ?? findChrome();
  if (chrome == null) {
    stderr.writeln('Chrome not found: pass --chrome <path> or set CHROME_EXECUTABLE.');
    exitCode = 2;
    return;
  }

  final root = packageRoot();
  final out = Directory.systemTemp.createTempSync('ngx_bench_web_');
  final reports = <Map<String, Object?>>[];
  try {
    for (final compiler in compilers) {
      final dir = Directory('${out.path}/$compiler')..createSync();
      if (!json) stdout.writeln('Compiling with $compiler...');
      final sw = Stopwatch()..start();
      await compile(compiler, root, dir, prod: prod);
      if (!json) stdout.writeln('  done in ${sw.elapsedMilliseconds} ms');
      final report = await runInChrome(chrome, dir, compiler, {
        'compiler': compiler,
        'iterations': iterations,
        'warmup': warmup,
        if (filter != null) 'filter': filter,
      }, headless: !args.contains('--headful'));
      reports.add(report);
      if (json) continue;
      final error = report['error'];
      if (error != null) {
        stderr.writeln('$compiler failed: $error');
        exitCode = 1;
        continue;
      }
      stdout.writeln('ngx_next runtime benchmarks: $compiler, DOM renderer, ${report['mode']} mode');
      stdout.writeln('  ${report['userAgent']}');
      for (final r in (report['results']! as List<Object?>).cast<Map<String, Object?>>()) {
        stdout.writeln(formatResult(
            BenchResult(r['name']! as String, [for (final s in r['samples']! as List<Object?>) (s! as num).toDouble()])));
      }
    }
    if (json) stdout.writeln(jsonEncode(reports));
  } finally {
    out.deleteSync(recursive: true);
  }
}

/// The package root (two levels above this script).
Directory packageRoot() => Directory.fromUri(Platform.script.resolve('../../'));

String? findChrome() {
  final env = Platform.environment['CHROME_EXECUTABLE'];
  if (env != null && env.isNotEmpty) return env;
  final candidates = Platform.isMacOS
      ? [
          '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
          '/Applications/Chromium.app/Contents/MacOS/Chromium',
        ]
      : Platform.isWindows
          ? [
              r'C:\Program Files\Google\Chrome\Application\chrome.exe',
              r'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe',
            ]
          : ['/usr/bin/google-chrome', '/usr/bin/google-chrome-stable', '/usr/bin/chromium', '/usr/bin/chromium-browser'];
  for (final c in candidates) {
    if (File(c).existsSync()) return c;
  }
  return null;
}

/// Compiles [entry] (relative to [root], the package to compile in) with
/// [compiler] into [out], next to an `index.html` that loads it.
Future<void> compile(String compiler, Directory root, Directory out,
    {required bool prod, String entry = 'benchmark/runtime/web/main.dart'}) async {
  final defines = [if (prod) '-Dngx.prod=true'];
  final List<String> command;
  final String page;
  switch (compiler) {
    case 'dart2js':
      command = ['compile', 'js', '-O4', ...defines, '-o', '${out.path}/main.dart.js', entry];
      page = '<script defer src="main.dart.js"></script>';
    case 'dart2wasm':
      command = ['compile', 'wasm', ...defines, '-o', '${out.path}/main.wasm', entry];
      page = '''
<script type="module">
  import {compileStreaming} from './main.mjs';
  const app = await compileStreaming(fetch('main.wasm'));
  const instance = await app.instantiate({});
  instance.invokeMain();
</script>''';
    default:
      throw ArgumentError('Unknown compiler $compiler (expected dart2js or dart2wasm)');
  }
  final result = await Process.run(Platform.resolvedExecutable, command, workingDirectory: root.path);
  if (result.exitCode != 0) {
    throw StateError('$compiler failed:\n${result.stdout}\n${result.stderr}');
  }
  File('${out.path}/index.html').writeAsStringSync('<!DOCTYPE html>\n<html><head><meta charset="utf-8">'
      '<title>ngx_next runtime benchmarks</title></head><body>\n$page\n</body></html>\n');
}

const _contentTypes = {
  'html': 'text/html; charset=utf-8',
  'js': 'text/javascript',
  'mjs': 'text/javascript',
  'wasm': 'application/wasm',
  'map': 'application/json',
};

/// Serves [dir], opens `index.html?<query>` in Chrome and returns the JSON
/// the page POSTs to `/results`.
Future<Map<String, Object?>> runInChrome(String chrome, Directory dir, String compiler, Map<String, String> query,
    {required bool headless}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final results = Completer<Map<String, Object?>>();
  server.listen((request) async {
    final path = request.uri.path == '/' ? '/index.html' : request.uri.path;
    if (request.method == 'POST' && path == '/results') {
      final body = await utf8.decoder.bind(request).join();
      request.response.statusCode = 204;
      await request.response.close();
      if (!results.isCompleted) results.complete(jsonDecode(body) as Map<String, Object?>);
      return;
    }
    final file = File('${dir.path}${Uri.decodeComponent(path)}');
    if (path.contains('..') || !file.existsSync()) {
      request.response.statusCode = 404;
      await request.response.close();
      return;
    }
    final type = _contentTypes[path.split('.').last];
    if (type != null) request.response.headers.set(HttpHeaders.contentTypeHeader, type);
    await request.response.addStream(file.openRead());
    await request.response.close();
  });
  final profile = Directory.systemTemp.createTempSync('ngx_bench_chrome_');
  final url = Uri(scheme: 'http', host: '127.0.0.1', port: server.port, path: '/index.html', queryParameters: query);
  final process = await Process.start(chrome, [
    if (headless) '--headless=new',
    '--user-data-dir=${profile.path}',
    '--no-first-run',
    '--no-default-browser-check',
    '--disable-extensions',
    '--disable-background-timer-throttling',
    '--disable-renderer-backgrounding',
    '--disable-backgrounding-occluded-windows',
    url.toString(),
  ]);
  // Chrome's own logging is not part of the report.
  process.stdout.drain<void>();
  process.stderr.drain<void>();
  try {
    return await results.future.timeout(const Duration(minutes: 15));
  } finally {
    process.kill();
    await process.exitCode;
    await server.close(force: true);
    try {
      profile.deleteSync(recursive: true);
    } on FileSystemException {
      // Chrome may still hold files of its profile for a moment.
    }
  }
}
