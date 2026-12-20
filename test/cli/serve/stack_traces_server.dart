// An application compiled and served as `ngx serve` does, run in the VM
// (`spawnHybridUri`) for stack_traces_browser_test.dart. Not a test suite
// itself.
import 'dart:io';

import 'package:ngx_next/src/cli/serve/ddc_compiler.dart';
import 'package:ngx_next/src/cli/serve/web_compiler.dart';
import 'package:stream_channel/stream_channel.dart';

const Map<String, String> _app = {
  '.dart_tool/package_config.json': '{"configVersion": 2, "packages": ['
      '{"name": "stack_app", "rootUri": "../", "packageUri": "lib/", "languageVersion": "3.6"}]}',
  'lib/fail.dart': '''
Never fail(String message) {
  throw StateError(message);
}
''',
  // The page is in a frame of the test.
  'web/main.dart': '''
import 'dart:async';
import 'dart:js_interop';
import 'package:stack_app/fail.dart';

@JS('parent.postMessage')
external void post(JSAny message, JSString origin);

void main() {
  postStack();
  // The source map of the SDK loads in the meantime.
  Timer.periodic(const Duration(milliseconds: 50), (_) => postStack());
}

void postStack() {
  try {
    fail('no');
  } catch (e, stack) {
    post('stack:\$stack'.toJS, '*'.toJS);
  }
}
''',
};

Future<void> hybridMain(StreamChannel<Object?> channel) async {
  final root = Directory(Directory.systemTemp.createTempSync('ngx_stack_test').resolveSymbolicLinksSync());
  _app.forEach((path, content) => File('${root.path}/$path')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(content));
  final compiler = DdcCompiler(
    root: root.path,
    entry: '${root.path}/web/main.dart',
    webDir: '${root.path}/web',
    outDir: '${root.path}/.dart_tool/ngx/serve',
    sdk: DartSdk.detect(),
    packagesFile: '${root.path}/.dart_tool/package_config.json',
    sdkCacheDir: File('.dart_tool/ngx/test_ddc_sdk').absolute.path,
  );
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  // Dart forbids the frames of other origins, as the one of the test is.
  server.defaultResponseHeaders.removeAll('x-frame-options');
  try {
    final result = await compiler.start();
    if (!result.success) throw StateError('${result.diagnostics}');
    server.listen((request) async {
      final response = request.response;
      if (request.uri.path == '/') {
        response.headers.contentType = ContentType.html;
        response.write('<!DOCTYPE html><body>'
            '<script>onerror = (message) => parent.postMessage("stack:" + message, "*");</script>'
            '<script src="${compiler.entryUrlPath}"></script></body>');
      } else if (await compiler.asset(request.uri.path) case final asset?) {
        response.headers.set(HttpHeaders.contentTypeHeader, asset.contentType);
        response.add(asset.bytes ?? await asset.file!.readAsBytes());
      } else {
        response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    });
    channel.sink.add(server.port);
    // Until the suite ends.
    await channel.stream.drain<void>();
  } finally {
    await server.close(force: true);
    await compiler.dispose();
    root.deleteSync(recursive: true);
  }
}
