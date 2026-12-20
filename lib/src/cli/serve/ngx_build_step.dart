// The real "ngx build" step for `ngx serve`: the incremental Builder runs
// in a long-lived worker isolate, so the scanned program stays warm between
// rebuilds and the HTTP server / SSE streams stay responsive while it works.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import '../../compiler/ngx/extended_diagnostics.dart' show ExtendedDiagnosticsOptions;
import '../../compiler/styles/style_options.dart';
import '../../localize/tools/diagnostics.dart' show DiagnosticHandlingStrategy;
import '../build.dart';
import '../paths.dart';
import 'build_step.dart';
import 'diagnostics.dart';

class IsolateNgxBuildStep implements NgxBuildStep {
  IsolateNgxBuildStep._(this.root) {
    _receive.listen(_onMessage);
  }

  static Future<IsolateNgxBuildStep> spawn(
      {required String root,
      bool verbose = false,
      StyleOptions? styles,
      ExtendedDiagnosticsOptions extendedDiagnostics = const ExtendedDiagnosticsOptions(),
      Map<String, List<String>> translations = const {},
      DiagnosticHandlingStrategy missingTranslation = DiagnosticHandlingStrategy.warning,
      DiagnosticHandlingStrategy duplicateTranslation = DiagnosticHandlingStrategy.warning}) async {
    final step = IsolateNgxBuildStep._(root);
    step._isolate =
        await Isolate.spawn(
            _workerMain,
            [
              step._receive.sendPort,
              // Global stylesheets are compiled and served by the dev server instead.
              BuildOptions(
                  root: Directory(root),
                  verbose: verbose,
                  printDiagnostics: false,
                  styles: styles,
                  extendedDiagnostics: extendedDiagnostics,
                  translations: translations,
                  missingTranslation: missingTranslation,
                  duplicateTranslation: duplicateTranslation,
                  globalStyles: false),
            ],
            debugName: 'ngx build');
    step._send = await step._ready.future;
    return step;
  }

  final String root;
  final ReceivePort _receive = ReceivePort('ngx-build-results');
  final Completer<SendPort> _ready = Completer<SendPort>();
  late final Isolate _isolate;
  late final SendPort _send;
  final Map<int, Completer<BuildStepResult>> _pending = {};
  int _ids = 0;

  @override
  Future<BuildStepResult> build({Set<String>? changedPaths}) {
    final id = _ids++;
    final c = _pending[id] = Completer<BuildStepResult>();
    _send.send([id, changedPaths?.toList()]);
    return c.future;
  }

  void _onMessage(Object? message) {
    if (message is SendPort) {
      _ready.complete(message);
      return;
    }
    final m = message as List<Object?>;
    final c = _pending.remove(m[0] as int);
    if (c == null) return;
    final written = (m[1] as List?)?.cast<String>() ?? const <String>[];
    final output = m[2] as String;
    final failure = m[5] as String?;
    final diagnostics = parseNgxOutput(output, root: root);
    for (final message in (m[7] as List).cast<String>()) {
      // `error [fr]: No translation found for ...`.
      final isError = message.startsWith('error');
      diagnostics.add(Diagnostic(
          source: 'ngx',
          severity: isError ? Severity.error : Severity.warning,
          message: message.substring(message.indexOf('['))));
    }
    if (failure != null) {
      diagnostics.add(Diagnostic(source: 'ngx', severity: Severity.error, message: 'ngx build crashed: $failure'));
    }
    c.complete(BuildStepResult(
      diagnostics: diagnostics,
      changedOutputs: written.toSet(),
      summary: m[3] as String,
      elapsed: Duration(microseconds: m[4] as int),
      onlyViewsChanged: m[6] as bool,
    ));
  }

  @override
  Future<void> dispose() async {
    _send.send(null);
    _isolate.kill(priority: Isolate.beforeNextEvent);
    _receive.close();
    for (final c in _pending.values) {
      c.completeError(StateError('ngx build step disposed'));
    }
    _pending.clear();
  }
}

/// Worker: [sendPort, options]. Requests are `[id, changed paths or null]`;
/// `null` stops it. Answers are `[id, changed outputs, stderr text, summary,
/// elapsed us, failure, only views changed, translation diagnostics]`.
void _workerMain(List<Object?> args) {
  final reply = args[0] as SendPort;
  final options = args[1] as BuildOptions;
  final translations = {
    for (final paths in options.translations.values)
      for (final path in paths) normalizePath(options.resolveTranslationPath(path)),
  };
  final requests = ReceivePort('ngx-build-requests');
  reply.send(requests.sendPort);
  Builder? builder;
  requests.listen((message) {
    if (message == null) {
      requests.close();
      return;
    }
    final m = message as List<Object?>;
    final id = m[0] as int;
    final changed = (m[1] as List?)?.cast<String>().toSet();
    final sw = Stopwatch()..start();
    var summary = '';
    var output = '';
    var written = const <String>[];
    String? failure;
    var onlyViews = false;
    var translationDiagnostics = const <String>[];
    try {
      // The translations are read when a builder starts.
      if (changed != null && changed.any(translations.contains)) builder = null;
      final fresh = builder == null;
      final b = builder ??= Builder(options);
      // The first build of a builder finds what changed since the last
      // build through the build cache (a restarted `ngx serve` only
      // recompiles what changed); later ones get the watched changes.
      final stats = b.build(changedPaths: fresh ? null : changed);
      summary = stats.toString();
      onlyViews = stats.onlyViewsChanged;
      // Same text as `ngx build` prints, parsed by parseNgxOutput.
      output = stats.diagnostics.map((d) => '$d\n').join();
      written = [...stats.writtenPaths, ...stats.deletedPaths];
      translationDiagnostics = stats.translationDiagnostics.toSet().toList();
    } catch (e, st) {
      failure = '$e\n$st';
      builder = null;
    }
    reply.send([id, written, output, summary, sw.elapsedMicroseconds, failure, onlyViews, translationDiagnostics]);
  });
}
