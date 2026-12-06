// Which tool catches which template error: the synthetic app of the
// compiler benchmark (20 components) with one error injected at a time into
// component 1, checked by
//
// * ngx_next: `ngx build`, then `dart analyze` and `dart compile js` (the
//   Dart tools alone: they report in the generated code), `ngx serve` with
//   DDC and with dart2js, and `ngx check` (both report the Dart diagnostics
//   of generated code at the template, with the template maps of the
//   build);
// * Angular 22: `ngc -p tsconfig.json` (`strict`, `strictTemplates`);
// * ngdart 8: `build_runner build` (generated files written to the source
//   tree), then `dart analyze` and `dart compile js`.
//
//   dart run benchmark/angulardart/error_matrix.dart [--frameworks ngx_next,angular,ngdart]
//       [--work-dir <dir>] [--only <error id>,...]
//
// Angular needs `node` and `npm` on the PATH (installs in the work
// directory, never in the repository); it is skipped otherwise. Prints one
// table row per error: for each tool, `error` (the build fails or the tool
// reports an error), `warning`, or `-` (not detected), with the file and
// line of the first error.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../compiler/synthetic_app.dart';
import 'angular_ts.dart';
import 'compiler_bench.dart' show pubGet;

/// One injected error: [description], and the replacement of [from] by
/// [to] in component 1 (the Dart class of ngx_next, the TypeScript class of
/// Angular, the AngularDart class of ngdart).
class InjectedError {
  const InjectedError(this.id, this.description,
      {required this.ngx, required this.ts, required this.ngdart});
  final String id;
  final String description;
  final (String from, String to) ngx;
  final (String from, String to) ts;
  final (String from, String to) ngdart;
}

const List<InjectedError> injectedErrors = [
  InjectedError('syntax', 'template syntax error in an expression (`{{ title( }}`)',
      ngx: ('<footer>', '<footer>{{ title( }}'),
      ts: ('<footer>', '<footer>{{ title( }}'),
      ngdart: ('<footer>', '<footer>{{ title( }}')),
  InjectedError('unknown-member', 'unknown member of the component (`{{ missingMember() }}`)',
      ngx: ('<footer>', '<footer>{{ missingMember() }}'),
      ts: ('<footer>', '<footer>{{ missingMember() }}'),
      ngdart: ('<footer>', '<footer>{{ missingMember }}')),
  InjectedError('local-member', 'unknown property of a `@for` item (`{{ item.missing }}`)',
      ngx: ('{{ i + 1 }}.', '{{ item.missing }} {{ i + 1 }}.'),
      ts: ('{{ i + 1 }}.', '{{ item.missing }} {{ i + 1 }}.'),
      ngdart: ('{{ i + 1 }}.', '{{ item.missing }} {{ i + 1 }}.')),
  InjectedError('operand-type', 'wrong operand type (`{{ title() - 1 }}`, a string minus a number)',
      ngx: ('<footer>', '<footer>{{ title() - 1 }}'),
      ts: ('<footer>', '<footer>{{ title() - 1 }}'),
      ngdart: ('<footer>', '<footer>{{ title - 1 }}')),
  InjectedError('nullable', 'member access on a nullable value (`{{ list().nativeElement }}`)',
      ngx: ('<footer>', '<footer>{{ list().nativeElement }}'),
      ts: ('<footer>', '<footer>{{ list().nativeElement }}'),
      ngdart: ('<footer>', '<footer>{{ list.id }}')),
  InjectedError('input-type', 'wrong type bound to a component input (`[title]="42"`, a String input)',
      ngx: ('[title]="title() + \'/0\'"', '[title]="42"'),
      ts: ('[title]="title() + \'/0\'"', '[title]="42"'),
      ngdart: ('[title]="title + \'/0\'"', '[title]="42"')),
  InjectedError('unknown-input', 'unknown input of a child component (`<app-cmp-4 [nope]="1">`)',
      ngx: ('<app-cmp-4 ', '<app-cmp-4 [nope]="1" '),
      ts: ('<app-cmp-4 ', '<app-cmp-4 [nope]="1" '),
      ngdart: ('<app-cmp-4 ', '<app-cmp-4 [nope]="1" ')),
  InjectedError('unknown-dom-property', 'unknown DOM property (`<footer [fooBar]="1">`)',
      ngx: ('<footer>', '<footer [fooBar]="1">'),
      ts: ('<footer>', '<footer [fooBar]="1">'),
      ngdart: ('<footer>', '<footer [fooBar]="1">')),
  InjectedError('unknown-element', 'unknown element (`<app-missing>`)',
      ngx: ('<footer>', '<footer><app-missing></app-missing>'),
      ts: ('<footer>', '<footer><app-missing></app-missing>'),
      ngdart: ('<footer>', '<footer><app-missing></app-missing>')),
  InjectedError('event-type', r'wrong `$event` type for a handler (`(picked)="search($event)"`, an Item to a String)',
      ngx: (r'(picked)="select($event)"', r'(picked)="search($event)"'),
      ts: (r'(picked)="select($event)"', r'(picked)="search($event)"'),
      ngdart: (r'(picked)="select($event)"', r'(picked)="search($event)"')),
  InjectedError('arity', 'wrong number of arguments in a handler (`(click)="toggle(1)"`)',
      ngx: ('(click)="toggle()"', '(click)="toggle(1)"'),
      ts: ('(click)="toggle()"', '(click)="toggle(1)"'),
      ngdart: ('(click)="toggle()"', '(click)="toggle(1)"')),
  InjectedError('unknown-pipe', "unknown pipe (`{{ title() | nope }}`)",
      ngx: ('<footer>', '<footer>{{ title() | nope }}'),
      ts: ('<footer>', '<footer>{{ title() | nope }}'),
      ngdart: ('<footer>', r'<footer>{{ $pipe.nope(title) }}')),
  InjectedError('pipe-argument', "wrong pipe argument type (`{{ title() | truncate:'x' }}`, an int parameter)",
      ngx: ('<footer>', "<footer>{{ title() | truncate:'x' }}"),
      ts: ('<footer>', "<footer>{{ title() | truncate:'x' }}"),
      ngdart: ('<footer>', r"<footer>{{ $pipe.truncate(title, 'x') }}")),
  InjectedError('class-type', "type error in the component class, outside the template (`int bad = 'x'`)",
      ngx: ('  void toggle()', "  int bad = 'x';\n\n  void toggle()"),
      ts: ('  toggle() {', "  bad: number = 'x';\n\n  toggle() {"),
      ngdart: ('  void toggle()', "  int bad = 'x';\n\n  void toggle()")),
];

/// The components of the app: component 1 renders 4, 5 and 6.
const int _size = 20;

Future<void> main(List<String> args) async {
  String? option(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final frameworks = (option('--frameworks') ?? 'ngx_next,angular,ngdart').split(',');
  final only = option('--only')?.split(',').toSet();
  final errors = [for (final e in injectedErrors) if (only == null || only.contains(e.id)) e];
  final root = Directory.fromUri(Platform.script.resolve('../../'));
  final workOption = option('--work-dir');
  final work = workOption != null
      ? (Directory(workOption)..createSync(recursive: true))
      : Directory.systemTemp.createTempSync('ngx_error_matrix_');
  final dart = Platform.resolvedExecutable;

  // results[error id][tool] = 'error' | 'warning' | '-'.
  final results = <String, Map<String, String>>{for (final e in errors) e.id: {}};
  final tools = <String>[];
  try {
    if (frameworks.contains('ngx_next')) {
      final app = Directory('${work.path}/ngx_next_matrix');
      if (app.existsSync()) app.deleteSync(recursive: true);
      writeDartApp(app, _size, root);
      final ngx = [dart, 'run', '${root.path}/bin/ngx.dart'];
      tools.addAll([
        'ngx build',
        'ngx: dart analyze',
        'ngx: dart compile js',
        'ngx serve (DDC)',
        'ngx serve (dart2js)',
        'ngx check',
        'ngx check --checker cfe',
      ]);
      final baseline = await _ngxChecks(ngx, dart, app);
      if (baseline.values.any((v) => v.startsWith('error'))) throw StateError('The ngx_next app has errors before injection: $baseline');
      for (final e in errors) {
        results[e.id]!.addAll(
            await _withEdit(File(dartComponentPath(app, 1)), e.ngx, () => _ngxChecks(ngx, dart, app), dartFile: true));
        stdout.writeln('ngx_next ${e.id}: ${results[e.id]}');
      }
    }
    if (frameworks.contains('angular')) {
      if (await nodeVersion() == null) {
        stdout.writeln('angular: skipped (node and npm must be on the PATH)');
      } else {
        final ngWork = Directory('${work.path}/angular')..createSync(recursive: true);
        await npmInstall(ngWork, angularPackageJson('angular-error-matrix'));
        final app = Directory('${ngWork.path}/matrix');
        if (app.existsSync()) app.deleteSync(recursive: true);
        writeAngularApp(app, _size, angularVersion: angularMajor);
        final ngc = ngcEntryPoint(ngWork);
        tools.add('ngc -p');
        Future<Map<String, String>> check() async {
          final r = await Process.run('node', [ngc, '-p', '${app.path}/tsconfig.json'], workingDirectory: app.path);
          final out = '${r.stdout}\n${r.stderr}';
          return {'ngc -p': r.exitCode != 0 || out.contains('error') ? 'error' : (out.contains('warning') ? 'warning' : '-')};
        }

        final baseline = await check();
        if (baseline['ngc -p'] != '-') throw StateError('The Angular app has errors before injection');
        for (final e in errors) {
          results[e.id]!.addAll(await _withEdit(File(tsComponentPath(app, 1)), e.ts, check));
          stdout.writeln('angular ${e.id}: ${results[e.id]}');
        }
      }
    }
    if (frameworks.contains('ngdart')) {
      final app = Directory('${work.path}/ngdart_matrix');
      if (app.existsSync()) app.deleteSync(recursive: true);
      writeAngularDartApp(app, _size, AngularDartFlavor.ngdart, buildToSource: true);
      await pubGet(dart, app);
      tools.addAll(['build_runner build', 'ngdart: dart analyze', 'ngdart: dart compile js']);
      Future<Map<String, String>> check() async {
        final b = await Process.run(dart, ['run', 'build_runner', 'build', '--delete-conflicting-outputs'],
            workingDirectory: app.path);
        final out = '${b.stdout}\n${b.stderr}';
        final build = b.exitCode != 0 || out.contains('[SEVERE]')
            ? 'error'
            : (out.contains('[WARNING]') ? 'warning' : '-');
        return {
          'build_runner build': build,
          'ngdart: dart analyze': await _analyze(dart, app),
          'ngdart: dart compile js': await _dart2js(dart, app),
        };
      }

      final baseline = await check();
      if (baseline.values.any((v) => v.startsWith('error'))) throw StateError('The ngdart app has errors before injection: $baseline');
      for (final e in errors) {
        results[e.id]!.addAll(await _withEdit(File(dartComponentPath(app, 1)), e.ngdart, check, dartFile: true));
        stdout.writeln('ngdart ${e.id}: ${results[e.id]}');
        // Back to a clean build, so a failed build does not leak into the
        // next error's results.
        final clean = await check();
        if (clean.values.any((v) => v.startsWith('error'))) throw StateError('The ngdart app did not recover: $clean');
      }
    }
    stdout.writeln('\n| Error | ${tools.join(' | ')} |');
    stdout.writeln('|---|${[for (final _ in tools) '---'].join('|')}|');
    for (final e in errors) {
      stdout.writeln('| ${e.description} | ${[for (final t in tools) results[e.id]![t] ?? 'n/a'].join(' | ')} |');
    }
  } finally {
    if (workOption == null) work.deleteSync(recursive: true);
  }
}

/// Applies [edit] to [file], runs [check] and restores the file. In the
/// Dart files, templates are raw-less string literals, so `$` is escaped.
Future<Map<String, String>> _withEdit(File file, (String, String) edit, Future<Map<String, String>> Function() check,
    {bool dartFile = false}) async {
  String escape(String s) => dartFile ? s.replaceAll(r'$', r'\$') : s;
  final from = escape(edit.$1);
  final original = file.readAsStringSync();
  final i = original.indexOf(from);
  if (i < 0) throw StateError('"$from" not found in ${file.path}');
  file.writeAsStringSync(original.replaceRange(i, i + from.length, escape(edit.$2)));
  try {
    return await check();
  } finally {
    file.writeAsStringSync(original);
  }
}

Future<Map<String, String>> _ngxChecks(List<String> ngx, String dart, Directory app) async {
  final b = await Process.run(ngx.first, [...ngx.skip(1), 'build', '--no-cache', '--root', app.path]);
  final out = '${b.stdout}\n${b.stderr}';
  final errors = int.tryParse(RegExp(r'(\d+) errors').firstMatch(out)?.group(1) ?? '') ?? 0;
  final warnings = int.tryParse(RegExp(r'(\d+) warnings').firstMatch(out)?.group(1) ?? '') ?? 0;
  final location = _location(out);
  return {
    'ngx build': b.exitCode != 0 || errors > 0
        ? 'error${location == null ? '' : ' ($location)'}'
        : (warnings > 0 ? 'warning' : '-'),
    'ngx: dart analyze': await _analyze(dart, app),
    'ngx: dart compile js': await _dart2js(dart, app),
    'ngx serve (DDC)': await _serve(ngx, app, 'ddc'),
    'ngx serve (dart2js)': await _serve(ngx, app, 'dart2js'),
    'ngx check': await _check(ngx, app),
    'ngx check --checker cfe': await _check(ngx, app, ['--checker', 'cfe']),
  };
}

/// `file:line` of the first `<path>:<line>:<column>:` in [output] (file
/// name only).
String? _location(String output) {
  final m = RegExp(r'([^\s/:]+\.(?:dart|ts|html)):(\d+):\d+').firstMatch(output);
  return m == null ? null : '${m.group(1)}:${m.group(2)}';
}

/// `dart analyze` of the whole package: whether it reports an error, and
/// where (the first one). Warnings are not counted: the generated code of
/// ngdart has some without any injected error.
Future<String> _analyze(String dart, Directory app) async {
  final r = await Process.run(dart, ['analyze', '--format=machine', '.'], workingDirectory: app.path);
  final lines = LineSplitter.split('${r.stdout}\n${r.stderr}');
  final error = lines.where((l) => l.startsWith('ERROR|')).firstOrNull;
  if (error != null) {
    final f = error.split('|');
    return 'error (${f[3].split('/').last}:${f[4]})';
  }
  return '-';
}

/// `dart compile js` of web/main.dart: whether it fails, and where.
Future<String> _dart2js(String dart, Directory app) async {
  final out = '${app.path}/.dart_tool/matrix/main.js';
  final r = await Process.run(dart, ['compile', 'js', '-O1', '-o', out, 'web/main.dart'], workingDirectory: app.path);
  if (r.exitCode == 0) return '-';
  final location = _location('${r.stdout}\n${r.stderr}');
  return 'error${location == null ? '' : ' ($location)'}';
}

/// `ngx serve --compiler <compiler>`: whether its initial build reports an
/// error, and where (the diagnostics it prints in the terminal, also sent
/// to the browser overlay); `+ crash` when the compiler crashed (DDC of
/// Dart 3.6 throws on some invalid generated code; it is reported as a
/// build error and restarted).
Future<String> _serve(List<String> ngx, Directory app, String compiler) async {
  final p = await Process.start(
      ngx.first, [...ngx.skip(1), 'serve', '--root', app.path, '--port', '0', '--compiler', compiler]);
  final output = StringBuffer();
  final done = Completer<void>();
  void onLine(String line) {
    output.writeln(line);
    if (line.contains('ngx serve: initial') && !done.isCompleted) done.complete();
  }

  p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(onLine);
  p.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen(onLine);
  unawaited(p.exitCode.then((_) {
    if (!done.isCompleted) done.complete();
  }));
  await done.future.timeout(const Duration(minutes: 5));
  p.kill(ProcessSignal.sigint);
  await p.exitCode.timeout(const Duration(seconds: 10), onTimeout: () {
    p.kill(ProcessSignal.sigkill);
    return -1;
  });
  final text = '$output';
  final crash = text.contains('(frontend_server) crashed') ? ' + crash' : '';
  if (!text.contains('build failed')) return '-';
  final errorLine = LineSplitter.split(text).where((l) => RegExp(r':\d+:\d+: error').hasMatch(l)).firstOrNull;
  final location = errorLine == null ? null : _location(errorLine);
  return 'error${location == null ? '' : ' ($location)'}$crash';
}

/// `ngx check [extra]`: whether it reports an error, and where.
Future<String> _check(List<String> ngx, Directory app, [List<String> extra = const []]) async {
  final r = await Process.run(ngx.first, [...ngx.skip(1), 'check', '--root', app.path, ...extra]);
  final text = '${r.stdout}\n${r.stderr}';
  if (r.exitCode == 0) return '-';
  final errorLine = LineSplitter.split(text).where((l) => RegExp(r':\d+:\d+: error').hasMatch(l)).firstOrNull;
  final location = errorLine == null ? null : _location(errorLine);
  return 'error${location == null ? '' : ' ($location)'}';
}
