// Runtime benchmarks on the Dart VM with the server renderer (the DOM of
// package:ngx_next/server.dart).
//
//   dart run -Dngx.prod=true benchmark/runtime/vm.dart [--iterations N]
//       [--warmup N] [--filter <substring>] [--json]
//
// Without -Dngx.prod=true the framework runs in dev mode (debug data,
// checkNoChanges passes), as `dart run` of an app does.
import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/server.dart';

import 'suite.dart';

class VmPlatform extends BenchPlatform {
  @override
  String get name => 'vm';

  @override
  Future<ApplicationRef> createApp() =>
      bootstrapServerApplication(parseDocument('<!DOCTYPE html><html><head></head><body></body></html>'));

  @override
  Object createHost(ApplicationRef app, String tag) {
    final doc = app.injector.get<Object>(DOCUMENT) as SDocument;
    final host = SElement(tag);
    doc.body.appendChild(host);
    return host;
  }

  @override
  void removeHost(ApplicationRef app, Object host) => (host as SElement).remove();
}

Future<void> main(List<String> args) async {
  int intArg(String name, int fallback) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? int.parse(args[i + 1]) : fallback;
  }

  final filterIdx = args.indexOf('--filter');
  final filter = filterIdx >= 0 && filterIdx + 1 < args.length ? args[filterIdx + 1] : null;
  final json = args.contains('--json');
  const prod = bool.fromEnvironment('ngx.prod');
  if (!json) {
    stdout.writeln('ngx_next runtime benchmarks: VM, server renderer, ${prod ? 'prod' : 'dev'} mode '
        '(Dart ${Platform.version.split(' ').first})');
  }
  final results = await runSuite(VmPlatform(),
      warmup: intArg('--warmup', 5),
      iterations: intArg('--iterations', 15),
      filter: filter,
      log: json ? null : stdout.writeln);
  if (json) {
    stdout.writeln(jsonEncode({
      'platform': 'vm',
      'mode': prod ? 'prod' : 'dev',
      'results': [for (final r in results) r.toJson()],
    }));
  }
}
