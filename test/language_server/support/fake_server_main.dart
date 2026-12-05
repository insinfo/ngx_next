// `ngx language-server` with fake language services, for process tests.
import 'dart:io';

import 'package:ngx_next/src/language_server/language_server.dart';

import 'fake_language_service.dart';

Future<void> main(List<String> args) async {
  final code = await runLanguageServer(args, serviceFactory: FakeNgxLanguageService.new);
  await Future.wait([stdout.flush(), stderr.flush()]);
  exit(code);
}
