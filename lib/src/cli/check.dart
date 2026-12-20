// `ngx check`: `ngx build`, then the Dart type checker over the package,
// with the diagnostics found in generated code reported at the template
// expression, binding or listener they come from (see template_maps.dart):
// the counterpart of Angular's `ngc` with `strictTemplates`, which
// type-checks the templates and reports at the template.
//
// The type checker is a tool of the Dart SDK run as a subprocess (no
// package dependency):
//
//  * `analyzer` (default): `dart analyze --format=machine` of the package,
//    every library (tests, tools) included, with the analysis cache of the
//    analysis server (`~/.dartServer`), so runs after the first are faster;
//  * `cfe`: the front end of the Dart compilers (the SDK's frontend_server,
//    VM target) over one library importing every generated library, i.e.
//    the templates and the code they reach. No cache, no lints. Libraries
//    only available on the web (`dart:html`, `dart:js_util`) do not exist on
//    the VM target: use the analyzer for code importing them.
import 'dart:convert';
import 'dart:io';

import 'build.dart';
import 'paths.dart';
import 'serve/diagnostics.dart';
import 'serve/frontend_server.dart';
import 'serve/processes.dart';
import 'serve/web_compiler.dart';
import 'template_maps.dart';

/// The type checker of `ngx check`.
enum TypeChecker { analyzer, cfe }

/// Usage of `ngx check` (its own options; the build options of `ngx build`
/// apply too).
const String checkUsage = '''
Usage: ngx check [options]

Builds the package (ngx build), then type-checks it with the Dart SDK and
reports the type errors of templates at the template.

Options:
  --root <dir>              Package root (default: current directory).
  --checker analyzer|cfe    Type checker: dart analyze of the whole package
                            (default), or the Dart front end over the
                            generated libraries and what they import.
  --fatal-warnings          Exit with 1 on warnings too.
  --analysis-cache <dir>    Analysis cache of the analyzer checker (dart analyze
                            --cache; default: the analysis server's).
  --dart-sdk <dir>          Dart SDK to use (default: the one running ngx).
  --no-cache                Do not use the build cache.
  -v, --verbose             Print the type checker's command and timings.
''';

/// Result of [runCheck].
class CheckResult {
  CheckResult(this.diagnostics, {required this.buildElapsed, required this.checkElapsed, required this.exitCode});

  /// Template compiler diagnostics, then the type checker's (mapped).
  final List<Diagnostic> diagnostics;
  final Duration buildElapsed;
  final Duration checkElapsed;
  final int exitCode;

  int get errors => diagnostics.where((d) => d.severity == Severity.error).length;
  int get warnings => diagnostics.where((d) => d.severity == Severity.warning).length;
}

/// Runs `ngx check` with [options] (its `printDiagnostics` should be
/// false: the diagnostics are returned, and printed by [main]).
Future<CheckResult> runCheck(BuildOptions options,
    {TypeChecker checker = TypeChecker.analyzer,
    DartSdk? sdk,
    bool fatalWarnings = false,
    bool verbose = false,
    String? analysisCache}) async {
  final root = normalizePath(options.root.absolute.resolveSymbolicLinksSync());
  final dartSdk = sdk ?? DartSdk.detect();
  final buildWatch = Stopwatch()..start();
  final stats = Builder(options).build();
  buildWatch.stop();
  final templateDiagnostics = <Diagnostic>[
    // Same text as `ngx build` prints (multi-line messages: the lines after
    // the first become the context), as `ngx serve` parses it.
    ...parseNgxOutput(stats.diagnostics.map((d) => '$d\n').join(), root: root),
    for (final d in stats.styleDiagnostics)
      Diagnostic(source: 'ngx', severity: d.isError ? Severity.error : Severity.warning, message: '$d'),
    for (final t in stats.translationDiagnostics)
      Diagnostic(source: 'ngx', severity: t.startsWith('error') ? Severity.error : Severity.warning, message: t),
  ];

  final packages = File(joinPath(root, '.dart_tool/package_config.json'));
  final config = packages.existsSync() ? PackageConfig.load(packages) : null;
  final checkWatch = Stopwatch()..start();
  final List<Diagnostic> dart;
  switch (checker) {
    case TypeChecker.analyzer:
      dart = await _analyze(dartSdk, root, verbose: verbose, cache: analysisCache);
    case TypeChecker.cfe:
      dart = await _frontEnd(dartSdk, root, options.dirs, config, verbose: verbose);
  }
  checkWatch.stop();
  final mapper = TemplateDiagnosticMapper(root,
      resolvePackageUri: config == null ? null : (u) => config.resolve(u.pathSegments.first, u.pathSegments.skip(1).join('/')));
  final mapped = mapper.mapAll(
    [for (final d in dart) if (d.severity != Severity.info) d],
    templateErrors: templateDiagnostics,
  );
  // For the language server: the template type errors in the editor.
  writeTypeDiagnostics(root, mapped);
  final all = [...templateDiagnostics, ...mapped];
  final failed = all.any((d) => d.isError || (fatalWarnings && d.severity == Severity.warning));
  return CheckResult(all, buildElapsed: buildWatch.elapsed, checkElapsed: checkWatch.elapsed, exitCode: failed ? 1 : 0);
}

/// `dart analyze --format=machine` of the package.
Future<List<Diagnostic>> _analyze(DartSdk sdk, String root, {required bool verbose, String? cache}) async {
  final args = ['analyze', '--format=machine', if (cache != null) '--cache=$cache', root];
  if (verbose) stderr.writeln('ngx check: ${sdk.dart} ${args.join(' ')}');
  final r = await runTool(sdk.dart, args, workingDirectory: root);
  final out = '${r.stdout}\n${r.stderr}';
  final diagnostics = parseAnalyzerMachineOutput(out, root: root);
  // 0: no issues; 1-3: infos, warnings, errors were found.
  if (diagnostics.isEmpty && r.exitCode > 3) {
    return [Diagnostic(source: 'analyzer', severity: Severity.error, message: 'dart analyze failed (${r.exitCode}):\n$out'.trim())];
  }
  return diagnostics;
}

/// The front end of the Dart compilers (frontend_server, VM target) over a
/// library importing every generated library of the package.
Future<List<Diagnostic>> _frontEnd(DartSdk sdk, String root, List<String> dirs, PackageConfig? packages,
    {required bool verbose}) async {
  final dir = Directory(joinPath(root, '.dart_tool/ngx/check'))..createSync(recursive: true);
  final generated = [
    for (final d in dirs)
      if (Directory(joinPath(root, d)).existsSync())
        for (final f in Directory(joinPath(root, d)).listSync(recursive: true, followLinks: false))
          if (f is File && f.path.endsWith('.ngx.dart')) normalizePath(f.path),
  ]..sort();
  final entry = File(joinPath(dir.path, 'entry.dart'));
  entry.writeAsStringSync([
    '// Generated by ngx check: every generated library of the package.',
    // Libraries of lib/ by their package URI, as the sources import them
    // (a library imported under two URIs would be two libraries).
    for (var i = 0; i < generated.length; i++)
      "import '${packages?.packageUriFor(generated[i]) ?? Uri.file(generated[i])}' as i$i;",
    'void main() {}',
    '',
  ].join('\n'));
  final args = [
    sdk.snapshot('frontend_server_aot.dart.snapshot'),
    '--sdk-root=${sdk.internal}${Platform.pathSeparator}',
    '--platform=${Uri.file(joinPath(sdk.internal, 'vm_platform_strong.dill'))}',
    '--target=vm',
    '--packages=${joinPath(root, '.dart_tool/package_config.json')}',
    '--output-dill=${joinPath(dir.path, 'entry.dill')}',
    entry.path,
  ];
  if (verbose) stderr.writeln('ngx check: ${sdk.aotRuntime} ${args.join(' ')}');
  final r = await runTool(sdk.aotRuntime, args, workingDirectory: root);
  // The answer of frontend_server's protocol (`result <key>`, the messages,
  // `<key>`, the sources, `<key> <dill> <errors>`): only the messages are
  // diagnostics.
  final parser = FrontendServerOutputParser()..reset(expectSources: true);
  FrontendServerResult? answer;
  for (final line in LineSplitter.split('${r.stdout}')) {
    answer ??= parser.addLine(line);
  }
  final diagnostics = answer == null ? <Diagnostic>[] : parseCfeDiagnostics(answer.output, source: 'cfe', root: root);
  final errors = diagnostics.where((d) => d.isError).length;
  // No answer, no output, or errors it counted that were not parsed: report
  // the failure with everything it printed rather than pass silently.
  if (answer == null || answer.crashed || errors < answer.errorCount || (r.exitCode != 0 && errors == 0)) {
    final out = '${r.stdout}\n${r.stderr}'.trim();
    final counted = answer == null ? 'no answer' : '${answer.errorCount} errors reported, $errors parsed';
    return [
      ...diagnostics,
      Diagnostic(
          source: 'cfe',
          severity: Severity.error,
          message: 'The Dart front end failed (exit code ${r.exitCode}, $counted):\n$out'),
    ];
  }
  return diagnostics;
}
