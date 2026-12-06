// Server-side rendering for the e2e harness (`--mode ssr`): renders every
// GET request with hydration annotations. The harness sets PORT and
// INDEX_HTML (the page shell with the client scripts) and proxies page
// requests here.
import 'dart:io';

import 'package:e2e_showcase/app.ngx.dart';
import 'package:e2e_showcase/config.dart';
import 'package:ngx_next/server.dart';

Future<void> main() async {
  final document = File(Platform.environment['INDEX_HTML'] ?? 'web/index.html').readAsStringSync();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, int.parse(Platform.environment['PORT'] ?? '0'));
  stdout.writeln('listening on ${server.port}');
  server.listen((request) async {
    final response = request.response;
    try {
      final origin = request.headers.value('x-e2e-origin') ?? 'http://127.0.0.1:${server.port}';
      final html = await renderApplication(AppNgDef,
          document: document,
          url: '$origin${request.uri}',
          allowedHosts: const ['127.0.0.1'],
          providers: [...appProviders, provideClientHydration([withEventReplay()])]).timeout(const Duration(seconds: 20));
      response.headers.contentType = ContentType.html;
      response.write(html);
    } catch (e, st) {
      stderr.writeln('SSR failed for ${request.uri}: $e\n$st');
      response.statusCode = HttpStatus.internalServerError;
      response.write('SSR failed: $e');
    }
    await response.close();
  });
}
