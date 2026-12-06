// benchmark/runtime/web/main.dart for classic AngularDart: runs the suite in
// the page opened by benchmark/angulardart/runtime_bench.dart and POSTs the
// results as JSON to `/results`.
//
//   index.html?compiler=dart2js&iterations=15&warmup=5[&filter=...]
import 'dart:convert';
import 'dart:js_interop';

import 'package:angulardart_bench/suite.dart';
import 'package:web/web.dart' as web;

Future<void> main() async {
  final params = Uri.parse(web.window.location.href).queryParameters;
  final compiler = params['compiler'] ?? 'unknown';
  final log = web.document.createElement('pre');
  web.document.body!.appendChild(log);
  void writeLine(String line) => log.textContent = '${log.textContent}$line\n';

  // AngularDart's dev mode is tied to assertions, which dart2js -O4 drops.
  var devMode = false;
  assert(devMode = true);
  final mode = devMode ? 'dev' : 'prod';
  writeLine('AngularDart runtime benchmarks: $compiler, $mode mode');
  Object report;
  try {
    final results = await runSuite(
        warmup: int.parse(params['warmup'] ?? '5'),
        iterations: int.parse(params['iterations'] ?? '15'),
        filter: params['filter'],
        log: writeLine);
    report = {
      'platform': compiler,
      'mode': mode,
      'userAgent': web.window.navigator.userAgent,
      'results': [for (final r in results) r.toJson()],
    };
  } catch (e, st) {
    writeLine('$e\n$st');
    report = {'platform': compiler, 'error': '$e\n$st'};
  }
  await web.window.fetch('/results'.toJS, web.RequestInit(method: 'POST', body: jsonEncode(report).toJS)).toDart;
}
