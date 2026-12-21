import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:playwright/playwright.dart';

import 'angular.dart';
import 'app_spec.dart';
import 'build.dart';
import 'chrome.dart';
import 'image_diff.dart';
import 'line_diff.dart';
import 'page_scripts.dart';
import 'server.dart';
import 'ui.dart';

class RunOptions {
  RunOptions({
    required this.e2eRoot,
    required this.apps,
    required this.variants,
    this.updateGoldens = false,
    this.angular = false,
    this.chrome,
    this.headful = false,
    this.tolerance = 0.001,
    this.angularTolerance = 0.02,
    this.workDir,
    this.flowFilter,
  });

  final Directory e2eRoot;
  final List<AppSpec> apps;
  final List<Variant> variants;

  /// Rewrites the goldens from the reference variant (dart2js prod).
  final bool updateGoldens;

  /// Also builds and runs the Angular reference apps (needs node and npm).
  final bool angular;
  final String? chrome;
  final bool headful;

  /// Largest differing-pixel ratio accepted against a golden.
  final double tolerance;

  /// Largest differing-pixel ratio reported as "same" against Angular.
  final double angularTolerance;

  /// Where the Angular reference apps are installed and built (outside the
  /// repository; default: a folder in the system temp directory).
  final Directory? workDir;
  final String? flowFilter;

  Directory get outDir => Directory('${e2eRoot.path}/out');
  Directory get goldensDir => Directory('${e2eRoot.path}/goldens');
}

/// The result of one flow in one variant (or in the Angular app).
class FlowResult {
  FlowResult(this.app, this.target, this.flow);
  final String app;

  /// A variant name, or `angular`.
  final String target;
  final String flow;
  final List<String> failures = [];
  final List<String> notes = [];
  final Map<String, String> stepStatus = {};

  bool get ok => failures.isEmpty;

  Map<String, Object?> toJson() =>
      {'app': app, 'target': target, 'flow': flow, 'ok': ok, 'failures': failures, 'notes': notes, 'steps': stepStatus};
}

class BuildInfo {
  BuildInfo(this.app, this.target, this.elapsed, this.bytes, [this.error]);
  final String app;
  final String target;
  final Duration elapsed;
  final int bytes;
  final String? error;
  Map<String, Object?> toJson() =>
      {'app': app, 'target': target, 'ms': elapsed.inMilliseconds, 'bytes': bytes, if (error != null) 'error': error};
}

class Report {
  final List<FlowResult> flows = [];
  final List<BuildInfo> builds = [];

  bool get ok => flows.every((f) => f.ok) && builds.every((b) => b.error == null);
}

/// Console text of ngx_next and Angular errors and warnings. Both write
/// them with `console.error` / `console.warn` (see
/// `test/common/util/browser_console_test.dart`); log messages are matched
/// too, for errors an app prints.
final _errorLike = RegExp(r'(^|\s)(ERROR|WARNING|Error|Exception|Uncaught|NG0\d{3})\b|NG0\d{3}');

class Runner {
  Runner(this.options);
  final RunOptions options;
  final report = Report();
  late final Playwright _pw;
  late final Browser _browser;

  void log(String s) => stdout.writeln(s);

  Future<Report> run() async {
    _pw = await Playwright.create();
    final chrome = findChrome(options.chrome);
    _browser = await _pw.chromium.launch(
      headless: !options.headful,
      executablePath: chrome,
      args: reproducibleRenderingFlags,
    );
    log('Chrome: ${chrome ?? 'Playwright Chromium'} (${await _browser.version()})');
    try {
      for (final app in options.apps) {
        await _runApp(app);
      }
    } finally {
      await _browser.close();
    }
    _writeReport();
    return report;
  }

  Directory _appDir(AppSpec app) => Directory('${options.e2eRoot.path}/apps/${app.name}');

  Future<void> _runApp(AppSpec app) async {
    log('\n== ${app.name}');
    final dir = _appDir(app);
    await pubGet(dir);
    final ngx = await ngxBuild(repoRoot(options.e2eRoot), dir, extraArgs: app.ngxBuildArgs);
    final summary = ngx.output.split('\n').lastWhere((l) => l.startsWith('ngx:'), orElse: () => '');
    log('  ngx build: ${ngx.elapsed.inMilliseconds} ms — $summary');
    if (ngx.output.contains('warning:') || ngx.output.contains('error:')) log('  ngx build output:\n${ngx.output}');

    // Snapshots of the reference variant, by flow/step: the other variants
    // and Angular are compared with them.
    final reference = <String, Snapshot>{};
    final variants = [
      for (final v in Variant.all)
        if (options.variants.contains(v) &&
            (app.variants == null || app.variants!.contains(v)) &&
            (v.mode != Mode.ssg || app.ssg) &&
            (v.mode != Mode.server || app.server) &&
            (v.mode != Mode.serverI18n || app.serverI18n))
          v,
    ];
    // The reference variant runs first, even when not selected, if others
    // or Angular need it.
    if (!variants.contains(Variant.reference)) variants.insert(0, Variant.reference);
    variants.sort((a, b) => a == Variant.reference ? -1 : (b == Variant.reference ? 1 : 0));
    for (final variant in variants) {
      await _runVariant(app, variant, reference);
    }
    if (options.angular && app.angularRef) await _runAngular(app, reference);
  }

  Future<void> _runVariant(AppSpec app, Variant variant, Map<String, Snapshot> reference) async {
    final out = Directory('${options.outDir.path}/${app.name}/${variant.name}');
    final CompileResult compiled;
    try {
      compiled = await compileApp(_appDir(app), variant, Directory('${out.path}/www'),
          defines: app.defines, repo: repoRoot(options.e2eRoot), ngxBuildArgs: app.ngxBuildArgs);
    } catch (e) {
      report.builds.add(BuildInfo(app.name, variant.name, Duration.zero, 0, '$e'));
      log('  ${variant.name}: BUILD FAILED\n$e');
      return;
    }
    report.builds.add(BuildInfo(app.name, variant.name, compiled.elapsed, compiled.bytes));
    log('  ${variant.name}: compiled in ${compiled.elapsed.inMilliseconds} ms, ${(compiled.bytes / 1024).round()} KiB');
    SsrProcess? ssr;
    if (variant.mode == Mode.ssr) {
      ssr = await SsrProcess.start(_appDir(app), File('${compiled.dir.path}/index.html'), defines: app.defines);
    }
    ServerExecutable? executable;
    if (variant.mode == Mode.server || variant.mode == Mode.serverI18n) {
      try {
        executable = await ServerExecutable.start(compiled.dir.parent);
      } catch (e) {
        report.builds.add(BuildInfo(app.name, variant.name, compiled.elapsed, compiled.bytes, '$e'));
        log('  ${variant.name}: SERVER FAILED\n$e');
        return;
      }
    }
    final server = await AppServer.start(compiled.dir, ssrPort: ssr?.port, serverPort: executable?.port);
    try {
      for (final flow in app.flows) {
        if (flow.modes != null && !flow.modes!.contains(variant.mode)) continue;
        if (flow.modes == null && variant.mode == Mode.serverI18n) continue;
        if (options.flowFilter != null && !flow.name.contains(options.flowFilter!)) continue;
        final result = FlowResult(app.name, variant.name, flow.name);
        report.flows.add(result);
        server.api = app.api?.call();
        final hydrated =
            variant.mode == Mode.ssr ||
            variant.mode == Mode.server ||
            variant.mode == Mode.serverI18n ||
            (variant.mode == Mode.ssg && flow.prerendered);
        final ui = await _newUi(server, framework: 'ngx', hydration: hydrated);
        try {
          await flow.run(FlowContext(ui, variant: variant, requests: () => List.of(server.requests)));
        } catch (e) {
          result.failures.add('flow: $e');
          await _failureScreenshot(ui, '${out.path}/${flow.name}');
        }
        await _checkConsole(app, ui, result);
        if (hydrated) await _checkHydration(app, ui, result);
        for (final s in ui.snapshots) {
          _checkSnapshot(app, variant, flow, s, result, reference, out);
        }
        await ui.page.context().close();
        server.requests.clear();
        server.serverRequests.clear();
        log('    ${result.ok ? 'ok  ' : 'FAIL'} ${flow.name}${result.ok ? '' : '\n      ${result.failures.join('\n      ')}'}');
      }
    } finally {
      await server.close();
      if (ssr != null) {
        await ssr.stop();
        final serverLog = ssr.log.toString();
        if (serverLog.contains('SSR failed')) {
          report.flows.add(FlowResult(app.name, variant.name, 'ssr-server')..failures.add(serverLog));
        }
      }
      if (executable != null) {
        await executable.stop();
        // The errors of the engine (`ERROR: ...`) and of rendering (`SSR
        // failed`, logged by the app's server).
        final serverLog = executable.log.toString();
        if (RegExp(r'ERROR|WARNING|SSR failed|Unhandled exception').hasMatch(serverLog)) {
          report.flows.add(FlowResult(app.name, variant.name, 'server-executable')..failures.add(serverLog));
        }
      }
    }
  }

  Future<Ui> _newUi(AppServer server, {required String framework, bool hydration = false}) async {
    final context = await _browser.newContext(
      viewport: (width: 1000, height: 800),
      deviceScaleFactor: 1,
      locale: 'en-US',
      timezoneId: 'UTC',
      colorScheme: 'light',
    );
    final page = await context.newPage();
    final ui = Ui(page, server.origin, framework: framework, hydration: hydration);
    page.onConsole.listen((m) => ui.console.add('[${m.type()}] ${m.text()}'));
    page.onPageError.listen((e) => ui.console.add('[pageerror] $e'));
    if (hydration) await page.addInitScript(hydrationProbeInitScript);
    return ui;
  }

  Future<void> _failureScreenshot(Ui ui, String base) async {
    try {
      final png = await ui.page.screenshot(fullPage: true, timeout: const Duration(seconds: 10));
      File('$base.failure.png')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(png);
      final dom = await ui.page.evaluate(domSnapshotScript) as String;
      File('$base.failure.dom.txt').writeAsStringSync(dom);
    } catch (_) {
      // The page may be gone.
    }
  }

  Future<void> _checkConsole(AppSpec app, Ui ui, FlowResult result) async {
    for (final line in ui.console) {
      final type = line.substring(1, line.indexOf(']'));
      final bad = type == 'error' || type == 'warning' || type == 'pageerror' || _errorLike.hasMatch(line);
      if (!bad) continue;
      if (app.expectedConsole.any((r) => r.hasMatch(line))) continue;
      result.failures.add('console: $line');
    }
  }

  Future<void> _checkHydration(AppSpec app, Ui ui, FlowResult result) async {
    final r = ui.hydrationReport;
    if (r == null) return;
    if (r['error'] != null) {
      result.failures.add('hydration: ${r['error']}');
      return;
    }
    final detached = (r['detached'] as List<Object?>).cast<String>();
    final added = [
      for (final n in (r['added'] as List<Object?>).cast<String>())
        if (!app.hydrationAllowedNew.any((p) => p.hasMatch(n))) n,
    ];
    if (detached.isNotEmpty) result.failures.add('hydration: ${detached.length} server nodes re-created: ${detached.take(12).join(' ')}');
    if (added.isNotEmpty) result.failures.add('hydration: ${added.length} nodes created by the client: ${added.take(12).join(' ')}');
    if (r['nghLeft'] != 0) result.failures.add('hydration: ${r['nghLeft']} ngh attributes left');
    result.notes.add('hydration: ${r['server']} server nodes (${r['skipped']} in ngSkipHydration subtrees), ${detached.length} re-created, ${added.length} added');
  }

  void _checkSnapshot(AppSpec app, Variant variant, Flow flow, Snapshot s, FlowResult result,
      Map<String, Snapshot> reference, Directory out) {
    final key = '${flow.name}/${s.name}';
    final base = '${out.path}/${flow.name}/${s.name}';
    File('$base.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(s.png);
    File('$base.dom.txt').writeAsStringSync('${s.dom}\n');
    final golden = File('${options.goldensDir.path}/${app.name}/$key.png');
    final goldenDom = File('${options.goldensDir.path}/${app.name}/$key.dom.txt');
    final status = <String>[];
    if (variant == Variant.reference) {
      reference[key] = s;
      if (options.updateGoldens) {
        golden.parent.createSync(recursive: true);
        golden.writeAsBytesSync(s.png);
        goldenDom.writeAsStringSync('${s.dom}\n');
        status.add('golden updated');
      }
    }
    if (golden.existsSync() && !(variant == Variant.reference && options.updateGoldens)) {
      final diff = comparePng(golden.readAsBytesSync(), s.png);
      final known = app.knownVariantDifferences
          .where((k) => k.mode == variant.mode && k.step.hasMatch(key) && diff.ratio <= k.maxRatio)
          .firstOrNull;
      if (known != null && diff.ratio > options.tolerance) {
        result.notes.add('$key: ${known.bug ? 'KNOWN BUG' : 'known difference'} (${diff.percent}): ${known.reason}');
        if (diff.diffPng != null) File('$base.diff.png').writeAsBytesSync(diff.diffPng!);
      } else if (diff.ratio > options.tolerance) {
        result.failures.add('$key: screenshot differs from the golden: $diff (see $base.diff.png)');
        if (diff.diffPng != null) File('$base.diff.png').writeAsBytesSync(diff.diffPng!);
      }
      status.add('golden ${diff.percent}');
    } else if (!golden.existsSync()) {
      result.failures.add('$key: no golden (run with --update-goldens)');
    }
    if (goldenDom.existsSync()) {
      final d = lineDiff(goldenDom.readAsStringSync().trimRight().split('\n'), s.dom.split('\n'));
      if (d.isNotEmpty) {
        File('$base.dom.diff').writeAsStringSync('${d.join('\n')}\n');
        result.failures.add('$key: DOM differs from the golden (see $base.dom.diff):\n${d.take(20).join('\n')}');
      }
    }
    final ref = reference[key];
    if (variant != Variant.reference && ref != null) {
      final d = lineDiff(ref.dom.split('\n'), s.dom.split('\n'));
      if (d.isNotEmpty && !goldenDom.existsSync()) {
        result.failures.add('$key: DOM differs from ${Variant.reference.name}:\n${d.take(20).join('\n')}');
      }
    }
    result.stepStatus[key] = status.join(', ');
  }

  Future<void> _runAngular(AppSpec app, Map<String, Snapshot> reference) async {
    final out = Directory('${options.outDir.path}/${app.name}/angular');
    final work = options.workDir ?? Directory('${Directory.systemTemp.path}/ngx_e2e_angular');
    final AngularBuild build;
    try {
      build = await buildAngularRef(options.e2eRoot, app.name, work, log: log);
    } catch (e) {
      report.builds.add(BuildInfo(app.name, 'angular', Duration.zero, 0, '$e'));
      log('  angular: BUILD FAILED\n$e');
      return;
    }
    report.builds.add(BuildInfo(app.name, 'angular', build.elapsed, build.bytes));
    log('  angular ${build.version}: built in ${build.elapsed.inMilliseconds} ms, ${(build.bytes / 1024).round()} KiB');
    final server = await AppServer.start(build.dir);
    try {
      for (final flow in app.flows) {
        if (!flow.angular) continue;
        if (flow.modes != null && !flow.modes!.contains(Mode.prod)) continue;
        if (options.flowFilter != null && !flow.name.contains(options.flowFilter!)) continue;
        final result = FlowResult(app.name, 'angular', flow.name);
        report.flows.add(result);
        server.api = app.api?.call();
        final ui = await _newUi(server, framework: 'angular');
        try {
          await flow.run(FlowContext(ui, variant: null, requests: () => List.of(server.requests)));
        } catch (e) {
          result.failures.add('flow: $e');
          await _failureScreenshot(ui, '${out.path}/${flow.name}');
        }
        await _checkConsole(app, ui, result);
        for (final s in ui.snapshots) {
          final key = '${flow.name}/${s.name}';
          final base = '${out.path}/${flow.name}/${s.name}';
          File('$base.png')
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(s.png);
          File('$base.dom.txt').writeAsStringSync('${s.dom}\n');
          final ref = reference[key];
          if (ref == null) {
            result.failures.add('$key: no ngx_next snapshot to compare with');
            continue;
          }
          final known = <String>{};
          final d = lineDiff(ref.dom.split('\n'), s.dom.split('\n'));
          final unexplained = <String>[];
          for (final line in d) {
            if (line == '@@' || line.startsWith(' ')) continue;
            final k = app.knownAngularDifferences
                .where((k) => k.step.hasMatch(key) && k.line.hasMatch(line.substring(1)))
                .firstOrNull;
            if (k != null) {
              known.add('${k.bug ? 'KNOWN BUG: ' : ''}${k.reason}');
            } else {
              unexplained.add(line);
            }
          }
          if (d.isNotEmpty) File('$base.dom.diff').writeAsStringSync('--- ngx_next ${Variant.reference.name}\n+++ angular\n${d.join('\n')}\n');
          final px = comparePng(ref.png, s.png);
          if (px.diffPng != null) File('$base.diff.png').writeAsBytesSync(px.diffPng!);
          final dom = d.isEmpty ? 'DOM identical' : (unexplained.isEmpty ? 'DOM: known differences only' : 'DOM: ${unexplained.length} unexplained lines');
          result.stepStatus[key] = '$dom; pixels ${px.percent}${known.isEmpty ? '' : '; known: ${known.join(' / ')}'}';
          if (unexplained.isNotEmpty) {
            result.failures.add('$key: DOM differs from ngx_next (see $base.dom.diff):\n${d.take(30).join('\n')}');
          }
          if (px.ratio > options.angularTolerance) {
            result.failures.add('$key: screenshot differs from ngx_next: $px (see $base.diff.png)');
          }
        }
        await ui.page.context().close();
        log('    ${result.ok ? 'ok  ' : 'FAIL'} angular ${flow.name}${result.ok ? '' : '\n      ${result.failures.join('\n      ')}'}');
      }
    } finally {
      await server.close();
    }
  }

  void _writeReport() {
    options.outDir.createSync(recursive: true);
    File('${options.outDir.path}/report.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
      'builds': [for (final b in report.builds) b.toJson()],
      'flows': [for (final f in report.flows) f.toJson()],
    }));
    final md = StringBuffer('# e2e report\n\n| app | target | build | size |\n|---|---|---|---|\n');
    for (final b in report.builds) {
      md.writeln('| ${b.app} | ${b.target} | ${b.error == null ? '${b.elapsed.inMilliseconds} ms' : 'FAILED'} | ${(b.bytes / 1024).round()} KiB |');
    }
    md.writeln('\n| app | target | flow | result | steps |\n|---|---|---|---|---|');
    for (final f in report.flows) {
      md.writeln('| ${f.app} | ${f.target} | ${f.flow} | ${f.ok ? 'ok' : 'FAIL'} | '
          '${[...f.stepStatus.entries.map((e) => '${e.key}: ${e.value}'), ...f.notes].join('<br>')} |');
    }
    final failures = report.flows.where((f) => !f.ok).toList();
    if (failures.isNotEmpty) {
      md.writeln('\n## Failures\n');
      for (final f in failures) {
        md.writeln('### ${f.app} ${f.target} ${f.flow}\n\n```\n${f.failures.join('\n')}\n```\n');
      }
    }
    File('${options.outDir.path}/report.md').writeAsStringSync(md.toString());
    final passed = report.flows.where((f) => f.ok).length;
    log('\n${report.ok ? 'PASSED' : 'FAILED'}: $passed/${report.flows.length} flows'
        '${report.builds.any((b) => b.error != null) ? ', ${report.builds.where((b) => b.error != null).length} builds failed' : ''}'
        ' (report: ${options.outDir.path}/report.md)');
  }
}
