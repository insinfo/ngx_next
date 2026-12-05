// The real "ngx build" step for `ngx serve`: the incremental Builder runs
// in a long-lived worker isolate, so the scanned program stays warm between
// rebuilds and the HTTP server / SSE streams stay responsive while it works.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import '../build.dart';
import 'build_step.dart';
import 'diagnostics.dart';

class IsolateNgxBuildStep implements NgxBuildStep {
  IsolateNgxBuildStep._(this.root) {
    _receive.listen(_onMessage);
  }

  static Future<IsolateNgxBuildStep> spawn({required String root, bool verbose = false}) async {
    final step = IsolateNgxBuildStep._(root);
    step._isolate = await Isolate.spawn(_workerMain, [step._receive.sendPort, root, verbose], debugName: 'ngx build');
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

/// Worker: [sendPort, root, verbose]. Requests are `[id, changed paths or
/// null]`; `null` stops it. Answers are
/// `[id, changed outputs, stderr text, summary, elapsed us, failure]`.
void _workerMain(List<Object?> args) {
  final reply = args[0] as SendPort;
  final root = args[1] as String;
  final verbose = args[2] as bool;
  final requests = ReceivePort('ngx-build-requests');
  reply.send(requests.sendPort);
  final options = BuildOptions(root: Directory(root), verbose: verbose);
  Builder? builder;
  requests.listen((message) {
    if (message == null) {
      requests.close();
      return;
    }
    final m = message as List<Object?>;
    final id = m[0] as int;
    final changed = (m[1] as List?)?.cast<String>().toSet();
    final capture = CapturingStdout();
    final sw = Stopwatch()..start();
    final before = generatedFiles(root, options.dirs);
    String summary = '';
    String? failure;
    try {
      IOOverrides.runZoned(() {
        final fresh = builder == null;
        final b = builder ??= Builder(options);
        // The constructor just loaded the program: the first build can
        // reuse it instead of reloading it (`{}` = nothing invalidated).
        summary = b.build(changedPaths: fresh ? <String>{} : changed).toString();
      }, stderr: () => capture, stdout: () => capture);
    } catch (e, st) {
      failure = '$e\n$st';
      builder = null;
    }
    final after = generatedFiles(root, options.dirs);
    final written = <String>[
      for (final e in after.entries)
        if (before[e.key] != e.value) e.key,
      for (final k in before.keys)
        if (!after.containsKey(k)) k,
    ];
    reply.send([id, written, capture.text, summary, sw.elapsedMicroseconds, failure]);
  });
}

// TODO(serve): Builder.build() only returns counts and prints diagnostics
// to stderr. Ask build.dart for `BuildStats.diagnostics` (List<NgxDiagnostic>)
// and `BuildStats.writtenPaths`/`deletedPaths`; then drop the IOOverrides
// capture and the before/after directory scan below.
// TODO(serve): incremental Builder builds currently miss template edits:
// ViewGenerator._templates (compiler/codegen/view_generator.dart) is never
// cleared by NgxCompiler.invalidate(), so a changed inline template keeps its
// old parse (and its diagnostics). Needs a fix in the compiler, not here.

/// `*.ngx.dart` files under [dirs] of [root] with a (size, mtime) stamp.
Map<String, String> generatedFiles(String root, List<String> dirs) {
  final result = <String, String>{};
  for (final d in dirs) {
    final dir = Directory('$root/$d');
    if (!dir.existsSync()) continue;
    for (final e in dir.listSync(recursive: true, followLinks: false)) {
      if (e is! File || !e.path.endsWith('.ngx.dart')) continue;
      final stat = e.statSync();
      result[e.path] = '${stat.size}:${stat.modified.microsecondsSinceEpoch}';
    }
  }
  return result;
}

/// Collects what the Builder prints (it reports diagnostics on stderr).
class CapturingStdout implements Stdout {
  final StringBuffer _buffer = StringBuffer();

  String get text => _buffer.toString();

  @override
  Encoding encoding = utf8;

  @override
  String lineTerminator = '\n';

  @override
  bool get hasTerminal => false;

  @override
  int get terminalColumns => throw const StdoutException('Not a terminal');

  @override
  int get terminalLines => throw const StdoutException('Not a terminal');

  @override
  bool get supportsAnsiEscapes => false;

  @override
  IOSink get nonBlocking => this;

  @override
  void add(List<int> data) => _buffer.write(encoding.decode(data));

  @override
  void addError(Object error, [StackTrace? stackTrace]) => _buffer.writeln(error);

  @override
  Future<void> addStream(Stream<List<int>> stream) => stream.forEach(add);

  @override
  Future<void> close() async {}

  @override
  Future<void> get done => Future<void>.value();

  @override
  Future<void> flush() async {}

  @override
  void write(Object? object) => _buffer.write(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) => _buffer.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => _buffer.writeCharCode(charCode);

  @override
  void writeln([Object? object = '']) {
    _buffer
      ..write(object)
      ..write(lineTerminator);
  }
}
