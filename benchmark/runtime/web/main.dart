// Runtime benchmarks in the browser with the DOM renderer. Compiled with
// dart2js or dart2wasm and run in Chrome by benchmark/runtime/browser.dart,
// which serves this page and receives the results:
//
//   index.html?compiler=dart2js&iterations=15&warmup=5[&filter=...]
//
// The results are shown in the page and POSTed as JSON to `/results`.
import 'dart:convert';
import 'dart:js_interop';

import 'package:ngx_next/browser.dart';
import 'package:ngx_next/core.dart';
import 'package:web/web.dart' as web;

import '../suite.dart';

class BrowserPlatform extends BenchPlatform {
  BrowserPlatform(this.name);

  @override
  final String name;

  @override
  Future<ApplicationRef> createApp() => createApplication();

  @override
  Object createHost(ApplicationRef app, String tag) => web.document.body!.appendChild(web.document.createElement(tag));

  @override
  void removeHost(ApplicationRef app, Object host) => (host as web.Element).remove();
}

Future<void> main() async {
  final params = Uri.parse(web.window.location.href).queryParameters;
  final compiler = params['compiler'] ?? 'unknown';
  final log = web.document.createElement('pre');
  web.document.body!.appendChild(log);
  void writeLine(String line) => log.textContent = '${log.textContent}$line\n';

  const prod = bool.fromEnvironment('ngx.prod');
  writeLine('ngx_next runtime benchmarks: $compiler, DOM renderer, ${prod ? 'prod' : 'dev'} mode');
  Object report;
  try {
    final results = await runSuite(BrowserPlatform(compiler),
        warmup: int.parse(params['warmup'] ?? '5'),
        iterations: int.parse(params['iterations'] ?? '15'),
        filter: params['filter'],
        log: writeLine);
    report = {
      'platform': compiler,
      'mode': prod ? 'prod' : 'dev',
      'userAgent': web.window.navigator.userAgent,
      'results': [for (final r in results) r.toJson()],
    };
  } catch (e, st) {
    writeLine('$e\n$st');
    report = {'platform': compiler, 'error': '$e\n$st'};
  }
  await web.window
      .fetch('/results'.toJS, web.RequestInit(method: 'POST', body: jsonEncode(report).toJS))
      .toDart;
}
