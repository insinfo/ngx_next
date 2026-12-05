// A CORS-enabled HTTP server run in the VM (`spawnHybridUri`) for
// browser_backend_test.dart. Not a test suite itself.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:stream_channel/stream_channel.dart';

Future<void> hybridMain(StreamChannel<Object?> channel) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final res = request.response;
    final origin = request.headers.value('origin');
    if (origin != null) {
      res.headers
        ..set('Access-Control-Allow-Origin', origin)
        ..set('Access-Control-Allow-Credentials', 'true')
        ..set('Access-Control-Allow-Methods', 'GET, POST, PUT, PATCH, DELETE, OPTIONS')
        ..set('Access-Control-Allow-Headers', 'content-type, x-custom')
        ..set('Access-Control-Expose-Headers', 'x-custom');
    }
    if (request.method == 'OPTIONS') {
      res.statusCode = 204;
      await res.close();
      return;
    }
    final body = await request.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
    switch (request.uri.path) {
      case '/json':
        res.headers
          ..contentType = ContentType.json
          ..set('x-custom', 'custom-value');
        res.write(jsonEncode({'hello': 'world'}));
      case '/text':
        res.headers.contentType = ContentType.text;
        res.write('plain text');
      case '/bytes':
        res.headers.contentType = ContentType.binary;
        res.add([1, 2, 3, 4]);
      case '/echo':
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({
          'method': request.method,
          'contentType': request.headers.value('content-type'),
          'body': utf8.decode(body, allowMalformed: true),
          'length': body.length,
        }));
      case '/error':
        res.statusCode = 404;
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({'message': 'missing'}));
      case '/chunked':
        res.headers.contentType = ContentType.text;
        res.bufferOutput = false;
        res.write('first,');
        await res.flush();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        res.write('second');
      case '/slow':
        await Future<void>.delayed(const Duration(milliseconds: 500));
        res.write('late');
      case '/jsonp':
        res.headers.contentType = ContentType('application', 'javascript');
        res.write('${request.uri.queryParameters['callback']}({"jsonp":true});');
      default:
        res.statusCode = 500;
    }
    await res.close();
  });
  channel.sink.add(server.port);
  await channel.stream.isEmpty;
  await server.close(force: true);
}
