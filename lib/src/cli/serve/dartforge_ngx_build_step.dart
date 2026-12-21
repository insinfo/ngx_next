// The "ngx build" step of `ngx serve --compiler dartforge`: DartForge's
// native template generator (`dartforge ngx <root> --protocol --partial`),
// resident, writes the *.ngx.dart files, byte for byte as `ngx build` does.
// What it does not support yet it refuses by name (`refused`): those
// libraries are built by the Dart builder ([fallback]), and so is everything
// when the generator cannot run (a DartForge without it, a protocol of
// another version, a process that exited).
//
// The generator writes into the package itself: `changed` and `removed` are
// relative to the root. With `"warnings"` among the `features` of its
// `hello`, the answers also bring the warnings of the whole program
// (`"warnings": true` in the request), which replace those of the previous
// answer.
import 'dart:async';
import 'dart:io';

import '../paths.dart';
import 'build_step.dart';
import 'dfdev_session.dart';
import 'diagnostics.dart';

class DartForgeNgxBuildStep implements NgxBuildStep {
  DartForgeNgxBuildStep({
    required this.executable,
    required String root,
    required this.fallback,
    this.configurations = const [],
    this.leadingArguments = const [],
  }) : root = normalizePath(root);

  /// The `dartforge` executable, run with [leadingArguments] before its own.
  final String executable;
  final List<String> leadingArguments;
  final String root;

  /// The configurations of ngx.json applied, in order (`-c`).
  final List<String> configurations;

  /// Starts the Dart builder, for what the generator refuses.
  final Future<NgxBuildStep> Function() fallback;

  DfdevSession? _session;
  bool _warnings = false;

  /// The generator cannot be used: everything goes to [fallback].
  String? _unavailable;
  Future<NgxBuildStep>? _fallback;

  /// The changes the generator has not answered yet: sent again to a new
  /// process.
  final Set<String> _pending = {};

  Future<NgxBuildStep> get _dartBuilder => _fallback ??= fallback();

  @override
  Future<BuildStepResult> build({Set<String>? changedPaths}) async {
    final sw = Stopwatch()..start();
    if (_unavailable != null) return (await _dartBuilder).build(changedPaths: changedPaths);
    var session = _session;
    final fresh = session == null;
    if (session == null) {
      final reason = await _start();
      if (reason != null) return _fallBack(reason, changedPaths: null);
      session = _session!;
    }
    if (changedPaths != null) _pending.addAll(changedPaths);
    final sent = {..._pending};
    // A new process reads everything; a full build asks for everything too.
    final answer = await session.compile({
      if (!fresh && changedPaths != null) ...{
        'changed': [for (final f in sent) if (File(f).existsSync()) f],
        'removed': [for (final f in sent) if (!File(f).existsSync()) f],
      },
      if (_warnings) 'warnings': true,
    });
    if (answer == null) {
      _session = null;
      // Restarted on the next change; the Dart builder builds this one.
      return _fallBack(
          'dartforge ngx exited with code ${session.exitCode}: ${_tail(session.stderrTail)}', changedPaths: null,
          permanent: false);
    }
    if (answer['t'] != 'compiled') {
      return _fallBack('dartforge ngx refused the request: ${answer['message']}', changedPaths: null, permanent: false);
    }
    _pending.removeAll(sent);
    final diagnostics = [
      for (final key in const ['diagnostics', 'warnings'])
        for (final d in (answer[key] as List? ?? const []).cast<Map<String, Object?>>())
          dfdevDiagnostic(d, source: 'ngx', root: root),
    ];
    final outputs = {
      for (final key in const ['changed', 'removed'])
        for (final p in (answer[key] as List? ?? const []).cast<String>()) _absolute(p),
    };
    final refused = [for (final p in (answer['refused'] as List? ?? const []).cast<String>()) _absolute(p)];
    final written = (answer['changed'] as List? ?? const []).length;
    var summary = 'dartforge ngx: $written written in ${sw.elapsedMilliseconds} ms';
    if (refused.isNotEmpty) {
      // The Dart builder writes only what differs from what is on disk: the
      // libraries the generator refused.
      final dart = await (await _dartBuilder).build(changedPaths: refused.toSet());
      diagnostics.addAll(dart.diagnostics);
      outputs.addAll(dart.changedOutputs);
      summary = '$summary; ngx build: ${refused.length} refused '
          '${refused.length == 1 ? 'library' : 'libraries'} (${dart.summary})';
    }
    return BuildStepResult(
      diagnostics: diagnostics,
      changedOutputs: outputs,
      elapsed: sw.elapsed,
      summary: summary,
      onlyViewsChanged: refused.isEmpty && changedPaths != null && changedPaths.isNotEmpty &&
          changedPaths.every(_isComponentResource),
    );
  }

  /// Starts the generator; the reason it cannot be used, or null.
  Future<String?> _start() async {
    final DfdevSession session;
    try {
      session = await DfdevSession.start(executable, [
        ...leadingArguments,
        'ngx',
        root,
        '--protocol',
        '--partial',
        // Its port of Dart Sass, which matches the ngx build of the corpora of
        // DartForge byte for byte; Sass is refused without it.
        '--sass',
        // ngx serve compiles and serves the global style sheets of web/.
        '--no-global-styles',
        for (final c in configurations) ...['-c', c],
      ], workingDirectory: root);
    } on ProcessException catch (e) {
      return 'cannot run DartForge ($executable): ${e.message}';
    }
    final hello = await session.hello;
    if (hello == null) {
      return 'this DartForge has no template generator (dartforge ngx exited with code ${session.exitCode}: '
          '${_tail(session.stderrTail)})';
    }
    if (hello['protocol'] != dfdevProtocol) {
      await session.end();
      return 'the template generator of this DartForge (${hello['compiler']}) speaks "${hello['protocol']}", '
          'not "$dfdevProtocol"';
    }
    _warnings = (hello['features'] as List? ?? const []).contains('warnings');
    _session = session;
    return null;
  }

  /// Builds with the Dart builder, with a warning that says why. [permanent]:
  /// the generator is not tried again.
  Future<BuildStepResult> _fallBack(String reason, {required Set<String>? changedPaths, bool permanent = true}) async {
    if (permanent) _unavailable = reason;
    final result = await (await _dartBuilder).build(changedPaths: changedPaths);
    return BuildStepResult(
      diagnostics: [
        Diagnostic(
            source: 'ngx',
            severity: Severity.warning,
            message: 'The templates are compiled by ngx build${permanent ? '' : ' this time'}: $reason.'),
        ...result.diagnostics,
      ],
      changedOutputs: result.changedOutputs,
      elapsed: result.elapsed,
      summary: result.summary,
      onlyViewsChanged: result.onlyViewsChanged,
    );
  }

  String _absolute(String path) => normalizePath(joinPath(root, path));

  /// A template or style sheet of a component: not a Dart source, nor a
  /// global style sheet of web/.
  bool _isComponentResource(String path) {
    final p = toPosixPath(path);
    if (relativePathWithin(path, joinPath(root, 'web')) != null) return false;
    return const ['.html', '.css', '.scss', '.sass', '.less'].any(p.endsWith);
  }

  static String _tail(String text) {
    final lines = text.trim().split('\n');
    return lines.length <= 5 ? lines.join('\n') : lines.sublist(lines.length - 5).join('\n');
  }

  @override
  Future<void> dispose() async {
    final session = _session;
    _session = null;
    await session?.end();
    await (await _fallback)?.dispose();
  }
}
