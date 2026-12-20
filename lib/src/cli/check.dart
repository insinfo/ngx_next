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
  final templateDiagnostics = _templateDiagnostics(stats, root);
  final config = _packageConfig(root);
  final checkWatch = Stopwatch()..start();
  final List<Diagnostic> dart;
  switch (checker) {
    case TypeChecker.analyzer:
      dart = await _analyze(dartSdk, root, verbose: verbose, cache: analysisCache);
    case TypeChecker.cfe:
      dart = await _frontEnd(dartSdk, root, options.dirs, config, verbose: verbose);
  }
  checkWatch.stop();
  final mapper = _mapper(root, config);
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

/// The diagnostics of the build [stats].
List<Diagnostic> _templateDiagnostics(BuildStats stats, String root) => [
      // Same text as `ngx build` prints (multi-line messages: the lines after
      // the first become the context), as `ngx serve` parses it.
      ...parseNgxOutput(stats.diagnostics.map((d) => '$d\n').join(), root: root),
      for (final d in stats.styleDiagnostics)
        Diagnostic(source: 'ngx', severity: d.isError ? Severity.error : Severity.warning, message: '$d'),
      for (final t in stats.translationDiagnostics)
        Diagnostic(source: 'ngx', severity: t.startsWith('error') ? Severity.error : Severity.warning, message: t),
    ];

PackageConfig? _packageConfig(String root) {
  final packages = File(joinPath(root, '.dart_tool/package_config.json'));
  return packages.existsSync() ? PackageConfig.load(packages) : null;
}

TemplateDiagnosticMapper _mapper(String root, PackageConfig? config) => TemplateDiagnosticMapper(root,
    resolvePackageUri: config == null ? null : (u) => config.resolve(u.pathSegments.first, u.pathSegments.skip(1).join('/')));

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

/// The library importing every generated library of [dirs], written to
/// `<name>.dart` in the directory of the check, and whether it changed.
({String path, bool changed}) _writeEntry(String root, List<String> dirs, PackageConfig? packages, String name) {
  final dir = Directory(joinPath(root, '.dart_tool/ngx/check'))..createSync(recursive: true);
  final generated = [
    for (final d in dirs)
      if (Directory(joinPath(root, d)).existsSync())
        for (final f in Directory(joinPath(root, d)).listSync(recursive: true, followLinks: false))
          if (f is File && f.path.endsWith('.ngx.dart')) normalizePath(f.path),
  ]..sort();
  final text = [
    '// Generated by ngx check: every generated library of the package.',
    // Libraries of lib/ by their package URI, as the sources import them
    // (a library imported under two URIs would be two libraries).
    for (var i = 0; i < generated.length; i++)
      "import '${packages?.packageUriFor(generated[i]) ?? Uri.file(generated[i])}' as i$i;",
    'void main() {}',
    '',
  ].join('\n');
  final entry = File(joinPath(dir.path, '$name.dart'));
  final changed = !entry.existsSync() || entry.readAsStringSync() != text;
  if (changed) entry.writeAsStringSync(text);
  return (path: entry.path, changed: changed);
}

/// The options of frontend_server checking the entry [name].
List<String> _frontEndOptions(DartSdk sdk, String root, String name) => [
      '--sdk-root=${sdk.internal}${Platform.pathSeparator}',
      '--platform=${Uri.file(joinPath(sdk.internal, 'vm_platform_strong.dill'))}',
      '--target=vm',
      '--packages=${joinPath(root, '.dart_tool/package_config.json')}',
      '--output-dill=${joinPath(root, '.dart_tool/ngx/check/$name.dill')}',
    ];

/// The type checker of `ngx watch --check`: the Dart front end, kept running
/// so a check only compiles what a rebuild changed.
class ResidentChecker {
  ResidentChecker(BuildOptions options, {DartSdk? sdk, this.verbose = false})
      : root = normalizePath(options.root.absolute.resolveSymbolicLinksSync()),
        _dirs = options.dirs,
        _sdk = sdk ?? DartSdk.detect();

  static const String _entry = 'watch_entry';

  final String root;
  final bool verbose;
  final List<String> _dirs;
  final DartSdk _sdk;
  late final PackageConfig? _packages = _packageConfig(root);
  late final TemplateDiagnosticMapper _templates = _mapper(root, _packages);
  FrontendServerClient? _client;

  /// Whether the compiler has a state to recompile from.
  bool _accepted = false;

  /// What changed since that state.
  final Set<String> _invalidated = {};
  Future<void> _last = Future<void>.value();

  /// The type errors after the build [stats] of [changedPaths] (empty for the
  /// first one), located in the templates where they come from them. The
  /// diagnostics of the build itself are not repeated.
  Future<CheckResult> check(BuildStats stats, [Set<String> changedPaths = const {}]) {
    for (final path in [...changedPaths, ...stats.writtenPaths, ...stats.deletedPaths]) {
      if (path.endsWith('.dart')) _invalidate(path);
    }
    final result = _last.then((_) => _check(stats));
    _last = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  void _invalidate(String path) {
    final file = normalizePath(isAbsolutePath(path) ? path : joinPath(root, path));
    _invalidated.add('${Uri.file(file)}');
    if (_packages?.packageUriFor(file) case final uri?) _invalidated.add('$uri');
  }

  Future<CheckResult> _check(BuildStats stats) async {
    final watch = Stopwatch()..start();
    final entry = _writeEntry(root, _dirs, _packages, _entry);
    if (entry.changed) _invalidate(entry.path);
    final uri = '${Uri.file(entry.path)}';
    // What is sent now; a change during the compilation stays for the next.
    final sent = {..._invalidated};
    final FrontendServerResult answer;
    var client = _client;
    if (client == null) {
      final args = [..._frontEndOptions(_sdk, root, _entry), '--incremental', '--no-print-incremental-dependencies'];
      if (verbose) stderr.writeln('ngx watch: ${_sdk.aotRuntime} ${args.join(' ')}');
      client = _client = await FrontendServerClient.start(
          aotRuntime: _sdk.aotRuntime,
          snapshot: _sdk.snapshot('frontend_server_aot.dart.snapshot'),
          args: args,
          workingDirectory: root);
      _accepted = false;
      answer = await client.compile(uri);
    } else {
      answer = await client.recompile(uri, sent);
    }
    final found = parseCfeDiagnostics(answer.output, source: 'cfe', root: root);
    final errors = found.where((d) => d.isError).length;
    if (answer.crashed || errors < answer.errorCount) {
      found.add(Diagnostic(
          source: 'cfe',
          severity: Severity.error,
          message: 'The Dart front end failed (${answer.errorCount} errors reported, $errors parsed):\n'
                  '${answer.output}\n${client.stderrTail}'
              .trim()));
    }
    if (answer.crashed) {
      // The next check starts another one.
      _client = null;
      await client.quit();
    } else if (answer.errorCount > 0 && _accepted) {
      // Back to the last good state: the changes are sent again.
      await client.reject();
    } else {
      // A first compilation with errors too: there is no state before it.
      await client.accept();
      _accepted = true;
      _invalidated.removeAll(sent);
    }
    final mapped = _templates.mapAll(
      [for (final d in found) if (d.severity != Severity.info) d],
      templateErrors: _templateDiagnostics(stats, root),
    );
    writeTypeDiagnostics(root, mapped);
    return CheckResult(mapped,
        buildElapsed: stats.elapsed, checkElapsed: watch.elapsed, exitCode: mapped.any((d) => d.isError) ? 1 : 0);
  }

  /// Stops the compiler.
  Future<void> close() async {
    await _last;
    final client = _client;
    _client = null;
    await client?.quit();
  }
}

/// The front end of the Dart compilers (frontend_server, VM target) over a
/// library importing every generated library of the package.
Future<List<Diagnostic>> _frontEnd(DartSdk sdk, String root, List<String> dirs, PackageConfig? packages,
    {required bool verbose}) async {
  final entry = _writeEntry(root, dirs, packages, 'entry').path;
  final args = [sdk.snapshot('frontend_server_aot.dart.snapshot'), ..._frontEndOptions(sdk, root, 'entry'), entry];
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
