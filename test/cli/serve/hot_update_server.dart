// An application served as `ngx serve` does, run in the VM (`spawnHybridUri`)
// for hot_update_browser_test.dart. Not a test suite itself.
//
// Sends the port, then for each [path, content] it gets writes the file and
// rebuilds, as after a change the watcher sees.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/serve/ddc_compiler.dart';
import 'package:ngx_next/src/cli/serve/dev_server.dart';
import 'package:ngx_next/src/cli/serve/ngx_build_step.dart';
import 'package:ngx_next/src/cli/serve/web_compiler.dart';
import 'package:stream_channel/stream_channel.dart';

const Map<String, String> _app = {
  'pubspec.yaml': "name: hot_app\nenvironment:\n  sdk: '>=3.6.0 <4.0.0'\n",
  'web/main.dart': '''
import 'package:hot_app/app.ngx.dart';
import 'package:ngx_next/browser.dart';

void main() => bootstrapApplication(AppNgDef);
''',
  // `page` is another one after a reload. The page is in a frame of the test.
  'web/index.html': '''
<!DOCTYPE html>
<html><head><script>
  var page = String(Math.random());
  setInterval(function () {
    var root = document.querySelector('app-root');
    parent.postMessage('hot:' + JSON.stringify({page: page, text: root ? root.textContent.trim() : ''}), '*');
  }, 50);
  addEventListener('message', function (e) { if (e.data === 'click') document.querySelector('button').click(); });
</script></head>
<body><app-root></app-root><script defer src="main.dart.js"></script></body></html>
''',
};

Future<void> hybridMain(StreamChannel<Object?> channel) async {
  final root = Directory(Directory.systemTemp.createTempSync('ngx_hot_test').resolveSymbolicLinksSync()).path;
  void write(String path, String content) => File('$root/$path')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(content);
  final messages = StreamIterator(channel.stream);
  _app.forEach(write);
  // The first message is the application.
  await messages.moveNext();
  final [String path, String content] = (messages.current! as List).cast<String>();
  write(path, content);

  // The packages of this one, and the application.
  final own = File('.dart_tool/package_config.json').absolute;
  final config = jsonDecode(own.readAsStringSync()) as Map<String, Object?>;
  write(
      '.dart_tool/package_config.json',
      jsonEncode({
        'configVersion': 2,
        'packages': [
          for (final package in (config['packages']! as List).cast<Map<String, Object?>>())
            {...package, 'rootUri': own.uri.resolve(package['rootUri']! as String).toString()},
          {'name': 'hot_app', 'rootUri': '../', 'packageUri': 'lib/', 'languageVersion': '3.6'},
        ],
      }));

  final server = DevServer(
    config: ServeConfig(root: root, webDir: '$root/web', entry: '$root/web/main.dart', host: '127.0.0.1', port: 0),
    buildStep: await IsolateNgxBuildStep.spawn(root: root),
    compiler: DdcCompiler(
      root: root,
      entry: '$root/web/main.dart',
      webDir: '$root/web',
      outDir: '$root/.dart_tool/ngx/serve',
      sdk: DartSdk.detect(),
      packagesFile: '$root/.dart_tool/package_config.json',
      sdkCacheDir: File('.dart_tool/ngx/test_ddc_sdk').absolute.path,
    ),
    logger: const ServeLogger(quiet: true),
    watch: false,
  );
  final client = HttpClient()..autoUncompress = false;
  final front = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  // Dart forbids the frames of other origins, as the one of the test is.
  front.defaultResponseHeaders.removeAll('x-frame-options');
  try {
    final url = await server.start();
    if (server.hasErrors) throw StateError('${server.diagnostics}');
    front.listen((request) async {
      try {
        final upstream = await client.openUrl(request.method, url.resolveUri(request.uri));
        request.headers.forEach((name, values) {
          if (name != 'host') upstream.headers.set(name, values);
        });
        final answer = await upstream.close();
        final response = request.response
          ..bufferOutput = false
          ..statusCode = answer.statusCode;
        answer.headers.forEach((name, values) {
          if (name != 'x-frame-options' && name != 'transfer-encoding') response.headers.set(name, values);
        });
        await answer.cast<List<int>>().pipe(response);
      } on IOException {
        // The page is gone.
      }
    });
    channel.sink.add(front.port);
    while (await messages.moveNext()) {
      final [String path, String content] = (messages.current! as List).cast<String>();
      write(path, content);
      await server.onChanges({'$root/$path'});
      channel.sink.add('${[for (final d in server.diagnostics) d.format()]}');
    }
  } finally {
    client.close(force: true);
    await front.close(force: true);
    await server.close();
    Directory(root).deleteSync(recursive: true);
  }
}
