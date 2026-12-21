// The server of the localized server output (`dart2js-serverI18n`, Angular's server.ts):
// the "ssr.entry" of the `server-i18n` configuration of ngx.json, compiled by
// `ngx build -c production,server-i18n` with the server application
// (lib/main.server.dart) into <out>/server/server. It serves the browser
// output and renders the pages with the engine; the harness sets HOST, PORT
// and NG_ALLOWED_HOSTS and proxies every request but those of the API here.
// (bin/server.dart is the server of the `ssr` variant.) The engine renders
// each locale in its own isolate.
import 'dart:async';
import 'dart:io';

import 'package:ngx_next/ssr_io.dart';

Future<void> main() async {
  // The executable is in <out>/server; the browser output next to it.
  final browserDistFolder = File(Platform.resolvedExecutable).parent.parent.uri.resolve('browser').toFilePath();
  final staticFiles = StaticFiles(browserDistFolder, maxAge: const Duration(days: 365), index: null, redirect: false);
  final engine = AngularIoAppEngine();
  final host = Platform.environment['HOST'] ?? 'localhost';
  final port = int.parse(Platform.environment['PORT'] ?? '4000');
  final server = HttpServer.listenOn(await AngularServerSocket.bind(host, port));
  stdout.writeln('Server listening on http://$host:${server.port}');
  await for (final request in server) {
    unawaited(() async {
      try {
        if (await staticFiles.handle(request)) return;
        final response = await engine.handle(request);
        if (response != null) return await writeResponseToHttpResponse(response, request.response);
        request.response.statusCode = HttpStatus.notFound;
      } catch (e, st) {
        // Express's error handler (`.catch(next)` in server.ts): logged, 500.
        stderr.writeln('SSR failed for ${request.uri}: $e\n$st');
        request.response.statusCode = HttpStatus.internalServerError;
        request.response.write('Internal Server Error');
      }
      await request.response.close();
    }());
  }
}
