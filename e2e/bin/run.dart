// Browser end-to-end and visual verification of ngx_next (see README.md).
//
//   dart run e2e/bin/run.dart [--app <name>[,<name>...]] [--compiler dart2js|dart2wasm]
//       [--mode prod|dev|ssr|ssg|server|serverI18n] [--flow <substring>] [--update-goldens] [--angular]
//       [--chrome <path>] [--headful] [--work-dir <dir>] [--tolerance <ratio>]
//
// From the repository root (or `dart run bin/run.dart` from e2e/; paths are
// resolved from this script). Exits with 1 when a flow or a build failed.
import 'dart:io';

import 'package:ngx_e2e/apps.dart';
import 'package:ngx_e2e/src/build.dart';
import 'package:ngx_e2e/src/runner.dart';

const usage = r'''
Usage: dart run e2e/bin/run.dart [options]   (or bin/run.dart from e2e/)

  --app <names>        Apps to run, comma separated (default: all: ${appNames})
  --compiler <names>   dart2js, dart2wasm (default: both)
  --mode <names>       prod, dev, ssr, ssg, server, serverI18n (default: all)
  --flow <substring>   Only the flows whose name contains it
  --update-goldens     Rewrite the goldens from the dart2js prod run
  --angular            Also build the Angular reference apps and compare (needs node and npm)
  --work-dir <dir>     Where the Angular apps are installed and built (default: system temp)
  --chrome <path>      Chrome binary (default: $CHROME_EXECUTABLE or the usual install locations)
  --headful            Show the browser
  --tolerance <ratio>  Largest differing-pixel ratio against a golden (default 0.001)
''';

Future<void> main(List<String> args) async {
  if (args.contains('-h') || args.contains('--help')) {
    stdout.write(usage.replaceAll(r'${appNames}', allApps.map((a) => a.name).join(',')));
    return;
  }
  String? option(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final appNames = option('--app')?.split(',');
  final apps = appNames == null ? allApps : [for (final n in appNames) allApps.firstWhere((a) => a.name == n, orElse: () => throw ArgumentError('unknown app $n'))];
  final compilers = option('--compiler')?.split(',').map((c) => Compiler.values.byName(c)).toSet() ?? Compiler.values.toSet();
  final modes = option('--mode')?.split(',').map((m) => Mode.values.byName(m)).toSet() ?? Mode.values.toSet();
  final e2eRoot = Directory.fromUri(Platform.script.resolve('..'));
  final runner = Runner(RunOptions(
    e2eRoot: Directory(e2eRoot.path.endsWith('/') ? e2eRoot.path.substring(0, e2eRoot.path.length - 1) : e2eRoot.path),
    apps: apps,
    variants: [for (final v in Variant.all) if (compilers.contains(v.compiler) && modes.contains(v.mode)) v],
    updateGoldens: args.contains('--update-goldens'),
    angular: args.contains('--angular'),
    chrome: option('--chrome'),
    headful: args.contains('--headful'),
    workDir: option('--work-dir') == null ? null : Directory(option('--work-dir')!),
    tolerance: double.tryParse(option('--tolerance') ?? '') ?? 0.001,
    flowFilter: option('--flow'),
  ));
  final report = await runner.run();
  exit(report.ok ? 0 : 1);
}
