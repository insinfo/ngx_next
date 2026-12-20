// Entry point of `ngx language-server`.
import 'dart:async';
import 'dart:io';

import 'options.dart';
import 'project_manager.dart';
import 'server.dart';
import 'stdin_reader.dart';

export 'options.dart' show languageServerUsage, LanguageServerOptions;
export 'project_manager.dart' show LanguageServiceFactory;
export 'server.dart' show NgxLanguageServer;

/// Runs the language server on stdin/stdout until the client sends `exit`
/// (or closes stdin). Returns the process exit code.
Future<int> runLanguageServer(List<String> args, {LanguageServiceFactory? serviceFactory}) async {
  final LanguageServerOptions options;
  try {
    options = LanguageServerOptions.parse(args);
  } on FormatException catch (e) {
    stderr.write('${e.message}\n\n$languageServerUsage');
    return 64;
  }
  if (options.help) {
    stdout.write(languageServerUsage);
    return 0;
  }
  final input = Platform.isWindows ? backgroundStdin() : stdin;
  final server = NgxLanguageServer(input: input, output: stdout, options: options, serviceFactory: serviceFactory);
  // stdout carries the protocol: a stray print() would corrupt it.
  return runZoned(
    server.run,
    zoneSpecification: ZoneSpecification(print: (self, parent, zone, line) => stderr.writeln(line)),
  );
}
