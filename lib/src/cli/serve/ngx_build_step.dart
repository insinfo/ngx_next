// The real "ngx build" step for `ngx serve`: the incremental Builder runs
// in a long-lived worker isolate, so the scanned program stays warm between
// rebuilds and the HTTP server / SSE streams stay responsive while it works.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import '../../compiler/ngx/extended_diagnostics.dart' show ExtendedDiagnosticsOptions;
import '../../compiler/styles/style_options.dart';
import '../build.dart';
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
      ExtendedDiagnosticsOptions extendedDiagnostics = const ExtendedDiagnosticsOptions()}) async {
    final step = IsolateNgxBuildStep._(root);
    step._isolate =
        await Isolate.spawn(_workerMain, [step._receive.sendPort, root, verbose, styles, extendedDiagnostics], debugName: 'ngx build');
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

/// Worker: [sendPort, root, verbose, style options, extended diagnostics]. Requests are `[id, changed paths or
/// null]`; `null` stops it. Answers are
/// `[id, changed outputs, stderr text, summary, elapsed us, failure, only views
/// changed]`.
void _workerMain(List<Object?> args) {
  final reply = args[0] as SendPort;
  final root = args[1] as String;
  final verbose = args[2] as bool;
  final styles = args[3] as StyleOptions?;
  final extendedDiagnostics = args[4] as ExtendedDiagnosticsOptions;
  final requests = ReceivePort('ngx-build-requests');
  reply.send(requests.sendPort);
  // Global stylesheets are compiled and served by the dev server instead.
  final options = BuildOptions(
      root: Directory(root),
      verbose: verbose,
      printDiagnostics: false,
      styles: styles,
      extendedDiagnostics: extendedDiagnostics,
      globalStyles: false);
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
    try {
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
    } catch (e, st) {
      failure = '$e\n$st';
      builder = null;
    }
    reply.send([id, written, output, summary, sw.elapsedMicroseconds, failure, onlyViews]);
  });
}
